# A delay seen through a uniform window, for the families that write `_tails`.
#
# The mean of a CDF over a window `[l, h]` is
# `(h F(h) - l F(l) - E) / (h - l)`, with `E` the part of the mean of the law
# that lies in the window. That of a survival adds `E`. So a family writes one
# function, of plain numbers, that gives its tail and its partial mean.
#
# Both are read from whichever side is smaller, which keeps small values right.
# A branch compares plain values, as equal `Dual`s compare by their derivatives.
#
# The aim is a relative error of 1e-6 in a value and 1e-4 in a gradient, and
# logs that stay finite beyond that.

# `_setup(L, p...)` is what every point of a family shares: the mean first.
# `_slope(L, t, p)` is about the most the log of a tail changes by per unit of
# `t`.
# `_tails(L, sides, t, p, shared)` is, at `t > 0`, the sides used, the tail and
# the partial mean on them. `sides` is a flag for each, true for the upper one,
# or `nothing` for whichever is smaller. `_logtail` is the log of a tail that
# underflows.

_setup(::Type{LogNormal}, μ, σ) = (exp(μ + σ^2 / 2),)
_slope(::Type{LogNormal}, t, (μ, σ)) =
    primal((1 + (1 + abs((log(t) - μ) / σ)) / σ) / t)
# The partial mean is the mean times a normal tail at `z - σ`. The mean can
# overflow, and cancels against the tail in this form.
function _tails(::Type{LogNormal}, sides, t, (μ, σ), (mean,))
    z = (log(t) - μ) / σ
    e = exp(-z^2 / 2) / 2
    small = (primal(z) > 0, primal(z) > primal(σ))
    F = e * erfcx((small[1] ? z : -z) * invsqrt2)
    M = t * e * erfcx((small[2] ? z - σ : σ - z) * invsqrt2)
    sides === nothing && return small, F, M
    return sides, sides[1] == small[1] ? F : 1 - F,
        sides[2] == small[2] ? M : mean - M
end
function _logtail(::Type{LogNormal}, upper, t, (μ, σ))
    z = (log(t) - μ) / σ
    return logerfc((upper ? invsqrt2 : -invsqrt2) * z) - logtwo
end

# The partial mean is the mean times a tail of a gamma of shape `k + 1`, and
# `P(k, y) = P(k + 1, y) + y^k e^-y / Γ(k + 1)`. Away from the mean both are
# that last term times a short continued fraction, which has every derivative
# and costs less than an incomplete gamma.
_setup(::Type{Gamma}, k, θ) = (k * θ, loggamma(k + 1))
_slope(::Type{Gamma}, t, (k, θ)) = primal(k / t + 1 / θ)
@inline function _tails(::Type{Gamma}, sides, t, (k, θ), (mean, log_g))
    y = t / θ
    upper = sides === nothing ? primal(y) > primal(k) : first(sides)
    term = exp(k * log(y) - y - log_g)
    if upper
        S = primal(y) > max(1.5 * primal(k), 2) ? term * _upper_ratio(y, k) :
            _gamma_tail(true, promote(y, k, term * k / y)...)
        return (true, true), S, mean * (S + term)
    end
    G = primal(y) < 0.6 * primal(k + 1) ? term * _lower_ratio(y, k) :
        _gamma_tail(false, promote(y, k, term * k / y)...) - term
    return (false, false), G + term, mean * G
end
function _logtail(::Type{Gamma}, upper, t, (k, θ))
    y = t / θ
    log_term = k * log(y) - y - loggamma(k + 1)
    return log_term +
        (upper ? log(_upper_ratio(y, k)) : log1p(_lower_ratio(y, k)))
end

# `Q(k, y)` and `P(k + 1, y)` over `y^k e^-y / Γ(k + 1)`, to 1e-8 where they
# are used above, as a window multiplies an error between its ends. Each
# fraction is a recurrence, in units of `y` or `k + 1` that keep it in range.
function _upper_ratio(y, k)
    u = inv(y)
    c = 1 - k * u
    p, q = c + 33 * u, one(c)
    for i in 16:-1:1
        p, q = (c + (2i - 1) * u) * p + i * (k - i) * u^2 * q, p
    end
    return k * u * q / p
