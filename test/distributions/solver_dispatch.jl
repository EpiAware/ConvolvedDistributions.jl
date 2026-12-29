# How a solver method picks a route. The closed forms it can pick are tested
# elsewhere, such as in uniform_window.jl.

@testitem "a pair's own method is used, unless quadrature is asked for" begin
    using Distributions
    using ConvolvedDistributions: ConvolvedDistributions, Compound, Convolved,
        Difference, Product, Ratio

    # `Exponential(1)` and `Poisson(2)` under types of their own, so that only
    # the methods below match them.
    struct OwnDelay <: ContinuousUnivariateDistribution end
    struct OwnCount <: DiscreteUnivariateDistribution end
    for (Own, law) in ((OwnDelay, Exponential(1.0)), (OwnCount, Poisson(2.0)))
        @eval begin
            Base.minimum(::$Own) = minimum($law)
            Base.maximum(::$Own) = maximum($law)
            Distributions.params(::$Own) = ()
            Distributions.cdf(::$Own, x::Real) = cdf($law, x)
            Distributions.pdf(::$Own, x::Real) = pdf($law, x)
            Distributions.quantile(::$Own, p::Real) = quantile($law, p)
        end
    end

    # A value the numeric route cannot give, to show which one ran.
    const OWN_VALUE = 0.12345
    delay = (OwnDelay, Uniform)
    for (T, pair) in (
            (Convolved, delay), (Convolved, reverse(delay)),
            (Difference, delay), (Product, delay), (Ratio, delay),
            (Compound, (Poisson, OwnCount)),
        )
        @eval ConvolvedDistributions.convolved_cdf(
            ::$T, ::Tuple{$(pair...)}, x::Real, ::AnalyticalSolver
        ) = OWN_VALUE
    end

    window = Uniform(0.5, 1.0)
    for (build, own, same) in (
            (convolved, (OwnDelay(), window), (Exponential(1.0), window)),
            (convolved, (window, OwnDelay()), (window, Exponential(1.0))),
            (difference, (OwnDelay(), window), (Exponential(1.0), window)),
            (product, (OwnDelay(), window), (Exponential(1.0), window)),
            (ratio, (OwnDelay(), window), (Exponential(1.0), window)),
            (
                compound, (Poisson(3.0), OwnCount()),
                (Poisson(3.0), Poisson(2.0)),
            ),
        )
        @test cdf(build(own...), 2.0) == OWN_VALUE
        method = NumericSolver()
        @test cdf(build(own...; method), 2.0) ≈
            cdf(build(same...; method), 2.0) rtol = 1.0e-10
    end
end

@testitem "a method for a pair comes before the law the pair combines to" begin
    using Distributions
    using ConvolvedDistributions: ConvolvedDistributions, Difference, Ratio

    # A pair with a closed form of both kinds, for a difference and for a ratio.
    struct Counted <: ContinuousUnivariateDistribution end
    Base.minimum(::Counted) = 0.0
    Base.maximum(::Counted) = Inf
    Distributions.params(::Counted) = ()
    Distributions.pdf(::Counted, x::Real) = pdf(Exponential(1.0), x)
    Distributions.cdf(::Counted, x::Real) = cdf(Exponential(1.0), x)
    const BOTH = Tuple{Counted, Counted}
    for (T, pair) in ((Difference, :difference_pair), (Ratio, :ratio_pair))
        @eval begin
            ConvolvedDistributions.$pair(::Counted, ::Counted) = Laplace()
            ConvolvedDistributions.convolved_cdf(
                ::$T, ::BOTH, x::Real, ::AnalyticalSolver
            ) = 0.12345
        end
    end
    for combine in (difference, ratio)
        d = combine(Counted(), Counted())
        @test cdf(d, 1.5) == 0.12345
        @test cdf(d, [1.5, 2.0]) == [0.12345, 0.12345]
        # The other quantities still come from the law.
        @test pdf(d, 1.5) == pdf(Laplace(), 1.5)
        @test quantile(d, 0.7) == quantile(Laplace(), 0.7)
    end
end

@testitem "a solver with no method errors for every quantity" begin
    using Distributions
    using ConvolvedDistributions: AbstractSolverMethod, Compound, Convolved,
        Difference, Product, Ratio

    struct NoSuchSolver <: AbstractSolverMethod end
    solver = NoSuchSolver()
    pair = (Gamma(2.0, 1.0), Uniform(0.0, 1.0))
    counted = (Poisson(3.0), Gamma(2.0, 1.0))
    random_sum = Compound(counted...; method = solver)
    vector = (:cdf, :pdf, :logpdf)
    generic(q) = getfield(ConvolvedDistributions, Symbol(:convolved_, q))
    for (law, d, parts, batches) in (
            ("Convolved", Convolved(pair; method = solver), pair, vector),
            ("Difference", Difference(pair...; method = solver), pair, ()),
            ("Product", Product(pair...; method = solver), pair, ()),
            ("Ratio", Ratio(pair...; method = solver), pair, ()),
            ("Compound", random_sum, counted, vector),
        )
        for q in (:cdf, :logcdf, :ccdf, :logccdf, :pdf, :logpdf, :quantile)
            @test_throws "convolved_$q not implemented for a $law" generic(q)(
                d, parts, 0.5, solver
            )
        end
        for q in batches
            @test_throws "convolved_$q not implemented for a $law" generic(q)(
                d, parts, [0.5, 1.0], solver
            )
        end
    end
