module ConvolvedDistributionsReverseDiffExt

# The ReverseDiff rules for `_forward_rule`: `src/forward_rule.jl` says what it
# is. Each replay of a tape works the values and slopes out again.

using ConvolvedDistributions: ConvolvedDistributions, _forward_rule,
    _value_and_slopes, _batch_duals, _pulled, _each, _BatchPoints
using ForwardDiff: ForwardDiff, partials
using ReverseDiff: ReverseDiff, SpecialInstruction, TrackedArray, TrackedReal,
    capture, deriv, hastape, pull_value!, record!, tape, track, unseed!, value

const _TrackedPoints = Union{TrackedArray, AbstractVector{<:TrackedReal}}

# Whether anything is tracked, and which arguments are, from their types alone.
@inline _tracked() = false
@inline _tracked(x, rest...) = _tracked(rest...)
@inline _tracked(::Union{TrackedReal, _TrackedPoints}, rest...) = true
_marks(::A) where {A <: Tuple} = Val(map(T -> T <: TrackedReal, fieldtypes(A)))
# A tape stores a tracked constant as a plain number.
_on_tape(x) = true
_on_tape(x::TrackedReal) = hastape(x)

_plain(x) = x
_plain(x::Union{TrackedReal, TrackedArray}) = value(x)
_plain(xs::AbstractVector{<:TrackedReal}) = map(value, xs)

struct _Call{F, S}
    f::F
    slopes::S
end

function ConvolvedDistributions._forward_rule(
        f::F, args::Vararg{Real, N}
    ) where {F, N}
    _tracked(args...) || return f(args...)
    all(_on_tape, args) || return _record(f, map(capture, args)...)
    return _record(f, args...)
end
function _record(f::F, args::Vararg{Real, N}) where {F, N}
    _tracked(args...) || return f(args...)
    values = promote(map(_plain, args)...)
    y, slopes = _value_and_slopes(f, values, _marks(args))
    tp = tape(args...)
    output = track(y, tp)
    record!(tp, SpecialInstruction, _Call(f, Ref(slopes)), args, output)
    return output
end
@noinline function ReverseDiff.special_forward_exec!(
        call::SpecialInstruction{<:_Call}
    )
    foreach(pull_value!, call.input)
    y, call.func.slopes[] = _value_and_slopes(
        call.func.f, promote(map(_plain, call.input)...), _marks(call.input)
    )
    ReverseDiff.value!(call.output, y)
    return nothing
end
@noinline function ReverseDiff.special_reverse_exec!(
        call::SpecialInstruction{<:_Call}
    )
    _give(call.func.slopes[], deriv(call.output), call.input...)
    unseed!(call.output)
    return nothing
end
@inline _give(slopes, dy) = nothing
@inline _give(slopes, dy, x, rest...) = _give(slopes, dy, rest...)
@inline function _give(slopes, dy, x::TrackedReal, rest...)
    ReverseDiff._add_to_deriv!(x, first(slopes) * dy)
    return _give(Base.tail(slopes), dy, rest...)
end

struct _Batch{F, D}
    f::F
    duals::D
end

function ConvolvedDistributions._forward_rule(
        f::F, xs::AbstractVector{<:Real}, args::Vararg{Real, N}
    ) where {F, N}
    _tracked(xs, args...) || return _each(f, _BatchPoints(xs), args...)
    all(_on_tape, args) || return _record_batch(f, xs, map(capture, args)...)
    return _record_batch(f, xs, args...)
end
function _duals(f::F, xs, args::Vararg{Real, N}) where {F, N}
    values = promote(map(_plain, args)...)
    return _batch_duals(f, _plain(xs), values, _marks(args), Val(_tracked(xs)))
end
function _record_batch(f::F, xs, args::Vararg{Real, N}) where {F, N}
    _tracked(xs, args...) || return _each(f, _BatchPoints(xs), args...)
    duals = _duals(f, xs, args...)
    tp = tape(xs, args...)
    output = track(map(ForwardDiff.value, duals), tp)
    record!(tp, SpecialInstruction, _Batch(f, duals), (xs, args...), output)
    return output
end
@noinline function ReverseDiff.special_forward_exec!(
        call::SpecialInstruction{<:_Batch}
    )
    foreach(x -> _tracked(x) && pull_value!(x), call.input)
    copyto!(call.func.duals, _duals(call.func.f, call.input...))
    map!(ForwardDiff.value, value(call.output), call.func.duals)
    return nothing
end
@noinline function ReverseDiff.special_reverse_exec!(
        call::SpecialInstruction{<:_Batch}
    )
    xs, args = first(call.input), Base.tail(call.input)
    ys, dys = call.func.duals, deriv(call.output)
    isempty(ys) && return nothing
    slopes = _pulled(ys, dys)
    if _tracked(xs)
        for (j, i) in enumerate(eachindex(xs))
            ReverseDiff._add_to_deriv!(xs[i], dys[j] * partials(ys[j], 1))
        end
        slopes = Base.tail(slopes)
    end
    _give(slopes, true, args...)
    unseed!(call.output)
    return nothing
end

end
