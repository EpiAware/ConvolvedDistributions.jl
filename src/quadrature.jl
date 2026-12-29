# Quadrature over a pair of independent components.
#
# A density, CDF or survival of `R + C`, `R - C`, `R * C` or `R / C` is
#   ∫ K(r(t)) f_C(t) dt,
# with `C` the integration component, `r(t)` the value `R` must take for the
# combination to equal `z`, and `K` the density, CDF or survival of `R`.
# Every numeric route of the package comes through `_pair_integral`, so the
# four operations share one panel rule:
#
# - Panels are no wider than the quantile gaps of BOTH components, `R`'s
#   mapped through `r(t)`. Neither a component much narrower than the other
#   nor a point far in the tail falls between the nodes, and the answer does
#   not depend on the order of the components.
# - Next to an end where a density diverges or has a kink (a `Gamma` or
#   `Weibull` shape that is not a whole number), the integral runs over the log
#   distance from that end, where a power law is a smooth exponential.
# - The part of `C` cut off the window is added back as its mass times `K` at
#   the cut.
#
# The mesh is found on primal values and is constant on every AD backend. The
# window ends stay live, so gradients flow through moving supports.

# ---------------------------------------------------------------------------
# The operations and the quantities
# ---------------------------------------------------------------------------

abstract type _PairOp end
struct _Sum <: _PairOp end         # z = r + t
struct _Gap <: _PairOp end         # z = r - t
struct _Scaled <: _PairOp end      # z = r * t, t > 0
struct _Quotient <: _PairOp end    # z = r / t

# `r` from `t`, `t` from `r`, and `|dt/dr|`.
_partner(::_Sum, z, t) = z - t
_partner(::_Gap, z, t) = z + t
_partner(::_Scaled, z, t) = z / t
_partner(::_Quotient, z, t) = z * t
_inverse(::_Sum, z, r) = z - r
_inverse(::_Gap, z, r) = r - z
_inverse(::_Scaled, z, r) = _end_ratio(z, r)
_inverse(::_Quotient, z, r) = _end_ratio(r, z)
_inverse_slope(::Union{_Sum, _Gap}, z, r) = one(r)
_inverse_slope(::_Scaled, z, r) = z / r^2
_inverse_slope(::_Quotient, z, r) = inv(abs(z))
# Whether `r` increases with `t`.
_increasing(::_Sum, z) = false
_increasing(::_Gap, z) = true
_increasing(::_Scaled, z) = false
_increasing(::_Quotient, z) = z >= 0
# `|dr/dz|` at fixed `t`, the factor of the density integral.
_density_weight(::Union{_Sum, _Gap}, t) = one(t)
_density_weight(::_Scaled, t) = inv(t)
_density_weight(::_Quotient, t) = abs(t)

abstract type _Quantity end
struct _Density <: _Quantity end
struct _Below <: _Quantity end     # P(R <= r)
struct _Above <: _Quantity end     # P(r < R < Inf)

_kernel(::_Density, op, R, t, r) = pdf_ad_safe(R, r) * _density_weight(op, t)
_kernel(::_Below, op, R, t, r) = cdf_ad_safe(R, r)
_kernel(::_Above, op, R, t, r) = _mass_above(R, r)

# The kernel where `r` is past the upper (`above`) or lower end of `R`.
_saturated(::_Density, R, above::Bool) = 0.0
_saturated(::_Below, R, above::Bool) =
    above ? occurrence_probability(R) : 0.0
_saturated(::_Above, R, above::Bool) =
    above ? 0.0 : occurrence_probability(R)

# Mass of `d` above `t`: its survival, less the mass of a defective law that
# never occurs. A duck-typed law need not define `ccdf`.
function _mass_above(d, t)
    _has_survival(d) && return ccdf_ad_safe(d, t)
    return occurrence_probability(d) - cdf_ad_safe(d, t)
end

# Whether the survival of `d` is its mass above the point, computed directly.
_has_survival(d) = false
_has_survival(d::ContinuousUnivariateDistribution) =
    isone(occurrence_probability(d))

# ---------------------------------------------------------------------------
# Component quantiles and rough ends
# ---------------------------------------------------------------------------

# Levels whose quantiles set the panel widths. They step geometrically toward
# each tail, so no gap spans orders of magnitude of density.
const _MESH_LEVELS = (
    _CONVOLVED_TAIL, 1.0e-6, 1.0e-4, 0.01, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99,
    1 - 1.0e-4, 1 - 1.0e-6, 1 - _CONVOLVED_TAIL,
)
# The 10% and 90% points among them, and the outermost.
const _DECILES = (5, 9)
const _OUTERMOST = (1, length(_MESH_LEVELS))

const _MeshPoints{T} = NTuple{length(_MESH_LEVELS), T}

# The mesh points of a component, on primal values. A component whose quantiles
# cannot be bounded gives points that constrain no panel.
@noinline function _mesh_points(comp, ::Type{T}) where {T}
    _bounds_quantiles(comp) || return map(_ -> T(NaN), _MESH_LEVELS)
    return map(T, panel_points(_primal_law(comp), _MESH_LEVELS))
end

@doc raw"""

    panel_points(d, levels)

The points where the CDF of `d` passes each of `levels`, to place the panels of
an integral over `d`.

A sum, difference, product or ratio with `d` asks for them before it integrates.
By default they are the quantiles of `d`, one at a time.
Add a method for a law of your own whose `cdf` is itself an integral, where one
pass over its density gives all of them.

The points only place the panels, so they need not be exact.
One that is off by 1% of its distance from the nearer end of the support, or
from the median where that end is infinite, changes a CDF by less than `1e-7`.
Two of them should be equal only where `d` has a point mass or no density
between them, as equal points are read as a jump.

# Arguments
- `d`: a distribution whose parameters are plain numbers, even inside a
  gradient. The points carry no derivative, and a method needs no rule for it.
- `levels`: a tuple of increasing probabilities. For a law that may never occur
  they are shares of the probability that it does.

# Returns
- A tuple of as many points, in increasing order.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.panel_points(Exponential(1.0), (0.1, 0.5, 0.9)) ==
    quantile.(Exponential(1.0), (0.1, 0.5, 0.9))

# output

true
```
"""
function panel_points(d, levels::Tuple)
    # A loop has one call to infer where a `map` over the tuple has thirteen.
    # Inside a broadcast over a tuple that inference is not cached, and a
    # nested sum repeats it at every depth.
    points = map(_ -> _window_float(d)(NaN), levels)
    for i in eachindex(points)
        points = Base.setindex(points, _window_quantile(d, levels[i]), i)
    end
    return points
