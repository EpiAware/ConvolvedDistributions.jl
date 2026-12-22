# 1D Characteristic-Function Fourier Cosine (COS) Engine for continuous
# additive trees (`Convolved` and `Difference`).
#
# Reference: Fang & Oosterlee (2008), SIAM J. Sci. Comput., adapted to
# epidemiological sum/difference delay trees using pure-real (re, im)
# characteristic functions and a primal-pinned truncation window [a, b].

const _FOURIER_TAIL = 1.0e-12

# Phase `wmax * span / nsub` (radians) that one sub-panel of the leaf
# characteristic function quadrature may cover. The 16-node rule stays accurate
# to about 1e-11 up to 24 radians and fails by 48, so 12 keeps a factor of two
# below the last safe value.
const _CF_RADIANS_PER_SUBPANEL = 12.0

# ---------------------------------------------------------------------------
# Finite-variance & Fourier applicability traits
# ---------------------------------------------------------------------------

_has_finite_variance(::Cauchy) = false
_has_finite_variance(::Levy) = false
_has_finite_variance(d::TDist) = primal(dof(d)) > 2
_has_finite_variance(d::Pareto) = primal(shape(d)) > 2
_has_finite_variance(d::InverseGamma) = primal(shape(d)) > 2
_has_finite_variance(d::BetaPrime) = primal(params(d)[2]) > 2
_has_finite_variance(d::LogLogistic) = primal(params(d)[2]) > 2
_has_finite_variance(d::Distributions.Frechet) = primal(shape(d)) > 2
_has_finite_variance(
    d::Union{
        Distributions.GeneralizedPareto, Distributions.GeneralizedExtremeValue,
    }
) = primal(shape(d)) < 1 / 2
_has_finite_variance(d::FDist) = primal(params(d)[2]) > 4
_has_finite_variance(d::Distributions.AffineDistribution) =
    _has_finite_variance(d.ρ)
function _has_finite_variance(d::UnivariateMixture)
    return all(_has_finite_variance, components(d))
end
_has_finite_variance(::Product) = false
_has_finite_variance(::Ratio) = false
_has_finite_variance(d::Convolved) = all(_has_finite_variance, d.components)
function _has_finite_variance(d::Difference)
    return _has_finite_variance(d.x) && _has_finite_variance(d.y)
end
_has_finite_variance(::DiscreteUnivariateDistribution) = false
_has_finite_variance(::ContinuousUnivariateDistribution) = true
_has_finite_variance(d) = _component_support(typeof(d)) === Continuous

function _supports_fourier(d::Convolved)
    return _components_support(d.components) === Continuous &&
        all(_supports_fourier, d.components)
end
function _supports_fourier(d::Difference)
    return _component_support(typeof(d.x)) === Continuous &&
        _component_support(typeof(d.y)) === Continuous &&
        _supports_fourier(d.x) &&
        _supports_fourier(d.y)
end
_supports_fourier(d) = _has_finite_variance(d)

function _check_fourier_support(d)
    _supports_fourier(d) || throw(
        ArgumentError(
            "FourierSolver requires a continuous additive tree with finite " *
                "component variances, got $(typeof(d))"
        )
    )
    return nothing
end

function _collapsed_leaf_count(components::Tuple)
    reduced = _collapse_analytic_pair(components)
    reduced === nothing && return sum(_additive_leaf_count, components)
    return _collapsed_leaf_count(reduced)
end

_additive_leaf_count(d::Convolved) = _collapsed_leaf_count(d.components)
function _additive_leaf_count(d::Difference)
    collapsed = difference_pair(d.x, d.y)
    collapsed === nothing || return _additive_leaf_count(collapsed)
    return _additive_leaf_count(d.x) + _additive_leaf_count(d.y)
end
_additive_leaf_count(::Any) = 1

