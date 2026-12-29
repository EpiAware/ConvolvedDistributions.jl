# A delay plus an `ExponentiallyTilted` window, as for a primary event in a
# growing epidemic. Any delay has a short integral over the window. Some also
# have a closed form, which is faster and is used where it does not lose digits.
#
# With `d = x - a` and `q = d - w` the reach of the window, let `M` be the mass
# of the delay on `[q, d]`, `I = ∫_q^d exp(r (d - u)) f(u) du` and `D = I - M`.
# Then, with `rel(v) = (exp(v) - 1) / v`,
#   pdf  = I / (w rel(r w))
#   cdf  = F(q) + D / (exp(r w) - 1)
#   ccdf = S(q) - D / (exp(r w) - 1).
# All are divided by `exp(r w)` for a positive tilt, so that they stay finite.
# `shift` is the log of that.

const _TiltedNotUniform = Union{Exponential, Normal, Gamma, Erlang, Chisq}
const _TiltedLaw = Union{Uniform, _TiltedNotUniform}

# `(I, D, e, f)`, with bounds `e` and `f` on the rounding errors of `I` and `D`,
# which are infinite where the form does not apply.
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

# Largest relative error a closed form may have.
const _TILTED_ERROR = 1.0e-11
# A smaller tilt over the window than this loses digits of the derivatives.
const _SMALL_TILT = 1.0e-4

const _BesideTilt{D} = Union{
    Tuple{D, ExponentiallyTilted}, Tuple{ExponentiallyTilted, D},
}
_law_and_tilt(parts) =
    parts[2] isa ExponentiallyTilted ? parts : reverse(parts)

# Closed forms cancel, more so in a narrow window, so a smaller number than a
# `Float64` is widened for them.
_is_small(::Type{T}) where {T} =
    typeof(primal(zero(T))) <: Union{Float16, Float32}
_double(x::Real) = 1.0 * x
_double(xs::AbstractVector) = map(_double, xs)
_double(d::Distribution) = map_params(_double, d)

# Each quantity and a bound on its relative error, from `f = pdf` and
# `excess = D / (exp(r w) - 1)`. The log of a tail near one is found from the
# other tail.
_from_terms(::typeof(convolved_pdf), comp, q, f, excess, e_f, e) =
    f, e_f / primal(f)
_from_terms(::typeof(convolved_logpdf), comp, q, f, excess, e_f, e) =
    _log_or_none(f), e_f / primal(f)
function _from_terms(::typeof(convolved_cdf), comp, q, f, excess, e_f, e)
    p = cdf_ad_safe(comp, q) + excess
    return p, e / primal(p)
end
function _from_terms(::typeof(convolved_ccdf), comp, q, f, excess, e_f, e)
    p = ccdf_ad_safe(comp, q) - excess
    return p, e / primal(p)
end
for (logf, f, other) in (
        (:convolved_logcdf, :convolved_cdf, :convolved_ccdf),
        (:convolved_logccdf, :convolved_ccdf, :convolved_cdf),
    )
    @eval function _from_terms(::typeof($logf), terms...)
        p, error = _from_terms($f, terms...)
        primal(p) > _NEAR_ONE || return _log_or_none(p), error
        rest, error = _from_terms($other, terms...)
        return log1p(-rest), error
    end
end
# A value that underflows has no accurate slope, and is left to the numeric
# route.
_log_or_none(p) = _underflows(p) ? oftype(p, -Inf) : log(p)

# The closed form where it is accurate, else the numeric route.
function _tilted_value(generic::F, d, parts, x, method) where {F}
    T = float(promote_type(safe_partype(d), typeof(x)))
    if _is_small(T)
        wide = map(_double, parts)
        p = generic(Convolved(wide, method), wide, _double(x), method)
        return convert(T, p)
    end
    comp, window = _law_and_tilt(parts)
    a, b, r = params(window)
    w, u = b - a, x - a
    v = r * w
    if abs(primal(v)) >= _SMALL_TILT &&
            minimum(comp) + a < x < maximum(comp) + b
        I, D, e, f = _tilted_terms(comp, r, u - w, u, _max2(v, zero(v)))
        # `rel(v)`, over `exp(v)` for a positive tilt.
        rel = _exp_rel_expm1(-abs(v))
        p, error = _from_terms(
            generic, comp, u - w, I / (w * rel), D / (v * rel),
            e / abs(primal(w * rel)), f / abs(primal(v * rel))
        )
        isfinite(primal(p)) && 0 <= error <= _TILTED_ERROR &&
            return convert(T, p)
    end
    return convert(T, generic(d, parts, x, NumericSolver(method.solver)))
