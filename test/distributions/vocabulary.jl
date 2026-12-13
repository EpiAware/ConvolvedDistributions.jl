@testitem "shared vocabulary fallbacks" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive,
        occurrence_probability

    d = Gamma(2.0, 1.5)
    @test occurrence_probability(d) == 1.0
    @test @inferred(occurrence_probability(d)) isa Float64
    @test get_dist(d) === d
    @test get_dist_recursive(d) === d
end

@testitem "shared vocabulary accepts downstream methods" begin
    using Distributions, Test
    import ConvolvedDistributions
    using ConvolvedDistributions: get_dist, get_dist_recursive

    struct Wrap{D}
        inner::D
    end
    ConvolvedDistributions.get_dist(w::Wrap) = w.inner
    ConvolvedDistributions.get_dist_recursive(w::Wrap) =
        get_dist_recursive(get_dist(w))
    w = Wrap(Wrap(Normal()))
    @test get_dist(w) isa Wrap
    @test get_dist_recursive(w) === Normal()
end

@testitem "shared vocabulary unwraps Distributions wrappers" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive

    g = Gamma(2.0, 1.5)
    t = truncated(g; upper = 4.0)
    tt = truncated(t; upper = 3.0)
    c = censored(g; upper = 4.0)
    p = product_distribution([Gamma(2.0, 1.5), Normal()])

    @test get_dist(t) === g
    @test get_dist(c) === g
    @test get_dist(p) == [Gamma(2.0, 1.5), Normal()]
    @test get_dist_recursive(tt) === g
    @test get_dist_recursive(truncated(c; upper = 3.5)) === g
    @test get_dist_recursive(p) == [Gamma(2.0, 1.5), Normal()]
    @test get_dist_recursive(product_distribution([t, c])) == [g, g]
    @test get_dist_recursive(g) === g
    @test @inferred(get_dist(t)) === g
    @test @inferred(get_dist_recursive(g)) === g
    @test @inferred(get_dist_recursive(t)) === g
    @test @inferred(get_dist_recursive(tt)) === g
    @test @inferred(get_dist_recursive(c)) === g
end

@testitem "shared vocabulary unwraps the combination types to their components" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive

    g = Gamma(2.0, 1.5)
    l = LogNormal(0.5, 0.5)
    t = truncated(g; upper = 4.0)

    @test get_dist(convolved(g, l)) == [g, l]
    @test get_dist(convolved(g, l, Normal())) == [g, l, Normal()]
    @test get_dist(difference(g, l)) == [g, l]
    @test get_dist(product(g, l)) == [g, l]
    @test get_dist(ratio(g, l)) == [g, l]
    @test get_dist_recursive(convolved(t, l)) == [g, l]
    @test get_dist_recursive(difference(convolved(t, l), g)) == [[g, l], g]
end

@testitem "shared vocabulary unwraps a mixed-support product distribution" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive

    p = product_distribution([Normal(), Poisson(2.0)])
    @test p isa Distributions.ProductDistribution{1, 0}
    @test get_dist(p) == [Normal(), Poisson(2.0)]
    @test get_dist_recursive(p) == [Normal(), Poisson(2.0)]

    t = truncated(Gamma(2.0, 1.5); upper = 4.0)
    q = product_distribution([t, Poisson(2.0)])
    @test get_dist_recursive(q) == [Gamma(2.0, 1.5), Poisson(2.0)]
end

@testitem "occurrence_probability of combinations is the product of the parts" begin
    using Distributions, Test
    using ConvolvedDistributions: occurrence_probability

    # A defective duck-typed component: the event occurs with probability `q`,
    # so its cdf levels off at `q`.
    struct DefectiveExp
        q::Float64
        rate::Float64
    end
    Distributions.cdf(d::DefectiveExp, t::Real) = t <= 0 ? zero(t / 1) : d.q * -expm1(-d.rate * t)
    Distributions.pdf(d::DefectiveExp, t::Real) = t < 0 ? zero(t / 1) : d.q * d.rate * exp(-d.rate * t)
    Distributions.logpdf(d::DefectiveExp, t::Real) = log(pdf(d, t))
    Base.minimum(::DefectiveExp) = 0.0
    Base.maximum(::DefectiveExp) = Inf
    ConvolvedDistributions.occurrence_probability(d::DefectiveExp) = d.q

    a = DefectiveExp(0.4, 1.0)
    b = DefectiveExp(0.5, 0.7)
    g = Gamma(2.0, 1.0)

    @test occurrence_probability(a) == 0.4
    @test occurrence_probability(convolved(g, g)) == 1.0

    d = convolved(a, g)
    @test occurrence_probability(d) ≈ 0.4
    @test cdf(d, 60.0) ≈ occurrence_probability(d) atol = 1.0e-4

    d2 = convolved(a, b, g)
    @test occurrence_probability(d2) ≈ 0.2
    @test cdf(d2, 80.0) ≈ occurrence_probability(d2) atol = 1.0e-4
end

