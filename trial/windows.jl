# A delay seen through a uniform window, from the delay's own tails and those
# of its size-biased law. A law adds itself in one line of `size_biased`.
#
# For ends `l < h` of a window of width `w`, the mean of the CDF over it is
# `(h F(h) - l F(l) - E) / w` and of the survival `(h S(h) - l S(l) + E) / w`,
# with `E = ∫ₗʰ u f(u) du`. `E` is the mean times the probability the
# size-biased law puts on `[l, h]`. Every probability is read from the smaller
# of its two tails, so nothing is lost at either end of the support, and an end
# outside the support is 0 or 1 with no case of its own.

module Windows

using Distributions: Distributions, Gamma, LogNormal, Truncated, Uniform
using ForwardDiff: Dual, value
using EpiAwareADTools: primal
using SpecialFunctions: loggamma
using StatsFuns: log1mexp, logaddexp
using ConvolvedDistributions: _window_mean
using ..Nodes: node
using ..Batches: Batches, carry, visit
using ..Tails: Tail, Below, Above, LogBelow, LogAbove, StandardNormal,
    StandardGamma, standard, _ends

# The size-biased law, its parameters and the mean of the law itself.
struct Law{L} end
@inline size_biased(::Type{Gamma}, k, θ) =
    Law{Gamma}(), (k + 1, θ), k * θ
@inline size_biased(::Type{LogNormal}, μ, σ) =
    Law{LogNormal}(), (μ + σ^2, σ), exp(μ + σ^2 / 2)

# The log of the mean, for a law whose mean can overflow.
@inline log_mean(::Type, mean, p...) = log(mean)
@inline log_mean(::Type{LogNormal}, _, μ, σ) = μ + σ^2 / 2

# Whether most of a standard law is below `z`.
@inline mostly_below(::StandardNormal, z) = primal(z) > 0
@inline mostly_below(b::StandardGamma, z) = primal(z) > primal(b.shape)
@inline mostly_below(::Type{L}, t, p) where {L} =
    mostly_below(standard(L, t, p...)...)

@inline mostly_below(::Law{L}, t, p) where {L} = mostly_below(L, t, p)

@inline prob(upper, ::Type{L}, t, p) where {L} =
    upper ? Tail{Above, L}()(t, p...) : Tail{Below, L}()(t, p...)
@inline logprob(upper, ::Type{L}, t, p) where {L} =
    upper ? Tail{LogAbove, L}()(t, p...) : Tail{LogBelow, L}()(t, p...)

# The tails of a law and of its size-biased law at `t`.
@inline shared(::Type, p...) = nothing
@inline both(
    up, bup, ::Type{L}, t, p, (_, bp, _)::Tuple{Law{B}, Any, Any}, _
) where {L, B} =
    prob(up, L, t, p), prob(bup, B, t, bp)

# One incomplete gamma gives both for a `Gamma`: `P(k, y)` is `P(k + 1, y)` plus
# `y^k e^-y / Γ(k + 1)`, and `Q(k + 1, y)` is `Q(k, y)` plus the same.
@inline shared(::Type{Gamma}, k, θ) = loggamma(k + 1)
@inline function both(
        up, bup, ::Type{Gamma}, t, p,
        (_, bp, _)::Tuple{Law{B}, Any, Any}, log_g
    ) where {B}
    k, θ = p
    primal(t) > 0 || return prob(up, Gamma, t, p), prob(bup, Gamma, t, bp)
    y = t / θ
    step = exp(k * log(y) - y - log_g)
    if up
        S = prob(true, Gamma, t, p)
        return S, bup ? S + step : 1 - (S + step)
    end
    G = prob(false, Gamma, t, bp)
    return G + step, G
end

# What a batch of windows shares: the size-biased law, and the tails at the end
# of the last window, where the next often starts.
@inline function shares(::Type{L}, zero_, end_, p...) where {L}
    return size_biased(L, p...), shared(L, p...), oftype(end_, NaN), false,
        false, zero_, zero_
end

