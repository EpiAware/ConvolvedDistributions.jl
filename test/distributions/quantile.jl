@testitem "Convolved quantile inverts cdf" begin
    using Distributions

    # Numeric path: quantile is the cdf inverse.
    d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        q = quantile(d, p)
        @test cdf(d, q) ≈ p atol = 1.0e-9
    end
    @test quantile(d, 0.0) == minimum(d)
    @test quantile(d, 1.0) == maximum(d)

    # Analytic path agrees with the convolved reference quantile.
    a = Normal(1.0, 2.0)
    b = Normal(-0.5, 1.5)
    da = convolved(a, b)
    ref = convolve(a, b)
    for p in (0.05, 0.2, 0.5, 0.8, 0.95)
        @test quantile(da, p) ≈ quantile(ref, p) atol = 1.0e-8
    end

    # NumericSolver forced on an analytic pair still inverts to the same
    # quantile as the closed form.
    dn = convolved(a, b; method = NumericSolver())
    for p in (0.2, 0.5, 0.8)
        @test quantile(dn, p) ≈ quantile(ref, p) atol = 1.0e-8
    end
end

@testitem "Convolved discrete quantile is exact" begin
    using Distributions

    d = convolved(Poisson(3.0), Geometric(0.4))
    @test quantile(d, 0.0) === minimum(d)
    @test quantile(d, 0.0) isa Int
    # Unbounded above: p = 1 returns the bound itself.
    @test quantile(d, 1.0) === maximum(d)

    for p in (0.05, 0.1, 0.3, 0.5, 0.7, 0.9, 0.99)
        q = quantile(d, p)
        @test q isa Int
        # Brute-force cumulative-sum check: q is the smallest lattice
        # point whose cdf reaches p.
        @test cdf(d, q - 1) < p <= cdf(d, q)
    end

    # Bounded discrete case: p = 1 lands exactly on the finite maximum.
    db = convolved(Binomial(5, 0.3), Binomial(4, 0.6))
    @test quantile(db, 0.0) === minimum(db)
    @test quantile(db, 1.0) === maximum(db)
    for p in (0.1, 0.5, 0.9)
        q = quantile(db, p)
        @test q isa Int
        @test cdf(db, q - 1) < p <= cdf(db, q)
    end

    @test_throws ArgumentError quantile(d, -0.1)
    @test_throws ArgumentError quantile(d, 1.1)
    @test_throws ArgumentError quantile(d, NaN)
end