# The COS frequencies are spaced `π / L` apart over a window of width `L`, and
# they must resolve the law's spread `σ`. Fewer than about `24 L / (π σ)` terms
# leave errors above 1e-6 on a window much wider than the mass, which heavy
# tails produce. The default route takes that many terms, at least the
# `FourierSolver` default, and keeps the quadrature route when they exceed the
# cap, where the frequency tables of the leaves would also grow quadratically.
const _FOURIER_TERMS_PER_SPREAD = 24
const _AUTO_FOURIER_MAX_TERMS = 2048

# A law with no moments to size the terms from keeps the quadrature route: a
# duck type, or a truncated or censored law, for most of which `Distributions`
# has no variance.
_has_moments(::Any) = false
_has_moments(::Distributions.UnivariateDistribution) = true
_has_moments(::Union{Distributions.Truncated, Distributions.Censored}) = false
_has_moments(d::UnivariateMixture) = all(_has_moments, components(d))
_has_moments(d::Convolved) = all(_has_moments, d.components)
_has_moments(d::Difference) = _has_moments(d.x) && _has_moments(d.y)

function _auto_fourier_terms(d)
    a, b = _fourier_bounds(d)
    spread = Distributions.std(primal_distribution(d))
    terms = _FOURIER_TERMS_PER_SPREAD * (b - a) / (pi * spread)
    # A huge or non-finite count only has to exceed the cap, so it is clamped
    # before it becomes an integer. Match `terms`'s type so both branches stay
    # concrete under strict Enzyme type analysis.
    limit = oftype(terms, 2 * _AUTO_FOURIER_MAX_TERMS)
    return ceil(Int, isnan(terms) ? limit : min(terms, limit))
end

# Terms are cheap where every leaf has its characteristic function in closed
# form. Tables for the others grow with the square of the terms.
_auto_fourier_solver(d) = FourierSolver(
    _all_analytic_cf(d) ? _AUTO_FOURIER_MAX_TERMS :
        max(512, _auto_fourier_terms(d))
)
_all_analytic_cf(d::Convolved) = all(_all_analytic_cf, d.components)
_all_analytic_cf(d::Difference) = _all_analytic_cf(d.x) && _all_analytic_cf(d.y)
_all_analytic_cf(d) = _has_analytic_cf(d)

# Near its lower end a sum has mass `u^k` within `u`, with `k` the total of the
# powers of its leaves. The error of a fixed number of terms falls as the terms
# to the power `-k`, and of the density to the power `1 - k`. At six it is below
# about 1e-11; the powers are read to a few per cent. A leaf whose own density
# diverges, with a power below one, also has a characteristic function that is
# hard to integrate.
const _AUTO_FOURIER_SMOOTHNESS = 5.8
function _is_fourier_smooth(d, derivatives)
    powers = _leaf_powers(d)
    return all(>(0.99), powers) &&
        sum(powers) - derivatives >= _AUTO_FOURIER_SMOOTHNESS
end
_leaf_powers(d::Convolved) = _join(map(_leaf_powers, d.components)...)
_leaf_powers(d::Difference) = _join(_leaf_powers(d.x), _leaf_powers(d.y))
_leaf_powers(d) = (minimum(_end_powers(d, _mesh_points(d, Float64))),)
_join(a::Tuple) = a
_join(a::Tuple, b::Tuple, rest...) = _join((a..., b...), rest...)

function _should_auto_fourier(d, method::AnalyticalSolver, derivatives = 0)
    return method.solver isa GaussLegendre &&
        method.solver == _default_solver_payload() &&
        _additive_leaf_count(d) >= 3 &&
        _supports_fourier(d) &&
        _has_moments(d) &&
        _auto_fourier_terms(d) <= _AUTO_FOURIER_MAX_TERMS &&
        _is_fourier_smooth(d, derivatives) &&
        # The COS expansion assumes a proper law, so a defective component
        # (total mass below one) keeps the quadrature route.
        occurrence_probability(d) == 1
end

