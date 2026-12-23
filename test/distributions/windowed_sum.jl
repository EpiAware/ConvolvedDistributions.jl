@testitem "A window plus two delays is accurate in every order" begin
    using Distributions

    # Log CDF and log survival by a tanh-sinh quadrature at 40 digits.
    u = Uniform(0.0, 1.0)
    Y = LogNormal(1.5, 0.5)
    references = (
        # Both densities diverge at zero.
        (
            u, Gamma(0.3, 2.0), Gamma(0.5, 2.0),
            (
                (2.0, -0.477270216, -0.9688343982),
                (15.0, -0.0004050850764, -7.811615983),
                (40.0, -1.253024423e-9, -20.49770567),
            ),
        ),
        (
            Uniform(2.0, 3.0), Gamma(0.3, 2.0), Gamma(0.5, 2.0),
            (
                (12.0, -0.005327014465, -5.237626662),
                (42.0, -1.253024423e-9, -20.49770567),
            ),
        ),
        (
            u, Weibull(0.6, 3.0), Gamma(0.5, 2.0),
            (
                (0.05, -8.22845399667, -0.000266984352149),
                (1.0, -2.14591181616, -0.124386298098),
                (15.0, -0.0909325016946, -2.4427595319),
                (40.0, -0.00993425919801, -4.61672898817),
                (100.0, -0.000297166277346, -8.1213672989),
            ),
        ),
        # One narrow delay, and one light tail.
        (
            u, Gamma(0.3, 2.0), LogNormal(1.0, 0.05),
            (
                (4.0, -0.2848227102803, -1.394921833098),
                (20.0, -1.6176046e-5, -11.0319871134),
            ),
        ),
        (
            u, Gamma(4.0, 1.5), Gamma(0.5, 2.0),
            (
                (2.0, -4.725436966926, -0.00890638289),
                (60.0, -4.29197174e-12, -26.17427487562),
            ),
        ),
        (
            u, LogNormal(0.5, 0.4), Y,
            (
                (1.2, -16.8222629278, -4.94520213e-8),
                (5.0, -1.71174201198, -0.199123111544),
                (100.0, -3.56536656e-10, -21.7545840606),
            ),
        ),
        (
            u, Weibull(0.5, 3.0), Y,
            (
                (0.05, -53.2006040606, 0.0), (0.5, -17.4166064033, 0.0),
                (1.5, -7.34861113933, -0.000643692577281),
                (15.0, -0.206250681299, -1.68001644641),
                (100.0, -0.00368245504046, -5.60601628117),
            ),
        ),
        (
            u, Weibull(0.8, 3.0), Y,
            (
                (0.5, -18.6100215261, 0.0),
                (5.0, -1.65311384307, -0.212516253415),
                (100.0, -1.52823027e-7, -15.6939853445),
            ),
        ),
        (
            u, Gamma(0.3, 2.0), Y,
            (
                (0.5, -16.2646174399, -8.6370695e-8),
                (5.0, -0.903283542688, -0.519592037158),
                (100.0, -3.08446354e-10, -21.8994731821),
            ),
        ),
        (
            u, Gamma(0.7, 2.0), Y,
            (
                (0.5, -17.8158829736, -1.8308819e-8),
                (5.0, -1.22125515856, -0.349358685591),
                (100.0, -3.48023571e-10, -21.7787509049),
            ),
        ),
    )
    for (window, X, Y, values) in references
        laws = (
            convolved(window, convolved(X, Y)),
            convolved(window, convolved(Y, X)),
            convolved(convolved(X, Y), window),
            convolved(convolved(Y, X), window),
            convolved(convolved(window, X), Y),
            convolved(window, X, Y), convolved(Y, X, window),
            convolved(X, window, Y),
        )
        for d in laws, (x, below, above) in values
            @test logcdf(d, x) ≈ below rtol = 1.0e-6 atol = 1.0e-6
            @test logccdf(d, x) ≈ above rtol = 1.0e-6 atol = 1.0e-6
        end
    end
end

@testitem "A window plus two delays matches a closed form" begin
    using Distributions
    using ConvolvedDistributions: _WindowedSum

    # Two delays whose sum has a name, kept apart by the numeric route.
    pairs = (
        (Gamma(0.7, 2.0), Gamma(1.8, 2.0), Gamma(2.5, 2.0)),
        (Normal(1.0, 1.0), Normal(-2.0, 2.0), Normal(-1.0, sqrt(5.0))),
        (Chisq(3), Gamma(1.0, 2.0), Gamma(2.5, 2.0)),
        (Exponential(2.0), Exponential(2.0), Gamma(2.0, 2.0)),
        # The first delay has an upper end.
        (Beta(1.0, 1.0), Normal(0.0, 2.0), nothing),
        (Beta(1.0, 1.0), Gamma(2.0, 1.0), nothing),
    )
    # From a window much wider than the delays to one much narrower.
    for (X, Y, total) in pairs, w in (50.0, 1.0, 1.0e-3, 1.0e-5)
        window = Uniform(0.5, 0.5 + w)
        d = convolved(X, Y, window; method = NumericSolver())
        @test d isa _WindowedSum
        # A `Beta(1, 1)` is a `Uniform`, and so can be the window instead.
        exact = total === nothing ?
            convolved(window, Y, Uniform(0.0, 1.0); method = NumericSolver()) :
            convolved(total, window)
        for z in (0.6, 1.5, 4.0, 12.0, 30.0, 45.0)
            for f in (cdf, ccdf, pdf)
                @test f(d, z) ≈ f(exact, z) rtol = 1.0e-7 atol = 1.0e-14
            end
        end
    end
