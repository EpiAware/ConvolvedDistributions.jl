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
    # A mixed law on its own, where the rates that matter move a long way.
    spread(x) = mixed(m -> Normal(m, 1.0), gamma(x))
    check(x -> quantile(spread(x), x[3]), [0.3, 0.8, 0.2], [0.4, 0.6, 0.7])
    for f in (cdf, pdf, logpdf)
        check(x -> f(spread(x), x[3]), [0.3, 0.8, 1.0], [2.0, 3.0, 14.0])
        check(x -> f(mixed(Poisson, normal(x)), 6), [0.3, 0.8], [2.5, 0.2])
    end
    # Laws of counts, whose quantile is a whole number with no derivative.
    counts = (
        x -> convolved(Geometric(x[1]), Bernoulli(x[2])),
        x -> compound(Geometric(x[1]), Bernoulli(x[2])),
        x -> compound(Bernoulli(x[1]), Geometric(x[2])),
        x -> mixed(Poisson, normal(x)),
    )
    for law in counts
        for f in (cdf, ccdf, logpdf), n in (0, 1, 6)
            check(x -> f(law(x), n), [0.3, 0.8], [0.7, 0.2])
        end
        check(x -> quantile(law(x), 0.9), [0.3, 0.8], [0.7, 0.2])
    end
    # A batch, with a point on each side of every jump.
    batch(x) = sum(logpdf(convolved(masses, normal(x)), [0.4, 1.3, 8.0]))
    check(batch, [0.3, 0.8], [0.6, 0.5])
end

# The ends of an interval move past the support and from one tail to the other.
@testitem "A compiled tape of an interval's mass replays anywhere" tags = [
    :ad, :reversediff_compiled,
] begin
    using ADFixtures: _Ending
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: mass, logmass
    import ForwardDiff, ReverseDiff

    uniforms(x) = convolved(Uniform(0.0, x[1]), Uniform(0.0, x[2]))
    seen(x) = convolved(Gamma(x[1], x[2]), Uniform(0.0, 1.0))
    cases = (
        (x -> mass(uniforms(x), 1.0, 3.0), [1.0, 1.0], [2.0, 2.5]),
        (x -> mass(Gamma(2.0, 1.0), x[1], x[2]), [-1.0, 0.5], [1.0, 9.0]),
        (x -> mass(Gamma(2.0, 1.0), 1.0, x[1]), [2.0], [20.0]),
        (x -> logmass(Gamma(x[1], x[2]), 3.0, 4.0), [2.0, 1.0], [2.0, 0.004]),
        (x -> logmass(seen(x), 3.0, 4.0), [2.0, 1.0], [2.0, 0.003]),
        (
            x -> logmass(seen(x), x[3], x[4]), [2.0, 1.0, -1.0, 0.5],
            [2.0, 0.7, 2.0, 5.0],
        ),
        # The end of the law passes the end of the interval.
        (
            x -> mass(_Ending(x[1], x[2]), 0.5, 2.0) +
                logmass(_Ending(x[1], x[2]), 0.5, 2.0),
            [3.0, 0.7], [1.2, 0.4],
        ),
    )
    for (f, a, b) in cases, (recorded, replayed) in ((a, b), (b, a))
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        gradient = similar(replayed)
        ReverseDiff.gradient!(gradient, tape, replayed)
        @test gradient ≈ ForwardDiff.gradient(f, replayed) rtol = 1.0e-8
        @test ReverseDiff.value(tape.tape.output) ≈ f(replayed) rtol = 1.0e-10
    end
end

# The form of a tilted window depends on the delay, the tilt and the point: a
# closed form, a series of as many terms as it needs, or quadrature.
@testitem "A compiled tape of a tilted window replays anywhere" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    functions = (cdf, logcdf, ccdf, logccdf, pdf, logpdf)
    # The parameters of the delay, the tilt, the window's end and the point.
    points = (
        [2.0, 1.5, 0.25, 2.0, 3.0], [2.4, 1.1, 0.0, 2.0, 1.2],
        [0.7, 0.4, -0.9, 1.0, 9.0],
    )
    for delay in (Gamma, LogNormal, Weibull, LogLogistic), f in functions
        function g(x)
            window = ExponentiallyTilted(0.0, x[4], x[3])
            return f(convolved(delay(x[1], x[2]), window), x[5])
        end
        for recorded in points, replayed in points
            recorded === replayed && continue
            tape = ReverseDiff.compile(ReverseDiff.GradientTape(g, recorded))
            gradient = similar(replayed)
            ReverseDiff.gradient!(gradient, tape, replayed)
            fresh = ForwardDiff.gradient(g, replayed)
            @test gradient ≈ fresh rtol = 1.0e-8 atol = 1.0e-10
            value = ReverseDiff.value(tape.tape.output)
            @test value ≈ g(replayed) rtol = 1.0e-10
        end
    end
end

