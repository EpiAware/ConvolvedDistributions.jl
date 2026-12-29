@testitem "Skewness and kurtosis match a sum over every outcome" begin
    using Distributions

    # From the chance of each value of a law of finitely many.
    function by_hand(values, chances)
        middle = sum(values .* chances)
        m2, m3, m4 = (sum((values .- middle) .^ k .* chances) for k in 2:4)
        return middle, m2, m3 / m2^1.5, m4 / m2^2 - 3
    end
    atoms(d) = (xs = float.(collect(support(d))); (xs, pdf.(d, xs)))
    function by_hand(op, x, y)
        (xs, ps), (ys, qs) = atoms(x), atoms(y)
        return by_hand(vec(op.(xs, ys')), vec(ps * qs'))
    end

    count = Binomial(6, 0.3)
    skewed = DiscreteNonParametric([-1.0, 2.0, 7.5], [0.5, 0.3, 0.2])
    mix = MixtureModel([Binomial(4, 0.2), Binomial(9, 0.7)], [0.6, 0.4])
    for x in (count, skewed, mix), y in (Bernoulli(0.2), skewed, mix)
        for (law, op) in ((convolved, +), (difference, -), (product, *))
            law === product && min(minimum(x), minimum(y)) < 0 && continue
            d = law(x, y)
            got = (mean(d), var(d), skewness(d), kurtosis(d))
            @test all(isapprox.(got, by_hand(op, x, y); atol = 1.0e-10))
        end
    end

    for value in (Bernoulli(0.4), Binomial(3, 0.6), Binomial(1, 1.0))
        d = compound(count, value)
        zs = 0:maximum(d)
        got = (mean(d), var(d), skewness(d), kurtosis(d))
        @test all(isapprox.(got, by_hand(zs, pdf.(d, zs)); rtol = 1.0e-10))
    end
end

@testitem "Skewness and kurtosis match the laws with a known answer" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    whole = Gamma(5.0, 1.5)
    pairs = (
        convolved(Gamma(2.0, 1.5), Gamma(3.0, 1.5)) => whole,
        convolved(Gamma(2.0, 1.5) + 1.0, Gamma(3.0, 1.5)) => whole,
        convolved(
            Gamma(2.0, 1.5), convolved(Gamma(1.0, 1.5), Gamma(2.0, 1.5))
        ) => whole,
        convolved(Gamma(4.0, 1.5), Dirac(3), Exponential(1.5)) => whole,
        convolved(Poisson(2.0), Dirac(1)) => Poisson(2.0),
        difference(Normal(1.0, 2.0), Normal(3.0, 1.0)) => Normal(),
        product(LogNormal(0.2, 0.3), LogNormal(1.0, 0.4)) =>
            LogNormal(1.2, 0.5),
        ratio(Chisq(6.0), Chisq(20.0)) => FDist(6.0, 20.0),
    )
    for (d, law) in pairs
        _, v, third, fourth = cumulants(law)
        @test skewness(d) ≈ third / v^1.5 atol = 1.0e-12
        @test kurtosis(d) ≈ fourth / v^2 atol = 1.0e-12
    end

    # Worked out from the raw moments in 256-bit arithmetic.
    d = convolved(LogNormal(log(5.0), 0.5), Gamma(2.0, 1.0))
    @test mean(d) ≈ 7.665742265334131 rtol = 1.0e-14
    @test var(d) ≈ 11.117396350309667 rtol = 1.0e-14
    @test skewness(d) ≈ 1.4077389491022398 rtol = 1.0e-14
    @test kurtosis(d) ≈ 4.064189461215087 rtol = 1.0e-13

    # A geometric number of `Exponential` values is one, or nothing.
    m1, m2, m3, m4 = (0.7 * factorial(k) * (2.0 / 0.3)^k for k in 1:4)
    v = m2 - m1^2
    d = compound(Geometric(0.3), Exponential(2.0))
    @test skewness(d) ≈ (m3 - 3 * m1 * m2 + 2 * m1^3) / v^1.5
    @test kurtosis(d) ≈
        (m4 - 4 * m1 * m3 + 6 * m1^2 * m2 - 3 * m1^4) / v^2 - 3

    # Over a value drawn from a few, a mixture of scaled copies.
    share = DiscreteNonParametric([0.5, 2.0], [0.3, 0.7])
    d = ratio(Gamma(2.0, 1.5), share)
    parts = MixtureModel([Gamma(2.0, 3.0), Gamma(2.0, 0.75)], [0.3, 0.7])
    _, v, third, fourth = cumulants(parts)
    @test mean(d) ≈ mean(parts)
    @test var(d) ≈ v
    @test skewness(d) ≈ third / v^1.5
    @test kurtosis(d) ≈ fourth / v^2

    # A part that varies little keeps its digits.
    near = product(Gamma(1.0e18, 1.0e-12), Gamma(2.0, 1.0))
    @test var(near) ≈ 2.0e12
    @test skewness(near) ≈ skewness(Gamma(2.0, 1.0))
    @test kurtosis(near) ≈ kurtosis(Gamma(2.0, 1.0))
end

@testitem "The cumulants of a mixture and of single laws" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    parts = [Gamma(2.0, 1.5), LogNormal(0.5, 0.4)]
    mix = MixtureModel(parts, [0.3, 0.7])
    raw(d, k) = exp(k * 0.5 + (k * 0.4)^2 / 2)
    raw(d::Gamma, k) = prod(i -> 1.5 * (2.0 + i), 0:(k - 1))
    raw(k) = 0.3 * raw(parts[1], k) + 0.7 * raw(parts[2], k)
    m1, m2, m3, m4 = map(raw, (1, 2, 3, 4))
    v = m2 - m1^2
    expected = (
        m1, v, m3 - 3 * m1 * m2 + 2 * m1^3,
        m4 - 4 * m1 * m3 + 6 * m1^2 * m2 - 3 * m1^4 - 3 * v^2,
    )
    @test all(cumulants(mix) .≈ expected)
    moved = expected .* (2, 4, 8, 16) .+ (1, 0, 0, 0)
    @test all(cumulants(2.0 * mix + 1.0) .≈ moved)
    d = convolved(mix, Gamma(3.0, 1.0))
    @test mean(d) ≈ m1 + 3.0
    @test var(d) ≈ var(convolved(2.0 * mix, Gamma(12.0, 1.0))) / 4 ≈ v + 3.0
    @test skewness(d) ≈ (expected[3] + 6.0) / (v + 3.0)^1.5
    @test kurtosis(d) ≈ (expected[4] + 18.0) / (v + 3.0)^2

    # Those of laws that have the four functions already.
    laws = (
        Bernoulli(0.3), Binomial(7, 0.2), Poisson(2.0), Gamma(2.0, 1.5),
        DiscreteNonParametric([1.0, 2.0, 5.0], [0.2, 0.3, 0.5]),
    )
    for law in laws
        spread = std(law)
        own = (mean, var, skewness, kurtosis)
        powers = (1, 1, spread^3, spread^4)
        @test all(cumulants(law) .≈ map(f -> f(law), own) .* powers)
    end
    # A law of one value adds nothing past its mean.
    for law in (Dirac(2), Binomial(2, 1.0), DiscreteNonParametric([2], [1.0]))
        @test cumulants(law) == (2.0, 0.0, 0.0, 0.0)
        @test skewness(convolved(law, Poisson(3.0))) ≈ skewness(Poisson(3.0))
    end
end

@testitem "The cumulants of a tilted window at every tilt" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    # The formulas in 2000-bit arithmetic, where they do not cancel.
    setprecision(BigFloat, 2000) do
        sizes = (1.0e-9, 0.01, 0.3, 0.499, 0.501, 2.0, 30.0, 900.0)
        for z in sizes, s in (-1, 1)
            h = big(s * z) / 2
            csch2, coth1 = 1 / sinh(h)^2, coth(h)
            third = csch2 * coth1 / 4 - 2 / (2h)^3
            fourth = 6 / (2h)^4 - csch2 * coth1^2 / 4 - csch2^2 / 8
            d = ExponentiallyTilted(1.0, 3.0, s * z / 2)
            _, _, k3, k4 = cumulants(d)
            @test k3 ≈ Float64(8 * third) rtol = 1.0e-10
            @test k4 ≈ Float64(16 * fourth) rtol = 1.0e-10
        end
    end
    flat = cumulants(ExponentiallyTilted(1.0, 3.0, 0.0))
    @test all(isapprox.(flat, (2.0, 1 / 3, 0.0, -2 / 15); atol = 1.0e-14))
end

@testitem "Moments that do not exist, or that a part has no method for" begin
    using ConvolvedDistributions: cumulants
    using Distributions

    delay = Gamma(2.0, 1.0)
    late = LogNormal(1.0, 0.5)
    cut = truncated(late; upper = 5.0)
    laws = (
        convolved(delay, cut), convolved(delay, convolved(cut, late)),
        difference(cut, delay), product(delay, cut),
        convolved(delay, cut + 1.0),
        convolved(delay, MixtureModel([cut, cut], [0.5, 0.5])),
    )
    for d in laws, f in (mean, var, skewness, kurtosis)
        @test_throws ArgumentError f(d)
        @test_throws "truncated LogNormal" f(d)
    end
    few = compound(truncated(Poisson(2.0); upper = 5), delay)
    for f in (mean, var, skewness, kurtosis)
        @test_throws "truncated Poisson" f(few)
    end
    seen = convolved(delay, censored(late; upper = 5.0))
    @test_throws "`mean` for a censored LogNormal" mean(seen)
    @test_throws "`var` for a truncated LogNormal" cumulants(cut)

    # `Distributions` has these two of a truncated `Normal`, and no more.
    d = convolved(delay, truncated(Normal(); lower = 0.0))
    @test mean(d) ≈ 2 + sqrt(2 / π)
    @test var(d) ≈ 3 - 2 / π
    for f in (skewness, kurtosis)
        @test_throws "`skewness` for a truncated Normal" f(d)
        @test_throws ArgumentError f(ratio(delay, late))
    end

    # A moment past the second parameter of a `BetaPrime` is infinite.
    @test cumulants(BetaPrime(2.0, 3.5))[4] == Inf
    @test skewness(ratio(Gamma(2.0, 1.0), Gamma(3.5, 1.0))) < Inf
    @test kurtosis(ratio(Gamma(2.0, 1.0), Gamma(3.5, 1.0))) == Inf
    @test isnan(skewness(ratio(Normal(), Normal())))
    @test isnan(skewness(convolved(delay, Cauchy())))
end

@testitem "Skewness and kurtosis are inferred and allocate nothing" begin
    using Distributions

    delay = Gamma(2.0, 1.0)
    laws = (
        convolved(delay, LogNormal(0.5, 0.4)), difference(delay, Normal()),
        product(delay, Beta(2.0, 3.0)), compound(Poisson(2.0), delay),
        ratio(delay, Gamma(9.0, 1.0)),
        convolved(delay, ExponentiallyTilted(0.0, 1.0, 0.2)),
    )
    for d in laws, f in (mean, var, skewness, kurtosis)
        @test (@inferred f(d)) isa Float64
        f(d)
        @test (@allocated f(d)) == 0
    end
    single = convolved(Gamma(2.0f0, 1.0f0), Normal(0.0f0, 1.0f0))
    @test (@inferred skewness(single)) isa Float32
    @test (@inferred kurtosis(single)) isa Float32
end
