# A delay plus an exponentially tilted window, as for a primary event in a
# growing epidemic. The window is a law of its own, so the sum has the numeric
# route of any other. Some delays also have a closed form or a series, which is
# faster and is used where it does not lose digits.

# `(exp(v) - 1) / v`, by its series near zero.
@inline function _exp_rel_expm1(v::Real)
    if abs(primal(v)) < 1.0e-5
        return 1 + v / 2 + v^2 / 6 + v^3 / 24 + v^4 / 120
    end
    return expm1(v) / v
end

# The window: a density proportional to `exp(r (z - a))` on `[a, b]`. All its
# functions are measured from the end where the density is larger, so nothing
# overflows.
struct _TiltedWindow{A <: Real, B <: Real, R <: Real} <:
    ContinuousUnivariateDistribution
    a::A
    b::B
    r::R
end
Distributions.params(d::_TiltedWindow) = (d.a, d.b, d.r)
Distributions.partype(::_TiltedWindow{A, B, R}) where {A, B, R} =
    promote_type(A, B, R)
Base.minimum(d::_TiltedWindow) = d.a
Base.maximum(d::_TiltedWindow) = d.b
Distributions.insupport(d::_TiltedWindow, z::Real) = d.a <= z <= d.b
_mirror(d::_TiltedWindow) = _TiltedWindow(-d.b, -d.a, -d.r)

function Distributions.pdf(d::_TiltedWindow, z::Real)
    primal(d.r) > 0 && return pdf(_mirror(d), -z)
    w = d.b - d.a
    f = exp(d.r * (z - d.a)) / (w * _exp_rel_expm1(d.r * w))
    return insupport(d, z) ? f : zero(f)
end
Distributions.logpdf(d::_TiltedWindow, z::Real) = log(pdf(d, z))
function Distributions.cdf(d::_TiltedWindow, z::Real)
    w, u = d.b - d.a, z - d.a
    if primal(d.r) > 0
        F = exp(-d.r * (d.b - z)) * u * _exp_rel_expm1(-d.r * u) /
            (w * _exp_rel_expm1(-d.r * w))
    else
        F = u * _exp_rel_expm1(d.r * u) / (w * _exp_rel_expm1(d.r * w))
    end
    return u <= 0 ? zero(F) : u >= w ? one(F) : F
end
Distributions.ccdf(d::_TiltedWindow, z::Real) = cdf(_mirror(d), -z)
_asks_quantile(::_TiltedWindow) = true
function Distributions.quantile(d::_TiltedWindow, p::Real)
    v = d.r * (d.b - d.a)
    abs(v) < 1.0e-8 && return d.a + p * (d.b - d.a)
    v > 0 && return d.b + log(p + (1 - p) * exp(-v)) / d.r
    return d.a + log1p(p * expm1(v)) / d.r
end

# ---------------------------------------------------------------------------
# Closed forms and a series
# ---------------------------------------------------------------------------
#
# With `d = x - a` and `q = d - w` the reach of the window, let `M` be the mass
# of the delay on `[q, d]`, `I = ∫_q^d exp(r (d - u)) f(u) du` and `D = I - M`.
# Then, with `rel(v) = (exp(v) - 1) / v`,
#   pdf  = I / (w rel(r w))
#   cdf  = F(q) + D / (exp(r w) - 1)
#   ccdf = S(q) - D / (exp(r w) - 1).
# All are divided by `exp(r w)` for a positive tilt, so that they stay finite.
# `shift` is the log of that.

# `(I, D, e, f)`, with bounds `e` and `f` on the rounding errors of `I` and `D`,
# which are infinite where the form does not apply.
const _TiltedLaw = Union{
    Exponential, Uniform, Normal, Gamma, Erlang, Chisq, LogNormal,
}
_no_terms(x) = (oftype(x, NaN), oftype(x, NaN), Inf, Inf)
function _closed_terms(I, M)
    e, f = _CLOSED_ROUNDING * primal(I), _CLOSED_ROUNDING * primal(M)
    return I, I - M, e, max(e, f)
end
# A few times the rounding of a CDF.
const _CLOSED_ROUNDING = 1.0e-15

# `logmass` within a function that is already one call on a tape. A second such
# call inside the first would leave the return type unknown.
_part_logmass(d, from, to) = _logmass(d, from, to, _mass(d, from, to))

