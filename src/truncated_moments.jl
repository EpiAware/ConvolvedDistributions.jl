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
    whole = _over_values(one, d, 0)
    middle = _over_values(identity, d, 1) / whole
    return map(orders) do k
        k == 1 && return middle
        return _over_values(x -> _power(x - middle, k), d, k) / whole
    end
end
# Multiplied out, as a derivative of `^` can take the log of a negative number
# for its exponent.
function _power(x, k)
    square = x * x
    k == 2 && return square
    return k == 3 ? square * x : square * square
end

# The expectation of `g`, which grows as `x^k`.
function _over_values(g::G, d, k) where {G}
    low, high = _settled_end(d, k, -1), _settled_end(d, k, 1)
    lo, hi = _lower(d), _upper(d)
    T = promote_type(Float64, safe_partype(d), typeof(lo), typeof(hi))
    # Two infinite ends of an odd moment have no sum.
    isfinite(low) && isfinite(high) || return T(low + high)
    return T(_between_ends(g, d, low, high))
end
function _between_ends(
        g::G, d::Truncated{<:Any, Continuous}, low, high
    ) where {G}
    lo, hi = _lower(d), _upper(d)
    a = isfinite(primal(lo)) ? lo : oftype(lo, _fixed(low))
    b = isfinite(primal(hi)) ? hi : oftype(hi, _fixed(high))
    return _pair_integral(
        _Expected(g), _Sum(), _fine_rule, d, _Everywhere(), 0.0, a, b,
        _expectation_points(d, _NO_POINTS)
    )
end
function _between_ends(
        g::G, d::Truncated{<:Any, Discrete}, low, high
    ) where {G}
    return sum(x -> g(x) * pdf_ad_safe(d, x), _values(d.untruncated, low, high))
end
_values(d, low, high) = ceil(Int, low):floor(Int, high)
_values(d::DiscreteNonParametric, low, high) =
    filter(x -> low <= primal(x) <= high, support(d))
_values(d::Truncated, low, high) = _values(d.untruncated, low, high)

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
    counts = support_kind(typeof(d)) === Discrete
    most = before = now = -Inf
    for i in 0:_MOST_DOUBLINGS
        u = step * 2.0^i
        x = middle + side * u
        counts && (x = round(x))
        before = now
        now = (k + 1) * log(u) + Float64(logpdf(law, x))
        most = max(most, now)
        now < most + _LOG_SETTLED && return x
    end
    now > before - 1.0e-3 && return side^k * Inf
    return NaN
end
const _LOG_SETTLED = log(1.0e-15)
const _MOST_DOUBLINGS = 200
