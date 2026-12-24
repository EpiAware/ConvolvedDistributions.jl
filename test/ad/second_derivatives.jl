# A backend around ForwardDiff adds a derivative that the numbers do not show.
@testsnippet EveryChainEnds begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: chain_size, occurrence_probability
    import ForwardDiff

    every_chain_ends(t) = occurrence_probability(
        chain_size(NegativeBinomial(t[1], t[1] / (t[1] + t[2])); seeds = 2)
    )
    slopes(t) = ForwardDiff.gradient(every_chain_ends, t)
    at = [0.5, 2.5]
    expected = ForwardDiff.jacobian(slopes, at)
end

@testitem "Enzyme forward around ForwardDiff" setup = [EveryChainEnds] tags = [
    :ad, :enzyme, :enzyme_forward,
] begin
    using Enzyme: Enzyme, Forward
    @test only(Enzyme.jacobian(Forward, slopes, at)) ≈ expected
end

@testitem "Enzyme reverse around ForwardDiff" setup = [EveryChainEnds] tags = [
    :ad, :enzyme, :enzyme_reverse,
] begin
    using Enzyme: Enzyme, Reverse
    @test only(Enzyme.jacobian(Reverse, slopes, at)) ≈ expected
end

@testitem "Mooncake forward around ForwardDiff" setup = [
    EveryChainEnds,
] tags = [:ad, :mooncake, :mooncake_forward] begin
    using ADTypes: AutoMooncakeForward
    import DifferentiationInterface as DI
    import Mooncake
    @test DI.jacobian(slopes, AutoMooncakeForward(), at) ≈ expected
end

@testitem "Mooncake reverse around ForwardDiff" setup = [
    EveryChainEnds,
] tags = [:ad, :mooncake, :mooncake_reverse] begin
    using ADTypes: AutoMooncake
    import DifferentiationInterface as DI
    import Mooncake
    @test DI.jacobian(slopes, AutoMooncake(), at) ≈ expected
end
