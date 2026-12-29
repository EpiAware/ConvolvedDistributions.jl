module ConvolvedDistributionsSurvivalDistributionsExt

# What the closed forms of ConvolvedDistributions need to know about the laws of
# SurvivalDistributions.

using ConvolvedDistributions: ConvolvedDistributions as CD
using Distributions: Distributions, Gamma, scale, shape
using EpiAwareADTools: ccdf_ad_safe, cdf_ad_safe, primal_distribution
using SpecialFunctions: loggamma
using SurvivalDistributions: SurvivalDistributions as SD

# The same family by other parameters.
CD.has_native_law(d::SD.LogLogistic) = d.X.θ > 0
CD.native_law(d::SD.LogLogistic) =
    Distributions.LogLogistic(exp(d.X.μ), inv(d.X.θ))

# A `GeneralizedGamma` is `Y^(1 / γ)` for a `Gamma` `Y` with shape `k`. Its
# partial mean is its mean times the CDF of the `Gamma` with shape `k + 1 / γ`,
# as in the primarycensored R package.
_moment(d, n) =
    d.sigma^n * exp(loggamma(shape(d.G) + n / d.gamma) - loggamma(shape(d.G)))
function _partial_mean(tail::F, d) where {F}
    m = _moment(d, 1)
    moved = Gamma(shape(d.G) + inv(d.gamma), scale(d.G); check_args = false)
    return t -> m * tail(moved, max(t, zero(t))^d.gamma)
end
CD.partial_expectation(d::SD.GeneralizedGamma) = _partial_mean(cdf_ad_safe, d)
CD.upper_partial_expectation(d::SD.GeneralizedGamma) =
    _partial_mean(ccdf_ad_safe, d)

# As for a `Gamma`: below the standard deviation for a skewed law.
function CD.density_scale(d::SD.GeneralizedGamma)
    p = primal_distribution(d)
    m = _moment(p, 1)
    s = sqrt(max(_moment(p, 2) - m^2, 0.0))
    return Float64(s * m / (s + m))
end

end