# An end is evaluated as a plain number, so that two windows can share it, and
# its derivative is put back afterwards from the slope of the mean.
@inline held(x) = x
@inline held(x::Dual) = value(x)
@inline moved(v, slope, x) = v
@inline moved(v, slope, x::Dual) = v + slope * (x - value(x))

# More than this many widths out, the terms above lose more digits than a short
# rule over the interval does.
const NARROW = 1.0e4

# The mean over `[h - w, h]` of the smaller tail of a law: whether that is the
# survival, whether the mean is given by its log, the mean, and what the next
# interval can share.
@inline function mean_tail(
        ::Type{L}, wants_log, state, h, w, p::Tuple
    ) where {L}
    (law, bp, mean), extra, t, was_up, was_bup, A_t, B_t = state
    # A window that is mostly below the support has a small mean CDF.
    up = mostly_below(L, h, p) && 2 * primal(h) > primal(w)
    if primal(h) > NARROW * primal(w)
        l = h - w
        v = oftype(A_t, _window_mean(u -> prob(up, L, u, p), l, h))
        wants_log && tiny(v) || return up, false, v, state
        top = logprob(up, L, h, p)
        ratio = _window_mean(u -> exp(logprob(up, L, u, p) - top), l, h)
        return up, true, oftype(A_t, top + log(ratio)), state
    end
    bup = up && mostly_below(law, h, bp)
    if !large(mean)
        h_, w_ = held(h), held(w)
        l_ = h_ - w_
        A_h, B_h = both(up, bup, L, h_, p, first(state), extra)
        A_l, B_l = l_ === t && up == was_up && bup == was_bup ? (A_t, B_t) :
            both(up, bup, L, l_, p, first(state), extra)
        E = mean * (bup ? B_l - B_h : B_h - B_l)
        v = (h_ * A_h - l_ * A_l + (up ? E : -E)) / w_
        if !(wants_log && tiny(v))
            v = moved(moved(v, (A_h - A_l) / w_, h), (A_l - v) / w_, w)
            return up, false, oftype(A_t, v),
                (first(state), extra, h_, up, bup, oftype(A_t, A_h), oftype(A_t, B_h))
        end
    end
    v = log_window(up, bup, L, h - w, h, w, p, first(state))
    return up, true, oftype(A_t, v), state
end

struct Window{Q, L} end
(f::Window)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(visit(f, carry(f, x, a, b, p...), x, a, b, p...))
@inline Batches.carry(::Window{Q, L}, x, a, b, p::Vararg{Real, N}) where {Q, L, N} =
    shares(L, zero(float(+(x, a, b, p...))), held(float(x - a)), p...)
