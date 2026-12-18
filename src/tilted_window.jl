# Analytical and AD-safe exponential moment transforms and tilted-window
# evaluation helpers, supporting exponentially tilted primary-event windows
# without introducing a dependency on CensoredDistributions.jl.

# Smooth evaluation of (exp(v) - 1) / v avoiding 0/0 cancellation near v = 0.
@inline function _exp_rel_expm1(v::Real)
    if abs(primal(v)) < 1.0e-5
        return 1 + v / 2 + v^2 / 6 + v^3 / 24 + v^4 / 120
    end
    return expm1(v) / v
end

@doc "
    exponential_moment_transform(component, xi, t)

Evaluate the truncated exponential-moment transform
``T_f(\\xi; t) = \\int_{-\\infty}^t e^{\\xi u} f(u)\\,\\mathrm{d}u`` for
`component` up to upper endpoint `t`.

Closed forms are registered for `Normal`, `Exponential`, `Uniform`, `Gamma`,
`Erlang`, and `Chisq`. For `Gamma`, `Erlang`, and `Chisq`, requires
`xi < 1 / scale(component)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.exponential_moment_transform(Normal(1.5, 0.8), 0.3, 2.0)

# output

1.0489969689018754
```
"
function exponential_moment_transform end

function exponential_moment_transform(d::Normal, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), _safe_partype(d))
    isnan(t) && return convert(T, NaN)
    t == -Inf && return zero(T)
    μ, σ = mean(d), std(d)
    log_mgf = ξ * μ + (ξ^2 * σ^2) / 2
    t == Inf && return convert(T, exp(log_mgf))
    z_cdf = cdf(Normal(μ + ξ * σ^2, σ), t)
    return convert(T, exp(log_mgf) * z_cdf)
end

function exponential_moment_transform(d::Exponential, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), _safe_partype(d))
    isnan(t) && return convert(T, NaN)
    t <= 0 && return zero(T)
    λ = inv(scale(d))
    if t == Inf
        primal(ξ) < primal(λ) || throw(
            DomainError(
                ξ,
                "exponential_moment_transform requires " *
                    "xi < rate at t = Inf"
            )
        )
        return convert(T, λ / (λ - ξ))
    end
    u = -(λ - ξ) * t
    return convert(T, (λ * t) * _exp_rel_expm1(u))
end

function exponential_moment_transform(d::Uniform, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), _safe_partype(d))
    isnan(t) && return convert(T, NaN)
    c, hi = minimum(d), maximum(d)
    t <= c && return zero(T)
    b = min(t, hi)
    len = b - c
    w = hi - c
    return convert(T, exp(ξ * c) * (len / w) * _exp_rel_expm1(ξ * len))
end

function exponential_moment_transform(d::Gamma, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), _safe_partype(d))
    isnan(t) && return convert(T, NaN)
    t <= 0 && return zero(T)
    α, θ = shape(d), scale(d)
    λ = inv(θ)
    primal(ξ) < primal(λ) || throw(
        DomainError(
            ξ,
            "exponential_moment_transform requires " *
                "xi < 1/scale for Gamma"
        )
    )
    λ_eff = λ - ξ
    prefac = (λ / λ_eff)^α
    t == Inf && return convert(T, prefac)
    g = Gamma(α, inv(λ_eff); check_args = false)
    return convert(T, prefac * cdf_ad_safe(g, t))
end

function exponential_moment_transform(d::Erlang, ξ::Real, t::Real)
    g = Gamma(oftype(float(scale(d)), shape(d)), scale(d); check_args = false)
    return exponential_moment_transform(g, ξ, t)
end

function exponential_moment_transform(d::Chisq, ξ::Real, t::Real)
    g = Gamma(dof(d) / 2, oftype(float(dof(d)), 2); check_args = false)
    return exponential_moment_transform(g, ξ, t)
end

# ---------------------------------------------------------------------------
# Overflow-safe segment integral ∫_q^d exp(r * (d - u)) * f(u) du
# ---------------------------------------------------------------------------

function _has_tilted_closed_form(d::Union{Normal, Exponential, Uniform}, ::Real)
    return true
end
function _has_tilted_closed_form(d::Union{Gamma, Erlang}, r::Real)
    return primal(-r) < primal(inv(scale(d)))
