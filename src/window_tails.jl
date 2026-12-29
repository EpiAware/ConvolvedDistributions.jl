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
# `_ends(L, p...)` is the ends of the support, as plain numbers.
# `_log_slope(L, t, p)` is about the most the log of a tail changes by per unit
# of `t`.
# `_tails(L, t, p, shared)` is, inside the support, which tail and which partial
# mean it gives, true for the upper one, and then the two. They are the smaller
# ones, and the shared code takes the others from them. `_logtail` is the log of
# a tail that underflows.

_ends(::Type, p...) = (0.0, Inf)
# To compare with `logtwo` itself, Julia rounds it through a `BigFloat` unless
# it can do so when compiling, and under Enzyme forward it may not.
const _LOG_TWO = Float64(logtwo)

_setup(::Type{LogNormal}, μ, σ) = (exp(μ + σ^2 / 2),)
_log_slope(::Type{LogNormal}, t, (μ, σ)) =
    primal((1 + (1 + abs((log(t) - μ) / σ)) / σ) / t)
# The partial mean is the mean times a normal tail at `z - σ`. The mean can
# overflow, and cancels against the tail in this form.
function _tails(::Type{LogNormal}, t, (μ, σ), _)
    z = (log(t) - μ) / σ
    e = exp(-z^2 / 2) / 2
    sides = (primal(z) > 0, primal(z) > primal(σ))
    F = e * erfcx((sides[1] ? z : -z) * invsqrt2)
    M = t * e * erfcx((sides[2] ? z - σ : σ - z) * invsqrt2)
    return sides, F, M
end
function _logtail(::Type{LogNormal}, upper, t, (μ, σ))
    z = (log(t) - μ) / σ
    return _log_normal_tail(upper, z)
end
# `logerfc` gives up far out.
function _log_normal_tail(upper, z)
    u = (upper ? invsqrt2 : -invsqrt2) * z
    return (primal(u) > 0 ? log(erfcx(u)) - u^2 : logerfc(u)) - logtwo
end

# The partial mean is the mean times a tail of a gamma of shape `k + 1`.
_setup(::Type{Gamma}, k, θ) = (k * θ, _log_scale(k))
_log_slope(::Type{Gamma}, t, (k, θ)) = primal(k / t + 1 / θ)
@inline function _tails(::Type{Gamma}, t, (k, θ), (mean, log_g))
    y = t / θ
    upper = primal(y) > primal(k)
    scale, at_k, above_k = _gamma_tails(upper, y, k, log_g)
    return (upper, upper), scale * at_k, mean * scale * above_k
end
function _logtail(::Type{Gamma}, upper, t, (k, θ))
    y = t / θ
    return _log_term(y, k, _log_scale(k)) +
        (upper ? log(_upper_ratio(y, k)) : log1p(_lower_ratio(y, k)))
end

# The tails at `y` of gammas of shapes `k` and `k + 1`, over a scale that comes
# first. They differ by `y^k e^-y / Γ(k + 1)`, which is the scale, and over it
# the smaller is a short continued fraction. That has every derivative and costs
# less than an incomplete gamma, except near the mean of a large shape. `upper`
# is the side of `k` that `y` is on.
@inline function _gamma_tails(upper, y, k, log_g)
    term = exp(_log_term(y, k, log_g))
    low = primal(y) < 0.6 * primal(k + 1)
    r = if upper && primal(y) > max(1.5 * primal(k), 2)
        _upper_ratio(y, k)
    elseif low || primal(y) < 10
        P = _lower_ratio(y, k, low ? 6 : 12)
        upper ? 1 / term - 1 - P : P
    elseif iszero(primal(term))
        zero(term)
    else
        tail = _gamma_tail(upper, promote(y, k, term * k / y)...) / term
        upper ? tail : tail - 1
    end
    return upper ? (term, r, 1 + r) : (term, 1 + r, r)
end