end
# As the quantiles of a sum are taken to be.
panel_points(d::Convolved, levels::Tuple) =
    _over_parts(.+, c -> panel_points(c, levels), d.components)

function _bounds_quantiles(comp)
    _asks_quantile(comp) || return true
    comp isa UnivariateDistribution && return true
    # With no `cdf` to search, only a call shows whether there is a `quantile`.
    return try
        _window_quantile(comp, 0.5)
        true
    catch e
        e isa MethodError || rethrow()
        false
    end
end
_bounds_quantiles(::AbstractConvolvedDistribution) = true

# Where `z` lies in the law: `-1` below both 10% points combined, `1` above both
# 90% points combined, and `0` in the bulk between, by a union bound. Another
# pair of levels moves the ends of the bulk.
function _side(op, z, cpts, rpts, (lo, hi) = _DECILES)
    z < _combined(op, cpts[lo], cpts[hi], rpts[lo]) && return -1
    z > _combined(op, cpts[hi], cpts[lo], rpts[hi]) && return 1
    return 0
end
_combined(::_Sum, c, c_opposite, r) = r + c
_combined(::_Gap, c, c_opposite, r) = r - c_opposite
_combined(::_Scaled, c, c_opposite, r) = r * c
function _combined(::_Quotient, c, c_opposite, r::T) where {T}
    return c > 0 && c_opposite > 0 && r > 0 ? r / c_opposite : T(NaN)
end

# The outermost levels hold too little mass to need panels, except those of the
# end that a tail comes from. Past them all, every level can matter. They are
# also kept by a jump inside the support, as a panel that crosses one misplaces
# the mass of the levels it skips.
function _drop_tails(x::_MeshPoints{T}, side::Int, ends) where {T}
    n = length(x)
    low = side < 0 || _starts_inside(x, ends[1])
    high = side > 0 || _starts_inside(reverse(x), ends[2])
    keep(i) = (i > 2 || low) && (i < n - 1 || high)
    return ntuple(i -> keep(i) ? x[i] : T(NaN), Val(length(_MESH_LEVELS)))
end
# Whether the quantiles close in on a point that is not the end of the support:
# there is no mass before it, and the density jumps there.
function _starts_inside(x, support_end)
    near, far = abs(x[2] - x[1]), abs(x[3] - x[2])
    return 20 * near < far && abs(x[1] - support_end) > far
end
# The end of `C` that a tail of the combination comes from.
_side_of_c(::Union{_Sum, _Scaled}, side) = side
_side_of_c(::Union{_Gap, _Quotient}, side) = -side

# The power `a` of the mass `u^a` within a distance `u` of the lower and of the
# upper end of a component's support, `Inf` at an infinite end. It is read from
# the quantiles by the end, so it needs no density there. The mesh points of a
# combination are only near its quantiles, so its powers come from its parts.
_end_powers(comp, points) = (
    _end_power(points, primal(minimum(comp)), 1),
    _end_power(reverse(points), primal(maximum(comp)), -1),
)
# The density does not stop short of a bound inside the support, so the power
# there is one. Far out in a tail the quantiles have too few digits to show it.
function _end_powers(d::Truncated, points::_MeshPoints{T}) where {T}
    lower = primal(minimum(d.untruncated)) < primal(minimum(d)) ? one(T) :
        _end_power(points, primal(minimum(d)), 1)
    upper = primal(maximum(d.untruncated)) > primal(maximum(d)) ? one(T) :
        _end_power(reverse(points), primal(maximum(d)), -1)
    return lower, upper
end
function _end_power(points::_MeshPoints{T}, s, side) where {T}
    isfinite(s) && !isnan(first(points)) || return T(Inf)
    # Next to an end away from zero the innermost quantiles can round to it.
    for i in 2:5
        near, far = side * (points[i] - T(s)), side * (points[i + 1] - T(s))
        near > 1.0e4 * eps(T(abs(s))) || continue
        return T(log(_MESH_LEVELS[i + 1] / _MESH_LEVELS[i])) / log(far / near)
    end
    return T(0.5)
end
_part_powers(comp, ::_MeshPoints{T}) where {T} =
    _end_powers(comp, _mesh_points(comp, T))
function _end_powers(d::Convolved, points)
    powers = map(c -> _part_powers(c, points), d.components)
    return _over_parts(+, first, powers), _over_parts(+, last, powers)
end
function _end_powers(d::Difference, points)
    x, y = _part_powers(d.x, points), _part_powers(d.y, points)
    return x[1] + y[2], x[2] + y[1]
end
# By zero a product has the smaller power of the two, and a ratio that of its
# numerator.
function _end_powers(d::Product, points)
    x, y = _part_powers(d.x, points), _part_powers(d.y, points)
    return iszero(primal(minimum(d))) ? min(x[1], y[1]) : x[1] + y[1],
        x[2] + y[2]
end
function _end_powers(d::Ratio, points)
    x, y = _part_powers(d.x, points), _part_powers(d.y, points)
    return iszero(primal(minimum(d))) ? x[1] : x[1] + y[2], x[2] + y[1]
end

# The power at an end where linear panels do not resolve the density, and `Inf`
# where they do. The density `u^(a - 1)` diverges for `a < 1` and has a kink for
# any other `a` that is not an integer, until `a` is large enough for the kink
# to be negligible.
function _rough_power(a)
    smooth = a > _SMOOTH_POWER || abs(a - max(round(a), 1)) < 0.01 * a
    return smooth ? oftype(a, Inf) : a
end
const _SMOOTH_POWER = 8.0

# At a whole number the density has no kink, but its derivative in the shape
# goes as `u^(a - 1) log(u)`. Panels that shrink tenfold toward the end resolve
# that, down to where the mass `u^a` is negligible. Each `a` has this many.
const _SHAPE_PANELS = (6, 2, 1, 1)
# These edges and the interior `kinks`, where a panel has to end.
# They are held as `Float64`, as Enzyme cannot take a vector whose type of
# number Julia only knows the bounds of, as for a mixture of different families.
function _panel_stops(kinks, points::_MeshPoints{T}, ends, powers) where {T}
    stops = Float64[]
    append!(stops, kinks)
    for (s, a, side) in zip(ends, powers, (1, -1))
        a < 4.5 && isinf(_rough_power(a)) || continue
        width = side * (points[7] - s)
        width > 0 || continue
        for k in 1:_SHAPE_PANELS[round(Int, a)]
            push!(stops, s + side * width / T(10)^k)
        end
    end
    return stops
end
# The powers at the ends, with `Inf` for a whole number that is not a shape.
function _mesh_powers(d, points)
    powers = _end_powers(d, points)
    _has_shape(d) && return powers
    return map(a -> isinf(_rough_power(a)) ? oftype(a, Inf) : a, powers)
