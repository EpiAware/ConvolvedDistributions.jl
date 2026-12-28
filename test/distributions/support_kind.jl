@testitem "support_kind of common laws and combinations" begin
    using ConvolvedDistributions: compound, support_kind
    using Distributions

    kind(d) = support_kind(typeof(d))
    halves = DiscreteNonParametric([0.5, 1.5], [0.4, 0.6])
    for d in (
            Poisson(2.0), Binomial(5, 0.3), truncated(Poisson(2.0); upper = 4),
            DiscreteNonParametric([1, 3], [0.4, 0.6]),
            convolved(Poisson(2.0), Geometric(0.3)),
            compound(Poisson(2.0), Geometric(0.3)),
        )
        @test kind(d) === Discrete
        @test @inferred(kind(d)) === Discrete
    end
    for d in (
            Gamma(2.0, 1.0), truncated(Gamma(2.0, 1.0); upper = 4.0), halves,
            truncated(halves; upper = 1.0),
            convolved(Gamma(2.0, 1.0), Poisson(2.0)),
            compound(Poisson(2.0), Gamma(2.0, 1.0)),
        )
        @test kind(d) === Continuous
    end
end

@testitem "a law on whole numbers that draws floats" begin
    using ConvolvedDistributions: ConvolvedDistributions, chain_size, compound,
        support_kind, top_share
    using Distributions, Random

    struct FloatCount <: DiscreteUnivariateDistribution
        mean::Float64
    end
    Base.eltype(::Type{FloatCount}) = Float64
    Base.minimum(::FloatCount) = 0
    Base.maximum(::FloatCount) = Inf
    Distributions.insupport(::FloatCount, x::Real) = isinteger(x) && x >= 0
    for f in (:pdf, :logpdf, :cdf, :quantile)
        @eval Distributions.$f(d::FloatCount, x::Real) = $f(Poisson(d.mean), x)
    end
    Distributions.mean(d::FloatCount) = d.mean
    Distributions.var(d::FloatCount) = d.mean
    Base.rand(rng::AbstractRNG, d::FloatCount) =
        float(rand(rng, Poisson(d.mean)))

    a, b = FloatCount(2.0), FloatCount(1.0)
    delay = Gamma(2.0, 1.0)
    @test_throws "`support_kind`" convolved(a, b)
    @test_throws "`support_kind`" convolved(a, delay)
    ConvolvedDistributions.support_kind(::Type{FloatCount}) = Discrete

    ref(d) = Poisson(d.mean)
    pairs = (
        convolved(a, b) => Poisson(3.0),
        convolved(convolved(a, b), Poisson(1.5)) => Poisson(4.5),
        convolved(truncated(a; upper = 3), b) =>
            convolved(truncated(Poisson(2.0); upper = 3), Poisson(1.0)),
        difference(a, b) => difference(ref(a), ref(b)),
        product(a, b) => product(ref(a), ref(b)),
        compound(a, b) => compound(ref(a), ref(b)),
    )
    for (d, r) in pairs
        @test support_kind(typeof(d)) === Discrete
        for x in (0, 1, 3, 3.5, 7)
            @test pdf(d, x) ≈ pdf(r, x) atol = 1.0e-10
            @test cdf(d, x) ≈ cdf(r, x) atol = 1.0e-10
        end
        @test quantile(d, 0.6) == quantile(r, 0.6)
    end
    # Beside a delay it is summed over.
    beside = convolved(a, delay)
    @test cdf(beside, 4.0) ≈ cdf(convolved(ref(a), delay), 4.0)

    draws = rand(Xoshiro(1), convolved(a, b), 50)
    @test eltype(draws) === Float64
    @test all(isinteger, draws)

    @test top_share(a; top = 0.2) ≈ top_share(ref(a); top = 0.2)
    @test pdf(chain_size(FloatCount(0.5)), 3) ≈ pdf(chain_size(Poisson(0.5)), 3)
end
