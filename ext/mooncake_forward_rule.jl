# The Mooncake rules for `_forward_rule`: `src/forward_rule.jl` says what it is.
# Mooncake does not say which arguments are constant, so every one has a slope.

using ConvolvedDistributions: _forward_call, _forward_batch, _value_and_slopes,
    _split, _each, _batch_duals, _pulled, _BatchPoints, _RuleTag, _hidden_orders
using ForwardDiff: ForwardDiff, Partials, partials
using Mooncake: CoDual, NoRData, primal, tangent

_all(::Val{N}) where {N} = Val(ntuple(_ -> true, Val(N)))
@inline _with_derivative(a) =
    ForwardDiff.Dual{_RuleTag}(primal(a), Partials((tangent(a),)))

Mooncake.@is_primitive(
    Mooncake.DefaultCtx,
    Tuple{typeof(_forward_call), Any, Vararg{Base.IEEEFloat}}
)
function Mooncake.rrule!!(
        ::CoDual{typeof(_forward_call)}, f::CoDual, args::Vararg{CoDual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    y, slopes = _value_and_slopes(primal(f), map(primal, args), _all(Val(N)))
    pullback(dy) = (NoRData(), NoRData(), map(s -> s * dy, slopes)...)
    return Mooncake.zero_fcodual(y), pullback
end
function Mooncake.frule!!(
        ::Mooncake.Dual{typeof(_forward_call)}, f::Mooncake.Dual,
        args::Vararg{Mooncake.Dual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    y, dy = _split(primal(f)(map(_with_derivative, args)...), Val(1), T)
    return Mooncake.Dual(y, only(dy))
end

Mooncake.@is_primitive(
    Mooncake.DefaultCtx, Tuple{
        typeof(_forward_batch), Any, Vector{<:Base.IEEEFloat},
        Vararg{Base.IEEEFloat},
    }
)
function Mooncake.rrule!!(
        ::CoDual{typeof(_forward_batch)}, f::CoDual, xs::CoDual{<:Vector},
        args::Vararg{CoDual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    ys = _batch_duals(
        primal(f), primal(xs), map(primal, args), _all(Val(N)), Val(true)
    )
    dys, dxs = zeros(T, length(ys)), tangent(xs)
    function pullback(::NoRData)
        slopes = isempty(ys) ? ntuple(_ -> zero(T), Val(N + 1)) :
            _pulled(ys, dys)
        for j in eachindex(ys)
            dxs[j] += dys[j] * partials(ys[j], 1)
        end
        return (
            NoRData(), Mooncake.zero_rdata(primal(f)), NoRData(),
            Base.tail(slopes)...,
        )
    end
    return CoDual(map(ForwardDiff.value, ys), dys), pullback
end
function Mooncake.frule!!(
        ::Mooncake.Dual{typeof(_forward_batch)}, f::Mooncake.Dual,
        xs::Mooncake.Dual, args::Vararg{Mooncake.Dual, N}
    ) where {N}
    points = _BatchPoints(primal(xs), (tangent(xs),))
    ys = _each(primal(f), points, map(_with_derivative, args)...)
    slopes = map(y -> partials(y, 1), ys)
    return Mooncake.Dual(map(ForwardDiff.value, ys), slopes)
end

# Mooncake around ForwardDiff differentiates once more than the type says.
Mooncake.@is_primitive(
    Mooncake.DefaultCtx, Tuple{typeof(_hidden_orders), ForwardDiff.Dual}
)
function Mooncake.rrule!!(::CoDual{typeof(_hidden_orders)}, y::CoDual)
    pullback(::NoRData) = (NoRData(), Mooncake.zero_rdata(primal(y)))
    return Mooncake.zero_fcodual(1), pullback
end
Mooncake.frule!!(::Mooncake.Dual{typeof(_hidden_orders)}, y::Mooncake.Dual) =
    Mooncake.zero_dual(1)
