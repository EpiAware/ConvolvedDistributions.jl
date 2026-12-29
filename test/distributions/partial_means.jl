@testitem "a law with a partial mean has a closed form beside a window" begin
    using ConvolvedDistributions: ConvolvedDistributions as CD, GaussLegendre,
        evaluation_path, logmass, mass, partial_expectation,
        upper_partial_expectation
    using Distributions

    # A user's own law, first with no partial mean.
    struct Waiting <: ContinuousUnivariateDistribution
        law::Weibull{Float64}
    end
    for f in (:cdf, :ccdf, :pdf, :logpdf, :quantile)
        @eval Distributions.$f(d::Waiting, x::Real) = $f(d.law, x)
    end
    Distributions.minimum(::Waiting) = 0.0
    Distributions.maximum(::Waiting) = Inf
    Distributions.params(d::Waiting) = params(d.law)
    Distributions.partype(::Waiting) = Float64

    law = Weibull(1.5, 3.0)
    window = Uniform(0.0, 1.0)
    expected = convolved(law, window)
    d = convolved(Waiting(law), window)
    @test partial_expectation(Waiting(law)) === nothing
    @test evaluation_path(d) === :numeric
    @test cdf(d, 2.4) ≈ cdf(expected, 2.4) rtol = 1.0e-7

    CD.partial_expectation(d::Waiting) = partial_expectation(d.law)
    CD.upper_partial_expectation(d::Waiting) = upper_partial_expectation(d.law)
    @test evaluation_path(d) === :analytic
    @test convolved(Waiting(law), window; strict = true) isa CD.Convolved
    for x in (0.4, 2.4, 9.0), f in (cdf, ccdf, logcdf, logccdf)
        @test f(d, x) ≈ f(expected, x) rtol = 1.0e-10
        @test f(convolved(window, Waiting(law)), x) == f(d, x)
    end
    @test cdf(d, [0.4, 2.4]) == [cdf(d, 0.4), cdf(d, 2.4)]
    @test mass(d, 2.0, 3.0) ≈ mass(expected, 2.0, 3.0) rtol = 1.0e-10
    @test logmass(d, 2.0, 3.0) ≈ logmass(expected, 2.0, 3.0) rtol = 1.0e-10
end

@testitem "a law with a known scale beside a uniform window" begin
    using ConvolvedDistributions: ConvolvedDistributions as CD
    using Distributions

    struct Scaled <: ContinuousUnivariateDistribution
        law::LogNormal{Float64}
    end
    for f in (:cdf, :ccdf, :pdf, :logpdf)
        @eval Distributions.$f(d::Scaled, x::Real) = $f(d.law, x)
    end
    Distributions.minimum(::Scaled) = 0.0
    Distributions.maximum(::Scaled) = Inf
    Distributions.params(d::Scaled) = params(d.law)
    Distributions.partype(::Scaled) = Float64
    # With no `quantile`, the mesh could not be laid out.
    CD.density_scale(d::Scaled) = CD.density_scale(d.law)

    for law in (LogNormal(1.5, 0.8), LogNormal(0.2, 0.1)), w in (1.0, 7.0)
        window = Uniform(0.5, 0.5 + w)
        d = CD.Convolved((Scaled(law), window), AnalyticalSolver())
        for x in (0.9, 1.6, 4.0, 12.0), f in (cdf, ccdf)
            @test f(d, x) ≈ f(convolved(law, window), x) rtol = 1.0e-8 atol =
                1.0e-14
        end
    end
end

@testitem "the laws of SurvivalDistributions beside a window" begin
    using ConvolvedDistributions: ConvolvedDistributions as CD, GaussLegendre,
        evaluation_path, logmass, mass
    using Distributions
    using SurvivalDistributions: SurvivalDistributions as SD

    chosen = NumericSolver(GaussLegendre(n = 200))
    laws = (
        SD.GeneralizedGamma(3.0, 2.6, 1.3), SD.GeneralizedGamma(2.0, 0.6, 0.8),
        SD.GeneralizedGamma(5.0, 4.0, 3.0), SD.LogLogistic(1.0, 0.4),
    )
    for law in laws, window in (Uniform(0.0, 1.0), Uniform(0.5, 7.5))
        d = convolved(law, window)
        expected = CD.Convolved((law, window), chosen)
        @test evaluation_path(d) === :analytic
        for x in (0.8, 2.4, 6.0, 14.0), f in (cdf, ccdf)
            @test f(d, x) ≈ f(expected, x) rtol = 1.0e-7 atol = 1.0e-13
        end
        @test mass(d, 2.0, 3.0) ≈ cdf(d, 3.0) - cdf(d, 2.0) rtol = 1.0e-9
    end
    # A `Gamma` is the case of `gamma = 1`.
    same = convolved(Gamma(2.6, 3.0), Uniform(0.0, 1.0))
    d = convolved(SD.GeneralizedGamma(3.0, 2.6, 1.0), Uniform(0.0, 1.0))
    for x in (0.5, 4.0, 30.0), f in (cdf, ccdf, logcdf, logccdf)
        @test f(d, x) ≈ f(same, x) rtol = 1.0e-10
    end
    # Beside a tilted window the scale is enough.
    tilted = ExponentiallyTilted(0.0, 1.0, 0.7)
    d = convolved(SD.GeneralizedGamma(3.0, 2.6, 1.0), tilted)
    @test cdf(d, 4.0) ≈ cdf(convolved(Gamma(2.6, 3.0), tilted), 4.0) rtol =
        1.0e-9
end
