# Closed-form convolution CDF and density for a distribution convolved
# with a `Uniform` window, ported from CensoredDistributions'
# `primarycensored_cdf.jl` (derivation and validation against the
# primarycensored R package documented there). Each family supplies only
# its partial expectation, `partial_expectation` below; the shared
# arithmetic is `uniform_window_cdf`.

# Survival function for the tail arithmetic. `ccdf_ad_safe(::Gamma)` has a 1e-16
# absolute floor that zeroes the far upper tail, so a `Gamma` reads it from the
# accurate `logccdf_ad_safe`; every other family's `ccdf_ad_safe` is accurate in
# the tail and is kept (the generic `logccdf` of some, such as `LogLogistic`,
# is `log(1 - cdf)` and would lose it).
_survival(component, t) = ccdf_ad_safe(component, t)
_survival(component::Gamma, t) = exp(logccdf_ad_safe(component, t))

@doc "

    uniform_window_cdf(component, window, x, partial_expectation)

CDF of `component + window` at `x` for a `Uniform` `window`, given
`partial_expectation(t) = ∫₀ᵗ u f(u) du` for `component`. Derived by
integration by parts:
``F_S(x) = (h F(h) - l F(l) - (M(h) - M(l))) / w``
with ``h = x - a``, ``l = \\max(h - w, \\min(\\mathrm{component}))``, `w`
the window width.

Public so a downstream package can add a family without re-deriving the
algebra: supply [`partial_expectation`](@ref) and call this from a
[`convolved_cdf`](@ref) method.

# Arguments
- `component`: The non-`Uniform` distribution.
- `window`: The `Uniform` window distribution.
- `x`: Evaluation point.
- `partial_expectation`: `t -> ∫₀ᵗ u f(u) du` for `component`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

component = Gamma(2.0, 1.5)
k, θ = shape(component), scale(component)
partial_expectation = t -> k * θ * cdf(Gamma(k + 1, θ), t)
ConvolvedDistributions.uniform_window_cdf(
    component, Uniform(0.0, 2.0), 3.0, partial_expectation)

# output

0.37917161164465396
```
"
function uniform_window_cdf(
        component::UnivariateDistribution,
        window::Uniform, x::Real, partial_expectation::F
    ) where {F}
    a = minimum(window)
    w = maximum(window) - a
    dmin = minimum(component)
    h = x - a
    # Result type predicted from both components and `x`, then
    # converted rather than asserted: the boundary branch below builds
    # its zero from a constant, and a ReverseDiff tracked real detaches
    # from its tape on a constant, so the branch types differ even
    # though the values agree (commit 640c2c2).
    T = promote_type(float(typeof(x)), partype(component), partype(window))
    h <= dmin && return zero(T)
    isinf(h) && return one(T)
    l = max(h - w, dmin)
    F_h = cdf_ad_safe(component, h)
    val = if l > dmin && _narrow_window(h, w)
        _window_mean(u -> cdf_ad_safe(component, u), l, h)
    elseif l > dmin
        F_l = cdf_ad_safe(component, l)
        _uniform_window_ibp(
            h, l, F_h, F_l,
            _partial_expectation_at(partial_expectation, h, F_h),
            _partial_expectation_at(partial_expectation, l, F_l), w
        )
    else
        _uw_clipped_mass(partial_expectation, h, F_h, w)
    end
    return convert(T, clamp(val, zero(val), one(val)))::T
end

@doc "

    uniform_window_cdf(component, window, xs::AbstractVector,
        pe = partial_expectation(component))

[`uniform_window_cdf`](@ref) at each point of `xs`, returning a vector the
same length as `xs`.

Each point needs the component CDF at both ends of its window, `h = x - a`
and `l = h - w`. When the lower end of a point is the upper end of the point
before it, as on a grid of boundaries spaced by the window width `w`, that
CDF is reused rather than evaluated again, so a regular grid costs one
component CDF per point instead of two. Every value equals the scalar
method's. Pass `xs` in ascending order to share the evaluations.

Sharing the evaluations between adjacent windows follows Jessica Cox's
WrenOpt in JuliaBayes/Wren.jl.

# Arguments
- `component`: The non-`Uniform` distribution.
- `window`: The `Uniform` window distribution.
- `xs`: Evaluation points.
- `pe`: `t -> ∫₀ᵗ u f(u) du` for `component`; defaults to
  [`partial_expectation`](@ref)`(component)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

component = Gamma(2.0, 1.5)
xs = [1.0, 2.0, 3.0]
ConvolvedDistributions.uniform_window_cdf(component, Uniform(0.0, 1.0), xs) ==
    [ConvolvedDistributions.uniform_window_cdf(
        component, Uniform(0.0, 1.0), x,
        ConvolvedDistributions.partial_expectation(component)) for x in xs]

# output

