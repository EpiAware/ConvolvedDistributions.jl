# The node for a batch: `node(f, xs, args...)` is `f` at each of `xs`, as one
# call with one rule. `f` can carry what neighbouring points share: it starts
# from `carry(f, x, args...)`, and `visit` returns a value and the next carry.

module Batches

using ForwardDiff: Dual, Partials, value, partials
using ReverseDiff: ReverseDiff, TrackedReal, TrackedArray
using Enzyme: Active, Annotation, Const, Duplicated
using Enzyme.EnzymeRules: EnzymeRules, AugmentedReturn, RevConfig, FwdConfig
using Mooncake: Mooncake, CoDual, NoRData
using ..Nodes: Nodes, NodeTag, node, _node, _marks, _on_tape, _active, _pull, _seeded

export carry, visit

carry(f, args...) = nothing
@inline visit(f::F, ::Nothing, args::Vararg{Any, N}) where {F, N} =
    f(args...), nothing

# The points, as plain numbers or as `Dual`s with the given derivatives.
struct Points{X}
    xs::X
end
struct SeededPoints{X, D}
    xs::X
    dxs::D
end
@inline (p::Points)(j) = p.xs[j]
@inline (p::SeededPoints)(j) =
    Dual{NodeTag}(p.xs[j], Partials(_slope_at(p.dxs, j)))
@inline _slope_at(slope::Tuple{Vararg{Real}}, j) = slope
@inline _slope_at(dx::AbstractVector, j) = (dx[j],)
@inline _slope_at(dxs::Tuple{Vararg{AbstractVector}}, j) = map(d -> d[j], dxs)

function _each(f::F, at::A, xs, args::Vararg{Real, N}) where {F, A, N}
    isempty(xs) && return typeof(float(+(at(1), args...)))[]
    state = carry(f, at(1), args...)
    y, state = visit(f, state, at(1), args...)
    out = Vector{typeof(y)}(undef, length(xs))
    out[1] = y
    for j in 2:length(xs)
        out[j], state = visit(f, state, at(j), args...)
    end
    return out
end

function Nodes.node(
        f::F, xs::AbstractVector{<:Real}, args::Vararg{Real, N}
    ) where {F, N}
    any(_taped, (xs, args...)) || return _each(f, Points(xs), xs, args...)
    all(_on_tape, args) ||
        return _record(f, xs, map(ReverseDiff.capture, args)...)
    return _record(f, xs, args...)
end
_taped(x) = x isa Union{TrackedReal, TrackedArray, AbstractArray{<:TrackedReal}}
function Nodes.node(
        f::F, xs::AbstractVector{<:AbstractFloat},
        args::Vararg{AbstractFloat, N}
    ) where {F, N}
    T = promote_type(map(typeof, args)...)
    return _batch(f, xs, map(T, args)...)
end
@noinline _batch(
    f::F, xs::AbstractVector{<:AbstractFloat}, args::Vararg{T, N}
) where {F, T <: AbstractFloat, N} = _each(f, Points(xs), xs, args...)

# The values at each point as `Dual`s. A slot for the points comes first when
# they are differentiated: a value depends on its own point alone.
@generated function _duals(
        f::F, xs, args::NTuple{N, T}, ::Val{points}, ::Val{active}
    ) where {F, N, T, points, active}
    M = count(active) + points
    seed(i) = Expr(:tuple, [:(T($(i == j))) for j in 1:M]...)
    seen = Int(points)
    inputs = map(1:N) do i
        active[i] || return :(args[$i])
        seen += 1
        return :(Dual{NodeTag}(args[$i], Partials($(seed(seen)))))
    end
    at = points ? :(SeededPoints(xs, $(seed(1)))) : :(Points(xs))
    return :(_each(f, $at, xs, $(inputs...)))
end
function _totals(ys, dys)
    total = zero(partials(first(ys)))
    @inbounds for j in eachindex(ys, dys)
        total += dys[j] * partials(ys[j])
    end
    return total.values
end
_onto!(dxs, ys, dys) = for j in eachindex(ys)
    dxs[j] += dys[j] * partials(ys[j], 1)
end

# ReverseDiff.
struct RecordedBatch{F, D}
    f::F
    duals::D
end
_plain(x) = x
_plain(x::Union{TrackedReal, TrackedArray}) = ReverseDiff.value(x)
_plain(x::AbstractArray{<:TrackedReal}) = map(ReverseDiff.value, x)
function _duals_of(f::F, xs, args::Vararg{Real, N}) where {F, N}
    values = promote(map(_plain, args)...)
    return _duals(f, _plain(xs), values, Val(_taped(xs)), _marks(args))
end
function _record(f::F, xs, args::Vararg{Real, N}) where {F, N}
    duals = _duals_of(f, xs, args...)
    tape = ReverseDiff.tape(xs, args...)
    output = ReverseDiff.track(map(value, duals), tape)
    ReverseDiff.record!(
        tape, ReverseDiff.SpecialInstruction,
        RecordedBatch(f, duals), (xs, args...), output
    )
    return output
