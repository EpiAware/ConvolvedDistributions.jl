@testitem "the generating function of each family" begin
    using ConvolvedDistributions: pgf
    using Distributions

    # A sum over the masses, for the families with a closed form and for one
    # without. Those with a closed form can also take the sum.
    generic = Tuple{DiscreteUnivariateDistribution, Real}
    summed(d, s) = invoke(pgf, generic, d, s)
    for d in (
            Poisson(2.0), Bernoulli(0.3), Binomial(5, 0.3), Geometric(0.4),
            NegativeBinomial(3, 0.2), DiscreteUniform(0, 5),
        )
        @test pgf(d, 1) ≈ 1
        @test pgf(d, 0) ≈ pdf(d, 0)
        for s in (-0.5, 0.5, 0.7)
            exact = sum(k -> s^k * pdf(d, k), 0:300)
            @test pgf(d, s) ≈ exact
            @test summed(d, s) ≈ exact atol = 1.0e-9
        end
    end
end

@testitem "the generating function has a domain" begin
    using ConvolvedDistributions: pgf
    using Distributions

    # The series for these stops converging at `1 / (1 - p)`.
    for (d, p) in ((Geometric(0.4), 0.4), (NegativeBinomial(3.0, 0.2), 0.2))
        bound = 1 / (1 - p)
        @test_throws DomainError pgf(d, bound)
        @test_throws DomainError pgf(d, -bound)
        @test isfinite(pgf(d, bound - 1.0e-6))
    end

    # The sum has to start somewhere, and its tail has to be bounded, within
    # the number of terms it may take.
    generic = Tuple{DiscreteUnivariateDistribution, Real}
    summed(d, s) = invoke(pgf, generic, d, s)
    @test_throws ArgumentError pgf(Skellam(2.0, 3.0), 0.5)
    @test_throws DomainError summed(Poisson(2.0), 1.5)
    @test_throws ErrorException summed(Geometric(1.0e-8), 1.0)
    @test_throws MethodError pgf(Normal(0.0, 1.0), 0.5)
end

@testitem "the generating function of a sum is a product" begin
    using ConvolvedDistributions: pgf
    using Distributions

    one_, two, three = Poisson(1.0), Poisson(2.0), Poisson(3.0)
    for (d, law) in (
            (convolved(two, three), Poisson(5.0)),
            (convolved(convolved(two, one_), three), Poisson(6.0)),
        )
        @test pgf(d, 0.4) ≈ pgf(law, 0.4)
    end
    @test_throws "Normal" pgf(convolved(two, Normal(0.0, 1.0)), 0.5)
end

@testitem "the generating function differentiates" begin
    using ConvolvedDistributions: pgf
    using Distributions
    using ForwardDiff

    # Closed form: d/dλ exp(λ(s-1)) = (s-1) exp(λ(s-1))
    s = 0.4
    g_closed = ForwardDiff.derivative(λ -> pgf(Poisson(λ), s), 2.0)
    @test g_closed ≈ (s - 1) * exp(2.0 * (s - 1)) atol = 1.0e-10

    # Fallback: force NegativeBinomial through the generic series method
    # (bypassing its own closed form) via `invoke`, differentiate wrt
    # `p`, and compare against the closed-form derivative.
    r, sN = 4.0, 0.3
    fallback(p) = invoke(
        pgf,
        Tuple{DiscreteUnivariateDistribution, Real},
        NegativeBinomial(r, p), sN
    )
    closed(p) = (p / (1 - (1 - p) * sN))^r
    g_fallback = ForwardDiff.derivative(fallback, 0.6)
    g_analytic = ForwardDiff.derivative(closed, 0.6)
    @test g_fallback ≈ g_analytic rtol = 1.0e-8
end

@testitem "extinction of a branching process" begin
    using ConvolvedDistributions: extinction_probability, pgf
    using Distributions

    @test extinction_probability(Poisson(0.8); generations = 500) ≈ 1
    law = Poisson(2.0)
    q = extinction_probability(law; generations = 200)
    @test q ≈ exp(2 * (q - 1))
    @test 0 < q < 1
    @test iszero(extinction_probability(law; generations = 0))
    @test extinction_probability(law; generations = 1) ≈ pdf(law, 0)
    @test @inferred(extinction_probability(law; generations = 10)) isa Float64

    law = NegativeBinomial(0.5, 0.2)
    q = extinction_probability(law; generations = 3)
    @test q ≈ pgf(law, pgf(law, pgf(law, 0.0)))
    # A law with no closed form for its generating function.
    law = DiscreteNonParametric([0, 1, 3], [0.4, 0.2, 0.4])
    q = extinction_probability(law; generations = 500)
    @test q ≈ 0.4 + 0.2 * q + 0.4 * q^3
end
