# A batch of evenly spaced points of a sum of two delays.
#
# For `y = z - s_C - s_R`, the distance of a point from the lower end of the
# sum, the CDF, survival and density are integrals
#   ∫_0^y K(s_R + y - u) f_C(s_C + u) du.
# Split `u` into cells as wide as the spacing `h` of the points. The next point
# moves every cell of `R` along by one, so each component is evaluated once per
# cell for the whole batch, and the points are a discrete convolution of the
# cells. Where `y` is not a whole number of steps, each step splits in two at
# the same place, so the cells of the components still line up.
#
# One Gauss-Legendre rule resolves both components in most cells. Where it does
# not resolve one of them, as next to a diverging density, the cell gets weights
# that integrate that component against the polynomials through the nodes, found
# on the panels of the point by point route. The few points for which two such
# cells meet keep that route.

const _CELL_GL = _PANEL_GL
const _CELL_NODES = length(_CELL_GL.nodes)

# Fewest points worth a grid, and parts a step may be split into.
const _GRID_POINTS = 8
const _GRID_PARTS = (1, 2, 4, 8)
# Most steps per point, and the evaluations a point costs on its own.
const _GRID_GAPS = 20
const _POINT_COST = 300
# Quantile gaps a cell may cover. It is fewer than a panel may, as the values at
# the nodes of a cell also stand for the polynomial through them.
const _GAPS_PER_CELL = 1.0

# The cells `[offset + k h, offset + k h + width]` from the lower end, for `k`
# below `steps`, each in `parts` equal parts.
struct _CellGrid
    offset::Float64
    width::Float64
    h::Float64
    parts::Int
    steps::Int
end
_cell_width(g::_CellGrid) = g.width / g.parts
_cell_count(g::_CellGrid) = g.parts * g.steps
function _cell_start(g::_CellGrid, i)
    step, part = divrem(i - 1, g.parts)
    return g.offset + step * g.h + part * _cell_width(g)
end

# Where to evaluate one component, as distances from its lower end. `nodes` has
# a column per cell. The first `unresolved` cells also have `extra` points,
# which a matrix turns into weights for the other component's values at the
# nodes. With `cut`, the first of those points stands for all below it.
struct _CellNodes
    nodes::Matrix{Float64}
    halfwidth::Float64
    unresolved::Int
    cut::Bool
    extra::Vector{Vector{Float64}}
    projection::Vector{Matrix{Float64}}
end

# How many cells, from the first, one rule does not resolve: closer to a rough
# end than they are wide, or wider than the gaps between the mesh points `x`.
function _unresolved_cells(g::_CellGrid, x, power)
    w = _cell_width(g)
    last_one = 0
    for i in 1:_cell_count(g)
        p = _cell_start(g, i)
        p > max(last(x), w) && break
        resolved = !_by_rough_end(p, w, power) &&
            _panel_end(x, p, p + w, _GAPS_PER_CELL) >= p + w
        resolved || (last_one = i)
    end
    return last_one
end
_by_rough_end(p, w, power) = p < w && isfinite(power)

function _cell_nodes(g::_CellGrid, x, power, unresolved)
    w = _cell_width(g)
    nodes = [
        _cell_start(g, i) + w * (1 + s) / 2
            for s in _CELL_GL.nodes, i in 1:_cell_count(g)
    ]
    pairs = [
        _projection(_cell_start(g, i), w, x, power) for i in 1:unresolved
    ]
    cut = iszero(g.offset) && isfinite(power)
    return _CellNodes(
        nodes, w / 2, unresolved, cut, map(first, pairs), map(last, pairs)
    )
end