true
```
"
function uniform_window_cdf(
        component::UnivariateDistribution, window::Uniform,
        xs::AbstractVector{<:Real},
        pe::F = partial_expectation(component)
    ) where {F}
    a = minimum(window)
    w = maximum(window) - a
    dmin = minimum(component)
    T = promote_type(float(eltype(xs)), partype(component), partype(window))
    out = Vector{T}(undef, length(xs))
    # A plain loop rather than `findfirst` with a closure: a closure holding
    # constant data next to the active law is rejected by strict Enzyme.
    i0 = 0
    for (j, x) in enumerate(xs)
        if dmin < x - a < Inf
            i0 = j
            break
        end
    end
    if i0 == 0
        for (j, x) in enumerate(xs)
            out[j] = x - a <= dmin ? zero(T) : one(T)
        end
        return out
    end
    # The upper end and CDF of the last evaluated point, typed by a real
    # evaluation so a tracked AD value is never converted, and reused when a
    # later point needs the CDF at the same place.
    x0 = xs[firstindex(xs) + i0 - 1]
    h_prev = primal(x0 - a)
    F_prev = cdf_ad_safe(component, x0 - a)
    for (j, x) in enumerate(xs)
        h = x - a
        if h <= dmin
            out[j] = zero(T)
            continue
        elseif isinf(h)
            out[j] = one(T)
            continue
        end
        F_h = primal(h) == h_prev ? F_prev : cdf_ad_safe(component, h)
        val = _uw_cdf_shared(component, pe, h, w, dmin, F_h, h_prev, F_prev)
        out[j] = convert(T, clamp(val, zero(val), one(val)))::T
        h_prev = primal(h)
        F_prev = F_h
    end
    return out
end

# The unclamped `uniform_window_cdf` value at `h = x - a` given `F_h`, taking
# the CDF at the lower end `l` from `F_prev` when `l` is `h_prev`. The same
# branches, in the same order, as the scalar method.
@inline function _uw_cdf_shared(component, pe, h, w, dmin, F_h, h_prev, F_prev)
    l = max(h - w, dmin)
    if l > dmin && _narrow_window(h, w)
        return _window_mean(u -> cdf_ad_safe(component, u), l, h)
    elseif l > dmin
        F_l = primal(l) == h_prev ? F_prev : cdf_ad_safe(component, l)
        return _uniform_window_ibp(
            h, l, F_h, F_l,
            _partial_expectation_at(pe, h, F_h),
            _partial_expectation_at(pe, l, F_l), w
        )
    end
    return _uw_clipped_mass(pe, h, F_h, w)
end

# `∫ₗʰ u f(u) du` as a difference of partial expectations. For a heavy tail the
# upper ones are about the size of the mean, which can be many orders of
# magnitude more than `h`, and their difference is lost to rounding. The lower
# ones are at most `h`, but lose the far tail of a light-tailed law. Each
# difference is weighted by the square of the other's terms, so the error is
# that of the smaller. A mean that overflows is held at a finite size.
function _expectation_between(
        component, pe::F, upe::G, l, h, F_l, F_h
    ) where {F, G}
    M_l = _partial_expectation_at(pe, l, F_l)
    M_h = _partial_expectation_at(pe, h, F_h)
    N_l, N_h = _held_finite(upe(l)), _held_finite(upe(h))
    lower, upper = M_h^2, N_l^2
    weight = upper / (lower + upper)
    return weight * (M_h - M_l) + (1 - weight) * (N_l - N_h)
end
# The incomplete beta behind the lower one loses more than that by a shape of 1.
_expectation_between(::LogLogistic, pe, upe, l, h, F_l, F_h) = upe(l) - upe(h)
_held_finite(x) = min(x, floatmax(typeof(primal(x)))^(1 // 4))

# A window much narrower than the delay it sits on: the integration by parts
# subtracts two terms of size `h F(h)` to leave `w F`, so the rounding error
# of the difference grows like `h / w`. The mean of `F` over the window is the
# same quantity, and a short Gauss-Legendre rule gives it with no
# cancellation. The ratio is the one primarycensored switches at.
const _NARROW_WINDOW_RATIO = 1.0e6
const _NARROW_WINDOW_GL = _GL(8)

@inline _narrow_window(h, w) = primal(h) > _NARROW_WINDOW_RATIO * primal(w)

# Mean of `f` over `[l, h]` by the fixed rule above.
function _window_mean(f::F, l, h) where {F}
    mid, half = (l + h) / 2, (h - l) / 2
    return _gl_reduce(s -> f(mid + half * s), _NARROW_WINDOW_GL) / 2
end

# `(h F(h) - M(h)) / w` for a window clipped at the support edge, where `M`
# is the partial expectation: the mass the window puts below `h`.
@inline function _uw_clipped_mass(pe, h, F_h, w)
    return (h * F_h - _partial_expectation_at(pe, h, F_h)) / w
end

@doc "

    partial_expectation(component)

The partial first moment ``t \\mapsto \\int_0^t u f(u) \\, \\mathrm{d}u``
for `component`, as a closure over its parameters. The extension point
[`uniform_window_cdf`](@ref) needs: a downstream family adds its own
Uniform-window closed form by defining a method here and calling
`uniform_window_cdf(component, window, x, partial_expectation(component))`
from a [`convolved_cdf`](@ref) method. A family that also wants
[`convolved_ccdf`](@ref)/`convolved_logccdf` closed forms adds the
survival-side companion, [`upper_partial_expectation`](@ref), too.

# Arguments
- `component`: The distribution whose partial first moment is wanted.

# Returns
- A function `t -> ∫₀ᵗ u f(u) du` closing over the parameters of `component`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

pe = ConvolvedDistributions.partial_expectation(Exponential(2.0))
pe(1.0)

# output

0.18040802086209973
```
"
function partial_expectation end

# Recursion P(k+1, y) = P(k, y) - y^k e^{-y}/Γ(k+1) keeps this to one
# regularised-incomplete-gamma call per endpoint rather than two.
# Computed in log space: `gamma(k+1)` overflows before `loggamma(k+1)`
# does, so this stays finite (and correctly underflows to `0`) for
# shapes where the linear-space product would hit `Inf * 0`.
#
# A callable struct rather than a closure so `uniform_window_cdf` can hand it
# the CDF value it has already computed at the same point: `(g)(t, F)` reuses
# `F = cdf(component, t)` instead of evaluating the incomplete gamma a second
# time, and `(g)(t)` computes it, so the public one-argument contract holds.
struct _GammaPartialExpectation{C <: Gamma, L <: Real}
    component::C
    log_g::L
end

function (g::_GammaPartialExpectation)(t, F)
    k, θ = shape(g.component), scale(g.component)
    y = t / θ
    rem = exp(k * log(y) - y - g.log_g)
    return k * θ * (F - rem)
end

function (g::_GammaPartialExpectation)(t)
    return g(t, cdf_ad_safe(g.component, t))
end

function partial_expectation(component::Gamma)
    return _GammaPartialExpectation(
        component, SpecialFunctions.loggamma(shape(component) + 1)
    )
end

# `partial_expectation(pe)(t)` given `F = cdf(component, t)` the caller has
# already computed: only the Gamma form can use it, any other closure
# recomputes what it needs.
@inline _partial_expectation_at(pe, t, F) = pe(t)
@inline _partial_expectation_at(pe::_GammaPartialExpectation, t, F) = pe(t, F)

# The mass a clipped window puts below `h` for a `Gamma`, `θ E[(y - T)+] / w`
# with `y = h / θ`. For `y <= 1` it is summed as a series, which keeps the
# lower tail free of the cancellation between `h F(h)` and `M(h)`:
# `y^(k+1) / Γ(k+2) * Σ_j (-y)^j / j! * k (k+1) / ((k+j) (k+j+1))`.
const _GAMMA_LOWER_TERMS = 20

function _gamma_lower_series(k, y)
    term = one(y)
    acc = one(y)
    for j in 1:_GAMMA_LOWER_TERMS
        term *= -y / j
        acc += term * (k / (k + j)) * ((k + 1) / (k + j + 1))
    end
    return acc
end

function _gamma_lower_logmass(g::_GammaPartialExpectation, h, w)
    k, θ = shape(g.component), scale(g.component)
    y = h / θ
    return log(θ) + (k + 1) * log(y) - SpecialFunctions.loggamma(k + 2) +
        log(_gamma_lower_series(k, y)) - log(w)
end

@inline function _uw_clipped_mass(g::_GammaPartialExpectation, h, F_h, w)
    if primal(h) / primal(scale(g.component)) <= 1
        return exp(_gamma_lower_logmass(g, h, w))
    end
    return (h * F_h - g(h, F_h)) / w
end

# The partial expectation is the mean times the CDF of the
# parameter-shifted LogNormal(μ + σ², σ).
partial_expectation(component::LogNormal) =
    _lognormal_expectation(component, cdf_ad_safe, logcdf_ad_safe)

function _lognormal_expectation(
        component::LogNormal, prob::F, logprob::G
    ) where {F, G}
    μ, σ = meanlogx(component), stdlogx(component)
    shifted = LogNormal(μ + σ^2, σ)
    return _mean_times(μ + σ^2 / 2, shifted, prob, logprob)
end

# A probability of `law` times a mean given by its log. A heavy tail has a mean
# that overflows (a `LogNormal` from σ of about 38), where the probability
# underflows. From well before that the product is taken in logs, a form that is
# always right but takes twice as long. A product that itself overflows stays
# just finite, as a reverse pass would multiply its infinity by zero.
function _mean_times(log_m, law, prob::F, logprob::G) where {F, G}
    largest = log(floatmax(float(typeof(primal(log_m))))) - 1
    in_logs = primal(log_m) > 0.7 * largest
    m = in_logs ? one(log_m) : exp(log_m)
    return t -> in_logs ? exp(min(log_m + logprob(law, t), largest)) :
        m * prob(law, t)
