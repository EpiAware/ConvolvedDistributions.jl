# Brute-force reference for the random-sum pmf, independent of the
# package's recursions: the mixture `Σ_n P(N = n) f^{*n}(z)` with the
# n-fold pmfs built by iterated discrete convolution, truncated at a
# generous `nmax` (far past where the count's mass is negligible).
@testsnippet CompoundBrute begin
    using Distributions

    function brute_pmf(count, summand, zmax::Int; nmax::Int = 300)
        f = [pdf(summand, j) for j in 0:zmax]
        g = zeros(zmax + 1)
        g[1] += pdf(count, 0)
        cur = copy(f)
        for n in 1:nmax
            g .+= pdf(count, n) .* cur
            cur = [
                sum(f[j + 1] * cur[z - j + 1] for j in 0:z)
                    for z in 0:zmax
            ]
        end
        return g
    end
end

@testitem "the summand alone decides whether a random sum is a count" begin
    using Distributions

    @test compound(Poisson(3.0), Poisson(2.0)) isa
        DiscreteUnivariateDistribution
    @test compound(Poisson(3.0), Gamma(2.0, 1.0)) isa
        ContinuousUnivariateDistribution
end

@testitem "Compound rejects an invalid count or summand" begin
    using Distributions

    # The count must be integer-lattice discrete on the non-negative
    # integers.
    err = @test_throws ArgumentError compound(Gamma(2.0, 1.0), Poisson(2.0))
    @test occursin("Gamma", err.value.msg)
    @test occursin("non-negative integers", err.value.msg)
    @test_throws ArgumentError compound(DiscreteUniform(-1, 3), Poisson(2.0))
    @test_throws ArgumentError compound(
        DiscreteNonParametric([0.5, 1.5], [0.5, 0.5]), Poisson(2.0)
    )

    # The summand must have non-negative support.
    err2 = @test_throws ArgumentError compound(Poisson(3.0), Normal(0.0, 1.0))
    @test occursin("Normal", err2.value.msg)
    @test occursin("below zero", err2.value.msg)
    @test_throws ArgumentError compound(Poisson(3.0), DiscreteUniform(-2, 2))

    # A continuous summand needs a registered `convolve_power` closed form.
    err3 = @test_throws ArgumentError compound(
        Poisson(3.0), LogNormal(0.0, 1.0)
    )
    @test occursin("LogNormal", err3.value.msg)
    @test occursin("convolve_power", err3.value.msg)
    @test_throws ArgumentError compound(Poisson(3.0), Weibull(1.5, 1.0))
    @test_throws ArgumentError compound(Poisson(3.0), Uniform(0.0, 1.0))
    @test compound(Poisson(3.0), Exponential(2.0)) isa Compound
    @test compound(Binomial(5, 0.4), Gamma(2.0, 1.0)) isa Compound

    # A Number is not a distribution, on either side.
    @test_throws ArgumentError compound(3, Poisson(2.0))
    @test_throws ArgumentError compound(Poisson(3.0), 2.0)
end

