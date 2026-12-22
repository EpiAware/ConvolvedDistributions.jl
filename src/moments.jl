# Means and variances of components, by integration where Distributions.jl has
# no closed form.
#
# About any point `c`, for `X` with CDF `F` and survival `S`,
#   E[X - c]     = ∫_c^∞ S(x) dx           - ∫_{-∞}^c F(x) dx
#   E[(X - c)^2] = 2 ∫_c^∞ (x - c) S(x) dx + 2 ∫_{-∞}^c (c - x) F(x) dx.
# Unlike an integral of the density this holds for a law with point masses, as
# `censored` laws have, and it needs only a `cdf`.

@doc raw"""
    component_moment(mean, d)
    component_moment(var, d)

The mean or variance of `d`: its own method where it has one, and otherwise the
moment by integration of its `cdf` and `ccdf`.

`Distributions.jl` has no `mean` or `var` for most truncated and censored laws.
The moments of [`convolved`](@ref), [`difference`](@ref), [`product`](@ref) and
[`compound`](@ref) laws use this for each component.
A moment that diverges is `Inf`.

A law that is not a `Distribution` needs `cdf`, `logccdf`, `minimum` and
`maximum`, unless it has the moment itself.

# Arguments
- `mean` or `var`: the moment, given as the function.
- `d`: a univariate distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: component_moment

d = truncated(LogNormal(0.5, 0.4); upper = 2.0)
round.((component_moment(mean, d), component_moment(var, d)); digits = 6)

# output

(1.415788, 0.123106)
```

See also: [`convolved`](@ref)
"""
function component_moment(f::Union{typeof(mean), typeof(var)}, d)
    _has_moment(f, d) && return f(d)
    m1, m2, c = _integrated_moments(f, d)
    return f === mean ? c + m1 : m2 - m1^2
end

# Whether `f(d)` works. A wrapper has its own method but asks the law inside.
_has_moment(f, d) = _has_own_method(f, d)
_has_moment(f, d::UnivariateMixture) =
    all(c -> _has_moment(f, c), Distributions.components(d)) &&
    (f === mean || _has_moment(mean, d))
_has_moment(f, d::Distributions.AffineDistribution) = _has_moment(f, d.ρ)
_has_moment(f, d::Distributions.Censored) =
    _has_moment(f, truncated(d.uncensored, d.lower, d.upper))

# `(E[X - c], E[(X - c)^2], c)` about the median `c`, a primal constant. The
# second is zero when only the mean is asked for.
function _integrated_moments(f, d)
    if d isa DiscreteUnivariateDistribution
        return _summed_moments(f, d)
    end
    c = Float64(_window_quantile(d, 0.5))
    squared = f === var
    up, up2 = _tail_moments(x -> _survival(d, x), d, c, 1, squared)
    down, down2 = _tail_moments(x -> cdf_ad_safe(d, x), d, c, -1, squared)
    return up - down, up2 + down2, c
end

# `∫ G(c + side * u) du` over `u > 0` within the support, and twice the integral
# of `u` times it, for a tail probability `G`.
function _tail_moments(G::F, d, c, side, squared::Bool) where {F}
    near, far, order = _tail_edges(d, c, side)
    stop = side > 0 ? maximum(d) : minimum(d)
    # The end of the support is live, so that a moving truncation point has its
    # derivative.
    finite = isfinite(primal(stop))
    u_end = finite ? side * (stop - c) : last(isempty(far) ? near : far)
    g(u) = G(c + side * u)
    g2(u) = 2 * u * G(c + side * u)
    m1 = _over_edges(g, near, isempty(far) ? u_end : last(near))
    m2 = squared ? _over_edges(g2, near, isempty(far) ? u_end : last(near)) :
        zero(m1)
    if !isempty(far)
        logs = [log(last(near)); log.(far)]
        v_end = finite ? log(u_end) : last(logs)
        m1 += _over_edges(v -> exp(v) * g(exp(v)), logs, v_end)
        squared &&
            (m2 += _over_edges(v -> exp(v) * g2(exp(v)), logs, v_end))
    end
    # A tail `u^-order` has no moment of that order or above.
    order <= 1 && (m1 += oftype(m1, Inf))
    squared && order <= 2 && (m2 += oftype(m2, Inf))
    return m1, m2
end