# The default route for a sum it suits: Fourier inversion where its error is
# small beside the value, and quadrature in the tails, where it is not.
function _auto_fourier(generic::F, d, components, x::Real, method) where {F}
    # The tables of a leaf with no closed characteristic function are worth
    # building for a batch, or for a sum that quadrature would nest more deeply.
    _all_analytic_cf(d) || _additive_leaf_count(d) > 3 ||
        return generic(d, components, x, NumericSolver(method.solver))
    value = generic(d, components, x, _auto_fourier_solver(d))
    return _fourier_or_numeric(generic, d, components, x, method, value)
end
function _auto_fourier(
        generic::F, d, components, xs::AbstractVector, method
    ) where {F}
    values = generic(d, components, xs, _auto_fourier_solver(d))
    # Strict Enzyme refuses a closure over the law and the constant points.
    out = similar(values)
    for i in eachindex(xs, values)
        out[i] = _fourier_or_numeric(
            generic, d, components, xs[i], method, values[i]
        )
    end
    return out
end
function _fourier_or_numeric(
        generic::F, d, components, x, method, value
    ) where {F}
    _fourier_resolves(_quantity(generic), d, primal(value)) && return value
    numeric = generic(d, components, x, NumericSolver(method.solver))
    return oftype(value, numeric)
end

# What each generic returns: a probability or a density, and whether its log.
_quantity(::Union{typeof(convolved_cdf), typeof(difference_cdf)}) = (0, false)
_quantity(::Union{typeof(convolved_ccdf), typeof(difference_ccdf)}) = (0, false)
_quantity(::Union{typeof(convolved_logcdf), typeof(difference_logcdf)}) =
    (0, true)
_quantity(::Union{typeof(convolved_logccdf), typeof(difference_logccdf)}) =
    (0, true)
_quantity(::Union{typeof(convolved_pdf), typeof(difference_pdf)}) = (1, false)
_quantity(::Union{typeof(convolved_logpdf), typeof(difference_logpdf)}) =
    (1, true)

# Whether a value is large enough for its error to be below about 1e-6 of it. A
# density is taken over the width of the window, some thirty spreads.
function _fourier_resolves((derivatives, is_log), d, value)
    size = is_log ? exp(value) : value
    analytic = _all_analytic_cf(d)
    derivatives == 0 && return size > (analytic ? 1.0e-6 : 1.0e-5)
    return size * _fourier_width(d) > (analytic ? 1.0e-5 : 0.1)
end
function _fourier_width(d)
    a, b = _fourier_bounds(d)
    return b - a
end

# ---------------------------------------------------------------------------
# Primal-pinned support window [a, b]
# ---------------------------------------------------------------------------

function _fourier_leaf_bounds(comp)
    cmin = minimum(comp)
    cmax = maximum(comp)
    lo = isfinite(cmin) ? float(primal(cmin)) :
        _window_quantile(comp, _FOURIER_TAIL)
    hi = isfinite(cmax) ? float(primal(cmax)) :
        _window_quantile(comp, 1 - _FOURIER_TAIL)
    return Float64(lo), Float64(hi)
end

# `map` over the component tuple, rather than a loop, so each element type
# is resolved separately for a heterogeneous tuple (a `Gamma` next to a
# `Difference`).
function _fourier_bounds(d::Convolved)
    bounds = map(_fourier_bounds, d.components)
    return sum(first, bounds), sum(last, bounds)
end

function _fourier_bounds(d::Difference)
    xlo, xhi = _fourier_bounds(d.x)
    ylo, yhi = _fourier_bounds(d.y)
    return xlo - yhi, xhi - ylo
end

_fourier_bounds(d) = _fourier_leaf_bounds(d)

# ---------------------------------------------------------------------------
# Pure-real characteristic functions (re, im) at frequency w
# ---------------------------------------------------------------------------

_has_analytic_cf(::Normal) = true
_has_analytic_cf(::Gamma) = true
_has_analytic_cf(::Exponential) = true
_has_analytic_cf(::Erlang) = true
_has_analytic_cf(::Chisq) = true
_has_analytic_cf(::Uniform) = true
_has_analytic_cf(::Dirac) = true
_has_analytic_cf(::Laplace) = true
_has_analytic_cf(d::Distributions.AffineDistribution) = _has_analytic_cf(d.ρ)
_has_analytic_cf(d::UnivariateMixture) = all(_has_analytic_cf, components(d))
_has_analytic_cf(::Any) = false

