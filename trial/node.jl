# One node for reverse differentiation.
#
# `node(f, args...)` is `f(args...)` for a function of a few numbers. A reverse
# backend sees one call with one rule: the derivatives are taken forward, with
# ForwardDiff, and pulled back. So `f` can choose a branch by value, meet the
# edge of a support, or call a special function, and only ForwardDiff has to
# know how to differentiate it. `f` holds no data.

module Nodes

using ForwardDiff: ForwardDiff, Dual, Partials, value, partials
using EpiAwareADTools: _replayed
using ReverseDiff: ReverseDiff, TrackedReal
using Enzyme: Enzyme, Active, Annotation, Const, Duplicated, BatchDuplicated
using Enzyme.EnzymeRules: EnzymeRules, AugmentedReturn, RevConfig, FwdConfig
using Mooncake: Mooncake, CoDual, NoRData

export node

# ReverseDiff works the call out again on each replay of a tape.
struct Recorded{F, S}
    f::F
    slopes::S
end

function node(f::F, args::Vararg{Real, N}) where {F, N}
    _tracked(args...) || return f(args...)
    # The tape stores a tracked constant as a plain number.
    all(_on_tape, args) || return _record(f, map(ReverseDiff.capture, args)...)
    return _record(f, args...)
end
@inline _tracked() = false
@inline _tracked(x, rest...) = _tracked(rest...)
@inline _tracked(x::TrackedReal, rest...) = true
_on_tape(x) = true
_on_tape(x::TrackedReal) = ReverseDiff.hastape(x)

function _record(f::F, args::Vararg{Real, N}) where {F, N}
    _tracked(args...) || return f(args...)
    values = promote(map(ReverseDiff.value, args)...)
    # A tracked value that is itself a `Dual` or tracked is a nested call.
    first(values) isa AbstractFloat || return _replayed(f, args...)
    active = _marks(args)
    y, slopes = value_and_slopes(f, values, active)
    tape = ReverseDiff.tape(args...)
    output = ReverseDiff.track(y, tape)
    ReverseDiff.record!(
        tape, ReverseDiff.SpecialInstruction,
        Recorded(f, Ref(slopes)), args, output
    )
    return output
end
_marks(args::A) where {A <: Tuple} =
    Val(map(T -> T <: TrackedReal, fieldtypes(A)))

@noinline function ReverseDiff.special_forward_exec!(
        call::ReverseDiff.SpecialInstruction{<:Recorded}
    )
    foreach(ReverseDiff.pull_value!, call.input)
    values = promote(map(ReverseDiff.value, call.input)...)
    y, slopes = value_and_slopes(call.func.f, values, _marks(call.input))
    call.func.slopes[] = slopes
    ReverseDiff.value!(call.output, y)
    return nothing
end

@noinline function ReverseDiff.special_reverse_exec!(
        call::ReverseDiff.SpecialInstruction{<:Recorded}
    )
    _add(call.func.slopes[], ReverseDiff.deriv(call.output), call.input...)
    ReverseDiff.unseed!(call.output)
    return nothing
end
@inline _add(slopes, dy) = nothing
@inline _add(slopes, dy, x, rest...) = _add(slopes, dy, rest...)
@inline function _add(slopes, dy, x::TrackedReal, rest...)
    ReverseDiff._add_to_deriv!(x, first(slopes) * dy)
    return _add(Base.tail(slopes), dy, rest...)
end
@inline node(f::F, args::Vararg{AbstractFloat, N}) where {F, N} =
    _node(f, promote(args...)...)
@inline node(f::F, args::Vararg{Dual, N}) where {F, N} = f(args...)

@noinline _node(f::F, args::Vararg{T, N}) where {F, T <: AbstractFloat, N} =
    f(args...)

struct NodeTag end
ForwardDiff.:≺(::Type{NodeTag}, ::Type{<:ForwardDiff.Tag}) = true
ForwardDiff.:≺(::Type{<:ForwardDiff.Tag}, ::Type{NodeTag}) = false

