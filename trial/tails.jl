# The tails of a law, stated once.
#
# Most laws are one of a few standard laws at a point that is moved, scaled or
# logged. A law says which, in one line of `standard`. A standard law says its
# four tails and their slopes. The rest is shared: the edges of the support, the
# four functions, and the gradient on every backend.

module Tails

using Distributions: Distributions, Gamma, LogNormal
using EpiAwareADTools: primal, _grad_p_a_series, _use_dlogQ_tail,
    _dlogQ_da_tail_series, _gamma_logQ, _gamma_logP_series,
    _upper_gamma_tail_series
using ForwardDiff: ForwardDiff, Dual, value, partials
using SpecialFunctions: gamma_inc, digamma, loggamma
using StatsFuns: normcdf, normccdf, normlogcdf, normlogccdf, normlogpdf, normpdf
using ..Nodes: node

abstract type Quantity end
struct Below <: Quantity end
struct Above <: Quantity end
struct LogBelow <: Quantity end
struct LogAbove <: Quantity end

# The value below the support, and at the far end of it.
@inline _ends(::Below) = (0, 1)
@inline _ends(::Above) = (1, 0)
@inline _ends(::LogBelow) = (-Inf, 0)
@inline _ends(::LogAbove) = (0, -Inf)

# --- The laws ---------------------------------------------------------------

struct StandardNormal end
struct StandardGamma{T}
    shape::T
end

@inline standard(::Type{<:Gamma}, x, k, θ) = StandardGamma(k), x / θ
@inline standard(::Type{<:LogNormal}, x, μ, σ) =
    StandardNormal(), (log(x) - μ) / σ

# --- The standard laws ------------------------------------------------------

@inline tail(::Below, ::StandardNormal, z::AbstractFloat) = normcdf(z)
@inline tail(::Above, ::StandardNormal, z::AbstractFloat) = normccdf(z)
@inline tail(::LogBelow, ::StandardNormal, z::AbstractFloat) = normlogcdf(z)
@inline tail(::LogAbove, ::StandardNormal, z::AbstractFloat) = normlogccdf(z)

tail(::Below, b::StandardGamma{<:AbstractFloat}, z::AbstractFloat) =
    first(gamma_inc(promote(b.shape, z)...))
tail(::Above, b::StandardGamma{<:AbstractFloat}, z::AbstractFloat) =
    last(gamma_inc(promote(b.shape, z)...))
tail(::LogAbove, b::StandardGamma{<:AbstractFloat}, z::AbstractFloat) =
    first(_gamma_logQ(promote(b.shape, z)...))
function tail(::LogBelow, b::StandardGamma{<:AbstractFloat}, z::AbstractFloat)
    k, z = promote(b.shape, z)
    p = first(gamma_inc(k, z))
    p > sqrt(floatmin(p)) && return log(p)
    return first(_gamma_logP_series(k, z))
end

# --- Slopes ------------------------------------------------------------------

@inline tail(q::Quantity, b::StandardNormal, z::Dual{T}) where {T} =
    _chain(T, q, b, value(z), z)
@inline function _chain(::Type{T}, q, b::StandardNormal, v, z) where {T}
    y = tail(q, b, v)
    return Dual{T}(y, _slope(q, v, y) * partials(z))
end
@inline _slope(::Below, v, y) = normpdf(v)
@inline _slope(::Above, v, y) = -normpdf(v)
@inline _slope(::LogBelow, v, y) = exp(normlogpdf(v) - y)
@inline _slope(::LogAbove, v, y) = -exp(normlogpdf(v) - y)

_value(::Type{T}, x::Dual{T}) where {T} = value(x)
_value(::Type, x) = x
_parts(::Type{T}, x::Dual{T}) where {T} = partials(x)

_tag(::Dual{T}, z) where {T} = T
_tag(k, ::Dual{T}) where {T} = T
_tag(::Dual{T}, ::Dual{T}) where {T} = T

for (K, Z) in ((:Dual, :Dual), (:Dual, :AbstractFloat), (:AbstractFloat, :Dual))
    @eval function tail(q::Quantity, b::StandardGamma{<:$K}, z::$Z)
        T = _tag(b.shape, z)
        k, v = promote(_value(T, b.shape), _value(T, z))
        y = tail(q, StandardGamma(k), v)
        dy = _along_point(T, _gamma_slope(q, k, v, y), z) +
            _along_shape(T, q, k, v, y, b.shape)
        return Dual{T}(y, dy)
    end
end
@inline _along_point(::Type{T}, slope, z::Dual{T}) where {T} =
    slope * partials(z)
@inline _along_point(::Type, slope, z) = false
@inline _along_shape(::Type{T}, q, k, v, y, shape::Dual{T}) where {T} =
    _gamma_shape_slope(q, k, v, y) * partials(shape)
@inline _along_shape(::Type, q, k, v, y, shape) = false
Base.:+(p::ForwardDiff.Partials, ::Bool) = p
Base.:+(::Bool, p::ForwardDiff.Partials) = p

_gamma_logpdf(k, z) = (k - 1) * log(z) - z - loggamma(k)
_gamma_slope(::Below, k, z, y) = exp(_gamma_logpdf(k, z))
_gamma_slope(::Above, k, z, y) = -exp(_gamma_logpdf(k, z))
function _gamma_slope(::LogBelow, k, z, y)
    return exp(_gamma_logpdf(k, z) - y)
end
function _gamma_slope(::LogAbove, k, z, y)
    # The log density and `y` are large and close where the survival underflows.
    primal(y) < -700 && return -inv(first(_upper_gamma_tail_series(k, z)))
    return -exp(_gamma_logpdf(k, z) - y)
end

_gamma_shape_slope(::Below, k, z, y) = _grad_p_a_series(k, z)
_gamma_shape_slope(::Above, k, z, y) = y * _log_survival_slope(k, z, y)
_gamma_shape_slope(::LogAbove, k, z, y) = _log_survival_slope(k, z, exp(y))
function _gamma_shape_slope(::LogBelow, k, z, y)
    p = exp(y)
    p > sqrt(floatmin(typeof(primal(p)))) && return _grad_p_a_series(k, z) / p
    _, S, Sk = _gamma_logP_series(k, z)
    return log(z) - digamma(k + 1) + Sk / S
end
function _log_survival_slope(k, z, Q)
    _use_dlogQ_tail(k, z, Q) && return _dlogQ_da_tail_series(k, z)
    return -_grad_p_a_series(k, z) / Q
end

# --- Shared --------------------------------------------------------------------

struct Tail{Q, L} end
@inline function (::Tail{Q, L})(x, p::Vararg{Real, N}) where {Q, L, N}
    first_value, last_value = _ends(Q())
    primal(x) <= 0 && return oftype(float(+(x, p...)), first_value)
    primal(x) == Inf && return oftype(float(+(x, p...)), last_value)
    b, z = standard(L, x, p...)
    return tail(Q(), b, z)
end

for (f, Q) in (
            (:below, :Below), (:above, :Above), (:logbelow, :LogBelow),
            (:logabove, :LogAbove),
        ), L in (:Gamma, :LogNormal)
    @eval $f(d::$L, x::Real) =
        node(Tail{$Q, $L}(), x, Distributions.params(d)...)
end

end # module
