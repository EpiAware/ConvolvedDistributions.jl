# The Enzyme rules for `_forward_rule`: `src/forward_rule.jl` says what it is.

using ConvolvedDistributions: _forward_call, _forward_batch, _value_and_slopes,
    _split, _each, _batch_duals, _pulled, _BatchPoints, _RuleTag
using Enzyme: Active, Annotation, BatchDuplicated, Const, Duplicated
using Enzyme.EnzymeRules: AugmentedReturn, FwdConfig, RevConfig, needs_primal,
    needs_shadow, runtime_activity, width
using ForwardDiff: ForwardDiff, Dual, Partials, partials

const _Number{T} = Union{Const{T}, Active{T}}

_active(args) = Val(map(a -> !(a isa Const), args))
_primals(args) = map(a -> a.val, args)
# The next share for each active argument, and `nothing` for a constant. A share
# is a number, or one for each direction at a width above one.
@inline _shares(shares) = ()
@inline _shares(shares, ::Const, rest...) =
    (nothing, _shares(shares, rest...)...)
@inline _shares(shares, ::Active, rest...) =
    (first(shares), _shares(Base.tail(shares), rest...)...)
# The shares when the result carries no derivative.
_no_shares(config, args) = map(args) do a
    a isa Const ? nothing : _each_direction(_ -> zero(a.val), config)
end
@inline _each_direction(f::F, config) where {F} =
    width(config) == 1 ? f(1) : ntuple(f, Val(width(config)))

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
    return (nothing, _shares(map(s -> s * dy.val, slopes), args...)...)
end
function EnzymeRules.reverse(
        config::RevConfig, ::Const{typeof(_forward_call)}, ::Type{<:Const},
        slopes, f::Const, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    return (nothing, _no_shares(config, args)...)
end

# Forward mode carries its own derivatives through. A call on a law's numbers is
# no `Function`: Enzyme goes through it, which is as quick.
@inline _with_derivative(a::Const) = a.val
@inline _with_derivative(a::Duplicated) =
    Dual{_RuleTag}(a.val, Partials((a.dval,)))
@inline _with_derivative(a::BatchDuplicated) =
    Dual{_RuleTag}(a.val, Partials(a.dval))
@inline function _forward_return(config, y, dys)
    needs_shadow(config) || return needs_primal(config) ? y : nothing
    width(config) == 1 && return needs_primal(config) ?
        Duplicated(y, only(dys)) : only(dys)
    return needs_primal(config) ? BatchDuplicated(y, dys) : dys
end

function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_forward_call)}, ::Type,
        f::Const{<:Function},
        args::Vararg{Annotation{T}, N}
    ) where {T <: AbstractFloat, N}
    y = f.val(map(_with_derivative, args)...)
    return _forward_return(config, _split(y, Val(width(config)), T)...)
end

# A batch.

# With runtime activity Enzyme passes points that turn out to be constant as
# their own derivative, which must be neither read nor written to. Without it
# that is a derivative like any other.
_is_constant(config, xs, dxs) = runtime_activity(config) && dxs === xs

function EnzymeRules.augmented_primal(
        config::RevConfig, ::Const{typeof(_forward_batch)}, ::Type, f::Const,
        xs::Annotation, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    ys = _batch_duals(
        f.val, xs.val, _primals(args), _active(args), Val(!(xs isa Const))
    )
    primal = needs_primal(config) ? map(ForwardDiff.value, ys) : nothing
    shadow = needs_shadow(config) ?
        _each_direction(_ -> zeros(T, length(ys)), config) : nothing
    return AugmentedReturn(primal, shadow, (ys, shadow))
end
function EnzymeRules.reverse(
        config::RevConfig, ::Const{typeof(_forward_batch)}, ::Type, tape,
        f::Const, xs::Annotation, args::Vararg{_Number{T}, N}
    ) where {T <: AbstractFloat, N}
    ys, shadow = tape
    (shadow === nothing || isempty(ys)) &&
        return (nothing, nothing, _no_shares(config, args)...)
    shares = _each_direction(config) do i
        dys = _direction(shadow, i)
        pulled = _pulled(ys, dys)
        if !(xs isa Const)
            dxs = _direction(xs.dval, i)
            if !_is_constant(config, xs.val, dxs)
                for (j, k) in enumerate(eachindex(dxs))
                    dxs[k] += dys[j] * partials(ys[j], 1)
                end
            end
            pulled = Base.tail(pulled)
        end
        fill!(dys, zero(T))
        return pulled
    end
    width(config) == 1 || (shares = _by_argument(shares...))
    return (nothing, nothing, _shares(shares, args...)...)
end

_direction(xs::AbstractVector, i) = xs
_direction(xs::Tuple, i) = xs[i]
_by_argument(shares::Vararg{Tuple, W}) where {W} = map(tuple, shares...)

@inline _points(config, xs::Const) = _BatchPoints(xs.val)
@inline _points(config, xs::Duplicated) =
    _BatchPoints(xs.val, (_slopes(config, xs.val, xs.dval),))
@inline _points(config, xs::BatchDuplicated) =
    _BatchPoints(xs.val, map(dxs -> _slopes(config, xs.val, dxs), xs.dval))
_slopes(config, xs, dxs) = _is_constant(config, xs, dxs) ? zero(xs) : dxs
function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_forward_batch)}, ::Type,
        f::Const{<:Function},
        xs::Annotation, args::Vararg{Annotation{T}, N}
    ) where {T <: AbstractFloat, N}
    ys = _each(f.val, _points(config, xs), map(_with_derivative, args)...)
    dys = ntuple(i -> map(y -> partials(y, i), ys), Val(width(config)))
    return _forward_return(config, map(ForwardDiff.value, ys), dys)
end
