# The closed form of a delay plus a window weighs two forms of its survival
# rather than switching between them, so a tape recorded where one is accurate
# holds where the other is.
@testitem "A compiled tape of a window's survival replays far away" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    window = Uniform(0.0, 1.0)
    laws = (
        (LogNormal, [1.5, 0.5], [1.5, 9.0]),
        (LogNormal, [1.5, 9.0], [2.0, 0.6]),
        (Pareto, [2.0, 1.5], [0.3, 1.5]), (Pareto, [0.3, 1.5], [2.0, 1.5]),
    )
    for (law, recorded, replayed) in laws
        f(θ) = logccdf(convolved(law(θ[1], θ[2]), window), 12.0)
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        gradient = similar(replayed)
        for θ in (recorded, replayed)
            ReverseDiff.gradient!(gradient, tape, θ)
            @test gradient ≈ ForwardDiff.gradient(f, θ) rtol = 1.0e-6
            @test ReverseDiff.value(tape.tape.output) ≈ f(θ) rtol = 1.0e-7
        end
    end
end
