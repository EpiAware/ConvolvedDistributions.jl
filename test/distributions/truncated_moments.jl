@testitem "Cumulants of truncated laws match 256-bit integrals" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    # Tanh-sinh quadrature of the density in 256-bit arithmetic.
    cases = (
        (Gamma(2.0, 1.5), nothing, 5.0) => (
            2.2967144224877707, 1.5438898751704881,
            0.5780278798382813, -2.080076601114488,
        ),
        (Gamma(2.0, 3.0), nothing, 21.0) => (
            5.864968287194, 15.551195606028683,
            64.47547382048069, 216.18105179361345,
        ),
        (Gamma(0.4, 3.0), nothing, 5.0) => (
            0.8702498284016925, 1.2489636574623957,
            2.281792669342166, 3.165983959958044,
        ),
        (LogNormal(1.6, 0.5), nothing, 21.0) => (
            5.5758900143849655, 8.241861605714691,
            32.87451485263684, 181.42112151413272,
        ),
        (LogNormal(1.6, 0.5), nothing, 2.0) => (
            1.6649970005250572, 0.06883707887912092,
            -0.01727282338852283, 0.0023008526798035975,
        ),
        (LogNormal(1.6, 0.5), 3.0, 3.2) => (
            3.1009410576413354, 0.0033305473329273408,
            -3.756991960769948e-6, -1.32974801657625e-5,
        ),
        (Weibull(0.6, 2.0), nothing, 5.0) => (
            1.1997973316213322, 1.6522205178689089,
            2.509488953139613, 1.1193741863330082,
        ),
        (Weibull(2.0, 4.0), 1.0, 6.0) => (
            3.2999689153725535, 1.6870497008277396,
            0.3908226884469623, -2.7123299839725523,
        ),
        (Normal(3.0, 1.0), 0.0, 5.0) => (
            2.949217010325121, 0.8731486399754057,
            -0.14883720944572346, -0.2689430701792978,
        ),
        (Normal(3.0, 1.0), 0.0, nothing) => (
            3.004437839042126, 0.9866667884582592,
            0.03568013687657047, -0.08104622201518188,
        ),
        (Gamma(2.0, 1.5), 1.0, nothing) => (
            3.4, 4.14,
            13.068, 59.9724,
        ),
        (LogNormal(0.5, 0.4), 1.0, nothing) => (
            1.8982278280141784, 0.4978882801051066,
            0.5463180911979811, 1.0106960959149114,
        ),
        (LogNormal(0.5, 1.0), 1.0, nothing) => (
            3.6685737394418942, 15.409095440268302,
            364.34560922799324, 24370.5304909204,
        ),
        (Gamma(2.0, 1.0), 30.0, 40.0) => (
            31.031658050228103, 1.057480682354067,
            2.1274843834348163, 6.139348340213038,
        ),
    )
    for ((law, lower, upper), expected) in cases
        got = cumulants(truncated(law, lower, upper))
        @test all(isapprox.(got, expected; rtol = 1.0e-8))
    end
end

