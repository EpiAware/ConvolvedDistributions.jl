@testitem "shared vocabulary unwraps a Compound to its count and summand laws" begin
    using Distributions, Test
    using ConvolvedDistributions: get_dist, get_dist_recursive

    n = Poisson(3.0)
    x = Poisson(2.0)
    @test get_dist(compound(n, x)) == [n, x]
    @test get_dist_recursive(compound(n, truncated(x; upper = 5))) == [n, x]
end

@testitem "occurrence_probability of a Compound is the count's pgf at the summand's" begin
    using Distributions, Test
    using ConvolvedDistributions: occurrence_probability

    struct DefectiveCountSummand <: DiscreteUnivariateDistribution
        q::Float64
        base::Poisson{Float64}
    end
    Distributions.params(d::DefectiveCountSummand) = (d.q, params(d.base)...)
    Distributions.pdf(d::DefectiveCountSummand, k::Real) = d.q * pdf(d.base, k)
    Distributions.logpdf(d::DefectiveCountSummand, k::Real) =
        log(d.q) + logpdf(d.base, k)
    Distributions.cdf(d::DefectiveCountSummand, k::Real) = d.q * cdf(d.base, k)
    Base.minimum(d::DefectiveCountSummand) = minimum(d.base)
    Base.maximum(d::DefectiveCountSummand) = maximum(d.base)
    Distributions.insupport(d::DefectiveCountSummand, k::Real) =
        insupport(d.base, k)
    ConvolvedDistributions.occurrence_probability(d::DefectiveCountSummand) =
        d.q

    # A proper summand always occurs, whatever the count.
    @test occurrence_probability(compound(Poisson(3.0), Poisson(2.0))) ≈ 1.0

    # Poisson(lambda) count with summand occurrence q: exp(lambda (q - 1)).
    d = ConvolvedDistributions.Compound(
        Poisson(3.0), DefectiveCountSummand(0.5, Poisson(2.0))
    )
    @test occurrence_probability(d) ≈ exp(3.0 * (0.5 - 1.0))
end

@testitem "a Compound saturates at its occurrence probability" begin
    using Distributions, Test
    using ConvolvedDistributions: occurrence_probability

    # A defective integer summand: occurs with probability `q`, with the masses
    # of a Poisson scaled by `q`.
    struct GatedPoisson <: DiscreteUnivariateDistribution
        q::Float64
        rate::Float64
    end
    base(d::GatedPoisson) = Poisson(d.rate)
    Distributions.params(d::GatedPoisson) = (d.q, d.rate)
    Distributions.pdf(d::GatedPoisson, k::Real) = d.q * pdf(base(d), k)
    Distributions.logpdf(d::GatedPoisson, k::Real) =
        log(d.q) + logpdf(base(d), k)
    Distributions.cdf(d::GatedPoisson, k::Real) = d.q * cdf(base(d), k)
    Base.minimum(d::GatedPoisson) = minimum(base(d))
    Base.maximum(d::GatedPoisson) = maximum(base(d))
    Distributions.insupport(d::GatedPoisson, k::Real) = insupport(base(d), k)
    ConvolvedDistributions.occurrence_probability(d::GatedPoisson) = d.q

    c = ConvolvedDistributions.Compound(Poisson(3.0), GatedPoisson(0.5, 2.0))
    mass = occurrence_probability(c)
    @test mass ≈ exp(3.0 * (0.5 - 1.0))
    @test cdf(c, Inf) == mass
    # Finite lattice evaluation for a defective discrete duck-typed summand
    # matches the exact thinned-count mixture and levels off at `mass`.
    exact = ConvolvedDistributions.Compound(Poisson(3.0 * 0.5), Poisson(2.0))
    @test cdf(c, 5) ≈ mass * cdf(exact, 5)
    @test cdf(c, 200) ≈ mass
    # Beyond the lattice cap a proper Compound is one, a defective one its mass.
    @test cdf(
        ConvolvedDistributions.Compound(Poisson(3.0), Poisson(2.0)), 10_000
    ) == 1.0
end