@inline function _cf_re_im(d::Normal, w::Real)
    mu, sig = mean(d), std(d)
    amp = exp(-(sig * w)^2 / 2)
    s, c = sincos(mu * w)
    return amp * c, amp * s
end

@inline function _gamma_cf_re_im(a::Real, th::Real, w::Real)
    u = th * w
    amp = (1 + u * u)^(-(a / 2))
    s, c = sincos(a * atan(u))
    return amp * c, amp * s
end

@inline function _cf_re_im(d::Gamma, w::Real)
    return _gamma_cf_re_im(shape(d), scale(d), w)
end

@inline function _cf_re_im(d::Exponential, w::Real)
    u = scale(d) * w
    invr2 = inv(1 + u * u)
    return invr2, u * invr2
end

@inline function _cf_re_im(d::Erlang, w::Real)
    return _gamma_cf_re_im(shape(d), scale(d), w)
end

@inline function _cf_re_im(d::Chisq, w::Real)
    return _gamma_cf_re_im(dof(d) / 2, 2, w)
end

@inline function _cf_re_im(d::Uniform, w::Real)
    lo, hi = minimum(d), maximum(d)
    mid = (lo + hi) / 2
    hw = ((hi - lo) / 2) * w
    sincv =
        abs(primal(hw)) < 1.0e-6 ? (1 - hw^2 / 6 + hw^4 / 120) : sin(hw) / hw
    s, c = sincos(mid * w)
    return sincv * c, sincv * s
end

@inline function _cf_re_im(d::Dirac, w::Real)
    s, c = sincos(d.value * w)
    return c, s
end

@inline function _cf_re_im(d::Laplace, w::Real)
    mu, th = location(d), scale(d)
    u = th * w
    amp = inv(1 + u * u)
    s, c = sincos(mu * w)
    return amp * c, amp * s
end

@inline function _cf_re_im(d::Distributions.AffineDistribution, w::Real)
    re, im = _cf_re_im(d.ρ, d.σ * w)
    s, c = sincos(d.μ * w)
    return re * c - im * s, re * s + im * c
end

function _cf_re_im(d::UnivariateMixture, w::Real)
    cs = components(d)
    ps = probs(d)
    r0, i0 = _cf_re_im(cs[1], w)
    re = ps[1] * r0
    im = ps[1] * i0
    for idx in 2:length(cs)
        ri, ii = _cf_re_im(cs[idx], w)
        re += ps[idx] * ri
        im += ps[idx] * ii
    end
    return re, im
end

# Quadrature characteristic function over quantile panels for non-CF leaves
# (e.g. LogNormal, Weibull, Beta, custom continuous leaves). Sub-panel counts
# depend only on primal endpoint bounds and max frequency, keeping control flow
# strictly constant wrt AD parameters.
function _leaf_cf_grid(d, ws::AbstractVector{Tw}) where {Tw <: AbstractFloat}
    lo, hi = _fourier_leaf_bounds(d)
    # The outer panels run from the window ends to the outermost quantile
    # breaks, so the 1e-6 tails beyond those breaks are not dropped.
    breaks = vcat(lo, _panel_breaks(d, lo, hi), hi)
    wmax = isempty(ws) ? 0.0 : Float64(ws[end])
    ts, wts = _cf_nodes(breaks, wmax)

    if isempty(ts)
        Tz = promote_type(Tw, typeof(pdf_ad_safe(d, Tw(lo))))
        return zeros(Tz, length(ws)), zeros(Tz, length(ws))
    end

    # Only the density values depend on the differentiated parameters. The
    # cosine and sine tables are constants, so the grid is two matrix-vector
    # products and an AD tape holds one value per node, not one per node and
    # frequency.
    dens = [Tw(wts[m]) * pdf_ad_safe(d, Tw(ts[m])) for m in eachindex(ts)]
    cos_table, sin_table = _cf_tables(ws, ts)
    return cos_table * dens, sin_table * dens
