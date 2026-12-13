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
    Distributions.logpdf(d::DefectiveCountSummand, k::Real) = log(d.q) + logpdf(d.base, k)
    Distributions.cdf(d::DefectiveCountSummand, k::Real) = d.q * cdf(d.base, k)
    Base.minimum(d::DefectiveCountSummand) = minimum(d.base)
    Base.maximum(d::DefectiveCountSummand) = maximum(d.base)
    Distributions.insupport(d::DefectiveCountSummand, k::Real) = insupport(d.base, k)
    ConvolvedDistributions.occurrence_probability(d::DefectiveCountSummand) = d.q

    # A proper summand always occurs, whatever the count.
    @test occurrence_probability(compound(Poisson(3.0), Poisson(2.0))) ≈ 1.0

    # Poisson(lambda) count with summand occurrence q: exp(lambda (q - 1)).
    d = ConvolvedDistributions.Compound(
        Poisson(3.0), DefectiveCountSummand(0.5, Poisson(2.0))
    )
    @test occurrence_probability(d) ≈ exp(3.0 * (0.5 - 1.0))
end