# Points of the cell `[p, p + w]` on the panels its component needs, and the
# matrix that turns the component's values there into its integrals against the
# polynomials that are one at a node of the plain rule and zero at the others.
# By a rough end the panels are in the log of the distance from it, down to a
# cut whose point has a weight of one.
function _projection(p, w, x, power)
    none = map(_ -> NaN, x)
    ts, ws = Float64[], Float64[]
    in_log = _by_rough_end(p, w, power)
    if in_log
        start = p
        if iszero(p)
            depth = _LOG_CUT_ERROR^(1 / (1 + min(power, 1)))
            start = max(depth * w, 2 * floatmin())
            push!(ts, start)
            push!(ws, 1.0)
        end
        edges = _edges(
            _log_points(x, 0.0, 1), none, Float64[], log(start), log(p + w),
            _LOG_PANEL
        )
    else
        edges = _edges(x, none, Float64[], p, p + w)
    end
    for i in 1:(length(edges) - 1)
        a, b = edges[i], edges[i + 1]
        for (s, weight) in zip(_CELL_GL.nodes, _CELL_GL.weights)
            v = (a + b) / 2 + (b - a) / 2 * s
            t = in_log ? exp(v) : v
            push!(ts, t)
            push!(ws, (b - a) / 2 * weight * (in_log ? t : 1.0))
        end
    end
    basis = [
        weight * _lagrange(l, 2 * (t - p) / w - 1)
            for l in 1:_CELL_NODES, (t, weight) in zip(ts, ws)
    ]
    return ts, basis
end
function _lagrange(l, s)
    nodes = _CELL_GL.nodes
    value = 1.0
    for k in eachindex(nodes)
        k == l || (value *= (s - nodes[k]) / (nodes[l] - nodes[k]))
    end
    return value
end

# How a batch lies on a grid. `steps[i]` is the whole number of steps point `i`
# is from the lower end, or zero where it keeps the point by point route. `c`
# and `r` hold the cells of each component for each of the one or two pieces a
# step splits into.
struct _BatchGrid
    steps::Vector{Int}
    parts::Int
    splits::Bool
    c::Vector{_CellNodes}
    r::Vector{_CellNodes}
end

# No point on the grid.
_BatchGrid(n::Int) = _BatchGrid(zeros(Int, n), 1, false, [], [])
_on_grid(grid::_BatchGrid) = any(>(0), grid.steps)

# The spacing of the distances `ys`, or `NaN` where they are not evenly spaced.
# Repeats and gaps in the sequence are allowed.
function _spacing(ys)
    sorted = sort(ys)
    low, high = first(sorted), last(sorted)
    h = minimum(gap for gap in diff(sorted) if gap > 1.0e-9 * high; init = Inf)
    return all(y -> _near_whole((y - low) / h), sorted) ? h : NaN
end
# Up to rounding, as an error here moves the point.
_near_whole(x) = abs(x - round(x)) <= 1.0e-13 * max(100, abs(x))

# Unlike `_rough_power`, a whole number counts: the density has no kink there,
# but its derivative in the shape has.
_grid_power(a) = a > _SMOOTH_POWER ? Inf : Float64(a)

# The grid for distances `ys`, on primal values. No point is on it where it
# would not save work. A distance of zero stands for a point to leave out.
function _batch_grid(ys::Vector{Float64}, points::_PairPoints, sc, sr)
    none = _BatchGrid(length(ys))
    inside = filter(y -> 0 < y < Inf, ys)
    length(inside) >= _GRID_POINTS || return none
    h = _spacing(inside)
    isfinite(h) || return none
    low, high = extrema(inside)
    count = ceil(Int, high / h - 1.0e-6) + 1
    count <= _GRID_GAPS * length(inside) || return none
    x = map(v -> Float64(v) - sc, points.c)
    r = map(v -> Float64(v) - sr, points.r)
    all(isfinite, x) && all(isfinite, r) || return none
    pc = _grid_power(points.cpowers[1])
    pr = _grid_power(points.rpowers[1])

    splits = !_near_whole(low / h)
    part = splits ? low / h - floor(low / h) : 1.0
    steps = map(ys) do y
        0 < y < Inf || return 0
        return splits ? floor(Int, y / h + 1.0e-6) : round(Int, y / h)
    end
    # Past the mesh points of both components the integrand can be a narrow
    # peak, which the panels of the other route look for.
    first_step = floor(Int, (first(x) + first(r)) / h) + 1
    last_step = floor(Int, (last(x) + last(r)) / h)
    # The grid with `parts` parts to a step, how many cells of each component it
    # does not resolve, and the first step without two of them together.
    function grid(parts)
        cells = [_CellGrid(0.0, part * h, h, parts, count)]
        splits &&
            push!(cells, _CellGrid(part * h, (1 - part) * h, h, parts, count))
        a = [_unresolved_cells(g, x, pc) for g in cells]
        b = [_unresolved_cells(g, r, pr) for g in cells]
        clear = maximum(_first_clear_step.(a, b, parts))
        return cells, a, b, max(clear, first_step)
    end
    # The cost of each number of parts, in evaluations of a component.
    function cost(parts)
        cells, a, b, clear = grid(parts)
        alone = Base.count(k -> 0 < k < clear, steps)
        return _CELL_NODES * (2 * sum(_cell_count, cells) + 8 * sum(a + b)) +
            _POINT_COST * alone
    end
    parts = argmin(cost, _GRID_PARTS)
    cost(parts) < _POINT_COST * length(inside) || return none
    cells, a, b, clear = grid(parts)
    return _BatchGrid(
        [clear <= k <= last_step ? k : 0 for k in steps], parts, splits,
        [_cell_nodes(g, x, pc, n) for (g, n) in zip(cells, a)],
        [_cell_nodes(g, r, pr, n) for (g, n) in zip(cells, b)]
    )