end

# Quadrature nodes and weights of the leaf characteristic function over the
# panels `breaks`, as Float64 constants of the primal bounds. The sub-panel
# count follows the phase `wmax * span` alone, so control flow never depends on
# the differentiated parameters; every AD backend treats the result as a
# constant.
function _cf_nodes(breaks::AbstractVector, wmax::Real)
    nodes = _PANEL_GL.nodes
    weights = _PANEL_GL.weights
    ts = Float64[]
    wts = Float64[]
    for i in 1:(length(breaks) - 1)
        plo = breaks[i]
        span = breaks[i + 1] - plo
        span <= 0.0 && continue
        # No cap on `nsub`: a wide outer panel of a heavy-tailed leaf needs
        # as many sub-panels as its phase demands to keep the grid accurate.
        nsub = max(1, ceil(Int, (wmax * span) / _CF_RADIANS_PER_SUBPANEL))
        sub_w = span / nsub
        half = 0.5 * sub_w
        for sub in 0:(nsub - 1)
            mid = plo + (sub + 0.5) * sub_w
            for q in eachindex(nodes)
                push!(ts, mid + half * nodes[q])
                push!(wts, half * weights[q])
            end
        end
    end
    return ts, wts
end

# Cosine and sine of every frequency at every node, as constants. The
# frequencies are equally spaced, `ws[k] = k * ws[1]`, so `e^{i w_k t}` follows
# from `e^{i w_1 t}` by one complex multiplication per frequency, in place of a
# `sincos` call. A table of this size is kept off the AD tape.
function _cf_tables(ws::AbstractVector{Tw}, ts::AbstractVector) where {Tw}
    cos_table = Matrix{Tw}(undef, length(ws), length(ts))
    sin_table = Matrix{Tw}(undef, length(ws), length(ts))
    for m in eachindex(ts)
        s1, c1 = sincos(ws[1] * Tw(ts[m]))
        c, s = c1, s1
        for k in eachindex(ws)
            cos_table[k, m] = c
            sin_table[k, m] = s
            c, s = c * c1 - s * s1, s * c1 + c * s1
        end
    end
    return cos_table, sin_table
end

function _tree_cf_grid(d, ws::AbstractVector{Tw}) where {Tw <: AbstractFloat}
    if _has_analytic_cf(d)
        r1, i1 = _cf_re_im(d, ws[1])
        re_out = Vector{typeof(r1)}(undef, length(ws))
        im_out = Vector{typeof(i1)}(undef, length(ws))
        re_out[1] = r1
        im_out[1] = i1
        for k in 2:length(ws)
            re_out[k], im_out[k] = _cf_re_im(d, ws[k])
        end
        return re_out, im_out
    end
    return _leaf_cf_grid(d, ws)
end

function _tree_cf_grid(
        d::Convolved, ws::AbstractVector{Tw}
    ) where {Tw <: AbstractFloat}
    re_acc, im_acc = _tree_cf_grid(d.components[1], ws)
    for idx in 2:length(d.components)
        re_c, im_c = _tree_cf_grid(d.components[idx], ws)
        re_next = map(
            (r1, i1, r2, i2) -> r1 * r2 - i1 * i2,
            re_acc, im_acc, re_c, im_c
        )
        im_next = map(
            (r1, i1, r2, i2) -> r1 * i2 + i1 * r2,
            re_acc, im_acc, re_c, im_c
        )
        re_acc, im_acc = re_next, im_next
    end
    return re_acc, im_acc
end

function _tree_cf_grid(
        d::Difference, ws::AbstractVector{Tw}
    ) where {Tw <: AbstractFloat}
    rx, ix = _tree_cf_grid(d.x, ws)
    ry, iy = _tree_cf_grid(d.y, ws)
    re_out = map((r1, i1, r2, i2) -> r1 * r2 + i1 * i2, rx, ix, ry, iy)
    im_out = map((r1, i1, r2, i2) -> i1 * r2 - r1 * i2, rx, ix, ry, iy)
    return re_out, im_out
