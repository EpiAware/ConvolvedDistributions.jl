@testitem "primal_distribution of a combination strips AD tracers from every component" begin
    using Distributions
    using ForwardDiff
    using ConvolvedDistributions: primal_distribution

    dual(x) = ForwardDiff.Dual(x, 1.0)

    cases = (
        convolved(Gamma(dual(2.0), 1.5), LogNormal(0.5, 0.4)),
        convolved(
            Gamma(dual(2.0), 1.5),
            difference(Gamma(2.0, 1.0), Gamma(dual(3.0), 1.0))
        ),
        difference(Gamma(dual(2.0), 1.5), Gamma(3.0, 1.0)),
        product(Gamma(dual(2.0), 1.5), LogNormal(0.5, 0.4)),
        ratio(Gamma(dual(2.0), 1.5), LogNormal(0.5, 0.4)),
        compound(Poisson(dual(2.0)), Bernoulli(0.3)),
    )
    for d in cases
        p = primal_distribution(d)
        @test typeof(p).name === typeof(d).name
        @test p.method == d.method
        @test partype(p) === Float64
    end

    # The primal law has the same values as the tracked one.
    d = convolved(Gamma(dual(2.0), 1.5), LogNormal(0.5, 0.4))
    p = primal_distribution(d)
    @test p.components == (Gamma(2.0, 1.5), LogNormal(0.5, 0.4))
    @test cdf(p, 3.0) ≈ ForwardDiff.value(cdf(d, 3.0)) atol = 1.0e-12

    # A combination with a defective or discrete part rebuilds too, and a
    # solver choice is kept.
    dn = convolved(
        Gamma(dual(2.0), 1.5), LogNormal(0.5, 0.4); method = NumericSolver()
    )
    @test primal_distribution(dn).method isa NumericSolver
end

@testitem "map_params rebuilds a law from its parts' parameters" begin
    using ConvolvedDistributions, Distributions
    using EpiAwareADTools: map_params

    n = NumericSolver()
    build(a, b) = (
        convolved(Gamma(a, 1.0), LogNormal(b, 0.5); method = n),
        difference(Gamma(a, 1.0), LogNormal(b, 0.5); method = n),
        product(Gamma(a, 1.0), LogNormal(b, 0.5); method = n),
        ratio(Gamma(a, 1.0), LogNormal(b, 0.5); method = n),
        compound(Poisson(a), Exponential(b); method = n),
        mixed(Poisson, Gamma(a, b)),
        convolved(difference(Gamma(a, 1.0), Exponential(b)), Normal(b, 1.0)),
    )
    swap = Dict(2.0 => 3.0, 0.7 => 0.4)
    for (d, expected) in zip(build(2.0, 0.7), build(3.0, 0.4))
        @test map_params(x -> get(swap, x, x), d) == expected
        @test map_params(identity, d) == d
    end
end
