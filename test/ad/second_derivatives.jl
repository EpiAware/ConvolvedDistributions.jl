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

# The ends of the window move with every number here.
@testsnippet OwnDelayWindow begin
    using ADFixtures: _OwnWaiting
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: partial_expectation, uniform_window_ccdf,
        uniform_window_cdf, upper_partial_expectation
    using ADTypes: AutoEnzyme, AutoMooncake, AutoMooncakeForward
    import DifferentiationInterface as DI
    using DifferentiationInterface: SecondOrder
    import ForwardDiff

    function below_point(z)
        d = _OwnWaiting(z[1])
        window = Uniform(z[3], z[4])
        return uniform_window_cdf(d, window, z[2], partial_expectation(d))
    end
    function above_point(z)
        d = _OwnWaiting(z[1])
        return uniform_window_ccdf(
            d, Uniform(z[3], z[4]), z[2], partial_expectation(d),
            upper_partial_expectation(d)
        )
    end
    # Days whose windows meet, the first of them before the delay starts.
    days(z) = [z[2] - 3 * (z[4] - z[3]), z[2] - (z[4] - z[3]), z[2]]
    function below_points(z)
        d = _OwnWaiting(z[1])
        window = Uniform(z[3], z[4])
        ps = uniform_window_cdf(d, window, days(z), partial_expectation(d))
        return sum(abs2, ps)
    end
    function above_points(z)
        d = _OwnWaiting(z[1])
        ps = uniform_window_ccdf(
            d, Uniform(z[3], z[4]), days(z), partial_expectation(d),
            upper_partial_expectation(d)
        )
        return sum(abs2, ps)
    end
    # A window past the start of the delay, one over it, and one far out.
    points = ([2.0, 3.1, 0.2, 1.3], [2.0, 1.0, 0.2, 1.3], [0.5, 9.0, 0.2, 1.3])
    function test_hessians(backend)
        for f in (below_point, above_point, below_points, above_points),
                z in points

            @test DI.hessian(f, backend, z) ≈ ForwardDiff.hessian(f, z)
        end
    end
end

@testitem "Enzyme second derivatives of a window" setup = [
    OwnDelayWindow,
] tags = [:ad, :enzyme, :enzyme_forward] begin
    using Enzyme: Enzyme
    forward = AutoEnzyme(;
        mode = Enzyme.Forward, function_annotation = Enzyme.Const
    )
    reverse = AutoEnzyme(;
        mode = Enzyme.Reverse, function_annotation = Enzyme.Const
    )
    test_hessians(SecondOrder(forward, forward))
    test_hessians(SecondOrder(forward, reverse))
end

@testitem "Mooncake second derivatives of a window" setup = [
    OwnDelayWindow,
] tags = [:ad, :mooncake, :mooncake_forward] begin
    import Mooncake
    test_hessians(SecondOrder(AutoMooncakeForward(), AutoMooncake()))
end
