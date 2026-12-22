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

@testitem "A windowed sum is accurate for shapes below one and far tails" begin
    using Distributions

    # Log probabilities by composite quadrature on a grid that resolves the
    # diverging density, unchanged when the grid is doubled.
    window = Uniform(0.0, 1.0)
    Y = LogNormal(1.5, 0.5)
    lower = (0.05, 0.5, 1.5, 5.0)
    upper = (15.0, 40.0, 100.0)
    references = (
        (
            Weibull(0.5, 3.0), (-53.2006, -17.41661, -7.34861, -1.47594),
            (-1.68002, -3.37328, -5.60602),
        ),
        (
            Weibull(0.8, 3.0), (-55.2759, -18.61002, -8.08017, -1.65311),
            (-2.23616, -6.87621, -15.69399),
        ),
        (
            Gamma(0.3, 2.0), (-51.51996, -16.26462, -6.44717, -0.90328),
            (-4.24681, -11.70918, -21.89947),
        ),
        (
            Gamma(0.7, 2.0), (-54.20596, -17.81588, -7.42593, -1.22126),
            (-3.73131, -11.43443, -21.77875),
        ),
    )
    for (X, logcdfs, logccdfs) in references
        d = convolved(window, convolved(X, Y))
        for (x, ref) in zip(lower, logcdfs)
            @test logcdf(d, x) ≈ ref atol = 2.0e-4
        end
        for (x, ref) in zip(upper, logccdfs)
            @test logccdf(d, x) ≈ ref atol = 2.0e-4
        end
    end
end
