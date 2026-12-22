@testitem "component_moment uses the closed form where there is one" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    laws = (
        Gamma(2.0, 1.5), Poisson(3.0), Cauchy(), Gamma(2.0, 1.0) + 3.0,
        MixtureModel([Gamma(2.0), Normal(1.0, 2.0)]),
        convolved(Gamma(2.0, 1.0), LogNormal(0.0, 1.0)),
    )
    for d in laws
        @test component_moment(mean, d) === mean(d)
        @test component_moment(var, d) === var(d)
    end
end

@testitem "component_moment integrates truncated and censored laws" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    function check(d, m, second; rtol = 1.0e-10)
        @test component_moment(mean, d) ≈ m rtol = rtol
        @test component_moment(var, d) ≈ second - m^2 rtol = rtol
    end

    # E[X^k; a < X < b] of a Gamma is a multiple of a Gamma probability.
    bounds = ((0.0, 2.0), (0.5, 9.0), (1.0, Inf))
    for shape in (0.3, 1.3, 2.0, 7.0), (a, b) in bounds
        prob(s) = cdf(Gamma(s, 1.0), b) - cdf(Gamma(s, 1.0), a)
        m1 = shape * prob(shape + 1)
        m2 = shape * (shape + 1) * prob(shape + 2)
        inside = prob(shape)
        law = Gamma(shape, 1.0)
        t = b == Inf ? truncated(law; lower = a) : truncated(law, a, b)
        check(t, m1 / inside, m2 / inside)
        # Censoring puts the rest of the mass at the bounds.
        b == Inf && continue
        below, above = cdf(law, a), ccdf(law, b)
        check(
            censored(law, a, b), m1 + a * below + b * above,
            m2 + a^2 * below + b^2 * above
        )
        check(t + 2.0, m1 / inside + 2, m2 / inside + 4 * m1 / inside + 4)
    end

    # The variance of a wide LogNormal sits far out in its tail.
    σ = 2.5
    tail(k) = exp((k * σ)^2 / 2) * ccdf(Normal(), -k * σ) / 0.5
    check(truncated(LogNormal(0.0, σ); lower = 1.0), tail(1), tail(2))
    # A power law converges slowly.
    check(truncated(Pareto(2.5, 1.0); lower = 2.0), 10 / 3, 20.0)

    # A mixture is as smooth as its parts only between their ends.
    parts = truncated.(Gamma(2.0, 1.0), 0.0, [1.0, 4.0])
    d = MixtureModel(parts, [0.3, 0.7])
    ms = component_moment.(mean, parts)
    seconds = component_moment.(var, parts) .+ ms .^ 2
    check(d, sum([0.3, 0.7] .* ms), sum([0.3, 0.7] .* seconds))
end

@testitem "component_moment sums a discrete law" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    for d in (
            truncated(Poisson(3.0); upper = 5),
            truncated(Poisson(3.0); lower = 2),
            truncated(NegativeBinomial(2.0, 0.1); upper = 40),
        )
        ks = 0:400
        m = sum(k -> k * pdf(d, k), ks)
        @test component_moment(mean, d) ≈ m
        @test component_moment(var, d) ≈ sum(k -> (k - m)^2 * pdf(d, k), ks)
    end
    # The upper end of the support is infinite in the fold too.
    s = convolved(truncated(Poisson(3.0); lower = 1), Poisson(2.0))
    @test cdf(s, 4) ≈ (cdf(Poisson(5.0), 4) - exp(-3) * cdf(Poisson(2.0), 4)) /
        (1 - exp(-3))
    # Point masses off the integers are not summed.
    atoms = DiscreteNonParametric([0.5, 1.5], [0.5, 0.5])
    atoms = truncated(atoms; upper = 1.0)
    @test_throws ArgumentError component_moment(mean, atoms)
end

@testitem "component_moment is infinite where the moment diverges" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    pareto = truncated(Pareto(1.5, 1.0); lower = 2.0)
    @test component_moment(mean, pareto) ≈ 6.0
    @test component_moment(var, pareto) == Inf
    cauchy = truncated(Cauchy(); lower = 0.0)
    @test component_moment(mean, cauchy) == Inf
    @test component_moment(mean, truncated(Cauchy(); upper = 0.0)) == -Inf
end

@testitem "component_moment takes a duck-typed law" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    struct CdfOnly end
    Distributions.cdf(::CdfOnly, x::Real) = cdf(Gamma(2.0, 1.0), x)
    Distributions.ccdf(::CdfOnly, x::Real) = ccdf(Gamma(2.0, 1.0), x)
    Distributions.logccdf(::CdfOnly, x::Real) = logccdf(Gamma(2.0, 1.0), x)
    Base.minimum(::CdfOnly) = 0.0
    Base.maximum(::CdfOnly) = Inf
    @test component_moment(mean, CdfOnly()) ≈ 2.0
    @test component_moment(var, CdfOnly()) ≈ 2.0
end

@testitem "Combinations have moments when their components are truncated" begin
    using Distributions
    using ConvolvedDistributions: component_moment

    t = truncated(LogNormal(0.5, 0.4); upper = 2.0)
    g = Gamma(2.0, 1.0)
    m, v = component_moment(mean, t), component_moment(var, t)
    @test mean(convolved(t, g)) ≈ m + 2
    @test var(convolved(t, g)) ≈ v + 2
    @test mean(difference(g, t)) ≈ 2 - m
    @test var(difference(g, t)) ≈ v + 2
    @test mean(product(t, g)) ≈ 2m
    @test var(product(t, g)) ≈ (v + m^2) * 6 - 4m^2
    count = truncated(Poisson(3.0); lower = 1)
    n, w = component_moment(mean, count), component_moment(var, count)
    @test mean(compound(count, g)) ≈ 2n
    @test var(compound(count, g)) ≈ 2n + 4w
    @test mean(mixed(Poisson, t)) ≈ m
    @test var(mixed(Poisson, t)) ≈ m + v
end
