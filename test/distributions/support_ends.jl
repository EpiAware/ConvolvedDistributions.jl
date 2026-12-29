@testitem "the ends of a support are those of the law" begin
    using ConvolvedDistributions: _lower, _upper
    using Distributions

    delay, window = InverseGaussian(6.0, 2.0), Uniform(0.0, 1.0)
    scaled, mirrored = 1 + 2 * delay, -2 * delay
    laws = (
        delay, scaled, mirrored,
        truncated(scaled; upper = 20.0), truncated(scaled, 2.0, 20.0),
        truncated(mirrored; lower = -3.0),
        censored(scaled; upper = 20.0), censored(scaled; upper = 0.5),
        censored(mirrored; lower = 2.0),
        MixtureModel([scaled, 3 * delay], [0.4, 0.6]),
        convolved(scaled, window), difference(delay, scaled),
        difference(window, scaled), product(scaled, window),
        ratio(scaled, window), ratio(window, scaled), ratio(mirrored, scaled),
        convolved(Poisson(2.0), scaled),
    )
    for d in laws
        @test _lower(d) === minimum(d)
        @test _upper(d) === maximum(d)
    end
end

@testitem "The end of a count has one type" begin
    using Distributions

    poisson, binomial = Poisson(1.0), Binomial(3, 0.5)
    nested = compound(compound(poisson, poisson), poisson)
    for d in (nested, product(poisson, binomial), convolved(poisson, binomial))
        @test (@inferred maximum(d)) === Inf
    end
    @test (@inferred maximum(compound(binomial, binomial))) === 9
    @test (@inferred maximum(product(binomial, binomial))) === 9
end