# `log(y^k e^-y / Γ(k + 1))`, from the distance of `y` from `k` and its value
# where they are equal. As written its terms are of size `k`, and lose the
# digits of a large shape between them.
function _log_term(y, k, log_g)
    far = (y - k) / k
    near = abs(primal(far)) < 0.5
    return k * ((near ? log1p(far) : log(y / k)) - far) - log_g
end
_log_scale(k) = primal(k) < 100 ? loggamma(k + 1) - k * log(k) + k :
    log(2 * oftype(k, π) * k) / 2 + inv(12 * k) - inv(360 * k^3)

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
function _lower_ratio(y, k, terms = 6)
    u = inv(k + 1)
    x, c = y * u, k * u
    p, q = c + (2 * terms + 1) * u, one(c)
    for i in terms:-1:1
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
# The derivative in the shape is a central difference of the log, over a step on
# the scale of the law's spread. A second derivative needs a longer one.
function _gamma_tail(upper, y::D, k::D, density::D) where {T, D <: Dual{T}}
    y0, k0 = ForwardDiff.value(y), ForwardDiff.value(k)
    F(k) = _gamma_tail(upper, y0, k)
    F0, k1 = F(k0), primal(k0)
    dy = (upper ? -1 : 1) * ForwardDiff.value(density)
    dk = if iszero(partials(k)) || iszero(F0)
        zero(k0)
    else
        ϵ = eps(typeof(k1))
        δ = min(k1, sqrt(k1)) * (k0 isa Dual ? 8 * sqrt(sqrt(ϵ)) : cbrt(ϵ))
        F0 * log(F(k0 + δ) / F(k0 - δ)) / 2δ
    end
    return Dual{T}(F0, dy * partials(y) + dk * partials(k))
end

# With `x = (t / λ)^k` the tail is `e^-x`, and the partial mean is the mean
# times a tail of a gamma of shape `1 + 1 / k` at `x`. That is `t e^-x` times a
# ratio, which stays finite where the mean overflows.
_setup(::Type{Weibull}, k, λ) =
    (λ * gamma(1 + inv(k)), _log_scale(inv(k)))
_log_slope(::Type{Weibull}, t, (k, λ)) = primal(k / t * (1 + (t / λ)^k))
_power(t, k, λ) = exp(clamp(k * log(t / λ), -700, 300))
@inline function _tails(::Type{Weibull}, t, (k, λ), (_, log_g))
    x, a = _power(t, k, λ), inv(k)
    sides = (primal(x) > _LOG_TWO, primal(x) > primal(a))
    S = exp(-x)
    _, _, above_a = _gamma_tails(sides[2], x, a, log_g)
    return sides, sides[1] ? S : -expm1(-x), t * S * above_a
end
function _logtail(::Type{Weibull}, upper, t, (k, λ))
    x = _power(t, k, λ)
    return upper ? -x : k * log(t / λ) + log(_exp_rel_expm1(-x))
end

_setup(::Type{Exponential}, θ) = (θ,)
_log_slope(::Type{Exponential}, t, (θ,)) = primal(1 / t + 1 / θ)
@inline function _tails(::Type{Exponential}, t, (θ,), _)
    y = t / θ
    S = exp(-y)
    primal(y) > _LOG_TWO && return (true, true), S, (t + θ) * S
    F = -expm1(-y)
    # The first form cancels near zero.
    M = primal(y) > 1.0e-4 ? F - y * S : y^2 * (0.5 - y / 3 + y^2 / 8)
    return (false, false), F, θ * M
end
_logtail(::Type{Exponential}, upper, t, (θ,)) =
    upper ? -t / θ : log(-expm1(-t / θ))

# Its inverse is a gamma of shape `α`, and its partial mean is the mean times a
# tail of one of shape `α - 1`.
_setup(::Type{InverseGamma}, α, θ) = (θ / (α - 1), _log_scale(α - 1))
_log_slope(::Type{InverseGamma}, t, (α, θ)) = primal((α + θ / t) / t)
@inline function _tails(::Type{InverseGamma}, t, (α, θ), (mean, log_g))
    k, y = α - 1, θ / t
    upper = primal(y) < primal(k)
    scale, at_k, above_k = _gamma_tails(!upper, y, k, log_g)
    return (upper, upper), scale * above_k, mean * scale * at_k