end
function _lower_ratio(y, k)
    u = inv(k + 1)
    x, c = y * u, k * u
    p, q = c + 13 * u, one(c)
    for i in 6:-1:1
        g = (c + 2i * u) * p - (c + i * u) * x * q
        p, q = (c + (2i - 1) * u) * g + i * u * x * p, g
    end
    return x * q / (p - x * q)
end

# A tail of a gamma of shape `k`, with its density if that is known.
_gamma_tail(upper, y::T, k::T, _ = nothing) where {T <: AbstractFloat} =
    gamma_inc(k, y)[1 + upper]
_gamma_tail(upper, y::Dual, k::Dual) =
    _gamma_tail(upper, y, k, exp((k - 1) * log(y) - y - loggamma(k)))
# The derivative in the shape is a one-sided difference of the log, which costs
# a single evaluation. The log bends mostly as its leading factor does,
# `1 / Γ(k)` above and `1 / Γ(k + 1)` below, and that is put right. A smaller
# step would let rounding through, which a narrow window multiplies. A second
# derivative needs a central difference, with a longer step.
function _gamma_tail(upper, y::D, k::D, density::D) where {T, D <: Dual{T}}
    y0, k0 = ForwardDiff.value(y), ForwardDiff.value(k)
    F(k) = _gamma_tail(upper, y0, k)
    F0, ϵ, near = F(k0), eps(typeof(primal(k0))), min(k0, one(k0))
    dy = (upper ? -1 : 1) * ForwardDiff.value(density)
    dk = if iszero(partials(k)) || iszero(F0)
        zero(k0)
    elseif k0 isa Dual
        δ = 8 * sqrt(sqrt(ϵ)) * near
        F0 * log(F(k0 + δ) / F(k0 - δ)) / 2δ
    else
        δ = 2 * cbrt(ϵ) * near
        bend = trigamma(upper ? k0 : k0 + 1)
        F0 * (log(F(k0 + δ) / F0) / δ + bend * δ / 2)
    end
    return Dual{T}(F0, dy * partials(y) + dk * partials(k))
end

# The four quantities.

_underflows(p) = primal(p) < sqrt(floatmin(typeof(primal(p))))
_is_log(::Val{Q}) where {Q} = Q in (:logcdf, :logccdf)
_of_upper(::Val{Q}) where {Q} = Q in (:ccdf, :logccdf)
# A quantity from the smaller tail `p`, or from its log where it underflows.
@inline function _from_tail(q::Val, upper, p, log_p::F) where {F}
    same = upper == _of_upper(q)
    if _is_log(q)
        _underflows(p) && return same ? log_p() : -exp(log_p())
        p = min(p, one(p))
        return same ? log(p) : log1p(-p)
    end
    p = clamp(p, zero(p), one(p))
    return same ? p : one(p) - p
end
_at_end(q::Val, above, ::Type{T}) where {T} =
    convert(
    T, _is_log(q) ? (above == _of_upper(q) ? -Inf : 0) :
        above != _of_upper(q)
)

# An end is evaluated as a plain number, so that neighbouring windows can share
# it. Its derivative is put back from the slope of the mean.
_held_end(x) = x
_held_end(x::Dual) = ForwardDiff.value(x)
_moved(v, slope, x) = v
_moved(v, slope, x::Dual) = v + slope * (x - ForwardDiff.value(x))

# What the next window can use: the shared numbers, and the values at the end of
# the last one.
function _start(::Type{L}, zero_, h, p::Vararg{Real, N}) where {L, N}
    return _setup(L, p...), oftype(_held_end(h), NaN), (false, false), zero_,
        zero_
end

# The sides used, and the mean of the tail over `[h - w, h]`. `sides` asks for
# certain ones. In a window that is narrow for where it is the form above
# cancels, more so in each derivative, and two points of the tail do not.
@inline function _mean_tail(
        ::Type{L}, state, h, w, p, sides = nothing
    ) where {L}
    shared, t, last_sides, F_t, M_t = state
    T = typeof(F_t)
    h0, w0 = _held_end(h), _held_end(w)
    if primal(w0) < primal(h0) / 100 && 4 * primal(w0) * _slope(L, h0, p) < 1
        mid, reach = h - w / 2, w / oftype(w0, sqrt(12))
        sides, v_h, _ = _tails(L, sides, mid + reach, p, shared)
        _, v_l, _ = _tails(L, sides, mid - reach, p, shared)
        return sides, T((v_l + v_h) / 2), state
    end
    l0 = h0 - w0
    sides, F_h, M_h = _tails(L, sides, h0, p, shared)
    upper, mean_upper = sides
    F_l, M_l = if l0 === t && sides == last_sides
        F_t, M_t
    elseif primal(l0) <= 0
        T(upper), mean_upper ? T(first(shared)) : zero(T)
    else
        Base.tail(_tails(L, sides, l0, p, shared))
    end
    E = mean_upper ? M_l - M_h : M_h - M_l
    v = (h0 * F_h - l0 * F_l + (upper ? E : -E)) / w0
    v = _moved(_moved(v, (F_h - F_l) / w0, h), (F_l - v) / w0, w)
    return sides, T(v), (shared, h0, sides, T(F_h), T(M_h))