# Near no tilt each function of the window is a series.
@testitem "A compiled tape of a tilted law replays across no tilt" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    functions = (
        (d, x) -> pdf(d, x), (d, x) -> logpdf(d, x), (d, x) -> cdf(d, x),
        (d, x) -> logcdf(d, x), (d, x) -> ccdf(d, x), (d, x) -> logccdf(d, x),
        (d, x) -> quantile(d, x / 3), (d, x) -> mean(d), (d, x) -> var(d),
        (d, x) -> logpdf(convolved(d, Gamma(2.0, 1.5)), x),
        (d, x) -> logccdf(convolved(d, Gamma(2.0, 1.5)), x),
    )
    tilts = (1.2, 0.0, 1.0e-9, -1.0e-9, -40.0)
    for f in functions, recorded in tilts, replayed in tilts
        g(v) = f(ExponentiallyTilted(v[1], v[2], v[3]), v[4])
        at(r) = [0.1, 2.0, r, 0.7]
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(g, at(recorded)))
        gradient = zeros(4)
        ReverseDiff.gradient!(gradient, tape, at(replayed))
        fresh = ForwardDiff.gradient(g, at(replayed))
        @test gradient ≈ fresh rtol = 1.0e-8 atol = 1.0e-12
        value = ReverseDiff.value(tape.tape.output)
        @test value ≈ g(at(replayed)) rtol = 1.0e-12
    end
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

# A law of another type is rebuilt from its `params`, and one whose `params` do
# not build it is refused.
@testitem "A tape rebuilds a law of another type or says it cannot" tags = [
    :ad, :reversediff_compiled,
] begin
    using ADFixtures: _GatedExponential
    using ConvolvedDistributions, Distributions
    import ForwardDiff, ReverseDiff

    f(x) = cdf(
        convolved(_GatedExponential(x[1], x[2], x[3]), Gamma(2.0, 0.7)), x[4]
    )
    tape = ReverseDiff.compile(
        ReverseDiff.GradientTape(f, [2.0, 1.0, 3.0, 3.4])
    )
    gradient = zeros(4)
    # The gate opens after the point, and closes before it.
    for x in ([2.0, 1.0, 3.0, 0.6], [1.4, 0.5, 2.0, 6.0])
        ReverseDiff.gradient!(gradient, tape, x)
        @test gradient ≈ ForwardDiff.gradient(f, x) rtol = 1.0e-8
    end

    struct Shifted{T} <: ContinuousUnivariateDistribution
        law::Gamma{T}
        shift::T
    end
    Distributions.params(d::Shifted) = (params(d.law)..., d.shift)
    Distributions.minimum(d::Shifted) = d.shift
    Distributions.maximum(::Shifted) = Inf
    Distributions.pdf(d::Shifted, x::Real) = pdf(d.law, x - d.shift)
    Distributions.cdf(d::Shifted, x::Real) = cdf(d.law, x - d.shift)
    Distributions.quantile(d::Shifted, p::Real) = quantile(d.law, p) + d.shift
    law(x) = Shifted(Gamma(x[1], x[2]), x[3])
    g(x) = cdf(convolved(law(x), Exponential(1.0)), 3.0)
    @test_throws "map_params" ReverseDiff.gradient(g, [2.0, 1.0, 0.5])

    # A parameter captured by the family of a mixed law cannot be reached, so
    # its tape gives the gradient it was recorded for and refuses a replay.
    spread(x) = mixed(m -> Normal(m, x[3]), Gamma(x[1], x[2]))
    h(x) = cdf(convolved(spread(x), Exponential(1.0)), 3.4)
    recorded = [2.0, 1.0, 3.0]
    @test ReverseDiff.gradient(h, recorded) ≈
        ForwardDiff.gradient(h, recorded)
    tape = ReverseDiff.compile(ReverseDiff.GradientTape(h, recorded))
    @test_throws ArgumentError ReverseDiff.gradient!(
        zeros(3), tape, [1.5, 1.2, 2.0]
    )
end

