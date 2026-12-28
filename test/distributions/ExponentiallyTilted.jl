@testitem "ExponentiallyTilted checks and reports its parameters" begin
    using Distributions
    using EpiAwareADTools: map_params

    d = ExponentiallyTilted(-2.0, 3.0, 1.2)
    @test params(d) == (d.a, d.b, d.r) == (-2.0, 3.0, 1.2)
    @test extrema(d) == (-2.0, 3.0)
    for (x, inside) in (-2.1 => false, -2.0 => true, 3.0 => true, 3.1 => false)
        @test insupport(d, x) == inside
    end
    @test params(ExponentiallyTilted(0, 1, 2)) === (0.0, 1.0, 2.0)
    @test map_params(x -> 2x, d) == ExponentiallyTilted(-4.0, 6.0, 2.4)

    bad = (
        (1.0, 1.0, 1.0), (2.0, 1.0, 1.0), (Inf, 1.0, 1.0), (0.0, Inf, 1.0),
        (0.0, 1.0, Inf), (0.0, 1.0, NaN),
    )
    for args in bad
        @test_throws ArgumentError ExponentiallyTilted(args...)
        @test ExponentiallyTilted(args...; check_args = false) isa
            ExponentiallyTilted
    end
end

@testitem "ExponentiallyTilted matches its formulas at every tilt" begin
    using Distributions

    # The defining formulas in 400-bit arithmetic, where they do not cancel.
    tilts = (
        1.0e-15, 1.0e-12, 1.0e-8, 0.04, 0.06, 0.3, 14.0, 16.0, 400.0,
        -1.0e-15, -1.0e-8, -0.3, -20.0, -400.0, -3000.0,
    )
    setprecision(BigFloat, 10_000) do
        for r in tilts, (lo, hi) in ((1.0, 3.0), (-3.0, -1.0), (0.5, 0.75))
            d = ExponentiallyTilted(lo, hi, r)
            width = big(hi) - lo
            z = width * r
            for share in (0.001, 0.3, 0.9)
                x = lo + share * (hi - lo)
                y = big(x) - lo
                density = big(r) * exp(r * y) / expm1(z)
                @test pdf(d, x) ≈ Float64(density) rtol = 1.0e-11
                @test logpdf(d, x) ≈ log(density) rtol = 1.0e-12 atol = 1.0e-12
                below = expm1(r * y) / expm1(z)
                above = (exp(z) - exp(r * y)) / expm1(z)
                tails = ((cdf, logcdf, below), (ccdf, logccdf, above))
                for (f, logf, p) in tails
                    @test f(d, x) ≈ Float64(p) rtol = 1.0e-11 atol = 1.0e-300
                    @test logf(d, x) ≈ log(p) rtol = 1.0e-12 atol = 1.0e-12
                end
            end
            exact_quantile(p) = lo + log1p(p * expm1(z)) / r
            for p in (0.01, 0.5, 0.99)
                @test quantile(d, p) ≈ exact_quantile(p) atol = 1.0e-12
            end
            @test median(d) ≈ exact_quantile(big(0.5)) atol = 1.0e-12
            @test mean(d) ≈ lo + width * (1 / (1 - exp(-z)) - 1 / z)
            variance = width^2 * (1 / z^2 - 1 / (4 * sinh(z / 2)^2))
            @test var(d) ≈ variance
            @test std(d) ≈ sqrt(variance)
        end
    end
end

@testitem "ExponentiallyTilted with no tilt is uniform" begin
    using Distributions

    d = ExponentiallyTilted(0.0, 2.0, 0.0)
    uniform = Uniform(0.0, 2.0)
    for f in (pdf, logpdf, cdf, logcdf, ccdf, logccdf),
            x in (-0.1, 0.0, 0.2, 1.8, 2.0, 2.1)

        @test f(d, x) ≈ f(uniform, x)
    end
    for p in (0.0, 0.1, 0.5, 0.9, 1.0)
        @test quantile(d, p) == quantile(uniform, p)
    end
    for f in (mean, var, std, median)
        @test f(d) == f(uniform)
    end
end

@testitem "ExponentiallyTilted outside and at the ends of its support" begin
    using Distributions

    for r in (-2.0, 0.0, 1.5, 900.0)
        d = ExponentiallyTilted(0.0, 1.0, r)
        for x in (-Inf, -0.1, 1.1, Inf)
            @test pdf(d, x) == 0
            @test logpdf(d, x) == -Inf
        end
        xs = [-Inf, -0.1, 0.0, 1.0, 1.1, Inf]
        @test cdf.(d, xs) == [0, 0, 0, 1, 1, 1]
        @test ccdf.(d, xs) == [1, 1, 1, 0, 0, 0]
        @test logcdf.(d, xs) == [-Inf, -Inf, -Inf, 0, 0, 0]
        @test logccdf.(d, xs) == [0, 0, 0, -Inf, -Inf, -Inf]
        @test isnan(cdf(d, NaN))
        for p in (-0.1, 1.1)
            @test_throws ArgumentError quantile(d, p)
        end
    end
end

@testitem "ExponentiallyTilted draws follow its cdf" begin
    using Distributions, Random

    n = 5_000
    for (lo, hi) in ((0.0, 1.0), (2.0, 5.0), (-3.0, -1.0)),
            r in (0.0, 1.0e-12, 0.8, 5.0, -0.5, -5.0)

        d = ExponentiallyTilted(lo, hi, r)
        xs = sort(rand(Xoshiro(1), d, n))
        gap = maximum(i -> abs(i / n - cdf(d, xs[i])), 1:n)
        @test gap < 1.95 / sqrt(n)
    end
