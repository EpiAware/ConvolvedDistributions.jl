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

# A law writes `tails(L, upper, t, p, c)` once: its tail at `t`, and the tail of
# its size-biased law, which gives the integral. `upper` is `nothing` for
# whichever side is smaller, and is returned with them. `setup` holds what every
# point shares, with the mean first, and is `nothing` outside a window, where the
# second tail is not needed.

setup(::Type{LogNormal}, μ, σ) = (exp(μ + σ^2 / 2),)
function tails(::Type{LogNormal}, side, t, (μ, σ), c)
    z = (log(t) - μ) / σ
    upper = side === nothing ? z > 0 : side
    s = upper ? invsqrt2 : -invsqrt2
    F = erfc(s * z) / 2
    c === nothing && return upper, F, F
    return upper, F, erfc(s * (z - σ)) / 2
end
function logtail(::Type{LogNormal}, upper, t, (μ, σ))
    return logerfc((upper ? invsqrt2 : -invsqrt2) * (log(t) - μ) / σ) - logtwo
end

setup(::Type{Gamma}, k, θ) = (k * θ, loggamma(k + 1))
function tails(::Type{Gamma}, side, t, (k, θ), c)
    y = t / θ
    upper = side === nothing ? y > k : side
    if c === nothing
        F = gamma_tail(upper, promote(y, k)...)
        return upper, F, F
    end
    term = exp(k * log(y) - y - c[2])
    upper || (G = gamma_tail(false, promote(y, k + 1)...); return upper, G + term, G)
    F = gamma_tail(true, promote(y, k)...)
    return upper, F, F + term
end
# The first term of either tail, for where the tail itself underflows.
function logtail(::Type{Gamma}, upper, t, (k, θ))
    y = t / θ
    log_term = k * log(y) - y - loggamma(k + 1)
    return log_term + (upper ? log(k / (y - k + 1)) : -log1p(-y / (k + 1)))
end

gamma_tail(upper, y::T, k::T) where {T <: AbstractFloat} =
    gamma_inc(k, y)[1 + upper]
# The derivative in the shape is a one-sided difference, of the log as that is
# nearly straight.
function gamma_tail(upper, y::D, k::D) where {T, D <: Dual{T}}
    y0, k0 = value(y), value(k)
    F(k) = gamma_tail(upper, y0, k)
    F0, δ = F(k0), shape_step(k0) * min(k0, one(k0))
    dy = (upper ? -1 : 1) * exp((k0 - 1) * log(y0) - y0 - loggamma(k0))
    dk = iszero(partials(k)) || iszero(F0) ? zero(k0) :
        F0 * log(F(k0 + δ) / F0) / δ
    return Dual{T}(F0, dy * partials(y) + dk * partials(k))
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
    upper, F, _ = tails(L, nothing, x, p, nothing)
    return T(answer(Val(Q), upper, F, () -> logtail(L, upper, x, p)))
end

held(x) = x
held(x::Dual) = value(x)
moved(v, slope, x) = v
moved(v, slope, x::Dual) = v + slope * (x - value(x))

# A law through a uniform window: the mean of its smaller tail over `[l, h]`. In
# a batch, `l` is often the last `h`.
struct Window{Q, L} end
(f::Window)(x, a, b, p::Vararg{Real, N}) where {N} =
    first(visit(f, carry(f, x, a, b, p...), x, a, b, p...))
function Batches.carry(
        ::Window{Q, L}, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    zero_, h = zero(float(+(x, a, b, p...))), held(float(x - a))
    return setup(L, p...), oftype(h, NaN), false, zero_, zero_
end
function Batches.visit(
        ::Window{Q, L}, state, x, a, b, p::Vararg{Real, N}
    ) where {Q, L, N}
    c, t, last_upper, F_t, G_t = state
    T = typeof(F_t)
    h, w = held(float(x - a)), held(b - a)
    0 < h < Inf || return T(finish(Val(Q), h > 0, zero(T))), state
    l = h - w
    upper, F_h, G_h = tails(L, nothing, h, p, c)
    F_l, G_l = l === t && upper == last_upper ? (F_t, G_t) :
        l <= 0 ? (T(upper), T(upper)) : Base.tail(tails(L, upper, l, p, c))
    # A mean that overflows would meet a tail of zero.
    mean = min(first(c), sqrt(floatmax(typeof(h))))
    v = (h * F_h - l * F_l - mean * (G_h - G_l)) / w
    v = moved(moved(v, (F_h - F_l) / w, x - a), (F_l - v) / w, b - a)
    log_v() = logtail(L, upper, upper && l > 0 ? l : h, p)
    return T(answer(Val(Q), upper, v, log_v)), (c, h, upper, T(F_h), T(G_h))
end

for q in (:below, :above, :logbelow, :logabove), L in (:Gamma, :LogNormal)
    Q = QuoteNode(q)
    @eval $q(d::$L, x::Real) = node(Tail{$Q, $L}(), x, Distributions.params(d)...)
    @eval $q(d::$L, w::Uniform, x::Union{Real, AbstractVector{<:Real}}) =
        node(Window{$Q, $L}(), x, w.a, w.b, Distributions.params(d)...)
end

end # module