end
function _has_tilted_closed_form(d::Chisq, r::Real)
    return primal(-r) < 0.5
end
_has_tilted_closed_form(::Any, ::Real) = false

# Evaluates ∫_q^d exp(r * (d - u)) * f(u) du where q <= d and d - q <= w,
# keeping exponent factors O(r * w) rather than factoring out exp(r * d).
function _tilted_segment_integral(comp::Normal, r::Real, q::Real, d::Real)
    μ, σ = mean(comp), std(comp)
    ξ = -r
    log_prefac = r * (d - μ) + (r^2 * σ^2) / 2
    shifted = Normal(μ + ξ * σ^2, σ)
    if primal(log_prefac) > 500
        T = promote_type(
            float(typeof(r)), float(typeof(d)), _safe_partype(comp)
        )
        if primal(d) >= primal(mean(shifted))
            lcc_q = q == -Inf ? zero(T) : logccdf_ad_safe(shifted, q)
            lcc_d = logccdf_ad_safe(shifted, d)
            return exp(log_prefac + logsubexp(lcc_q, lcc_d))
        else
            lc_d = logcdf_ad_safe(shifted, d)
            lc_q = q == -Inf ? convert(typeof(lc_d), -Inf) :
                logcdf_ad_safe(shifted, q)
            return exp(log_prefac + logsubexp(lc_d, lc_q))
        end
    end
    diff_cdf = q == -Inf ? cdf_ad_safe(shifted, d) :
        (cdf_ad_safe(shifted, d) - cdf_ad_safe(shifted, q))
    return exp(log_prefac) * diff_cdf
end

function _tilted_segment_integral(comp::Exponential, r::Real, q::Real, d::Real)
    d <= 0 && return zero(
        promote_type(float(typeof(r)), float(typeof(d)), _safe_partype(comp))
    )
    q0 = max(q, zero(q))
    d <= q0 && return zero(
        promote_type(float(typeof(r)), float(typeof(d)), _safe_partype(comp))
    )
    λ = inv(scale(comp))
    len = d - q0
    # ∫_{q0}^d exp(r*(d-u)) λ exp(-λ u) du
    # = λ * len * exp(r*(d - q0) - λ * q0) * _exp_rel_expm1(-(λ + r) * len)
    return λ * len * exp(r * len - λ * q0) * _exp_rel_expm1(-(λ + r) * len)
end

function _tilted_segment_integral(comp::Uniform, r::Real, q::Real, d::Real)
    c, hi = minimum(comp), maximum(comp)
    lo = max(q, c)
    up = min(d, hi)
    T = promote_type(float(typeof(r)), float(typeof(d)), _safe_partype(comp))
    up <= lo && return zero(T)
    len = up - lo
    w = hi - c
    return convert(T, exp(r * (d - lo)) * (len / w) * _exp_rel_expm1(-r * len))
end

function _tilted_segment_integral(comp::Gamma, r::Real, q::Real, d::Real)
    T = promote_type(float(typeof(r)), float(typeof(d)), _safe_partype(comp))
    d <= 0 && return zero(T)
    q0 = max(q, zero(q))
    d <= q0 && return zero(T)
    α, θ = shape(comp), scale(comp)
    λ = inv(θ)
    λ_eff = λ + r
    shifted = Gamma(α, inv(λ_eff); check_args = false)
    log_prefac = α * log(λ / λ_eff)
    # Use upper-tail logccdf subtraction when r * d is large to avoid exp(r * d)
    # overflow.
    if primal(r * d) > 500
        lcc_q = q0 <= 0 ? zero(T) : logccdf_ad_safe(shifted, q0)
        lcc_d = logccdf_ad_safe(shifted, d)
        return exp(r * d + log_prefac + logsubexp(lcc_q, lcc_d))
    end
    F_d = cdf_ad_safe(shifted, d)
    F_q = q0 <= 0 ? zero(F_d) : cdf_ad_safe(shifted, q0)
    return convert(T, exp(r * d + log_prefac) * (F_d - F_q))
end

function _tilted_segment_integral(comp::Erlang, r::Real, q::Real, d::Real)
    g = Gamma(
        oftype(float(scale(comp)), shape(comp)), scale(comp);
        check_args = false
    )
    return _tilted_segment_integral(g, r, q, d)