@testitem "Truncated laws whose cumulants are those of another law" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    whole = truncated(Gamma(3.0, 1.5); upper = 8.0)
    sum_of_two = convolved(Gamma(2.0, 1.5), Gamma(1.0, 1.5))
    three = DiscreteNonParametric([1.0, 2.5, 6.0], [0.2, 0.3, 0.5])
    pairs = (
        truncated(sum_of_two; upper = 8.0) => cumulants(whole),
        truncated(whole; upper = 9.0) => cumulants(whole),
        # A bound past the support is moved to its end.
        truncated(Gamma(3.0, 1.5), -1.0, 8.0) => cumulants(whole),
        truncated(Gamma(3.0, 1.5) + 1.0; upper = 9.0) =>
            cumulants(whole) .+ (1, 0, 0, 0),
        truncated(Gamma(2.0, 1.0); upper = 1.0e4) =>
            cumulants(Gamma(2.0, 1.0)),
        # What is left of these is the same law, moved.
        truncated(Exponential(2.0); lower = 3.0) => (5.0, 4.0, 16.0, 96.0),
        truncated(Geometric(0.3); lower = 4) =>
            cumulants(Geometric(0.3)) .+ (4, 0, 0, 0),
        truncated(Uniform(0.0, 4.0); upper = 1.0) =>
            cumulants(Uniform(0.0, 1.0)),
        truncated(three; upper = 3.0) =>
            cumulants(DiscreteNonParametric([1.0, 2.5], [0.4, 0.6])),
        truncated(-1.0 * Gamma(3.0, 1.5); lower = -8.0) =>
            cumulants(whole) .* (-1, 1, -1, 1),
    )
    for (d, expected) in pairs
        got = cumulants(d)
        @test all(isapprox.(got, expected; rtol = 1.0e-8, atol = 1.0e-12))
    end

    counts = truncated(Poisson(2.0); lower = 1)
    m1, m2 = 2 / (1 - exp(-2)), 6 / (1 - exp(-2))
    @test cumulants(counts)[1] ≈ m1
    @test cumulants(counts)[2] ≈ m2 - m1^2

    mix = MixtureModel([Gamma(2.0, 1.0), Gamma(9.0, 1.0)], [0.4, 0.6])
    kept = [0.4, 0.6] .* cdf.(components(mix), 8.0)
    parts = truncated.(components(mix); upper = 8.0)
    @test all(
        cumulants(truncated(mix; upper = 8.0)) .≈
            cumulants(MixtureModel(parts, kept ./ sum(kept)))
    )
end

@testitem "The four moments of a sum with a truncated part" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    delay = Gamma(2.0, 1.0)
    seen = truncated(LogNormal(1.6, 0.5); upper = 21.0)
    k = cumulants(seen)
    v = k[2] + 2.0
    nested = convolved(delay, convolved(seen, Dirac(0)))
    for d in (convolved(delay, seen), nested)
        @test mean(d) ≈ k[1] + 2.0
        @test var(d) ≈ v
        @test skewness(d) ≈ (k[3] + 4.0) / v^1.5
        @test kurtosis(d) ≈ (k[4] + 12.0) / v^2
    end
    @test skewness(difference(delay, seen)) ≈ (4.0 - k[3]) / v^1.5
    few = compound(truncated(Poisson(2.0); lower = 1), delay)
    @test mean(few) ≈ 4 / (1 - exp(-2))

    # The truncated form of a sum has the four too.
    total = truncated(convolved(delay, Gamma(3.0, 1.0)); upper = 6.0)
    k = cumulants(truncated(Gamma(5.0, 1.0); upper = 6.0))
    @test mean(total) ≈ k[1]
    @test var(total) ≈ k[2]
    @test skewness(total) ≈ k[3] / k[2]^1.5
    @test kurtosis(total) ≈ k[4] / k[2]^2
end

@testitem "An open end of a heavy tail" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    # What is left of a `Pareto` is another, whose fourth moment is infinite.
    k = cumulants(truncated(Pareto(3.5, 1.0); lower = 2.0))
    v = var(Pareto(3.5, 2.0))
    @test k[1] ≈ mean(Pareto(3.5, 2.0))
    @test k[2] ≈ v rtol = 1.0e-7
    @test k[3] ≈ skewness(Pareto(3.5, 2.0)) * v^1.5 rtol = 1.0e-7
    @test k[4] == Inf
    # The fourth is finite here, but no `Float64` is far enough out to find it.
    @test isnan(cumulants(truncated(Pareto(4.1, 1.0); lower = 2.0))[4])

    k = cumulants(truncated(TDist(3.0); upper = 0.0))
    @test k[1] ≈ -2 * sqrt(3) / π
    @test k[2] ≈ 3 - k[1]^2 rtol = 1.0e-7
    @test k[3] == -Inf
    @test k[4] == Inf
    @test cumulants(truncated(Cauchy(); lower = 0.0))[1] == Inf
    @test_throws "censored Gamma" cumulants(
        truncated(censored(Gamma(2.0, 1.0); upper = 5.0); upper = 4.0)
    )
end

