# A pair with one part that is a count and one that is not: a sum over the
# values of the count, with no quadrature.

@testitem "a count beside a part that is not one" begin
    using ConvolvedDistributions: evaluation_path, is_exact
    using Distributions

    count, other = Poisson(3.0), Normal(0.0, 1.0)
    positive, delay = DiscreteUniform(1, 5), Gamma(2.0, 1.0)
    for (build, x, y) in (
                (convolved, count, other), (difference, count, other),
                (product, positive, delay),
            ), parts in ((x, y), (y, x))
        d = build(parts...; strict = true)
        @test Distributions.value_support(typeof(d)) === Continuous
        @test is_exact(d)
        @test evaluation_path(d) === :numeric
        @test logpdf(d, 1.5) ≈ log(pdf(d, 1.5))
        @test logcdf(d, 1.5) ≈ log(cdf(d, 1.5))
    end
    d, zs = convolved(count, other), [-1.0, 0.0, 1.0, 2.0, 5.0]
    @test pdf(d, zs) ≈ pdf.(d, zs)
    @test cdf(d, zs) ≈ cdf.(d, zs)

    for d in (product(positive, delay), product(delay, positive)),
            z in (0.5, 3.0, 10.0, 60.0)
        @test pdf(d, z) ≈ sum(k -> pdf(delay, z / k) / k, 1:5) / 5
        @test cdf(d, z) ≈ sum(k -> cdf(delay, z / k), 1:5) / 5
        @test ccdf(d, z) ≈ sum(k -> ccdf(delay, z / k), 1:5) / 5
    end

    # A count that can be zero puts a point mass beside the density.
    @test_throws ArgumentError product(count, delay)
    @test_throws ArgumentError product(delay, count)
end

@testitem "rounding does not move a point off a mass" begin
    using Distributions

    # Everything is counted in tenths, which are not exact in binary, so the
    # masses at and below a point are known without rounding.
    tenths, weights = [1, 3, 17], [0.3, 0.3, 0.4]
    A = DiscreteNonParametric(tenths ./ 10, weights)
    D = truncated(Poisson(3.0); lower = 1, upper = 40)
    operations = (
        (convolved(D, A), (k, a) -> 10k + a),
        (convolved(A, D), (k, a) -> 10k + a),
        (convolved(D, truncated(A; upper = 2.0)), (k, a) -> 10k + a),
        (difference(D, A), (k, a) -> 10k - a),
        (difference(A, D), (k, a) -> a - 10k),
        (product(D, A), (k, a) -> k * a),
        (product(A, D), (k, a) -> k * a),
    )
    for (d, value) in operations
        masses = Dict{Int, Float64}()
        for k in 1:40, (a, w) in zip(tenths, weights)
            v = value(k, a)
            masses[v] = get(masses, v, 0.0) + pdf(D, k) * w
        end
        for v in (value(k, a) for k in 1:9, a in tenths)
            z = v / 10
            below = sum(p for (u, p) in masses if u <= v)
            @test pdf(d, z) ≈ masses[v] atol = 1.0e-7
            @test cdf(d, z) ≈ below atol = 1.0e-7
            @test ccdf(d, z) ≈ 1 - below atol = 1.0e-7
            # Just beside the mass, on either side of it.
            for step in (-1.0e-9, 1.0e-9)
                @test pdf(d, z + step) == 0
            end
            @test cdf(d, z - 1.0e-9) ≈ below - masses[v] atol = 1.0e-7
            @test cdf(d, z + 1.0e-9) ≈ below atol = 1.0e-7
        end
    end
    @test cdf(convolved(D, Dirac(0.1)), 3.1) ≈ cdf(D, 3)
end