end

# g(t) = γ(1 + 1/k, (t/λ)^k), the lower incomplete gamma function via
# its regularised form γ(a, z) = Γ(a) P(a, z), read off a unit-scale Gamma.
function partial_expectation(component::Weibull)
    k, λ = shape(component), scale(component)
    below = _weibull_expectation(k, λ, cdf_ad_safe, logcdf_ad_safe)
    return t -> t <= 0 ? zero(float(t)) : below((t / λ)^k)
end
function _weibull_expectation(k, λ, prob::F, logprob::G) where {F, G}
    s = 1 + inv(k)
    log_m = log(λ) + SpecialFunctions.loggamma(s)
    return _mean_times(log_m, Gamma(s, one(s)), prob, logprob)
end

function partial_expectation(component::Exponential)
    θ = scale(component)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(θ))
        t <= 0 && return zero(T)
        y = t / θ
        val = if primal(y) < 1.0e-4
            θ * y^2 * (T(0.5) - y / 3 + y^2 / 8 - y^3 / 30 + y^4 / 144)
        else
            θ * (-expm1(-y) - y * exp(-y))
        end
        return convert(T, val)
    end
end

function partial_expectation(component::Normal)
    μ, σ = mean(component), std(component)
    σ2 = σ^2
    return function (t)
        T = promote_type(float(typeof(t)), typeof(μ), typeof(σ))
        t == -Inf && return zero(T)
        t == Inf && return convert(T, μ)
        return convert(T, μ * cdf(component, t) - σ2 * pdf(component, t))
    end
end

function partial_expectation(component::Beta)
    α, β = component.α, component.β
    m = α / (α + β)
    shifted = Beta(α + 1, β; check_args = false)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(m))
        t <= 0 && return zero(T)
        t >= 1 && return convert(T, m)
        return convert(T, m * cdf_ad_safe(shifted, t))
    end
end

function partial_expectation(component::Erlang)
    g = Gamma(
        oftype(float(scale(component)), shape(component)), scale(component);
        check_args = false
    )
    return partial_expectation(g)
end

function partial_expectation(component::Chisq)
    g = Gamma(
        dof(component) / 2, oftype(float(dof(component)), 2); check_args = false
    )
    return partial_expectation(g)
end

function partial_expectation(component::Uniform)
    c, hi = minimum(component), maximum(component)
    w = hi - c
    m = (c + hi) / 2
    return function (t)
        T = promote_type(float(typeof(t)), typeof(c), typeof(hi))
        t <= c && return zero(T)
        t >= hi && return convert(T, m)
        return convert(T, (t - c) * (t + c) / (2 * w))
    end
end

function partial_expectation(component::InverseGamma)
    α, θ = shape(component), scale(component)
    primal(α) > 1 || throw(
        DomainError(α, "partial_expectation(::InverseGamma) requires shape > 1")
    )
    m = θ / (α - 1)
    inv_g = Gamma(α - 1, inv(θ); check_args = false)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(α), typeof(θ))
        t <= 0 && return zero(T)
        return convert(T, m * ccdf_ad_safe(inv_g, inv(t)))
    end
end

# `LogLogistic(α, β)` (needs β > 1, a finite mean `m`). With
# ``z = F(t) = (t/α)^β / (1 + (t/α)^β)`` the substitution
# ``u = α (w/(1-w))^{1/β}`` gives ``∫₀ᵗ u f(u) du = m · I_z(1 + 1/β, 1 - 1/β)``:
# the mean times the `Beta(1 + 1/β, 1 - 1/β)` CDF at the component's own CDF.
function partial_expectation(component::LogLogistic)
    β = _window_shape(component)
    primal(β) > 1 || throw(
        DomainError(β, "partial_expectation(::LogLogistic) requires shape > 1")
    )
    m = mean(component)
    b = Beta(1 + inv(β), 1 - inv(β); check_args = false)
    return t -> t <= 0 ? zero(m) : m * cdf_ad_safe(b, cdf_ad_safe(component, t))
end

function partial_expectation(component::Pareto)
    α, xm = shape(component), minimum(component)
    primal(α) > 1 || throw(
        DomainError(α, "partial_expectation(::Pareto) requires shape > 1")
    )
    m = α * xm / (α - 1)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(α), typeof(xm))
        t <= xm && return zero(T)
        return convert(T, m * (one(T) - (xm / t)^(α - 1)))
    end
end

@doc "

    upper_partial_expectation(component)

The upper partial first moment ``t \\mapsto \\int_t^\\infty u f(u)
\\, \\mathrm{d}u`` for `component`, as a closure over its parameters.
The survival-side companion to [`partial_expectation`](@ref) that
[`uniform_window_ccdf`](@ref) needs: computing it as `mean(component) -
partial_expectation(component)(t)` would cancel to nothing in the upper
tail, where both terms approach the mean.

# Arguments
- `component`: The distribution whose upper partial first moment is wanted.

# Returns
- A function `t -> ∫ₜ^∞ u f(u) du` closing over the parameters of `component`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

upe = ConvolvedDistributions.upper_partial_expectation(Exponential(2.0))
upe(1.0)

# output

