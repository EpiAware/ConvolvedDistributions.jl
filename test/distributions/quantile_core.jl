@testitem "numeric quantiles of continuous folds need no solver package" begin
    using Distributions

    laws = (
        convolved(Gamma(4.0, 1.5), LogNormal(0.5, 0.4)),
        convolved(
            Gamma(4.0, 1.5), difference(Normal(2.0, 1.0), Normal(2.0, 1.0))
        ),
        convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4), Gamma(3.0, 0.7)),
        difference(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
        product(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
        ratio(Gamma(3.0, 1.0), LogNormal(0.2, 0.5)),
    )
    for d in laws, p in (0.01, 0.1, 0.5, 0.9, 0.99)
        @test cdf(d, quantile(d, p)) ≈ p atol = 1.0e-10
    end
end

@testitem "numeric compound quantile answers the atom first" begin
    using Distributions

    d = compound(Poisson(1.5), Gamma(2.0, 1.0))
    atom = pdf(d.count, 0)
    @test quantile(d, 0.5 * atom) == 0
    p = atom + 0.3
    @test cdf(d, quantile(d, p)) ≈ p atol = 1.0e-10
end

@testitem "numeric quantile support ends and bad probabilities" begin
    using Distributions

    d = convolved(Gamma(4.0, 1.5), LogNormal(0.5, 0.4))
    @test quantile(d, 0.0) == 0.0
    @test quantile(d, 1.0) == Inf
    @test_throws ArgumentError quantile(d, -0.1)
    @test_throws ArgumentError quantile(d, 1.1)
    @test_throws ArgumentError quantile(d, NaN)
end

@testitem "numeric quantile has the derivative of the inverse cdf" begin
    using Distributions
    using ForwardDiff: derivative

    # Central differences of the quantile itself, to fourth order.
    function difference_quotient(f, x; h = 1.0e-3)
        near, far = f(x + h) - f(x - h), f(x + 2h) - f(x - 2h)
        return (8near - far) / 12h
    end
    atoms = DiscreteNonParametric([0.5, 2.0], [0.4, 0.6])
    laws = (
        s -> convolved(Gamma(2.0, s), LogNormal(0.5, 0.5)),
        s -> difference(Gamma(2.0, s), LogNormal(0.5, 0.5)),
        s -> product(Gamma(2.0, s), LogNormal(0.5, 0.5)),
        s -> ratio(Gamma(2.0, s), LogNormal(0.5, 0.5)),
        s -> compound(Poisson(2s), Exponential(1.0)),
        s -> convolved(Poisson(2s), Normal(0.0, 1.0)),
        s -> convolved(atoms, Weibull(1.5, s)),
    )
    for law in laws, p in (0.3, 0.7, 0.95)
        q(s) = quantile(law(s), p)
        @test derivative(q, 1.0) ≈ difference_quotient(q, 1.0) rtol = 1.0e-6
    end

    # In `p` it is one over the density, far into both tails too.
    d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.5))
    for p in (1.0e-8, 0.5, 1 - 1.0e-8)
        @test derivative(u -> quantile(d, u), p) ≈ 1 / pdf(d, quantile(d, p))
    end

    # An end of the support, an atom and a sum of counts do not move.
    @test derivative(u -> quantile(d, u), 0.0) == 0
    @test derivative(
        s -> quantile(compound(Poisson(s), Exponential(1.0)), 0.1), 1.0
    ) == 0
    @test derivative(
        s -> quantile(convolved(Poisson(s), Geometric(0.3)), 0.5), 2.0
    ) == 0
end

@testitem "cdf_bracket_quantile next to an end with an infinite density" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    for a in (0.1, 0.2, 0.7), p in (1.0e-8, 1.0e-4, 0.1, 0.9)
        @test cdf_bracket_quantile(Gamma(a, 5.0), p) ≈
            quantile(Gamma(a, 5.0), p) rtol = 1.0e-8
        @test cdf_bracket_quantile(Beta(a, 2.0), p) ≈
            quantile(Beta(a, 2.0), p) rtol = 1.0e-8
    end
end