@testitem "Compound accepts duck-typed components that satisfy the rules" begin
    using Distributions, Random

    # A duck-typed count on the lattice: must declare an Integer eltype.
    struct DuckCount end
    Distributions.pdf(::DuckCount, k::Real) = pdf(Poisson(3.0), k)
    Distributions.logpdf(::DuckCount, k::Real) = logpdf(Poisson(3.0), k)
    Distributions.cdf(::DuckCount, k::Real) = cdf(Poisson(3.0), k)
    Distributions.quantile(::DuckCount, p::Real) = quantile(Poisson(3.0), p)
    Distributions.params(::DuckCount) = ()
    Distributions.mean(::DuckCount) = 3.0
    Distributions.var(::DuckCount) = 3.0
    Base.minimum(::DuckCount) = 0
    Base.maximum(::DuckCount) = Inf
    Base.eltype(::Type{DuckCount}) = Int
    Base.rand(rng::AbstractRNG, ::DuckCount) = rand(rng, Poisson(3.0))

    # A duck-typed lattice summand, likewise.
    struct DuckSummand end
    Distributions.pdf(::DuckSummand, k::Real) = pdf(Poisson(2.0), k)
    Distributions.logpdf(::DuckSummand, k::Real) = logpdf(Poisson(2.0), k)
    Distributions.quantile(::DuckSummand, p::Real) = quantile(Poisson(2.0), p)
    Distributions.params(::DuckSummand) = ()
    Distributions.mean(::DuckSummand) = 2.0
    Distributions.var(::DuckSummand) = 2.0
    Base.minimum(::DuckSummand) = 0
    Base.maximum(::DuckSummand) = Inf
    Base.eltype(::Type{DuckSummand}) = Int
    Base.rand(rng::AbstractRNG, ::DuckSummand) = rand(rng, Poisson(2.0))

    # A duck-typed count has no `(a, b, 0)` form, so it takes the direct
    # mixture route; a duck-typed summand under a Poisson count takes
    # the Panjer route (its masses are all the recursion reads).
    ref = compound(Poisson(3.0), Poisson(2.0))
    dcount = compound(DuckCount(), Poisson(2.0))
    dsummand = compound(Poisson(3.0), DuckSummand())
    @test Distributions.value_support(typeof(dcount)) === Discrete
    @test Distributions.value_support(typeof(dsummand)) === Discrete
    for k in 0:20
        @test pdf(dcount, k) ≈ pdf(ref, k) atol = 1.0e-10
        @test pdf(dsummand, k) ≈ pdf(ref, k) atol = 1.0e-12
        @test cdf(dcount, k) ≈ cdf(ref, k) atol = 1.0e-10
    end
    @test mean(dcount) == mean(ref)
    @test rand(MersenneTwister(1), dsummand) isa Int

    # A duck-typed count without an Integer eltype reads as continuous
    # and is rejected as a count.
    struct NoEltypeCount end
    Base.minimum(::NoEltypeCount) = 0
    @test_throws ArgumentError compound(NoEltypeCount(), Poisson(2.0))
end

@testitem "the type of a draw" begin
    using Distributions, Random

    rng = MersenneTwister(1)
    # A `Bernoulli` has `Bool` draws, and their sum does not.
    for (d, T) in (
            (compound(Poisson(3.0), Poisson(2.0)), Int),
            (compound(Poisson(2.0), Bernoulli(0.3)), Int),
            (compound(Poisson(3.0), Gamma(2.0, 1.0)), Float64),
        )
        @test eltype(d) == T
        @test rand(rng, d) isa T
        draws = rand(rng, d, 200)
        @test eltype(draws) == T
        @test minimum(draws) >= 0
        @test maximum(draws) >= 2
    end
    # No terms give exactly zero.
    @test rand(rng, compound(Dirac(0), Gamma(2.0, 1.0))) === 0.0
end

@testitem "Compound support and insupport" begin
    using Distributions

    d = compound(Poisson(3.0), Poisson(2.0))
    @test minimum(d) == 0
    @test maximum(d) == Inf
    @test insupport(d, 0)
    @test insupport(d, 7)
    @test !insupport(d, 2.5)
    @test !insupport(d, -1)

    # Bounded count and bounded summand: the ends multiply.
    db = compound(Binomial(4, 0.5), Bernoulli(0.3))
    @test minimum(db) == 0
    @test maximum(db) == 4
    @test !insupport(db, 5)

    # A zero-free count lifts the minimum.
    dz = compound(DiscreteNonParametric([2, 3], [0.5, 0.5]), Poisson(2.0))
    @test minimum(dz) == 0
    dz2 = compound(DiscreteNonParametric([2, 3], [0.5, 0.5]), Dirac(3))
    @test minimum(dz2) == 6
    @test maximum(dz2) == 9

    # Continuous: `0 * Inf` guarded, half-line support.
    dc = compound(Poisson(3.0), Gamma(2.0, 1.0))
    @test minimum(dc) == 0.0
    @test maximum(dc) == Inf
    @test insupport(dc, 0.0)
    @test insupport(dc, 2.5)
    @test !insupport(dc, -0.1)
    d0 = compound(Dirac(0), Gamma(2.0, 1.0))
    @test maximum(d0) == 0.0
