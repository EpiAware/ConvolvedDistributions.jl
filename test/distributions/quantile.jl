@testitem "a quantile inverts the cdf of a law with a density" begin
    using Distributions, Random

    # Closed forms, where a search would not land on the same number, and the
    # same laws by quadrature.
    normals = (Normal(1.0, 2.0), Normal(-0.5, 1.5))
    lognormals = (LogNormal(0.5, 0.4), LogNormal(1.0, 0.3))
    gammas = (Gamma(2.0, 1.5), Gamma(3.0, 0.5))
    levels = (0.001, 0.01, 0.2, 0.5, 0.8, 0.99, 0.999)
    for (build, parts, law) in (
                (convolved, normals, Normal(0.5, 2.5)),
                (difference, normals, Normal(1.5, 2.5)),
                (product, lognormals, LogNormal(1.5, 0.5)),
                (ratio, gammas, 3.0 * BetaPrime(2.0, 3.0)),
            ), p in levels
        @test quantile(build(parts...), p) ≈ quantile(law, p) rtol = 1.0e-14
        numeric = build(parts...; method = NumericSolver())
        @test quantile(numeric, p) ≈ quantile(law, p) rtol = 1.0e-8
    end

    heavy = LogNormal(0.0, 1.0)
    for d in (
                convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4)),
                convolved(LogNormal(1.5, 0.75), Uniform(0.0, 1.0)),
                convolved(Normal(0.0, 1.0), Uniform(0.0, 1.0)),
                convolved(Gamma(0.2, 1.0), heavy),
                convolved(Uniform(0.0, 1.0), Uniform(0.0, 2.0)),
                difference(Gamma(3.0, 1.0), LogNormal(0.2, 0.3)),
                difference(Gamma(2.0, 1.0), Weibull(0.5, 1.0)),
                difference(Uniform(0.0, 1.0), Uniform(0.0, 2.0)),
                product(Gamma(3.0, 1.0), LogNormal(0.2, 0.3)),
                product(Gamma(0.5, 1.0), LogNormal(0.0, 2.0)),
                product(Uniform(1.0, 2.0), Uniform(3.0, 4.0)),
                ratio(Gamma(2.0, 1.0), heavy),
            ), p in (1.0e-6, 0.01, 0.25, 0.5, 0.9, 0.999, 1 - 1.0e-9)
        q = quantile(d, p)
        @test cdf(d, q) ≈ p rtol = 1.0e-8
        @test ccdf(d, q) ≈ 1 - p rtol = 1.0e-6
    end
    # A sum of a random number of terms, above its mass at zero.
    d = compound(Poisson(3.0), Gamma(2.0, 1.0))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test cdf(d, quantile(d, p)) ≈ p atol = 1.0e-9
    end
    # A denominator that crosses zero.
    crossing = ratio(Normal(0.0, 2.0), Logistic(0.0, 1.0))
    for p in (0.25, 0.5, 0.75)
        @test cdf(crossing, quantile(crossing, p)) ≈ p atol = 1.0e-9
    end

    # The middle of a law that is even about zero.
    for part in (Normal(1.0, 1.0), Gamma(2.0, 1.5))
        @test quantile(difference(part, part), 0.5) ≈ 0.0 atol = 1.0e-9
    end

    # A `cdf` that is off would invert to itself, so this median is checked
    # against 400,000 draws, whose own error is about 1.4e-3.
    x, rough = LogNormal(0.5, 0.4), Gamma(0.5, 1.0)
    rng = MersenneTwister(2024)
    draws = [rand(rng, x) * rand(rng, rough) for _ in 1:400_000]
    middle = quantile(product(x, rough), 0.5)
    @test middle ≈ quantile(draws, 0.5) atol = 8.0e-3
end

