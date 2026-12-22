# The inner sums of a long sum are stored as series.

@testsnippet StoredSum begin
    using Distributions
    const CD = ConvolvedDistributions

    numeric(x...) = convolved(x...; method = NumericSolver())
    # Equal scales, so the sum has a closed form. Shapes below one make a
    # density that diverges at zero.
    shapes = (2.0, 0.5, 1.5, 0.7, 1.0)
end

@testitem "A stored sum agrees with the sum" setup = [StoredSum] begin
    laws = (
        numeric(Gamma(2.0, 1.0), Gamma(0.5, 1.0)),
        numeric(LogNormal(1.6, 0.1), Weibull(0.7, 2.0)),
        numeric(LogNormal(0.5, 1.5), Weibull(3.0, 5.0)),
        numeric(1.0 + Gamma(1.5, 2.0), InverseGamma(3.0, 8.0)),
        numeric(Uniform(0.0, 1.0), Gamma(0.5, 2.0)),
    )
    for law in laws
        stored = CD._StoredSum(law, 50.0)
        @test stored.count > 0
        for u in exp.(range(-25.0, log(50.0); length = 60))
            t = minimum(law) + u
            for f in (pdf, cdf, ccdf)
                @test f(stored, t) ≈ f(law, t) rtol = 1.0e-8 atol = 1.0e-250
            end
            @test logpdf(stored, t) ≈ logpdf(law, t) rtol = 1.0e-8
        end
        # Beyond the panels it asks the sum itself.
        t = minimum(law) + 60.0
        @test ccdf(stored, t) == ccdf(law, t)
        @test cdf(stored, minimum(law) - 1.0) == 0
    end
end

@testitem "Sums of five delays against a closed form" setup = [StoredSum] begin
    exact = Gamma(sum(shapes), 1.0)
    points = [0.01, 0.3, 2.0, 5.7, 12.0, 30.0, 60.0]
    for shift in 0:4
        order = circshift(collect(shapes), shift)
        d = numeric(map(a -> Gamma(a, 1.0), order)...)
        for x in points
            @test pdf(d, x) ≈ pdf(exact, x) rtol = 1.0e-10
            @test cdf(d, x) ≈ cdf(exact, x) rtol = 1.0e-10
            @test ccdf(d, x) ≈ ccdf(exact, x) rtol = 1.0e-10
        end
        @test pdf(d, points) ≈ pdf.(exact, points) rtol = 1.0e-10
        @test cdf(d, points) ≈ cdf.(exact, points) rtol = 1.0e-10
    end
end

@testitem "Batches of three to eight delays" setup = [StoredSum] begin
    irregular = exp.(range(-3.0, 3.5; length = 40))
    for n in (3, 4, 6, 8), xs in (collect(1.0:30.0), irregular)
        d = numeric(ntuple(i -> Gamma(0.3 * i, 1.0), n)...)
        exact = Gamma(0.3 * n * (n + 1) / 2, 1.0)
        @test all(isapprox.(pdf(d, xs), pdf.(exact, xs); rtol = 1.0e-9))
        @test all(isapprox.(cdf(d, xs), cdf.(exact, xs); rtol = 1.0e-9))
    end
end

@testitem "Long sums with a window or an infinite lower end" setup = [
    StoredSum,
] begin
    # A `Uniform` has a finite upper end, and a `Normal` no lower one, where the
    # sum is not stored.
    delays = (Gamma(2.0, 1.0), Gamma(0.7, 1.0), Gamma(1.5, 1.0))
    total = Gamma(4.2, 1.0)
    window = numeric(Uniform(0.0, 1.0), delays..., Exponential(1.0))
    long = Gamma(5.2, 1.0)
    # The CDF of the window sum is a difference of partial expectations.
    partial(x) = x * cdf(long, x) - 5.2 * cdf(Gamma(6.2, 1.0), x)
    for x in (0.5, 3.0, 8.0, 20.0)
        exact = partial(x) - (x > 1 ? partial(x - 1) : 0.0)
        @test cdf(window, x) ≈ exact rtol = 1.0e-8
    end
    normals = numeric(ntuple(i -> Normal(i, 0.5 * i), 5)...)
    exact = Normal(15.0, 0.5 * sqrt(55.0))
    for x in (2.0, 15.0, 25.0)
        @test cdf(normals, x) ≈ cdf(exact, x) rtol = 1.0e-8
        @test pdf(normals, x) ≈ pdf(exact, x) rtol = 1.0e-8
    end
end

@testitem "The default route of a long sum in its tails" setup = [
    StoredSum,
] begin
    delays = (
        LogNormal(1.0, 0.5), Gamma(2.0, 1.0), Weibull(1.5, 3.0),
        LogNormal(0.5, 0.4), Gamma(1.5, 2.0),
    )
    d = convolved(delays...)
    days = collect(1.0:60.0)
    alone = numeric(delays...)
    @test cdf(d, days) ≈ map(x -> cdf(d, x), days) rtol = 1.0e-6
    # Day one is in the lower tail, where Fourier inversion has no digits.
    @test cdf(d, days)[1] ≈ cdf(alone, 1.0) rtol = 1.0e-9
    @test pdf(d, days)[1] ≈ pdf(alone, 1.0) rtol = 1.0e-9
    @test @inferred(cdf(alone, 3.0)) isa Float64
    @test @inferred(cdf(alone, days)) isa Vector{Float64}
end

@testitem "Gradients of a long sum" setup = [StoredSum] begin
    using ForwardDiff
    slope(f, a; h = 1.0e-3) = (
        8 * (f(a + h) - f(a - h)) - (f(a + 2 * h) - f(a - 2 * h))
    ) / (12 * h)
    rest = map(a -> Gamma(a, 1.0), shapes[2:5])
    others = sum(shapes[2:5])
    for x in (0.5, 4.0, 20.0), f in (logpdf, logcdf, logccdf)
        # A shape next to a whole number has a harder derivative.
        long(a) = f(numeric(Gamma(a, 1.0), rest...), x)
        exact(a) = f(Gamma(a + others, 1.0), x)
        @test ForwardDiff.derivative(long, 1.6) ≈
            slope(exact, 1.6) rtol = 1.0e-8
        point(t) = f(numeric(Gamma(1.6, 1.0), rest...), t)
        @test ForwardDiff.derivative(point, x) ≈
            slope(t -> f(Gamma(1.6 + others, 1.0), t), x) rtol = 1.0e-8
    end
end

@testitem "Sums of five delays with no closed form" setup = [StoredSum] begin
    # Survival by repeated trapezoid convolution of the five densities, which
    # are flat at zero, on a grid of 0.04 up to 1600.
    delays = [
        LogNormal(1.0, 0.5), Gamma(6.0, 0.5), Weibull(6.0, 3.0),
        LogNormal(0.5, 0.4), LogNormal(0.8, 0.6),
    ]
    reference = (
        (60.0, 1.3798789787e-7), (80.0, 5.3338939164e-9),
        (120.0, 4.4032462572e-11), (160.0, 1.2098087233e-12),
    )
    for order in ([1, 2, 3, 4, 5], [5, 4, 3, 2, 1], [3, 5, 1, 4, 2])
        for d in (numeric(delays[order]...), convolved(delays[order]...))
            for (x, p) in reference
                @test ccdf(d, x) ≈ p rtol = 1.0e-9
            end
        end
    end
end