end

@testitem "Compound moments match total variance and Monte Carlo" begin
    using Distributions, Random, Statistics

    cases = (
        compound(Poisson(3.0), Poisson(2.0)),
        compound(NegativeBinomial(4.0, 0.4), Geometric(0.3)),
        compound(Poisson(3.0), Gamma(2.0, 1.5)),
        compound(Binomial(10, 0.3), Exponential(2.0)),
    )
    rng = MersenneTwister(42)
    for d in cases
        μn, vn = mean(d.count), var(d.count)
        μx, vx = mean(d.summand), var(d.summand)
        @test mean(d) ≈ μn * μx
        @test var(d) ≈ μn * vx + vn * μx^2
        @test std(d) ≈ sqrt(var(d))

        draws = rand(rng, d, 400_000)
        @test mean(draws) ≈ mean(d) rtol = 2.0e-2
        @test var(draws) ≈ var(d) rtol = 4.0e-2
    end
end

@testitem "a random sum of counts against brute force" setup = [
    CompoundBrute,
] begin
    using ConvolvedDistributions: evaluation_path, is_exact
    using ConvolvedDistributions.TestUtils: test_discrete_pmf
    using Distributions

    # Counts with a pass of their own, then any other count, one with no zero,
    # and one that is itself a random sum.
    nested = compound(Poisson(2.0), Poisson(1.0))
    counts = (
        Poisson(3.0), Binomial(12, 0.35), NegativeBinomial(3.0, 0.45),
        Geometric(0.3),
        DiscreteNonParametric([0, 1, 2, 4, 7], [0.1, 0.3, 0.3, 0.2, 0.1]),
        DiscreteNonParametric([1, 2], [0.6, 0.4]), nested,
    )
    # Summands with and without mass at zero.
    masses = pdf.(Geometric(0.4), 0:7)
    shifted = DiscreteNonParametric(1:8, masses ./ sum(masses))
    pairs = [(n, x) for n in counts for x in (Poisson(2.0), shifted)]
    push!(pairs, (Poisson(3.0), Bernoulli(0.3)), (Poisson(3.0), nested))
    # Zeros, repeats and no order.
    zs = [7, 0, 21, 7, 1, 0, 3]
    for (count, summand) in pairs
        d = compound(count, summand; method = NumericSolver())
        g = brute_pmf(count, summand, 40; nmax = 200)
        below = cumsum(g)
        for z in 0:40
            @test pdf(d, z) ≈ g[z + 1] atol = 1.0e-10
            @test cdf(d, z) ≈ below[z + 1] atol = 1.0e-10
        end
        @test pdf(d, zs) ≈ g[zs .+ 1] rtol = 1.0e-9
        @test cdf(d, zs) ≈ below[zs .+ 1] rtol = 1.0e-9
        @test logpdf(d, zs) ≈ logpdf.(d, zs) rtol = 1.0e-12
        @test evaluation_path(d) === :numeric
        @test is_exact(d)
        # Far enough for the heavy tail of a `Geometric` count.
        test_discrete_pmf(d; support = 0:400)
    end

    d = compound(Poisson(3.0), Poisson(2.0))
    @test isempty(@inferred(pdf(d, Int[])))
    @test @inferred(logpdf(d, [2.5, -1.0, Inf])) == fill(-Inf, 3)
    @test cdf(d, [2.5, -1.0, Inf]) == [cdf(d, 2), 0, 1]
    @test isequal(pdf(d, [NaN, 2.0]), [NaN, pdf(d, 2)])

    # A sum with a density has no pass to share.
    d = compound(Poisson(3.0), Gamma(2.0, 1.0))
    for f in (logpdf, cdf)
        @test f(d, [5.0, 0.0, 5.0]) == f.(d, [5.0, 0.0, 5.0])
    end
end