end
_logtail(::Type{InverseGamma}, upper, t, (α, θ)) =
    _logtail(Gamma, !upper, θ / t, (α, one(θ)))

# The partial mean is the mean times a tail of a beta at `F(t)`.
function _setup(::Type{LogLogistic}, α, β)
    b = inv(β)
    return (α * b * oftype(b, π) / sinpi(b),)
end
_log_slope(::Type{LogLogistic}, t, (α, β)) = primal(β / t)
function _tails(::Type{LogLogistic}, t, (α, β), (mean,))
    v, b = β * log(t / α), inv(β)
    F, S = logistic(v), logistic(-v)
    upper = primal(v) > 0
    c, F = upper ? (-b, S) : (b, F)
    return (upper, upper), F,
        mean * cdf_ad_safe(Beta(1 + c, 1 - c; check_args = false), F)
end
_logtail(::Type{LogLogistic}, upper, t, (α, β)) =
    -log1pexp((upper ? β : -β) * log(t / α))

# From the least value, with `v = log(1 + t / m)` the tail is `e^(-α v)`. The
# upper partial mean needs a shape above one, and is of size `1 / (α - 1)`.
_setup(::Type{Pareto}, α, m) = (m / (α - 1),)
_log_slope(::Type{Pareto}, t, (α, m)) = primal((1 + α) / t)
function _tails(::Type{Pareto}, t, (α, m), _)
    v = log1p(t / m)
    S = exp(-α * v)
    upper = primal(S) < 0.5
    sides = (upper, upper && primal(α) > 1.1)
    M = sides[2] ? S * (α * t + m) / (α - 1) :
        m * v * _exp_rel_expm1(-(α - 1) * v) - t * S
    return sides, upper ? S : -expm1(-α * v), M
end
_logtail(::Type{Pareto}, upper, t, (α, m)) =
    upper ? -α * log1p(t / m) : log1mexp(-α * log1p(t / m))

# The partial mean is the mean times a tail of `Beta(α + 1, β)`, which differs
# from that of the law by `t^α (1 - t)^β / (α B(α, β))`.
_setup(::Type{Beta}, α, β) = (α / (α + β), log(α) + logbeta(α, β))
_ends(::Type{Beta}, p...) = (0.0, 1.0)
_log_slope(::Type{Beta}, t, (α, β)) = primal((α + 1) / t + (β + 1) / (1 - t))
function _tails(::Type{Beta}, t, (α, β), (mean, log_b))
    law = Beta(α, β; check_args = false)
    term = exp(α * log(t) + β * log1p(-t) - log_b)
    if primal(t) > primal(mean)
        S = ccdf_ad_safe(law, t)
        return (true, true), S, mean * (S + term)
    end
    F = cdf_ad_safe(law, t)
    # The difference cancels near zero.
    M = primal(t) > 1.0e-7 ? F - term : term * t * (α + β) / (α + 1)
    return (false, false), F, mean * M
end
_logtail(::Type{Beta}, upper, t, (α, β)) =
    (upper ? logccdf_ad_safe : logcdf_ad_safe)(Beta(α, β), t)

# From the lower end.
_setup(::Type{Uniform}, c) = (c / 2,)
_ends(::Type{Uniform}, c) = (0.0, primal(c))
_log_slope(::Type{Uniform}, t, (c,)) = primal(1 / t + 1 / (c - t))
function _tails(::Type{Uniform}, t, (c,), _)
    upper = primal(t) > primal(c) / 2
    F, M = upper ? ((c - t) / c, (c - t) * (c + t) / 2c) : (t / c, t^2 / 2c)
    return (upper, upper), F, M
end
_logtail(::Type{Uniform}, upper, t, (c,)) = log((upper ? c - t : t) / c)

