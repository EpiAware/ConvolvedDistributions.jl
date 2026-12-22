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

(1.388955, 0.122032)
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

# `∫ G(c + side * u) du` over `u > 0` within the support, and twice the
# integral of `u` times it, for a tail probability `G`. Up to about the quartile the
# panels are linear in `u`, and beyond it in `log(u)`, where a power law is an
# exponential.
function _tail_moments(G::F, d, c, side, squared::Bool) where {F}
    near, far, order = _tail_edges(d, c, side)
    stop = side > 0 ? maximum(d) : minimum(d)
    # A finite end of the support stays live, so that a moving truncation point
    # has its derivative.
    finite = isfinite(primal(stop))
    g(u) = G(c + side * u)
    m1 = m2 = zero(g(_fixed(near, 1)))
    for i in 1:(length(near) - 1)
        a, b = _fixed(near, i), _fixed(near, i + 1)
        m1 += gl_integrate(g, a, b, _PANEL_GL)
        squared && (m2 += gl_integrate(u -> 2 * u * g(u), a, b, _PANEL_GL))
    end
    n = length(far)
    for i in 1:(n - 1)
        a = _fixed(far, i)
        b = finite && i == n - 1 ? log(side * (stop - c)) : _fixed(far, i + 1)
        p1 = _log_panel(v -> exp(v) * g(exp(v)), a, b)
        p2 = squared ? _log_panel(v -> 2 * exp(2v) * g(exp(v)), a, b) : zero(p1)
        m1 += p1
        m2 += p2
        # Far enough out, nothing further counts.
        !finite && primal(p1) <= eps() * primal(m1) &&
            primal(p2) <= eps() * primal(m2) && break
    end
    # A tail that falls as `u^-order` has no moment of that order or above.
    order <= 1 + 1.0e-6 && (m1 += oftype(m1, Inf))
    squared && order <= 2 + 1.0e-6 && (m2 += oftype(m2, Inf))
    return m1, m2
end
_log_panel(f::F, a, b) where {F} = gl_integrate(f, promote(a, b)..., _PANEL_GL)

# Panel edges for one side of a law, on primal values: distances `u` from `c` up
# to about the quartile, then `log(u)` out to the end of the support or to where
# the tail underflows. Also the power of `u` the tail falls by there, `Inf` for
# a bounded side.
@noinline function _tail_edges(d, c::Float64, side::Int)
    pd = _primal_law(d)
    stop = side * (Float64(side > 0 ? maximum(pd) : minimum(pd)) - c)
    stop > 0 || return [0.0], Float64[], Inf
    points = _mesh_points(pd, Float64)
    distances = _ordered(map(x -> side * (x - c), points), side > 0)
    kinks = sort!(Float64[side * (k - c) for k in _kinks(pd)])
    # Halfway to the end, or one, for a law with no such quartile.
    quartile = distances[8]
    0 < quartile < stop || (quartile = isfinite(stop) ? stop / 2 : 1.0)
    near = _edges(distances, distances, kinks, 0.0, quartile)
    order = Inf
    if !isfinite(stop)
        u1, stop = map(l -> _tail_distance(pd, c, side, l), (-400.0, -690.0))
        # A tail so heavy that these overflow has no mean.
        isfinite(stop) || return near, Float64[], 0.0
        # A tail probability that rounds to zero early puts both at that point,
        # and the outermost mesh points say how the tail falls before it.
        order = u1 < 0.999 * stop ? _tail_order(pd, c, side, u1, stop) :
            log(1.0e-6 / _CONVOLVED_TAIL) / log(distances[13] / distances[12])
    end
    stop > quartile || return near, Float64[], order
    logs = map(u -> u > 0 ? log(u) : NaN, distances)
    log_kinks = Float64[log(k) for k in kinks if k > 0]
    far = _edges(logs, logs, log_kinks, log(quartile), log(stop), _LOG_PANEL)
    return near, far, order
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
    isfinite(hi) || (hi = _tail_distance(pd, 0, 1, -90.0))
    return Int(lo), Int(hi)
end
