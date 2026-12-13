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

@testitem "shared vocabulary unwraps a Compound to its count and summand laws" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive

    n = Poisson(3.0)
    x = Poisson(2.0)
    @test get_dist(compound(n, x)) == [n, x]
    @test get_dist_recursive(compound(n, truncated(x; upper = 5))) == [n, x]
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
