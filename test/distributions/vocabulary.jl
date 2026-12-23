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

@testitem "observed_distribution is the law itself unless a type says otherwise" begin
    using Distributions
    using ConvolvedDistributions: observed_distribution

    for d in (Gamma(2.0, 1.5), convolved(Gamma(2.0, 1.5), LogNormal(0.5, 0.4)))
        @test observed_distribution(d) === d
    end

    struct Chain{T <: Tuple}
        steps::T
    end
    ConvolvedDistributions.observed_distribution(d::Chain) =
        convolved(d.steps...)
    chain = Chain((Normal(1.0, 1.0), Normal(2.0, 1.0)))
    @test mean(observed_distribution(chain)) == 3.0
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
    Distributions.cdf(d::DefectiveExp, t::Real) =
        t <= 0 ? zero(t / 1) : d.q * -expm1(-d.rate * t)
    Distributions.pdf(d::DefectiveExp, t::Real) =
        t < 0 ? zero(t / 1) : d.q * d.rate * exp(-d.rate * t)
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
    Distributions.logpdf(d::DefectiveGamma, t::Real) =
        log(d.q) + logpdf(d.base, t)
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

@testitem "A law with quantiles of its own is asked for them" begin
    using Distributions, Test
    using ConvolvedDistributions: _window_quantile, _mesh_points, _MESH_LEVELS

    # A law of another package, which counts how often it is asked.
    struct CountedLaw <: ContinuousUnivariateDistribution
        scale::Float64
    end
    const ASKED = Ref(0)
    Distributions.params(d::CountedLaw) = (d.scale,)
    Distributions.cdf(d::CountedLaw, x::Real) = cdf(Exponential(d.scale), x)
    function Distributions.quantile(d::CountedLaw, p::Real)
        ASKED[] += 1
        return quantile(Exponential(d.scale), p)
    end
    @test _mesh_points(CountedLaw(2.0), Float64) ==
        _mesh_points(Exponential(2.0), Float64)
    @test ASKED[] == length(_MESH_LEVELS)

    # Laws with only a `cdf` are searched, also inside another law.
    struct CdfOnlyLaw <: ContinuousUnivariateDistribution end
    Distributions.cdf(::CdfOnlyLaw, x::Real) = cdf(Exponential(), x)
    Distributions.logcdf(::CdfOnlyLaw, x::Real) = logcdf(Exponential(), x)
    Base.minimum(::CdfOnlyLaw) = 0.0
    Base.maximum(::CdfOnlyLaw) = Inf
    struct QuantileOnlyDuck end
    Distributions.quantile(::QuantileOnlyDuck, p::Real) = p
    e = Exponential()
    for p in (1.0e-6, 0.3, 0.999)
        @test _window_quantile(CdfOnlyLaw(), p) ≈ quantile(e, p)
        @test _window_quantile(truncated(CdfOnlyLaw(), 0.5, 3.0), p) ≈
            quantile(truncated(e, 0.5, 3.0), p)
        @test _window_quantile(2.0 * CdfOnlyLaw() + 1.0, p) ≈
            quantile(2.0 * e + 1.0, p)
        @test _window_quantile(QuantileOnlyDuck(), p) == p
    end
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
        @test _window_quantile(g, p) ≈
            quantile(Gamma(2.0, 1.0), p) rtol = 1.0e-6
    end

    # The same mass-below-one law as a duck type with its own `quantile`.
    struct GatedDuck
        q::Float64
        base::Gamma{Float64}
    end
    Distributions.cdf(d::GatedDuck, t::Real) = d.q * cdf(d.base, t)
    Distributions.quantile(d::GatedDuck, p::Real) =
        p <= d.q ? quantile(d.base, p / d.q) :
        throw(ArgumentError("above the mass"))
    ConvolvedDistributions.occurrence_probability(d::GatedDuck) = d.q
    @test _window_quantile(GatedDuck(0.4, Gamma(2.0, 1.0)), 1 - 1.0e-8) ≈
        quantile(Gamma(2.0, 1.0), 1 - 1.0e-8) rtol = 1.0e-6

    # A convolution with the defective law levels off at its occurrence
    # probability on the numeric route.
    d = convolved(g, Gamma(3.0, 1.0); method = NumericSolver())
    @test occurrence_probability(d) ≈ 0.4
    @test cdf(d, 60.0) ≈ 0.4 atol = 1.0e-4
end