end

# The density of any law beside a `Uniform` is exact already.
for (f, D) in (
        (:convolved_cdf, :_TiltedLaw), (:convolved_logcdf, :_TiltedLaw),
        (:convolved_ccdf, :_TiltedLaw), (:convolved_logccdf, :_TiltedLaw),
        (:convolved_pdf, :_TiltedNotUniform),
        (:convolved_logpdf, :_TiltedNotUniform),
    )
    @eval $f(
        d::Convolved, parts::_BesideTilt{<:$D}, x::Real, m::AnalyticalSolver
    ) = _tilted_value($f, d, parts, x, m)
end

# For these a closed form at each point is faster than a batch that shares its
# quadrature. Near no tilt there is no closed form. An `Erlang` is left out, as
# its gradient at each point is slow with Mooncake.
const _QuickTilted = Union{Exponential, Normal, Gamma, Chisq}
function has_point_method(
        ::Union{
            typeof(convolved_cdf), typeof(convolved_pdf),
            typeof(convolved_logpdf),
        }, parts::_BesideTilt{<:_QuickTilted}
    )
    _, window = _law_and_tilt(parts)
    return abs(primal(window.r * (window.b - window.a))) >= _SMALL_TILT
end

# Where a value underflows, its log is that of the integral over the window, by
# a fixed rule on the log scale.
function _log_at(f::F, d::Convolved{<:_BesideTilt}, x, p) where {F}
    _underflows(p) || return log(p)
    comp, window = _law_and_tilt(d.components)
    lo = _max2(minimum(window), x - maximum(comp))
    hi = _min2(maximum(window), x - minimum(comp))
    total = oftype(p, -Inf)
    lo < hi || return total
    mid, half = (lo + hi) / 2, (hi - lo) / 2
    nodes, weights = _CONVOLVED_GL.nodes, _CONVOLVED_GL.weights
    # By index, as Enzyme forward refuses a `zip` of the two.
    for i in eachindex(nodes, weights)
        u = mid + half * nodes[i]
        term = f(comp, x - u) + logpdf(window, u) + log(weights[i] * half)
        primal(term) == -Inf && continue
        total = primal(total) == -Inf ? oftype(total, term) :
            oftype(total, logaddexp(total, term))
    end
    return total
end

# The numeric route: with `f` the density and `F` the CDF of the delay, and `W`
# the CDF of the window,
#   cdf(x) = F(x - b) + ∫ f(t) W(x - t) dt
# over `x - b < t < x - a`, as `W` is one below that. The survival and the
# density are the same with those of the window. The mesh that serves any pair
# costs more than this whole integral, so it is only used for a delay whose scale
# is not known or is far below the width of the window, and for a solver that the
# user chose.
const _DefaultRule = Union{
    AnalyticalSolver{<:GaussLegendre{<:Any, true}},
    NumericSolver{<:GaussLegendre{<:Any, true}},
}
const _TiltedSum = Convolved{<:_BesideTilt, <:_DefaultRule}

const _DAY_GL = _GL(12)
# A panel is at most this many times the scale of the delay, its distance from
# the start of the delay, and the distance over which a tail and the tilt change
# by a factor of `e`. The error is then below `1e-12`.
const _SCALES_PER_PANEL = 2.0
const _RATES_PER_PANEL = 10.0
# Next to the start of the delay the panels halve until the mass that is left
# does not count. It is added at the last edge.
const _MASS_LEFT = 1.0e-16
# With more scales or powers of `e` in the window the mesh is used.
const _MOST_SCALES = 200