@testitem "occurrence_probability of Difference, Product and Ratio multiplies the pair" begin
    using Distributions, Test
    using ConvolvedDistributions: occurrence_probability

    # A defective `UnivariateDistribution`: an Exponential that occurs with
    # probability `q`.
    struct DefectiveGamma <: ContinuousUnivariateDistribution
        q::Float64
        base::Gamma{Float64}
    end
    Distributions.params(d::DefectiveGamma) = (d.q, params(d.base)...)
    Distributions.cdf(d::DefectiveGamma, t::Real) = d.q * cdf(d.base, t)
    Distributions.pdf(d::DefectiveGamma, t::Real) = d.q * pdf(d.base, t)
    Distributions.logpdf(d::DefectiveGamma, t::Real) = log(d.q) + logpdf(d.base, t)
    Base.minimum(d::DefectiveGamma) = minimum(d.base)
    Base.maximum(d::DefectiveGamma) = maximum(d.base)
    Distributions.insupport(d::DefectiveGamma, t::Real) = insupport(d.base, t)
    ConvolvedDistributions.occurrence_probability(d::DefectiveGamma) = d.q

    x = DefectiveGamma(0.6, Gamma(2.0, 1.0))
    y = Gamma(3.0, 1.0)
    @test occurrence_probability(difference(x, y)) ≈ 0.6
    @test occurrence_probability(product(x, y)) ≈ 0.6
    @test occurrence_probability(ratio(x, y)) ≈ 0.6
    @test occurrence_probability(product(x, DefectiveGamma(0.5, y))) ≈ 0.3
    @test occurrence_probability(difference(y, y)) == 1.0
end

@testitem "_has_own_quantile is cheap, inferred and follows later definitions" begin
    using Distributions, Test
    using ConvolvedDistributions: _has_own_quantile

    struct LateQuantile end
    @test !_has_own_quantile(LateQuantile(), 0.5)
    Distributions.quantile(::LateQuantile, p::Real) = p
    @test _has_own_quantile(LateQuantile(), 0.5)
    @test (@inferred _has_own_quantile(LateQuantile(), 0.5)) isa Bool
end

@testitem "_has_own_quantile is safe to call from many tasks at once" begin
    using Distributions, Test
    using ConvolvedDistributions: _has_own_quantile

    struct ThreadedOwn end
    struct ThreadedBare end
    Distributions.quantile(::ThreadedOwn, p::Real) = p

    results = fetch.(
        [
            Threads.@spawn(
                [
                    (_has_own_quantile(ThreadedOwn(), 0.5), _has_own_quantile(ThreadedBare(), 0.5))
                        for _ in 1:2000
                ]
            ) for _ in 1:8
        ]
    )
    @test all(all(==((true, false)), r) for r in results)
end

@testitem "A defective UnivariateDistribution gets a window at the conditional quantile" begin
    using Distributions, Test
    import ConvolvedDistributions: _window_quantile, occurrence_probability

    # Like a gated law: the cdf reaches only `q`, and `quantile` throws an
    # `ArgumentError` for a level above that mass. Real parameters only, so
    # `primal_distribution` can rebuild it.
    struct GatedGamma <: ContinuousUnivariateDistribution
        q::Float64
        shape::Float64
        scale::Float64
    end
    base(d::GatedGamma) = Gamma(d.shape, d.scale)
    Distributions.params(d::GatedGamma) = (d.q, d.shape, d.scale)
    Distributions.cdf(d::GatedGamma, t::Real) = d.q * cdf(base(d), t)
    Distributions.pdf(d::GatedGamma, t::Real) = d.q * pdf(base(d), t)
    Distributions.logpdf(d::GatedGamma, t::Real) = log(d.q) + logpdf(base(d), t)
    Base.minimum(d::GatedGamma) = minimum(base(d))
    Base.maximum(d::GatedGamma) = maximum(base(d))
    Distributions.insupport(d::GatedGamma, t::Real) = insupport(base(d), t)
    function Distributions.quantile(d::GatedGamma, p::Real)
        p <= d.q || throw(ArgumentError("level $p above the mass $(d.q)"))
        return quantile(base(d), p / d.q)
    end
    ConvolvedDistributions.occurrence_probability(d::GatedGamma) = d.q

    g = GatedGamma(0.4, 2.0, 1.0)
    for p in (1.0e-8, 0.5, 1 - 1.0e-8)
        @test _window_quantile(g, p) ≈ quantile(Gamma(2.0, 1.0), p) rtol = 1.0e-6
    end

    # The same mass-below-one law as a duck type with its own `quantile`.
    struct GatedDuck
        q::Float64
        base::Gamma{Float64}
    end
    Distributions.cdf(d::GatedDuck, t::Real) = d.q * cdf(d.base, t)
    Distributions.quantile(d::GatedDuck, p::Real) =
        p <= d.q ? quantile(d.base, p / d.q) : throw(ArgumentError("above the mass"))
    ConvolvedDistributions.occurrence_probability(d::GatedDuck) = d.q
    @test _window_quantile(GatedDuck(0.4, Gamma(2.0, 1.0)), 1 - 1.0e-8) ≈
        quantile(Gamma(2.0, 1.0), 1 - 1.0e-8) rtol = 1.0e-6

    # A convolution with the defective law levels off at its occurrence
    # probability on the numeric route.
    d = convolved(g, Gamma(3.0, 1.0); method = NumericSolver())
    @test occurrence_probability(d) ≈ 0.4
    @test cdf(d, 60.0) ≈ 0.4 atol = 1.0e-4
end