# `f` over consecutive panels, with the last edge replaced by `stop`.
function _over_edges(f::F, edges, stop) where {F}
    n = length(edges)
    n < 2 && return zero(f(first(edges)) * stop)
    acc = gl_integrate(f, edges[1], n == 2 ? stop : edges[2], _PANEL_GL)
    for i in 2:(n - 1)
        acc += gl_integrate(
            f, edges[i], i == n - 1 ? stop : edges[i + 1], _PANEL_GL
        )
    end
    return acc
end

# Log tail probabilities whose quantiles are the panel edges far out, where a
# heavy tail can still hold most of a variance.
const _DEEP_LEVELS = (-28.0, -40.0, -60.0, -90.0, -140.0, -220.0, -400.0, -690.0)

# Panel edges on the distance `u` from `c` for one side of a law, on primal
# values: those of the bulk, those far out on the log scale, and the order of
# the power law the tail ends in (`Inf` for a lighter one).
@noinline function _tail_edges(d, c::Float64, side::Int)
    pd = _primal_law(d)
    points = _mesh_points(pd, Float64)
    stop = side * (Float64(side > 0 ? maximum(pd) : minimum(pd)) - c)
    distances = _ordered(map(x -> side * (x - c), points), side > 0)
    distances = map(u -> u > 0 ? u : NaN, distances)
    kinks = sort!(Float64[side * (k - c) for k in _kinks(pd)])
    bulk = min(stop, _finite_ends(distances)[2])
    isnan(bulk) && (bulk = isfinite(stop) ? stop : 1.0)
    near = bulk > 0 ? _edges(distances, distances, kinks, 0.0, bulk) : [0.0]
    far = Float64[]
    if isfinite(stop)
        # A bounded side needs only panels that grow with the distance.
        n = bulk > 0 ? ceil(Int, log(stop / bulk) / _LOG_PANEL) : 0
        append!(far, (bulk * (stop / bulk)^(i / n) for i in 1:n))
        return near, far, Inf
    end
    for level in _DEEP_LEVELS
        u = _tail_distance(pd, c, side, level)
        u > last(isempty(far) ? near : far) || continue
        isfinite(u) || break
        push!(far, u)
    end
    length(far) >= 2 || return near, far, Inf
    return near, far, _tail_order(pd, c, side, far[end - 1], far[end])
end

# A law seen through the log survival the quadrature uses, which is accurate
# further out than some `logccdf` methods.
struct _SurvivalView{D}
    d::D
end
Base.minimum(v::_SurvivalView) = minimum(v.d)
Base.maximum(v::_SurvivalView) = maximum(v.d)
Distributions.logccdf(v::_SurvivalView, x::Real) = _log_survival(v.d, x)

# The distance at which the log of the tail probability falls to `level`.
function _tail_distance(d, c, side, level)
    side < 0 && return c - cdf_bracket_quantile(d, exp(level))
    return cdf_bracket_quantile(_SurvivalView(d), level; tail = :logccdf) - c
end

# The power of the distance that the tail falls by between `u1` and `u2`.
function _tail_order(d, c, side, u1, u2)
    logtail(u) = Float64(
        side > 0 ? _log_survival(d, c + u) : logcdf_ad_safe(d, c - u)
    )
    return (logtail(u1) - logtail(u2)) / log(u2 / u1)
end

# A law on the integers is summed over them.
function _summed_moments(f, d)
    _component_support(typeof(d)) === Discrete || throw(
        ArgumentError(
            "$(nameof(typeof(f))) of $(typeof(d)) has no method, and it is " *
                "only summed for a discrete law on the integers"
        )
    )
    lo, hi = _sum_range(d)
    c = Float64(_window_quantile(d, 0.5))
    m1 = _lattice_sum(k -> (k - c) * pdf_ad_safe(d, k), lo, hi)
    m2 = _lattice_sum(k -> (k - c)^2 * pdf_ad_safe(d, k), lo, hi)
    return m1, m2, c
end
@noinline function _sum_range(d)
    pd = _primal_law(d)
    lo, hi = minimum(pd), maximum(pd)
    isfinite(lo) || (lo = cdf_bracket_quantile(pd, exp(-90.0)))
    isfinite(hi) || (hi = cdf_bracket_quantile(pd, -90.0; tail = :logccdf))
    return Int(lo), Int(hi)
end