@testitem "a quantile of a count is the first to reach the level" begin
    using Distributions

    dice = DiscreteUniform
    for d in (
            convolved(Poisson(3.0), Geometric(0.4)),
            convolved(Binomial(5, 0.3), Binomial(4, 0.6)),
            difference(dice(1, 5), dice(0, 3)),
            # No lowest value, so there is no point to scan up from.
            difference(Poisson(30.0), Poisson(20.0)),
            difference(Binomial(10, 0.5), Poisson(5.0)),
            product(dice(1, 3), dice(1, 4)),
            compound(Poisson(3.0), Poisson(2.0)),
            compound(Poisson(2.0), Bernoulli(0.3)),
            compound(NegativeBinomial(3.0, 0.4), Geometric(0.3)),
        )
        for p in (1.0e-6, 0.05, 0.1, 0.3, 0.5, 0.7, 0.9, 0.99, 1 - 1.0e-6)
            q = quantile(d, p)
            @test q isa Int
            @test cdf(d, q - 1) < p <= cdf(d, q)
        end
        for (p, bound) in ((0.0, minimum(d)), (1.0, maximum(d)))
            @test quantile(d, p) === bound
            @test isinf(bound) || quantile(d, p) isa Int
        end
    end

    # The level next to one, which the `cdf` rounds past.
    d = convolved(Poisson(5.0), Geometric(0.3))
    p = prevfloat(1.0)
    q = quantile(d, p)
    @test q isa Int
    @test ccdf(d, q) <= 1 - p < ccdf(d, q - 1)
end

@testitem "a quantile at the ends, and for a level that is not one" begin
    using Distributions

    # A closed form, quadrature, a count, and a bounded law of each kind. The
    # quantile of a `Gamma` or a `Beta` has its own errors, which must not show.
    x, y = Gamma(2.0, 1.0), Gamma(3.0, 2.0)
    unit = Uniform(1.0, 2.0)
    for d in (
            convolved(Normal(0.0, 1.0), Normal(1.0, 2.0)), convolved(x, y),
            convolved(unit, unit), convolved(Poisson(3.0), Geometric(0.4)),
            difference(Normal(1.0, 2.0), Normal(3.0, 4.0)), difference(x, y),
            difference(unit, unit), difference(Poisson(3.0), Poisson(2.0)),
            product(LogNormal(0.5, 0.4), LogNormal(1.0, 0.3)), product(x, y),
            product(unit, unit), product(Poisson(3.0), Poisson(2.0)),
            ratio(x, y), ratio(Normal(0.0, 2.0), Normal(0.0, 0.5)),
            ratio(Chisq(4.0), Chisq(6.0)), ratio(unit, unit),
            compound(Poisson(2.0), Bernoulli(0.3)),
            compound(Binomial(10, 0.4), Bernoulli(0.5)),
            compound(Poisson(3.0), x),
        )
        @test quantile(d, 0.0) == minimum(d)
        @test quantile(d, 1.0) == maximum(d)
        for p in (-0.1, 1.1, NaN)
            @test_throws "p must be in [0, 1]" quantile(d, p)
        end
    end
end

