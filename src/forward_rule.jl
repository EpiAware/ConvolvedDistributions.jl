# One gradient rule for a function of plain numbers.
#
# `_forward_rule(f, args...)` is `f(args...)`. Every backend sees one call: the
# derivatives are taken forward with ForwardDiff, and a reverse backend pulls
# them back. So `f` can branch on a value, meet the edge of a support or call a
# special function, and only ForwardDiff has to differentiate it. A compiled
# ReverseDiff tape works the call out again on each replay. `f` holds no data.
#
# `_forward_rule(f, xs, args...)` is `f(x, args...)` at each `x` of `xs`, as one
# call that carries work from a point to the next. Its `f` has a method of
# `_visit`, which returns a value and what the next point starts from, and of
# `_carry`, which gives what the first starts from.
#
# The rules for Enzyme, Mooncake and ReverseDiff are in their extensions.

struct _RuleTag end
ForwardDiff.:≺(::Type{<:ForwardDiff.Tag}, ::Type{_RuleTag}) = true
ForwardDiff.:≺(::Type{_RuleTag}, ::Type{<:ForwardDiff.Tag}) = false
# A derivative taken inside the rule, around those the rule takes.
struct _InnerTag end
ForwardDiff.:≺(::Type{<:Union{ForwardDiff.Tag, _RuleTag}}, ::Type{_InnerTag}) =
    true
ForwardDiff.:≺(::Type{_InnerTag}, ::Type{<:Union{ForwardDiff.Tag, _RuleTag}}) =
    false

# These compare as plain numbers, as the reverse backends do. ForwardDiff places
# equal numbers by their derivatives, which would move a point exactly on the
# end of a support, or on an atom, to one side of it.
const _RuleDual = Dual{<:Union{_RuleTag, _InnerTag}}
for f in (:(==), :<, :<=, :isequal, :isless)
    @eval Base.$f(x::_RuleDual, y::_RuleDual) =
        $f(ForwardDiff.value(x), ForwardDiff.value(y))
    for R in (Dual, AbstractFloat, Irrational, Integer, Rational)
        @eval Base.$f(x::_RuleDual, y::$R) = $f(ForwardDiff.value(x), y)
        @eval Base.$f(x::$R, y::_RuleDual) = $f(x, ForwardDiff.value(y))
    end
end
Base.iszero(x::_RuleDual) = iszero(ForwardDiff.value(x))

# The ReverseDiff extension has the methods for `Real`.
_forward_rule(f::F, args::Vararg{Any, N}) where {F, N} = f(args...)
@inline _forward_rule(
    f::F, args::Vararg{Union{AbstractFloat, Integer}, N}
) where {F, N} = _forward_call(f, promote(map(float, args)...)...)
@noinline _forward_call(f::F, a::T, args::Vararg{T, N}) where {
    F, T <: AbstractFloat, N,
} = f(a, args...)

_forward_rule(f::F, xs::AbstractVector, args::Vararg{Any, N}) where {F, N} =
    _each(f, _BatchPoints(xs), args...)
function _forward_rule(
        f::F, xs::Vector{<:AbstractFloat}, args::Vararg{AbstractFloat, N}
    ) where {F, N}
    return _forward_batch(f, xs, promote(args...)...)
end
# The backends' rules take a `Vector`, so a view or a range is copied.
_forward_rule(
    f::F, xs::AbstractVector{<:AbstractFloat}, args::Vararg{AbstractFloat, N}
) where {F, N} = _forward_rule(f, collect(xs), args...)
_forward_rule(
    f::F, xs::AbstractVector{<:Integer}, args::Vararg{AbstractFloat, N}
) where {F, N} = _forward_rule(f, float(xs), args...)
@noinline _forward_batch(
    f::F, xs::Vector{<:AbstractFloat}, a::T, args::Vararg{T, N}
) where {F, T <: AbstractFloat, N} = _each(f, _BatchPoints(xs), a, args...)

function _each(f::F, xs, args::Vararg{Real, N}) where {F, N}
    n = length(xs)
    n == 0 && return typeof(float(zero(eltype(xs)) + +(args...)))[]
    y, state = _visit(f, _carry(f, xs[1], args...), xs[1], args...)
    out = Vector{typeof(y)}(undef, n)
    out[1] = y
    for j in 2:n
        out[j], state = _visit(f, state, xs[j], args...)
    end
    return out
end

# The points as plain numbers, or as `Dual`s with the derivatives `dxs`: one
# tuple for every point, or a vector for each direction.
struct _BatchPoints{X, D}
    xs::X
    dxs::D
end
_BatchPoints(xs) = _BatchPoints(xs, nothing)
Base.length(p::_BatchPoints) = length(p.xs)
Base.eltype(p::_BatchPoints) = eltype(p.xs)
@inline Base.getindex(p::_BatchPoints{<:Any, Nothing}, j) =
    p.xs[firstindex(p.xs) + j - 1]
@inline function Base.getindex(p::_BatchPoints, j)
    i = firstindex(p.xs) + j - 1
    return Dual{_RuleTag}(p.xs[i], Partials(_direction(p.dxs, i)))
end
@inline _direction(dxs::Tuple{Real, Vararg{Real}}, i) = dxs
@inline _direction(dxs::Tuple{AbstractVector, Vararg{AbstractVector}}, i) =
    map(d -> d[i], dxs)

# `args` as `Dual`s, with a derivative for each that `active` marks. The first
# `ahead` places are left for the points of a batch.
@generated function _seeded(
        args::Tuple{T, Vararg{T}}, ::Val{active}, ::Val{ahead}
    ) where {T, active, ahead}
    M = count(active) + ahead
    place = ahead
    seeded = map(1:fieldcount(args)) do i
        active[i] || return :(args[$i])
        place += 1
        slopes = [:($(Int(j == place)) * one(T)) for j in 1:M]
        return :(Dual{_RuleTag}(args[$i], Partials(($(slopes...),))))
    end
    return :(($(seeded...),))
end
_unit(::Type{T}, ::Val{M}) where {T, M} =
    ntuple(j -> j == 1 ? one(T) : zero(T), Val(M))

# The value and the derivative in each marked argument.
@inline function _value_and_slopes(
        f::F, args::Tuple{T, Vararg{T}}, active::Val{A}
    ) where {F, T, A}
    return _split(f(_seeded(args, active, Val(0))...), Val(count(A)), T)
end
@inline _split(y::Dual{_RuleTag}, ::Val, ::Type) =
    ForwardDiff.value(y), partials(y).values
@inline _split(y, ::Val{M}, ::Type{T}) where {M, T} =
    convert(T, y), ntuple(_ -> zero(T), Val(M))

# The value at each point as a `Dual`. If the points are differentiated, their
# derivative comes first: a value depends on its own point alone.
function _batch_duals(
        f::F, xs, args::Tuple{T, Vararg{T}}, active::Val{A}, points::Val{P}
    ) where {F, T, A, P}
    at = P ? _BatchPoints(xs, _unit(T, Val(count(A) + 1))) : _BatchPoints(xs)
    return _each(f, at, _seeded(args, active, Val(Int(P)))...)
end
# The derivatives of a batch, each weighted by that of its value and summed.
function _pulled(ys, dys)
    total = zero(partials(first(ys)))
    for j in eachindex(ys, dys)
        total += dys[j] * partials(ys[j])
    end
    return total.values
end