# From the mean.
_setup(::Type{Normal}, σ) = (zero(σ),)
_ends(::Type{Normal}, p...) = (-Inf, Inf)
_log_slope(::Type{Normal}, t, (σ,)) = primal((1 + abs(t) / σ) / σ)
function _tails(::Type{Normal}, t, (σ,), _)
    z = t / σ
    upper = primal(z) > 0
    e = exp(-z^2 / 2)
    M = σ * invsqrt2π * e
    F = e * erfcx((upper ? z : -z) * invsqrt2) / 2
    return (upper, upper), F, upper ? M : -M
end
_logtail(::Type{Normal}, upper, t, (σ,)) =
    _log_normal_tail(upper, t / σ)

# The sides, then the tail and the partial mean on them. `nothing` asks for the
# smaller ones. Past an end one tail is empty and the other is whole.
@inline function _tails_at(::Type{L}, sides, t, p, shared) where {L}
    lo, hi = _ends(L, p...)
    whole = first(shared)
    small, F, M = if primal(t) <= lo || primal(t) >= hi
        above = primal(t) >= hi
        (above, above), zero(whole), zero(whole)
    else
        _tails(L, t, p, shared)
    end
    sides === nothing && return small, F, M
    return sides, sides[1] == small[1] ? F : one(F) - F,
        sides[2] == small[2] ? M : whole - M
end

# The four quantities.

# `p` held between 0 and 1. One that rounds to an end keeps its slope.
_probability(p) = primal(p) < 0 ? zero(p) : primal(p) > 1 ? one(p) : p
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
    p = _probability(p)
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
# certain ones, and `top` gives what `_tails_at` has at `h` if that is known.
# In a window that is narrow for where it is the form above
# cancels, more so in each derivative, and two points of the tail do not.
@inline function _mean_tail(
        ::Type{L}, state, h, w, p, sides = nothing, top = nothing
    ) where {L}
    shared, t, last_sides, F_t, M_t = state
    T = typeof(F_t)
    h0, w0 = _held_end(h), _held_end(w)
    narrow = primal(w0) < abs(primal(h0)) / 100 &&
        primal(h0) < last(_ends(L, p...))
    if narrow && 40 * primal(w0) * _log_slope(L, h0, p) < 1
        mid, reach = h - w / 2, w / oftype(w0, sqrt(12))
        sides, v_h, _ = _tails_at(L, sides, mid + reach, p, shared)
        _, v_l, _ = _tails_at(L, sides, mid - reach, p, shared)
        return sides, T((v_l + v_h) / 2), state
    end
    l0 = h0 - w0
    sides, F_h, M_h =
        top === nothing ? _tails_at(L, sides, h0, p, shared) : top
    upper, mean_upper = sides
    F_l, M_l = l0 === t && sides == last_sides ? (F_t, M_t) :
        Base.tail(_tails_at(L, sides, l0, p, shared))
    E = mean_upper ? M_l - M_h : M_h - M_l
    v = (h0 * F_h - l0 * F_l + (upper ? E : -E)) / w0
    v = _moved(_moved(v, (F_h - F_l) / w0, h), (F_l - v) / w0, w)
    return sides, T(v), (shared, h0, sides, T(F_h), T(M_h))