@testitem "Difference quantile inverts cdf" begin
    using Distributions

    # Analytic path: Normal - Normal has the closed form
    # Normal(μx - μy, sqrt(σx² + σy²)).
    x = Normal(5.0, 1.5)
    y = Normal(2.0, 2.0)
    d = difference(x, y)
    ref = Normal(3.0, sqrt(1.5^2 + 2.0^2))
    for p in (0.05, 0.2, 0.5, 0.8, 0.95)
        @test quantile(d, p) ≈ quantile(ref, p) atol = 1.0e-8
    end

    # Median of a symmetric difference is 0. The analytic path inverts a
    # closed-form cdf, so only solver precision remains (1e-6); the
    # numeric path stacks quadrature error on the inversion, hence the
    # looser 1e-3.
    dsym = difference(Normal(1.0, 1.0), Normal(1.0, 1.0))
    @test quantile(dsym, 0.5) ≈ 0.0 atol = 1.0e-6
    dsymn = difference(Gamma(2.0, 1.5), Gamma(2.0, 1.5))
    @test quantile(dsymn, 0.5) ≈ 0.0 atol = 1.0e-9

    # Numeric path: quantile round-trips through the quadrature cdf.
    dn = difference(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        q = quantile(dn, p)
        @test cdf(dn, q) ≈ p atol = 1.0e-9
    end
end

@testitem "Difference discrete quantile is exact" begin
    using Distributions

    dd = difference(DiscreteUniform(1, 5), DiscreteUniform(0, 3))
    @test quantile(dd, 0.0) === minimum(dd)
    @test quantile(dd, 1.0) === maximum(dd)
    for p in (0.1, 0.3, 0.5, 0.7, 0.9)
        q = quantile(dd, p)
        @test q isa Int
        @test cdf(dd, q - 1) < p <= cdf(dd, q)
    end

    # Unbounded-below case: the subtrahend is unbounded above, so
    # `minimum(dd)` is `-Inf` and an interior `p` has no lattice point
    # to start an upward scan from. `p = 0`/`p = 1` stay exact either
    # way -- only `p = 0` exercises the non-finite return here since
    # `maximum` is finite for this pair.
    du = difference(Binomial(10, 0.5), Poisson(5.0))
    @test isinf(minimum(du))
    @test quantile(du, 0.0) === minimum(du)
    @test quantile(du, 1.0) === maximum(du)
    @test quantile(du, 1.0) isa Int

    @test_throws ArgumentError quantile(dd, -0.1)
    @test_throws ArgumentError quantile(dd, 1.1)
    @test_throws ArgumentError quantile(dd, NaN)
end

@testitem "A quantile of counts ends for a level next to one" begin
    using Distributions
    d = convolved(Poisson(5.0), Geometric(0.3))
    p = prevfloat(1.0)
    q = quantile(d, p)
    @test q isa Int
    @test ccdf(d, q) <= 1 - p < ccdf(d, q - 1)
    @test quantile(d, 1.0) == Inf
end

@testitem "Difference quantile on a lattice unbounded on both sides" begin
    using Distributions

    dd = difference(Poisson(30.0), Poisson(20.0))
    @test isinf(minimum(dd)) && isinf(maximum(dd))
    for p in (1.0e-6, 0.05, 0.3, 0.5, 0.7, 0.95, 1 - 1.0e-6)
        q = quantile(dd, p)
        @test q isa Int
        @test cdf(dd, q - 1) < p <= cdf(dd, q)
    end
end

@testitem "Product quantile inverts cdf" begin
    using Distributions

    # Analytic path: LogNormal * LogNormal has the closed form
    # LogNormal(μx + μy, sqrt(σx² + σy²)).
    x = LogNormal(0.5, 0.4)
    y = LogNormal(1.0, 0.3)
    d = product(x, y)
    ref = LogNormal(1.5, sqrt(0.4^2 + 0.3^2))
    for p in (0.05, 0.2, 0.5, 0.8, 0.95)
        @test quantile(d, p) ≈ quantile(ref, p) atol = 1.0e-8
    end

    # Numeric path: quantile round-trips through the quadrature cdf.
    dn = product(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        q = quantile(dn, p)
        @test cdf(dn, q) ≈ p atol = 1.0e-9
    end

    # Singular multiplier density (Gamma shape < 1): a biased cdf would
    # self-consistently pass a round-trip, so check the median against
    # fixed-seed Monte Carlo (SE ~ 1.4e-3; the pre-survival-form cdf
    # bias of ~1e-2 shifted the median by ~1.9e-2 and fails 8e-3).
    using Random, Statistics
    rng = MersenneTwister(2024)
    xs = LogNormal(0.5, 0.4)
    ys = Gamma(0.5, 1.0)
    ds = product(xs, ys)
    samples = [rand(rng, xs) * rand(rng, ys) for _ in 1:400_000]
    @test quantile(ds, 0.5) ≈ Statistics.quantile(samples, 0.5) atol = 8.0e-3
    for p in (0.25, 0.5, 0.75)
        @test cdf(ds, quantile(ds, p)) ≈ p atol = 1.0e-9
    end

    # Bounded supports: p = 0 / 1 return the support ends exactly.
    dp = product(Uniform(1.0, 2.0), Uniform(3.0, 4.0))
    @test quantile(dp, 0.0) == 3.0
    @test quantile(dp, 1.0) == 8.0
    for p in (0.25, 0.5, 0.75)
        @test cdf(dp, quantile(dp, p)) ≈ p atol = 1.0e-9
    end
    @test_throws ArgumentError quantile(dp, -0.1)
    @test_throws ArgumentError quantile(dp, 1.1)
end

@testitem "Product discrete quantile is exact" begin
    using Distributions

    dp = product(DiscreteUniform(1, 3), DiscreteUniform(1, 4))
    @test quantile(dp, 0.0) === minimum(dp)
    @test quantile(dp, 1.0) === maximum(dp)
    for p in (0.1, 0.3, 0.5, 0.7, 0.9)
        q = quantile(dp, p)
        @test q isa Int
        @test cdf(dp, q - 1) < p <= cdf(dp, q)
    end

    @test_throws ArgumentError quantile(dp, -0.1)
    @test_throws ArgumentError quantile(dp, 1.1)
    @test_throws ArgumentError quantile(dp, NaN)
end

@testitem "Ratio quantile inverts cdf" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # Analytic path: Gamma / Gamma has the closed form
    # (θx / θy) * BetaPrime(αx, αy).
    x = Gamma(2.0, 1.5)
    y = Gamma(3.0, 0.5)
    d = ratio(x, y)
    ref = 3.0 * BetaPrime(2.0, 3.0)
    for p in (0.1, 0.5, 0.9)
        @test quantile(d, p) ≈ quantile(ref, p) atol = 1.0e-8
    end

    # Numeric path: quantile round-trips through the quadrature cdf.
    dn = ratio(Gamma(3.0, 1.0), LogNormal(0.2, 0.3))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        q = quantile(dn, p)
        @test cdf(dn, q) ≈ p atol = 1.0e-9
    end

    # A denominator that crosses zero, with no registered `ratio_pair`.
    dc = ratio(Normal(0.0, 2.0), Logistic(0.0, 1.0))
    @test evaluation_path(dc) == :numeric
    for p in (0.25, 0.5, 0.75)
        q = quantile(dc, p)
        @test cdf(dc, q) ≈ p atol = 1.0e-9
    end

    # rand on a truncated Ratio routes through the base quantile.
    td = truncated(dn, 1.0, 8.0)
    q = quantile(td, 0.5)
    @test cdf(td, q) ≈ 0.5 atol = 1.0e-9
    @test rand(td) isa Real
end

@testitem "Quantile is accurate in far tails" begin
    using Distributions

    # `q` itself against closed forms.

    # Analytic path: LogNormal * LogNormal has the closed form
    # LogNormal(μx + μy, sqrt(σx² + σy²)).
    x = LogNormal(0.5, 0.4)
    y = LogNormal(1.0, 0.3)
    dp = product(x, y)
    refp = LogNormal(1.5, sqrt(0.4^2 + 0.3^2))
    for p in (0.001, 0.01, 0.99, 0.999)
        @test quantile(dp, p) ≈ quantile(refp, p) rtol = 1.0e-8
    end

    # Numeric path: an analytic Normal pair forced through NumericSolver
    # against the closed-form convolution.
    a = Normal(1.0, 2.0)
    b = Normal(-0.5, 1.5)
    dn = convolved(a, b; method = NumericSolver())
    refn = convolve(a, b)
    for p in (0.001, 0.01, 0.99, 0.999)
        @test quantile(dn, p) ≈ quantile(refn, p) rtol = 1.0e-8
    end

    # Difference support is all of R, so the lower tail sits at negative
    # q; Normal - Normal has the closed form
    # Normal(μx - μy, sqrt(σx² + σy²)).
    dd = difference(Normal(5.0, 1.5), Normal(2.0, 2.0))
    refd = Normal(3.0, sqrt(1.5^2 + 2.0^2))
    for p in (0.001, 0.01, 0.99, 0.999)
        @test quantile(dd, p) ≈ quantile(refd, p) rtol = 1.0e-8
    end
end

@testitem "Quantile boundary and argument validation" begin
    using Distributions

    # Bounded supports: p = 0 / 1 return the support ends exactly.
    du = convolved(Uniform(0.0, 1.0), Uniform(0.0, 2.0))
    @test quantile(du, 0.0) == 0.0
    @test quantile(du, 1.0) == 3.0

    dd = difference(Uniform(0.0, 1.0), Uniform(0.0, 2.0))
    @test quantile(dd, 0.0) == -2.0
    @test quantile(dd, 1.0) == 1.0

    # Interior quantiles of the bounded cases round-trip too.
    for p in (0.25, 0.5, 0.75)
        @test cdf(du, quantile(du, p)) ≈ p atol = 1.0e-9
        @test cdf(dd, quantile(dd, p)) ≈ p atol = 1.0e-9
    end

    # Out-of-range probabilities throw for both distributions.
    for d in (du, dd)
        @test_throws ArgumentError quantile(d, -0.1)
        @test_throws ArgumentError quantile(d, 1.1)
        @test_throws ArgumentError quantile(d, NaN)
    end
end

@testitem "Numeric-arm quantile rejects a bad p with ArgumentError" begin
    # `Uniform`'s own `quantile` never throws for an out-of-range `p` (it
    # just extrapolates linearly), so the boundary tests above -- which
    # all use Uniform components -- never meet a component that would
    # throw its own error first. `Gamma`'s own `quantile` DOES throw (a
    # `log` domain error, or an internal `p + q must equal one` check
    # for `NaN`), so a Gamma pair confirms that `quantile`'s
    # `_validate_quantile_p` runs first and the documented
    # `ArgumentError` surfaces instead. All three pairs below reach the
    # numeric arm, since the unequal Gamma scales leave `convolve_pair`
    # unresolved and neither a difference nor a product of Gammas names
    # a distribution. A Gamma/Gamma ratio does resolve, so it is covered
    # in the Distributions-only testitem below instead.
    using Distributions

    dc = convolved(Gamma(2.0, 1.0), Gamma(3.0, 2.0))
    dd = difference(Gamma(2.0, 1.0), Gamma(3.0, 2.0))
    dp = product(Gamma(2.0, 1.0), Gamma(3.0, 2.0))

    for d in (dc, dd, dp), bad in (-0.1, 1.1, NaN)
        err = try
            quantile(d, bad)
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test contains(sprint(showerror, err), "p must be in [0, 1]")
    end
end

@testitem "Analytic quantile pairs use the closed form" begin
    # `==`, not `≈`: a search would not land on the exact bit pattern.
    using ConvolvedDistributions: Convolved, Difference, Product, Ratio,
        Compound, has_closed_form
    using Distributions

    pairs = (
        convolved(Normal(0.0, 1.0), Normal(1.0, 2.0)) =>
            convolve(Normal(0.0, 1.0), Normal(1.0, 2.0)),
        difference(Normal(1.0, 2.0), Normal(3.0, 4.0)) =>
            Normal(1.0 - 3.0, sqrt(2.0^2 + 4.0^2)),
        product(LogNormal(0.5, 0.4), LogNormal(1.0, 0.3)) =>
            LogNormal(0.5 + 1.0, sqrt(0.4^2 + 0.3^2)),
        ratio(Gamma(2.0, 1.0), Gamma(3.0, 2.0)) =>
            (1.0 / 2.0) * BetaPrime(2.0, 3.0),
        ratio(Normal(0.0, 2.0), Normal(0.0, 0.5)) => Cauchy(0.0, 4.0),
        ratio(Chisq(4.0), Chisq(6.0)) => (4.0 / 6.0) * FDist(4.0, 6.0),
        # A Discrete-typed Compound answers through the exact lattice
        # scan over its closed-form pmf, landing on the same integer as
        # the thinned family's own quantile.
        compound(Poisson(2.0), Bernoulli(0.3)) => Poisson(0.6),
        compound(Binomial(10, 0.4), Bernoulli(0.5)) => Binomial(10, 0.2),
    )

    for (d, ref) in pairs
        @test has_closed_form(d)
        for p in (0.1, 0.25, 0.5, 0.75, 0.9)
            @test quantile(d, p) == quantile(ref, p)
        end
    end

    # `_validate_quantile_p` runs before either arm, so an out-of-range
    # or `NaN` `p` gives the documented `ArgumentError` rather than the
    # resolved distribution's own family-specific error.
    for (d, _) in pairs, bad in (-0.1, 1.1, NaN)
        err = try
            quantile(d, bad)
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test contains(sprint(showerror, err), "p must be in [0, 1]")
    end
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

@testitem "Numeric quantiles invert the cdf in both tails" begin
    using Distributions

    laws = (
        convolved(LogNormal(1.5, 0.75), Uniform(0.0, 1.0)),
        convolved(Normal(0.0, 1.0), Uniform(0.0, 1.0)),
        convolved(Gamma(0.2, 1.0), LogNormal(0.0, 1.0)),
        difference(Gamma(2.0, 1.0), Weibull(0.5, 1.0)),
        product(Gamma(0.5, 1.0), LogNormal(0.0, 2.0)),
        ratio(Gamma(2.0, 1.0), LogNormal(0.0, 1.0)),
    )
    for d in laws, p in (1.0e-6, 0.01, 0.25, 0.5, 0.9, 0.999, 1 - 1.0e-9)
        q = quantile(d, p)
        @test cdf(d, q) ≈ p rtol = 1.0e-8
        @test ccdf(d, q) ≈ 1 - p rtol = 1.0e-6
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

    # Works directly on any UnivariateDistribution, not only the
    # Convolved/Difference/Product family -- this is the shared entry
    # point other EpiAware packages reuse instead of their own copy of
    # the same solve (#112).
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
