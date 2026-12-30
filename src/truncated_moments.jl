# The cumulants of a truncated law, for a sum with a truncated part.
#
# The moments are taken about the mean, by one integral or sum over the law
# between its bounds. Formulas in terms of the untruncated law subtract nearly
# equal numbers where the bounds are close or far out in a tail.

@doc raw"""
    cumulants(d::Truncated)

The first four cumulants of a truncated law, such as a right-truncated delay.

They come from an integral over the density between the bounds, or a sum over
the values of a count, so a law truncated on both sides is no harder than one
truncated on one. An open end is the harder case. There the integral runs until
what is left does not count, which is far out where the tail is heavy. A moment
that is infinite gives `Inf` or `-Inf`, and one that the tail does not settle
gives `NaN`.

A truncated random sum of delays gives an `ArgumentError`. Average draws from it
with `rand` instead.

A truncated sum, difference, product or ratio of counts that are not all whole
numbers gives one too. Where the values are on a grid, such as halves, add them
in whole steps, scale the sum by the step and truncate that.

# Arguments
- `d`: a law from `truncated`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: cumulants

seen = truncated(Gamma(2.0, 1.0); upper = 5.0)
round.(cumulants(seen); digits = 4)

# output

(1.8245, 1.267, 0.9862, -0.3708)
```
"""
function cumulants(d::Truncated)
    mean, second, third, fourth = _truncated_moments(d, [1, 2, 3, 4])
    return mean, second, third, fourth - 3 * second^2
end
_moment(::typeof(mean), d::Truncated) = only(_truncated_moments(d, [1]))
_moment(::typeof(var), d::Truncated) = only(_truncated_moments(d, [2]))

mean(d::Truncated{<:_Combination}) = _moment(mean, d)
var(d::Truncated{<:_Combination}) = _moment(var, d)

# The mean for an order of one, and the central moment of a higher order. They
# are divided by the mass found the same way, as the one that `truncated` finds
# by subtraction has no digits far out in a tail.
function _truncated_moments(d, orders)
    _has_masses(d.untruncated) && _no_moment(mean, d)
    return _replayed(_moments_of_orders, d, orders)
end
function _moments_of_orders(d, orders)
    # The parts of a mixture can be of types that are not known.
    T = _moment_float(d)
    over(g::G, k) where {G} = convert(T, _over_values(g, d, k))::T
    whole = over(one, 0)
    middle = over(identity, 1) / whole
    return map(orders) do k
        k == 1 && return middle
        return over(x -> _power(x - middle, k), k) / whole
    end
end
# Multiplied out, as a derivative of `^` can take the log of a negative number
# for its exponent.
function _power(x, k)
    square = x * x
    k == 2 && return square
    return k == 3 ? square * x : square * square
end

# The expectation of `g`, which grows as `x^k`. A mixture is taken a part at a
# time, as its quantiles do not show a part that is far from the rest.
function _over_values(g::G, d, k) where {G}
    parts = _moment_parts(d)
    _is_whole(parts) && return _over_part(g, d, k)
    total = zero(_moment_float(d))
    for (w, part) in _unpaired(parts)
        total += w * _over_values(g, part, k)
    end
    return total
end
const _Pair = Union{Convolved, Difference, Product, Ratio}
_moment_parts(d) = mixture_parts(d)
_moment_parts(d::Truncated{<:_Pair}) =
    _truncated_parts(d, _moment_parts(d.untruncated))
# A sum with a mixture in it is a mixture of sums.
_moment_parts(d::_Pair) = _split(d, (), _parts(d))
_split(d, before, ::Tuple{}) = ((1, d),)
function _split(d, before, laws)
    law, after = first(laws), Base.tail(laws)
    parts = _moment_parts(law)
    _is_whole(parts) && return _split(d, (before..., law), after)
    return map_parts(c -> _with_parts(d, (before..., c, after...)), parts)
end
_with_parts(d::Convolved, laws) = Convolved(laws, d.method)
_with_parts(d::Difference, (x, y)) = Difference(x, y; method = d.method)
_with_parts(d::Product, (x, y)) = Product(x, y; method = d.method)
_with_parts(d::Ratio, (x, y)) = Ratio(x, y; method = d.method)