end

# ---------------------------------------------------------------------------
# COS coefficients & scalar/batched evaluation
# ---------------------------------------------------------------------------

# EpiAwareADTools' `safe_partype` folds the fields of a plain value; a
# combination holds its components in fields that fold does not reach.
EpiAwareADTools.safe_partype(d::Convolved) =
    promote_type(map(safe_partype, d.components)...)
EpiAwareADTools.safe_partype(d::Union{Difference, Product, Ratio}) =
    promote_type(safe_partype(d.x), safe_partype(d.y))
EpiAwareADTools.safe_partype(d::Compound) =
    promote_type(safe_partype(d.count), safe_partype(d.summand))

# `Distributions.partype` of a combination is the promotion of its components'
# parameter types, so a component with `Dual` or tracked parameters gives a
# `Dual` or tracked answer. Without these the fallback reads `params`, which
# holds no number, and answers `Float64`, which then fails to hold a `Dual`.
Distributions.partype(d::Convolved) = safe_partype(d)
Distributions.partype(d::Union{Difference, Product, Ratio}) = safe_partype(d)
Distributions.partype(d::Compound) = safe_partype(d)

function _fourier_coeffs(d, n::Int, ::Type{Tw}) where {Tw <: AbstractFloat}
    a, b = _fourier_bounds(d)
    L = b - a
    if !(L > eps(Float64))
        return a, b, Tw[]
    end
    invL = inv(Tw(L))
    a_T = Tw(a)
    ws = Tw[k * Tw(pi) * invL for k in 1:(n - 1)]
    re, im = _tree_cf_grid(d, ws)
    Ak = map(ws, re, im) do w, r, imv
        s, c = sincos(w * a_T)
        r * c + imv * s
    end
    return a, b, Ak
end

function _fourier_pdf_from_coeffs(a::Float64, b::Float64, Ak, d, x::Real)
    T = promote_type(float(typeof(x)), float(safe_partype(d)), eltype(Ak))
    isnan(x) && return convert(T, NaN)
    (x <= minimum(d) || x >= maximum(d)) && return zero(T)
    L = b - a
    !(L > eps(Float64)) && return zero(T)
    (x <= a || x >= b) && return zero(T)
    invL = inv(T(L))
    u = T(pi) * (T(x) - T(a)) * invL
    su, cu = sincos(u)
    ck = one(cu)
    sk = zero(su)
    # The constant term is the total mass, not one, for a defective law.
    acc = _occ_as(T, occurrence_probability(d)) * invL
    two_invL = 2 * invL
    for k in eachindex(Ak)
        ck_next = ck * cu - sk * su
        sk = sk * cu + ck * su
        ck = ck_next
        acc += two_invL * Ak[k] * ck
    end
    return max(acc, zero(acc))
end

function _fourier_cdf_from_coeffs(a::Float64, b::Float64, Ak, d, x::Real)
    T = promote_type(float(typeof(x)), float(safe_partype(d)), eltype(Ak))
    isnan(x) && return convert(T, NaN)
    x <= minimum(d) && return zero(T)
    mass = _occ_as(T, occurrence_probability(d))
    x >= maximum(d) && return mass
    L = b - a
    if !(L > eps(Float64))
        return x < a ? zero(T) : mass
    end
    x <= a && return zero(T)
    x >= b && return mass
    invL = inv(T(L))
    u = T(pi) * (T(x) - T(a)) * invL
    su, cu = sincos(u)
    ck = one(cu)
    sk = zero(su)
    acc = mass * (T(x) - T(a)) * invL
    two_over_pi = 2 / T(pi)
    for k in eachindex(Ak)
        ck_next = ck * cu - sk * su
        sk = sk * cu + ck * su
        ck = ck_next
        acc += (two_over_pi / k) * Ak[k] * sk
    end
    return clamp(acc, zero(acc), one(acc))