end
@noinline function ReverseDiff.special_forward_exec!(
        call::ReverseDiff.SpecialInstruction{<:RecordedBatch}
    )
    foreach(x -> _taped(x) && ReverseDiff.pull_value!(x), call.input)
    copyto!(call.func.duals, _duals_of(call.func.f, call.input...))
    map!(value, ReverseDiff.value(call.output), call.func.duals)
    return nothing
end
@noinline function ReverseDiff.special_reverse_exec!(
        call::ReverseDiff.SpecialInstruction{<:RecordedBatch}
    )
    xs, args = first(call.input), Base.tail(call.input)
    ys, dys = call.func.duals, ReverseDiff.deriv(call.output)
    isempty(ys) && return nothing
    totals = _totals(ys, dys)
    if _taped(xs)
        for j in eachindex(ys)
            ReverseDiff._add_to_deriv!(xs[j], dys[j] * partials(ys[j], 1))
        end
        totals = Base.tail(totals)
    end
    Nodes._add(totals, true, args...)
    ReverseDiff.unseed!(call.output)
    return nothing
end

# Enzyme.
function EnzymeRules.augmented_primal(
        config::RevConfig, ::Const{typeof(_batch)}, ::Type{RT}, f::Const,
        xs::Annotation, args::Vararg{Union{Const{T}, Active{T}}, N}
    ) where {RT, T <: AbstractFloat, N}
    ys = _duals(
        f.val, xs.val, map(a -> a.val, args), Val(!(xs isa Const)), _active(args)
    )
    primal = EnzymeRules.needs_primal(config) ? map(value, ys) : nothing
    shadow = EnzymeRules.needs_shadow(config) ? zeros(T, length(ys)) : nothing
    return AugmentedReturn(primal, shadow, (ys, shadow))
end
function EnzymeRules.reverse(
        ::RevConfig, ::Const{typeof(_batch)}, ::Type{RT}, tape, f::Const,
        xs::Annotation, args::Vararg{Union{Const{T}, Active{T}}, N}
    ) where {RT, T <: AbstractFloat, N}
    ys, shadow = tape
    (shadow === nothing || isempty(ys)) && return (
        nothing, nothing, map(a -> a isa Const ? nothing : zero(T), args)...,
    )
    totals = _totals(ys, shadow)
    if !(xs isa Const)
        _onto!(xs.dval, ys, shadow)
        totals = Base.tail(totals)
    end
    fill!(shadow, zero(T))
    return (nothing, nothing, _pull(totals, one(T), args...)...)
end
function EnzymeRules.forward(
        config::FwdConfig, ::Const{typeof(_batch)}, ::Type{RT}, f::Const,
        xs::Annotation, args::Vararg{Annotation{T}, N}
    ) where {RT, T <: AbstractFloat, N}
    W = EnzymeRules.width(config)
    at = xs isa Const ? Points(xs.val) : SeededPoints(xs.val, xs.dval)
    ys = _each(f.val, at, xs.val, map(a -> _seeded(Val(W), a), args)...)
    dys = ntuple(i -> map(y -> partials(y, i), ys), Val(W))
    if EnzymeRules.needs_primal(config)
        primal = map(value, ys)
        return W == 1 ? Duplicated(primal, only(dys)) :
            EnzymeRules.BatchDuplicated(primal, dys)
    end
    return W == 1 ? only(dys) : dys
end

# Mooncake.
Mooncake.@is_primitive(
    Mooncake.DefaultCtx,
    Tuple{typeof(_batch), Any, Vector{<:Base.IEEEFloat}, Vararg{Base.IEEEFloat}}
)
function Mooncake.rrule!!(
        ::CoDual{typeof(_batch)}, f::CoDual, xs::CoDual{<:Vector},
        args::Vararg{CoDual{T}, N}
    ) where {T <: Base.IEEEFloat, N}
    ys = _duals(
        Mooncake.primal(f), Mooncake.primal(xs), map(Mooncake.primal, args),
        Val(true), Val(ntuple(_ -> true, Val(N)))
    )
    dys, dxs = zeros(T, length(ys)), Mooncake.tangent(xs)
    function pullback(::NoRData)
        isempty(ys) && return (
            NoRData(), NoRData(), NoRData(), ntuple(_ -> zero(T), Val(N))...,
        )
        _onto!(dxs, ys, dys)
        return (
            NoRData(), NoRData(), NoRData(), Base.tail(_totals(ys, dys))...,
        )
    end
    return CoDual(map(value, ys), dys), pullback
end
function Mooncake.frule!!(
        ::Mooncake.Dual{typeof(_batch)}, f::Mooncake.Dual, xs::Mooncake.Dual,
        args::Vararg{Mooncake.Dual, N}
    ) where {N}
    seeded = map(args) do a
        Dual{NodeTag}(Mooncake.primal(a), Partials((Mooncake.tangent(a),)))
    end
    x, dx = Mooncake.primal(xs), Mooncake.tangent(xs)
    ys = _each(
        Mooncake.primal(f), SeededPoints(x, dx), x,
        seeded...
    )
    return Mooncake.Dual(map(value, ys), map(y -> partials(y, 1), ys))
end

end # module