1.8195919791379003
```
"
function upper_partial_expectation end

# Q(k + 1, y) = Q(k, y) + y^k e^{-y}/Γ(k+1), the survival mirror of the
# recursion `partial_expectation(::Gamma)` uses. A sum of non-negative
# terms, so the thinning tail never cancels against the mean. Built from
# `exp(logccdf_ad_safe(...))`, not linear-space `ccdf_ad_safe(...)`:
# `ccdf_ad_safe(::Gamma)` is `1 - _gamma_cdf(...)`, which loses accuracy
# in exactly the far right tail this recursion exists to stay accurate
# in, while `logccdf_ad_safe(::Gamma)` computes the survival directly and
# stays accurate there. The remainder term is the same log-space
# computation as `partial_expectation(::Gamma)`, for the same reason.
function upper_partial_expectation(component::Gamma)
    k, θ = shape(component), scale(component)
    log_g = SpecialFunctions.loggamma(k + 1)
    return function (t)
        t <= 0 && return k * θ * one(float(t))
        y = t / θ
        rem = exp(k * log(y) - y - log_g)
        return k * θ * (exp(logccdf_ad_safe(component, t)) + rem)
    end
end

upper_partial_expectation(component::LogNormal) =
    _lognormal_expectation(component, ccdf_ad_safe, logccdf_ad_safe)

function upper_partial_expectation(component::Weibull)
    k, λ = shape(component), scale(component)
    above = _weibull_expectation(k, λ, _survival, logccdf_ad_safe)
    return t -> t <= 0 ? λ * SpecialFunctions.gamma(1 + inv(k)) :
        above((t / λ)^k)
end

function upper_partial_expectation(component::Exponential)
    θ = scale(component)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(θ))
        t <= 0 && return convert(T, θ)
        return convert(T, (t + θ) * exp(-t / θ))
    end
end

function upper_partial_expectation(component::Normal)
    μ, σ = mean(component), std(component)
    σ2 = σ^2
    return function (t)
        T = promote_type(float(typeof(t)), typeof(μ), typeof(σ))
        t == -Inf && return convert(T, μ)
        t == Inf && return zero(T)
        return convert(T, μ * ccdf(component, t) + σ2 * pdf(component, t))
    end
end

function upper_partial_expectation(component::Beta)
    α, β = component.α, component.β
    m = α / (α + β)
    shifted = Beta(α + 1, β; check_args = false)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(m))
        t <= 0 && return convert(T, m)
        t >= 1 && return zero(T)
        return convert(T, m * ccdf_ad_safe(shifted, t))
    end
end

function upper_partial_expectation(component::Erlang)
    g = Gamma(
        oftype(float(scale(component)), shape(component)), scale(component);
        check_args = false
    )
    return upper_partial_expectation(g)
end

function upper_partial_expectation(component::Chisq)
    g = Gamma(
        dof(component) / 2, oftype(float(dof(component)), 2); check_args = false
    )
    return upper_partial_expectation(g)
end

function upper_partial_expectation(component::Uniform)
    c, hi = minimum(component), maximum(component)
    w = hi - c
    m = (c + hi) / 2
    return function (t)
        T = promote_type(float(typeof(t)), typeof(c), typeof(hi))
        t <= c && return convert(T, m)
        t >= hi && return zero(T)
        return convert(T, (hi - t) * (hi + t) / (2 * w))
    end
end

function upper_partial_expectation(component::InverseGamma)
    α, θ = shape(component), scale(component)
    primal(α) > 1 || throw(
        DomainError(
            α,
            "upper_partial_expectation(::InverseGamma) requires shape > 1"
        )
    )
    m = θ / (α - 1)
    inv_g = Gamma(α - 1, inv(θ); check_args = false)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(α), typeof(θ))
        t <= 0 && return convert(T, m)
        return convert(T, m * cdf_ad_safe(inv_g, inv(t)))
    end
end

# The survival mirror, via I_z(a, b) = 1 - I_{1-z}(b, a) so the upper tail
# stays accurate once the CDF rounds to one: ``N(t) = m · I_{S(t)}(1 - 1/β, 1 +
# 1/β)``.
function upper_partial_expectation(component::LogLogistic)
    β = _window_shape(component)
    primal(β) > 1 || throw(
        DomainError(
            β,
            "upper_partial_expectation(::LogLogistic) requires shape > 1"
        )
    )
    m = mean(component)
    b = Beta(1 - inv(β), 1 + inv(β); check_args = false)
    return t -> t <= 0 ? m : m * cdf_ad_safe(b, ccdf_ad_safe(component, t))
end

function upper_partial_expectation(component::Pareto)
    α, xm = shape(component), minimum(component)
    primal(α) > 1 || throw(
        DomainError(α, "upper_partial_expectation(::Pareto) requires shape > 1")
    )
    m = α * xm / (α - 1)
    return function (t)
        T = promote_type(float(typeof(t)), typeof(α), typeof(xm))
        t <= xm && return convert(T, m)
        return convert(T, m * (xm / t)^(α - 1))
    end
end

# Canonical base for uniform-window families whose EpiAwareADTools CDF rules
# live on Gamma (Erlang, Chisq).
@inline _uniform_window_base(d) = d
@inline function _uniform_window_base(d::Erlang)
    return Gamma(
        oftype(float(scale(d)), shape(d)), scale(d); check_args = false
    )
end
@inline function _uniform_window_base(d::Chisq)
    return Gamma(dof(d) / 2, oftype(float(dof(d)), 2); check_args = false)
end

# Integrated CDF K_1(t) = ∫_{x_m}^t F(u) du for Pareto, finite for all alpha > 0
# and smooth at alpha = 1 via _exp_rel_expm1.
function _pareto_k1(xm::Real, α::Real, t::Real)
    T = promote_type(float(typeof(t)), typeof(xm), typeof(α))
    t <= xm && return zero(T)
    ℓ = log(t / xm)
    return convert(T, xm * (expm1(ℓ) - ℓ * _exp_rel_expm1(-(α - 1) * ℓ)))
end

function _pareto_uniform_cdf(comp::Pareto, window::Uniform, x::Real)
    a = minimum(window)
    w = maximum(window) - a
    xm = minimum(comp)
    α = shape(comp)
    h = x - a
    T = promote_type(float(typeof(x)), partype(comp), partype(window))
    h <= xm && return zero(T)
    isinf(h) && return one(T)
    # Far out the two integrals below are of size `h`, and lose the difference.
    if h - w > xm && cdf(comp, h) > oftype(float(h), 0.5)
        p = _pareto_uniform_ccdf(comp, window, x)
        return convert(T, one(p) - p)::T
    end
    l = max(h - w, xm)
    val = (_pareto_k1(xm, α, h) - _pareto_k1(xm, α, l)) / w
    return convert(T, clamp(val, zero(val), one(val)))::T
end

# The integral of the survival over the window, as `h S(h) log(h / l)` times
# `expm1(v) / v` at `v = (α - 1) log(h / l)`. It is exact for all `α > 0`, where
# the difference of two integrated survivals is of size `1 / (α - 1)`.
function _pareto_uniform_ccdf(comp::Pareto, window::Uniform, x::Real)
    a = minimum(window)
    w = maximum(window) - a
    xm = minimum(comp)
    α = shape(comp)
    h = x - a
    T = promote_type(float(typeof(x)), partype(comp), partype(window))
    h <= xm && return one(T)
    isinf(h) && return zero(T)
    l = h - w
    if l <= xm
        p = _pareto_uniform_cdf(comp, window, x)
        return convert(T, one(p) - p)::T
    end
    # `log1p`, as a narrow window has `h / l` close to one.
    ratio = log1p(w / l)
    S_h = exp(-α * log(h / xm))
    val = h * S_h * ratio * _exp_rel_expm1((α - 1) * ratio) / w
    return convert(T, clamp(val, zero(val), one(val)))::T
end

function _invgamma_uniform_cdf(comp::InverseGamma, window::Uniform, x::Real)
    a = minimum(window)
    w = maximum(window) - a
    h = x - a
    T = promote_type(float(typeof(x)), partype(comp), partype(window))
    h <= 0 && return zero(T)
    isinf(h) && return one(T)
    l = max(h - w, zero(h))
    α, θ = shape(comp), scale(comp)
    inv_g = Gamma(α, inv(θ); check_args = false)
    m = θ / (α - 1)
    inv_gm1 = Gamma(α - 1, inv(θ); check_args = false)
    if _narrow_window(h, w)
        val = _window_mean(u -> ccdf_ad_safe(inv_g, inv(u)), l, h)
        return convert(T, clamp(val, zero(val), one(val)))::T
    end
    F_h = ccdf_ad_safe(inv_g, inv(h))
    M_h = m * ccdf_ad_safe(inv_gm1, inv(h))
    F_l = l > 0 ? ccdf_ad_safe(inv_g, inv(l)) : zero(F_h)
    M_l = l > 0 ? m * ccdf_ad_safe(inv_gm1, inv(l)) : zero(M_h)
    val = _uniform_window_ibp(h, l, F_h, F_l, M_h, M_l, w)
    return convert(T, clamp(val, zero(val), one(val)))::T
end

function _invgamma_uniform_ccdf(comp::InverseGamma, window::Uniform, x::Real)
    a = minimum(window)
    w = maximum(window) - a
    h = x - a
    T = promote_type(float(typeof(x)), partype(comp), partype(window))
    h <= 0 && return one(T)
    isinf(h) && return zero(T)
    α, θ = shape(comp), scale(comp)
    inv_g = Gamma(α, inv(θ); check_args = false)
    F_h = ccdf_ad_safe(inv_g, inv(h))
    l = h - w
    if l <= 0 || F_h < oftype(F_h, 0.5)
        p = _invgamma_uniform_cdf(comp, window, x)
        return convert(T, one(p) - p)::T
    end
    if _narrow_window(h, w)
        val = _window_mean(u -> cdf_ad_safe(inv_g, inv(u)), l, h)
        return convert(T, clamp(val, zero(val), one(val)))::T
    end
    m = θ / (α - 1)
    inv_gm1 = Gamma(α - 1, inv(θ); check_args = false)
    S_h = cdf_ad_safe(inv_g, inv(h))
    S_l = cdf_ad_safe(inv_g, inv(l))
    between = _expectation_between(
        comp, t -> m * ccdf_ad_safe(inv_gm1, inv(t)),
        t -> m * cdf_ad_safe(inv_gm1, inv(t)), l, h, nothing, nothing
    )
    val = (h * S_h - l * S_l + between) / w
    return convert(T, clamp(val, zero(val), one(val)))::T
end

@inline function _uniform_window_ibp(d, q, F_d, F_q, M_d, M_q, w)
    return (d * F_d - q * F_q - (M_d - M_q)) / w
end

const _WINDOW_FAMILIES = Union{
    Gamma, LogNormal, Weibull, Exponential, Normal, Beta, Erlang, Chisq,
}
const _SPECIAL_WINDOW_FAMILIES = Union{Pareto, InverseGamma, LogLogistic}

# A closed form that exists only above a parameter threshold: an
# `InverseGamma` needs `shape > 1` and a `LogLogistic` needs `shape > 1`
# (a finite mean), otherwise the pair falls back to the numeric route.
@inline _window_needs_numeric(::Any) = false
@inline _window_needs_numeric(c::Union{InverseGamma, LogLogistic}) =
    primal(_window_shape(c)) <= 1

# `Distributions` defines no `shape` for `LogLogistic`; its shape is the
# second parameter.
@inline _window_shape(c::InverseGamma) = shape(c)
@inline _window_shape(c::LogLogistic) = params(c)[2]

@inline function _special_window_cdf(
        ::Convolved, comp::Pareto, window::Uniform, x::Real, ::AnalyticalSolver
    )
    return _pareto_uniform_cdf(comp, window, x)
end
function _special_window_cdf(
        ::Convolved, comp::Pareto, window::Uniform,
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    return map(xi -> _pareto_uniform_cdf(comp, window, xi), x)
end
# The two parameter-gated families share one set of methods: a shape at or
# below 1 has no finite mean, so the pair takes the numeric route.
@inline _gated_window_cdf(comp::InverseGamma, window, x, _) =
    _invgamma_uniform_cdf(comp, window, x)
@inline _gated_window_cdf(comp::LogLogistic, window, x, pe) =
    uniform_window_cdf(comp, window, x, pe)
@inline _gated_window_ccdf(comp::InverseGamma, window, x, _, _) =
    _invgamma_uniform_ccdf(comp, window, x)
@inline _gated_window_ccdf(comp::LogLogistic, window, x, pe, upe) =
    uniform_window_ccdf(comp, window, x, pe, upe)
@inline _gated_pe(::InverseGamma) = nothing
@inline _gated_pe(c::LogLogistic) = partial_expectation(c)
@inline _gated_upe(::InverseGamma) = nothing
@inline _gated_upe(c::LogLogistic) = upper_partial_expectation(c)

@inline function _special_window_cdf(
        d::Convolved, comp::Union{InverseGamma, LogLogistic}, window::Uniform,
        x::Real, m::AnalyticalSolver
    )
    _window_needs_numeric(comp) && return convolved_cdf(
        d, (comp, window), x, NumericSolver(m.solver)
    )
    return _gated_window_cdf(comp, window, x, _gated_pe(comp))
end
function _special_window_cdf(
        d::Convolved, comp::Union{InverseGamma, LogLogistic}, window::Uniform,
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    _window_needs_numeric(comp) && return convolved_cdf(
        d, (comp, window), x, NumericSolver(m.solver)
    )
    pe = _gated_pe(comp)
    return map(xi -> _gated_window_cdf(comp, window, xi, pe), x)
end

@inline function _special_window_ccdf(
        ::Convolved, comp::Pareto, window::Uniform, x::Real, ::AnalyticalSolver
    )
    return _pareto_uniform_ccdf(comp, window, x)
end
@inline function _special_window_ccdf(
        d::Convolved, comp::Union{InverseGamma, LogLogistic}, window::Uniform,
        x::Real, m::AnalyticalSolver
    )
    _window_needs_numeric(comp) && return convolved_ccdf(
        d, (comp, window), x, NumericSolver(m.solver)
    )
    return _gated_window_ccdf(
        comp, window, x, _gated_pe(comp), _gated_upe(comp)
    )
end

# Closed-form check for parameter-gated uniform-window pairs (`InverseGamma`
# and `LogLogistic` need shape > 1).
@inline _uniform_window_cdf_supported(c1, c2) = true
@inline function _uniform_window_cdf_supported(
        c1::Union{InverseGamma, LogLogistic}, ::Uniform
    )
    return !_window_needs_numeric(c1)
end
@inline function _uniform_window_cdf_supported(
        ::Uniform, c2::Union{InverseGamma, LogLogistic}
    )
    return !_window_needs_numeric(c2)
end
@inline function _uniform_window_cdf_supported(::Uniform, ::Uniform)
    return true
end

function convolved_cdf(
        d::Convolved, components::Tuple{_WINDOW_FAMILIES, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    base = _uniform_window_base(component)
    return uniform_window_cdf(base, window, x, partial_expectation(base))
end

# Mirrored component order: dispatch, not a runtime route lookup,
# picks the right side to call `uniform_window_cdf` on.
function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, _WINDOW_FAMILIES},
        x::Real, m::AnalyticalSolver
    )
    return convolved_cdf(d, reverse(components), x, m)
end

function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return uniform_window_cdf(
        component, window, x, partial_expectation(component)
    )
end

function convolved_cdf(
        d::Convolved, components::Tuple{_SPECIAL_WINDOW_FAMILIES, Uniform},
        x::Real, m::AnalyticalSolver
    )
    return _special_window_cdf(d, components[1], components[2], x, m)
end

function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, _SPECIAL_WINDOW_FAMILIES},
        x::Real, m::AnalyticalSolver
    )
    return convolved_cdf(d, reverse(components), x, m)
end

# Vector-`x` form: `partial_expectation` is built once and the vector
# `uniform_window_cdf` shares component CDFs between adjacent windows, so
# `Convolved`'s batched `cdf` keeps the closed form's speed instead of falling
# back to quadrature (solver_dispatch.jl).
function convolved_cdf(
        d::Convolved, components::Tuple{_WINDOW_FAMILIES, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    base = _uniform_window_base(component)
    return uniform_window_cdf(base, window, x, partial_expectation(base))
end

function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, _WINDOW_FAMILIES},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_cdf(d, reverse(components), x, m)
end

function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return uniform_window_cdf(
        component, window, x, partial_expectation(component)
    )
end

function convolved_cdf(
        d::Convolved, components::Tuple{_SPECIAL_WINDOW_FAMILIES, Uniform},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return _special_window_cdf(d, components[1], components[2], x, m)
end

function convolved_cdf(
        d::Convolved, components::Tuple{Uniform, _SPECIAL_WINDOW_FAMILIES},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_cdf(d, reverse(components), x, m)
end

@doc "

    uniform_window_ccdf(component, window, x, partial_expectation,
        upper_partial_expectation)

Complementary CDF of `component + window` at `x` for a `Uniform`
`window`: the survival mirror of [`uniform_window_cdf`](@ref),
``\\bar F_S(x) = (h \\bar F(h) - l \\bar F(l) + N(l) - N(h)) / w``
with ``h = x - a``, ``l = h - w``, `w` the window width, and ``N`` the
[`upper_partial_expectation`](@ref). Adding the two forms telescopes to
``(h - l)/w = 1``, so they are exactly complementary.

Below the component's median the complement of
[`uniform_window_cdf`](@ref) is returned instead: exact there, and it
avoids dividing a mean-sized rounding error by a narrow `w`. Above it,
the survival form is what keeps an upper tail meaningful — `1 - cdf`
cancels to zero once the survival drops below `eps`.

Public for the same reason [`uniform_window_cdf`](@ref) is: a
downstream family supplies the two expectation closures and calls this
from a [`convolved_ccdf`](@ref) method.

# Arguments
- `component`: The non-`Uniform` distribution.
- `window`: The `Uniform` window distribution.
- `x`: Evaluation point.
- `partial_expectation`: `t -> ∫₀ᵗ u f(u) du` for `component`.
- `upper_partial_expectation`: `t -> ∫ₜ^∞ u f(u) du` for `component`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

component = Gamma(2.0, 1.5)
ConvolvedDistributions.uniform_window_ccdf(
    component, Uniform(0.0, 2.0), 30.0,
    ConvolvedDistributions.partial_expectation(component),
    ConvolvedDistributions.upper_partial_expectation(component))

# output

8.719061624331809e-8
```
"
function uniform_window_ccdf(
        component::UnivariateDistribution,
        window::Uniform, x::Real, partial_expectation::F,
        upper_partial_expectation::G
    ) where {F, G}
    a = minimum(window)
    w = maximum(window) - a
    dmin = minimum(component)
    h = x - a
    T = promote_type(float(typeof(x)), partype(component), partype(window))
    h <= dmin && return one(T)
    isinf(h) && return zero(T)
    l = h - w
    F_h = cdf_ad_safe(component, h)
    if l <= dmin || F_h < oftype(F_h, 0.5)
        p = uniform_window_cdf(component, window, x, partial_expectation)
        return convert(T, one(p) - p)::T
    end
    if _narrow_window(h, w)
        val = _window_mean(u -> _survival(component, u), l, h)
        return convert(T, clamp(val, zero(val), one(val)))::T
    end
    S_h = _survival(component, h)
    S_l = _survival(component, l)
    between = _expectation_between(
        component, partial_expectation, upper_partial_expectation, l, h,
        cdf_ad_safe(component, l), F_h
    )
    val = (h * S_h - l * S_l + between) / w
    return convert(T, clamp(val, zero(val), one(val)))::T
