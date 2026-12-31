# A delay beside a window by a short integral, with `f` the density and `F` the
# CDF of the delay, and `W` the CDF of the window on `[a, b]`:
#   cdf(x) = F(x - b) + ∫ f(t) W(x - t) dt
# over `x - b < t < x - a`, as `W` is one below that. The survival and the
# density are the same with those of the window.
#
# The mesh that serves any pair costs more than this whole integral. So it is
# only used for a delay whose scale is not known or is far below the width of
# the window, and for a solver that the user chose.

const _DefaultRule = Union{
    AnalyticalSolver{<:GaussLegendre{<:Any, true}},
    NumericSolver{<:GaussLegendre{<:Any, true}},
}
const _WindowSum = Convolved{
    <:Union{_BesideTilt, Tuple{Any, Uniform}, Tuple{Uniform, Any}},
    <:_DefaultRule,
}
# Beside a tilted window a `Uniform` is the delay.
_delay_and_window(parts) = _law_and_tilt(parts)
_delay_and_window(parts::Tuple{Any, Uniform}) =
    parts[1] isa ExponentiallyTilted ? reverse(parts) : parts
_delay_and_window(parts::Tuple{Uniform, Any}) =
    parts[2] isa ExponentiallyTilted ? parts : reverse(parts)
_delay_and_window(parts::Tuple{Uniform, Uniform}) = parts
_tilt(window::ExponentiallyTilted) = window.r
_tilt(window::Uniform) = zero(window.a)

# With more scales or powers of `e` in the window the mesh is used.
const _MOST_SCALES = 200
_has_window_rule(parts) = _can_be_smooth(first(_delay_and_window(parts))) &&
    _is_short_window(parts)
# Known from the type, so that the rule is not compiled for a law that lists its
# breaks. The rule and the mesh together are a lot for reverse mode to compile.
_can_be_smooth(::D) where {D} =
    Tuple{} <: Base.promote_op(density_breaks, D)
@noinline function _is_short_window(parts)
    delay, window = map(_primal_law, _delay_and_window(parts))
    w = maximum(window) - minimum(window)
    return isempty(density_breaks(delay)) &&
        w < _MOST_SCALES * density_scale(delay) &&
        abs(_tilt(window)) * w < _MOST_SCALES
end

# The panels are found on primal values, from the last to the first. One is at
# most a few times the scale of the delay, its distance from the start of the
# delay, and the distance over which the integrand changes by a factor of `e`.
# These keep the relative error below `1e-9`.
const _WINDOW_RULE = _GL(12)
@noinline function _panel_edges(delay, tilt, from, to)
    d, lo, hi = _primal_law(delay), Float64(primal(from)), Float64(primal(to))
    start = Float64(minimum(d))
    rate = max(
        pdf_ad_safe(d, lo) / ccdf_ad_safe(d, lo),
        pdf_ad_safe(d, hi) / cdf_ad_safe(d, hi)
    )
    rate = abs(Float64(primal(tilt))) + (isfinite(rate) ? rate : 0.0)
    widest = min(2 * density_scale(d), 10 / rate)
    edges, edge = Float64[], hi
    while true
        edge -= min(widest, 2 * (edge - start) / 3)
        edge > lo || return edges
        push!(edges, edge)
    end
    return
end

# A window that reaches the start of the delay takes the log of the distance
# from there, in which a power law is smooth. The panels end where the mass that
# is left is small and near the start. It counts at its mean.
const _START_RULE = _GL(16)
const _LEFT_AT_START = 3.0e-9
@noinline function _log_panel_edges(delay, tilt, to)
    d = _primal_law(delay)
    start, scale = Float64(minimum(d)), density_scale(d)
    far, r = Float64(primal(to)) - start, abs(Float64(primal(tilt)))
    edges, edge = Float64[], log(far)
    F = cdf_ad_safe(d, start + far)
    least = _LEFT_AT_START * F * far / (1 + r * far)
    while F * far > least || isempty(edges)
        F > 0 || return edges
        rate = r + pdf_ad_safe(d, start + far) / F
        edge -= min(5.0, 3 * scale / far, 14 / (far * rate))
        push!(edges, edge)
        far = exp(edge)
        F = cdf_ad_safe(d, start + far)
    end
    return edges
end

# The window at `s` past its start, with `c = r / (exp(r w) - 1)`.
struct _WindowShape{T <: Real}
    r::T
    w::T
    c::T
end
function _window_shape(window)
    w = maximum(window) - minimum(window)
    r = _tilt(window)
    return _WindowShape(promote(r, w, inv(w * _exp_rel_expm1(r * w)))...)
