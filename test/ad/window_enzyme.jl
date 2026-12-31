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

# With runtime activity Enzyme marks a vector as constant by passing it as its
# own derivative. Without it, that is the direction in which each point grows in
# proportion.
@testitem "Enzyme tells constant points from their own direction" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using Enzyme: Active, BatchDuplicated, Const, Duplicated, Forward, Reverse,
        autodiff, set_runtime_activity
    import ForwardDiff

    for f in (cdf, logpdf)
        total(days, a, b) =
            sum(f(convolved(Gamma(a, b), Uniform(0.0, 1.0)), days))
        days = collect(1.0:21.0)
        expected = ForwardDiff.gradient(x -> total(days, x...), [2.0, 1.5])
        growth = ForwardDiff.derivative(c -> total(c * days, 2.0, 1.5), 1.0)
        settings = ((set_runtime_activity, 0.0), (identity, growth))
        for (setting, extra) in settings
            forward = setting(Forward)
            slope = autodiff(
                forward, Const(total), Duplicated(days, days),
                Duplicated(2.0, 1.0), Const(1.5)
            )[1]
            @test slope ≈ expected[1] + extra
            both = autodiff(
                forward, Const(total), BatchDuplicated(days, (days, days)),
                BatchDuplicated(2.0, (1.0, 0.0)),
                BatchDuplicated(1.5, (0.0, 1.0))
            )[1]
            @test collect(both) ≈ expected .+ extra
            # Points with a derivative of their own have it in both.
            along = autodiff(
                forward, Const(total), Duplicated(days, copy(days)),
                Const(2.0), Const(1.5)
            )[1]
            @test along ≈ growth
            shadow = zero(days)
            slopes = autodiff(
                setting(Reverse), Const(total), Active,
                Duplicated(days, shadow), Active(2.0), Active(1.5)
            )[1]
            @test collect(slopes[2:3]) ≈ expected
            @test sum(shadow .* days) ≈ growth
        end
        slopes = autodiff(
            set_runtime_activity(Reverse), Const(total), Active,
            Duplicated(days, days), Active(2.0), Active(1.5)
        )[1]
        @test collect(slopes[2:3]) ≈ expected
        @test days == 1.0:21.0
    end
end
