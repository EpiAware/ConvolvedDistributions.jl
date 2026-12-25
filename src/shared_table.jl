# A batch of evenly spaced points of a sum, from one table of each part.
#
# The points are whole steps from zero, and the range is cut into cells that
# divide a step. Every cell has the same nodes, placed symmetrically, so if `t`
# is a node of a cell then `z - t` is the mirrored node of another. The density
# of one part at every node and the other quantity at every node then serve all
# the points. The nodes crowd towards both ends of a cell, as a double
# exponential rule has them, so a density may diverge at zero.

const _CELL_NODES = 64
const _CELL = let last = 3.6, step = 2last / (_CELL_NODES - 1)
    at = ntuple(j -> -last + (j - 1) * step, _CELL_NODES)
    # The distance of a node from the lower end; from the upper it is mirrored.
    u = map(s -> 1 / (1 + exp(-pi * sinh(s))), at)
    w = map((s, a, b) -> step * pi * cosh(s) * a * b, at, u, reverse(u))
    (nodes = u, mirrored = reverse(u), weights = w)
end
# A cell is at most this many times the width of the narrowest part.
const _CELL_WIDTHS = 0.75
# A table of more cells than this for each point costs more than it saves.
const _CELLS_PER_POINT = 1.5
# The most mass a part may have below the first node.
const _MISSED_MASS = 1.0e-7

# The points as the number of cells below each, and the width of a cell. There
# are no cells where the table does not serve the batch.
struct _Cells{T <: Real}
    below::Vector{Int}
    width::T
    middle::Float64     # near the median of the part not integrated over
end
const _NO_CELLS = _Cells(Int[], 0.0, 0.0)

# The pair a table is made of: the one integrated over, and the other.
_table_pair(d) = Base.tail(_pair(d))
_table_pair(d::_WindowedSum) =
    d.components[2], convolved(d.components[1], d.components[3])

@noinline _cells(d, xs) = _NO_CELLS
# Points with a first derivative, which the table has, and no higher one.
_cells(d, xs::AbstractVector{<:Dual{<:Any, <:AbstractFloat}}) =
    _cells(d, map(ForwardDiff.value, xs))
@noinline function _cells(
        d, xs::AbstractVector{<:Union{AbstractFloat, Integer}}
    )
    _panel_rule(d.method.solver) isa _PanelRule{Nothing} || return _NO_CELLS
    # A law that holds arrays, as a mixture does, has no one rule for its table.
    isbits(_primal_law(d)) || return _NO_CELLS
    parts = map(_primal_law, _table_parts(d))
    (isempty(xs) || !all(isfinite, xs) || !all(_starts_at_zero, parts)) &&
        return _NO_CELLS
    step = _common_step(xs)
    _window_fits(d, step) || return _NO_CELLS
    narrowest = minimum(_spread, parts)
    split = ceil(step / (_CELL_WIDTHS * narrowest))
    most = maximum(xs) / step * split
    0 < most <= _CELLS_PER_POINT * length(xs) || return _NO_CELLS
    first_node = step / split * first(_CELL.nodes)
    all(c -> cdf(c, first_node) <= _MISSED_MASS, parts) ||
        return _NO_CELLS
    below = [round(Int, x / step) * Int(split) for x in xs]
    others = _sum_terms(last(_table_pair(d)))
    middle = Float64(sum(c -> _window_quantile(c, 0.5), others))
    return _Cells(below, step / split, middle)
end

_table_parts(d) = _sum_terms(d.components...)
_table_parts(d::_WindowedSum) = d.components[1:2]
# The corner of a window is at the edge of a cell.
_window_fits(d, step) = true
function _window_fits(d::_WindowedSum, step)
    U = d.components[3]
    return iszero(minimum(U)) && _is_whole(maximum(U) / step)
end
_is_whole(x) = abs(x - round(x)) <= 1.0e-12 * max(abs(x), 1)