end
# The log of that mean where it underflows. The tail falls so fast that only the
# part of the window by its larger end counts, so that is what is averaged.
function _log_mean_tail(::Type{L}, upper, h, w, p) where {L}
    l = h - w
    lo, hi = _ends(L, p...)
    primal(upper ? hi - l : h - lo) > 0 || return oftype(h, -Inf)
    near, across = upper ? (l, primal(h) < hi ? w : hi - l) :
        (h, -(primal(l) > lo ? w : h - lo))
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
    lo, hi = _ends(L, p...)
    # Written so that an end that is `NaN` is not passed.
    primal(h) <= lo && return _at_end(q, false, T), state
    primal(h - w) >= hi && return _at_end(q, true, T), state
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
    (isnan(primal(l)) || isnan(primal(h))) && return T(NaN)
    lo, hi = _ends(L, p...)
    (primal(h) <= max(lo, primal(l)) || primal(l - w) >= hi) &&
        return T(Q === :logmass ? -Inf : 0)
    state = _start(L, zero_, h, p...)
    if !(primal(h) < Inf)
        q = Q === :logmass ? :logccdf : :ccdf
        return T(_Window{q, L}()(from, a, b, p...))
    end
    top = _tails_at(L, nothing, _held_end(h), p, first(state))
    sides = first(top)
    upper, v_l = first(sides), T(first(sides))
    if primal(l) > lo
        _, v_l, state = _mean_tail(L, state, l, w, p, sides)
    end
    _, v_h, _ = _mean_tail(L, state, h, w, p, sides, top)
    mass = _probability(upper ? v_l - v_h : v_h - v_l)
    Q === :logmass || return mass
    _underflows(mass) || return log(mass)
    ends = ((v_l, l), (v_h, h))
    (v, t), (v_far, t_far) = upper ? ends : reverse(ends)
    larger = _log_mean(L, v, upper, t, w, p)
    primal(l) > lo || return T(larger)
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
    primal(h) <= primal(lo) && return _at_end(q, false, T), state
    primal(l) >= primal(hi) && return _at_end(q, true, T), state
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
    tail(t) = T(_tails_at(L, (upper, upper), t, p, shared)[2])
    return tail(near), tail(far)
end
_log_tail(::Type{L}, F, upper, t, p) where {L} =
    _underflows(F) && first(_ends(L, p...)) < primal(t) < last(_ends(L, p...)) ?
    _logtail(L, upper, t, p) : log(F)
# `log(exp(a) - exp(b))`. A log of zero has no derivative.
function _log_less(a, b)
    primal(b) == -Inf && return a + zero(b)
    return primal(b) < primal(a) ? a + log1mexp(b - a) : oftype(a + b, -Inf)
end

# The laws that take this route, as a family, its numbers and where they count
# from.

const _TailLaw = Union{
    Gamma, LogNormal, Erlang, Chisq, Weibull, Exponential, Pareto, Beta,
    Uniform, Normal,
}
const _BoundedTailLaw = Union{
    Truncated{<:_TailLaw}, Distributions.Censored{<:_TailLaw},
}
# These need a shape above one, for a finite mean.
const _MeanTailLaw = Union{InverseGamma, LogLogistic}
_family(d) = typeof(d).name.wrapper
_family(::Union{Erlang, Chisq}) = Gamma
_numbers(d) = params(d)
_numbers(d::Erlang) = (float(shape(d)), scale(d))
_numbers(d::Chisq) = (dof(d) / 2, oftype(float(dof(d)), 2))
_numbers(d::Normal) = (std(d),)
_numbers(d::Uniform) = (maximum(d) - minimum(d),)
_origin(d) = false
_origin(d::Normal) = mean(d)
_origin(d::Union{Uniform, Pareto}) = minimum(d)

# `f(q, d, window, xs...)`, with smaller numbers than a `Float64` widened.
function _widened(f::F, q, d, window, xs...) where {F}
    T = promote_type(
        map(x -> float(eltype(x)), xs)..., safe_partype(d),
        safe_partype(window)
    )
    _is_small(T) || return f(q, d, window, xs...)
    y = f(q, _double(d), _double(window), map(_double, xs)...)
    return y isa AbstractVector ? map(T, y) : T(y)
end
function _window_value(::Val{Q}, d, window::Uniform, x) where {Q}
    a, b = params(window)
    o = _origin(d)
    return _forward_rule(
        _Window{Q, _family(d)}(), x, a + o, b + o, _numbers(d)...
    )
end
# The mass of `d` seen through `window` on `(from, to]`, or its log.
function _window_mass(::Val{Q}, d, window::Uniform, from, to) where {Q}
    a, b = params(window)
    o = _origin(d)
    return _forward_rule(
        _WindowMass{Q, _family(d)}(), from, to, a + o, b + o, _numbers(d)...
    )