end
_first_clear_step(a, b, parts) =
    a == 0 || b == 0 ? 1 : (a + b - 1) ÷ parts + 2

# One component over its cells: values at the nodes and the weights they give,
# times the rule's or from the projection.
function _cell_values(f::F, near::M, cells::_CellNodes) where {F, M}
    values = _values_at(f, cells.nodes)
    weights = similar(values)
    for i in eachindex(weights)
        weight = _CELL_GL.weights[mod1(i, _CELL_NODES)]
        weights[i] = values[i] * (weight * _fixed(cells.halfwidth))
    end
    for i in eachindex(cells.extra)
        extra = _values_at(f, cells.extra[i])
        i == 1 && cells.cut && (extra[1] = near(_fixed(cells.extra[1], 1)))
        for l in 1:_CELL_NODES
            total = zero(eltype(weights))
            for j in eachindex(extra)
                k = l + (j - 1) * _CELL_NODES
                total += _fixed(cells.projection[i], k) * extra[j]
            end
            weights[l + (i - 1) * _CELL_NODES] = total
        end
    end
    return values, weights
end
# A loop, as strict Enzyme refuses the closure of a comprehension that holds
# constant nodes next to differentiated parameters.
function _values_at(f::F, nodes) where {F}
    first_value = f(_fixed(nodes, 1))
    values = Vector{typeof(first_value)}(undef, length(nodes))
    values[1] = first_value
    for i in 2:length(nodes)
        values[i] = f(_fixed(nodes, i))
    end
    return values
end

# The integral of a component over the distance `u` from a rough lower end. A
# diverging density needs its exact mass, whose derivative in the shape is far
# larger than its value. The others are small enough to hold at `u`.
_near_mass(::_Density, d, s, u) = cdf_ad_safe(d, s + u)
_near_mass(q, d, s, u) = u * _kernel(q, _Sum(), d, u, s + u)

# The cells of `C` against those of `R` for a point `reach` cells out, where
# cell `j` of one meets cell `reach + 1 - j` of the other, its nodes reversed.
function _cell_sum(c, r, runresolved, reach)
    total = zero(eltype(c[2])) * zero(eltype(r[1]))
    for j in 1:reach
        k = reach + 1 - j
        a, b = k <= runresolved ? (c[1], r[2]) : (c[2], r[1])
        i, e = (j - 1) * _CELL_NODES, k * _CELL_NODES + 1
        @inbounds @simd for l in 1:_CELL_NODES
            total += a[i + l] * b[e - l]
        end
    end
    return total
end

# `∫ K(s_R + y - u) f_C(s_C + u) du` for every point on the grid.
function _grid_integrals(q, C, R, grid::_BatchGrid)
    sc, sr = minimum(C), minimum(R)
    if !_on_grid(grid)
        T = promote_type(_quad_eltype(C, sr), _quad_eltype(R, sc))
        return zeros(T, length(grid.steps))
    end
    density(u) = pdf_ad_safe(C, sc + u)
    kernel(v) = _kernel(q, _Sum(), R, v, sr + v)
    mass_c(u) = _near_mass(_Density(), C, sc, u)
    mass_r(v) = _near_mass(q, R, sr, v)
    c1 = _cell_values(density, mass_c, grid.c[1])
    r1 = _cell_values(kernel, mass_r, grid.r[1])
    # A step that splits has one more of its first piece.
    sums = _piece_sums(c1, r1, grid, 1, Int(grid.splits))
    grid.splits || return sums
    c2 = _cell_values(density, mass_c, grid.c[2])
    r2 = _cell_values(kernel, mass_r, grid.r[2])
    return sums .+ _piece_sums(c2, r2, grid, 2, 0)