end

@testitem "the quantile of a closed-form pair is the closed form's own" begin
    using Distributions

    # `==`, as a search would not land on the same number.
    gamma, exponential = Gamma(2.0, 1.5), Exponential(2.0)
    flip = Bernoulli(0.5)
    for (d, law) in (
                (
                    convolved(Normal(1.0, 2.0), Normal(3.0, 4.0)),
                    Normal(4.0, sqrt(20.0)),
                ),
                (convolved(gamma, Gamma(3.0, 1.5)), Gamma(5.0, 1.5)),
                (convolved(exponential, exponential), Gamma(2, 2.0)),
                (
                    difference(Normal(1.0, 2.0), Normal(3.0, 4.0)),
                    Normal(-2.0, sqrt(20.0)),
                ),
                (
                    product(LogNormal(1.0, 0.5), LogNormal(0.5, 0.25)),
                    LogNormal(1.5, sqrt(0.5^2 + 0.25^2)),
                ),
                (ratio(Normal(0.0, 2.0), Normal(0.0, 4.0)), Cauchy(0.0, 0.5)),
                (ratio(Chisq(4.0), Chisq(6.0)), (4.0 / 6.0) * FDist(4.0, 6.0)),
                (ratio(gamma, Gamma(3.0, 0.5)), 3.0 * BetaPrime(2.0, 3.0)),
                (compound(Poisson(2.0), Bernoulli(0.3)), Poisson(2.0 * 0.3)),
                (compound(Binomial(10, 0.4), flip), Binomial(10, 0.2)),
            ), p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test quantile(d, p) == quantile(law, p)
    end
end

@testitem "a package can add a closed form for its own types" begin
    using Distributions
    using ConvolvedDistributions: ConvolvedDistributions, evaluation_path

    # A type with no parameters, so that dispatch cannot miss it.
    struct OwnPart <: ContinuousUnivariateDistribution end
    Base.minimum(::OwnPart) = 0.0
    Base.maximum(::OwnPart) = Inf
    Distributions.cdf(::OwnPart, x::Real) = 1 - exp(-x)
    Distributions.pdf(::OwnPart, x::Real) = exp(-x)

    const CLOSED = Exponential(5.0)
    pairs = (
        :convolve_pair => convolved, :difference_pair => difference,
        :product_pair => product, :ratio_pair => ratio,
    )
    powers = (:convolve_power => convolved, :product_power => product)
    for (hook, _) in pairs
        @eval ConvolvedDistributions.$hook(::OwnPart, ::OwnPart) = CLOSED
    end
    for (hook, _) in powers
        @eval ConvolvedDistributions.$hook(::OwnPart, k::Integer) = CLOSED
    end

    try
        for (_, build) in pairs
            d = build(OwnPart(), OwnPart())
            @test cdf(d, 2.0) == cdf(CLOSED, 2.0)
            @test evaluation_path(d) === :analytic
        end
        for (_, build) in powers
            @test build(OwnPart(), 4) === CLOSED
        end
    finally
        # The methods are on functions of the package, so they would stay for
        # the rest of the run.
        for (hook, args) in (
                [first(h) => Tuple{OwnPart, OwnPart} for h in pairs]...,
                [first(h) => Tuple{OwnPart, Integer} for h in powers]...,
            )
            generic = getfield(ConvolvedDistributions, hook)
            Base.delete_method(only(methods(generic, args)))
        end
    end
end

@testitem "any pair of a longer sum can have a closed form" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # The two that add up are not next to each other.
    d = convolved(Gamma(2.0, 1.5), Normal(0.0, 1.0), Gamma(3.0, 1.5))
    ref_gammas = convolve(Gamma(2.0, 1.5), Gamma(3.0, 1.5))
    ref = convolved(ref_gammas, Normal(0.0, 1.0); method = NumericSolver())
    for x in (0.5, 2.0, 5.0)
        @test cdf(d, x) ≈ cdf(ref, x)
        @test pdf(d, x) ≈ pdf(ref, x)
    end
    # The two that are left have no closed form.
    @test evaluation_path(d) === :numeric

    d4 = convolved(
        Gamma(1.0, 1.5), Gamma(3.0, 1.5), Gamma(2.0, 1.5), Gamma(4.0, 1.5)
    )
    @test evaluation_path(d4) === :analytic