# `exp(c) * rel(v)`, without overflow in either.
_exp_times_rel(c, v) = primal(v) > 0 ? exp(c + v) * _exp_rel_expm1(-v) :
    exp(c) * _exp_rel_expm1(v)

function _tilted_terms(comp::Exponential, r, q, d, shift)
    λ = inv(Distributions.scale(comp))
    q0 = primal(q) > 0 ? q : zero(q)
    len = d - q0
    return _closed_terms(
        λ * len * _exp_times_rel(r * len - λ * q0 - shift, -(λ + r) * len),
        λ * len * _exp_times_rel(-λ * q0 - shift, -λ * len)
    )
end

function _tilted_terms(comp::Uniform, r, q, d, shift)
    lo, hi = _max2(q, minimum(comp)), _min2(d, maximum(comp))
    f = (hi - lo) / (maximum(comp) - minimum(comp))
    primal(f) <= 0 && return _closed_terms(zero(f * r), zero(f * r))
    return _closed_terms(
        f * _exp_times_rel(r * (d - hi) - shift, r * (hi - lo)),
        f * exp(-shift)
    )
end

# `exp(-r u) f(u)` is a multiple of a density of the same family.
function _tilted_terms(comp::Normal, r, q, d, shift)
    μ, σ = mean(comp), std(comp)
    shifted = Normal(μ - r * σ^2, σ; check_args = false)
    c = r * (d - μ) + (r * σ)^2 / 2
    return _closed_terms(
        exp(c - shift + _part_logmass(shifted, q, d)),
        exp(_part_logmass(comp, q, d) - shift)
    )
end

function _tilted_terms(comp::Gamma, r, q, d, shift)
    α, λ = shape(comp), inv(Distributions.scale(comp))
    primal(-r) < primal(λ) || return _no_terms(r * λ * d)
    shifted = Gamma(α, inv(λ + r); check_args = false)
    c = r * d - α * log1p(r / λ)
    return _closed_terms(
        exp(c - shift + _part_logmass(shifted, q, d)),
        exp(_part_logmass(comp, q, d) - shift)
    )
end
_tilted_terms(comp::Erlang, r, q, d, shift) = _tilted_terms(
    Gamma(float(shape(comp)), Distributions.scale(comp); check_args = false),
    r, q, d, shift
)
_tilted_terms(comp::Chisq, r, q, d, shift) = _tilted_terms(
    Gamma(dof(comp) / 2, oftype(float(dof(comp)), 2); check_args = false),
    r, q, d, shift
)

# A `LogNormal` has no closed form, but `exp(-r u)` can be expanded in powers of
# `u`: with `M_n = ∫_q^d u^n f(u) du`,
#   D = (exp(r d) - 1) M_0 + exp(r d) Σ_{n ≥ 1} (-r)^n M_n / n!
# The series is that of the primarycensored R package. It is used while it has
# few terms that do not cancel.
const _TILT_SERIES_TERMS = 300
const _TILT_SERIES_TOL = 1.0e-17

# `log M_n = n μ + n^2 σ^2 / 2 + log(Φ(z_d - n σ) - Φ(z_q - n σ))`, where
# `z_t = (log(t) - μ) / σ`.
function _lognormal_moment(μ, σ, zq, zd, n)
    s = n * σ
    return n * μ + s^2 / 2 + _log_normal_mass(zq - s, zd - s)
end
# The log scale is the faster one below the median, where most of the terms are.
function _log_normal_mass(from, to)
    primal(to) < 0 || return _part_logmass(Normal(), from, to)
    below = logcdf_ad_safe(Normal(), to)
    primal(from) == -Inf && return below
    return below + log1mexp(logcdf_ad_safe(Normal(), from) - below)
end

