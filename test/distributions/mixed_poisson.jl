@testitem "mixed Poisson with a Gamma rate is a negative binomial" begin
    using Distributions

    d = mixed(Poisson, Gamma(2.5, 0.8))
    ref = NegativeBinomial(2.5, 1 / (1 + 0.8))
    for k in 0:12
        @test pdf(d, k) ≈ pdf(ref, k) atol = 1.0e-11
        @test logpdf(d, k) ≈ logpdf(ref, k) atol = 1.0e-9
        @test cdf(d, k) ≈ cdf(ref, k) atol = 1.0e-10
    end
    @test mean(d) ≈ mean(ref)
    @test var(d) ≈ var(ref)
    for s in (-0.5, 0.0, 0.3, 1.0)
        @test ConvolvedDistributions.pgf(d, s) ≈
            ConvolvedDistributions.pgf(ref, s) atol = 1.0e-12
    end
end

@testitem "mixed Poisson with a LogNormal and a Weibull rate" begin
    using Distributions, Random, Statistics

    for rate in (LogNormal(0.5, 1.0), Weibull(1.5, 2.0))
        d = mixed(Poisson, rate)
        # A proper mass function.
        masses = [pdf(d, k) for k in 0:400]
        @test sum(masses) ≈ 1.0 atol = 1.0e-6
        @test all(>=(0), masses)
        @test pdf(d, -1) == 0.0
        @test pdf(d, 1.5) == 0.0
        @test !insupport(d, 1.5)
        @test cdf(d, 5) ≈ sum(masses[1:6]) atol = 1.0e-14
        @test cdf(d, -1) == 0.0

        # Moments from the rate's.
        @test mean(d) ≈ mean(rate)
        @test var(d) ≈ mean(rate) + var(rate)
        @test sum(k * masses[k + 1] for k in 0:400) ≈ mean(d) atol = 1.0e-4

        # pgf by series, where the rate's mgf is finite.
        s = 0.4
        @test ConvolvedDistributions.pgf(d, s) ≈
            sum(masses[k + 1] * s^k for k in 0:400) atol = 1.0e-6

        # Sampling draws the rate, then the count.
        rng = Xoshiro(1)
        xs = [rand(rng, d) for _ in 1:200_000]
        @test mean(xs) ≈ mean(d) atol = 0.05 * (1 + mean(d))
    end
end

@testitem "mixed Poisson rejects a rate with negative support" begin
    using Distributions

    @test_throws ArgumentError mixed(Poisson, Normal(1.0, 0.5))
end

@testitem "mixed Poisson gradient matches finite differences" begin
    using Distributions
    using ForwardDiff

    f(μ) = logpdf(mixed(Poisson, LogNormal(μ, 0.6)), 3)
    h = 1.0e-5
    @test ForwardDiff.derivative(f, 0.5) ≈
        (f(0.5 + h) - f(0.5 - h)) / (2h) atol = 1.0e-8
end

@testitem "mixed names the family, the mixing law and the support" begin
    using Distributions

    d = mixed(Poisson, Gamma(2.0, 1.0))
    @test d isa ConvolvedDistributions.Mixed{Type{Poisson}, <:Gamma, Discrete}
    @test params(d) == (Gamma(2.0, 1.0),)
end