@testitem "Compound keeps its masses for a large count" begin
    using Distributions

    # `P(Z = 0)` is below the smallest `Float64` for each. A sum of `n` Poisson
    # terms is Poisson, which gives a reference with no recursion.
    for count in (
            Poisson(1000.0), NegativeBinomial(300.0, 0.05), Binomial(2000, 0.5),
        )
        d = compound(count, Poisson(2.0))
        z = round(Int, mean(d) + std(d))
        ns = 1:round(Int, mean(count) + 12 * std(count))
        mass = sum(n -> pdf(count, n) * pdf(Poisson(2.0 * n), z), ns)
        below = sum(n -> pdf(count, n) * cdf(Poisson(2.0 * n), z), ns)
        @test pdf(d, z) ≈ mass rtol = 1.0e-9
        @test cdf(d, z) ≈ below rtol = 1.0e-9
        @test logcdf(d, z) ≈ log(below) rtol = 1.0e-9
        @test ccdf(d, z) ≈ 1 - below rtol = 1.0e-9
        @test logccdf(d, z) ≈ log1p(-below) rtol = 1.0e-9
    end
end

@testitem "Compound of a near-certain Binomial" setup = [CompoundBrute] begin
    using Distributions

    summand = DiscreteNonParametric([1, 2, 5], [0.5, 0.3, 0.2])
    for p in (0.9, 0.99, 1.0), summand in (summand, Poisson(2.0))
        count = Binomial(20, p)
        g = brute_pmf(count, summand, 85; nmax = 20)
        d = compound(count, summand)
        @test pdf(d, 0:85) ≈ g rtol = 1.0e-12
        @test pdf(d, 85) ≈ g[86] rtol = 1.0e-9
        below = sum(g[1:41])
        @test cdf(d, 40) ≈ below rtol = 1.0e-12
        @test logcdf(d, 40) ≈ log(below) rtol = 1.0e-12
        @test ccdf(d, 40) ≈ 1 - below rtol = 1.0e-12
        @test logccdf(d, 40) ≈ log1p(-below) rtol = 1.0e-12
    end
    @test pdf(compound(Binomial(0, 0.4), summand), 0:2) == [1, 0, 0]
end

@testitem "Compound thinning vs recursion" setup = [CompoundBrute] begin
    using ConvolvedDistributions: evaluation_path, _maybe_analytic
    using ConvolvedDistributions.TestUtils: test_analytic_skips_quadrature
    using Distributions

    pairs = (
        (Poisson(2.0), Bernoulli(0.3)) => Poisson(0.6),
        (Binomial(10, 0.4), Bernoulli(0.5)) => Binomial(10, 0.2),
        (NegativeBinomial(3.0, 0.4), Bernoulli(0.6)) =>
            NegativeBinomial(3.0, 0.4 / (0.4 + 0.6 * (1 - 0.4))),
        (Geometric(0.3), Bernoulli(0.5)) =>
            Geometric(0.3 / (0.3 + 0.5 * (1 - 0.3))),
    )
    for ((count, summand), ref) in pairs
        d = compound(count, summand)
        @test evaluation_path(d) === :analytic
        @test _maybe_analytic(d) == ref
        test_analytic_skips_quadrature(d; x = 1)

        # The forced recursion agrees with the closed form, and both with
        # an independent brute-force mixture.
        dn = compound(count, summand; method = NumericSolver())
        @test evaluation_path(dn) === :numeric
        @test _maybe_analytic(dn) === nothing
        g = brute_pmf(count, summand, 25)
        for k in 0:25
            @test pdf(dn, k) ≈ pdf(ref, k) atol = 1.0e-12
            @test pdf(dn, k) ≈ g[k + 1] atol = 1.0e-12
            @test cdf(dn, k) ≈ cdf(ref, k) atol = 1.0e-12
            @test logpdf(d, k) == logpdf(ref, k)
        end
    end
end

@testitem "Compound thinning at the survival endpoints" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # `q = 0` thins every offspring away (a point mass at zero) and `q = 1`
    # keeps the count unchanged.
    for count in (
            NegativeBinomial(0.5, 0.2),
            NegativeBinomial(3.0, 0.4),
            Geometric(0.3),
        )
        none = compound(count, Bernoulli(0.0))
        @test evaluation_path(none) === :analytic
        @test pdf(none, 0) == 1.0
        @test pdf(none, 1) == 0.0
        @test cdf(none, 0) == 1.0
        @test mean(none) == 0.0

        all_kept = compound(count, Bernoulli(1.0))
        for k in 0:6
            @test pdf(all_kept, k) ≈ pdf(count, k) atol = 1.0e-14
        end
        @test mean(all_kept) ≈ mean(count)
    end
