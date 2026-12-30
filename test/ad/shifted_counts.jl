# The lower end of these counts is a whole number and the upper is infinite, or
# the other way round for a negative scale.
@testitem "Enzyme takes a shifted or scaled count beside a delay" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: mass
    using Enzyme: Enzyme, Forward, Reverse
    import ForwardDiff

    delay(x) = Gamma(x[2], 1.0)
    functions = (
        x -> logpdf(convolved(3 + Poisson(x[1]), delay(x)), 5.0),
        x -> cdf(convolved(2 * Poisson(x[1]), delay(x)), 5.0),
        x -> ccdf(difference(delay(x), -1 * Poisson(x[1])), 5.0),
        x -> logpdf(convolved(3 + Binomial(6, x[1] / 5), delay(x)), 5.0),
        x -> mass(3 + Poisson(x[1]), 3.0, 5.0),
    )
    at = [2.0, 1.5]
    for f in functions, mode in (Forward, Reverse)
        slopes = Enzyme.gradient(mode, Enzyme.Const(f), at)[1]
        @test collect(slopes) ≈ ForwardDiff.gradient(f, at) rtol = 1.0e-8
    end
end