function _tilted_terms(comp::LogNormal, r, q, d, shift)
    rd = r * d
    size = abs(primal(rd))
    μ, σ = meanlogx(comp), stdlogx(comp)
    failed = _no_terms(rd * μ * σ)
    size < _TILT_SERIES_TERMS - 50 || return failed
    zd = (log(d) - μ) / σ
    zq = primal(q) > 0 ? (log(q) - μ) / σ : oftype(zd, -Inf)
    M = exp(_lognormal_moment(μ, σ, zq, zd, 0))
    D = expm1(rd) * M
    total = abs(primal(D))
    log_factorial = 0.0
    for n in 1:_TILT_SERIES_TERMS
        log_factorial += log(n)
        term = exp(
            rd + n * log(abs(r)) - log_factorial +
                _lognormal_moment(μ, σ, zq, zd, n)
        )
        D += primal(r) > 0 && isodd(n) ? -term : term
        total += primal(term)
        isfinite(total) || return failed
        if n + 1 > size &&
                primal(term) * size / (n + 1 - size) <= _TILT_SERIES_TOL * total
            f = exp(-shift)
            e = _CLOSED_ROUNDING * total * primal(f)
            return (M + D) * f, D * f, e, e
        end
    end
    return failed
end

# ---------------------------------------------------------------------------
# Public functions
# ---------------------------------------------------------------------------
#
# Each is one call on a ReverseDiff tape, as the form it uses and the number of
# terms in a series depend on the values.

# Largest relative error a closed form may have.
const _TILTED_ERROR = 1.0e-11
# A smaller tilt over the window than this loses digits of the derivatives.
const _SMALL_TILT = 1.0e-4

# The delay plus the window, for the numeric route.
_tilted_sum(comp, a, b, r, method) = Convolved(
    (comp, _TiltedWindow(a, b, r)), NumericSolver(_tilted_solver(method))
)
_tilted_solver(method) = method.solver
_tilted_solver(::FourierSolver) = _default_solver_payload()

function _tilted_type(comp, args...)
    pmin, pmax = args
    pmax > pmin || throw(ArgumentError("pmax must exceed pmin"))
    return promote_type(map(float ∘ typeof, args)..., safe_partype(comp))
end

# Closed forms cancel, more so in a narrow window, so a smaller number than a
# `Float64` is widened for them.
_is_small(::Type{T}) where {T} =
    typeof(primal(zero(T))) <: Union{Float16, Float32}
_double(x::Real) = 1.0 * x
_double(xs::AbstractVector) = map(_double, xs)
_double(d::Distribution) = map_params(_double, d)

# The closed form where it is accurate, else the numeric route. `value` gives
# the result and its error.
function _tilted_value(
        value::F, numeric::G, comp, pmin, pmax, r, x, method, ::Type{T}
    ) where {F, G, T}
    closed = comp isa _TiltedLaw && !(method isa NumericSolver)
    if closed && _is_small(T)
        wide = map(_double, (comp, pmin, pmax, r, x))
        W = typeof(_double(zero(T)))
        p = _tilted_value(value, numeric, wide..., method, W)
        return convert(T, p)
    end
    w, d = pmax - pmin, x - pmin
    v = r * w
    if closed && abs(primal(v)) >= _SMALL_TILT
        I, D, e, f = _tilted_terms(comp, r, d - w, d, _max2(v, zero(v)))
        # `rel(v)`, over `exp(v)` for a positive tilt.
        rel = _exp_rel_expm1(-abs(v))
        p, error = value(
            comp, I / (w * rel), D / (v * rel), e / abs(primal(w * rel)),
            f / abs(primal(v * rel)), d - w
        )
        isfinite(primal(p)) && error <= _TILTED_ERROR * primal(p) &&
            return convert(T, p)
    end
    p = numeric(_tilted_sum(comp, pmin, pmax, r, method), x)
    return convert(T, p)
end

@doc "
    tilted_window_cdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

CDF at `x` of `component + Z` where `Z` has exponential tilting parameter `r`
on `[pmin, pmax]` (density proportional to ``\\exp(r (z - p_{\\min}))``).

The window is a component like any other, so any `component` can be used and the
default route is quadrature.
`Normal`, `Exponential`, `Uniform`, `Gamma`, `Erlang` and `Chisq` have a closed
form and `LogNormal` a series, which are faster and are used where they lose no
digits.
They are not used for a tilt near zero, where they cancel.

# Arguments
- `component`: The distribution added to the window.
- `pmin`, `pmax`: Ends of the tilted window.
- `r`: Exponential tilting parameter of the window density.
- `x`: Evaluation point.

