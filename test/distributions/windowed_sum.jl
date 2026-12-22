@testitem "A uniform window plus two delays uses the closed window form" begin
    using Distributions
    using ConvolvedDistributions: GaussLegendre, gl_integrate

    window = Uniform(0.0, 1.0)
    rule = NumericSolver(GaussLegendre(; n = 192))
    pairs = (
        (Gamma(2.0, 1.5), LogNormal(1.5, 0.5)),
        (LogNormal(0.5, 0.4), LogNormal(1.5, 0.5)),
        (Exponential(1.0), Weibull(2.0, 3.0)),
        (Weibull(2.0, 3.0), Gamma(3.0, 1.0)),
    )
    for (X, Y) in pairs
        nested = convolved(window, convolved(X, Y))
        # The reference averages the two-delay cdf over the window.
        total = convolved(X, Y; method = rule)
        for x in (0.3, 1.5, 3.0, 8.0, 15.0)
            lo = max(0.0, x - 1.0)
            ref = gl_integrate(z -> cdf(total, z), lo, x)
            @test cdf(nested, x) ≈ ref atol = 1.0e-6
        end
        # The grouping of the sum does not change the answer.
        @test cdf(nested, 3.0) == cdf(convolved(window, X, Y), 3.0)
        @test cdf(nested, 3.0) ≈ cdf(convolved(Y, X, window), 3.0) atol = 1.0e-7
        xs = [1.0, 3.0, 8.0]
        @test cdf(nested, xs) ≈ cdf.(nested, xs) rtol = 1.0e-10
    end
end

@testitem "A diverging Gamma density goes in the closed window form" begin
    using Distributions

    d = convolved(Uniform(0.0, 1.0), LogNormal(1.5, 0.5), Gamma(0.5, 2.0))
    fourier = convolved(
        Uniform(0.0, 1.0), LogNormal(1.5, 0.5), Gamma(0.5, 2.0);
        method = FourierSolver(; n = 4096)
    )
    for x in (3.0, 8.0, 15.0)
        @test cdf(d, x) ≈ cdf(fourier, x) atol = 1.0e-6
    end
end

@testitem "A uniform window plus two delays allocates little" begin
    using Distributions

    d = convolved(
        Uniform(0.0, 1.0), convolved(Gamma(2.0, 1.5), LogNormal(1.5, 0.5))
    )
    cdf(d, 8.0)
    @test (@allocated cdf(d, 8.0)) < 10_000
end
