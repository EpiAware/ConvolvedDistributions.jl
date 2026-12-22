@testitem "A window plus two delays is accurate far into its upper tail" begin
    using Distributions

    # Log survival from an adaptive tanh-sinh quadrature at 25 digits, which
    # agrees with the closed form where the two `Gamma` laws share a scale.
    u = Uniform(0.0, 1.0)
    references = (
        (
            Uniform(2.0, 3.0), Gamma(0.3, 2.0), Gamma(0.5, 2.0),
            (
                12.0 => -5.237626662, 17.0 => -7.811615983,
                30.0 => -14.42911164, 42.0 => -20.49770567,
            ),
        ),
        (
            u, Gamma(0.3, 2.0), Gamma(0.5, 2.0),
            (2.0 => -0.9688343982, 15.0 => -7.811615983, 40.0 => -20.49770567),
        ),
        (
            u, Gamma(4.0, 1.5), Gamma(0.5, 2.0),
            (2.0 => -0.00890638289, 15.0 => -3.532284393, 40.0 => -15.81501553),
        ),
        (
            u, Gamma(0.3, 2.0), LogNormal(1.0, 0.05),
            (4.0 => -1.394921833, 8.0 => -4.279927307, 20.0 => -11.03198711),
        ),
    )
    for (window, X, Y, values) in references
        # The order of the delays does not matter.
        laws = (
            convolved(window, convolved(X, Y)),
            convolved(window, convolved(Y, X)),
            convolved(window, X, Y),
            convolved(Y, X, window),
        )
        for d in laws, (x, value) in values
            @test logccdf(d, x) ≈ value atol = 2.0e-4
            @test logcdf(d, x) ≈ log1p(-exp(value)) rtol = 2.0e-4
        end
    end
end

@testitem "A uniform window plus two delays matches the averaged cdf" begin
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
        @test cdf(nested, 3.0) ≈ cdf(convolved(window, X, Y), 3.0)
        swapped = convolved(Y, X, window)
        @test cdf(nested, 3.0) ≈ cdf(swapped, 3.0) atol = 1.0e-7
        xs = [1.0, 3.0, 8.0]
        @test cdf(nested, xs) ≈ cdf.(nested, xs) rtol = 1.0e-10
    end
end

@testitem "A window plus a diverging Gamma density matches Fourier inversion" begin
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
