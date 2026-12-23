# A sum whose parts are all counts is added up exactly, with no quadrature.

@testitem "a sum of counts is exact" begin
    using ConvolvedDistributions: evaluation_path, is_exact
    using Distributions

    # The masses of a sum, by adding one part at a time. A part with no upper
    # end stops 200 above its lowest value.
    function brute_force(d)
        total = Dict(0 => 1.0)
        for part in components(d)
            lo = Int(minimum(part))
            hi = isfinite(maximum(part)) ? Int(maximum(part)) : lo + 200
            next = Dict{Int, Float64}()
            for (k, mass) in total, x in lo:hi
                next[k + x] = get(next, k + x, 0.0) + mass * pdf(part, x)
            end
            total = next
        end
        return total
    end

    for (parts, range) in (
            ((Binomial(4, 0.3), DiscreteUniform(0, 5)), 0:9),
            ((Poisson(3.0), Geometric(0.3)), 0:120),
            ((NegativeBinomial(5, 0.5), Poisson(2.0)), 0:60),
            # No closed form, as the probabilities differ.
            ((NegativeBinomial(5, 0.5), NegativeBinomial(3, 0.4)), 0:150),
            ((Poisson(1.0), Binomial(3, 0.4), DiscreteUniform(0, 2)), 0:12),
        )
        d = convolved(parts...)
        @test Distributions.value_support(typeof(d)) === Discrete
        masses, below = brute_force(d), 0.0
        for k in range
            below += masses[k]
            @test pdf(d, k) ≈ masses[k] atol = 1.0e-8
            @test pdf(d, float(k)) == pdf(d, k)
            @test cdf(d, k) ≈ below atol = 1.0e-8
        end
        @test below ≈ 1.0 atol = 1.0e-6
        @test isinf(maximum(d)) || cdf(d, maximum(d)) == 1.0

        @test insupport(d, 4) && insupport(d, 4.0)
        @test !insupport(d, 4.5) && !insupport(d, -1)
        @test pdf(d, 0.5) == 0
        @test logpdf(d, 0.5) == -Inf
        @test cdf(d, 0.5) == cdf(d, 0)
        @test isnan(pdf(d, NaN)) && isnan(cdf(d, NaN))
        for f in (pdf, cdf)
            @test f(d, 0:4) == f.(d, 0:4)
        end
    end

    # One part with a density gives the sum a density, which is still exact.
    mixed = convolved(Poisson(3.0), Normal(0.0, 1.0))
    @test Distributions.value_support(typeof(mixed)) === Continuous
    @test pdf(mixed, 2.0) > 0.0
    @test is_exact(mixed)
    @test evaluation_path(mixed) === :numeric
end

@testitem "draws of a combination of Bernoullis are not Bool" begin
    using Distributions, Random

    x, y = Bernoulli(0.4), Bernoulli(0.6)
    rng = MersenneTwister(1234)
    for (d, range) in (
            (convolved(x, y), 0:2), (convolved(x, y, x), 0:3),
            (difference(x, y), -1:1), (product(x, y), 0:1),
        )
        @test Set(rand(rng, d, 400)) == Set(range)
    end
    @test eltype(convolved(x, y)) === eltype(difference(x, y)) === Int
end

@testitem "counts truncated at one end only" begin
    using Distributions

    a = truncated(Poisson(3.0); lower = 1)
    b = truncated(NegativeBinomial(2.0, 0.4); lower = 2)
    g = Geometric(0.3)
    top = 200
    for x in (a, b), y in (a, b, g)
        mass(k) = sum(pdf(x, i) * pdf(y, k - i) for i in 0:k)
        gap(k) = sum(pdf(x, k + i) * pdf(y, i) for i in 0:top if k + i >= 0)
        for d in (convolved(x, y), convolved(y, x)), k in (2, 6, 15)
            @test pdf(d, k) ≈ mass(k) rtol = 1.0e-12 atol = 1.0e-300
            @test cdf(d, k) ≈ sum(mass, 0:k) rtol = 1.0e-12
        end
        for k in (-4, 0, 3, 12)
            @test pdf(difference(x, y), k) ≈ gap(k) rtol = 1.0e-12
            @test cdf(difference(x, y), k) ≈ sum(gap, (-top):k) rtol = 1.0e-10
        end
    end
    @test quantile(convolved(a, g), 0.5) == 5

    # Beside a delay and beside point masses off the lattice.
    delay = Gamma(2.0, 1.5)
    d = convolved(a, delay)
    @test pdf(d, 6.0) ≈ sum(pdf(a, k) * pdf(delay, 6.0 - k) for k in 1:5)
    @test cdf(d, 6.0) ≈ sum(pdf(a, k) * cdf(delay, 6.0 - k) for k in 1:5)
    points = DiscreteNonParametric([0.1, 0.3], [0.5, 0.5])
    @test cdf(product(a, points), 0.95) ≈ (cdf(a, 9) + cdf(a, 3)) / 2
end

@testitem "short and long sums of two counts" begin
    using Distributions

    # A mass with few terms takes no search for where they matter.
    x, y = Poisson(30.0), NegativeBinomial(3.0, 0.1)
    d = convolved(x, y)
    for k in (0, 1, 5, 31, 32, 33, 34, 80, 200)
        mass = sum(pdf(x, i) * pdf(y, k - i) for i in 0:k)
        @test pdf(d, k) ≈ mass rtol = 1.0e-13
        below = sum(pdf(x, i) * cdf(y, k - i) for i in 0:k)
        @test cdf(d, k) ≈ below rtol = 1.0e-13
    end
    @test pdf(d, -1) == 0
    @test cdf(d, -1) == 0
    @test iszero(cdf(d, -Inf))
    @test isone(cdf(d, Inf))
end
