# A compiled tape replayed on the other side of a mass, a count or an end of the
# support from where it was recorded, for each kind of sum the package makes.
@testitem "A compiled tape of a law replays past a jump or a count" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    masses = DiscreteNonParametric([0.0, 1.0, 7.5], [0.2, 0.5, 0.3])
    normal(x) = LogNormal(x[1], x[2])
    gamma(x) = Gamma(1 + x[1], x[2])
    count = NegativeBinomial(2.0, 0.4)
    laws = (
        x -> convolved(masses, normal(x)),
        x -> convolved(Poisson(2.0), normal(x)),
        x -> convolved(Poisson(2.0), gamma(x), normal(x)),
        x -> difference(Poisson(3.0), gamma(x)),
        x -> compound(Poisson(2.0), gamma(x)),
        x -> compound(count, Exponential(x[2])),
        x -> convolved(mixed(Poisson, gamma(x)), Exponential(x[2])),
        x -> convolved(
            Uniform(0.0, x[2]), truncated(LogNormal(x[1], 1.0), 0.5, 6.0)
        ),
        x -> product(Uniform(0.5, 1.0 + x[2]), gamma(x)),
        x -> ratio(gamma(x), normal(x)),
    )
    points = ([0.3, 0.8, 3.0], [0.4, 0.6, 12.0], [0.5, 1.4, 0.6])
    function check(f, recorded, replayed)
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        gradient = similar(replayed)
        ReverseDiff.gradient!(gradient, tape, replayed)
        fresh = ForwardDiff.gradient(f, replayed)
        @test gradient ≈ fresh rtol = 1.0e-8 atol = 1.0e-12
        value = ReverseDiff.value(tape.tape.output)
        @test isapprox(value, f(replayed); rtol = 1.0e-10)
        return nothing
    end
    for law in laws
        for f in (cdf, ccdf, logpdf), recorded in points, replayed in points
            recorded === replayed && continue
            check(x -> f(law(x), x[3]), recorded, replayed)
        end
        # The search for a quantile is run again.
        check(x -> quantile(law(x), x[3]), [0.3, 0.8, 0.2], [0.4, 0.6, 0.7])
    end
    # A mixed law searches for its quantile too.
    level(x) = quantile(mixed(m -> Normal(m, 1.0), gamma(x)), x[3])
    check(level, [0.3, 0.8, 0.2], [0.4, 0.6, 0.7])
    # A batch, with a point on each side of every jump.
    batch(x) = sum(logpdf(convolved(masses, normal(x)), [0.4, 1.3, 8.0]))
    check(batch, [0.3, 0.8], [0.6, 0.5])
end

# A package that holds a sum inside its own law puts all of it on the tape.
@testitem "A sum inside another call replays on a tape" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using EpiAwareADTools: forward_differentiated
    import ForwardDiff, ReverseDiff

    day_mass(d, x) = log(cdf(d, x + 1) - cdf(d, x))
    laws = (
        x -> convolved(Gamma(x[1], 1.0), LogNormal(x[2], 0.5)),
        x -> difference(Gamma(x[1], 1.0), LogNormal(x[2], 0.5)),
        x -> product(Gamma(x[1], 1.0), LogNormal(x[2], 0.5)),
        x -> ratio(Gamma(x[1], 1.0), LogNormal(x[2], 0.5)),
        x -> convolved(mixed(Poisson, Gamma(x[1], x[2])), Exponential(1.0)),
    )
    for law in laws
        f(x) = forward_differentiated(day_mass, law(x), x[3])
        tape = ReverseDiff.compile(
            ReverseDiff.GradientTape(f, [2.0, 0.7, 1.5])
        )
        gradient = zeros(3)
        for x in ([2.0, 0.7, 1.5], [3.1, 0.2, 0.4])
            ReverseDiff.gradient!(gradient, tape, x)
            @test gradient ≈ ForwardDiff.gradient(f, x) rtol = 1.0e-8
        end
    end
end

# A law from another package with no `map_params` cannot be rebuilt on a tape,
# so its calls are recorded step by step.
@testitem "A law a tape cannot rebuild still has a gradient" tags = [
    :ad, :reversediff,
] begin
    using ADFixtures: _GatedExponential
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: _rebuilds
    import ForwardDiff, ReverseDiff

    law(x) = convolved(_GatedExponential(x[1], x[2], x[3]), Gamma(2.0, 0.7))
    @test !_rebuilds(law([2.0, 1.0, 3.0]))
    for f in (cdf, logpdf)
        g(x) = f(law(x), 3.4)
        x = [2.0, 1.0, 3.0]
        @test ReverseDiff.gradient(g, x) ≈ ForwardDiff.gradient(g, x)
    end

    # So is a mixed law whose family has captured a parameter.
    spread(x) = mixed(m -> Normal(m, x[3]), Gamma(x[1], x[2]))
    @test _rebuilds(mixed(Poisson, Gamma(2.0, 1.0)))
    @test _rebuilds(mixed(m -> Normal(m, 1.0), Gamma(2.0, 1.0)))
    @test !_rebuilds(spread([2.0, 1.0, 3.0]))
    for g in (
            x -> quantile(spread(x), 0.7),
            x -> cdf(convolved(spread(x), Exponential(1.0)), 3.4),
        )
        x = [2.0, 1.0, 3.0]
        @test ReverseDiff.gradient(g, x) ≈ ForwardDiff.gradient(g, x)
    end
end
