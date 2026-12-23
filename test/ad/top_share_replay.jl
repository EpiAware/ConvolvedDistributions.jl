# Where each sum stops depends on the law, so it is found again on a replay.
@testitem "A compiled tape of a top share replays at another law" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: top_share, top_fraction
    import ForwardDiff, ReverseDiff

    named(x) = NegativeBinomial(x[2], x[2] / (x[1] + x[2]))
    geometric(x) = Geometric(1 / (1 + x[2]))
    laws = (
        named, x -> convolved(Poisson(x[1]), geometric(x)),
        x -> compound(Poisson(x[1]), geometric(x)),
    )
    recorded = [2.5, 0.16]
    # The last reaches far past where the sum stopped when it was recorded.
    replayed = ([2.7, 0.2], [1.0, 0.5], [6.0, 2.0], [60.0, 0.3])
    for law in laws, f in (
                x -> top_share(law(x); top = 0.2),
                x -> top_fraction(law(x); share = 0.8),
            )
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        gradient = similar(recorded)
        for x in (recorded, replayed...)
            ReverseDiff.gradient!(gradient, tape, x)
            @test gradient ≈ ForwardDiff.gradient(f, x) rtol = 1.0e-10
            @test ReverseDiff.value(tape.tape.output) ≈ f(x) rtol = 1.0e-12
        end
    end
end
