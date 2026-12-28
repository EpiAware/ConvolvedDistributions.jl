# The parts of a mixture of different families are held behind an abstract type,
# and one that is fixed carries no derivative. A pair of a weight and such a
# part got a wrong derivative from Enzyme's runtime activity, with no error.
@testsnippet FixedPart begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: ConvolvedDistributions, mixture_parts,
        occurrence_probability, truncated_ad_safe
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity
    import ForwardDiff

    # A delay that happens with a fixed probability.
    struct Rare{D} <: ContinuousUnivariateDistribution
        delay::D
        p::Float64
    end
    ConvolvedDistributions.occurrence_probability(d::Rare) = d.p

    # The fixed part is made inside, as one held outside did not show the fault.
    fixed() = LogNormal(1.0, 0.5)
    fixed_last(θ) = MixtureModel([Gamma(θ[1], 1.3), fixed()], [θ[2], 1 - θ[2]])
    fixed_first(θ) = MixtureModel([fixed(), Gamma(θ[1], 1.3)], [1 - θ[2], θ[2]])
    fixed_weights(θ) = MixtureModel([fixed(), Gamma(θ[1], θ[2])], [0.4, 0.6])
    mixed_families = (fixed_last, fixed_first, fixed_weights)
    one_family = (
        θ -> MixtureModel([Gamma(θ[1], 1.3), Gamma(2.0, 1.0)], [θ[2], 1 - θ[2]]),
        θ -> MixtureModel([Gamma(2.0, 1.0), Gamma(θ[1], 1.3)], [1 - θ[2], θ[2]]),
    )

    function check(f, modes...; mixtures = mixed_families)
        for mixture in mixtures
            g(θ) = f(mixture(θ))
            θ = [1.1, 0.4]
            expected = ForwardDiff.gradient(g, θ)
            for mode in modes
                slopes = Enzyme.gradient(mode, Enzyme.Const(g), θ)
                @test collect(only(slopes)) ≈ expected rtol = 1.0e-8
            end
        end
        return nothing
    end
    function check_all(mode)
        runtime = set_runtime_activity(mode)
        rare() = Rare(fixed(), 0.7)
        rare_first(θ) = MixtureModel([rare(), Gamma(θ[1], θ[2])], [0.4, 0.6])
        rare_last(θ) = MixtureModel([Gamma(θ[1], θ[2]), rare()], [0.6, 0.4])
        for mixture in (rare_first, rare_last), m in (mode, runtime)
            occurs = Enzyme.Const(occurrence_probability ∘ mixture)
            slopes = Enzyme.gradient(m, occurs, [1.1, 0.4])
            @test collect(only(slopes)) == [0.0, 0.0]
        end
        check(occurrence_probability, mode, runtime)
        by_part(d) = sum(p * mean(c) for (p, c) in mixture_parts(d))
        check(by_part, mode, runtime)

        delay = LogNormal(0.3, 0.5)
        window = Uniform(0.0, 1.0)
        check(d -> logccdf(convolved(d, window), 3.0), runtime)
        check(
            d -> sum(cdf(convolved(d, window), [2.0, 3.0])), runtime;
            mixtures = (mixed_families..., one_family...)
        )
        check(d -> sum(logpdf(convolved(d, delay), [2.0, 3.0])), runtime)
        check(d -> logpdf(convolved(d, d), 5.0), runtime)
        for held in (
                d -> 2.0 * d, d -> censored(d; upper = 9.0),
                d -> truncated_ad_safe(d, nothing, 9.0),
            )
            check(d -> cdf(convolved(held(d), delay), 3.0), runtime)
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
