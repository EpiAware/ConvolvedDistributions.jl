@testsnippet CountAverage begin
    using Distributions

    # `f(k)` averaged over a count, up to a value it does not pass.
    average(f, count, top = 80) = sum(pdf(count, k) * f(k) for k in 0:top)
end

@testitem "a count beside several other parts of a sum" setup = [
    CountAverage,
] begin
    using ConvolvedDistributions: is_exact

    count = Poisson(2.0)
    pairs = (
        (Gamma(2.0, 1.0), LogNormal(0.0, 1.0)),
        (Exponential(1.0), Uniform(0.0, 1.0)),
        (Weibull(1.5, 2.0), Normal(0.0, 0.5)),
        (DiscreteNonParametric([0.5, 1.0], [0.4, 0.6]), Gamma(2.0, 1.0)),
        (censored(LogNormal(); upper = 3.0), Gamma(2.0, 1.0)),
    )
    for (a, b) in pairs
        rest = convolved(a, b)
        sums = (
            convolved(count, a, b), convolved(a, count, b),
            convolved(a, b, count), convolved(count, rest),
            convolved(convolved(count, b), a), convolved(rest, count),
        )
        zs = [0.7, 1.0, 4.0, 12.5]
        for f in (pdf, cdf, ccdf), d in sums
            reference = [average(k -> f(rest, z - k), count) for z in zs]
            @test f.(d, zs) ≈ reference rtol = 1.0e-8
            f === ccdf || @test f(d, zs) ≈ reference rtol = 1.0e-8
        end
        d = first(sums)
        @test is_exact(d)
        @test logpdf(d, 4.0) ≈ log(pdf(d, 4.0))
        @test logccdf(d, 4.0) ≈ log(ccdf(d, 4.0))
        @test cdf(d, quantile(d, 0.4)) ≈ 0.4
    end

    # Several counts add up to one first.
    other = Geometric(0.3)
    rest = convolved(Gamma(2.0, 1.0), LogNormal())
    d = convolved(count, Gamma(2.0, 1.0), other, LogNormal())
    counts = convolved(count, other)
    @test pdf(d, 6.2) ≈ average(k -> pdf(rest, 6.2 - k), counts) rtol = 1.0e-12

    # Delays that all have point masses are fine beside a count.
    l = censored(LogNormal(); upper = 3.0)
    k = censored(LogNormal(); upper = 2.0)
    @test cdf(convolved(count, l, k), 5.3) ≈
        average(i -> cdf(convolved(l, k), 5.3 - i), count) rtol = 1.0e-12
end

@testitem "a count that varies far more than the delay" setup = [
    CountAverage,
] begin
    counts = (Poisson(1000.0), Binomial(5000, 0.3), NegativeBinomial(2.0, 0.01))
    for count in counts, delay in (Gamma(2.0, 1.0), LogNormal(1.0, 1.5))
        d = convolved(count, delay)
        for f in (pdf, cdf, ccdf), z in mean(count) .+ (-60.0, 0.4, 40.0)
            reference = average(k -> f(delay, z - k), count, 5000)
            @test f(d, z) ≈ reference rtol = 1.0e-10
        end
    end
end

@testitem "a truncated count plus a delay in both orders" setup = [
    CountAverage,
] begin
    delay = Gamma(2.0, 1.0)
    counts = (
        truncated(Poisson(3.0), 1, 6), truncated(Poisson(3.0); lower = 1),
        truncated(NegativeBinomial(2.0, 0.3); upper = 9),
    )
    for count in counts, z in (0.5, 1.7, 6.0, 9.4, 25.0)
        for f in (pdf, cdf, ccdf)
            reference = average(k -> f(delay, z - k), count)
            @test f(convolved(count, delay), z) ≈ reference rtol = 1.0e-10
            @test f(convolved(delay, count), z) ≈ reference rtol = 1.0e-10
        end
    end
end

@testitem "a count plus a delay beside another law" setup = [
    CountAverage,
] begin
    # The density of the sum jumps, or has a corner, at every whole number.
    count = Poisson(2.0)
    other = Gamma(3.0, 0.4)
    for delay in (Exponential(1.0), Gamma(2.0, 1.0), Uniform(0.0, 1.0))
        both = convolved(count, delay)
        for f in (pdf, cdf, ccdf), z in (-1.3, 0.7, 1.6, 3.3)
            @test f(difference(both, other), z) ≈
                average(k -> f(difference(delay, other), z - k), count) rtol =
                1.0e-9
            @test f(difference(other, both), z) ≈
                average(k -> f(difference(other, delay), z + k), count) rtol =
                1.0e-9
        end
        for f in (pdf, cdf), z in (0.7, 1.6, 6.3)
            moved(k) = delay + float(k)
            @test f(product(both, other), z) ≈
                average(k -> f(product(moved(k), other), z), count) rtol =
                1.0e-9
            @test f(ratio(both, other), z) ≈
                average(k -> f(ratio(moved(k), other), z), count) rtol = 1.0e-9
            @test f(ratio(other, both), z) ≈
                average(k -> f(ratio(other, moved(k)), z), count) rtol = 1.0e-9
        end
    end

    # Inside a truncation, against a difference with the count on its own.
    both = convolved(count, Exponential(1.0))
    held = truncated(both; upper = 7.3)
    n = 20_000
    for z in (1.6, 4.3)
        h = z / n
        middle = sum(1:n) do i
            t = (i - 0.5) * h
            pdf(other, t) * cdf(held, z - t)
        end
        @test cdf(convolved(held, other), z) ≈ middle * h rtol = 1.0e-7
    end

    # A wide count, whose values are taken from the middle out.
    wide = Geometric(0.02)
    d = difference(convolved(wide, Gamma(2.0, 1.0)), other)
    inner = difference(Gamma(2.0, 1.0), other)
    for z in (-1.0, 30.0, 400.0)
        @test cdf(d, z) ≈ average(k -> cdf(inner, z - k), wide, 2000) rtol =
            1.0e-10
        @test pdf(d, z) ≈ average(k -> pdf(inner, z - k), wide, 2000) rtol =
            1.0e-10
    end
end

@testitem "a count that varies far more than the delay beside it" setup = [
    CountAverage,
] begin
    # Most values of the count put the delay past where its CDF is one or zero,
    # and those are added as the mass of the count.
    counts = (
        Poisson(60.0), Poisson(1000.0), Binomial(400, 0.3), Geometric(0.02),
    )
    delays = (Exponential(1.0), Gamma(2.0, 1.0), Normal(0.0, 2.0), LogNormal())
    for count in counts, delay in delays, p in (0.02, 0.5, 1 - 1.0e-9)
        # A whole number is the end of a delay from zero, where one term counts.
        whole = max(quantile(count, p), 1)
        for z in (whole, whole + 1.3)
            for f in (pdf, cdf, ccdf)
                @test f(convolved(count, delay), z) ≈
                    average(k -> f(delay, z - k), count, 3000) rtol = 1.0e-9
            end
            @test pdf(difference(count, delay), z) ≈
                average(k -> pdf(delay, k - z), count, 3000) rtol = 1.0e-9
            @test cdf(difference(count, delay), z) ≈
                average(k -> ccdf(delay, k - z), count, 3000) rtol = 1.0e-9
            @test cdf(difference(delay, count), -z) ≈
                average(k -> cdf(delay, k - z), count, 3000) rtol = 1.0e-9
        end
    end
end
