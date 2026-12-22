# Evenly spaced points of a sum of two delays share their quadrature nodes.

@testsnippet GridBatch begin
    using Distributions
    const CD = ConvolvedDistributions

    numeric(x...) = convolved(x...; method = NumericSolver())
    delays = (
        Gamma(2.0, 3.0), Gamma(0.5, 4.0), Weibull(0.7, 2.0),
        LogNormal(1.6, 0.5), LogNormal(1.6, 0.1), LogNormal(0.5, 1.5),
        Weibull(3.0, 5.0), InverseGamma(3.0, 8.0), 2.0 + Gamma(1.5, 2.0),
    )
    close(a, b; rtol) = all(
        isequal(u, v) || abs(u - v) <= rtol * abs(v) + 1.0e-300
            for (u, v) in zip(a, b)
    )
    # Whether any point of the batch is on a grid.
    function on_grid(d, xs)
        CD._shares_nodes(d, xs) || return false
        points = CD._law_points(d, Float64)
        wanted = map(isfinite, xs)
        return CD._on_grid(CD._law_grid(d, xs, wanted, points))
    end
end

@testitem "A daily batch agrees with single points" setup = [GridBatch] begin
    grids = (
        collect(1.0:30.0), 0.0:60.0, collect(1.3:1.0:50.3), 0.5:0.5:30.0,
        [12.0, 3.0, 1.0, 2.0, 3.0, 9.0, 8.0, -1.0, 20.0, NaN, 15.0, Inf, 5.0],
    )
    for x in delays, y in delays, xs in grids
        d = numeric(x, y)
        length(xs) > 13 && @test on_grid(d, xs)
        @test close(cdf(d, xs), map(z -> cdf(d, z), xs); rtol = 2.0e-9)
        @test close(pdf(d, xs), map(z -> pdf(d, z), xs); rtol = 2.0e-9)
    end
end

@testitem "A daily batch against a closed form" setup = [GridBatch] begin
    xs = collect(1.0:60.0)
    d = numeric(Gamma(0.6, 3.0), Gamma(1.7, 3.0))
    exact = Gamma(2.3, 3.0)
    @test close(pdf(d, xs), pdf.(exact, xs); rtol = 1.0e-10)
    @test close(cdf(d, xs), cdf.(exact, xs); rtol = 1.0e-10)
    # The daily masses of the upper tail keep their digits.
    tail = xs[31:60]
    @test all(abs.(cdf(d, tail) .- cdf.(exact, tail)) .< 1.0e-14)
end

@testitem "A daily batch of three delays" setup = [GridBatch] begin
    xs = collect(1.0:40.0)
    d = numeric(Gamma(2.0, 3.0), LogNormal(1.6, 0.5), Weibull(0.7, 2.0))
    @test on_grid(d, xs)
    @test close(cdf(d, xs), map(z -> cdf(d, z), xs); rtol = 1.0e-8)
    @test close(pdf(d, xs), map(z -> pdf(d, z), xs); rtol = 1.0e-8)
end

@testitem "Batches that share no nodes" setup = [GridBatch] begin
    x, y = Gamma(2.0, 3.0), LogNormal(1.6, 0.5)
    days = collect(1.0:20.0)
    @test !on_grid(numeric(x, y), days[1:5])
    @test !on_grid(numeric(x, y), exp.(range(0, 3; length = 20)))
    @test !on_grid(numeric(x, Uniform(0.0, 1.0)), days)
    @test !on_grid(numeric(x, Normal()), days)
    others = (y, Uniform(0.0, 1.0), Normal())
    for d in map(o -> numeric(x, o), others)
        for xs in (days[1:5], exp.(range(0, 3; length = 20)), days)
            @test close(cdf(d, xs), map(z -> cdf(d, z), xs); rtol = 1.0e-9)
        end
    end
end

@testitem "Types of a daily batch" setup = [GridBatch] begin
    days = collect(1.0:20.0)
    d = numeric(Gamma(2.0, 3.0), LogNormal(1.6, 0.5))
    @test @inferred(cdf(d, days)) isa Vector{Float64}
    @test @inferred(pdf(d, days)) isa Vector{Float64}
    @test cdf(d, 1:20) == cdf(d, days)
    d32 = numeric(Gamma(2.0f0, 3.0f0), LogNormal(1.6f0, 0.5f0))
    @test cdf(d32, Float32.(days)) isa Vector{Float32}
    @test cdf(d32, Float32.(days)) ≈ cdf(d, days)
end

@testitem "A daily batch that starts next to the lower end" setup = [
    GridBatch,
] begin
    for x in delays[1:4], y in delays[1:4], offset in (1.0e-6, 1.0e-3, 0.999)
        d = numeric(x, y)
        xs = offset .+ (0.0:20.0)
        @test on_grid(d, xs)
        @test close(cdf(d, xs), map(z -> cdf(d, z), xs); rtol = 2.0e-9)
        @test close(pdf(d, xs), map(z -> pdf(d, z), xs); rtol = 2.0e-9)
    end
end

@testitem "The shape derivative of a daily batch" setup = [GridBatch] begin
    using ForwardDiff
    days = collect(1.0:20.0)
    # Equal scales, so the exact derivative is that of one `Gamma`.
    for f in (cdf, pdf), a in (0.4, 1.0, 2.0, 3.5)
        batch(t) = sum(f(numeric(Gamma(t, 2.0), Gamma(1.3, 2.0)), days))
        exact(t) = sum(z -> f(Gamma(t + 1.3, 2.0), z), days)
        step = 1.0e-3
        slope = (
            8 * (exact(a + step) - exact(a - step)) -
                (exact(a + 2 * step) - exact(a - 2 * step))
        ) / (12 * step)
        @test ForwardDiff.derivative(batch, a) ≈ slope rtol = 1.0e-7
    end
end