end

@testitem "ExponentiallyTilted quantiles stay inside the support" begin
    using Distributions, Random

    for T in (Float64, Float32), r in (-800, -40, 0, 20, 40, 110, 800)
        d = ExponentiallyTilted(T(1), T(3), T(r))
        @test quantile(d, zero(T)) == minimum(d)
        @test quantile(d, one(T)) == maximum(d)
        @test all(x -> insupport(d, x), rand(Xoshiro(1), d, 10_000))
    end
end

@testitem "ExponentiallyTilted keeps its number type" begin
    using Distributions, ForwardDiff, Random

    d = ExponentiallyTilted(0.0f0, 1.0f0, 0.5f0)
    dual = ExponentiallyTilted(0.0, 1.0, ForwardDiff.Dual(0.5, 1.0))
    for f in (pdf, logpdf, cdf, logcdf, ccdf, logccdf),
            x in (-1.0f0, 0.1f0, 0.3f0, 2.0f0)

        @test (@inferred f(d, x)) isa Float32
        @test (@inferred f(dual, Float64(x))) isa ForwardDiff.Dual
    end
    @test (@inferred quantile(d, 0.5f0)) isa Float32
    @test (@inferred quantile(dual, 1.0)) isa ForwardDiff.Dual
    @test (@inferred mean(d)) isa Float32
    @test (@inferred var(d)) isa Float32
    @test rand(Xoshiro(1), d) isa Float32
    @test rand(Xoshiro(1), ExponentiallyTilted(0, 1, 2), 3) isa Vector{Float64}
end

@testitem "a tilted window adds to a delay in either order" begin
    using ConvolvedDistributions: mass
    using Distributions

    window = ExponentiallyTilted(0.5, 2.5, -0.4)
    delays = (
        Exponential(2.0), Uniform(0.5, 2.5), Normal(3.0, 1.0), Gamma(2.0, 1.5),
        Erlang(3, 1.2), Chisq(4.0), LogNormal(1.0, 0.5), Weibull(1.5, 5.0),
    )
    xs = [0.2, 1.4, 3.0, 9.0]
    for delay in delays
        before, after = convolved(window, delay), convolved(delay, window)
        for f in (pdf, logpdf, cdf, logcdf, ccdf, logccdf)
            @test f.(before, xs) ≈ f.(after, xs) rtol = 1.0e-7
            @test f(before, xs) ≈ f.(before, xs) rtol = 1.0e-6
        end
        @test mass(after, 1.4, 3.0) ≈ cdf(after, 3.0) - cdf(after, 1.4)
        @test mean(after) ≈ mean(window) + mean(delay)
        @test var(after) ≈ var(window) + var(delay)
        @test cdf(after, quantile(after, 0.3)) ≈ 0.3 rtol = 1.0e-6
    end
end

@testitem "two tilted windows add" begin
    using Distributions

    # With one rate the density is a triangle times `exp(r x)`.
    r = 0.7
    window = ExponentiallyTilted(0.0, 1.0, r)
    d = convolved(window, window)
    density(x) = (r / expm1(r))^2 * exp(r * x) * min(x, 2 - x)
    for x in (0.3, 0.9, 1.4)
        @test pdf(d, x) ≈ density(x) rtol = 1.0e-6
    end
    for x in (0.3, 0.9)
        below = ((r * x - 1) * exp(r * x) + 1) / expm1(r)^2
        @test cdf(d, x) ≈ below rtol = 1.0e-6
    end
end

@testitem "the log tails of a tilted sum keep their digits near one" begin
    using Distributions

    d = convolved(Normal(0.0, 1.0), ExponentiallyTilted(0.0, 1.0, 0.8))
    for x in (6.0, 9.0, 12.0)
        @test logcdf(d, x) ≈ log1p(-ccdf(d, x)) rtol = 1.0e-12
        @test logccdf(d, 1 - x) ≈ log1p(-cdf(d, 1 - x)) rtol = 1.0e-12
        @test logcdf(d, x) < 0
    end
end

@testitem "a tilted sum has every quantity however far out" begin
    using Distributions

    delays = (
        Exponential(1.0), Uniform(0.0, 2.0), Normal(0.0, 1.0),
        Normal(5.0, 0.1), Gamma(2.0, 1.5), Gamma(0.4, 2.0), Chisq(3.0),
        LogNormal(1.0, 0.5), Weibull(1.5, 5.0),
    )
    xs = [-1.0e10, -60.0, -38.5, 1.0e-200, 1.0e-5, 39.0, 745.0, 1.0e4, 1.0e30]
    for delay in delays, r in (-30.0, -0.5, 1.0e-3, 0.8, 30.0)
        d = convolved(delay, ExponentiallyTilted(0.0, 1.0, r))
        for x in xs
            @test pdf(d, x) >= 0
            @test 0 <= cdf(d, x) <= 1
            @test cdf(d, x) + ccdf(d, x) ≈ 1
            for (logf, f) in ((logpdf, pdf), (logcdf, cdf), (logccdf, ccdf))
                @test exp(logf(d, x)) ≈ f(d, x) rtol = 1.0e-6 atol = 1.0e-300
            end
        end
        @test logpdf(d, Inf) == logpdf(d, -Inf) == -Inf
    end
end