end
# The families whose shape is the power at an end of the support.
_has_shape(d) = false
_has_shape(
    ::Union{Gamma, Chisq, Chi, Weibull, Beta, BetaPrime, FDist, LogLogistic}
) = true
_has_shape(d::Distributions.Truncated) = _has_shape(d.untruncated)
_has_shape(d::Distributions.AffineDistribution) = _has_shape(d.ρ)
_has_shape(d::UnivariateMixture) = any(_has_shape, components(d))
_has_shape(d::Convolved) = any(_has_shape, d.components)
_has_shape(d::Union{Difference, Product, Ratio}) =
    _has_shape(d.x) || _has_shape(d.y)

# A difference can peak inside its support, where both parts are at their lower
# ends or both at their upper ends: near there its mass goes as the sum of their
# powers. The integral splits at such a peak, and each side treats it as a rough
# end. `_peaks` gives the two places, live, and `_peak_powers` the powers, `Inf`
# where there is no peak.
_has_peak(d) = false
_has_peak(d::Difference) = true
_has_peak(d::Convolved) = any(_has_peak, d.components)
function _peaks(d::Difference)
    return _lower(d.x) - _lower(d.y), _upper(d.x) - _upper(d.y)
end
_peaks(d::Convolved) =
    _over_parts(+, first ∘ _peaks_or_ends, d.components),
    _over_parts(+, last ∘ _peaks_or_ends, d.components)
_peaks_or_ends(d) = _has_peak(d) ? _peaks(d) : (_lower(d), _upper(d))

_peak_powers(d, points) = map(_ -> oftype(points[1], Inf), (1, 2))
function _peak_powers(d::Union{Difference, Convolved}, points)
    _has_peak(d) || return map(_ -> oftype(points[1], Inf), (1, 2))
    powers = _peak_parts(d, points)
    return _peak_power(map(first, powers)), _peak_power(map(last, powers))
end
_peak_parts(d::Difference, points) =
    (_part_powers(d.x, points), _part_powers(d.y, points))
_peak_parts(d::Convolved, points) = map(d.components) do c
    _has_peak(c) || return _part_powers(c, points)
    return _peak_powers(c, _mesh_points(c, eltype(points)))
end
# Whole powers leave a corner, which panels that end there resolve. Others that
# add up to a whole number leave a log, which they do not.
function _peak_power(powers::Tuple)
    all(p -> isinf(_rough_power(p)), powers) && return oftype(powers[1], Inf)
    return _not_whole(sum(powers))
end
_not_whole(a) = isinf(_rough_power(a)) && a < _SMOOTH_POWER ? 97 * a / 100 : a

# Where the density of a component has a kink inside its support, on primal
# values. A sum has one where a support end of every part adds up, as in the
# triangle of two `Uniform`s; a part with no finite end smooths them all out.
_kinks(d) = ()
function _kinks(d::Convolved)
    sums = [0.0]
    for c in d.components
        edges = _edge_points(c)
        sums = unique!([s + e for s in sums for e in edges])
    end
    return sums
end
_edge_points(c::Union{Convolved, Difference}) = _kinks(c)
_edge_points(d::UnivariateMixture) =
    unique!(reduce(vcat, map(_edge_points, components(d))))
_kinks(d::UnivariateMixture) = _edge_points(d)
_kinks(d::Difference) =
    Float64[primal(p) for p in _peaks(d) if isfinite(primal(p))]
function _edge_points(c)
    points = (minimum(c), maximum(c), density_breaks(c)...)
    return Float64[primal(p) for p in points if isfinite(primal(p))]
end

# ---------------------------------------------------------------------------
# The mesh
# ---------------------------------------------------------------------------

# One run of panels, over the coordinate `v`. `t` and `r` follow from `v` by
#   anchor 0:  t = v
#   anchor 1:  t = s + side * exp(v), `s` the support end of `C`
#   anchor 2:  r = s + side * exp(v), `s` the support end of `R`
# and the operation gives the other, so the distance from a rough end is
# never the difference of two nearly equal numbers. `cut` marks a run that
# stops short of its rough end. An unused run has no edges.
struct _Run{T}
    anchor::Int
    side::Int
    cut::Bool
    edges::Vector{T}
end
_Run{T}() where {T} = _Run{T}(0, 1, false, T[])

# The runs from the lower and from the upper end of the window `[low, high]`,
# which meet at `mid` when both are used. `cut_low` and `cut_high` mark an
# infinite window end cut to a finite one.
struct _Mesh{T}
    from_low::_Run{T}
    from_high::_Run{T}
    low::T
    high::T
    mid::T
    cut_low::Bool
    cut_high::Bool
end

# Quantile gaps one panel may cover.
const _GAPS_PER_PANEL = 2.0
# Panels in `v` are never wider than this on the log scale.
const _LOG_PANEL = 4.0
# The log scale stops short of the rough end, and the mass beyond is added with
# `K` held at the stop. For mass `u^a` that is in error by `u^(1 + a)`, which
# this bounds, with `u` relative to the smallest length of the integrand.
const _LOG_CUT_ERROR = 1.0e-9

# The end of the longest panel from `p`, at most `q`, that the mesh points `x`
# allow. A panel may cover `_GAPS_PER_PANEL` of the narrowest gap between points
# that it overlaps, and more of it the further it is outside the points.
function _panel_end(x::_MeshPoints{T}, p::T, q::T) where {T}
    k = T(_GAPS_PER_PANEL)
    first_x = last_x = first_gap = last_gap = T(NaN)
    @inbounds for i in 1:(length(x) - 1)
        a, b = x[i], x[i + 1]
        (isfinite(a) && isfinite(b) && b > a) || continue
        if isnan(first_x)
            first_x, first_gap = a, b - a
        end
        last_x, last_gap = b, b - a
        # Stop where a narrower gap starts, if the panel can get that far.
        a < q && b > p && (q = min(q, max(p + k * (b - a), a)))
    end
    if q <= first_x
        # `q - p <= k * (first_gap + (first_x - q))`
        q = min(q, (p + k * (first_gap + first_x)) / (1 + k))
    elseif p >= last_x
        q = min(q, p + k * (last_gap + (p - last_x)))
    end
    return _panel_end_from_median(x, p, q)
end

# The gaps of a power-law tail widen a hundredfold from one level to the next,
# too far for one panel. A panel is also no wider than a few times its distance
# from the median, plus the gap to the nearer quartile.
const _MEDIAN_DISTANCES = 4.0
function _panel_end_from_median(x::_MeshPoints{T}, p::T, q::T) where {T}
    q1, m, q3 = x[6], x[7], x[8]
    gap = min(m - q1, q3 - m)
    gap > 0 || return q
    k = T(_MEDIAN_DISTANCES)
    p >= m && return min(q, p + k * (gap + (p - m)))
    q > m && return min(q, m + k * gap)
    return min(q, (p + k * (gap + m)) / (1 + k))