# Keyword Arguments
- `method`: Its `solver` is used for the quadrature, and a
  [`NumericSolver`](@ref) always uses it (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

p = ConvolvedDistributions.tilted_window_cdf(Gamma(2.0, 1.5), 0, 2, 0.2, 4)
round(p; digits = 6)

# output

0.572158
```
"
function tilted_window_cdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    return _replayed(_tilted_cdf, comp, x, pmin, pmax, r, method)
end
function _tilted_cdf(comp, x, pmin, pmax, r, method)
    T = _tilted_type(comp, pmin, pmax, r, x)
    isnan(x) && return convert(T, NaN)
    x <= minimum(comp) + pmin && return zero(T)
    x >= maximum(comp) + pmax && return one(T)
    return _tilted_value(
        (comp, f, excess, e_f, e, q) -> (cdf_ad_safe(comp, q) + excess, e),
        _numeric_cdf,
        comp, pmin, pmax, r, x, method, T
    )
end

@doc """
    tilted_window_logcdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Log CDF at `x` of `component` convolved with an exponentially tilted window
on `[pmin, pmax]` with tilt `r`. See [`tilted_window_cdf`](@ref).

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Its `solver` is used for the quadrature, and a
  [`NumericSolver`](@ref) always uses it (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

p = ConvolvedDistributions.tilted_window_logcdf(Gamma(2.0, 1.5), 0, 2, 0.2, 4)
round(p; digits = 6)

# output

-0.558339
```
"""
function tilted_window_logcdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    return _replayed(_tilted_logcdf, comp, x, pmin, pmax, r, method)
end
function _tilted_logcdf(comp, x, pmin, pmax, r, method)
    c = _tilted_cdf(comp, x, pmin, pmax, r, method)
    T = typeof(c)
    isnan(x) && return convert(T, NaN)
    return c <= 0 ? convert(T, -Inf) : log(c)
end

@doc "
    tilted_window_ccdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Complementary CDF at `x` of `component` convolved with an exponentially tilted
window on `[pmin, pmax]` with tilt `r`. See [`tilted_window_cdf`](@ref).
It is found from the survival of `component`, so it keeps its relative accuracy
in the far upper tail.

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Its `solver` is used for the quadrature, and a
  [`NumericSolver`](@ref) always uses it (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

p = ConvolvedDistributions.tilted_window_ccdf(Gamma(2.0, 1.5), 0, 2, 0.2, 4)
round(p; digits = 6)

# output

0.427842
```
"
function tilted_window_ccdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    return _replayed(_tilted_ccdf, comp, x, pmin, pmax, r, method)
end
function _tilted_ccdf(comp, x, pmin, pmax, r, method)
    T = _tilted_type(comp, pmin, pmax, r, x)
    isnan(x) && return convert(T, NaN)
    x <= minimum(comp) + pmin && return one(T)
    x >= maximum(comp) + pmax && return zero(T)
    return _tilted_value(
        (comp, f, excess, e_f, e, q) -> (ccdf_ad_safe(comp, q) - excess, e),
        _route_ccdf,
        comp, pmin, pmax, r, x, method, T
    )
end

@doc "
    tilted_window_pdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Probability density at `x` of `component` convolved with an exponentially
tilted window on `[pmin, pmax]` with tilt `r`:
``f_{X+Z}(x) =
    \\frac{r}{e^{r w} - 1} \\int_q^d e^{r (d - u)} f_X(u)\\,\\mathrm{d}u``
where ``w = p_{\\max} - p_{\\min}``, ``d = x - p_{\\min}``, and
``q = \\max(d - w, \\min(\\mathrm{component}))``.
See [`tilted_window_cdf`](@ref) for how it is found.

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Its `solver` is used for the quadrature, and a
  [`NumericSolver`](@ref) always uses it (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

p = ConvolvedDistributions.tilted_window_pdf(Gamma(2.0, 1.5), 0, 2, 0.2, 4)
round(p; digits = 6)

# output

0.183954
```
"
function tilted_window_pdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    return _replayed(_tilted_pdf, comp, x, pmin, pmax, r, method)
end
function _tilted_pdf(comp, x, pmin, pmax, r, method)
    T = _tilted_type(comp, pmin, pmax, r, x)
    isnan(x) && return convert(T, NaN)
    minimum(comp) + pmin < x < maximum(comp) + pmax || return zero(T)
    return _tilted_value(
        (comp, f, excess, e_f, e, q) -> (f, e_f), _numeric_pdf,
        comp, pmin, pmax, r, x, method, T
    )
end