end
_at_window(::typeof(pdf), k, s) = exp(k.r * s) * k.c
_at_window(::typeof(cdf), k, s) = s * _exp_rel_expm1(k.r * s) * k.c
_at_window(::typeof(ccdf), k, s) =
    exp(k.r * s) * (k.w - s) * _exp_rel_expm1(k.r * (k.w - s)) * k.c

struct _WindowTerm{F, D, K, X} <: Function
    f::F
    delay::D
    shape::K
    high::X
end
(k::_WindowTerm)(t) =
    pdf_ad_safe(k.delay, t) * _at_window(k.f, k.shape, k.high - t)
struct _FromStart{K, S} <: Function
    term::K
    start::S
end
function (k::_FromStart)(u)
    s = exp(u)
    return s * k.term(k.start + s)
end

# `f`, one of `pdf`, `cdf` and `ccdf`, of the sum at `x`.
function _over_window(f::F, d, x) where {F}
    delay, window = _delay_and_window(d.components)
    low, high = x - maximum(window), x - minimum(window)
    start = _lower(delay)
    to = _min2(high, _upper(delay))
    term = _WindowTerm(f, delay, _window_shape(window), high)
    total = _past_window(f, delay, low, high) + zero(term(to))
    if primal(low) > primal(start)
        edges = _panel_edges(delay, _tilt(window), low, to)
        total, right = _add_panels(total, term, to, edges, _WINDOW_RULE)
        return total + gl_integrate(term, low, right, _WINDOW_RULE)
    end
    edges = _log_panel_edges(delay, _tilt(window), to)
    total, right = _add_panels(
        total, _FromStart(term, start), log(to - start), edges, _START_RULE
    )
    s = exp(right)
    left = cdf_ad_safe(delay, start + s)
    primal(left) > 0 || return total
    # The mean of a power law, whose power is `power`.
    power = s * pdf_ad_safe(delay, start + s) / left
    t = start + s * power / (1 + power)
    return total + left * _at_window(f, term.shape, high - t)
end
function _add_panels(total, term::F, right, edges, rule) where {F}
    for i in eachindex(edges)
        left = oftype(right, _fixed(edges, i))
        total += gl_integrate(term, left, right, rule)
        right = left
    end
    return total, right
end
_past_window(::typeof(cdf), delay, low, high) = cdf_ad_safe(delay, low)
_past_window(::typeof(ccdf), delay, low, high) = ccdf_ad_safe(delay, high)
_past_window(::typeof(pdf), delay, low, high) = zero(cdf_ad_safe(delay, low))

# The closed form beside a `Uniform` of a delay that gives its partial means.
_has_partial_mean(d) = false
_has_partial_mean(d::Convolved{<:Tuple, <:AnalyticalSolver}) =
    _has_partial_mean(d.components)
function _has_partial_mean(
        parts::Union{Tuple{Any, Uniform}, Tuple{Uniform, Any}}
    )
    delay = first(_delay_and_window(parts))
    # A law with a form of its own only gets here if it has no mean.
    delay isa _KnownWindowLaw && return false
    return partial_expectation(delay) !== nothing &&
        upper_partial_expectation(delay) !== nothing
end
_by_partial_mean(f, d, x) = nothing
function _by_partial_mean(f::Union{typeof(cdf), typeof(ccdf)}, d, x)
    _has_partial_mean(d) || return nothing
    delay, window = _delay_and_window(d.components)
    above = f === cdf ? nothing : upper_partial_expectation(delay)
    return _by_parts(delay, window, x, partial_expectation(delay), above)
end

for (numeric, f, below) in (
        (:_numeric_pdf, :pdf, 0), (:_numeric_cdf, :cdf, 0),
        (:_numeric_ccdf, :ccdf, 1),
    )
    @eval function $numeric(d::_WindowSum, x::Real)
        S = _quad_eltype(d, x)
        if _is_small(S)
            wide = Convolved(map(_double, d.components), d.method)
            return convert(S, $numeric(wide, _double(x)))
        end
        _is_unknown(d, x) && return convert(S, NaN)
        x <= minimum(d) && return convert(S, $below)
        p = _by_partial_mean($f, d, x)
        p === nothing || return _narrow(S, p)
        x < maximum(d) && _has_window_rule(d.components) ||
            return $numeric(d, x, _law_points(d, typeof(x)))
        return _narrow(S, _over_window($f, d, x))
    end
end
# A batch only shares the mesh.
for (batched, numeric) in (
        (:_convolved_numeric_cdf_batched, :_numeric_cdf),
        (:_convolved_numeric_pdf_batched, :_numeric_pdf),
    )
    @eval function $batched(d::_WindowSum, xs::AbstractVector{<:Real})
        (_has_partial_mean(d) || _has_window_rule(d.components)) &&
            return _at_each($numeric, d, xs)
        return _at_each($numeric, d, xs, _law_points(d, eltype(xs)))
    end
end