# Each function of a mixed law, where its family, its law or both are fitted.
@testitem "Every function of a mixed law replays on a tape" tags = [
    :ad, :reversediff, :reversediff_compiled,
] begin
    using ADFixtures: _Thinned
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: mass, logmass, pgf
    import ForwardDiff, ReverseDiff

    struct Spread{T}
        width::T
    end
    (f::Spread)(m) = Normal(m, f.width)

    thinned(x) = _Thinned(NegativeBinomial(x[1], x[2]))
    count = _Thinned(NegativeBinomial(1.5, 0.3))
    laws = (
        x -> mixed(thinned(x), Beta(x[3], x[4])),
        x -> mixed(thinned(x), Beta(2.0, 3.0)),
        x -> mixed(count, Beta(x[3], x[4])),
        x -> mixed(Spread(x[1]), Gamma(x[3], x[4])),
        x -> mixed(Spread(x[1]), Gamma(2.0, 1.0)),
        x -> mixed(Spread(1.5), Gamma(x[3], x[4])),
    )
    at_a_point = map(
        f -> d -> f(d, 2), (pdf, logpdf, cdf, ccdf, logcdf, logccdf)
    )
    functions = (
        at_a_point..., mean, var, d -> quantile(d, 0.7),
        d -> mass(d, 1, 3), d -> logmass(d, 1, 3),
    )
    points = ([1.5, 0.3, 2.0, 3.0], [0.6, 0.7, 1.2, 0.9])
    function check(g, recorded, replayed)
        fresh = ForwardDiff.gradient(g, replayed)
        @test ReverseDiff.gradient(g, replayed) ≈ fresh rtol = 1.0e-6 atol =
            1.0e-10
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(g, recorded))
        gradient = ReverseDiff.gradient!(zeros(4), tape, replayed)
        @test gradient ≈ fresh rtol = 1.0e-6 atol = 1.0e-10
        @test ReverseDiff.value(tape.tape.output) ≈ g(replayed) rtol = 1.0e-10
        return nothing
    end
    for law in laws, f in functions
        check(x -> f(law(x)), points...)
        check(x -> f(law(x)), reverse(points)...)
    end
    for law in laws[1:3]
        check(x -> pgf(law(x), 0.4), points...)
    end
end

# The fields of a callable struct are rebuilt with the law that holds it.
@testitem "A tape rebuilds the family of a mixed law from its fields" tags = [
    :ad, :reversediff, :reversediff_compiled,
] begin
    using ADFixtures: _Thinned
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: extinction_probability
    import ForwardDiff, ReverseDiff

    struct Spread{T, W}
        half::T
        widths::W
        scale::Int
    end
    (f::Spread)(m) = Normal(m, f.scale * f.half + sum(f.widths))
    # No field can hold a number that is differentiated.
    struct Fixed
        width::Float64
        unit::Symbol
    end
    (f::Fixed)(m) = Normal(m, f.width)

    extinct(d) = extinction_probability(d; generations = 20)
    count = NegativeBinomial(0.5, 0.1)
    cases = (
        # The parameters of the law alone, of the count alone and of both.
        x -> extinct(mixed(_Thinned(count), Beta(x[1], x[2]))),
        x -> extinct(
            mixed(_Thinned(NegativeBinomial(x[1], x[3])), Beta(2.0, 3.0))
        ),
        x -> extinct(
            mixed(_Thinned(NegativeBinomial(x[1], x[3])), Beta(x[2], 3.0))
        ),
        # Numbers and a tuple, in a family of continuous laws.
        x -> cdf(
            convolved(
                mixed(Spread(x[3], (x[1], 0.2), 2), Gamma(x[1], x[2])),
                Exponential(1.0)
            ), 3.4
        ),
        x -> cdf(
            convolved(
                mixed(Fixed(1.5, :day), Gamma(x[1], x[2])), Exponential(x[3])
            ), 3.4
        ),
    )
    points = ([2.0, 1.0, 0.1], [0.6, 2.5, 0.7], [5.0, 0.4, 0.3])
    for f in cases, recorded in points
        @test ReverseDiff.gradient(f, recorded) ≈
            ForwardDiff.gradient(f, recorded) rtol = 1.0e-8 atol = 1.0e-12
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        for replayed in points
            gradient = ReverseDiff.gradient!(zeros(3), tape, replayed)
            fresh = ForwardDiff.gradient(f, replayed)
            @test gradient ≈ fresh rtol = 1.0e-8 atol = 1.0e-12
            value = ReverseDiff.value(tape.tape.output)
            @test value ≈ f(replayed) rtol = 1.0e-10
        end
    end
end

# `logmass` reads a mass that underflows from the log of whichever tail is
# smaller, which a replay has to choose again.
@testitem "A compiled tape of a log mass replays in the other tail" tags = [
    :ad, :reversediff_compiled,
] begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: logmass
    import ForwardDiff, ReverseDiff

    delay(x) = Gamma(x[1], x[2])
    window = Uniform(0.0, 1.0)
    cases = (
        (
            x -> convolved(delay(x), window; method = NumericSolver()),
            [1.0e3, 1.0e-2], (3.6, 10.4, 26.0),
        ),
        (x -> difference(delay(x), window), [1.0e3, 1.0e-2], (2.5, 9.0, 24.0)),
        (
            x -> product(delay(x), LogNormal(0.0, 0.05)),
            [400.0, 0.01], (0.35, 4.0, 25.0),
        ),
    )
    for (law, p, places) in cases
        f(x) = logmass(law(x), x[3], x[3] + 0.1)
        @test f([p; first(places)]) < -370 && f([p; last(places)]) < -370
        for recorded in places, replayed in places
            tape = ReverseDiff.compile(
                ReverseDiff.GradientTape(f, [p; recorded])
            )
            x = [p; replayed]
            gradient = ReverseDiff.gradient!(similar(x), tape, x)
            @test gradient ≈ ForwardDiff.gradient(f, x) rtol = 1.0e-9
        end
    end
end