end

# Where one component's mesh points end before the other's begin. The integrand
# there is the far tail of both, and may peak anywhere between them.
function _between(x, y)
    x1, x2 = _finite_ends(x)
    y1, y2 = _finite_ends(y)
    return x2 < y1 ? (x2, y1) : y2 < x1 ? (y2, x1) : (oftype(x1, Inf), x1)
end
function _finite_ends(x::_MeshPoints{T}) where {T}
    lo, hi = T(NaN), T(NaN)
    for v in x
        isfinite(v) || continue
        isnan(lo) && (lo = v)
        hi = v
    end
    return lo, hi
end

# Panels used between the two sets of mesh points. An integrand that spans the
# range of `Float64` there has a peak about a twentieth of the gap wide.
const _BETWEEN_PANELS = 16

# Panel edges over `[last(edges), hi]`, none wider than `cap`, appended to
# `edges`.
function _append_panels!(edges::Vector{T}, x, y, hi::T, cap::T) where {T}
    p = last(edges)
    g1, g2 = _between(x, y)
    while p < hi
        q = _panel_end(y, p, _panel_end(x, p, min(hi, p + cap)))
        if p < g1 < q
            q = g1
        elseif g1 <= p < g2
            q = min(q, p + (g2 - g1) / _BETWEEN_PANELS)
        end
        # Share a short remainder between two panels, and always move on.
        rest = hi - p
        q - p < rest < 2 * (q - p) && (q = p + rest / 2)
        q > p || (q = min(hi, nextfloat(p)))
        push!(edges, q)
        p = q
    end
    return edges
end

# Interior kinks of `R` and `C` are panel edges, so every panel is smooth.
function _edges(x, y, kinks, lo::T, hi::T, cap = T(Inf)) where {T}
    edges = sizehint!(T[lo], 24)
    for k in kinks
        last(edges) < k < hi && _append_panels!(edges, x, y, T(k), cap)
    end
    return _append_panels!(edges, x, y, hi, cap)
end

# Mesh points on the log distance from `s`, those on its far side dropped.
function _log_points(x::_MeshPoints{T}, s, side) where {T}
    return map(x) do v
        u = side * (v - T(s))
        u > 0 ? log(u) : T(NaN)
    end
end
_ordered(x::Tuple, increasing::Bool) = increasing ? x : reverse(x)

# Smallest positive distance from `s` of the points `x` and of `last`.
function _nearest(s::T, side, x, last) where {T}
    return minimum((x..., last)) do v
        d = side * (v - s)
        d > 0 ? d : T(Inf)
    end
end

# How near a rough end, as a log distance, the log scale has to go: until the
# mass times the distance is `_LOG_CUT_ERROR` of what it is at `scale`. The mass
# is a power of the distance between the mesh points, `lx` as log distances, and
# `u^a` before the first.
function _log_cut(lx::_MeshPoints{T}, a::T, scale::T) where {T}
    left, u = T(log(_LOG_CUT_ERROR)), scale
    for i in (length(lx) - 1):-1:1
        near, far = lx[i], lx[i + 1]
        near < min(u, far) || continue
        power = T(log(_MESH_LEVELS[i + 1] / _MESH_LEVELS[i])) / (far - near)
        next = u + left / (1 + power)
        next < near || return next
        left += (1 + power) * (u - near)
        u = near
    end
    return u + left / (1 + min(a, one(a)))
end

# A run on the log scale from the end `s`, over distances `[near, far]`. `x`
# are the mesh points of the component with the rough end and `y` those of the
# other, both as values of the anchored variable, and `scale` is the smallest
# length the integrand has by `s`.
function _log_run(
        anchor, s::T, side, a::T, near::T, far::T, x, y, scale, kinks
    ) where {T}
    scale = min(far, scale)
    # Next to an end away from zero, rounding `s + u` costs a rough density
    # `eps(s) / u` of its value.
    lx = _ordered(_log_points(x, s, side), side > 0)
    cut = max(
        exp(_log_cut(lx, a, log(scale))), sqrt(eps(abs(s)) * scale),
        2 * floatmin(T)
    )
    # A window that starts beyond the cut starts where it does.
    start = max(near, min(cut, far / 2))
    ly = _ordered(_log_points(y, s, side), side > 0)
    vs = sort!(T[log(side * (k - s)) for k in kinks if side * (k - s) > 0])
    edges = _edges(lx, ly, vs, log(start), log(far), T(_LOG_PANEL))
    return _Run{T}(anchor, side, near < start, edges)
end