@noinline function _has_day_rule(parts)
    delay, window = map(_primal_law, _law_and_tilt(parts))
    w = maximum(window) - minimum(window)
    return isempty(density_breaks(delay)) &&
        w < _MOST_SCALES * density_scale(delay) &&
        abs(window.r) * w < _MOST_SCALES
end

# The inner edges of the panels from the last to the first, on primal values.
@noinline function _day_edges(delay, tilt, from, to)
    d, lo, hi = _primal_law(delay), Float64(primal(from)), Float64(primal(to))
    scale, start = density_scale(d), Float64(minimum(d))
    rate = max(
        pdf_ad_safe(d, lo) / ccdf_ad_safe(d, lo),
        pdf_ad_safe(d, hi) / cdf_ad_safe(d, hi)
    )
    widest = _SCALES_PER_PANEL * scale
    rate = abs(Float64(primal(tilt))) + (isfinite(rate) ? rate : 0.0)
    widest = min(widest, _RATES_PER_PANEL / rate)
    edges, edge = Float64[], hi
    least = _MASS_LEFT * (hi - start) * cdf_ad_safe(d, hi)
    while true
        edge -= min(widest, (edge - start) / 2)
        edge > lo || return edges
        push!(edges, edge)
        lo > start && continue
        cdf_ad_safe(d, edge) * (edge - start) > least || return edges
    end
    return
end
struct _DayTerm{F, D, W, X} <: Function
    f::F
    delay::D
    window::W
    x::X
end
(k::_DayTerm)(t) = pdf_ad_safe(k.delay, t) * k.f(k.window, k.x - t)

# `f`, one of `pdf`, `cdf` and `ccdf`, of the sum at `x`.
function _over_day(f::F, d, x) where {F}
    delay, window = _law_and_tilt(d.components)
    low, high = x - maximum(window), x - minimum(window)
    from, to = _max2(low, minimum(delay)), _min2(high, maximum(delay))
    edges = _day_edges(delay, window.r, from, to)
    term = _DayTerm(f, delay, window, x)
    right = to
    total = _outside_day(f, delay, low, high) + zero(term(to))
    for i in eachindex(edges)
        left = oftype(right, _fixed(edges, i))
        total += gl_integrate(term, left, right, _DAY_GL)
        right = left
    end
    primal(from) > primal(minimum(delay)) &&
        return total + gl_integrate(term, from, right, _DAY_GL)
    return total + cdf_ad_safe(delay, right) * f(window, x - right)
end
_outside_day(::typeof(cdf), delay, low, high) = cdf_ad_safe(delay, low)
_outside_day(::typeof(ccdf), delay, low, high) = ccdf_ad_safe(delay, high)
_outside_day(::typeof(pdf), delay, low, high) = zero(cdf_ad_safe(delay, low))

for (numeric, f, below) in (
        (:_numeric_pdf, :pdf, 0), (:_numeric_cdf, :cdf, 0),
        (:_numeric_ccdf, :ccdf, 1),
    )
    @eval function $numeric(d::_TiltedSum, x::Real)
        S = _quad_eltype(d, x)
        if _is_small(S)
            wide = Convolved(map(_double, d.components), d.method)
            return convert(S, $numeric(wide, _double(x)))
        end
        _is_unknown(d, x) && return convert(S, NaN)
        x <= minimum(d) && return convert(S, $below)
        x < maximum(d) && _has_day_rule(d.components) ||
            return $numeric(d, x, _law_points(d, typeof(x)))
        return convert(S, _over_day($f, d, x))
    end
end
# A batch only shares the mesh.
for (batched, numeric) in (
        (:_convolved_numeric_cdf_batched, :_numeric_cdf),
        (:_convolved_numeric_pdf_batched, :_numeric_pdf),
    )
    @eval function $batched(d::_TiltedSum, xs::AbstractVector{<:Real})
        _has_day_rule(d.components) &&
            return _at_each($numeric, d, xs)
        return _at_each($numeric, d, xs, _law_points(d, eltype(xs)))
    end
end

# The numeric route integrates over the window, which is bounded and smooth.
_pair(d::Convolved{<:Tuple{ExponentiallyTilted, Any}}) =
    _Sum(), d.components[1], d.components[2]