end

function _fourier_pdf(d, n::Int, x::Real)
    _check_fourier_support(d)
    Tw = promote_type(
        typeof(primal(zero(float(safe_partype(d))))),
        typeof(primal(float(x)))
    )
    a, b, Ak = _fourier_coeffs(d, n, Tw)
    return _fourier_pdf_from_coeffs(a, b, Ak, d, x)
end

function _fourier_pdf(d, n::Int, xs::AbstractVector{<:Real})
    _check_fourier_support(d)
    Tw = promote_type(
        typeof(primal(zero(float(safe_partype(d))))),
        typeof(primal(float(zero(eltype(xs)))))
    )
    a, b, Ak = _fourier_coeffs(d, n, Tw)
    return _fourier_eval(_fourier_pdf_from_coeffs, a, b, Ak, d, xs)
end

function _fourier_logpdf(d, n::Int, x::Real)
    p = _fourier_pdf(d, n, x)
    T = typeof(p)
    isnan(x) && return convert(T, NaN)
    insupport(d, x) || return convert(T, -Inf)
    return p <= 0 ? convert(T, -Inf) : log(p)
end

function _fourier_logpdf(d, n::Int, xs::AbstractVector{<:Real})
    ps = _fourier_pdf(d, n, xs)
    T = eltype(ps)
    out = Vector{T}(undef, length(xs))
    for i in eachindex(xs)
        out[i] = _fourier_logpdf_point(d, xs[i], ps[i], T)
    end
    return out
end

function _fourier_logpdf_point(d, xi, p, ::Type{T}) where {T}
    isnan(xi) && return convert(T, NaN)
    insupport(d, xi) || return convert(T, -Inf)
    return p <= 0 ? convert(T, -Inf) : log(p)
end

# Evaluate `from_coeffs` at every point of `xs` with a plain loop, not a `map`
# closure: the closure would hold the constant coefficient arrays next to the
# differentiated law, which Enzyme without runtime activity rejects.
function _fourier_eval(from_coeffs::F, a, b, Ak, d, xs) where {F}
    isempty(xs) && return map(xi -> from_coeffs(a, b, Ak, d, xi), xs)
    first_value = from_coeffs(a, b, Ak, d, xs[firstindex(xs)])
    out = Vector{typeof(first_value)}(undef, length(xs))
    for (j, i) in enumerate(eachindex(xs))
        out[j] = from_coeffs(a, b, Ak, d, xs[i])
    end
    return out
end

function _fourier_cdf(d, n::Int, x::Real)
    _check_fourier_support(d)
    Tw = promote_type(
        typeof(primal(zero(float(safe_partype(d))))),
        typeof(primal(float(x)))
    )
    a, b, Ak = _fourier_coeffs(d, n, Tw)
    return _fourier_cdf_from_coeffs(a, b, Ak, d, x)
end

function _fourier_cdf(d, n::Int, xs::AbstractVector{<:Real})
    _check_fourier_support(d)
    Tw = promote_type(
        typeof(primal(zero(float(safe_partype(d))))),
        typeof(primal(float(zero(eltype(xs)))))
    )
    a, b, Ak = _fourier_coeffs(d, n, Tw)
    return _fourier_eval(_fourier_cdf_from_coeffs, a, b, Ak, d, xs)
end

function _fourier_logcdf(d, n::Int, x::Real)
    c = _fourier_cdf(d, n, x)
    T = typeof(c)
    isnan(x) && return convert(T, NaN)
    return c <= 0 ? convert(T, -Inf) : log(c)
end

function _fourier_ccdf(d, n::Int, x::Real)
    c = _fourier_cdf(d, n, x)
    return one(c) - c
end

function _fourier_logccdf(d, n::Int, x::Real)
    q = _fourier_ccdf(d, n, x)
    T = typeof(q)
    isnan(x) && return convert(T, NaN)
    return q <= 0 ? convert(T, -Inf) : log(q)
end