# The mesh over the window `[lo, hi]` of `t`, on primal values. `cpts` and
# `rpts` are the mesh points of `C` and `R`, `cends` and `rends` their support
# ends, `cpowers` and `rpowers` the powers there, and `ckinks` and `rkinks`
# their interior kinks.
@noinline function _pair_mesh(
        op::_PairOp, z::T, lo::T, hi::T, cpts, rpts,
        cends::NTuple{2, T}, rends::NTuple{2, T}, cpowers, rpowers,
        ckinks, rkinks
    ) where {T}
    tail = _side(op, z, cpts, rpts)
    bulk = tail == 0
    far = _side(op, z, cpts, rpts, _OUTERMOST) != 0
    cmesh = far ? cpts : _drop_tails(cpts, _side_of_c(op, tail), cends)
    rmesh = far ? rpts : _drop_tails(rpts, tail, rends)
    up = _increasing(op, z)
    to_t(r) = _inverse(op, z, r)
    to_r(t) = _partner(op, z, t)
    # `R`'s points and ends as values of `t`, in increasing order.
    rt = _ordered(map(to_t, rmesh), up)
    rlow, rhigh = _ordered(map(to_t, rends), up)
    cstops = _panel_stops(ckinks, cpts, cends, cpowers)
    rstops = _panel_stops(rkinks, rpts, rends, rpowers)
    kinks = _merged_points(T, cstops, rstops, to_t)

    # An infinite end is cut past the bulk of `C`, and past where the kernel of
    # `R` levels off.
    cut_low, cut_high = !isfinite(lo), !isfinite(hi)
    r1, r2 = _finite_ends(rt)
    a = cut_low ? _finite_min(_beyond(cpts...), r1) : lo
    b = cut_high ? _finite_max(_beyond(reverse(cpts)...), r2) : hi
    none = _Run{T}()
    b > a || return _Mesh{T}(none, none, a, a, a, cut_low, cut_high)

    # The rough end, if any, by each end of the window. It may lie outside the
    # window, but matters while it is closer than the window is wide.
    c_ends = map(_rough_power, cpowers)
    r_ends = _ordered(map(_rough_power, rpowers), up)
    # The operation puts a `Product`'s `r` at infinity where `t` is zero.
    op isa _Scaled && (c_ends = (min(c_ends[1], one(T)), c_ends[2]))
    function nearest(gap_c, a_c, gap_r, a_r)
        c = isfinite(a_c) && 0 <= gap_c < b - a
        r = isfinite(a_r) && 0 <= gap_r < b - a
        return c && !(r && gap_r < gap_c) ? (1, a_c) : r ? (2, a_r) : (0, a_c)
    end
    low, a_low = nearest(a - cends[1], c_ends[1], a - rlow, r_ends[1])
    high, a_high = nearest(cends[2] - b, c_ends[2], rhigh - b, r_ends[2])

    if low == high == 0
        run = _Run{T}(0, 1, false, _edges(cmesh, rt, kinks, a, b))
        return _Mesh{T}(run, none, a, b, b, cut_low, cut_high)
    end
    mid = low == 0 ? a : high == 0 ? b : a + (b - a) / 2
    # How close the other component comes to the rough end. In a tail, where the
    # kernel can vary by orders of magnitude over the bulk of the component
    # with that end, also how close its own bulk does.
    function scale(own, other, other_end, s, side)
        near = _nearest(s, side, other, other_end)
        quartile = own[side > 0 ? 6 : 8]
        return bulk && isfinite(near) ? near :
            min(near, _nearest(s, side, (), quartile))
    end
    function log_run(anchor, exponent, from, to, at_low)
        anchor == 0 && return none
        if anchor == 1
            s, y_end = at_low ? (cends[1], rlow) : (cends[2], rhigh)
            side = at_low ? 1 : -1
            return _log_run(
                1, s, side, exponent, side * (from - s), side * (to - s),
                cmesh, rt, scale(cpts, map(to_t, rpts), y_end, s, side), kinks
            )
        end
        # `r` moves with `t` or against it.
        side = at_low == up ? 1 : -1
        s = side > 0 ? rends[1] : rends[2]
        y_end = to_r(at_low ? cends[1] : cends[2])
        ct = _ordered(map(to_r, cmesh), up)
        rk = _merged_points(T, rstops, cstops, to_r)
        return _log_run(
            2, s, side, exponent,
            side * (to_r(from) - s), side * (to_r(to) - s),
            rmesh, ct, scale(rpts, map(to_r, cpts), y_end, s, side), rk
        )
    end
    return _Mesh{T}(
        log_run(low, a_low, a, mid, true),
        log_run(high, a_high, b, mid, false),
        a, b, mid, cut_low, cut_high
    )
end

# The points `x` and, through `f`, `y`, in increasing order.
function _merged_points(::Type{T}, x, y, f::F) where {T, F}
    points = T[]
    for v in x
        push!(points, v)
    end
    for v in y
        push!(points, f(T(v)))
    end
    return sort!(points)
end

# Two more gaps past the outermost point, about four more decades of mass.
_beyond(outermost, next, rest...) = outermost + 2 * (outermost - next)

_finite_min(a, b) = isfinite(b) ? min(a, b) : a
_finite_max(a, b) = isfinite(b) ? max(a, b) : a

# ---------------------------------------------------------------------------
# Evaluation
# ---------------------------------------------------------------------------

# The mesh points of a pair and the powers at its ends, found once and shared by
# a batch of points. It holds no vector, so that strict Enzyme takes a closure
# over it.
struct _PairPoints{T}
    c::_MeshPoints{T}
    r::_MeshPoints{T}
    cpowers::NTuple{2, T}
    rpowers::NTuple{2, T}
    cpeaks::NTuple{2, T}
    rpeaks::NTuple{2, T}
end
# Those of each pair of parts, where one of the two is a mixture.
struct _SplitPoints{T}
    parts::Vector{_PairPoints{T}}
end
@noinline function _pair_points(C, R, ::Type{T}) where {T}
    # A count is summed over, so only what it is added to needs points.
    c, r = last(_count_and_delay(C)), last(_count_and_delay(R))
    cs, rs = _integral_parts(c), _integral_parts(r)
    _is_whole(cs) && _is_whole(rs) && return _whole_pair_points(c, r, T)
    return _SplitPoints(
        [_whole_pair_points(x, y, T) for (_, x) in cs for (_, y) in rs]
    )
end
function _whole_pair_points(c, r, ::Type{T}) where {T}
    C, R = _between_masses(c), _between_masses(r)
    c, r = _mesh_points(C, T), _mesh_points(R, T)
    return _PairPoints{T}(
        c, r, _mesh_powers(C, c), _mesh_powers(R, r),
        _peak_powers(C, c), _peak_powers(R, r)
    )
end

# ∫ K(r(t)) f_C(t) dt over `t` in the branch `[tlo, thi]` of `C`'s support, for
# the quantity `q` at `z`; see the top of this file. `quad(g, a, b)` integrates
# one panel. The point masses of a law are terms of their own.
function _pair_integral(q, op, quad::F, C, R, z, tlo, thi, points) where {F}
    counts, delay = _count_and_delay(C)
    counts === nothing || return _count_integral(
        q, op, quad, Val(true), counts, delay, R, z, tlo, thi, points
    )
    counts, delay = _count_and_delay(R)
    counts === nothing || return _count_integral(
        q, op, quad, Val(false), counts, delay, C, z, tlo, thi, points
    )
    cs, rs = _integral_parts(C), _integral_parts(R)
    _is_whole(cs) && _is_whole(rs) &&
        return _whole_integral(q, op, quad, C, R, z, tlo, thi, points)
    T = _pair_float(C, R, typeof(float(z)))
    return _mixture_integral(T, q, op, quad, cs, rs, z, tlo, thi, points)
end
function _whole_integral(q, op, quad::F, C, R, z, tlo, thi, points) where {F}
    isempty(_masses(C)) && isempty(_masses(R)) &&
        return _smooth_integral(q, op, quad, C, R, z, tlo, thi, points)
    D = _between_masses(C)
    # A CDF of `R` has its masses, and only a density leaves them out.
    S = q isa _Density ? _between_masses(R) : R
    lo, hi = _max2(tlo, _lower(D)), _min2(thi, _upper(D))
    return _mass_terms(q, op, C, R, D, S, z, tlo, thi) +
        _smooth_integral(q, op, quad, D, S, z, lo, hi, points)
end