end
# The log of that mean where it underflows. The tail falls so fast that only the
# part of the window by its larger end counts, so that is what is averaged.
function _log_mean_tail(::Type{L}, upper, h, w, p) where {L}
    l = h - w
    upper && primal(l) <= 0 && return _logtail(L, true, h, p)
    near = upper ? l : h
    across = upper ? w : -(primal(l) > 0 ? w : h)
    p0 = map(primal, p)
    log_tail(t) = _logtail(L, upper, t, p0)
    fall = abs(ForwardDiff.derivative(log_tail, primal(near)))
    return _log_mean_exp(t -> _logtail(L, upper, t, p), fall, near, across, w)
end
# The log of the integral of `exp(g)` from `near` to `near + across`, over `w`.
# Only the part near the larger end counts, where `g` falls at the rate `fall`.
function _log_mean_exp(g::G, fall, near, across, w) where {G}
    counts = copysign(14 / fall, primal(across))
    reach = abs(primal(across)) > abs(counts) ? oftype(across, counts) : across
    top = g(near)
    mean_ = gl_integrate(zero(fall), one(fall), _PANEL_GL) do u
        exp(g(near + reach * u) - top)
    end
    return top + log(abs(reach) / w * mean_)
end
_log_mean(::Type{L}, v, upper, h, w, p) where {L} =
    _underflows(v) ? _log_mean_tail(L, upper, h, w, p) : log(v)

struct _Window{Q, L} <: Function end
(f::_Window)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(_visit(f, _carry(f, x, a, b, p...), x, a, b, p...))
_carry(::_Window{Q, L}, x, a, b, p::Vararg{Real, N}) where {Q, L, N} =
    _start(L, zero(float(+(x, a, b, p...))), float(x - a), p...)
