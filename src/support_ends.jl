# The ends of the support of a law, on live values.
#
# The infinite end of a law scaled by `σ` is `σ * Inf`, whose slope in `σ` is
# infinite. A reverse pass multiplies it by zero, which gives `NaN`. An infinite
# end does not move, so it is given with no derivative.

_lower(d) = minimum(d)
_upper(d) = maximum(d)
_lower(d::Distributions.AffineDistribution) = _live_if_finite(minimum, d)
_upper(d::Distributions.AffineDistribution) = _live_if_finite(maximum, d)
function _live_if_finite(side::F, d) where {F}
    fixed = _fixed_end(side, d)
    return isinf(fixed) ? fixed : side(d)
end
# Marked as having no derivative.
@noinline _fixed_end(side::F, d) where {F} = side(d)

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