end

@doc "

    uniform_window_ccdf(component, window, xs::AbstractVector,
        pe = partial_expectation(component),
        upe = upper_partial_expectation(component))

[`uniform_window_ccdf`](@ref) at each point of `xs`, returning a vector the
same length as `xs`.

As for the vector [`uniform_window_cdf`](@ref), the component CDF and
survival function at the lower end of a point's window are reused from the
point before it when that point's upper end is the same place, so a grid of
boundaries spaced by the window width costs one evaluation of each per point.
Every value equals the scalar method's. Pass `xs` in ascending order to share
the evaluations.

Sharing the evaluations between adjacent windows follows Jessica Cox's
WrenOpt in JuliaBayes/Wren.jl.

# Arguments
- `component`: The non-`Uniform` distribution.
- `window`: The `Uniform` window distribution.
- `xs`: Evaluation points.
- `pe`: `t -> ∫₀ᵗ u f(u) du` for `component`; defaults to
  [`partial_expectation`](@ref)`(component)`.
- `upe`: `t -> ∫ₜ^∞ u f(u) du` for `component`; defaults to
  [`upper_partial_expectation`](@ref)`(component)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

component = Gamma(2.0, 1.5)
pe = ConvolvedDistributions.partial_expectation(component)
upe = ConvolvedDistributions.upper_partial_expectation(component)
xs = [10.0, 11.0, 12.0]
ConvolvedDistributions.uniform_window_ccdf(component, Uniform(0.0, 1.0), xs) ==
    [ConvolvedDistributions.uniform_window_ccdf(
        component, Uniform(0.0, 1.0), x, pe, upe) for x in xs]

# output

true
```
"
function uniform_window_ccdf(
        component::UnivariateDistribution, window::Uniform,
        xs::AbstractVector{<:Real},
        pe::F = partial_expectation(component),
        upe::G = upper_partial_expectation(component)
    ) where {F, G}
    a = minimum(window)
    w = maximum(window) - a
    dmin = minimum(component)
    T = promote_type(float(eltype(xs)), partype(component), partype(window))
    out = Vector{T}(undef, length(xs))
    # A plain loop rather than `findfirst` with a closure: a closure holding
    # constant data next to the active law is rejected by strict Enzyme.
    i0 = 0
    for (j, x) in enumerate(xs)
        if dmin < x - a < Inf
            i0 = j
            break
        end
    end
    if i0 == 0
        for (j, x) in enumerate(xs)
            out[j] = x - a <= dmin ? one(T) : zero(T)
        end
        return out
    end
    # The CDF and survival function at the upper end of the last evaluated
    # point, typed by a real evaluation so a tracked AD value is never
    # converted. The survival function is only held once a point has
    # evaluated it.
    x0 = xs[firstindex(xs) + i0 - 1]
    h_prev = primal(x0 - a)
    F_prev = cdf_ad_safe(component, x0 - a)
    S_prev = zero(F_prev)
    S_held = false
    for (j, x) in enumerate(xs)
        h = x - a
        if h <= dmin
            out[j] = one(T)
            S_held = false
            continue
        elseif isinf(h)
            out[j] = zero(T)
            S_held = false
            continue
        end
        l = h - w
        same = primal(h) == h_prev
        F_h = same ? F_prev : cdf_ad_safe(component, h)
        if l <= dmin || F_h < oftype(F_h, 0.5)
            val = _uw_cdf_shared(component, pe, h, w, dmin, F_h, h_prev, F_prev)
            p = convert(T, clamp(val, zero(val), one(val)))::T
            out[j] = convert(T, one(p) - p)::T
            S_held = same && S_held
        elseif _narrow_window(h, w)
            val = _window_mean(u -> _survival(component, u), l, h)
            out[j] = convert(T, clamp(val, zero(val), one(val)))::T
            S_held = same && S_held
        else
            S_h = same && S_held ? S_prev : _survival(component, h)
            S_l = S_held && primal(l) == h_prev ? S_prev :
                _survival(component, l)
            F_l = primal(l) == h_prev ? F_prev : cdf_ad_safe(component, l)
            between = _expectation_between(
                component, pe, upe, l, h, F_l, F_h
            )
            val = (h * S_h - l * S_l + between) / w
            out[j] = convert(T, clamp(val, zero(val), one(val)))::T
            S_prev = S_h
            S_held = true
        end
        h_prev = primal(h)
        F_prev = F_h
    end
    return out