@testitem "Truncated mixtures with parts far apart" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    # A mixture is that of its truncated parts, however wide the gap and
    # however little is on the far side of it.
    function cut_parts(laws, weights, lower, upper)
        cut = [truncated(law, lower, upper) for law in laws]
        kept = [w * c.tp for (w, c) in zip(weights, cut)]
        some = kept .> 0
        return cumulants(MixtureModel(cut[some], kept[some] ./ sum(kept)))
    end
    apart = (
        ([Normal(0.0, 1.0), Normal(1000.0, 1.0)], [0.99, 0.01]),
        ([Gamma(2.0, 1.0), Gamma(1.0e4, 0.1)], [1 - 1.0e-9, 1.0e-9]),
        ([Poisson(2.0), Poisson(400.0)], [0.9, 0.1]),
        ([Normal(-500.0, 0.1), Gamma(2.0, 1.0)], [0.2, 0.8]),
    )
    for (laws, weights) in apart, (lower, upper) in ((1, nothing), (nothing, 4))
        got = cumulants(truncated(MixtureModel(laws, weights), lower, upper))
        expected = cut_parts(laws, weights, lower, upper)
        @test all(isapprox.(got, expected; rtol = 1.0e-8))
    end

    # The mixture is inside another law here.
    delay, far = Gamma(2.0, 1.0), Normal(1000.0, 1.0)
    weights = [0.99, 0.01]
    mix = MixtureModel([Gamma(3.0, 1.0), far], weights)
    inside = (
        x -> convolved(x, delay), x -> convolved(delay, x),
        x -> convolved(convolved(x, delay), Uniform(0.0, 1.0)),
        x -> difference(x, delay), x -> difference(delay, x),
    )
    for make in inside
        got = cumulants(truncated(make(mix); lower = 1.0))
        laws = [make(Gamma(3.0, 1.0)), make(far)]
        expected = cut_parts(laws, weights, 1.0, nothing)
        @test all(isapprox.(got, expected; rtol = 1.0e-7))
    end
    apart = MixtureModel([Gamma(3.0, 1.0), Gamma(1.0e4, 0.1)], weights)
    for make in (x -> product(x, delay), x -> ratio(x, Gamma(8.0, 1.0)))
        got = cumulants(truncated(make(apart); upper = 1.0e4))
        laws = make.(components(apart))
        expected = cut_parts(laws, weights, nothing, 1.0e4)
        @test all(isapprox.(got, expected; rtol = 1.0e-7))
    end
end

@testitem "Truncated laws with values off the whole numbers" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    table = DiscreteNonParametric([0.5, 1.5, 3.25], [0.2, 0.3, 0.5])
    cases = (
        (Poisson(2.0) + 0.5, 0.5:60),
        (0.5 * Poisson(2.0), 0:0.5:30),
        (-0.5 * Poisson(2.0), -30:0.5:0),
        (-0.25 * Binomial(9, 0.4) + 2.0, -0.25:0.25:2),
        (2.0 * table, [1.0, 3.0, 6.5]),
        (MixtureModel([table, table + 0.25]), 0.5:0.25:3.5),
        (MixtureModel([Poisson(2.0) + 0.5, Poisson(3.0)]), 0:0.5:60),
        (MixtureModel([Dirac(2.5), Dirac(0.5)], [0.2, 0.8]), [0.5, 2.5]),
    )
    for (d, values) in cases,
            (lower, upper) in ((nothing, 3), (values[2], nothing))

        kept = filter(
            x -> something(lower, -Inf) <= x <= something(upper, Inf), values
        )
        p = pdf.(d, kept)
        expected = cumulants(DiscreteNonParametric(kept, p ./ sum(p)))
        got = cumulants(truncated(d, lower, upper))
        @test all(isapprox.(got, expected; rtol = 1.0e-9, atol = 1.0e-12))
    end

    # The values of a sum are not listed anywhere, and a random sum of delays
    # has a mass at zero.
    refused = (
        convolved(Poisson(2.0), table), difference(table, Poisson(2.0)),
        compound(Poisson(1.0), Gamma(2.0, 1.0)),
    )
    for d in refused, f in (mean, var, skewness, kurtosis, cumulants)
        @test_throws ArgumentError f(truncated(d; upper = 4.0))
    end
    cases = truncated(compound(Poisson(2.0), Poisson(3.0)); upper = 9)
    p = pdf.(cases, 0:9)
    @test mean(cases) ≈ sum(p .* (0:9))
end