function _smooth_integral(
        q::Q, op::O, quad::F, C, R, z, tlo, thi, points::_PairPoints{P}
    ) where {Q <: _Quantity, O <: _PairOp, F, P}
    r1, r2 = _lower(R), _upper(R)
    T = float(
        promote_type(
            map(typeof, (z, tlo, thi, r1, r2))...,
            _breaks_type(_jumps(C)), _breaks_type(_jumps(R)), P
        )
    )
    a, b = T(tlo), T(thi)
    up = _increasing(op, primal(z))
    t1, t2 = _ordered((T(_inverse(op, z, r1)), T(_inverse(op, z, r2))), up)
    if op isa _Quotient && iszero(primal(z))
        # `r` is zero whatever `t` is.
        t1, t2 = _within_support(R, zero(z)) ? (T(-Inf), T(Inf)) : (b, b)
    end
    k_low, k_high = _saturated(q, R, !up), _saturated(q, R, up)
    ends = _Ends{T, P}(
        (T(_lower(C)), T(_upper(C))), (T(r1), T(r2)),
        points.cpowers, points.rpowers
    )
    at_c, at_r = _peaks_or_ends(C), _peaks_or_ends(R)
    result = zero(_pair_float(C, R, T))
    # One piece at a time. Where `R` is past its support the kernel is constant,
    # so that piece is a mass of `C`. Between, a piece ends at each peak or
    # break. The ends are live, as the integral changes when a jump moves.
    from = a
    while primal(from) < primal(b)
        if primal(from) < primal(t1)
            to = _min2(b, t1)
            iszero(k_low) || (result += k_low * _mass_between(C, 1, a, to))
        elseif primal(from) >= primal(t2)
            to = b
            iszero(k_high) ||
                (result += k_high * _mass_between(C, -1, b, from))
        else
            to = _min2(t2, b)
            for t in _jumps(C)
                to = _nearest_after(from, T(t), to)
            end
            for r in _jumps(R)
                to = _nearest_after(from, T(_inverse(op, z, r)), to)
            end
            for i in 1:2
                isfinite(points.cpeaks[i]) || continue
                to = _nearest_after(from, T(at_c[i]), to)
            end
            for i in 1:2
                isfinite(points.rpeaks[i]) || continue
                to = _nearest_after(from, T(_inverse(op, z, at_r[i])), to)
            end
            piece = _piece_ends(op, z, ends, at_c, at_r, points, from, to, up)
            result += _window_integral(
                q, op, quad, C, R, z, from, to, piece, points
            )
        end
        from = to
    end
    return result
end

_breaks_type(breaks) = eltype(breaks)
_breaks_type(breaks::Tuple) = promote_type(map(typeof, breaks)...)
# A sum has only corners, and `_kinks` ends a panel at each of them. One with a
# count is taken a value of the count at a time instead, and a difference with
# one has an end of the rest at each value, and may jump there.
_jumps(d) = density_breaks(d)
_jumps(::Convolved) = ()
_jumps(d::Difference) = _mixed_slot(d) === nothing ? () : density_breaks(d)
# A mixture with jumps is taken a part at a time.
_jumps(::UnivariateMixture) = ()
_nearest_after(from, t, to) = primal(from) < primal(t) < primal(to) ? t : to

# The ends of a window: where the rough ends of `C` and `R` are, live, each as a
# value of its own component, and their powers.
struct _Ends{T, P}
    c::NTuple{2, T}
    r::NTuple{2, T}
    cpowers::NTuple{2, P}
    rpowers::NTuple{2, P}
end
# Those of the piece `[from, to]`, with a peak at either end in place of the end
# of the support.
function _piece_ends(op, z, ends::E, at_c, at_r, points, from, to, up) where {
        E <: _Ends,
    }
    for (side, t) in ((1, from), (2, to)), i in 1:2
        if _is_peak(points.cpeaks, at_c, i) && primal(at_c[i]) == primal(t)
            ends = E(
                _replace(ends.c, side, at_c[i]), ends.r,
                _replace(ends.cpowers, side, points.cpeaks[i]), ends.rpowers
            )
        end
        r = _inverse(op, z, at_r[i])
        if _is_peak(points.rpeaks, at_r, i) && primal(r) == primal(t)
            # `R` runs the other way where it falls as `t` grows.
            j = up ? side : 3 - side
            ends = E(
                ends.c, _replace(ends.r, j, at_r[i]),
                ends.cpowers, _replace(ends.rpowers, j, points.rpeaks[i])
            )
        end
    end
    return ends
end
# Of two peaks at one place, only the sharper counts.
_is_peak(powers, at, i) = isfinite(powers[i]) &&
    (primal(at[1]) != primal(at[2]) || powers[i] == minimum(powers))
_replace((a, b)::NTuple{2, T}, i, x) where {T} =
    i == 1 ? (T(x), b) : (a, T(x))

# The type of an integral over `C` and `R` with ends of type `T`, so that a sum
# of its parts starts as what it becomes.
_pair_float(C, R, ::Type{T}) where {T} =
    promote_type(T, safe_partype(C), safe_partype(R))

# The integral over the window `[lo, hi]`, with rough ends only at `ends`.
function _window_integral(
        q, op, quad::F, C, R, z, lo::T, hi::T, ends, points::_PairPoints{P}
    ) where {F, T, P}
    result = zero(_pair_float(C, R, T))
    mesh = _pair_mesh(
        op, P(primal(z)), P(primal(lo)), P(primal(hi)), points.c, points.r,
        map(P ∘ primal, ends.c), map(P ∘ primal, ends.r),
        ends.cpowers, ends.rpowers, _kinks(C), _kinks(R)
    )
    mesh.high > mesh.low || return result
    mesh.cut_low && (lo = T(_fixed(mesh.low)))
    mesh.cut_high && (hi = T(_fixed(mesh.high)))
    for (at_low, run) in ((true, mesh.from_low), (false, mesh.from_high))
        isempty(run.edges) && continue
        two = !isempty(mesh.from_low.edges) && !isempty(mesh.from_high.edges)
        from, to = at_low ? (lo, hi) : (hi, lo)
        two && (to = T(_fixed(mesh.mid)))
        result += _run_integral(q, op, quad, C, R, z, run, ends, from, to)
    end
    mesh.cut_low && (result += _at(q, op, R, z, lo) * _tail_mass(q, C, 1, lo))
    mesh.cut_high && (result += _at(q, op, R, z, hi) * _tail_mass(q, C, -1, hi))
    return result
end

_at(q, op, R, z, t) = _kernel(q, op, R, t, _partner(op, z, t))

