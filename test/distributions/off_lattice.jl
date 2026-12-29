@testitem "A mixture of fixed values that are not whole numbers" begin
    using Distributions

    values, weights = [3.5, 2.5, 3.5], [0.5, 0.3, 0.2]
    waits = MixtureModel(Dirac.(values), weights)
    window, gamma = Uniform(0.0, 1.0), Gamma(2.0, 1.5)
    d = convolved(window, waits)
    @test cdf.(d, [2.6, 3.0, 3.5, 4.0, 5.0]) ≈ [0.03, 0.15, 0.3, 0.65, 1]
    for d in (convolved(gamma, waits), convolved(waits, gamma)), x in 2.7:0.9:9
        @test cdf(d, x) ≈ sum(weights .* cdf.(gamma, x .- values))
        @test pdf(d, x) ≈ sum(weights .* pdf.(gamma, x .- values))
    end
    d = convolved(gamma, waits, LogNormal(0.1, 0.4), Dirac(0.5))
    rest = convolved(gamma, LogNormal(0.1, 0.4))
    @test cdf(d, 6.0) ≈ sum(weights .* cdf.(rest, 5.5 .- values))
    @test mean(convolved(gamma, waits)) ≈ 3.0 + sum(weights .* values)
end

@testitem "Discrete laws off the whole numbers are not taken as counts" begin
    using Distributions
    using ConvolvedDistributions: support_kind

    fixed(values...) = MixtureModel([Dirac(v) for v in values])
    table = DiscreteNonParametric([0.5, 1.5], [0.4, 0.6])
    different = DiscreteUnivariateDistribution[Poisson(1.0), Dirac(2.5)]
    off = (
        MixtureModel([Poisson(1.0) + 0.5, Poisson(3.0) + 0.5]),
        MixtureModel([table, table]), truncated(fixed(2.5, 3.5), 0.0, 3.0),
        2 * fixed(2.5, 3.5), 1 + fixed(2.5, 3.5),
        censored(Poisson(2.0), 0.5, 3.5), censored(fixed(0.5, 7.5), 1, 5),
        MixtureModel(different), truncated(MixtureModel(different), 0, 4),
        2 * MixtureModel(different),
    )
    gamma = Gamma(2.0, 1.5)
    for law in off
        @test_throws ArgumentError convolved(gamma, law)
        @test_throws ArgumentError difference(gamma, law)
        @test_throws ArgumentError product(gamma, law)
        @test_throws ArgumentError ratio(law, gamma)
        @test_throws ArgumentError compound(Poisson(2.0), law)
    end
    whole = (
        fixed(2, 3), MixtureModel([Poisson(1.0), Poisson(3.0)]),
        2 * fixed(2, 3), truncated(fixed(2, 3), 0.0, 2.5),
        censored(fixed(0, 7), 1, 5),
        MixtureModel(DiscreteUnivariateDistribution[Poisson(1.0), Dirac(2)]),
    )
    for law in whole
        @test support_kind(typeof(law)) === Discrete
        expected = sum(k -> pdf(law, k) * cdf(gamma, 6.0 - k), 0:6)
        @test cdf(convolved(gamma, law), 6.0) ≈ expected
    end
end
