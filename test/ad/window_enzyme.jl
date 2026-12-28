# Uses of a window that a gradient of its value does not reach: a value that
# only chooses a branch, and several directions at once.
@testitem "Enzyme takes a window that only chooses a branch" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using Enzyme: Enzyme, Forward, Reverse

    seen(x) = convolved(Gamma(x[1], x[2]), Uniform(0.0, 1.0))
    days = [1.0, 2.0, 3.0]
    function by_point(x)
        return x[1]^2 * (cdf(seen(x), 3.0) > 0.5 ? 1 : 2)
    end
    function by_batch(x, days)
        return x[1]^2 * (sum(cdf(seen(x), days)) > 1.5 ? 1 : 2)
    end
    x = [2.0, 1.5]
    factor = cdf(seen(x), 3.0) > 0.5 ? 1 : 2
    batch_factor = sum(cdf(seen(x), days)) > 1.5 ? 1 : 2
    for mode in (Forward, Reverse)
        @test collect(Enzyme.gradient(mode, by_point, x)[1]) ==
            [4.0 * factor, 0.0]
        slopes = Enzyme.gradient(mode, by_batch, x, Enzyme.Const(days))[1]
        @test collect(slopes) == [4.0 * batch_factor, 0.0]
    end
end

@testitem "Enzyme takes a batch at points the function closes over" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using Enzyme: Enzyme, Forward, Reverse
    import ForwardDiff

    function check(days)
        at_days(x) = sum(
            cdf(convolved(Gamma(x[1], x[2]), Uniform(0.0, 1.0)), days)
        )
        x = [2.0, 1.5]
        expected = ForwardDiff.gradient(at_days, x)
        for mode in (Forward, Reverse)
            slopes = Enzyme.gradient(mode, Enzyme.Const(at_days), x)[1]
            @test collect(slopes) ≈ expected rtol = 1.0e-10
        end
        return nothing
    end
    check([1.0, 2.0, 3.0])
    check(1.0:3.0)
end

@testitem "Enzyme takes several directions through a window at once" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using Enzyme: Enzyme, Forward, Reverse
    import ForwardDiff

    # The points move with a parameter too.
    days(x) = [0.7, 1.0, 2.0, 5.0] .* x[2]
    f(x) = cdf(convolved(Gamma(x[1], x[2]), Uniform(0.0, x[3])), days(x))
    x = [2.0, 1.5, 1.0]
    expected = ForwardDiff.jacobian(f, x)
    @test Enzyme.jacobian(Forward, f, x)[1] ≈ expected rtol = 1.0e-8
    reversed = Enzyme.jacobian(
        Reverse, f, x; n_outs = Val((4,)), chunk = Val(4)
    )[1]
    @test reversed ≈ expected rtol = 1.0e-8
end

@testitem "Enzyme takes a mixture with a fixed part beside a window" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity
    import ForwardDiff

    first_fixed(x) = MixtureModel(
        [LogNormal(1.0, 0.5), Gamma(x[1], 1.3)], [1 - x[2], x[2]]
    )
    last_fixed(x) = MixtureModel(
        [Gamma(x[1], 1.3), LogNormal(1.0, 0.5)], [x[2], 1 - x[2]]
    )
    moved(x) = 0.5 + 1.5 * last_fixed(x)
    windows = (Uniform(0.0, 1.0), ExponentiallyTilted(0.0, 1.0, 0.4))
    quantities = (
        d -> cdf(d, 4.2), d -> logpdf(d, 4.2), d -> sum(logpdf(d, [2.2, 9.0])),
    )
    x = [2.1, 0.3]
    modes = (Forward, Reverse)
    for law in (first_fixed, last_fixed, moved), window in windows,
            quantity in quantities

        f(x) = quantity(convolved(law(x), window))
        expected = ForwardDiff.gradient(f, x)
        for mode in (modes..., map(set_runtime_activity, modes)...)
            slopes = Enzyme.gradient(mode, Enzyme.Const(f), x)[1]
            @test collect(slopes) ≈ expected rtol = 1.0e-7
        end
    end
end

@testitem "Enzyme takes the mixture scenarios with runtime activity" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ADFixtures
    using DifferentiationInterface: AutoEnzyme, AutoForwardDiff, gradient
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity
    import ForwardDiff

    scenarios = filter(
        s -> occursin("Convolved mixture+", s.name), ADFixtures.scenarios()
    )
    @test !isempty(scenarios)
    @testset "$(s.name)" for s in scenarios
        expected = gradient(s.f, AutoForwardDiff(), s.x, s.contexts...)
        @testset "$mode" for mode in (Forward, Reverse)
            backend = AutoEnzyme(;
                mode = set_runtime_activity(mode),
                function_annotation = Enzyme.Const
            )
            slopes = gradient(s.f, backend, s.x, s.contexts...)
            @test slopes ≈ expected rtol = 1.0e-7
        end
    end
end

# The days are fixed outside the function, which Enzyme takes in another way than
# days that are an argument.
@testitem "Enzyme takes a batch of fixed days for a mixture" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using DifferentiationInterface: AutoEnzyme, AutoForwardDiff, gradient
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity
    import ForwardDiff

    const window = Uniform(0.0, 1.0)
    const days = collect(1.0:21.0)
    one_family(θ) = MixtureModel(
        [Gamma(θ[1], θ[2]), Gamma(θ[3], 0.5)], [θ[4], 1 - θ[4]]
    )
    two_families(θ) = MixtureModel(
        [Gamma(θ[1], θ[2]), LogNormal(θ[3], 0.5)], [θ[4], 1 - θ[4]]
    )
    θ = [2.0, 1.5, 1.2, 0.3]
    functions = (
        θ -> sum(cdf(convolved(window, one_family(θ)), days)),
        θ -> sum(pdf(convolved(window, one_family(θ)), days)),
        θ -> sum(logpdf(convolved(window, one_family(θ)), days)),
        θ -> sum(cdf(convolved(window, two_families(θ)), days)),
        θ -> sum(logpdf(convolved(window, two_families(θ)), days)),
    )
    for f in functions, mode in (Forward, Reverse)
        expected = gradient(f, AutoForwardDiff(), θ)
        for mode in (mode, set_runtime_activity(mode))
            backend = AutoEnzyme(;
                mode, function_annotation = Enzyme.Const
            )
            @test gradient(f, backend, θ) ≈ expected rtol = 1.0e-7
        end
    end
end
