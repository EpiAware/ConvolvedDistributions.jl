# The ends of the support of a law, on live values.
#
# The infinite end of a law scaled by `σ` is `σ * Inf`, whose slope in `σ` is
# infinite. A reverse pass multiplies it by zero, which gives `NaN`. An infinite
# end does not move, so it is found from plain numbers and has no derivative.

_lower(d) = minimum(d)
_upper(d) = maximum(d)
_lower(d::Distributions.AffineDistribution) =
    _moved_end(d, primal(d.σ) > 0 ? _lower(d.ρ) : _upper(d.ρ))
_upper(d::Distributions.AffineDistribution) =
    _moved_end(d, primal(d.σ) > 0 ? _upper(d.ρ) : _lower(d.ρ))
function _moved_end(d, x)
    isinf(primal(x)) || return d.μ + d.σ * x
    T = float(promote_type(typeof(d.μ), typeof(d.σ), typeof(x)))
    return convert(T, primal(d.σ) * primal(x))
end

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