@testitem "cdf_bracket_quantile on each kind of support" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    # Both ends finite, one, and neither.
    for d in (
                Uniform(1.0, 3.0), Gamma(2.0, 1.5), LogNormal(0.2, 0.7),
                truncated(Normal(0.0, 1.0); upper = 1.0), Normal(-3.0, 2.0),
            ), tail in (:lower, :upper)
        for p in (1.0e-6, 0.1, 0.5, 0.9, 0.999, 1 - 1.0e-6)
            q = cdf_bracket_quantile(d, p; tail)
            @test q ≈ quantile(d, p) atol = 1.0e-8
        end
        for (p, bound) in ((0.0, minimum(d)), (1.0, maximum(d)))
            isinf(bound) && p == 0.0 && continue
            @test cdf_bracket_quantile(d, p; tail) ≈ bound atol = 1.0e-9
        end
    end

    # Where the `cdf` rounds to one, only the log survival has the answer.
    unit = Exponential(1.0)
    p = 1 - 1.0e-12
    @test cdf_bracket_quantile(unit, p; tail = :upper) ≈ -log1p(-p) rtol =
        1.0e-10
    for (d, q) in ((unit, 100.0), (Normal(), invlogccdf(Normal(), -100.0)))
        @test cdf_bracket_quantile(d, -100.0; tail = :logccdf) ≈ q rtol =
            1.0e-10
    end
    @test cdf_bracket_quantile(Normal(), -Inf; tail = :logccdf) == Inf

    # Where the `cdf` underflows, only its log has the answer.
    seen = convolved(LogNormal(1000.0, 1.0), Uniform(0.0, 1.0))
    for (d, q) in ((Normal(), -100.0), (unit, 1.0e-9), (seen, 9.99))
        @test cdf_bracket_quantile(d, logcdf(d, q); tail = :logcdf) ≈ q rtol =
            1.0e-9
    end
    @test cdf_bracket_quantile(unit, -Inf; tail = :logcdf) == 0.0
    @test cdf_bracket_quantile(unit, 0.0; tail = :logcdf) == Inf

    for (p, tail) in (
            (1.5, :lower), (-0.1, :lower), (1.5, :upper), (0.5, :logccdf),
            (0.5, :logcdf),
        )
        @test_throws DomainError cdf_bracket_quantile(Normal(), p; tail)
    end
    tail = :middle
    @test_throws ArgumentError cdf_bracket_quantile(Normal(), 0.5; tail)

    struct NoCdf end
    @test_throws MethodError cdf_bracket_quantile(NoCdf(), 0.5)
end

