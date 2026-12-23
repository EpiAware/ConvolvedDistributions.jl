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