# The integrand of a run in its own coordinate `v`.
struct _RunIntegrand{Q, O, DC, DR, Z, T}
    q::Q
    op::O
    C::DC
    R::DR
    z::Z
    s::T
    anchor::Int
    side::Int
end
@inline function (f::_RunIntegrand)(v)
    t, r, slope = _locate(
        f.op, f.z, f.s, f.anchor, f.side, convert(typeof(f.s), v)
    )
    return _kernel(f.q, f.op, f.R, t, r) * pdf_ad_safe(f.C, t) * slope
end

# One run of panels, from the window end `from` to `to`.
function _run_integral(
        q, op, quad::F, C, R, z, run::_Run, ends, from::T, to::T
    ) where {F, T}
    anchor, side, edges = run.anchor, run.side, run.edges
    at = side > 0 ? 1 : 2
    s = anchor == 0 ? zero(T) : T(anchor == 1 ? ends.c[at] : ends.r[at])
    integrand = _RunIntegrand(q, op, C, R, z, s, anchor, side)
    v0 = run.cut ? T(_fixed(edges, 1)) :
        _locate_edge(op, z, s, anchor, side, from)
    v1 = _locate_edge(op, z, s, anchor, side, to)
    n = length(edges)
    acc = quad(integrand, v0, n == 2 ? v1 : T(_fixed(edges, 2)))
    for i in 2:(n - 1)
        acc += quad(
            integrand, T(_fixed(edges, i)),
            i == n - 1 ? v1 : T(_fixed(edges, i + 1))
        )
    end
    run.cut || return acc
    # What lies between the rough end and the stop: the mass of the component
    # with the rough end, times the other factor there.
    t, r, slope = _locate(op, z, s, anchor, side, v0)
    if anchor == 1
        return acc + _kernel(q, op, R, t, r) * _end_mass(q, C, side, from, t)
    end
    r0 = T(_partner(op, z, from))
    other = pdf_ad_safe(C, t) * _inverse_slope(op, z, r)
    q isa _Density || return acc +
        _kernel(q, op, R, t, r) * other * abs(r - r0)
    return acc + _mass_between(R, side, r0, r) * _density_weight(op, t) * other
end

# Mass beyond the stop by a rough end, and beyond the cut of an infinite one.
_end_mass(q, C, side, near, t) = _mass_between(C, side, near, t)
_tail_mass(q, C, side, t) =
    side > 0 ? cdf_ad_safe(C, t) : _mass_above(C, t)

# Mass between `near`, by the lower (`side > 0`) or upper end of the support,
# and `t` further in. At the end itself there is none, and it is not evaluated:
# the derivative of a rough CDF there is `NaN` on a reverse-mode backend.
function _mass_between(d, side, near, t)
    if side > 0
        mass = cdf_ad_safe(d, t)
        return primal(near) > primal(_lower(d)) ?
            mass - cdf_ad_safe(d, near) : mass
    end
    mass = _mass_above(d, t)
    return primal(near) < primal(_upper(d)) ?
        mass - _mass_above(d, near) : mass
end

# `(t, r, dt/dv)` at the coordinate `v` of a run, and the coordinate of a `t`.
@inline function _locate(op, z, s::T, anchor, side, v::T) where {T}
    anchor == 0 && return v, T(_partner(op, z, v)), one(T)
    u = exp(v)
    w = s + side * u
    anchor == 1 && return w, T(_partner(op, z, w)), u
    return T(_inverse(op, z, w)), w, T(u * _inverse_slope(op, z, w))
end
@inline function _locate_edge(op, z, s::T, anchor, side, t::T) where {T}
    anchor == 0 && return t
    return log(side * ((anchor == 1 ? t : T(_partner(op, z, t))) - s))
end

# ---------------------------------------------------------------------------
# The laws
# ---------------------------------------------------------------------------

# The operation of a law, its integration component `C` and the other, `R`. A
# sum splits into halves, so its depth grows with the log of its length.
function _pair(d::Convolved)
    first_half, second_half = _groups(d.components)
    return _Sum(), _rest_distribution(second_half, d.method),
        _rest_distribution(first_half, d.method)
end
_halves(c::Tuple{Any, Any}) = (c[1],), (c[2],)
_halves(c::Tuple{Any, Any, Any}) = (c[1], c[2]), (c[3],)
function _halves(c::Tuple)
    n = length(c)
    return ntuple(i -> c[i], Val(n - n ÷ 2)),
        ntuple(i -> c[n - n ÷ 2 + i], Val(n ÷ 2))
end
_pair(d::Difference) = (_Gap(), d.y, d.x)
_pair(d::Product) = (_Scaled(), d.y, d.x)
_pair(d::Ratio) = (_Quotient(), d.y, d.x)

# The panel rule of a law's solver payload.
struct _PanelRule{S}
    solver::S
end
(::_PanelRule{Nothing})(g::G, a, b) where {G} =
    gl_integrate(g, a, b, _MESH_GL)
(rule::_PanelRule)(g::G, a, b) where {G} = integrate(rule.solver, g, a, b)
# The rule of an expectation, whose integrand can grow into the tails.
_fine_rule(g::G, a, b) where {G} = gl_integrate(g, a, b, _PANEL_GL)
# A difference peaks inside its support, as a sum with one in it can, and needs
# more nodes.
_panel_rule(d) = _panel_rule(d, d.method.solver)
_panel_rule(d, solver) = _PanelRule(solver)
_panel_rule(d, ::GaussLegendre{_DEFAULT_NODES}) =
    _has_peak(d) ? _fine_rule : _PanelRule(nothing)

# The mesh points of a law's pair, for a point of type `Z`.
function _law_points(d, ::Type{Z}) where {Z}
    _, C, R = _pair(d)
    T = _small_float(float(promote_type(Z, safe_partype(d))))
    return _pair_points(C, R, T)
end

_law_side(d, z, ::_SplitPoints) = 0
function _law_side(d, z, points::_PairPoints)
    op, C, R = _pair(d)
    # The points of a part with a count are those of the delay in it.
    (_adds_count(C) || _adds_count(R)) && return 0
    return _side(op, z, points.c, points.r)
end

function _law_integral(q::_Quantity, d, z, points)
    op, C, R = _pair(d)
    quad = _panel_rule(d)
    return _pair_integral(q, op, quad, C, R, z, _lower(C), _upper(C), points)
end
# A denominator on both sides of zero splits there: `R <= z t` turns into
# `R >= z t` for a negative `t`.
function _law_integral(q::_Quantity, d::Ratio, z, points)
    op, C, R = _pair(d)
    quad = _panel_rule(d)
    lo, hi = _lower(C), _upper(C)
    result = zero(_pair_float(C, R, _quad_float(typeof(z))))
    if hi > 0
        result += _pair_integral(
            q, op, quad, C, R, z, _max2(lo, zero(lo)), hi, points
        )
    end
    if lo < 0
        result += _pair_integral(
            _opposite(q), op, quad, C, R, z, lo, _min2(hi, zero(hi)), points
        )
    end
    return result