@testsnippet DefectiveLaws begin
    using Distributions

    # Laws that occur with probability `q`: the cdf is the proper cdf scaled by
    # `q`, so it levels off at `q`. `quantile` throws above the mass.
    struct GatedGamma{Q <: Real, A <: Real, B <: Real} <:
        ContinuousUnivariateDistribution
        q::Q
        shape::A
        scale::B
    end
    gbase(d::GatedGamma) = Gamma(d.shape, d.scale)
    Distributions.params(d::GatedGamma) = (d.q, d.shape, d.scale)
    Distributions.cdf(d::GatedGamma, t::Real) = d.q * cdf(gbase(d), t)
    Distributions.pdf(d::GatedGamma, t::Real) = d.q * pdf(gbase(d), t)
    Distributions.logpdf(d::GatedGamma, t::Real) =
        log(d.q) + logpdf(gbase(d), t)
    Base.minimum(d::GatedGamma) = minimum(gbase(d))
    Base.maximum(d::GatedGamma) = maximum(gbase(d))
    Distributions.insupport(d::GatedGamma, t::Real) = insupport(gbase(d), t)
    function Distributions.quantile(d::GatedGamma, p::Real)
        p <= d.q || throw(ArgumentError("level $p above the mass $(d.q)"))
        return quantile(gbase(d), p / d.q)
    end
    ConvolvedDistributions.occurrence_probability(d::GatedGamma) = d.q

    struct GatedUniform{Q <: Real, A <: Real, B <: Real} <:
        ContinuousUnivariateDistribution
        q::Q
        a::A
        b::B
    end
    ubase(d::GatedUniform) = Uniform(d.a, d.b)
    Distributions.params(d::GatedUniform) = (d.q, d.a, d.b)
    Distributions.cdf(d::GatedUniform, t::Real) = d.q * cdf(ubase(d), t)
    Distributions.pdf(d::GatedUniform, t::Real) = d.q * pdf(ubase(d), t)
    Distributions.logpdf(d::GatedUniform, t::Real) =
        log(d.q) + logpdf(ubase(d), t)
    Base.minimum(d::GatedUniform) = d.a
    Base.maximum(d::GatedUniform) = d.b
    Distributions.insupport(d::GatedUniform, t::Real) = insupport(ubase(d), t)
    function Distributions.quantile(d::GatedUniform, p::Real)
        p <= d.q || throw(ArgumentError("level $p above the mass $(d.q)"))
        return quantile(ubase(d), p / d.q)
    end
    ConvolvedDistributions.occurrence_probability(d::GatedUniform) = d.q
end

@testitem "cdf of a combination with a defective component saturates at its occurrence probability" setup = [DefectiveLaws] begin
    using Distributions, Test
    using ConvolvedDistributions: occurrence_probability

    g = GatedGamma(0.4, 2.0, 1.0)
    y = Gamma(3.0, 1.0)
    solver = NumericSolver()
    for d in (
            convolved(g, y; method = solver),
            convolved(y, g; method = solver),
            convolved(g, y, Gamma(2.0, 1.0); method = solver),
            difference(g, y; method = solver),
            product(g, y; method = solver),
            ratio(g, y; method = solver),
        )
        @test occurrence_probability(d) ≈ 0.4
        @test cdf(d, Inf) == occurrence_probability(d)
        @test cdf(d, maximum(d)) ≈ occurrence_probability(d) atol = 1.0e-12
    end

    # Both components defective: the masses multiply.
    both = convolved(g, GatedGamma(0.5, 3.0, 1.0); method = solver)
    @test cdf(both, Inf) ≈ 0.2
    @test cdf(both, 200.0) ≈ 0.2 atol = 1.0e-6
end

