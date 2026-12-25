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

@testitem "A compiled tape follows a delay that loses its mean" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: logmass, mass, uniform_window_ccdf
    import ForwardDiff, ReverseDiff

    batch = [0.5, 3.0, 8.0]
    quantities = (
        d -> cdf(d, 3.0), d -> logcdf(d, 3.0), d -> ccdf(d, 3.0),
        d -> logccdf(d, 3.0), d -> logpdf(d, 3.0), d -> sum(cdf(d, batch)),
        d -> uniform_window_ccdf(d.components..., 3.0),
        d -> mass(d, 2.0, 3.0), d -> logmass(d, 2.0, 3.0),
    )
    laws = (InverseGamma, (shape, scale) -> LogLogistic(scale, shape))
    # The mean is finite for a shape above one.
    has_mean, no_mean = [1.2, 1.5], [0.6, 1.5]
    for law in laws, quantity in quantities
        f(θ) = quantity(convolved(law(θ[1], θ[2]), Uniform(0.0, 1.0)))
        for (recorded, replayed) in ((has_mean, no_mean), (no_mean, has_mean))
            tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
            gradient = ReverseDiff.gradient!(tape, replayed)
            @test gradient ≈ ForwardDiff.gradient(f, replayed) rtol = 1.0e-6
            value = ReverseDiff.value(tape.tape.output)
            @test value ≈ f(replayed) rtol = 1.0e-7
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

@testitem "A tape of a window keeps its slopes in single precision" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: logmass, tilted_window_ccdf
    import ForwardDiff, ReverseDiff

    makes = (p -> Gamma(p...), p -> LogNormal(p...), p -> Normal(p...))
    window(w) = Uniform(zero(w), w)
    quantities = (
        (d, x, w) -> cdf(convolved(d, window(w)), x),
        (d, x, w) -> sum(cdf(convolved(d, window(w)), [x, x + w])),
        (d, x, w) -> logmass(convolved(d, window(w)), x, x + w),
        (d, x, w) -> logpdf(convolved(d, window(w)), x),
        (d, x, w) -> tilted_window_ccdf(d, zero(w), w, w / 2, x),
    )
    p, q = [2.0, 0.5], [1.5, 0.8]
    for make in makes, f in quantities
        single(p) = f(make(p), 2.5f0, 0.25f0)
        tape = ReverseDiff.compile(
            ReverseDiff.GradientTape(single, Float32.(p))
        )
        slopes = ReverseDiff.gradient!(tape, Float32.(q))
        @test eltype(slopes) === Float32
        exact = ForwardDiff.gradient(q -> f(make(q), 2.5, 0.25), q)
        @test slopes ≈ exact rtol = 1.0e-5
    end
end
