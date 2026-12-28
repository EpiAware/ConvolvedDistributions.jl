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

# Another package finds a quantile of its own law and asks only for the
# derivatives. The quantile of a `Weibull` is known, so both can be checked.
@testsnippet OwnRoot begin
    using ConvolvedDistributions: root_with_derivatives
    using EpiAwareADTools: nondifferentiable
    import DifferentiationInterface as DI
    using DifferentiationInterface: SecondOrder
    using ADTypes: AutoEnzyme, AutoForwardDiff, AutoMooncake,
        AutoMooncakeForward
    import ForwardDiff

    struct OwnWeibull{T <: Real}
        shape::T
        scale::T
    end
    own_cdf(d, q) = -expm1(-(q / d.scale)^d.shape)
    own_miss(q, d, p) = p - own_cdf(d, q)
    # The place and the density there, as a search on plain numbers would give.
    function own_search(shape, scale, p)
        q = scale * (-log1p(-p))^(1 / shape)
        u = q / scale
        return q, shape / scale * u^(shape - 1) * exp(-u^shape)
    end
    function own_quantile(t)
        q, density = nondifferentiable(own_search)(t[1], t[2], t[3])
        return root_with_derivatives(
            own_miss, q, density, OwnWeibull(t[1], t[2]), t[3]
        )
    end
    known_quantile(t) = t[2] * (-log1p(-t[3]))^(1 / t[1])
    function test_own_root(outer, inner)
        for t in ([1.7, 2.3, 0.4], [0.6, 1.0, 0.97])
            hessian = DI.hessian(own_quantile, SecondOrder(outer, inner), t)
            @test hessian ≈ ForwardDiff.hessian(known_quantile, t)
        end
    end
end

@testitem "ForwardDiff derivatives of a root of any order" setup = [
    OwnRoot,
] tags = [:ad, :forwarddiff] begin
    test_own_root(AutoForwardDiff(), AutoForwardDiff())
    derivative(f) = t -> ForwardDiff.derivative(f, t)
    own(shape) = own_quantile([shape, 2.3, 0.4])
    known(shape) = known_quantile([shape, 2.3, 0.4])
    third = derivative ∘ derivative ∘ derivative
    @test own(1.7) == known(1.7)
    @test third(own)(1.7) ≈ third(known)(1.7)
end

@testitem "Enzyme second derivatives of a root" setup = [OwnRoot] tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using Enzyme: Enzyme
    enzyme(mode) =
        AutoEnzyme(; mode, function_annotation = Enzyme.Const)
    forward, reverse = enzyme(Enzyme.Forward), enzyme(Enzyme.Reverse)
    test_own_root(forward, AutoForwardDiff())
    test_own_root(reverse, AutoForwardDiff())
    test_own_root(forward, forward)
    test_own_root(forward, reverse)
end

@testitem "Mooncake second derivatives of a root" setup = [OwnRoot] tags = [
    :ad, :mooncake, :mooncake_forward, :mooncake_reverse,
] begin
    import Mooncake
    test_own_root(AutoMooncakeForward(), AutoForwardDiff())
    test_own_root(AutoMooncake(), AutoForwardDiff())
    test_own_root(AutoMooncakeForward(), AutoMooncake())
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
