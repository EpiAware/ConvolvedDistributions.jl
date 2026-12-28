# The parts of a mixture of different families are held behind an abstract type,
# and one that is fixed carries no derivative. A pair of a weight and such a
# part got a wrong derivative from Enzyme's runtime activity, with no error.
@testsnippet FixedPart begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: ConvolvedDistributions, map_parts,
        mixture_parts, occurrence_probability, truncated_ad_safe
    using Enzyme: Enzyme, Forward, Reverse
    import ForwardDiff

    # A delay that happens with a fixed probability.
    struct Rare{D} <: ContinuousUnivariateDistribution
        delay::D
        p::Float64
    end
    ConvolvedDistributions.occurrence_probability(d::Rare) = d.p

    fixed = LogNormal(1.0, 0.5)
    fixed_last(θ) = MixtureModel([Gamma(θ[1], 1.3), fixed], [θ[2], 1 - θ[2]])
    fixed_first(θ) = MixtureModel([fixed, Gamma(θ[1], 1.3)], [1 - θ[2], θ[2]])
    fixed_weights(θ) = MixtureModel([fixed, Gamma(θ[1], θ[2])], [0.4, 0.6])

    function check(mode, f)
        for mixture in (fixed_last, fixed_first, fixed_weights)
            g(θ) = f(mixture(θ))
            θ = [1.1, 0.4]
            slopes = Enzyme.gradient(
                Enzyme.set_runtime_activity(mode), Enzyme.Const(g), θ
            )
            expected = ForwardDiff.gradient(g, θ)
            @test collect(only(slopes)) ≈ expected rtol = 1.0e-8
        end
        return nothing
    end
    function check_all(mode)
        delay = LogNormal(0.3, 0.5)
        rare(θ) = occurrence_probability(
            MixtureModel([Rare(fixed, 0.7), Gamma(θ[1], θ[2])], [0.4, 0.6])
        )
        slopes = Enzyme.gradient(
            Enzyme.set_runtime_activity(mode), rare, [1.1, 0.4]
        )
        @test collect(only(slopes)) == [0.0, 0.0]
        check(mode, d -> sum(p * mean(c) for (p, c) in mixture_parts(d)))
        check(mode, d -> logccdf(convolved(d, Uniform(0.0, 1.0)), 3.0))
        check(mode, d -> sum(logpdf(convolved(d, delay), [2.0, 3.0])))
        check(mode, d -> logpdf(convolved(d, d), 5.0))
        for held in (
                d -> 2.0 * d, d -> censored(d; upper = 9.0),
                d -> truncated_ad_safe(d, nothing, 9.0),
            )
            check(mode, d -> cdf(convolved(held(d), delay), 3.0))
        end
        return nothing
    end
end

@testitem "Enzyme forward of a mixture with a fixed part" setup = [
    FixedPart,
] tags = [:ad, :enzyme, :enzyme_forward] begin
    check_all(Forward)
end

@testitem "Enzyme reverse of a mixture with a fixed part" setup = [
    FixedPart,
] tags = [:ad, :enzyme, :enzyme_reverse] begin
    check_all(Reverse)
end