end

# Log CDF: the log of the same closed form `convolved_cdf` returns, so
# `logcdf` and `log(cdf)` are the same number rather than two
# algorithms' answers. Without this method the generic
# `AnalyticalSolver` arm falls through to `log` of the numeric
# quadrature (solver_dispatch.jl), which is accurate only to the
# quadrature's own error and diverges from the closed-form `cdf` the
# same distribution reports.
@inline _uw_log_prob(p) = p <= 0 ? oftype(float(p), -Inf) : log(p)

_uw_logcdf(component, window, x, pe) =
    _uw_log_prob(uniform_window_cdf(component, window, x, pe))

# A `Gamma` window mass in the lower tail underflows in linear space long
# before its log does, so a window clipped at zero is evaluated in log space:
# by the series of `_gamma_lower_logmass` for `h <= θ`, and otherwise from the
# log CDFs of the shape-`k` and shape-`k + 1` gammas when the linear value is
# `0`. This is the same quantity `uniform_window_cdf` returns where that is
# positive.
function _uw_logcdf(
        component::Gamma, window, x, pe::_GammaPartialExpectation
    )
    a = minimum(window)
    w = maximum(window) - a
    h = x - a
    T = promote_type(float(typeof(x)), partype(component), partype(window))
    if !(primal(h) > 0 && primal(h) <= primal(w) && isfinite(primal(h)))
        return _uw_log_prob(uniform_window_cdf(component, window, x, pe))
    end
    if primal(h) / primal(scale(component)) <= 1
        return convert(T, min(_gamma_lower_logmass(pe, h, w), zero(T)))::T
    end
    p = uniform_window_cdf(component, window, x, pe)
    primal(p) > 0 && return log(p)
    k, θ = shape(component), scale(component)
    log_hF = log(h) + logcdf_ad_safe(component, h)
    log_M = log(k * θ) + logcdf_ad_safe(Gamma(k + 1, θ), h)
    primal(log_M) < primal(log_hF) || return oftype(float(p), -Inf)
    out = log_hF + log1p(-exp(log_M - log_hF)) - log(w)
    return convert(T, min(out, zero(out)))::T