end
_inner(d::Truncated) = d.untruncated
_inner(d::Distributions.Censored) = d.uncensored
function _window_value(
        ::Val{Q}, d::_BoundedTailLaw, window::Uniform, x
    ) where {Q}
    law = _inner(d)
    a, b = params(window)
    o = _origin(law)
    lo = d.lower === nothing ? -Inf : float(d.lower) - o
    hi = d.upper === nothing ? Inf : float(d.upper) - o
    return _forward_rule(
        _BoundedWindow{Q, _family(law), d isa Truncated}(), x, a + o, b + o,
        lo, hi, _numbers(law)...
    )
end

# A window beside one of these laws, in either order.
const _WindowedLaw = Union{_TailLaw, _BoundedTailLaw}
const _BesideWindow{D} = Union{Tuple{D, Uniform}, Tuple{Uniform, D}}
const _WindowPair = _BesideWindow{<:_WindowedLaw}
const _MeanWindowPair = _BesideWindow{<:_MeanTailLaw}
_law_and_window(parts::Tuple{Any, Uniform}) = parts
_law_and_window(parts::Tuple{Uniform, Any}) = reverse(parts)
_law_and_window(parts::Tuple{Uniform, Uniform}) = parts
_has_mean(parts::_MeanWindowPair) = _has_mean(first(_law_and_window(parts)))
_has_mean(d::InverseGamma) = primal(shape(d)) > 1
_has_mean(d::LogLogistic) = primal(last(params(d))) > 1
_uniform_window_cdf_supported(parts) = true
_uniform_window_cdf_supported(parts::_MeanWindowPair) = _has_mean(parts)

for (f, Q) in (
            (:convolved_cdf, :cdf), (:convolved_ccdf, :ccdf),
            (:convolved_logcdf, :logcdf), (:convolved_logccdf, :logccdf),
        ), X in (:Real, :(AbstractVector{<:Real}))
    q = Val(Q)
    @eval $f(::Convolved, parts::_WindowPair, x::$X, ::AnalyticalSolver) =
        _widened(_window_value, $q, _law_and_window(parts)..., x)
    # Only the CDF has a batch by quadrature.
    numeric = X === :Real || f === :convolved_cdf ?
        :($f(d, parts, x, NumericSolver(m.solver))) :
        :(map(xi -> $f(d, parts, xi, m), x))
    @eval function $f(
            d::Convolved, parts::_MeanWindowPair, x::$X, m::AnalyticalSolver
        )
        _has_mean(parts) || return $numeric
        return _widened(_window_value, $q, _law_and_window(parts)..., x)
    end
end
for (f, generic) in ((:mass, :_mass), (:logmass, :_logmass))
    q = Val(f)
    closed = Symbol(:_windowed_, f)
    @eval $closed(d, from, to) =
        _widened(_window_mass, $q, _law_and_window(d.components)..., from, to)
    @eval $f(
        d::Convolved{<:_BesideWindow{<:_TailLaw}, <:AnalyticalSolver},
        from::Real, to::Real
    ) = $closed(d, from, to)
    either = Symbol(:_either_, f)
    @eval $either(d, from, to) =
        _has_mean(d.components) ? $closed(d, from, to) : $generic(d, from, to)
    @eval $f(
        d::Convolved{<:_BesideWindow{<:_MeanTailLaw}, <:AnalyticalSolver},
        from::Real, to::Real
    ) = _keeps_mean(d) ? $closed(d, from, to) : _replayed($either, d, from, to)
end
# Whether the law has a mean and will still have it when a tape is replayed.
_keeps_mean(d::Convolved{<:_WindowPair}) = true
_keeps_mean(d) = isbits(d) && _has_mean(d.components)
# These calls have a gradient rule of their own, so a tape needs no other.
_has_own_rule(
    d::Convolved{<:Union{_WindowPair, _MeanWindowPair}, <:AnalyticalSolver},
    ::Union{
        typeof(convolved_cdf), typeof(convolved_ccdf),
        typeof(convolved_logcdf), typeof(convolved_logccdf),
    }
) = _keeps_mean(d)