end

function _tilted_segment_integral(comp::Chisq, r::Real, q::Real, d::Real)
    g = Gamma(dof(comp) / 2, oftype(float(dof(comp)), 2); check_args = false)
    return _tilted_segment_integral(g, r, q, d)
end

# Direct quadrature fallback when no tilted transform closed form applies or
# when `r * w` is near zero (preserving exact `∂/∂r` without `0/0`
# cancellation).
function _tilted_quadrature_cdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real, solver
    )
    w = pmax - pmin
    denom = w * _exp_rel_expm1(r * w)
    if solver isa GaussLegendre
        cmin, cmax = minimum(comp), maximum(comp)
        u_lo = isfinite(cmax) && primal(x - cmax) > primal(pmin) ?
            (x - cmax) : pmin
        u_hi = isfinite(cmin) && primal(x - cmin) < primal(pmax) ?
            (x - cmin) : pmax
        mass_lo = if primal(u_lo) > primal(pmin)
            len_lo = u_lo - pmin
            (len_lo * _exp_rel_expm1(r * len_lo)) / denom
        else
            zero(float(denom))
        end
        primal(u_hi) <= primal(u_lo) && return mass_lo
        return mass_lo + integrate(
            solver,
            u -> cdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
            u_lo, u_hi
        )
    end
    return integrate(
        solver,
        u -> cdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
        pmin, pmax
    )
end

function _tilted_quadrature_pdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real, solver
    )
    w = pmax - pmin
    denom = w * _exp_rel_expm1(r * w)
    if solver isa GaussLegendre
        cmin, cmax = minimum(comp), maximum(comp)
        u_lo = isfinite(cmax) && primal(x - cmax) > primal(pmin) ?
            (x - cmax) : pmin
        u_hi = isfinite(cmin) && primal(x - cmin) < primal(pmax) ?
            (x - cmin) : pmax
        T = promote_type(
            float(typeof(pmin)), float(typeof(pmax)),
            float(typeof(r)), float(typeof(x)), _safe_partype(comp)
        )
        primal(u_hi) <= primal(u_lo) && return zero(T)
        return integrate(
            solver,
            u -> pdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
            u_lo, u_hi
        )
    end
    return integrate(
        solver,
        u -> pdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
        pmin, pmax
    )
end

# ---------------------------------------------------------------------------
# Public tilted-window evaluation API
# ---------------------------------------------------------------------------

@doc "
    tilted_window_cdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

CDF at `x` of `component + Z` where `Z` has exponential tilting parameter `r`
on `[pmin, pmax]` (density proportional to ``\\exp(r (z - p_{\\min}))``).

Uses quadrature when `abs(r * (pmax - pmin)) < 1e-4` to preserve
differentiability near `r = 0` without subtraction cancellation, uses
closed-form exponential-moment transforms for `Normal`, `Exponential`,
`Uniform`, `Gamma`, `Erlang`, and `Chisq` (when `-r < 1 / scale`), and falls
back to `method`'s quadrature solver otherwise.

# Arguments
- `component`: The distribution added to the window.
- `pmin`, `pmax`: Ends of the tilted window.
- `r`: Exponential tilting parameter of the window density.
- `x`: Evaluation point.