end

@testitem "evaluation_path covers every quantity's route check" begin
    # The default asks about `pdf` and `cdf` alone. A `Gamma` through a window
    # has a closed form for all six.
    using ConvolvedDistributions: evaluation_path
    using Distributions

    analytic = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    numeric = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))

    @test evaluation_path(analytic, logpdf) === :analytic
    for f in (logcdf, ccdf, logccdf, logpdf)
        @test evaluation_path(numeric, f) === :numeric
    end
    for f in (logcdf, ccdf, logccdf)
        @test evaluation_path(analytic, f) === :analytic
    end
end

@testitem "_more_specific_pair_method answers by type, not by value" begin
    # The answer depends only on TYPES, never on the component's runtime
    # parameter values -- two `Gamma`/`Uniform` pairs with different
    # parameters must resolve identically, and a cache warmed by one pair
    # must not leak into an unrelated type combination.
    using ConvolvedDistributions: _more_specific_pair_method, convolved_pdf
    using Distributions

    m = AnalyticalSolver()
    r1 = _more_specific_pair_method(
        convolved_pdf, (Gamma(2.0, 1.5), Uniform(0.0, 2.0)), m
    )
    r2 = _more_specific_pair_method(
        convolved_pdf, (Gamma(5.0, 0.3), Uniform(-1.0, 4.0)), m
    )
    @test r1 == r2 == true

    # `Poisson + Uniform` is NOT a fair "no specific method" case here:
    # the mixed discrete/continuous lattice fold registers its own
    # `AnalyticalSolver` method for any discrete-component pair, so it is
    # more specific than the generic `Tuple` fallback too, just not a
    # closed form in the collapse sense `has_closed_form` reports.
    # `Cauchy + Weibull` has no registered pair method at all.
    r3 = _more_specific_pair_method(
        convolved_pdf, (Cauchy(0.0, 1.0), Weibull(2.0, 1.0)), m
    )
    @test r3 == false
end

@testitem "_more_specific_pair_method sees a method added later" begin
    # The cache is keyed on the world it was resolved in, not just on
    # type: a pair-specific method registered for a type combination
    # after that combination's answer was already cached must be picked
    # up on the next call, not stay invisible for the rest of the
    # session.
    using ConvolvedDistributions:
        _more_specific_pair_method, convolved_pdf, Convolved
    using Distributions

    struct _WorldInvalidationProbe <:
        Distributions.ContinuousUnivariateDistribution
    end

    m = AnalyticalSolver()
    before = _more_specific_pair_method(
        convolved_pdf, (Normal(0.0, 1.0), _WorldInvalidationProbe()), m
    )
    @test before == false

    function ConvolvedDistributions.convolved_pdf(
            ::Convolved, ::Tuple{Normal, _WorldInvalidationProbe},
            x::Real, ::AnalyticalSolver
        )
        return 0.0
    end

    after = _more_specific_pair_method(
        convolved_pdf, (Normal(0.0, 1.0), _WorldInvalidationProbe()), m
    )
    @test after == true
end

@testitem "Separate parameters that agree each keep their gradient" begin
    using Distributions
    import ForwardDiff
    using ConvolvedDistributions: convolve_pair

    # Two laws with the same scale, or success probability, sum to one law. The
    # limit as separate parameters come together is the reference.
    pairs = (
        (Gamma, 2.0, Gamma, 3.0, 2.0, 0.5),
        (Gamma, 4.0, Gamma, 1.5, 2.0, 20.0),
        (NegativeBinomial, 2.5, NegativeBinomial, 1.5, 0.3, 3),
        (Binomial, 4, Binomial, 7, 0.3, 3),
    )
    for (A, n, B, m, p, x) in pairs
        @test convolve_pair(A(n, p), B(m, p)) isa A
        logprob(q) = logpdf(convolved(A(n, q[1]), B(m, q[2])), x)
        same = ForwardDiff.gradient(logprob, [p, p])
        near = ForwardDiff.gradient(logprob, [p - 1.0e-6, p + 1.0e-6])
        @test same ≈ near rtol = 1.0e-5
    end

    waits(q) = logcdf(convolved(Exponential(q[1]), Exponential(q[2])), 1.5)
    same = ForwardDiff.gradient(waits, [2.0, 2.0])
    @test same[1] ≈ same[2]
    near = ForwardDiff.gradient(waits, [2.0 - 1.0e-6, 2.0 + 1.0e-6])
    @test same ≈ near rtol = 1.0e-5

    # Reference values by quadrature over the two components.
    delays(q) = logcdf(convolved(Gamma(0.3, q[1]), Gamma(0.5, q[2])), 0.5)
    same = ForwardDiff.gradient(delays, [2.0, 2.0])
    @test same ≈ [-0.130191, -0.216986] atol = 1.0e-6
end