end

function convolved_logcdf(
        d::Convolved,
        components::Tuple{_WINDOW_FAMILIES, Uniform}, x::Real,
        ::AnalyticalSolver
    )
    component, window = components
    base = _uniform_window_base(component)
    return _uw_logcdf(base, window, x, partial_expectation(base))
end

function convolved_logcdf(
        d::Convolved,
        components::Tuple{Uniform, _WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_logcdf(d, reverse(components), x, m)
end

function convolved_logcdf(
        d::Convolved,
        components::Tuple{Uniform, Uniform}, x::Real,
        ::AnalyticalSolver
    )
    component, window = components
    return _uw_log_prob(
        uniform_window_cdf(component, window, x, partial_expectation(component))
    )
end

function convolved_logcdf(
        d::Convolved,
        components::Tuple{_SPECIAL_WINDOW_FAMILIES, Uniform}, x::Real,
        m::AnalyticalSolver
    )
    comp = components[1]
    if _window_needs_numeric(comp)
        return convolved_logcdf(d, components, x, NumericSolver(m.solver))
    end
    return _uw_log_prob(_special_window_cdf(d, comp, components[2], x, m))
end

function convolved_logcdf(
        d::Convolved,
        components::Tuple{Uniform, _SPECIAL_WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_logcdf(d, reverse(components), x, m)
end

# Survival: the dedicated closed form, not `1 - cdf`, which cancels to
# exactly zero once the survival drops below `eps`.
function convolved_ccdf(
        d::Convolved,
        components::Tuple{_WINDOW_FAMILIES, Uniform}, x::Real,
        ::AnalyticalSolver
    )
    component, window = components
    base = _uniform_window_base(component)
    return uniform_window_ccdf(
        base, window, x,
        partial_expectation(base),
        upper_partial_expectation(base)
    )
end

function convolved_ccdf(
        d::Convolved,
        components::Tuple{Uniform, _WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_ccdf(d, reverse(components), x, m)
end

function convolved_ccdf(
        d::Convolved,
        components::Tuple{Uniform, Uniform}, x::Real,
        ::AnalyticalSolver
    )
    component, window = components
    return uniform_window_ccdf(
        component, window, x,
        partial_expectation(component),
        upper_partial_expectation(component)
    )
end

function convolved_ccdf(
        d::Convolved,
        components::Tuple{_SPECIAL_WINDOW_FAMILIES, Uniform}, x::Real,
        m::AnalyticalSolver
    )
    return _special_window_ccdf(d, components[1], components[2], x, m)
end

function convolved_ccdf(
        d::Convolved,
        components::Tuple{Uniform, _SPECIAL_WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_ccdf(d, reverse(components), x, m)
end

# Log survival: the log of the survival closed form above, never
# `log1mexp` of a log CDF -- that route inherits the CDF's rounding
# exactly where the survival is smallest.
function convolved_logccdf(
        d::Convolved,
        components::Tuple{_WINDOW_FAMILIES, Uniform}, x::Real,
        m::AnalyticalSolver
    )
    q = convolved_ccdf(d, components, x, m)
    return q <= 0 ? oftype(float(q), -Inf) : log(q)
end

function convolved_logccdf(
        d::Convolved,
        components::Tuple{Uniform, _WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_logccdf(d, reverse(components), x, m)
end

function convolved_logccdf(
        d::Convolved,
        components::Tuple{Uniform, Uniform}, x::Real,
        m::AnalyticalSolver
    )
    q = convolved_ccdf(d, components, x, m)
    return q <= 0 ? oftype(float(q), -Inf) : log(q)
end

function convolved_logccdf(
        d::Convolved,
        components::Tuple{_SPECIAL_WINDOW_FAMILIES, Uniform}, x::Real,
        m::AnalyticalSolver
    )
    comp = components[1]
    if _window_needs_numeric(comp)
        return convolved_logccdf(d, components, x, NumericSolver(m.solver))
    end
    q = _special_window_ccdf(d, comp, components[2], x, m)
    return q <= 0 ? oftype(float(q), -Inf) : log(q)
end

function convolved_logccdf(
        d::Convolved,
        components::Tuple{Uniform, _SPECIAL_WINDOW_FAMILIES}, x::Real,
        m::AnalyticalSolver
    )
    return convolved_logccdf(d, reverse(components), x, m)
end

# f_S(x) = (F(x-a) - F(x-b)) / w, exact for any `component`. Computed
# from `ccdf` in the upper tail so the subtraction does not cancel. Once
# the linear-space difference itself is at the noise floor, rescue it
# with the same `logsubexp` construction `convolved_logpdf` uses. Some
# families' AD-safe `logcdf`/`logccdf` themselves saturate this deep in
# a tail (traded away for shape differentiability); when that leaves
# the rescue at zero too, fall back to a two-point average of the raw
# density, which stays accurate there since nothing cancels or
# saturates in a direct `pdf` evaluation.
function _uniform_window_pdf(component, window::Uniform, x::Real)
    a, b = minimum(window), maximum(window)
    w = b - a
    hi, lo = x - a, x - b
    F_hi = cdf_ad_safe(component, hi)
    mass = F_hi > oftype(F_hi, 0.5) ?
        ccdf_ad_safe(component, lo) - ccdf_ad_safe(component, hi) :
        F_hi - cdf_ad_safe(component, lo)
    if lo > minimum(component) && mass < sqrt(eps(typeof(mass)))
        lg = F_hi > oftype(F_hi, 0.5) ?
            logsubexp(
                logccdf_ad_safe(component, lo), logccdf_ad_safe(component, hi)
            ) :
            logsubexp(
                logcdf_ad_safe(component, hi), logcdf_ad_safe(component, lo)
            )
        isfinite(lg) && return exp(lg) / w
        m = x - (a + b) / 2
        δ = w / (2 * sqrt(oftype(w, 3)))
        return (pdf_ad_safe(component, m - δ) + pdf_ad_safe(component, m + δ)) /
            2
    end
    return max(mass, zero(mass)) / w
end

function convolved_pdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_pdf(component, window, x)
end

# Mirrored component order. `component` ranges over every
# `UnivariateDistribution`, including `Uniform` itself, so the mirror
# collides with the method above at `(Uniform, Uniform)`; the tie-break
# below resolves it (Aqua-clean, and the window is symmetric anyway).
function convolved_pdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::Real, m::AnalyticalSolver
    )
    return convolved_pdf(d, reverse(components), x, m)
end

function convolved_pdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_pdf(component, window, x)
end

# Vector-`x` forms, mirrored and tie-broken as the scalar methods
# above -- see `convolved_cdf`'s vector form for the batching rationale.
function convolved_pdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return map(xi -> _uniform_window_pdf(component, window, xi), x)
end

function convolved_pdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_pdf(d, reverse(components), x, m)
end

function convolved_pdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return map(xi -> _uniform_window_pdf(component, window, xi), x)
end

# Tail-stable log form: `logsubexp` on the same two branches the density
# above uses, rather than `log` of the (possibly cancelled) linear-space
# density. A component's `logccdf_ad_safe` can itself saturate to `-Inf`
# deep in a right tail (its Gamma method trades tail precision for shape
# differentiability), which would misreport a tiny-but-nonzero density
# as exactly zero; recover that case from the already-guarded linear
# density instead.
function _uniform_window_logpdf(component, window::Uniform, x::Real)
    a, b = minimum(window), maximum(window)
    hi, lo = x - a, x - b
    l_hi = logcdf_ad_safe(component, hi)
    l_hi == -Inf && return oftype(float(l_hi), -Inf)
    lg = l_hi > log(oftype(l_hi, 0.5)) ?
        logsubexp(
            logccdf_ad_safe(component, hi), logccdf_ad_safe(component, lo)
        ) :
        logsubexp(logcdf_ad_safe(component, lo), l_hi)
    result = lg - log(b - a)
    isfinite(result) && return result
    p = _uniform_window_pdf(component, window, x)
    return p <= 0 ? oftype(float(p), -Inf) : log(p)
end

function convolved_logpdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_logpdf(component, window, x)
end

# Mirrored component order, with the same `(Uniform, Uniform)`
# tie-break as `convolved_pdf` above.
function convolved_logpdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::Real, m::AnalyticalSolver
    )
    return convolved_logpdf(d, reverse(components), x, m)
end

function convolved_logpdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_logpdf(component, window, x)
end

# Vector-`x` forms, mirrored and tie-broken as the scalar methods
# above.
function convolved_logpdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return map(xi -> _uniform_window_logpdf(component, window, xi), x)
end

function convolved_logpdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_logpdf(d, reverse(components), x, m)
end

function convolved_logpdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return map(xi -> _uniform_window_logpdf(component, window, xi), x)
end

# ---------------------------------------------------------------------------
# A uniform window plus two delays
# ---------------------------------------------------------------------------
#
# `U + X + Y` with `U` uniform and `X` a family with a closed window form is
# `(X + U) + Y`: one integral over `Y` of the closed form, instead of a double
# integral or a Fourier inversion. This is the sum a day-censored record needs
# when the event between two delays was not recorded.

const _ClosedWindowPair = Convolved{
    <:Tuple{_WINDOW_FAMILIES, Uniform}, <:AnalyticalSolver,
}
_convolution_cdf(d::_ClosedWindowPair, x::Real) = cdf(d, x)
_convolution_pdf(d::_ClosedWindowPair, x::Real) = pdf(d, x)

# The closed form is not smooth where a window end meets the lower end of a
# family whose density does not vanish smoothly there, so the integral over `Y`
# is split at those points.
_singular_points(d::_ClosedWindowPair) = _window_kinks(d.components...)
_window_kinks(::Any, ::Uniform) = nothing
function _window_kinks(x::Union{Gamma, Weibull, Exponential}, u::Uniform)
    return (Float64(primal(minimum(u))), Float64(primal(maximum(u))))
end

# The components regrouped as `((X, U), Y)`, or `nothing` when they are not a
# uniform and two delays.
function _windowed_sum(components::Tuple, method::AnalyticalSolver)
    return _group_window(_sum_leaves(components...), method)
end

# The leaves of a sum, reading through nested sums under the same solver type.
_sum_leaves() = ()
_sum_leaves(c, rest...) = (c, _sum_leaves(rest...)...)
function _sum_leaves(c::Convolved{<:Tuple, <:AnalyticalSolver}, rest...)
    return (_sum_leaves(c.components...)..., _sum_leaves(rest...)...)
end

_group_window(::Tuple, method) = nothing
function _group_window((a, b, c)::Tuple{Any, Any, Any}, method)
    a isa Uniform && return _group_window(a, b, c, method)
    b isa Uniform && return _group_window(b, a, c, method)
    c isa Uniform && return _group_window(c, a, b, method)
    return nothing
end
# A `Gamma` goes in the closed form first, because its density can diverge at
# zero, which quadrature nodes resolve poorly.
function _group_window(u::Uniform, x, y, method)
    _is_reflectable(typeof(x)) && _is_reflectable(typeof(y)) || return nothing
    x isa Gamma || !(y isa Gamma) || return _group_window(u, y, x, method)
    x isa _WINDOW_FAMILIES && return Convolved((Convolved((x, u)), y), method)
    y isa _WINDOW_FAMILIES && return Convolved((Convolved((y, u)), x), method)
    return nothing
end
