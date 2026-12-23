# Mixed discrete/continuous fold (#115): a TWO-component combination
# with exactly one integer-lattice discrete component and one
# continuous component no longer silently falls into continuous
# quadrature over a comb of point masses (issue #115's reproduction);
# it evaluates exactly by summing the continuous side's density/CDF
# over the discrete side's own lattice window.

@testsnippet MixedCases begin
    using Distributions
end

@testitem "Convolved mixed fold: the #115 repro" setup = [MixedCases] begin
    d = convolved(Poisson(3.0), Normal(0.0, 1.0))
    @test Distributions.value_support(typeof(d)) === Continuous
    @test pdf(d, 2.0) > 0
    @test ConvolvedDistributions.is_exact(d)
    @test ConvolvedDistributions.evaluation_path(d) === :numeric

    bruteforce = sum(
        pdf(Poisson(3.0), k) * pdf(Normal(0.0, 1.0), 2.0 - k)
            for k in 0:30
    )
    @test pdf(d, 2.0) ≈ bruteforce

    # pdf is positive and integrates to ~1 over a wide grid.
    grid = -20:0.01:30
    total = sum(x -> pdf(d, x), grid) * 0.01
    @test isapprox(total, 1.0; atol = 1.0e-3)

    # cdf is monotone and reaches 1.
    cdfs = [cdf(d, x) for x in -20:1:40]
    @test issorted(cdfs)
    @test isapprox(cdfs[end], 1.0; atol = 1.0e-6)

    # logpdf/logcdf are consistent with pdf/cdf.
    @test logpdf(d, 2.0) ≈ log(pdf(d, 2.0))
    @test logcdf(d, 2.0) ≈ log(cdf(d, 2.0))
end

@testitem "Convolved mixed fold: both argument orders agree" setup = [MixedCases] begin
    d1 = convolved(Poisson(3.0), Normal(0.0, 1.0))
    d2 = convolved(Normal(0.0, 1.0), Poisson(3.0))
    for x in (-3.0, 0.0, 1.5, 2.0, 7.0)
        @test pdf(d1, x) ≈ pdf(d2, x)
        @test cdf(d1, x) ≈ cdf(d2, x)
    end

    # Vector pdf/cdf agree pointwise with the scalar path.
    xs = [-1.0, 0.0, 1.0, 2.0, 5.0]
    pv = pdf(d1, xs)
    cv = cdf(d1, xs)
    for (i, x) in enumerate(xs)
        @test pv[i] ≈ pdf(d1, x)
        @test cv[i] ≈ cdf(d1, x)
    end
end

@testitem "Convolved mixed fold: nested inside a continuous combination" setup = [MixedCases] begin
    inner = convolved(Poisson(3.0), Normal(0.0, 1.0))
    outer = convolved(inner, Gamma(2.0, 1.0))
    @test pdf(outer, 5.0) > 0

    grid = -10:0.05:40
    total = sum(x -> pdf(outer, x), grid) * 0.05
    @test isapprox(total, 1.0; atol = 2.0e-2)
end

@testitem "Difference mixed fold: both argument orders reflect correctly" setup = [MixedCases] begin
    # Discrete minuend (`x`): Z = D - C.
    d1 = difference(Poisson(3.0), Normal(0.0, 1.0))
    @test Distributions.value_support(typeof(d1)) === Continuous
    @test pdf(d1, 1.0) > 0
    @test ConvolvedDistributions.is_exact(d1)
    @test ConvolvedDistributions.evaluation_path(d1) === :numeric

    # Discrete subtrahend (`y`): Z = C - D.
    d2 = difference(Normal(0.0, 1.0), Poisson(3.0))
    @test pdf(d2, -1.0) > 0
    @test ConvolvedDistributions.is_exact(d2)

    # d1(z) at z is the reflection of d2(-z): Poisson - Normal(0,1) has
    # the same law as -(Normal(0,1) - Poisson).
    for z in (-2.0, 0.0, 1.5, 4.0)
        @test pdf(d1, z) ≈ pdf(d2, -z)
    end

    grid = -30:0.01:30
    @test isapprox(sum(x -> pdf(d1, x), grid) * 0.01, 1.0; atol = 1.0e-3)
    @test isapprox(sum(x -> pdf(d2, x), grid) * 0.01, 1.0; atol = 1.0e-3)

    c1 = [cdf(d1, x) for x in -30:1:40]
    c2 = [cdf(d2, x) for x in -30:1:40]
    @test issorted(c1)
    @test issorted(c2)
    @test isapprox(c1[end], 1.0; atol = 1.0e-6)
    @test isapprox(c2[end], 1.0; atol = 1.0e-6)
end