end

@testitem "Compound continuous route is the exact n-fold mixture" begin
    using ConvolvedDistributions: evaluation_path, is_exact
    using Distributions, Random, Statistics

    count = Poisson(3.0)
    summand = Gamma(2.0, 1.0)
    d = compound(count, summand)
    @test evaluation_path(d) === :numeric
    @test is_exact(d)

    # The atom at zero: carried by the CDF, returned by `pdf` at zero.
    p0 = pdf(count, 0)
    @test pdf(d, 0.0) == p0
    @test logpdf(d, 0.0) == log(p0)
    @test cdf(d, 0.0) == p0
    @test cdf(d, -1.0) == 0.0
    @test pdf(d, -1.0) == 0.0

    # Term-by-term against the mixture written out by hand.
    for z in (0.5, 2.0, 5.0, 12.0)
        f = sum(pdf(count, n) * pdf(Gamma(2.0 * n, 1.0), z) for n in 1:80)
        F = p0 + sum(pdf(count, n) * cdf(Gamma(2.0 * n, 1.0), z) for n in 1:80)
        @test pdf(d, z) ≈ f atol = 1.0e-12
        @test cdf(d, z) ≈ F atol = 1.0e-12
    end

    # Density plus atom integrates to one (midpoint rule on a fine grid).
    dz = 0.01
    grid = (dz / 2):dz:80.0
    @test sum(pdf(d, z) for z in grid) * dz + p0 ≈ 1.0 atol = 1.0e-5

    # CDF against a Monte Carlo ECDF.
    rng = MersenneTwister(7)
    draws = rand(rng, d, 400_000)
    @test mean(iszero, draws) ≈ p0 atol = 2.0e-3
    for z in (0.5, 2.0, 5.0, 12.0)
        @test cdf(d, z) ≈ mean(draws .<= z) atol = 5.0e-3
    end

    # An Exponential summand folds to a Gamma too.
    de = compound(Poisson(2.0), Exponential(1.5))
    @test pdf(de, 1.0) ≈
        sum(pdf(Poisson(2.0), n) * pdf(Gamma(n, 1.5), 1.0) for n in 1:60)
end

@testitem "Compound continuous route is accurate far into both tails" begin
    using Distributions
    counts = (Poisson(1.0), NegativeBinomial(2.0, 0.3), Binomial(6, 0.4))
    summands = (
        (Exponential(1.0), n -> Gamma(n, 1.0)),
        (Gamma(0.5, 2.0), n -> Gamma(0.5n, 2.0)),
    )
    for N in counts, (X, power) in summands
        mixture(f) = sum(n -> pdf(N, n) * f(power(n)), 1:1000)
        d = compound(N, X)
        for z in (1.0e-6, 0.5, 5.0, 60.0, 200.0)
            @test pdf(d, z) ≈ mixture(law -> pdf(law, z))
            @test cdf(d, z) ≈ pdf(N, 0) + mixture(law -> cdf(law, z))
            survival = mixture(law -> ccdf(law, z))
            @test ccdf(d, z) ≈ survival
            @test logccdf(d, z) ≈ log(survival)
        end
    end
end

@testitem "a random sum between whole numbers and far out" begin
    using Distributions

    counted = compound(Poisson(3.0), Poisson(2.0))
    @test pdf(counted, 2.5) == 0.0
    @test logpdf(counted, 2.5) == -Inf
    @test cdf(counted, 2.5) == cdf(counted, 2)

    # A sum of counts gives one far out. One with a density leaves out the
    # largest counts.
    measured = compound(Poisson(3.0), Gamma(2.0, 1.0))
    for (d, atol) in ((counted, 0.0), (measured, 1.0e-7))
        @test cdf(d, 1.0e10) ≈ 1.0 atol = atol
        @test pdf(d, 1.0e10) == 0.0
        @test cdf(d, Inf) == 1.0
    end