# The largest step that every point is a whole number of, or a tiny one.
function _common_step(xs)
    top = Float64(maximum(abs, xs))
    step = 0.0
    for x in xs
        a, b = step, abs(Float64(x))
        while b > 1.0e-12 * top
            a, b = b, abs(a - b * round(a / b))
        end
        step = a
    end
    return step
end

# Whether the density of a part is smooth from zero up. A lower end that is a
# parameter does not count, as the nodes would not move with it.
_starts_at_zero(c) = false
function _starts_at_zero(c::ContinuousUnivariateDistribution)
    c isa _Combination && return false
    mark(p) = Dual{_RuleTag}(primal(p), one(primal(p)))
    marked = _rebuilt_law(law -> map_params(mark, law), c)
    marked isa typeof(c) && return false
    low = minimum(marked)
    return iszero(primal(low)) && !(low isa Dual && !iszero(partials(low))) &&
        maximum(c) == Inf && isempty(density_breaks(c)) && isempty(_masses(c))
end

# The distance between the quartiles.
_spread(c) = _window_quantile(c, 0.75) - _window_quantile(c, 0.25)

# `f(d, t)` at each node of each cell, times the weight of the node. Nothing
# here maps over the tuples of `_CELL`: Julia maps a long tuple through a
# `Vector{Any}`, which can crash the garbage collector under Enzyme forward.
function _fill_table(f::F, d, cells, nodes, weights) where {F}
    h, n = cells.width, maximum(cells.below)
    table = Matrix{typeof(f(d, h))}(undef, length(nodes), n)
    for i in axes(table, 2), j in axes(table, 1)
        # Constants, as the shadow of a number read out of a constant table is
        # that number on Enzyme.
        at = _held(h * (i - 1 + nodes[j]))
        table[j, i] = _weight(weights, h, j) * f(d, at)
    end
    return table
end
_weight(weights, h, j) = _held(h * weights[j])
_weight(::Nothing, h, j) = true
_integrated(C, cells) =
    _fill_table(pdf_ad_safe, C, cells, _CELL.nodes, _CELL.weights)
_mirrored(f::F, R, cells) where {F} =
    _fill_table(f, R, cells, _CELL.mirrored, nothing)

# A table with the values and each derivative apart, so that the sums below go
# through several numbers at a time.
struct _Planes{T, M, D}
    value::M
    slopes::D
end
_planes(table::Matrix) = table
function _planes(table::Matrix{<:Dual{T, V, N}}) where {T, V, N}
    value = _planes(map(ForwardDiff.value, table))
    slopes = ntuple(p -> _planes(map(x -> partials(x, p), table)), Val(N))
    return _Planes{T, typeof(value), typeof(slopes)}(value, slopes)
end

# The sum over the first `n` cells of `A`, each with its mirrored cell of `B`.
function _table_sum(A::Matrix, B::Matrix, n)
    total = zero(eltype(A)) * zero(eltype(B))
    @inbounds for i in 1:n
        @simd for j in axes(A, 1)
            total += A[j, i] * B[j, n - i + 1]
        end
    end
    return total
end
_table_sum(A::_Planes{T}, B::Matrix, n) where {T} = Dual{T}(
    _table_sum(A.value, B, n), map(dA -> _table_sum(dA, B, n), A.slopes)...
)
_table_sum(A::Matrix, B::_Planes{T}, n) where {T} = Dual{T}(
    _table_sum(A, B.value, n), map(dB -> _table_sum(A, dB, n), B.slopes)...
)
_table_sum(A::_Planes{T}, B::_Planes{T}, n) where {T} = Dual{T}(
    _table_sum(A.value, B.value, n),
    map(A.slopes, B.slopes) do dA, dB
        _table_sum(dA, B.value, n) + _table_sum(A.value, dB, n)
    end...
)

function _table_pdf(d, cells)
    C, R = _table_pair(d)
    A = _planes(_integrated(C, cells))
    B = _planes(_mirrored(pdf_ad_safe, R, cells))
    return [_table_sum(A, B, n) for n in cells.below]
end

