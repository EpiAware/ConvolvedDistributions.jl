# The ends of the support of a law, on live values.
#
# The infinite end of a law scaled by `σ` is `σ * Inf`, whose slope in `σ` is
# infinite. A reverse pass multiplies it by zero, which gives `NaN`. An infinite
# end does not move, so it is a constant, chosen by its sign.

_lower(d) = minimum(d)
_upper(d) = maximum(d)
_lower(d::Distributions.AffineDistribution) =
    _moved_end(d, primal(d.σ) > 0 ? _lower(d.ρ) : _upper(d.ρ))
_upper(d::Distributions.AffineDistribution) =
    _moved_end(d, primal(d.σ) > 0 ? _upper(d.ρ) : _lower(d.ρ))
_moved_end(d, x) = isinf(primal(x)) ?
    _infinity(_end_type(d.μ, d.σ, x), primal(d.σ) * primal(x)) :
    _finite_end(_shifted, d.μ, d.σ, x)
_shifted(μ, σ, x) = μ + σ * x
# `u * v` for two ends. A zero end by an infinite one gives zero, not `NaN`.
# As floats, since the last count of a `Poisson` can be `0` or `Inf`.
_end_product(u, v) = _end_times(float(u), float(v))
_end_product(u::Integer, v::Integer) = u * v
function _end_times(u, v)
    (iszero(primal(u)) || iszero(primal(v))) && return zero(u) * zero(v)
    return isinf(primal(u)) || isinf(primal(v)) ?
        _infinity(_end_type(u, v), primal(u) * primal(v)) :
        _finite_end(*, u, v)
end
# `u / v` for two ends, which is infinite where `v` is zero.
_end_ratio(u, v) = iszero(primal(v)) ?
    _infinity(_end_type(u, v), primal(u) / primal(v)) : _finite_end(/, u, v)

_end_type(xs...) = float(promote_type(map(typeof, xs)...))
_infinity(::Type{T}, x) where {T} =
    convert(T, x > 0 ? Inf : x < 0 ? -Inf : NaN)
# Out of line, as the compiler could otherwise take this branch as well.
@noinline _finite_end(f::F, xs::Vararg{Real, N}) where {F, N} = f(xs...)

_lower(d::UnivariateMixture) = mapreduce(_lower, _min2, components(d))
_upper(d::UnivariateMixture) = mapreduce(_upper, _max2, components(d))

# The ends of the law inside, brought in to the bounds.
_lower(d::Truncated) = _brought_in(d, _lower(d.untruncated))
_upper(d::Truncated) = _brought_in(d, _upper(d.untruncated))
_lower(d::Distributions.Censored) = _brought_in(d, _lower(d.uncensored))
_upper(d::Distributions.Censored) = _brought_in(d, _upper(d.uncensored))
function _brought_in(d, x)
    y = d.lower === nothing ? x : _max2(d.lower, x)
    return d.upper === nothing ? y : _min2(d.upper, y)
end
