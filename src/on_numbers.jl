# A call on a law as a call on the numbers the law holds.
#
# `_forward_rule` differentiates a function of plain numbers in one step, where
# the backends would otherwise work through each step of an integral. So a law
# of a few numbers is taken apart, and put back together inside the rule.

# `f(d, x, rest...)` as a function of `x` and the numbers of `(d, rest...)`,
# whose type is `A`.
struct _OnNumbers{F, A} end
_on_numbers(f::F, args::A, x) where {F, A} =
    _forward_rule(_OnNumbers{F, A}(), x, _taken_apart(args)...)

# With more numbers a reverse pass is quicker.
const _MOST_NUMBERS = 12

# How many numbers a type holds, or -1 if it holds anything else or `map_params`
# may not visit them in the order of the fields.
function _how_many(::Type{T}) where {T}
    T === Float64 && return 1
    _is_fixed(T) && return 0
    T <: Tuple || _visits_fields(T) || return -1
    n = map(_how_many, fieldtypes(T))
    return any(<(0), n) ? -1 : sum(n; init = 0)
end
_is_fixed(::Type{T}) where {T} = Base.issingletontype(T) || T <: Type
_fixed(::Type{T}) where {T} = T <: Type ? only(T.parameters) : T.instance

# The laws ForwardDiff goes through in every operation.
const _PlainLaw = Union{
    Beta, Chisq, Exponential, Gamma, LogLogistic, LogNormal, Normal, Pareto,
    TDist, Uniform, Weibull, Bernoulli, Geometric, NegativeBinomial, Poisson,
}
_visits_fields(::Type) = false
_visits_fields(
    ::Type{
        <:Union{
            _PlainLaw, Truncated, Distributions.AffineDistribution,
            _Combination, Mixed{<:Type{<:_PlainLaw}},
        },
    }
) = true
# These cost enough for a reverse pass to be quicker.
_visits_fields(::Type{<:Convolved{<:Tuple{Any, Any, Any, Vararg}}}) = false

@generated function _in_numbers(::Type{A}, ::Type{X}) where {A, X}
    point = X <: Union{StridedVector, AbstractRange} ? eltype(X) : X
    return point <: Union{Float64, Integer} &&
        0 < _how_many(fieldtype(A, 1)) && 0 < _how_many(A) <= _MOST_NUMBERS
end

function _read(::Type{T}, at) where {T}
    T === Float64 && return Any[at]
    _is_fixed(T) && return Any[]
    fields = enumerate(fieldtypes(T))
    parts = [_read(F, :(getfield($at, $i))) for (i, F) in fields]
    return reduce(vcat, parts; init = Any[])
end
@generated _taken_apart(args) = Expr(:tuple, _read(args, :args)...)

function _build(::Type{T}, numbers) where {T}
    T === Float64 && return popfirst!(numbers)
    _is_fixed(T) && return _fixed(T)
    parts = map(F -> _build(F, numbers), fieldtypes(T))
    return T <: Tuple ? Expr(:tuple, parts...) : Expr(:new, T, parts...)
end
@generated _from_numbers(::Type{A}, numbers::NTuple{N, Float64}) where {A, N} =
    _build(A, Any[:(numbers[$i]) for i in 1:N])

@inline _from_numbers(::Type{A}, numbers::Tuple) where {A} =
    _with_slopes(A, promote(numbers...))
@inline function _with_slopes(::Type{A}, numbers::NTuple{N, Dual}) where {A, N}
    d, rest... = _from_numbers(A, map(ForwardDiff.value, numbers))
    seen = Ref(0)
    next = _ -> numbers[seen[] += 1]
    args = (map_params(next, d), map(r -> r isa Real ? next(r) : r, rest)...)
    seen[] == N || error("`map_params` did not visit each number of $A")
    return args
end

@inline function _call(::_OnNumbers{F, A}, x, numbers) where {F, A}
    d, rest... = _from_numbers(A, numbers)
    return F.instance(d, x, rest...)
end
# The rules need the derivatives of every value, and to infer their type.
@inline function (f::_OnNumbers)(x, numbers::Vararg{Real, N}) where {N}
    T = eltype(promote(x, numbers...))
    y = _call(f, x, numbers)
    return T <: Dual ? convert(T, y)::T : y
end
# The points of a batch share work, so they stay in one call.
function _each(
        f::_OnNumbers, xs::_BatchPoints, numbers::Vararg{Real, N}
    ) where {N}
    points = xs.dxs === nothing ? xs.xs : [xs[j] for j in 1:length(xs)]
    T = eltype(promote(zero(eltype(points)), numbers...))
    ys = _call(f, points, numbers)
    return T <: Dual ? convert(Vector{T}, ys)::Vector{T} : ys
end

# The backends' extensions compile this gradient ahead, so that a session's
# first is quicker. It needs only `exp` and `log`, as Mooncake cannot compile a
# call to a C library ahead. An extension has no preferences of its own, so each
# asks for those of the package.
_first_gradient(t) =
    cdf(convolved(Weibull(t[1], t[2]), Exponential(t[3])), 2.0)
