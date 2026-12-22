@testitem "numeric quantiles of continuous folds need no solver package" begin
    using Distributions

    laws = (
        convolved(Gamma(4.0, 1.5), LogNormal(0.5, 0.4)),
        convolved(
            Gamma(4.0, 1.5), difference(Normal(2.0, 1.0), Normal(2.0, 1.0))
        ),
        convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4), Gamma(3.0, 0.7)),
        difference(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
        product(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
        ratio(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
    )
    for d in laws, p in (0.01, 0.1, 0.5, 0.9, 0.99)
        @test cdf(d, quantile(d, p)) ≈ p atol = 1.0e-10
    end
end

@testitem "numeric compound quantile answers the atom first" begin
    using Distributions

    d = compound(Poisson(1.5), Gamma(2.0, 1.0))
    atom = pdf(d.count, 0)
    @test quantile(d, 0.5 * atom) == 0
    p = atom + 0.3
    @test cdf(d, quantile(d, p)) ≈ p atol = 1.0e-10
end

@testitem "numeric quantile support ends and bad probabilities" begin
    using Distributions

    d = convolved(Gamma(4.0, 1.5), LogNormal(0.5, 0.4))
    @test quantile(d, 0.0) == 0.0
    @test quantile(d, 1.0) == Inf
    @test_throws ArgumentError quantile(d, -0.1)
    @test_throws ArgumentError quantile(d, 1.1)
    @test_throws ArgumentError quantile(d, NaN)
end

@testitem "numeric quantile is a constant to automatic differentiation" begin
    using Distributions
    using ForwardDiff

    # The quantile is found on primal values, so a derivative through it is
    # zero rather than the implicit-function derivative.
    f(μ) = quantile(convolved(Gamma(4.0, 1.5), LogNormal(μ, 0.4)), 0.5)
    d = convolved(Gamma(4.0, 1.5), LogNormal(0.5, 0.4))
    @test f(0.5) ≈ quantile(d, 0.5)
    @test ForwardDiff.derivative(f, 0.5) == 0
end

@testitem "cdf_bracket_quantile next to an end with an infinite density" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    for a in (0.1, 0.2, 0.7), p in (1.0e-8, 1.0e-4, 0.1, 0.9)
        @test cdf_bracket_quantile(Gamma(a, 5.0), p) ≈
            quantile(Gamma(a, 5.0), p) rtol = 1.0e-8
        @test cdf_bracket_quantile(Beta(a, 2.0), p) ≈
            quantile(Beta(a, 2.0), p) rtol = 1.0e-8
    end
end
