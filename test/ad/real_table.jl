# A table that holds numbers of several types. A gradient scenario cannot have
# one, as the type of its objective is then not known.
@testsnippet RealTable begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff

    function f(x)
        table = DiscreteNonParametric(Real[x[1], x[2]], [0.4, 0.6])
        d = product(table, LogNormal(x[3], 1.0))
        return cdf(d, 2.5) + ccdf(d, 2.5)^2 + pdf(d, 2.5) + logpdf(d, 2.5)
    end
    const at = [1.1, 1.3, 1.7]
    expected = ForwardDiff.gradient(f, at)
end

@testitem "Enzyme takes a table of mixed numbers" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] setup = [RealTable] begin
    using Enzyme: Enzyme, Forward, Reverse

    for mode in (Forward, Reverse)
        slopes = Enzyme.gradient(mode, Enzyme.Const(f), at)[1]
        @test collect(slopes) ≈ expected rtol = 1.0e-8
    end
end

@testitem "Mooncake takes a table of mixed numbers" tags = [
    :ad, :mooncake, :mooncake_reverse, :mooncake_forward,
] setup = [RealTable] begin
    using DifferentiationInterface: AutoMooncake, AutoMooncakeForward, gradient
    import Mooncake

    for backend in (AutoMooncake(), AutoMooncakeForward())
        @test gradient(f, backend, at) ≈ expected rtol = 1.0e-8
    end
end

@testitem "ReverseDiff takes a table of mixed numbers" tags = [
    :ad, :reversediff, :reversediff_compiled,
] setup = [RealTable] begin
    import ReverseDiff

    @test ReverseDiff.gradient(f, at) ≈ expected rtol = 1.0e-8
    tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, at))
    other = [0.9, 1.6, 1.2]
    @test ReverseDiff.gradient!(tape, other) ≈
        ForwardDiff.gradient(f, other) rtol = 1.0e-8
end