# The value and the derivative in each argument that `active` marks.
@generated function value_and_slopes(
        f::F, args::NTuple{N, T}, ::Val{active}
    ) where {F, N, T, active}
    M = count(active)
    seen = 0
    inputs = map(1:N) do i
        active[i] || return :(args[$i])
        seen += 1
        seeds = [:(T($(j == seen))) for j in 1:M]
        return :(Dual{NodeTag}(args[$i], Partials(($(seeds...),))))
    end
    return quote
        Base.@_inline_meta
        return _split(f($(inputs...)), Val($M), T)
    end
end
@inline _split(y::Dual, ::Val, ::Type) = value(y), partials(y).values
@inline _split(y, ::Val{M}, ::Type{T}) where {M, T} =
    convert(T, y), ntuple(_ -> zero(T), Val(M))

# Enzyme.

_active(args) = Val(map(a -> !(a isa Const), args))

function EnzymeRules.augmented_primal(
        config::RevConfig, ::Const{typeof(_node)}, ::Type{RT}, f::Const,
        args::Vararg{Union{Const{T}, Active{T}}, N}
    ) where {RT, T <: AbstractFloat, N}
    y, slopes = value_and_slopes(f.val, map(a -> a.val, args), _active(args))
    primal = EnzymeRules.needs_primal(config) ? y : nothing
    return AugmentedReturn(primal, nothing, slopes)
end

function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_node)}, dret::Active, slopes, f::Const,
        args::Vararg{Union{Const{T}, Active{T}}, N}
    ) where {T <: AbstractFloat, N}
    return (nothing, _pull(slopes, dret.val, args...)...)
end
function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_node)}, ::Type{<:Const}, slopes, f::Const,
        args::Vararg{Annotation, N}
    ) where {N}
    return (nothing, map(_ -> nothing, args)...)
end
@inline _pull(slopes, dy) = ()
@inline _pull(slopes, dy, ::Const, rest...) = (nothing, _pull(slopes, dy, rest...)...)
@inline _pull(slopes, dy, ::Active, rest...) =
    (first(slopes) * dy, _pull(Base.tail(slopes), dy, rest...)...)

function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_node)}, ::Type{RT}, f::Const,
        args::Vararg{Annotation{T}, N}
    ) where {RT, T <: AbstractFloat, N}
    width = Val(EnzymeRules.width(config))
    y, dy = _split(f.val(map(a -> _seeded(width, a), args)...), width, T)
    EnzymeRules.width(config) == 1 && return EnzymeRules.needs_primal(config) ?
        Duplicated(y, only(dy)) : only(dy)
    return EnzymeRules.needs_primal(config) ? BatchDuplicated(y, dy) : dy
end
@inline _seeded(::Val, a::Const) = a.val
@inline _seeded(::Val{1}, a::Duplicated) = Dual{NodeTag}(a.val, Partials((a.dval,)))
@inline _seeded(::Val, a::BatchDuplicated) = Dual{NodeTag}(a.val, Partials(a.dval))

# Mooncake.

Mooncake.@is_primitive(
    Mooncake.DefaultCtx,
    Tuple{typeof(_node), Any, Vararg{Base.IEEEFloat}}
)
function Mooncake.rrule!!(
        ::CoDual{typeof(_node)}, f::CoDual, args::Vararg{CoDual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    y, slopes = value_and_slopes(
        Mooncake.primal(f), map(Mooncake.primal, args),
        Val(ntuple(_ -> true, Val(N)))
    )
    pullback(dy) = (NoRData(), NoRData(), map(s -> s * dy, slopes)...)
    return Mooncake.zero_fcodual(y), pullback
end
function Mooncake.frule!!(
        ::Mooncake.Dual{typeof(_node)}, f::Mooncake.Dual,
        args::Vararg{Mooncake.Dual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    seeded = map(args) do a
        Dual{NodeTag}(Mooncake.primal(a), Partials((Mooncake.tangent(a),)))
    end
    y, dy = _split(Mooncake.primal(f)(seeded...), Val(1), T)
    return Mooncake.Dual(y, only(dy))
end

end # module