@testitem "Truncated Convolved/Difference sample via quantile" begin
    using Distributions
    using Random, Statistics

    rng = MersenneTwister(8675309)

    # `truncated` derives its quantile and inverse-CDF sampler from the base
    # `quantile`, so this exercises the rand path that routes through it.
    dn = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    tn = truncated(dn, 1.0, 8.0)
    for p in (0.25, 0.5, 0.75)
        q = quantile(tn, p)
        @test cdf(tn, q) ≈ p atol = 1.0e-9
    end

    # MC tolerances: at n = 50_000 the empirical-cdf standard error is
    # at most ~2.2e-3 and the sample median's is ~1e-2, so 1e-2 / 0.05
    # sit at ~5 standard errors here and in the Difference check below.
    samples = rand(rng, tn, 50_000)
    @test all(1.0 .<= samples .<= 8.0)
    for x in (2.0, 4.0, 6.0)
        @test mean(samples .<= x) ≈ cdf(tn, x) atol = 1.0e-2
    end
    @test median(samples) ≈ quantile(tn, 0.5) atol = 0.05

    # Same for a truncated Difference on the numeric path.
    dz = difference(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
    tz = truncated(dz, -2.0, 5.0)
    zs = rand(rng, tz, 50_000)
    @test all(-2.0 .<= zs .<= 5.0)
    @test median(zs) ≈ quantile(tz, 0.5) atol = 0.05
end

@testitem "cdf_bracket_quantile returns the first point that reaches p" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    # At a jump, the point of the jump.
    poisson = Poisson(4.0)
    atoms = DiscreteNonParametric([0.3, 1.7, 1.0e6], [0.2, 0.5, 0.3])
    for d in (poisson, atoms, Dirac(2.5)), p in (0.01, 0.19, 0.5, 0.69, 0.99)
        for tail in (:lower, :upper)
            @test cdf_bracket_quantile(d, p; tail) ≈ quantile(d, p)
        end
    end
    @test cdf_bracket_quantile(poisson, 0.5) === 4.0

    # Where the `cdf` is flat at `p`, the start of the flat stretch.
    gap = MixtureModel([Uniform(0.0, 1.0), Uniform(5.0, 6.0)], [0.5, 0.5])
    @test cdf_bracket_quantile(gap, 0.5) ≈ 1.0
    @test cdf_bracket_quantile(gap, 0.75) ≈ 5.5

    # Where it never reaches `p`, the upper end of the support.
    struct NeverSure end
    Distributions.cdf(::NeverSure, x::Real) = 0.6 * cdf(Exponential(1.0), x)
    Base.minimum(::NeverSure) = 0.0
    Base.maximum(::NeverSure) = Inf
    @test cdf_bracket_quantile(NeverSure(), 0.8) == Inf
    @test cdf_bracket_quantile(NeverSure(), 0.3) ≈ log(2)
end

@testitem "cdf_bracket_quantile resolves heavy tails and extreme scales" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    for d in (
            Cauchy(1.0, 1.0), Pareto(0.5, 1.0), LogNormal(0.0, 8.0),
            Gamma(0.05, 1.0), Normal(1.0e8, 1.0e-3), Exponential(1.0e-200),
            Exponential(1.0e200),
        )
        for p in (1.0e-6, 0.1, 0.5, 0.9, 1 - 1.0e-9)
            q = quantile(d, p)
            for start in (nothing, q, -3.0)
                @test cdf_bracket_quantile(d, p; start) ≈ q rtol = 1.0e-6
            end
        end
    end
end

@testitem "cdf_bracket_quantile finds a quantile at zero" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile
    for d in (Normal(0.0, 1.0), Cauchy(0.0, 3.0), Laplace(0.0, 1.0e-3))
        @test abs(cdf_bracket_quantile(d, 0.5)) < 1.0e-12
        @test abs(cdf_bracket_quantile(d, 0.5; start = 0.7)) < 1.0e-12
    end
end

@testitem "cdf_bracket_quantile needs few evaluations of a smooth cdf" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    struct Counted{D}
        d::D
        n::Base.RefValue{Int}
    end
    Distributions.cdf(c::Counted, x::Real) = (c.n[] += 1; cdf(c.d, x))
    Base.minimum(c::Counted) = minimum(c.d)
    Base.maximum(c::Counted) = maximum(c.d)
    for d in (Normal(3.0, 2.0), Gamma(2.0, 1.0), LogNormal(0.0, 1.0))
        for p in (0.01, 0.5, 0.99)
            c = Counted(d, Ref(0))
            cdf_bracket_quantile(c, p)
            @test c.n[] <= 20
        end
    end
end

@testitem "quantile_initial_guess validates p before building a guess" begin
    # `quantile_initial_guess` is a public hook, so it is called
    # directly as well as through `quantile`. Its own
    # `_validate_quantile_p` is what a direct caller meets, and it is
    # the behaviour an override is documented to preserve, so exercise
    # it without going through `quantile`. Every method builds its
    # guess from a component's `quantile(comp, p)`, and `Gamma`'s own
    # `quantile` throws for a bad `p` with a different error (a
    # `DomainError` from `log`, or a `p + q must equal one`
    # `ArgumentError` for `NaN`), so the message asserted below can only
    # come from the guard.
    using ConvolvedDistributions: quantile_initial_guess
    using Distributions

    x = Gamma(2.0, 1.0)
    y = Gamma(3.0, 2.0)
    guesses = (
        convolved(x, y), difference(x, y), product(x, y), ratio(x, y),
        compound(Poisson(2.0), x),
    )

    for d in guesses, bad in (-0.1, 1.1, NaN)
        err = try
            quantile_initial_guess(d, bad)
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test contains(sprint(showerror, err), "p must be in [0, 1]")
    end
end

@testitem "quantile_by_optimisation public API" begin
    using ConvolvedDistributions: quantile_by_optimisation
    using Distributions, Optimization, OptimizationOptimJL

    # It takes any univariate distribution, as other packages call it too.
    d = Normal(2.0, 1.5)
    for p in (0.1, 0.5, 0.9)
        q = quantile_by_optimisation(d, p, [2.0])
        @test q ≈ quantile(d, p) atol = 1.0e-4
    end

    # Boundary shortcuts return the support ends exactly.
    du = Uniform(1.0, 2.0)
    @test quantile_by_optimisation(du, 0.0, [1.5]) == 1.0
    @test quantile_by_optimisation(du, 1.0, [1.5]) == 2.0

    # `postprocess` is applied to the solved value before it is
    # returned, e.g. to snap it onto a discrete grid.
    q_raw = quantile_by_optimisation(d, 0.5, [2.0])
    q_rounded = quantile_by_optimisation(
        d, 0.5, [2.0]; postprocess = x -> round(x; digits = 1)
    )
    @test q_rounded == round(q_raw; digits = 1)

    # Out-of-range p throws, naming the offending value.
    err = try
        quantile_by_optimisation(d, 1.5, [2.0])
        nothing
    catch caught
        caught
    end
    @test err isa ArgumentError
    @test occursin("1.5", err.msg)

    # NaN p is rejected by default (check_nan = true).
    @test_throws ArgumentError quantile_by_optimisation(d, NaN, [2.0])

    # check_nan = false leaves ordinary p values unaffected; it only
    # widens what the NaN-specific check above rejects.
    @test quantile_by_optimisation(d, 0.5, [2.0]; check_nan = false) ≈
        quantile(d, 0.5) atol = 1.0e-4

    # check_nan = false with an actual NaN p skips validation, but the
    # solve has no meaningful objective and must error at the
    # convergence check rather than return a value.
    @test_throws ErrorException quantile_by_optimisation(
        d, NaN, [2.0]; check_nan = false
    )
end

@testitem "quantile_initial_guess public hook" begin
    using ConvolvedDistributions: quantile_initial_guess
    using Distributions

    p = 0.3

    # Matches the historical formula for each type.
    dcv = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    @test quantile_initial_guess(dcv, p) ==
        [sum(c -> float(quantile(c, p)), dcv.components)]

    # Difference/Product use a Normal-approximation guess from `d`'s own
    # total mean/variance, which tracks the root well for a heavy-tailed
    # or differently-scaled pair.
    ddf = difference(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    @test quantile_initial_guess(ddf, p) ==
        [mean(ddf) + std(ddf) * quantile(Normal(), p)]

    dpr = product(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    dpr_guess = mean(dpr) + std(dpr) * quantile(Normal(), p)
    @test quantile_initial_guess(dpr, p) ==
        [max(dpr_guess, nextfloat(float(minimum(dpr))))]

    drt = ratio(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    @test quantile_initial_guess(drt, p) ==
        [float(quantile(drt.x, p)) / float(quantile(drt.y, 1 - p))]

    # Compound uses the same Normal-approximation guess as
    # Difference/Product, from its own exact mean/variance, clamped
    # onto its support.
    dcp = compound(Poisson(3.0), Gamma(2.0, 1.0))
    dcp_guess = mean(dcp) + std(dcp) * quantile(Normal(), p)
    @test quantile_initial_guess(dcp, p) == [max(dcp_guess, 0.0)]
end

@testitem "quantile_by_optimisation solver and solve_kwargs" begin
    using ConvolvedDistributions: quantile_by_optimisation
    using Distributions, Optimization, OptimizationOptimJL
    # OptimizationOptimJL does not export `NelderMead`, so it is named
    # explicitly here, matching ext/ConvolvedDistributionsOptimizationExt.jl.
    using OptimizationOptimJL: Optim, NelderMead

    d = Normal(2.0, 1.5)
    p = 0.3

    # `atol`, `rtol` and `maxiters` set the tolerances and the iteration limit
    # of the solve.
    q = quantile_by_optimisation(
        d, p, [2.0]; maxiters = 500, rtol = 1.0e-6, atol = 1.0e-6
    )
    @test q ≈ quantile(d, p) atol = 1.0e-4

    # A non-default `solver` is used for the solve: NelderMead with fixed
    # (rather than adaptive) step parameters still converges.
    fixed_nm = NelderMead(parameters = Optim.FixedParameters())
    q_solver = quantile_by_optimisation(d, p, [2.0]; solver = fixed_nm)
    @test q_solver ≈ quantile(d, p) atol = 1.0e-4
end