_moment_float(d) = float(
    promote_type(safe_partype(d), typeof(_lower(d)), typeof(_upper(d)))
)
function _over_part(g::G, d, k) where {G}
    _is_listed(d.untruncated) || _no_moment(mean, d)
    low, high = _settled_end(d, k, -1), _settled_end(d, k, 1)
    T = _moment_float(d)
    # Two infinite ends of an odd moment have no sum.
    isfinite(low) && isfinite(high) || return T(low + high)
    return T(_between_ends(g, d, low, high))
end
# The values of a shifted or scaled count are those of the count, moved.
const _MovedCount = Distributions.AffineDistribution{<:Real, Discrete}
function _over_part(g::G, d::Truncated{<:_MovedCount}, k) where {G}
    law = d.untruncated
    ends = (_primal_or(d.lower, -Inf), _primal_or(d.upper, Inf))
    lower, upper =
        minmax(map(x -> (x - primal(law.μ)) / primal(law.σ), ends)...)
    counts = truncated_ad_safe(law.ρ, lower, upper)
    return _over_part(x -> g(law.μ + law.σ * x), counts, k)
end
_primal_or(::Nothing, x) = x
_primal_or(x, _) = Float64(primal(x))

function _between_ends(
        g::G, d::Truncated{<:Any, Continuous}, low, high
    ) where {G}
    lo, hi = _lower(d), _upper(d)
    a = isfinite(primal(lo)) ? lo : oftype(lo, _fixed(low))
    b = isfinite(primal(hi)) ? hi : oftype(hi, _fixed(high))
    return _expectation(g, d, _NO_POINTS, a, b)
end
function _between_ends(
        g::G, d::Truncated{<:Any, Discrete}, low, high
    ) where {G}
    return sum(x -> g(x) * pdf_ad_safe(d, x), _values(d.untruncated, low, high))
end
_values(d, low, high) = ceil(Int, low):floor(Int, high)
_values(d::Union{DiscreteNonParametric, Dirac}, low, high) =
    filter(x -> low <= primal(x) <= high, support(d))
_values(d::Truncated, low, high) = _values(d.untruncated, low, high)

# Whether `d` has a density to integrate, or values that `_values` gives. A sum
# of counts with a part off the whole numbers has neither.
_is_listed(d) = !_is_discrete_leaf(d) || support_kind(typeof(d)) === Discrete
_is_listed(::Union{DiscreteNonParametric, Dirac, _MovedCount}) = true
_is_listed(d::Truncated) = _is_listed(d.untruncated)
_is_listed(d::_Pair) = support_kind(typeof(d)) === Discrete ||
    !all(_is_discrete_leaf, _parts(d))
# A random sum of delays has a mass at zero, by which the panels are too wide.
_is_listed(d::Compound) = support_kind(typeof(d)) === Discrete

# The lower end of the support for `side` of `-1` and the upper for `1`, or
# where an infinite one can be cut. That is where `x^(k + 1)` times the density
# has fallen this far from its largest value, as the distance from the median
# doubles. Where it grows without end so does the moment. The density is used as
# the CDF of a heavy tail rounds to one far too soon.
@noinline function _settled_end(d, k, side)
    law = _primal_law(d)
    to = Float64(side > 0 ? _upper(law) : _lower(law))
    isfinite(to) && return to
    middle = Float64(_window_quantile(law, 0.5))
    step = Float64(_window_quantile(law, 0.75)) -
        Float64(_window_quantile(law, 0.25))
    step > 0 || (step = max(abs(middle), 1.0))
    # The density can be nearly zero before here, between two peaks.
    far = Float64(
        _window_quantile(law, side > 0 ? 1 - _CONVOLVED_TAIL : _CONVOLVED_TAIL)
    )
    counts = support_kind(typeof(d)) === Discrete
    most = before = now = -Inf
    for i in 0:_MOST_DOUBLINGS
        u = step * 2.0^i
        x = middle + side * u
        counts && (x = round(x))
        before = now
        now = (k + 1) * log(u) + Float64(logpdf(law, x))
        most = max(most, now)
        now < most + _LOG_SETTLED && !(side * x < side * far) && return x
    end
    now > before - 1.0e-3 && return side^k * Inf
    return NaN
end
const _LOG_SETTLED = log(1.0e-15)
const _MOST_DOUBLINGS = 200