end
function _piece_sums(c, r, grid, piece, extra)
    sums = zeros(
        typeof(zero(eltype(c[2])) * zero(eltype(r[1]))),
        length(grid.steps)
    )
    for i in eachindex(sums)
        k = grid.steps[i]
        k == 0 && continue
        sums[i] = _cell_sum(
            c, r, grid.r[piece].unresolved, (k + extra) * grid.parts
        )
    end
    return sums
end

# ---------------------------------------------------------------------------
# The batch
# ---------------------------------------------------------------------------

# Whether the points of a batch may share nodes: a sum of two proper delays, on
# the default rule, whose supports have fixed lower ends and no upper ones. A
# moving end or point would move the nodes.
function _shares_nodes(d::Convolved, x)
    d.method.solver isa GaussLegendre{_DEFAULT_NODES} || return false
    eltype(x) <: Union{Integer, AbstractFloat} || return false
    firstindex(x) == 1 && length(x) >= _GRID_POINTS || return false
    _, C, R = _pair(d)
    return _is_open_delay(C) && _is_open_delay(R)
end
function _is_open_delay(d)
    _has_survival(d) || return false
    low = minimum(d)
    low isa AbstractFloat && isfinite(low) || return false
    return maximum(d) == Inf && all(<=(low), _kinks(d))
end

# The grid for the points `zs` of a sum that are `wanted`.
@noinline function _law_grid(d, zs, wanted, points)
    _, C, R = _pair(d)
    sc, sr = Float64(minimum(C)), Float64(minimum(R))
    ys = [w ? Float64(z) - sc - sr : 0.0 for (z, w) in zip(zs, wanted)]
    return _batch_grid(ys, points, sc, sr)
end

# These loop, for the reason `_values_at` does.
function _batch_pdf(d, zs, points)
    _, C, R = _pair(d)
    grid = _law_grid(d, zs, map(isfinite, zs), points)
    _on_grid(grid) || return map(z -> _numeric_pdf(d, z, points), zs)
    fs = _grid_integrals(_Density(), C, R, grid)
    out = Vector{_quad_eltype(d, first(zs))}(undef, length(zs))
    for i in eachindex(out)
        z, f = zs[i], fs[i]
        out[i] = grid.steps[i] == 0 ? _numeric_pdf(d, z, points) :
            _narrow(_quad_eltype(d, z), max(f, zero(f)))
    end
    return out
end

# As in `_complemented`, a point near one comes from the survival.
function _batch_cdf(d, zs, points)
    _, C, R = _pair(d)
    lower = map(z -> isfinite(z) && _law_side(d, z, points) < 1, zs)
    below = _law_grid(d, zs, lower, points)
    ps = _grid_integrals(_Below(), C, R, below)
    upper = map(zs, ps, lower) do z, p, low
        return low ? primal(p) > _NEAR_ONE : isfinite(z)
    end
    above = _law_grid(d, zs, upper, points)
    _on_grid(below) || _on_grid(above) ||
        return map(z -> _numeric_cdf(d, z, points), zs)
    qs = _grid_integrals(_Above(), C, R, above)
    s = minimum(R)
    out = Vector{_quad_eltype(d, first(zs))}(undef, length(zs))
    for i in eachindex(out)
        z, p = zs[i], ps[i]
        if upper[i] ? above.steps[i] == 0 : below.steps[i] == 0
            out[i] = _numeric_cdf(d, z, points)
            continue
        end
        # `R` is above any point that lies below its lower end.
        upper[i] && (p = 1 - (qs[i] + _mass_above(C, z - s)))
        out[i] = _narrow(_quad_eltype(d, z), clamp(p, zero(p), one(p)))
    end
    return out
end
