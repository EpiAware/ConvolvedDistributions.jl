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
    T = promote_type(float(typeof(ξ)), float(typeof(t)), safe_partype(d))
    isnan(t) && return convert(T, NaN)
    t == -Inf && return zero(T)
    μ, σ = mean(d), std(d)
    log_mgf = ξ * μ + (ξ^2 * σ^2) / 2
    t == Inf && return convert(T, exp(log_mgf))
    z_cdf = cdf(Normal(μ + ξ * σ^2, σ), t)
    return convert(T, exp(log_mgf) * z_cdf)
end

function exponential_moment_transform(d::Exponential, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), safe_partype(d))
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
    T = promote_type(float(typeof(ξ)), float(typeof(t)), safe_partype(d))
    isnan(t) && return convert(T, NaN)
    c, hi = minimum(d), maximum(d)
    t <= c && return zero(T)
    b = min(t, hi)
    len = b - c
    w = hi - c
    return convert(T, exp(ξ * c) * (len / w) * _exp_rel_expm1(ξ * len))
end

function exponential_moment_transform(d::Gamma, ξ::Real, t::Real)
    T = promote_type(float(typeof(ξ)), float(typeof(t)), safe_partype(d))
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
            float(typeof(r)), float(typeof(d)), safe_partype(comp)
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
        promote_type(float(typeof(r)), float(typeof(d)), safe_partype(comp))
    )
    q0 = max(q, zero(q))
    d <= q0 && return zero(
        promote_type(float(typeof(r)), float(typeof(d)), safe_partype(comp))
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
    T = promote_type(float(typeof(r)), float(typeof(d)), safe_partype(comp))
    up <= lo && return zero(T)
    len = up - lo
    w = hi - c
    return convert(T, exp(r * (d - lo)) * (len / w) * _exp_rel_expm1(-r * len))
end

function _tilted_segment_integral(comp::Gamma, r::Real, q::Real, d::Real)
    T = promote_type(float(typeof(r)), float(typeof(d)), safe_partype(comp))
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
            float(typeof(r)), float(typeof(x)), safe_partype(comp)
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

# Survival-side mirror of `_tilted_quadrature_cdf`, so the far upper tail of
# a series family keeps its relative accuracy when it falls back to
# quadrature rather than reading `1 - cdf`.
function _tilted_quadrature_ccdf(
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
        mass_hi = if primal(u_hi) < primal(pmax)
            len_hi = pmax - u_hi
            exp(r * (u_hi - pmin)) * (len_hi * _exp_rel_expm1(r * len_hi)) /
                denom
        else
            zero(float(denom))
        end
        primal(u_hi) <= primal(u_lo) && return mass_hi
        return mass_hi + integrate(
            solver,
            u -> ccdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
            u_lo, u_hi
        )
    end
    return integrate(
        solver,
        u -> ccdf_ad_safe(comp, x - u) * (exp(r * (u - pmin)) / denom),
        pmin, pmax
    )
end

# ---------------------------------------------------------------------------
# Partial-moment series for Weibull, LogNormal and LogLogistic components
# ---------------------------------------------------------------------------
#
# These families have no closed-form truncated exponential-moment transform.
# Following the tilt-transform series of the primarycensored R package, the
# tilt factor is expanded in powers of `u`. With the segment partial moments
# ``M_n = ∫_q^d u^n f(u) du`` the excess of the tilted segment integral over
# the segment mass is
# ``D = ∫_q^d (e^{r (d - u)} - 1) f(u) du
#     = (e^{r d} - 1) M_0 + e^{r d} Σ_{n ≥ 1} (-r)^n M_n / n!``,
# so that
# ``F_{X+Z}(x) = F(q) + D / (e^{r w} - 1)``,
# ``S_{X+Z}(x) = S(q) - D / (e^{r w} - 1)`` and
# ``f_{X+Z}(x) = r (M_0 + D) / (e^{r w} - 1)``,
# with ``d = x - p_{\min}`` and ``q = \max(d - w, 0)``.
# Each family supplies ``\log M_n`` from tail-appropriate differences, so the
# series keeps its relative accuracy in both tails. Terms alternate for
# `r > 0`; where they cancel by more than `_TILT_SERIES_MAX_LOSS`, need more
# than `_TILT_SERIES_MAX_TERMS` terms or overflow, the caller falls back to
# quadrature.

const _TILT_SERIES_MAX_TERMS = 300
const _TILT_SERIES_MAX_LOSS = 1.0e5
const _TILT_SERIES_TOL = 1.0e-17
const _TILT_INNER_MAX_TERMS = 2000

_has_tilted_series(::Any) = false
_has_tilted_series(::Union{Weibull, LogNormal}) = true
# Very small shapes give moment orders `n / shape` that overflow.
_has_tilted_series(comp::LogLogistic) = primal(params(comp)[2]) >= 0.01

# log(F(b) - F(a)) for a < b, from the lower tails or, when `upper`, from the
# upper tails, so a difference within either tail keeps its relative accuracy.
function _log_cdf_diff(dist, a::Real, b::Real, upper::Bool)
    if upper
        la = logccdf_ad_safe(dist, a)
        return la + log1mexp(logccdf_ad_safe(dist, b) - la)
    end
    lb = logcdf_ad_safe(dist, b)
    return lb + log1mexp(logcdf_ad_safe(dist, a) - lb)
end

# ``\log M_n`` for `Weibull(k, λ)`: with ``x_t = (t / λ)^k``,
# ``M_n = λ^n Γ(1 + n / k) [P(1 + n / k, x_d) - P(1 + n / k, x_q)]``.
struct _WeibullTiltMoments{K <: Real, L <: Real, X <: Real}
    k::K
    logλ::L
    xq::X
    xd::X
    q_open::Bool
end

function _tilt_moments(comp::Weibull, q::Real, d::Real, q_open::Bool)
    k, λ = shape(comp), scale(comp)
    xd = (d / λ)^k
    xq = q_open ? zero(xd) : (q / λ)^k
    return _WeibullTiltMoments(k, log(λ), xq, xd, q_open)
end

function (m::_WeibullTiltMoments)(n::Int)
    s = 1 + n / m.k
    g = Gamma(s, one(s); check_args = false)
    lmass = m.q_open ? logcdf_ad_safe(g, m.xd) :
        _log_cdf_diff(g, m.xq, m.xd, primal(m.xq) > primal(s))
    return n * m.logλ + SpecialFunctions.loggamma(s) + lmass
end

# ``\log M_n`` for `LogNormal(μ, σ)`: with ``z_t = (\log t - μ) / σ``,
# ``M_n = e^{n μ + n^2 σ^2 / 2} [Φ(z_d - n σ) - Φ(z_q - n σ)]``.
struct _LogNormalTiltMoments{M <: Real, S <: Real, Z <: Real}
    μ::M
    σ::S
    zq::Z
    zd::Z
    q_open::Bool
end

function _tilt_moments(comp::LogNormal, q::Real, d::Real, q_open::Bool)
    μ, σ = meanlogx(comp), stdlogx(comp)
    zd = (log(d) - μ) / σ
    zq = q_open ? zero(zd) : (log(q) - μ) / σ
    return _LogNormalTiltMoments(μ, σ, zq, zd, q_open)
end

function (m::_LogNormalTiltMoments)(n::Int)
    s = n * m.σ
    std_normal = Normal()
    lmass = m.q_open ? logcdf_ad_safe(std_normal, m.zd - s) :
        _log_cdf_diff(std_normal, m.zq - s, m.zd - s, primal(m.zq - s) > 0)
    return n * m.μ + s^2 / 2 + lmass
end

# ``\log M_n`` for `LogLogistic(α, β)`: with ``A_t = (t / α)^β`` and
# ``a = n / β``, ``M_n = α^n ∫_{A_q}^{A_d} y^a (1 + y)^{-2} dy``.
struct _LogLogisticTiltMoments{B <: Real, L <: Real, X <: Real}
    β::B
    logα::L
    Aq::X
    Ad::X
    q_open::Bool
end

function _tilt_moments(comp::LogLogistic, q::Real, d::Real, q_open::Bool)
    α, β = params(comp)
    Ad = (d / α)^β
    Aq = q_open ? zero(Ad) : (q / α)^β
    return _LogLogisticTiltMoments(β, log(α), Aq, Ad, q_open)
end

function (m::_LogLogisticTiltMoments)(n::Int)
    seg = _loglogistic_segment(n / m.β, m.Aq, m.Ad, m.q_open)
    return n * m.logα + log(seg)
end

# ``∫_{A_1}^{A_2} y^a (1 + y)^{-2} dy`` for `0 ≤ A_1 < A_2`, split at `y = 1`
# and `y = 3` into the series of primarycensored's log-logistic partial
# moment ratio, each summed term by term over the segment so the difference
# of endpoints never cancels: a series in ``b = y / (1 + y) ≤ 1/2`` below 1,
# in ``τ = (y - 1) / (y + 1) ≤ 1/2`` on `[1, 3]`, and in ``1 / y ≤ 1/3``
# above 3. Returns `NaN` if a series fails to converge.
function _loglogistic_segment(a::Real, A1::Real, A2::Real, open::Bool)
    T = promote_type(float(typeof(a)), float(typeof(A1)), float(typeof(A2)))
    one_t, three_t = one(T), convert(T, 3)
    total = zero(T)
    if open || primal(A1) < 1
        lo_open = open || primal(A1) <= 0
        b1 = lo_open ? zero(T) : convert(T, A1 / (1 + A1))
        b2 = primal(A2) < 1 ? convert(T, A2 / (1 + A2)) : convert(T, 0.5)
        total += _loglogistic_small(convert(T, a), b1, b2, lo_open)
    end
    if primal(A2) > 1 && (open || primal(A1) < 3)
        lo_one = open || primal(A1) <= 1
        τ1 = lo_one ? zero(T) : convert(T, (A1 - 1) / (A1 + 1))
        τ2 = primal(A2) < 3 ? convert(T, (A2 - 1) / (A2 + 1)) :
            convert(T, 0.5)
        total += _loglogistic_mid(convert(T, a), τ1, τ2, lo_one)
    end
    if primal(A2) > 3
        lo = !open && primal(A1) > 3 ? convert(T, A1) : three_t
        total += _loglogistic_tail(convert(T, a), lo, convert(T, A2))
    end
    return total
end

# Σ_m (a)_m / m! (b_2^p - b_1^p) / p with p = a + m + 1: the binomial series
# of ∫ z^a (1 - z)^{-a} dz, positive term by term.
function _loglogistic_small(a::T, b1::T, b2::T, open::Bool) where {T <: Real}
    lr = open ? zero(T) : log(b1 / b2)
    lb2 = log(b2)
    c = one(T)
    total = zero(T)
    for m in 0:_TILT_INNER_MAX_TERMS
        p = a + m + 1
        frac = open ? one(T) : -expm1(p * lr)
        term = c * exp(p * lb2) * frac / p
        total += term
        if m > 2 * primal(a) + 2 && primal(term) <= _TILT_SERIES_TOL *
                primal(total)
            return total
        end
        c *= (a + m) / (m + 1)
    end
    return convert(T, NaN)
end

# ½ Σ_j e_j (τ_2^{j+1} - τ_1^{j+1}) / (j + 1), where e_j are the Taylor
# coefficients of exp(2 a atanh(τ)), from (1 - τ²) E' = 2 a E.
function _loglogistic_mid(a::T, τ1::T, τ2::T, open::Bool) where {T <: Real}
    lr = open ? zero(T) : log(τ1 / τ2)
    lτ2 = log(τ2)
    e_prev, e_cur = zero(T), one(T)
    total = zero(T)
    for j in 0:_TILT_INNER_MAX_TERMS
        p = j + 1
        frac = open ? one(T) : -expm1(p * lr)
        term = e_cur * exp(p * lτ2) * frac / p
        total += term
        if j > 2 * primal(a) + 2 && primal(term) <= _TILT_SERIES_TOL *
                primal(total)
            return total / 2
        end
        e_prev, e_cur = e_cur, (2 * a * e_cur + (j - 1) * e_prev) / (j + 1)
    end
    return convert(T, NaN)
end

# Σ_m (-1)^m (m + 1) ∫_{A_1}^{A_2} y^{a - 2 - m} dy for A_1 ≥ 3, from
# (1 + 1/y)^{-2} = Σ_m (-1)^m (m + 1) y^{-m}.
function _loglogistic_tail(a::T, A1::T, A2::T) where {T <: Real}
    lA1 = log(A1)
    ell = log(A2 / A1)
    total = zero(T)
    for m in 0:_TILT_INNER_MAX_TERMS
        e = a - 1 - m
        piece = exp(e * lA1) * ell * _exp_rel_expm1(e * ell)
        term = (m + 1) * piece
        total += isodd(m) ? -term : term
        if m > primal(a) + 1 && abs(primal(term)) <= _TILT_SERIES_TOL *
                abs(primal(total))
            return total
        end
    end
    return convert(T, NaN)
end

# Sums the series for D. Returns `(D, M0, ok)`, `ok` false where the series
# is not reliable.
function _tilted_moment_series(lm::L, r::Real, d::Real) where {L}
    rd = r * d
    M0 = exp(lm(0))
    D = expm1(rd) * M0
    T = typeof(D)
    primal(M0) > 0 || return (D, M0, true)
    abs_sum = abs(D)
    log_abs_r = log(abs(r))
    alternating = primal(r) > 0
    y = abs(primal(rd))
    log_fact = 0.0
    for n in 1:_TILT_SERIES_MAX_TERMS
        log_fact += log(n)
        L_n = rd + n * log_abs_r - log_fact + lm(n)
        pL = primal(L_n)
        (isnan(pL) || pL == Inf) && return (D, M0, false)
        term = pL == -Inf ? zero(T) : convert(T, exp(L_n))
        D += alternating && isodd(n) ? -term : term
        abs_sum += term
        if n + 1 > y && primal(term) * y / (n + 1 - y) <=
                _TILT_SERIES_TOL * primal(abs_sum)
            ok = isfinite(primal(D)) &&
                primal(abs_sum) <= _TILT_SERIES_MAX_LOSS * abs(primal(D))
            return (D, M0, ok)
        end
    end
    return (D, M0, false)
end

# Segment pieces for a series family at `d = x - pmin > 0`: the CDF and
# survival at `q`, the segment mass `M0`, the excess `D` and whether the
# series is reliable.
function _tilted_series_parts(comp, r::Real, w::Real, d::Real)
    q = d - w
    q_open = primal(q) <= 0
    F_q = q_open ? zero(float(d)) : cdf_ad_safe(comp, q)
    S_q = q_open ? one(float(d)) : ccdf_ad_safe(comp, q)
    # Cheap rejections: |r d| terms are needed, and for r > 0 the terms
    # cancel by at least exp(2 r q).
    y = abs(primal(r * d))
    lossy = primal(r) > 0 && 2 * primal(r * q) > log(_TILT_SERIES_MAX_LOSS)
    if y >= _TILT_SERIES_MAX_TERMS - 50 || lossy
        z = zero(promote_type(typeof(F_q), typeof(r * d)))
        return (; F_q, S_q, M0 = z, D = z, ok = false)
    end
    lm = _tilt_moments(comp, q, d, q_open)
    D, M0, ok = _tilted_moment_series(lm, r, d)
    return (; F_q, S_q, M0, D, ok)
end

# The series cancels as `r -> 0`, where quadrature keeps exact `∂/∂r`.
function _use_tilted_series(method, comp, r::Real, w::Real)
    return !(method isa NumericSolver) && _has_tilted_series(comp) &&
        abs(primal(r * w)) >= 1.0e-4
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
`Uniform`, `Gamma`, `Erlang`, and `Chisq` (when `-r < 1 / scale`), and a
partial-moment series for `Weibull`, `LogNormal`, and `LogLogistic`.
It falls back to `method`'s quadrature solver otherwise, including where the
series would cancel or need too many terms (large `abs(r) * x`).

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
        float(typeof(r)), float(typeof(x)), safe_partype(comp)
    )
    isnan(x) && return convert(T, NaN)
    cmin = minimum(comp)
    x <= cmin + pmin && return zero(T)
    x >= maximum(comp) + pmax && return one(T)

    w = pmax - pmin
    if _use_tilted_series(method, comp, r, w)
        parts = _tilted_series_parts(comp, r, w, x - pmin)
        if parts.ok
            val = parts.F_q + parts.D / expm1(r * w)
            return convert(T, clamp(val, zero(val), one(val)))
        end
    end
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
For `Weibull`, `LogNormal`, and `LogLogistic` it is computed from the
survival side, directly or by quadrature, so it keeps its relative accuracy
in the far upper tail; other families return `1 - cdf`.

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
    if !_has_tilted_series(comp)
        c = tilted_window_cdf(comp, pmin, pmax, r, x; method = method)
        return one(c) - c
    end
    pmax > pmin || throw(ArgumentError("pmax must exceed pmin"))
    T = promote_type(
        float(typeof(pmin)), float(typeof(pmax)),
        float(typeof(r)), float(typeof(x)), safe_partype(comp)
    )
    isnan(x) && return convert(T, NaN)
    x <= minimum(comp) + pmin && return one(T)
    x >= maximum(comp) + pmax && return zero(T)
    w = pmax - pmin
    if _use_tilted_series(method, comp, r, w)
        parts = _tilted_series_parts(comp, r, w, x - pmin)
        if parts.ok
            val = parts.S_q - parts.D / expm1(r * w)
            return convert(T, clamp(val, zero(val), one(val)))
        end
    end
    solver =
        method isa FourierSolver ? _default_solver_payload() : method.solver
    val = _tilted_quadrature_ccdf(comp, pmin, pmax, r, x, solver)
    return convert(T, clamp(val, zero(val), one(val)))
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
`Chisq` (when `-r < 1 / scale`), via a partial-moment series for `Weibull`,
`LogNormal`, and `LogLogistic`, and via quadrature otherwise.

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
        float(typeof(r)), float(typeof(x)), safe_partype(comp)
    )
    isnan(x) && return convert(T, NaN)
    cmin = minimum(comp)
    cmax = maximum(comp)
    (x <= cmin + pmin || x >= cmax + pmax) && return zero(T)

    w = pmax - pmin
    if _use_tilted_series(method, comp, r, w)
        parts = _tilted_series_parts(comp, r, w, x - pmin)
        if parts.ok
            val = inv(w * _exp_rel_expm1(r * w)) * (parts.M0 + parts.D)
            return convert(T, max(val, zero(val)))
        end
    end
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
