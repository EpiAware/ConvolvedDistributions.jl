# A tape recorded where one form of a window's survival is accurate holds where
# another is.
@testitem "A compiled tape of a window's survival replays far away" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using EpiAwareADTools: truncated_ad_safe
    import ForwardDiff, ReverseDiff

    window = Uniform(0.0, 1.0)
    cut_off(k, θ) = truncated_ad_safe(Gamma(k, θ), 1.0, 12.5)
    laws = (
        (LogNormal, [1.5, 0.5], [1.5, 9.0]),
        (LogNormal, [1.5, 9.0], [2.0, 0.6]),
        (Gamma, [2.0, 1.0], [2.0, 20.0]), (Gamma, [2.0, 20.0], [2.0, 1.0]),
        (Gamma, [2.0, 20.0], [2.0, 0.01]),
        (Gamma, [0.7, 20.0], [0.7, 6.0]), (Gamma, [0.7, 6.0], [5.3, 2.5]),
        (cut_off, [2.0, 1.0], [2.0, 20.0]),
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

# The pieces of the integral move with the jumps, so a tape holds while each
# jump stays on the side of the point where it was recorded.
@testitem "A compiled tape follows a jump in a density" tags = [
    :ad, :reversediff_compiled,
] begin
    using ADFixtures: _GatedExponential
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    for f in (pdf, cdf), gate_first in (true, false)
        function g(θ)
            gated = _GatedExponential(θ[1], θ[2], θ[3])
            delay = Exponential(θ[4])
            d = gate_first ? convolved(gated, delay) : convolved(delay, gated)
            return f(d, 3.4)
        end
        recorded = [2.0, 1.0, 3.0, 1.3]
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(g, recorded))
        gradient = similar(recorded)
        for θ in (recorded, [2.0, 1.3, 2.2, 1.3], [1.5, 0.3, 3.3, 2.0])
            ReverseDiff.gradient!(gradient, tape, θ)
            @test gradient ≈ ForwardDiff.gradient(g, θ) rtol = 1.0e-8
            @test ReverseDiff.value(tape.tape.output) ≈ g(θ) rtol = 1.0e-10
        end
    end
end