end

@testitem "a quantile below the mass at zero is zero" begin
    using Distributions

    count = Poisson(3.0)
    d = compound(count, Gamma(2.0, 1.0))
    at_zero = pdf(count, 0)
    @test quantile(d, at_zero / 2) == quantile(d, at_zero) == 0.0

    # Drawing from a truncated law takes a quantile of the law inside.
    cut = truncated(d, 1.0, 8.0)
    @test cdf(cut, quantile(cut, 0.5)) ≈ 0.5 atol = 1.0e-9
    @test rand(cut) isa Real
end

@testitem "Compound pgf composes count and summand" begin
    using ConvolvedDistributions: pgf
    using Distributions

    d = compound(Poisson(3.0), Poisson(2.0))
    for s in (-0.5, 0.0, 0.5, 1.0)
        @test pgf(d, s) ≈ pgf(Poisson(3.0), pgf(Poisson(2.0), s))
    end
    dn = compound(NegativeBinomial(3.0, 0.4), Geometric(0.3))
    @test pgf(dn, 0.5) ≈
        pgf(NegativeBinomial(3.0, 0.4), pgf(Geometric(0.3), 0.5))

    # The thinning identity through the pgf.
    dt = compound(Poisson(2.0), Bernoulli(0.3))
    @test pgf(dt, 0.5) ≈ pgf(Poisson(0.6), 0.5)

    # A nested compound composes again.
    outer = compound(Poisson(1.5), d)
    @test pgf(outer, 0.7) ≈ pgf(Poisson(1.5), pgf(d, 0.7))

    # A continuous summand has no pgf.
    err = @test_throws ArgumentError pgf(
        compound(Poisson(3.0), Gamma(2.0, 1.0)), 0.5
    )
    @test occursin("Gamma", err.value.msg)
end

@testitem "Compound nested in another combination" setup = [CompoundBrute] begin
    using Distributions, Random, Statistics

    # A Discrete compound inside the exact lattice fold of a Convolved:
    # compare with the brute-force pmf convolved once more by hand.
    inner = compound(Poisson(3.0), Poisson(2.0))
    d = convolved(inner, Poisson(1.0))
    @test Distributions.value_support(typeof(d)) === Discrete
    g = brute_pmf(Poisson(3.0), Poisson(2.0), 40)
    for z in 0:25
        ref = sum(g[j + 1] * pdf(Poisson(1.0), z - j) for j in 0:z)
        @test pdf(d, z) ≈ ref atol = 1.0e-10
    end
    # And as the discrete side of a mixed fold.
    dm = convolved(inner, Normal(0.0, 1.0))
    @test isfinite(cdf(dm, 3.0))
    ref_cdf = sum(g[j + 1] * cdf(Normal(0.0, 1.0), 3.0 - j) for j in 0:40)
    @test cdf(dm, 3.0) ≈ ref_cdf atol = 1.0e-6

    # A Continuous compound carrying the atom cannot be the integration
    # component of an outer quadrature: it throws, naming the situation.
    bad = convolved(Normal(0.0, 1.0), compound(Poisson(3.0), Gamma(2.0, 1.0)))
    err = try
        cdf(bad, 2.0)
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("Gamma", err.msg)
    @test occursin("Poisson", err.msg)
    @test occursin("mass at zero", err.msg)

    # A Continuous compound with a zero-free count nests, and matches a
    # Monte Carlo estimate of the outer sum.
    zero_free = DiscreteNonParametric([1, 2, 3], [0.3, 0.4, 0.3])
    cz = compound(zero_free, Gamma(2.0, 1.0))
    ok = convolved(Normal(0.0, 1.0), cz)
    rng = MersenneTwister(3)
    draws = [rand(rng, Normal(0.0, 1.0)) + rand(rng, cz) for _ in 1:400_000]
    for z in (1.0, 3.0, 6.0)
        @test cdf(ok, z) ≈ mean(draws .<= z) atol = 5.0e-3
    end
end