@inline function Batches.visit(
        ::Window{Q, L}, state, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    h = float(x - a)
    zero_ = zero(state[6])
    primal(h) > 0 || return oftype(zero_, first(_ends(Q()))), state
    primal(h) == Inf && return oftype(zero_, last(_ends(Q()))), state
    up, logged, v, state = mean_tail(L, is_log(Q()), state, h, b - a, p)
    return (logged ? finish_log(Q(), up, v) : finish(Q(), up, v)), state
end

# A law truncated to, or censored at, `[lo, hi]`. Inside the bounds its tail is
# that of the law, less what is cut off and over what is kept if truncated, so
# the window is the mean above over the part inside and 0 or 1 on the rest.
struct Bounded{Q, L, K} end
(f::Bounded)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(visit(f, carry(f, x, a, b, p...), x, a, b, p...))
@inline Batches.carry(::Bounded{Q, L}, x, a, b, lo, hi, p::Vararg{Real, N}) where {Q, L, N} =
    shares(L, zero(float(+(x, a, b, lo, isfinite(hi) ? hi : zero(hi), p...))), held(float(x - a)), p...)
@inline function Batches.visit(
        ::Bounded{Q, L, K}, state, x, a, b, lo, hi, p::Vararg{Real, N}
    ) where {Q, L, K, N}
    h, w = float(x - a), b - a
    l = h - w
    zero_ = zero(state[6])
    primal(h) > primal(lo) || return oftype(zero_, first(_ends(Q()))), state
    primal(l) >= primal(hi) && return oftype(zero_, last(_ends(Q()))), state
    top = primal(h) > primal(hi) ? hi : h
    bottom = primal(l) < primal(lo) ? lo : l
    up, _, v, state = mean_tail(L, false, state, top, top - bottom, p)
    if K === :truncated
        above = primal(hi) < Inf ? prob(up, L, hi, p) : oftype(v, !up)
        below = primal(lo) > 0 ? prob(up, L, lo, p) : oftype(v, up)
        v = up ? (v - above) / (below - above) : (v - below) / (above - below)
    end
    rest = up ? bottom - l : h - top
    return finish(Q(), up, oftype(zero_, (v * (top - bottom) + rest) / w)), state
end
for (f, Q) in (
            (:below, :Below), (:above, :Above), (:logbelow, :LogBelow),
            (:logabove, :LogAbove),
        ), L in (:Gamma, :LogNormal)
    @eval function $f(
            d::Union{Truncated{<:$L}, Distributions.Censored{<:$L}},
            w::Uniform, x::AbstractVector{<:Real}
        )
        K = d isa Truncated ? :truncated : :censored
        lo, hi = something(d.lower, 0.0), something(d.upper, Inf)
        p = Distributions.params(d isa Truncated ? d.untruncated : d.uncensored)
        return K === :truncated ?
            node(Bounded{$Q, $L, :truncated}(), x, w.a, w.b, lo, hi, p...) :
            node(Bounded{$Q, $L, :censored}(), x, w.a, w.b, lo, hi, p...)
    end
end

# The same formula from log tails, for where the tails underflow or the mean
# overflows. `log_part` is the log of the integral of the small tail from its
# own end of the support to `t`.
tiny(v) = primal(v) < sqrt(floatmin(typeof(primal(v))))
large(m) = primal(m) > sqrt(floatmax(typeof(primal(m))))
@inline function log_part(
        up, bup, ::Type{L}, t, p, (_, bp, mean)::Tuple{Law{B}, Any, Any}
    ) where {L, B}
    log_m = log_mean(L, mean, p...)
    primal(t) > 0 || return bup ? log_m : oftype(log_m, -Inf)
    tail_ = log(t) + logprob(up, L, t, p)
    mean_ = log_m + logprob(bup, B, t, bp)
    up || return tail_ + log1mexp(mean_ - tail_)
    bup || return logaddexp(tail_, mean_)
    return mean_ + log1mexp(tail_ - mean_)
end
@noinline function log_window(up, bup, ::Type{L}, l, h, w, p, biased) where {L}
    at_l = log_part(up, bup, L, l, p, biased)
    at_h = log_part(up, bup, L, h, p, biased)
    most, least = bup ? (at_l, at_h) : (at_h, at_l)
    v = most + log1mexp(least - most) - log(w)
    # Below the support everything survives.
    up && primal(l) < 0 && return logaddexp(v, log(-l / w))
    return v
end

is_log(::Union{Below, Above}) = false
is_log(::Union{LogBelow, LogAbove}) = true
unit(v) = clamp(v, zero(v), one(v))
@inline finish(::Below, up, v) = up ? 1 - unit(v) : unit(v)
@inline finish(::Above, up, v) = up ? unit(v) : 1 - unit(v)
@inline finish(::LogBelow, up, v) = up ? log1p(-unit(v)) : log(unit(v))
@inline finish(::LogAbove, up, v) = up ? log(unit(v)) : log1p(-unit(v))
negative(v) = min(v, zero(v))
@inline finish_log(q::Union{Below, Above}, up, v) = finish(q, up, exp(v))
@inline finish_log(::LogBelow, up, v) = up ? log1mexp(v) : negative(v)
@inline finish_log(::LogAbove, up, v) = up ? negative(v) : log1mexp(v)

for (f, Q) in (
            (:below, :Below), (:above, :Above), (:logbelow, :LogBelow),
            (:logabove, :LogAbove),
        ), L in (:Gamma, :LogNormal), X in (:Real, :(AbstractVector{<:Real}))
    @eval $f(d::$L, w::Uniform, x::$X) =
        node(Window{$Q, $L}(), x, w.a, w.b, Distributions.params(d)...)
end

end # module