@testitem "Mixed folds are accurate far into both tails" begin
    using Distributions

    # The references are plain sums over far more lattice points than count.
    lattice = (
        (Poisson(0.2), 0:120), (NegativeBinomial(2.0, 0.3), 0:1500),
        (Binomial(12, 0.4), 0:12),
    )
    others = (LogNormal(0.5, 0.6), Weibull(0.7, 1.2), Uniform(-1.0, 2.5))
    function agrees(value, terms)
        reference = sum(terms)
        reference < 1.0e-14 && return value < 1.0e-13
        return isapprox(value, reference; rtol = 1.0e-9)
    end
    points = (-30.4, -8.2, 0.6, 5.1, 24.9, 48.3)
    for (D, ks) in lattice, C in others, z in points
        for d in (convolved(D, C), convolved(C, D))
            @test agrees(pdf(d, z), pdf(D, k) * pdf(C, z - k) for k in ks)
            @test agrees(cdf(d, z), pdf(D, k) * cdf(C, z - k) for k in ks)
            @test agrees(ccdf(d, z), pdf(D, k) * ccdf(C, z - k) for k in ks)
        end
        d = difference(D, C)
        @test agrees(pdf(d, z), pdf(D, k) * pdf(C, k - z) for k in ks)
        @test agrees(cdf(d, z), pdf(D, k) * ccdf(C, k - z) for k in ks)
        @test agrees(ccdf(d, z), pdf(D, k) * cdf(C, k - z) for k in ks)
        d = difference(C, D)
        @test agrees(pdf(d, z), pdf(D, k) * pdf(C, z + k) for k in ks)
        @test agrees(cdf(d, z), pdf(D, k) * cdf(C, z + k) for k in ks)
        @test agrees(ccdf(d, z), pdf(D, k) * ccdf(C, z + k) for k in ks)
    end

    # A count plus point masses, counted in tenths.
    masses = zip([1, 3, 17], [0.3, 0.3, 0.4])
    D = Poisson(3.0)
    d = convolved(D, DiscreteNonParametric([0.1, 0.3, 1.7], [0.3, 0.3, 0.4]))
    for k in (15, 18, 22)
        z = (10k + 1) / 10
        above = sum(
            pdf(D, j) * w for j in 0:200, (a, w) in masses
                if 10j + a > 10k + 1
        )
        @test pdf(d, z) ≈ 0.3 * pdf(D, k)
        @test ccdf(d, z) ≈ above
    end

    # A Gamma part, whose survival is far smaller than `1 - cdf` can hold.
    C = Gamma(2.0, 1.5)
    for D in (Poisson(2.0), Binomial(12, 0.3)), z in (60.0, 350.0)
        ks = 0:Int(min(maximum(D), 200))
        logs = [logpdf(D, k) + logccdf(C, z - k) for k in ks]
        largest = maximum(logs)
        reference = largest + log(sum(l -> exp(l - largest), logs))
        @test logccdf(convolved(D, C), z) ≈ reference
    end

    # The log survival stays finite where the survival is tiny.
    d = convolved(NegativeBinomial(2.0, 0.3), LogNormal(0.5, 0.6))
    @test logccdf(d, 90.1) ≈ log(ccdf(d, 90.1))
    @test logccdf(d, 90.1) < -20
end

@testitem "Sums of counts are accurate far into both tails" begin
    using Distributions
    direct(f) = sum(f, 0:1500)
    counts = (Poisson(2.0), Geometric(0.3), NegativeBinomial(2.0, 0.4))
    for A in counts, B in counts
        d = convolved(A, B)
        for z in (0, 3, 40, 90)
            @test pdf(d, z) ≈ direct(k -> pdf(A, k) * pdf(B, z - k))
            @test cdf(d, z) ≈ direct(k -> pdf(A, k) * cdf(B, z - k))
            @test ccdf(d, z) ≈ direct(k -> pdf(A, k) * ccdf(B, z - k))
        end
        d = difference(A, B)
        for z in (-60, -20, -1, 0, 5, 20, 60)
            @test pdf(d, z) ≈ direct(k -> pdf(B, k) * pdf(A, z + k))
            @test cdf(d, z) ≈ direct(k -> pdf(B, k) * cdf(A, z + k))
            @test ccdf(d, z) ≈ direct(k -> pdf(B, k) * ccdf(A, z + k))
        end
        d = product(A, B)
        for z in (0, 7, 100, 1000)
            survival = sum(k -> pdf(A, k) * ccdf(B, z / k), 1:1500)
            @test ccdf(d, z) ≈ survival
            @test logccdf(d, z) ≈ log(survival)
        end
    end

    # Three counts, against the sum of the last with a closed form.
    three = convolved(Poisson(2.0), Geometric(0.3), Poisson(1.0))
    two = convolved(Poisson(3.0), Geometric(0.3))
    for z in (0, 4, 90)
        @test pdf(three, z) ≈ pdf(two, z)
        @test ccdf(three, z) ≈ ccdf(two, z)
    end

    # Between two counts there is no mass.
    @test pdf(convolved(Poisson(2.0), Geometric(0.3)), 2.5) == 0
    @test cdf(difference(Poisson(2.0), Geometric(0.3)), 2.5) ==
        cdf(difference(Poisson(2.0), Geometric(0.3)), 2)
end