# Keyword Arguments
- `method`: Solver for the quadrature fallback (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.tilted_window_cdf(Gamma(2.0, 1.5), 0.0, 2.0, 0.2, 4.0)

# output

0.5721584952353405
```
"
function tilted_window_cdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    pmax > pmin || throw(ArgumentError("pmax must exceed pmin"))
    T = promote_type(
        float(typeof(pmin)), float(typeof(pmax)),
        float(typeof(r)), float(typeof(x)), _safe_partype(comp)
    )
    isnan(x) && return convert(T, NaN)
    cmin = minimum(comp)
    x <= cmin + pmin && return zero(T)
    x >= maximum(comp) + pmax && return one(T)

    w = pmax - pmin
    if !(method isa NumericSolver) && _has_tilted_closed_form(comp, r) &&
            abs(primal(r * w)) >= 1.0e-4
        d = x - pmin
        q = max(d - w, cmin)
        F_d = cdf_ad_safe(comp, d)
        F_q = q <= cmin ? zero(F_d) : cdf_ad_safe(comp, q)
        I_seg = _tilted_segment_integral(comp, r, q, d)
        val = F_q + (I_seg - (F_d - F_q)) / expm1(r * w)
        return convert(T, clamp(val, zero(val), one(val)))
    end

    solver =
        method isa FourierSolver ? _default_solver_payload() : method.solver
    val = _tilted_quadrature_cdf(comp, pmin, pmax, r, x, solver)
    return convert(T, clamp(val, zero(val), one(val)))
end

@doc """
    tilted_window_logcdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Log CDF at `x` of `component` convolved with an exponentially tilted window
on `[pmin, pmax]` with tilt `r`. See [`tilted_window_cdf`](@ref).

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Solver for the quadrature fallback (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.tilted_window_logcdf(Gamma(2.0, 1.5), 0.0, 2.0, 0.2, 4.0)

# output

-0.5583392364122911
```
"""
function tilted_window_logcdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    c = tilted_window_cdf(comp, pmin, pmax, r, x; method = method)
    T = typeof(c)
    isnan(x) && return convert(T, NaN)
    return c <= 0 ? convert(T, -Inf) : log(c)
end

@doc "
    tilted_window_ccdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Complementary CDF at `x` of `component` convolved with an exponentially tilted
window on `[pmin, pmax]` with tilt `r`. See [`tilted_window_cdf`](@ref).

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Solver for the quadrature fallback (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.tilted_window_ccdf(Gamma(2.0, 1.5), 0.0, 2.0, 0.2, 4.0)

# output

0.42784150476465954
```
"
function tilted_window_ccdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    c = tilted_window_cdf(comp, pmin, pmax, r, x; method = method)
    return one(c) - c
end

@doc "
    tilted_window_pdf(component, pmin, pmax, r, x; method = AnalyticalSolver())

Probability density at `x` of `component` convolved with an exponentially
tilted window on `[pmin, pmax]` with tilt `r`:
``f_{X+Z}(x) =
    \\frac{r}{e^{r w} - 1} \\int_q^d e^{r (d - u)} f_X(u)\\,\\mathrm{d}u``
where ``w = p_{\\max} - p_{\\min}``, ``d = x - p_{\\min}``, and
``q = \\max(d - w, \\min(\\mathrm{component}))``, evaluated via segment
transforms for `Normal`, `Exponential`, `Uniform`, `Gamma`, `Erlang`, and
`Chisq` (when `-r < 1 / scale`), and via quadrature otherwise.

# Arguments
- `component`, `pmin`, `pmax`, `r`, `x`: As for [`tilted_window_cdf`](@ref).

# Keyword Arguments
- `method`: Solver for the quadrature fallback (default `AnalyticalSolver()`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.tilted_window_pdf(Gamma(2.0, 1.5), 0.0, 2.0, 0.2, 4.0)

# output

0.1839541653736991
```
"
function tilted_window_pdf(
        comp, pmin::Real, pmax::Real, r::Real, x::Real;
        method::AbstractSolverMethod = AnalyticalSolver()
    )
    pmax > pmin || throw(ArgumentError("pmax must exceed pmin"))
    T = promote_type(
        float(typeof(pmin)), float(typeof(pmax)),
        float(typeof(r)), float(typeof(x)), _safe_partype(comp)
    )
    isnan(x) && return convert(T, NaN)
    cmin = minimum(comp)
    cmax = maximum(comp)
    (x <= cmin + pmin || x >= cmax + pmax) && return zero(T)

    if !(method isa NumericSolver) && _has_tilted_closed_form(comp, r)
        # f_{X+Z}(x) = (r / (exp(rw) - 1)) * ∫_q^d exp(r(d - u)) f_X(u) du
        w = pmax - pmin
        d = x - pmin
        q = max(d - w, cmin)
        I_seg = _tilted_segment_integral(comp, r, q, d)
        val = inv(w * _exp_rel_expm1(r * w)) * I_seg
        return convert(T, max(val, zero(val)))
    end

    solver =
        method isa FourierSolver ? _default_solver_payload() : method.solver
    val = _tilted_quadrature_pdf(comp, pmin, pmax, r, x, solver)
    return convert(T, max(val, zero(val)))
end
