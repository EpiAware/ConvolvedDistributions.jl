@testsnippet PointMassReference begin
    using Distributions
    using Integrals: IntegralProblem, QuadGKJL, solve

    # The CDF, survival and density of an operation on a censored delay `l` and
    # `o`: the masses of `l` one by one, and quadrature between them. `part`
    # gives the value of `o` for one of `l`, and `slope` its derivative in the
    # point.
    function point_mass_reference(l, o, part, slope, below)
        inner, lo, hi = l.uncensored, l.lower, l.upper
        masses = ((lo, cdf(inner, lo)), (hi, ccdf(inner, hi)))
        F, S = below ? (cdf, ccdf) : (ccdf, cdf)
        ks = (
            t -> F(o, part(t)), t -> S(o, part(t)),
            t -> pdf(o, part(t)) * slope(t),
        )
        return map(ks) do k
            prob = IntegralProblem((t, _) -> pdf(inner, t) * k(t), (lo, hi))
            sum(m * k(t) for (t, m) in masses) +
                solve(prob, QuadGKJL(); reltol = 1.0e-11, abstol = 0).u
        end
    end
end

@testitem "delays with point masses match a reference" setup = [
    PointMassReference,
] begin
    # The last two hold little mass at the ends.
    delays = (
        censored(LogNormal(); lower = 0.5, upper = 3.0),
        censored(LogNormal(1.0, 0.5); lower = 0.3, upper = 12.0),
        censored(Gamma(3.0, 1.0); lower = 0.05, upper = 20.0),
    )
    o = Gamma(2.0, 1.5)
    one_(t) = 1.0
    for l in delays, z in (0.4, 1.4, 3.6, 9.0)
        cases = (
            (convolved(l, o), t -> z - t, one_, true),
            (convolved(o, l), t -> z - t, one_, true),
            (difference(o, l), t -> z + t, one_, true),
            (difference(l, o), t -> t - z, one_, false),
            (product(l, o), t -> z / t, inv, true),
            (product(o, l), t -> z / t, inv, true),
            (ratio(o, l), t -> z * t, identity, true),
        )
        for (d, part, slope, below) in cases
            c, s, p = point_mass_reference(l, o, part, slope, below)
            @test cdf(d, z) ≈ c rtol = 1.0e-7
            @test ccdf(d, z) ≈ s rtol = 1.0e-7
            @test pdf(d, z) ≈ p rtol = 1.0e-7
        end
    end
    # The upper mass sits where the numerator of a ratio meets its end.
    d = ratio(delays[1], o)
    h = 1.0e-5
    for z in (1.39, 1.4, 1.41)
        @test pdf(d, z) ≈ (cdf(d, z + h) - cdf(d, z - h)) / 2h rtol = 1.0e-6
    end
end

@testitem "delays with point masses and a window" begin
    using ConvolvedDistributions: tilted_window_cdf
    using Distributions

    window = Uniform(0.0, 1.0)
    n = 2_000
    for l in (
                censored(LogNormal(); upper = 3),
                censored(LogNormal(); lower = 1),
                censored(Gamma(2.0, 1.0); lower = 0.5, upper = 2.0),
            ), x in (0.7, 1.4, 2.0, 3.5)
        # The CDF of the delay jumps, so the mean is over its pieces.
        cuts = sort!([x - 1; x; filter(c -> x - 1 < c < x, [0.5, 1.0, 2, 3])])
        ref = sum(zip(cuts, Iterators.drop(cuts, 1))) do (a, b)
            sum(cdf(l, a + (i - 0.5) * (b - a) / n) for i in 1:n) * (b - a) / n
        end
        for d in (
                convolved(l, window), convolved(window, l),
                convolved(l, window; method = NumericSolver()),
            )
            @test cdf(d, x) ≈ ref atol = 1.0e-6
            @test ccdf(d, x) ≈ 1 - ref atol = 1.0e-6
            @test pdf(d, x) ≈ cdf(l, x) - cdf(l, x - 1) rtol = 1.0e-9
        end
        @test tilted_window_cdf(l, 0.0, 1.0, 1.0e-9, x) ≈ ref atol = 1.0e-6

        # Two delays and a window, against the mean over the window.
        for other in (Gamma(2.0, 1.5), Uniform(0.0, 2.0))
            two = convolved(other, l)
            three = convolved(other, l, window)
            mean_two = sum(cdf(two, x - (i - 0.5) / n) for i in 1:n) / n
            @test cdf(three, x) ≈ mean_two atol = 1.0e-6
            @test ccdf(three, x) ≈ 1 - mean_two atol = 1.0e-6
            @test pdf(three, x) ≈ cdf(two, x) - cdf(two, x - 1) rtol = 1.0e-7
        end
    end
end