@inline function _visit(
        ::_Window{Q, L}, state, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    q, T = Val(Q), typeof(state[4])
    h, w = float(x - a), b - a
    isnan(primal(h)) && return T(NaN), state
    0 < primal(h) < Inf || return _at_end(q, primal(h) > 0, T), state
    (upper, _), v, state = _mean_tail(L, state, h, w, p)
    log_v() = _log_mean_tail(L, upper, h, w, p)
    return T(_from_tail(q, upper, v, log_v)), state
end

# The mass a window leaves on `(from, to]`, or its log. The two windows share an
# end if they are a width apart, as the days of a daily count are.
struct _WindowMass{Q, L} <: Function end
function (::_WindowMass{Q, L})(
        from, to, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    zero_ = zero(float(+(from, to, a, b, p...)))
    T, w = typeof(zero_), b - a
    l, h = float(from - a), float(to - a)
    isnan(primal(h - l)) && return T(NaN)
    primal(h) > 0 && primal(h) > primal(l) ||
        return T(Q === :logmass ? -Inf : 0)
    state = _start(L, zero_, h, p...)
    if !(primal(h) < Inf)
        q = Q === :logmass ? :logccdf : :ccdf
        return T(_Window{q, L}()(from, a, b, p...))
    end
    sides = first(_tails(L, nothing, _held_end(h), p, first(state)))
    upper, v_l = first(sides), T(first(sides))
    if primal(l) > 0
        _, v_l, state = _mean_tail(L, state, l, w, p, sides)
    end
    _, v_h, _ = _mean_tail(L, state, h, w, p, sides)
    mass = max(upper ? v_l - v_h : v_h - v_l, zero_)
    Q === :logmass || return mass
    _underflows(mass) || return log(mass)
    ends = ((v_l, l), (v_h, h))
    (v, t), (v_far, t_far) = upper ? ends : reverse(ends)
    larger = _log_mean(L, v, upper, t, w, p)
    primal(l) > 0 || return T(larger)
    smaller = _log_mean(L, v_far, upper, t_far, w, p)
    return T(_log_less(larger, smaller))
end

# A law truncated to `[lo, hi]`, or censored at its ends. Inside them its tail
# is that of the law, less what is cut off and over what is kept if it is
# truncated, on a log scale where those underflow. So a window is
# the mean above over the part inside, and 0 or 1 on the rest.
struct _BoundedWindow{Q, L, Cut} <: Function end
(f::_BoundedWindow)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(_visit(f, _carry(f, x, a, b, p...), x, a, b, p...))
function _carry(
        ::_BoundedWindow{Q, L}, x, a, b, lo, hi, p::Vararg{Real, N}
    ) where {Q, L, N}
    zero_ = zero(float(+(x, a, b, p...))) + zero(lo) + zero(hi)
    return _start(L, zero_, float(x - a), p...)
end
function _visit(
        ::_BoundedWindow{Q, L, Cut}, state, x, a, b, lo, hi,
        p::Vararg{Real, N}
    ) where {Q, L, Cut, N}
    q, T = Val(Q), typeof(state[4])
    h, w = float(x - a), b - a
    l = h - w
    isnan(primal(h)) && return T(NaN), state
    primal(h) > primal(lo) || return _at_end(q, false, T), state
    primal(l) < primal(hi) || return _at_end(q, true, T), state
    above = primal(h) > primal(hi) ? h - hi : zero(h - hi)
    below = primal(l) < primal(lo) ? lo - l : zero(lo - l)
    top = first(primal(h) > primal(hi) ? promote(hi, h) : promote(h, hi))
    inside = w - above - below
    sides, v, state = _mean_tail(L, state, top, inside, p)
    upper = first(sides)
    near, far = upper ? promote(lo, hi) : promote(hi, lo)
    whole, cut = Cut ? _at_bounds(T, L, upper, near, far, p, first(state)) :
        (one(T), zero(T))
    log_v() = log(inside / w) + (
        Cut ? _log_kept(L, (v, whole, cut), upper, top, inside, near, far, p) :
            _log_mean(L, v, upper, top, inside, p)
    )
    kept, rest = whole - cut, (upper ? below : above) / w
    mean_ = _underflows(kept) ? exp(log_v()) + rest :
        (v - cut) / kept * inside / w + rest
    return T(_from_tail(q, upper, T(mean_), log_v)), state
end
# The log of the mean of a truncated tail.
@noinline function _log_kept(
        ::Type{L}, (v, whole, cut), upper, h, w, near, far, p
    ) where {L}
    log_cut = _log_tail(L, cut, upper, far, p)
    log_whole = _log_tail(L, whole, upper, near, p)
    log_v = _log_mean(L, v, upper, h, w, p)
    return _log_less(log_v, log_cut) - _log_less(log_whole, log_cut)
end
# The tail at the bound where it is larger, and at the one where it is smaller.
function _at_bounds(
        ::Type{T}, ::Type{L}, upper, near, far, p, shared
    ) where {T, L}
    sides = (upper, upper)
    at_end(t) = !(0 < primal(t) < Inf)
    return at_end(near) ? one(T) : T(_tails(L, sides, near, p, shared)[2]),
        at_end(far) ? zero(T) : T(_tails(L, sides, far, p, shared)[2])
end
_log_tail(::Type{L}, F, upper, t, p) where {L} =
    0 < primal(t) < Inf && _underflows(F) ? _logtail(L, upper, t, p) : log(F)
# `log(exp(a) - exp(b))`. A log of zero has no derivative.
function _log_less(a, b)
    primal(b) == -Inf && return a + zero(b)
    return primal(b) < primal(a) ? a + log1mexp(b - a) : oftype(a + b, -Inf)
end

# The laws that take this route, as a family and its numbers.

const _TailLaw = Union{Gamma, LogNormal, Erlang, Chisq}
const _BoundedTailLaw = Union{
    Truncated{<:_TailLaw}, Distributions.Censored{<:_TailLaw},
}
_family(::Union{Gamma, Erlang, Chisq}) = Gamma
_family(::LogNormal) = LogNormal
_numbers(d::Union{Gamma, LogNormal}) = params(d)
_numbers(d::Erlang) = (float(shape(d)), scale(d))
_numbers(d::Chisq) = (dof(d) / 2, oftype(float(dof(d)), 2))

function _window_value(::Val{Q}, d::_TailLaw, window::Uniform, x) where {Q}
    return _forward_rule(
        _Window{Q, _family(d)}(), x, minimum(window), maximum(window),
        _numbers(d)...
    )
end
# The mass of `d` seen through `window` on `(from, to]`, or its log.
function _window_mass(
        ::Val{Q}, d::_TailLaw, window::Uniform, from, to
    ) where {Q}
    return _forward_rule(
        _WindowMass{Q, _family(d)}(), from, to, minimum(window),
        maximum(window), _numbers(d)...
    )
end
_inner(d::Truncated) = d.untruncated
_inner(d::Distributions.Censored) = d.uncensored
function _window_value(
        ::Val{Q}, d::_BoundedTailLaw, window::Uniform, x
    ) where {Q}
    law = _inner(d)
    lo = d.lower === nothing ? 0.0 : float(d.lower)
    hi = d.upper === nothing ? Inf : float(d.upper)
    return _forward_rule(
        _BoundedWindow{Q, _family(law), d isa Truncated}(), x,
        minimum(window), maximum(window), lo, hi, _numbers(law)...
    )
end

# A window beside one of these laws, in either order.
const _WindowedLaw = Union{_TailLaw, _BoundedTailLaw}
for (f, Q) in (
            (:convolved_cdf, :cdf), (:convolved_ccdf, :ccdf),
            (:convolved_logcdf, :logcdf), (:convolved_logccdf, :logccdf),
        ), X in (:Real, :(AbstractVector{<:Real}))
    q = Val(Q)
    @eval $f(
        ::Convolved, parts::Tuple{_WindowedLaw, Uniform}, x::$X,
        ::AnalyticalSolver
    ) = _window_value($q, parts[1], parts[2], x)
    @eval $f(
        ::Convolved, parts::Tuple{Uniform, _WindowedLaw}, x::$X,
        ::AnalyticalSolver
    ) = _window_value($q, parts[2], parts[1], x)
end
for (f, Q) in ((:mass, :mass), (:logmass, :logmass))
    q = Val(Q)
    @eval $f(
        d::Convolved{<:Tuple{_TailLaw, Uniform}, <:AnalyticalSolver},
        from::Real, to::Real
    ) = _window_mass($q, d.components..., from, to)
    @eval $f(
        d::Convolved{<:Tuple{Uniform, _TailLaw}, <:AnalyticalSolver},
        from::Real, to::Real
    ) = _window_mass($q, reverse(d.components)..., from, to)
end
# These calls have a gradient rule of their own, so a tape needs no other.
_has_own_rule(
    ::Convolved{
        <:Union{Tuple{_WindowedLaw, Uniform}, Tuple{Uniform, _WindowedLaw}},
        <:AnalyticalSolver,
    }, ::Union{
        typeof(convolved_cdf), typeof(convolved_ccdf),
        typeof(convolved_logcdf), typeof(convolved_logccdf),
    }
) = true

uniform_window_cdf(d::_WindowedLaw, window::Uniform, x::Real) =
    _window_value(Val(:cdf), d, window, x)
uniform_window_cdf(
    d::_WindowedLaw, window::Uniform, xs::AbstractVector{<:Real}
) =
    _window_value(Val(:cdf), d, window, xs)
uniform_window_ccdf(d::_WindowedLaw, window::Uniform, x::Real) =
    _window_value(Val(:ccdf), d, window, x)
uniform_window_ccdf(
    d::_WindowedLaw, window::Uniform, xs::AbstractVector{<:Real}
) =
    _window_value(Val(:ccdf), d, window, xs)

partial_expectation(d::_TailLaw) = _partial_mean(d, false)
upper_partial_expectation(d::_TailLaw) = _partial_mean(d, true)
function _partial_mean(d, upper)
    L, p = _family(d), _numbers(d)
    shared = _setup(L, p...)
    return function (t)
        m = first(shared)
        primal(t) > 0 || return (upper ? m : zero(m)) * one(float(t))
        primal(t) < Inf || return (upper ? zero(m) : m) * one(float(t))
        return last(_tails(L, (upper, upper), float(t), p, shared))
    end
end