@testitem "Compound strict construction" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # Every Compound has an exact route, so `strict = true` never
    # rejects one: the closed form, the lattice recursion, and the
    # n-fold mixture all qualify, with or without a forced NumericSolver.
    @test evaluation_path(
        compound(Poisson(2.0), Bernoulli(0.3); strict = true)
    ) === :analytic
    @test compound(Poisson(3.0), Poisson(2.0); strict = true) isa Compound
    @test compound(Poisson(3.0), Gamma(2.0, 1.0); strict = true) isa Compound
    @test compound(
        Poisson(2.0), Bernoulli(0.3); method = NumericSolver(), strict = true
    ) isa Compound
end

@testitem "Compound helpers for duck-typed and power-free summands" begin
    using ConvolvedDistributions: _summand_power, _family_names,
        _window_quantile, is_exact
    using Distributions

    # A duck-typed summand with no registered `convolve_power` reads as
    # "no n-fold closed form", not as a MethodError.
    struct NoPowerSummand end
    Base.minimum(::NoPowerSummand) = 0
    Base.maximum(::NoPowerSummand) = Inf
    Base.eltype(::Type{NoPowerSummand}) = Int
    @test _summand_power(NoPowerSummand(), 2) === nothing

    # One that registers a closed form is asked through it.
    struct PowerSummand end
    function ConvolvedDistributions.convolve_power(::PowerSummand, n::Integer)
        return Gamma(2.0 * n, 1.0)
    end
    try
        @test _summand_power(PowerSummand(), 3) == Gamma(6.0, 1.0)
    finally
        # The method lives on the shared generic in ConvolvedDistributions,
        # so it outlives this testitem's module unless removed.
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.convolve_power,
                    Tuple{PowerSummand, Integer}
                )
            )
        )
    end

    # Both routes are exact, and the strict-construction error names the
    # component families in count-then-summand order.
    continuous = compound(Poisson(3.0), Gamma(2.0, 1.0))
    @test is_exact(continuous)
    @test is_exact(compound(Poisson(3.0), Poisson(2.0)))
    @test _family_names(continuous) == (:Poisson, :Gamma)

    # The composite window quantile of a lattice compound whose summand
    # has no `convolve_power` form falls back to `n` times the summand's
    # own window quantile, `n` the count's; a count that puts the window
    # below one summand returns zero.
    atoms = DiscreteNonParametric([1, 2], [0.5, 0.5])
    d = compound(Poisson(3.0), atoms)
    n = round(Int, _window_quantile(Poisson(3.0), 0.9))
    @test n >= 1
    @test _window_quantile(d, 0.9) == n * _window_quantile(atoms, 0.9)
    @test _window_quantile(compound(Poisson(1.0e-3), atoms), 0.5) == 0.0
end

@testitem "a mixture of counts is a count" begin
    using Distributions

    groups = MixtureModel([Poisson(2.0), Poisson(8.0)], [0.4, 0.6])
    seen = compound(groups, Bernoulli(0.3))
    expected = MixtureModel([Poisson(0.6), Poisson(2.4)], [0.4, 0.6])
    ks = 0:12
    @test pdf(seen, ks) ≈ pdf.(expected, ks) rtol = 1.0e-7
    @test cdf(seen, ks) ≈ cdf.(expected, ks) rtol = 1.0e-7
end

@testitem "loglikelihood of a batch is the sum of its logpdf" begin
    using Distributions

    for (d, xs) in (
            (compound(Poisson(3.0), Geometric(0.4)), [4, 0, 9, 4]),
            (compound(Poisson(3.0), Gamma(2.0, 1.0)), [4.0, 0.0, 9.5]),
            (convolved(Gamma(2.0, 1.0), LogNormal(1.0, 0.5)), [4.0, 1.0]),
            (convolved(Poisson(2.0), Geometric(0.4)), 0:5),
        )
        @test loglikelihood(d, xs) == sum(logpdf(d, xs))
        @test loglikelihood(d, xs) ≈ sum(x -> logpdf(d, x), xs)
        @test loglikelihood(d, xs[1:0]) == 0
    end
end
