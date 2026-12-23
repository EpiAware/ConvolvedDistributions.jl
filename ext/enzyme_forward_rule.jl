# The Enzyme rules for `_forward_rule`: `src/forward_rule.jl` says what it is.

using ConvolvedDistributions: _forward_call, _forward_batch, _value_and_slopes,
    _split, _each, _batch_duals, _pulled, _Points, _RuleTag
using Enzyme: Active, Annotation, BatchDuplicated, Const, Duplicated
using Enzyme.EnzymeRules: AugmentedReturn, FwdConfig, RevConfig, needs_primal,
    needs_shadow, width
using ForwardDiff: ForwardDiff, Dual, Partials, partials

const _Number{T} = Union{Const{T}, Active{T}}

_active(args) = Val(map(a -> !(a isa Const), args))
_primals(args) = map(a -> a.val, args)
# The share of each active argument, and `nothing` for a constant.
@inline _shares(slopes, dy) = ()
@inline _shares(slopes, dy, ::Const, rest...) =
    (nothing, _shares(slopes, dy, rest...)...)
@inline _shares(slopes, dy, ::Active, rest...) =
    (first(slopes) * dy, _shares(Base.tail(slopes), dy, rest...)...)

function EnzymeRules.augmented_primal(
        config::RevConfig, ::Const{typeof(_forward_call)}, ::Type, f::Const,
        args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    y, slopes = _value_and_slopes(f.val, _primals(args), _active(args))
    return AugmentedReturn(needs_primal(config) ? y : nothing, nothing, slopes)
end
function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_forward_call)}, dy::Active, slopes,
        f::Const, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    return (nothing, _shares(slopes, dy.val, args...)...)
end
function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_forward_call)}, ::Type{<:Const}, slopes,
        f::Const, args::Vararg{Annotation, N}
    ) where {N}
    return (nothing, map(_ -> nothing, args)...)
end

# Forward mode carries its own derivatives through.
@inline _with_derivative(a::Const) = a.val
@inline _with_derivative(a::Duplicated) =
    Dual{_RuleTag}(a.val, Partials((a.dval,)))
@inline _with_derivative(a::BatchDuplicated) =
    Dual{_RuleTag}(a.val, Partials(a.dval))
@inline function _forward_return(config, y, dys)
    width(config) == 1 && return needs_primal(config) ?
        Duplicated(y, only(dys)) : only(dys)
    return needs_primal(config) ? BatchDuplicated(y, dys) : dys
end

function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_forward_call)}, ::Type, f::Const,
        args::Vararg{Annotation{T}, N}
    ) where {T <: AbstractFloat, N}
    y = f.val(map(_with_derivative, args)...)
    return _forward_return(config, _split(y, Val(width(config)), T)...)
end

# A batch.

function EnzymeRules.augmented_primal(
        config::RevConfig, ::Const{typeof(_forward_batch)}, ::Type, f::Const,
        xs::Annotation, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    ys = _batch_duals(
        f.val, xs.val, _primals(args), _active(args), Val(!(xs isa Const))
    )
    primal = needs_primal(config) ? map(ForwardDiff.value, ys) : nothing
    shadow = needs_shadow(config) ? zeros(T, length(ys)) : nothing
    return AugmentedReturn(primal, shadow, (ys, shadow))
end
function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_forward_batch)}, ::Type, tape, f::Const,
        xs::Annotation, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    ys, dys = tape
    if dys === nothing || isempty(ys)
        none = map(a -> a isa Const ? nothing : zero(T), args)
        return (nothing, nothing, none...)
    end
    slopes = _pulled(ys, dys)
    if !(xs isa Const)
        for (j, i) in enumerate(eachindex(xs.dval))
            xs.dval[i] += dys[j] * partials(ys[j], 1)
        end
        slopes = Base.tail(slopes)
    end
    fill!(dys, zero(T))
    return (nothing, nothing, _shares(slopes, one(T), args...)...)
end

@inline _points(xs::Const) = _Points(xs.val)
@inline _points(xs::Duplicated) = _Points(xs.val, (xs.dval,))
@inline _points(xs::BatchDuplicated) = _Points(xs.val, xs.dval)
function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_forward_batch)}, ::Type, f::Const,
        xs::Annotation, args::Vararg{Annotation{T}, N}
    ) where {T <: AbstractFloat, N}
    ys = _each(f.val, _points(xs), map(_with_derivative, args)...)
    dys = ntuple(i -> map(y -> partials(y, i), ys), Val(width(config)))
    return _forward_return(config, map(ForwardDiff.value, ys), dys)
end
