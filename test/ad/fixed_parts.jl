@testitem "A compiled tape follows a fitted fixed step" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    gamma(x) = Gamma(x[1], 1.3)
    functions = (
        x -> logpdf(convolved(gamma(x), Dirac(x[2])), 6.0),
        x -> logpdf(convolved(gamma(x), LogNormal(0.4, 0.5), Dirac(x[2])), 7.0),
        x -> cdf(convolved(gamma(x), Poisson(1.5), Dirac(x[2])), 7.0),
    )
    points = ([2.0, 2.5], [2.0, 0.7], [3.1, -1.0])
    for f in functions, recorded in points, replayed in points
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        slopes = similar(replayed)
        ReverseDiff.gradient!(slopes, tape, replayed)
        @test slopes ≈ ForwardDiff.gradient(f, replayed) rtol = 1.0e-6
    end
end