@testitem "Difference mixed fold: a point mass at the point counts" setup = [MixedCases] begin
    D = Poisson(3.0)
    A = DiscreteNonParametric([0.5, 1.5], [0.4, 0.6])
    joint = [(k, a, pdf(D, k) * pdf(A, a)) for k in 0:60, a in (0.5, 1.5)]
    # Points with a mass exactly there, and points between them.
    for z in (-1.5, -0.5, -0.2, 0.5, 0.7, 1.5, 4.5)
        below = sum(p for (k, a, p) in joint if k - a <= z; init = 0.0)
        @test cdf(difference(D, A), z) ≈ below atol = 1.0e-14
        @test ccdf(difference(D, A), z) ≈ 1 - below atol = 1.0e-14
        reflected = sum(p for (k, a, p) in joint if a - k <= z; init = 0.0)
        @test cdf(difference(A, D), z) ≈ reflected atol = 1.0e-14
    end
end

@testitem "Mixed fold: rounding does not move a point off a mass" setup = [MixedCases] begin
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

@testitem "Difference mixed fold: Monte Carlo sanity check" setup = [MixedCases] begin
    using Random

    d = difference(Poisson(3.0), Normal(0.0, 1.0))
    Random.seed!(115)
    N = 500_000
    samp = [rand(Poisson(3.0)) - rand(Normal(0.0, 1.0)) for _ in 1:N]
    for z in (-2.0, 0.0, 1.5, 4.0)
        emp = count(<=(z), samp) / N
        @test isapprox(cdf(d, z), emp; atol = 1.0e-2)
    end
end

@testitem "Mixed folds are accurate far into both tails" setup = [MixedCases] begin
    # The references are plain sums over far more lattice points than count.
    lattice = (
        (Poisson(3.0), 0:200), (Poisson(0.2), 0:120),
        (NegativeBinomial(2.0, 0.3), 0:1500), (Geometric(0.2), 0:2000),
        (Binomial(12, 0.4), 0:12),
    )
    others = (
        LogNormal(0.5, 0.6), Normal(1.0, 2.0), Weibull(0.7, 1.2),
        Exponential(2.0), Uniform(-1.0, 2.5),
    )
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

@testitem "Product mixed fold: atom-at-zero is rejected" setup = [MixedCases] begin
    # Poisson(3.0) has P(0) > 0, so a mixed product with it puts an
    # atom at 0 in Z alongside a continuous density elsewhere.
    @test_throws ArgumentError product(Poisson(3.0), Gamma(2.0, 1.0))
    @test_throws ArgumentError product(Gamma(2.0, 1.0), Poisson(3.0))

    # A discrete factor with no mass at 0 is accepted.
    d = product(DiscreteUniform(1, 5), Gamma(2.0, 1.0))
    @test Distributions.value_support(typeof(d)) === Continuous
    @test ConvolvedDistributions.is_exact(d)

    # An all-discrete pair with mass at 0 is unaffected (its own atom
    # at 0 is already exact via the divisor fold).
    dd = product(Poisson(3.0), Poisson(2.0))
    @test Distributions.value_support(typeof(dd)) === Discrete
    @test pdf(dd, 0) > 0
end

@testitem "Product mixed fold: both argument orders agree" setup = [MixedCases] begin
    d1 = product(DiscreteUniform(1, 5), Gamma(2.0, 1.0))
    d2 = product(Gamma(2.0, 1.0), DiscreteUniform(1, 5))
    for z in (0.5, 3.0, 10.0)
        @test pdf(d1, z) ≈ pdf(d2, z)
        @test cdf(d1, z) ≈ cdf(d2, z)
    end

    grid = 0.001:0.01:60
    @test isapprox(sum(z -> pdf(d1, z), grid) * 0.01, 1.0; atol = 1.0e-2)

    c1 = [cdf(d1, z) for z in 0:1:80]
    @test issorted(c1)
    @test isapprox(c1[end], 1.0; atol = 1.0e-6)
end

@testitem "Product mixed fold: Monte Carlo sanity check" setup = [MixedCases] begin
    using Random

    d = product(DiscreteUniform(1, 5), Gamma(2.0, 1.0))
    Random.seed!(115)
    N = 500_000
    samp = [rand(DiscreteUniform(1, 5)) * rand(Gamma(2.0, 1.0)) for _ in 1:N]
    for z in (0.5, 2.0, 5.0, 10.0)
        emp = count(<=(z), samp) / N
        @test isapprox(cdf(d, z), emp; atol = 1.0e-2)
    end
end

@testitem "Mixed fold: strict=true accepts a mixed pair" setup = [MixedCases] begin
    d = convolved(Poisson(3.0), Normal(0.0, 1.0); strict = true)
    @test d isa ConvolvedDistributions.Convolved
end
