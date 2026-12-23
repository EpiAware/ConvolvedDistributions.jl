# The simplest version of the trial, for a relative error of 1e-6 in a value and
# 1e-4 in a gradient, and tails that stay finite beyond that.

module Lean

using Distributions: Distributions, Gamma, LogNormal, Uniform
using ForwardDiff: Dual, value, partials
using SpecialFunctions: erfc, gamma_inc, loggamma, logerfc
using StatsFuns: invsqrt2, logtwo
using ..Nodes: node
using ..Batches: Batches, carry, visit

# --- The laws -----------------------------------------------------------------

# A law is a standard law at a moved point. Its size-biased law and its mean
# give the integral of its tail.
standard(::Type{LogNormal}, x, μ, σ) = ((log(x) - μ) / σ,)
size_biased(::Type{LogNormal}, μ, σ) = (μ + σ^2, σ), exp(μ + σ^2 / 2)
mostly_below(::Type{LogNormal}, z) = z > 0
function tail(::Type{LogNormal}, upper, z)
    return erfc((upper ? z : -z) * invsqrt2) / 2
end
function logtail(::Type{LogNormal}, upper, z)
    return logerfc((upper ? z : -z) * invsqrt2) - logtwo
end

standard(::Type{Gamma}, x, k, θ) = promote(x / θ, k)
size_biased(::Type{Gamma}, k, θ) = (k + 1, θ), k * θ
mostly_below(::Type{Gamma}, y, k) = y > k
tail(::Type{Gamma}, upper, y::T, k::T) where {T <: AbstractFloat} =
    gamma_inc(k, y)[1 + upper]
# The derivative in the shape is a one-sided difference, of the log as that is
# nearly straight.
function tail(::Type{Gamma}, upper, y::D, k::D) where {T, D <: Dual{T}}
    y0, k0 = value(y), value(k)
    δ = shape_step(k0) * min(k0, one(k0))
    F(k) = tail(Gamma, upper, y0, k)
    F0 = F(k0)
    dy = (upper ? -1 : 1) * exp((k0 - 1) * log(y0) - y0 - loggamma(k0))
    dk = iszero(partials(k)) || iszero(F0) ? zero(k0) :
        F0 * log(F(k0 + δ) / F0) / δ
    return Dual{T}(F0, dy * partials(y) + dk * partials(k))
end
# The first term of either tail, for where the tail itself underflows.
function logtail(::Type{Gamma}, upper, y, k)
    log_term = k * log(y) - y - loggamma(k + 1)
    return log_term + (upper ? log(k / (y - k + 1)) : -log1p(-y / (k + 1)))
end

# --- Shared --------------------------------------------------------------------

# A larger step costs a smooth error of its own size. A smaller one lets
# rounding through, which a narrow window multiplies.
shape_step(k::AbstractFloat) = 2 * cbrt(eps(typeof(k)))
shape_step(k::Dual) = shape_step(value(k))
small(p) = p < sqrt(floatmin(typeof(p)))
small(p::Dual) = small(value(p))
finish(::Val{:below}, upper, p) = upper ? 1 - p : p
finish(::Val{:above}, upper, p) = upper ? p : 1 - p
finish(::Val{:logbelow}, upper, p) = upper ? log1p(-p) : log(p)
finish(::Val{:logabove}, upper, p) = upper ? log(p) : log1p(-p)
is_log(::Val{Q}) where {Q} = Q in (:logbelow, :logabove)
# The answer from the smaller tail, or from its log where it underflows.
function answer(q, upper, p, log_p::F) where {F}
    is_log(q) && small(p) || return finish(q, upper, clamp(p, zero(p), one(p)))
    return upper == (q === Val(:logabove)) ? log_p() : -exp(log_p())
end

struct Tail{Q, L} end
function (::Tail{Q, L})(x, p::Vararg{Real, N}) where {Q, L, N}
    T = typeof(float(+(x, p...)))
    0 < x < Inf || return T(finish(Val(Q), x > 0, zero(T)))
    z = standard(L, x, p...)
    upper = mostly_below(L, z...)
    return T(answer(Val(Q), upper, tail(L, upper, z...), () -> logtail(L, upper, z...)))
end

# Both tails at `t`, for the law and its size-biased law. A `Gamma` gets the
# second from the first.
function both(::Type{L}, upper, t, p, biased, _) where {L}
    return tail(L, upper, standard(L, t, p...)...),
        tail(L, upper, standard(L, t, biased...)...)
end
function both(::Type{Gamma}, upper, t, p, biased, log_g)
    y, k = standard(Gamma, t, p...)
    term = exp(k * log(y) - y - log_g)
    upper || (G = tail(Gamma, false, y, k + 1); return G + term, G)
    S = tail(Gamma, true, y, k)
    return S, S + term
end
constant(::Type, p...) = nothing
constant(::Type{Gamma}, k, θ) = loggamma(k + 1)

held(x) = x
held(x::Dual) = value(x)
moved(v, slope, x) = v
moved(v, slope, x::Dual) = v + slope * (x - value(x))

# A law through a uniform window: the mean of its smaller tail over `[l, h]`.
struct Window{Q, L} end
(f::Window)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(visit(f, carry(f, x, a, b, p...), x, a, b, p...))
function Batches.carry(
        ::Window{Q, L}, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    zero_ = zero(float(+(x, a, b, p...)))
    biased, mean = size_biased(L, p...)
    # A mean that overflows would meet a tail of zero.
    largest = sqrt(floatmax(typeof(held(float(x - a)))))
    return biased, min(mean, largest), constant(L, p...),
        oftype(held(float(x - a)), NaN), false, zero_, zero_
end
function Batches.visit(
        ::Window{Q, L}, state, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    biased, mean, extra, t, was_upper, A_t, B_t = state
    T = typeof(A_t)
    h_, w_ = held(float(x - a)), held(b - a)
    0 < h_ < Inf || return T(finish(Val(Q), h_ > 0, zero(T))), state
    l_ = h_ - w_
    upper = mostly_below(L, standard(L, h_, p...)...)
    A_h, B_h = both(L, upper, h_, p, biased, extra)
    A_l, B_l = l_ === t && upper == was_upper ? (A_t, B_t) :
        l_ <= 0 ? (T(upper), T(upper)) : both(L, upper, l_, p, biased, extra)
    E = mean * (B_h - B_l)
    v = (h_ * A_h - l_ * A_l - E) / w_
    v = moved(moved(v, (A_h - A_l) / w_, x - a), (A_l - v) / w_, b - a)
    log_v() = logtail(L, upper, standard(L, upper ? l_ : h_, p...)...)
    return T(answer(Val(Q), upper, v, log_v)),
        (biased, mean, extra, h_, upper, T(A_h), T(B_h))
end

for q in (:below, :above, :logbelow, :logabove), L in (:Gamma, :LogNormal)
    Q = QuoteNode(q)
    @eval $q(d::$L, x::Real) = node(Tail{$Q, $L}(), x, Distributions.params(d)...)
    @eval $q(d::$L, w::Uniform, x::Union{Real, AbstractVector{<:Real}}) =
        node(Window{$Q, $L}(), x, w.a, w.b, Distributions.params(d)...)
end

end # module