end
_opposite(::_Density) = _Density()
_opposite(::_Below) = _Above()
_opposite(::_Above) = _Below()

# The density, the CDF and the survival by quadrature. Past `_NEAR_ONE` a
# probability is found from its complement, which keeps the digits that rounding
# towards one loses and keeps the CDF monotone.
const _NEAR_ONE = 0.99

function _complemented(q, allowed::Bool, d, z, points)
    allowed || return _law_integral(q, d, z, points)
    side = _law_side(d, primal(z), points)
    if side != (q isa _Below ? 1 : -1)
        p = _law_integral(q, d, z, points)
        primal(p) > _NEAR_ONE || return p
    end
    return 1 - _law_integral(_opposite(q), d, z, points)
end

# Whether the point or an end of the support is `NaN`.
_is_unknown(d, z) = isnan(z) || isnan(minimum(d)) || isnan(maximum(d))
# Whether nothing of `d` is at or below `z`. A law whose every part has a point
# mass has one at its lower end.
_is_below(d, z) = z < minimum(d) || z == minimum(d) && !_hides_masses(d)

function _numeric_pdf(d, z::Real, points = _law_points(d, typeof(z)))
    S = _quad_eltype(d, z)
    _is_unknown(d, z) && return convert(S, NaN)
    (_is_below(d, z) || z >= maximum(d)) && return zero(S)
    f = _law_integral(_Density(), d, z, points)
    return _narrow(S, max(f, zero(f)))
end

function _numeric_cdf(d, z::Real, points = _law_points(d, typeof(z)))
    S = _quad_eltype(d, z)
    _is_unknown(d, z) && return convert(S, NaN)
    _is_below(d, z) && return zero(S)
    z >= maximum(d) && return _occ_as(S, occurrence_probability(d))
    p = _complemented(_Below(), _survives(d), d, z, points)
    return _narrow(S, clamp(p, zero(p), one(p)))
end

function _numeric_ccdf(d, z::Real, points = _law_points(d, typeof(z)))
    S = _quad_eltype(d, z)
    _is_unknown(d, z) && return convert(S, NaN)
    _is_below(d, z) && return one(S)
    z >= maximum(d) && return zero(S)
    p = _complemented(_Above(), true, d, z, points)
    return _narrow(S, clamp(p, zero(p), one(p)))
end

# Whether the survival of `d` can be found directly: by a mixed fold
# (mixed_fold.jl), or by quadrature when both components are proper laws with a
# survival of their own. The survival of any other law is `1 - cdf`.
_survives(d) = _survives(_mixed_slot(d), d)
function _survives(::Nothing, d)
    _, C, R = _pair(d)
    return _has_survival(C) && _has_survival(R)
end

_ccdf_route(d, z) = _mixed_ccdf(_mixed_slot(d), d, z)

_route_ccdf(d, z) = _survives(d) ? _ccdf_route(d, z) : 1 - _cdf_route(d, z)

function _route_logcdf(d, z)
    p = _cdf_route(d, z)
    primal(p) > _NEAR_ONE && _survives(d) && return log1p(-_ccdf_route(d, z))
    return _log_at(logcdf_ad_safe, d, z, float(p))
end

function _route_logccdf(d, z)
    p = _route_ccdf(d, z)
    primal(p) > _NEAR_ONE && return log1p(-_cdf_route(d, z))
    return _log_at(logccdf_ad_safe, d, z, float(p))
end
# The log of the value `p` of a quantity at `z`. `f` is the log of the same
# quantity of a part, for a law that can go on from there where `p` underflows.
_log_at(f, d, z, p) = p <= 0 ? oftype(p, -Inf) : log(p)

# ---------------------------------------------------------------------------
# The expectation of a function
# ---------------------------------------------------------------------------

# `E[g(X)]` as the sum of `X` and a component that is everywhere, with `g` for
# its kernel. `points` are places between which `g` changes, as the mesh points
# of a component are for its CDF, and `NaN` where there are none.
struct _Expected{G} <: _Quantity
    g::G
end
_kernel(q::_Expected, op, R, t, r) = q.g(t)
_saturated(::_Expected, R, above::Bool) = 0.0
struct _Everywhere end
Base.minimum(::_Everywhere) = -Inf
Base.maximum(::_Everywhere) = Inf

# A law that is not a `Distribution` need only have a differentiable density.
# Its masses are found on primal values. The derivative of the one by a rough
# end is that of the power law through the density at two points, and that of
# the mass beyond the cut of an infinite end is negligible.
function _end_mass(q::_Expected, C, side, near, t)
    C isa UnivariateDistribution && return _mass_between(C, side, near, t)
    u = side * (t - near)
    f(v) = pdf_ad_safe(C, near + side * v)
    law = u * f(u) / (1 + log(f(2 * u) / f(u)) / log(2))
    return law * _primal_ratio(C, side, near, t, law)
end
function _tail_mass(q::_Expected, C, side, t)
    C isa UnivariateDistribution &&
        return side > 0 ? cdf_ad_safe(C, t) : _mass_above(C, t)
    return _primal_tail(C, side, t)
end
@noinline _primal_ratio(C, side, near, t, law) = Float64(
    _mass_between(_primal_law(C), side, primal(near), primal(t)) /
        primal(law)
)
@noinline _primal_tail(C, side, t) = Float64(
    side > 0 ? cdf(_primal_law(C), primal(t)) :
        _mass_above(_primal_law(C), primal(t))
)

function _expectation(g::G, X, points::_MeshPoints{Float64}) where {G}
    x = _expectation_points(X, points)
    return _pair_integral(
        _Expected(g), _Sum(), _fine_rule, X, _Everywhere(), 0.0,
        _lower(X), _upper(X), x
    )
end
@noinline function _expectation_points(X, points)
    xs = _integral_parts(X)
    _is_whole(xs) || return _SplitPoints(
        [_whole_expectation_points(x, points) for (_, x) in xs]
    )
    return _whole_expectation_points(X, points)
end
function _whole_expectation_points(law, points)
    X = _between_masses(law)
    x = _mesh_points(X, Float64)
    none = (Inf, Inf)
    return _PairPoints{Float64}(
        # The other component is `r = -t`.
        x, map(-, reverse(points)), _mesh_powers(X, x), none,
        _peak_powers(X, x), none
    )
end
const _NO_POINTS = map(_ -> NaN, _MESH_LEVELS)