end

@testitem "A very narrow window only shifts the two delays" begin
    using Distributions

    X, Y = Gamma(0.7, 2.0), LogNormal(0.5, 0.4)
    a, w = 0.5, 1.0e-9
    d = convolved(X, Y, Uniform(a, a + w))
    delays = convolved(X, Y)
    for z in (2.0, 5.0, 40.0), f in (cdf, ccdf, pdf)
        @test f(d, z) ≈ f(delays, z - a - w / 2) rtol = 1.0e-8
    end
end

@testitem "The density of a window plus two delays is its cdf's slope" begin
    using Distributions
    import ForwardDiff

    window = Uniform(0.0, 1.0)
    for (X, Y) in (
            (Weibull(0.5, 3.0), LogNormal(1.5, 0.5)),
            (Gamma(0.3, 2.0), Gamma(0.5, 1.0)),
            (Gamma(2.5, 1.0), LogNormal(1.0, 0.05)),
        )
        d = convolved(window, X, Y)
        for x in (0.5, 2.0, 5.0, 12.0, 30.0)
            slope = ForwardDiff.derivative(z -> cdf(d, z), x)
            @test pdf(d, x) ≈ slope rtol = 1.0e-6 atol = 1.0e-12
            @test logpdf(d, x) ≈ log(pdf(d, x)) atol = 1.0e-10
        end
        xs = [0.5, 2.0, 12.0]
        @test cdf(d, xs) == cdf.(d, xs)
        @test pdf(d, xs) == pdf.(d, xs)
    end
end

@testitem "A window plus two delays allocates little" begin
    using Distributions

    d = convolved(
        Uniform(0.0, 1.0), convolved(Gamma(2.0, 1.5), LogNormal(1.5, 0.5))
    )
    cdf(d, 8.0)
    @test (@allocated cdf(d, 8.0)) < 2_000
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

@testitem "A window plus a diverging density matches Fourier inversion" begin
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

@testitem "A window plus a delay with an upper end is accurate" begin
    using Distributions

    # CDF values by adaptive quadrature split at every kink.
    U, V = Uniform(5.0, 5.01), Uniform(0.0, 0.1)
    values = (
        (U, Beta(0.4, 0.6), Exponential(2.0), 5.502076539494504, 0.09552),
        (V, Exponential(2.0), Beta(0.5, 0.5), 0.50214, 1 - 0.93761),
        (V, Beta(1.0, 1.0), Beta(0.5, 0.5), 0.5164, 1 - 0.85702),
        (U, Beta(2.0, 3.0), Beta(0.4, 0.6), 5.51, 1 - 0.72475),
    )
    for (window, X, Y, x, below) in values
        for d in (
                convolved(window, convolved(X, Y)),
                convolved(window, convolved(Y, X)),
            )
            @test cdf(d, x) ≈ below atol = 1.0e-5
            @test ccdf(d, x) ≈ 1 - below atol = 1.0e-5
        end
    end

    # The two tails are separate integrals, and the density is the slope.
    truncated_delay = truncated(Gamma(0.3, 2.0); upper = 3.0)
    bounded = (Beta(0.4, 0.6), Uniform(0.0, 2.0), truncated_delay)
    for X in bounded, Y in (bounded..., LogNormal(1.0, 0.5)), w in (U, V)
        d = convolved(w, convolved(X, Y))
        swapped = convolved(w, convolved(Y, X))
        for x in range(minimum(w), minimum(w) + 5; length = 30)[2:end]
            @test cdf(d, x) + ccdf(d, x) ≈ 1 atol = 1.0e-7
            @test cdf(d, x) ≈ cdf(swapped, x) atol = 1.0e-7
            @test pdf(d, x) ≈ pdf(swapped, x) rtol = 1.0e-5 atol = 1.0e-10
        end
    end
end

@testitem "A window plus a delay with a huge mean is accurate in both tails" begin
    using Distributions

    # Survival is lost at any point where it is taken from an upper expectation
    # the size of the mean.
    window = Uniform(0.0, 1.0)
    pairs = (
        (LogNormal(1.5, 9.0), Gamma(2.0, 1.0)),
        (Weibull(0.05, 2.0), LogNormal(1.5, 0.5)),
        (Weibull(0.05, 2.0), Gamma(0.5, 2.0)),
        (LogNormal(1.5, 40.0), Gamma(2.0, 1.0)),
        (LogNormal(0.5, 3.0), InverseGamma(0.99, 2.0)),
        (LogLogistic(3.0, 0.5), Weibull(0.2, 1.0)),
    )
    for (X, Y) in pairs, x in (0.3, 1.0, 3.0, 20.0, 1.0e3, 1.0e6)
        d = convolved(window, X, Y)
        swapped = convolved(window, Y, X)
        @test cdf(d, x) + ccdf(d, x) ≈ 1 atol = 2.0e-6
        @test cdf(d, x) ≈ cdf(swapped, x) atol = 1.0e-6
        @test ccdf(d, x) ≈ ccdf(swapped, x) atol = 1.0e-6
        @test pdf(d, x) ≈ pdf(swapped, x) rtol = 1.0e-5 atol = 1.0e-12
    end
end