function _table_cdf(d, cells)
    C, R = _table_pair(d)
    A = _planes(_integrated(C, cells))
    _survives(d) ||
        return _table_sums(A, _mirrored(cdf_ad_safe, R, cells), cells)
    # The smaller of the CDF and the survival at each node gives both.
    middle = cells.middle
    smaller(R, r) = r > middle ? -_mass_above(R, r) : cdf_ad_safe(R, r)
    B = _mirrored(smaller, R, cells)
    out = _table_sums(A, map(b -> b < 0 ? 1 + b : b, B), cells)
    any(>(_NEAR_ONE), out) || return out
    # The survival keeps the digits of a CDF near one.
    above = _planes(map(b -> b < 0 ? -b : 1 - b, B))
    for (i, n) in pairs(cells.below)
        out[i] > _NEAR_ONE || continue
        past = _mass_above(C, _held(n * cells.width))
        out[i] = 1 - _table_sum(A, above, n) - past
    end
    return out
end
function _table_sums(A, B, cells)
    planes = _planes(B)
    return [_table_sum(A, planes, n) for n in cells.below]
end

# A windowed sum is a call on its numbers here, so that no backend works through
# the table. A sum of two is one already, for the whole of its batch.
_by_table(table::F, d, xs, cells) where {F} = _table_batch(d, xs, table, cells)
function _by_table(table::F, d::_WindowedSum, xs, cells) where {F}
    _in_numbers(typeof((d.components, d.method, table)), typeof(xs)) &&
        return _on_numbers(_table_batch, (d, table), xs)
    return _table_batch(d, xs, table, cells)
end

# The batch by a table, and what its values gain if the points move.
function _table_batch(d, xs, table::F, cells = _cells(d, xs)) where {F}
    values = forward_differentiated(table, d, Constant(cells))
    S = _quad_eltype(d, first(xs))
    moves = _moves(table, d, xs, cells)
    return map((v, move) -> _narrow(S, v + move), values, moves)
end
_moves(table, d, xs::AbstractVector{<:Integer}, cells) = zero(xs)
_moves(table::F, d, xs, cells) where {F} =
    _forward_rule(_Moves(table, _fixed(d), cells), xs, one(eltype(xs)))
_moves(table::F, d, xs::AbstractVector{<:Dual}, cells) where {F} =
    _forward_rule(_Moves(table, d, cells), xs, one(eltype(xs)))

# Zero, with the derivative of each value in its point. It is a `Function` so
# that Enzyme forward uses its rule, and does not see only the zero.
struct _Moves{F, L, C} <: Function
    table::F
    law::L
    cells::C
end
_carry(f::_Moves, x, one) = nothing
_visit(f::_Moves, state, x, one) = zero(x) * one, state
_carry(f::_Moves, x::Dual, one) = _slopes(f.table, f.law, f.cells), 1
function _visit(f::_Moves, (slopes, j), x::Dual, one)
    return slopes[j] * (x - ForwardDiff.value(x)) * one, (slopes, j + 1)
end

_slopes(::typeof(_table_cdf), d, cells) = _table_pdf(d, cells)
# A wider cell scales all the points alike, so the derivative in the width gives
# that in each of them.
function _slopes(::typeof(_table_pdf), d, cells)
    below, width = cells.below, cells.width
    scaled = _Cells(below, Dual{_InnerTag}(width, width), cells.middle)
    return map(_table_pdf(d, scaled), below) do value, n
        partials(value, 1) / (n == 0 ? one(width) : n * width)
    end
end
# A window's density is a difference of two CDFs, so its derivative is one of
# two densities.
function _slopes(::typeof(_table_pdf), d::_WindowedSum, cells)
    X, Y, U = d.components
    w, below = maximum(U), cells.below
    from = below .- round(Int, primal(w) / cells.width)
    both = _Cells([below; from], cells.width, cells.middle)
    f = _table_pdf(convolved(X, Y; method = d.method), both)
    n = length(below)
    return [(f[i] - f[n + i]) / w for i in 1:n]
end
