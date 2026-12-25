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

@testitem "a mixed law has a quantile, on its own and as a part" begin
    using Distributions
    using ForwardDiff: derivative

    # A Gamma rate gives a negative binomial, and a Normal mean a Normal.
    counts = mixed(Poisson, Gamma(2.0, 3.0))
    named = NegativeBinomial(2.0, 1 / 4)
    spread(s) = mixed(m -> Normal(m, 1.0), Normal(0.5, s))
    for p in (1.0e-4, 0.3, 0.5, 0.95, 1 - 1.0e-9)
        @test quantile(counts, p) === quantile(named, p)
        @test quantile(spread(2.0), p) ≈
            quantile(Normal(0.5, sqrt(5.0)), p) rtol = 1.0e-6
        slope = derivative(s -> quantile(spread(s), p), 2.0)
        exact = 2 / sqrt(5.0) * quantile(Normal(), p)
        @test slope ≈ exact rtol = 1.0e-5 atol = 1.0e-6
    end
    @test quantile(counts, 0.0) == 0
    @test quantile(counts, 1.0) == Inf
    @test_throws ArgumentError quantile(counts, 1.1)

    # Truncated, and inside a sum and a random sum.
    capped = truncated(counts; upper = 9)
    @test quantile(capped, 0.5) == quantile(truncated(named; upper = 9), 0.5)
    delay = Gamma(2.0, 1.5)
    for (law, same) in (
                (convolved(counts, delay), convolved(named, delay)),
                (compound(counts, delay), compound(named, delay)),
            ), p in (0.3, 0.95)
        @test quantile(law, p) ≈ quantile(same, p)
    end
end

@testitem "a sum of one part has the survival and quantile of that part" begin
    using Distributions
    using ConvolvedDistributions: Convolved

    part = LogNormal(0.5, 0.4)
    d = Convolved((part,); method = NumericSolver())
    @test ccdf(d, 40.0) ≈ ccdf(part, 40.0)
    @test logccdf(d, 40.0) ≈ logccdf(part, 40.0)
    for p in (0.1, 0.95, 1 - 1.0e-9)
        @test quantile(d, p) ≈ quantile(part, p)
    end
end

@testitem "a law of the user's own has a quantile in a sum" begin
    using Distributions
    using ForwardDiff: derivative

    # Only what a component must have, so nothing to rebuild it from.
    struct PlainDelay end
    const same = Gamma(2.0, 3.0)
    Distributions.pdf(::PlainDelay, x::Real) = pdf(same, x)
    Distributions.logpdf(::PlainDelay, x::Real) = logpdf(same, x)
    Distributions.cdf(::PlainDelay, x::Real) = cdf(same, x)
    Base.minimum(::PlainDelay) = 0.0
    Base.maximum(::PlainDelay) = Inf

    for law in (
                part -> convolved(part, Normal(0.0, 1.0)),
                part -> difference(part, Normal(0.0, 1.0)),
                part -> product(part, Gamma(2.0, 1.0)),
                part -> mixed(Poisson, part),
            ), p in (0.05, 0.5, 0.95)
        @test quantile(law(PlainDelay()), p) ≈ quantile(law(same), p)
    end
    by_scale(part) = s -> quantile(convolved(part, Normal(0.0, s)), 0.5)
    @test derivative(by_scale(PlainDelay()), 1.0) ≈
        derivative(by_scale(same), 1.0)
end

@testitem "second derivatives of a value found by a search" begin
    using ConvolvedDistributions: chain_size, occurrence_probability
    using Distributions
    using ForwardDiff: derivative, gradient, hessian

    in_parts(p) = t -> quantile(
        convolved(Gamma(t[1], t[2]), LogNormal(t[3], t[4])), p
    )
    delays = [1.7, 2.5, 0.4, 0.7]
    every_chain_ends(t) = occurrence_probability(
        chain_size(NegativeBinomial(t[1], t[1] / (t[1] + t[2])); seeds = 2)
    )
    for (f, at) in (
            (in_parts(0.4), delays), (in_parts(0.97), delays),
            (every_chain_ends, [0.5, 2.5]),
        )
        h = 1.0e-4
        columns = map(eachindex(at)) do i
            step = h .* (eachindex(at) .== i)
            (gradient(f, at + step) - gradient(f, at - step)) / 2h
        end
        @test hessian(f, at) ≈ reduce(hcat, columns) rtol = 1.0e-6
    end

    # In the level, against the inverse of the density.
    d = convolved(Gamma(1.7, 2.5), LogNormal(0.4, 0.7))
    by_level(p) = quantile(d, p)
    second(p) = derivative(p -> derivative(by_level, p), p)
    f, df = pdf(d, by_level(0.3)), derivative(x -> pdf(d, x), by_level(0.3))
    @test second(0.3) ≈ -df / f^3 rtol = 1.0e-8
    third = (second(0.3 + 1.0e-4) - second(0.3 - 1.0e-4)) / 2.0e-4
    @test derivative(second, 0.3) ≈ third rtol = 1.0e-6
end