@testitem "delays with point masses differentiate" begin
    using Distributions
    using ForwardDiff

    laws = (
        (v -> censored(Gamma(v[1], v[2]); upper = v[3]), [2.0, 1.0, 3.0]),
        (
            v -> censored(Gamma(v[1], v[2]); lower = 0.2, upper = v[3]),
            [1.5, 1.0, 3.0],
        ),
    )
    other, window = Gamma(2.0, 1.5), Uniform(0.0, 1.0)
    combine = (
        l -> convolved(l, window), l -> convolved(l, other),
        l -> ratio(other, l), l -> convolved(l, other, window),
    )
    h = 1.0e-5
    for (make, v) in laws, op in combine, f in (ccdf, logpdf),
            x in (0.9, 2.7, 3.5)

        g(v) = f(op(make(v)), x)
        fd = map(1:3) do i
            e = h .* (1:3 .== i)
            (g(v .+ e) - g(v .- e)) / 2h
        end
        @test ForwardDiff.gradient(g, v) ≈ fd rtol = 1.0e-5 atol = 1.0e-6
    end
end

@testitem "sums of several delays with point masses" begin
    using Distributions
    using ForwardDiff

    l = censored(LogNormal(); lower = 1.0, upper = 3.0)
    k = censored(Gamma(2.0, 1.0); lower = 0.5, upper = 2.0)
    g = Gamma(2.0, 1.5)
    ref = convolved(l, convolved(k, g))
    sums = (
        convolved(l, k, g), convolved(k, g, l), convolved(g, l, k),
        convolved(convolved(l, k), g),
    )
    for d in sums
        for x in (2.0, 4.0, 6.3), f in (cdf, ccdf, pdf)
            @test f(d, x) ≈ f(ref, x) rtol = 1.0e-9
        end
    end

    @test (@inferred cdf(convolved(l, g), 2.0)) isa Float64

    # The masses inside the support of these cannot be seen.
    @test_throws "point masses" convolved(l, k, l)
    @test_throws "point masses" difference(product(l, k), g)
    @test_throws "point masses" convolved(MixtureModel([l, k]), l, k)
    fourier = convolved(l, g; method = FourierSolver())
    @test_throws "point masses" cdf(fourier, 3.0)
end

@testitem "mixtures that hold point masses" begin
    using Distributions
    using ForwardDiff

    g, k = Gamma(2.0, 1.0), Gamma(5.0, 1.0)
    # A mass at the bottom, at the top and in the middle of the support.
    mixtures = (
        MixtureModel([censored(g; lower = 1), k], [0.5, 0.5]),
        MixtureModel([censored(k; upper = 6.0), Uniform(0.0, 3.0)], [0.4, 0.6]),
        MixtureModel([censored(g; lower = 1.0, upper = 3.0), k], [0.5, 0.5]),
        MixtureModel([censored(g; lower = 1.0), censored(k; lower = 1.0)]),
    )
    window, other = Uniform(0.0, 1.0), Gamma(3.0, 1.0)
    combine = (
        c -> convolved(c, window), c -> convolved(window, c),
        c -> convolved(c, window; method = NumericSolver()),
        c -> convolved(c, other), c -> difference(c, other),
        c -> difference(other, c), c -> product(c, other),
        c -> ratio(other, c), c -> convolved(c, other, window),
        c -> convolved(c, censored(other; lower = 0.5)),
    )
    for m in mixtures, op in combine, f in (cdf, ccdf, pdf),
            x in (0.8, 1.5, 6.5)

        parts = sum(zip(components(m), probs(m))) do (c, p)
            p * f(op(c), x)
        end
        @test f(op(m), x) ≈ parts rtol = 1.0e-9 atol = 1.0e-14
    end
    @test cdf(convolved(window, mixtures[1]), 1.5) ≈ 0.0914430021 atol = 1.0e-9

    law(v) = MixtureModel(
        [censored(LogNormal(v[1], 0.8); lower = v[2]), LogNormal(1.5, 0.5)],
        [v[3], 1 - v[3]]
    )
    v, h = [0.2, 0.9, 0.4], 1.0e-5
    for op in combine[[1, 4]], f in (cdf, logpdf)
        s(v) = f(op(law(v)), 2.3)
        fd = map(1:3) do i
            e = h .* (1:3 .== i)
            (s(v .+ e) - s(v .- e)) / 2h
        end
        @test ForwardDiff.gradient(s, v) ≈ fd rtol = 1.0e-6 atol = 1.0e-8
    end
end

@testitem "a delay with no spread is refused where a density is needed" begin
    using Distributions

    delay, window = Gamma(2.0, 1.0), Uniform(0.0, 1.0)
    for (none, value) in (
            (LogNormal(0.8, 0.0), exp(0.8)), (Normal(2.0, 0.0), 2.0),
        )
        fixed = DiscreteNonParametric([value], [1.0])
        for law in (
                part -> convolved(part, delay),
                part -> convolved(delay, part, window),
                part -> convolved(part, window),
                part -> difference(delay, part),
                part -> ratio(delay, part),
            )
            @test_throws "use `DiscreteNonParametric([" law(none)
            @test cdf(law(fixed), 2.6) ≈
                cdf(law(typeof(none)(none.μ, 1.0e-8)), 2.6) atol = 1.0e-7
        end
        @test_throws "σ = 0" convolved(truncated(none; upper = 9.0), delay)
        @test_throws "use `family(" mixed(Poisson, none)
    end
    @test_throws "σ = 0" product(LogNormal(0.8, 0.0), delay)
    # A sum of `Normal`s needs no density.
    @test cdf(convolved(Normal(2.0, 0.0), Normal(1.0, 1.0)), 3.4) ≈
        cdf(Normal(3.0, 1.0), 3.4)
end