@testitem "a defective sum is the occurrence probability times the proper sum" setup = [DefectiveLaws] begin
    using Distributions, Test

    q = 0.4
    g = GatedGamma(q, 2.0, 1.0)
    solver = NumericSolver()
    # Gamma(2, 1) + Gamma(3, 1) is Gamma(5, 1), so the defective sum's cdf is q
    # times that, in either order.
    for d in (
            convolved(g, Gamma(3.0, 1.0); method = solver),
            convolved(Gamma(3.0, 1.0), g; method = solver),
        )
        for x in (1.0, 3.0, 5.0, 8.0, 15.0)
            @test cdf(d, x) ≈ q * cdf(Gamma(5.0, 1.0), x) rtol = 1.0e-6
        end
    end

    # A bounded defective component first, then a proper one: the saturated
    # term is scaled by the mass of the defective rest.
    gu = GatedUniform(0.5, 0.0, 1.0)
    ref = convolved(Uniform(0.0, 1.0), Gamma(2.0, 1.0); method = solver)
    for d in (
            convolved(gu, Gamma(2.0, 1.0); method = solver),
            convolved(Gamma(2.0, 1.0), gu; method = solver),
        )
        for x in (0.3, 1.0, 2.0, 5.0, 12.0)
            @test cdf(d, x) ≈ 0.5 * cdf(ref, x) rtol = 1.0e-6
        end
    end
    # Three components, the bounded defective one first.
    d3 = convolved(gu, Gamma(2.0, 1.0), Gamma(3.0, 1.0); method = solver)
    ref3 = convolved(
        Uniform(0.0, 1.0), Gamma(2.0, 1.0), Gamma(3.0, 1.0); method = solver
    )
    for x in (1.0, 4.0, 9.0)
        @test cdf(d3, x) ≈ 0.5 * cdf(ref3, x) rtol = 1.0e-5
    end
end

@testitem "an explicit FourierSolver scales by the occurrence probability" setup = [DefectiveLaws] begin
    using Distributions, Test

    q = 0.4
    g = GatedGamma(q, 2.0, 1.0)
    d = convolved(g, Gamma(3.0, 1.0), Gamma(2.0, 1.0); method = FourierSolver())
    # Gamma(2) + Gamma(3) + Gamma(2) is Gamma(7, 1).
    for x in (3.0, 8.0, 20.0)
        @test cdf(d, x) ≈ q * cdf(Gamma(7.0, 1.0), x) atol = 1.0e-4
    end
    @test cdf(d, 300.0) ≈ q atol = 1.0e-4
    @test cdf(d, Inf) ≈ q
    @test pdf(d, 8.0) ≈ q * pdf(Gamma(7.0, 1.0), 8.0) atol = 1.0e-4
end

@testitem "gradients flow through a defective law, also when it is the last component" setup = [DefectiveLaws] begin
    using Distributions, ForwardDiff, Test

    solver = NumericSolver()
    for (nm, f) in (
            (
                "mass, last",
                a -> cdf(
                    convolved(
                        Gamma(3.0, 1.0), GatedGamma(a, 2.0, 1.0);
                        method = solver
                    ), 6.0
                ),
            ),
            (
                "mass, first",
                a -> cdf(
                    convolved(
                        GatedGamma(a, 2.0, 1.0), Gamma(3.0, 1.0);
                        method = solver
                    ), 6.0
                ),
            ),
            (
                "mass at the end",
                a -> cdf(
                    convolved(
                        Gamma(3.0, 1.0), GatedGamma(a, 2.0, 1.0);
                        method = solver
                    ), Inf
                ),
            ),
        )
        x0 = 0.4
        g = ForwardDiff.derivative(f, x0)
        fd = (f(x0 + 1.0e-6) - f(x0 - 1.0e-6)) / 2.0e-6
        @test g ≈ fd rtol = 1.0e-4
    end
end

@testitem "combinations refuse a part with a weight" begin
    using Distributions, Test
    import ConvolvedDistributions
    using ConvolvedDistributions: get_dist, has_weight

    struct Weighty{D} <: ContinuousUnivariateDistribution
        inner::D
    end
    ConvolvedDistributions.get_dist(w::Weighty) = w.inner
    ConvolvedDistributions.has_weight(::Weighty) = true
    Distributions.cdf(w::Weighty, x::Real) = cdf(w.inner, x)
    Distributions.logcdf(w::Weighty, x::Real) = logcdf(w.inner, x)

    g, l = Gamma(2.0, 1.5), LogNormal(0.5, 0.5)
    @test !has_weight(g)
    @test !has_weight(truncated(g; upper = 4.0))
    @test !has_weight(convolved(g, l))
    w = Weighty(g)
    for part in (w, truncated(w; upper = 4.0))
        @test has_weight(part)
        @test_throws "put the weight outside" convolved(part, l)
        @test_throws "put the weight outside" convolved([l, part])
        @test_throws "put the weight outside" difference(l, part)
        @test_throws "put the weight outside" product(part, l)
        @test_throws "put the weight outside" ratio(l, part)
        @test_throws "put the weight outside" compound(Poisson(2.0), part)
    end
end
