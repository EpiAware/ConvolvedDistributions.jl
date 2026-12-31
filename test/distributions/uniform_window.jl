# A delay plus a uniform window, which has a closed form for the density of any
# delay and for the `cdf` of many.

@testitem "closed forms of a window match quadrature" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    start, late = Uniform(0.0, 2.0), Uniform(1.0, 2.0)
    usual = (0.1, 0.5, 1.0, 2.0, 3.0, 6.0, 15.0)
    # The last number is how far quadrature is off for the density. It is worst
    # where the density is infinite at zero.
    for (delay, window, xs, slack) in (
            (Gamma(2.0, 1.5), start, usual, 1.0e-3),
            (Gamma(0.5, 3.0), late, usual, 1.0e-3),
            (Gamma(5.0, 0.8), Uniform(0.0, 4.0), usual, 1.0e-3),
            (LogNormal(1.5, 0.5), Uniform(0.0, 3.0), usual, 1.0e-3),
            (LogNormal(0.0, 1.0), Uniform(0.0, 1.0), usual, 1.0e-3),
            (LogNormal(2.0, 0.3), Uniform(1.0, 3.0), usual, 1.0e-3),
            (Weibull(1.5, 2.0), Uniform(0.0, 1.5), usual, 1.0e-3),
            (Weibull(0.7, 1.0), start, usual, 1.0e-2),
            (Weibull(3.0, 4.0), late, usual, 1.0e-3),
            (Exponential(2.0), start, (0.1, 1.0, 3.0, 8.0, 20.0), 1.0e-3),
            (Normal(2.0, 1.2), start, (-2.0, 0.5, 2.5, 4.5, 8.0), 1.0e-3),
            (Beta(2.0, 3.0), start, (0.05, 0.3, 0.7, 1.2, 2.2), 1.0e-3),
            (Erlang(3, 1.5), start, (0.5, 2.0, 4.5, 9.0, 15.0), 1.0e-3),
            (Chisq(4.0), start, (0.5, 2.0, 4.5, 9.0, 16.0), 1.0e-3),
            (Uniform(0.5, 2.5), start, (0.7, 0.8, 1.8, 3.0, 4.2), 1.0e-3),
            (InverseGamma(3.0, 2.0), start, (0.4, 1.0, 2.0, 4.0, 8.0), 1.0e-3),
            (InverseGamma(3.0, 0.5), start, (0.05, 0.2, 0.5, 1.0, 3.0), 1.0e-3),
            (Pareto(2.5, 1.0), start, (1.1, 1.5, 2.5, 4.0, 8.0), 1.0e-3),
            (LogLogistic(2.0, 3.0), start, (0.1, 1.0, 3.0, 8.0, 50.0), 1.0e-3),
            (LogLogistic(3.0, 1.5), start, (0.1, 1.0, 3.0, 8.0, 50.0), 1.0e-3),
        )
        numeric = convolved(delay, window; method = NumericSolver())
        for d in (convolved(delay, window), convolved(window, delay))
            for f in (cdf, logcdf, ccdf, logccdf, pdf, logpdf)
                @test evaluation_path(d, f) === :analytic
            end
            for x in xs
                @test cdf(d, x) ≈ cdf(numeric, x) atol = 1.0e-7
                @test ccdf(d, x) ≈ ccdf(numeric, x) atol = 1.0e-7
                @test logcdf(d, x) ≈ logcdf(numeric, x) atol = 1.0e-4
                @test logccdf(d, x) ≈ logccdf(numeric, x) atol = 1.0e-4
                @test pdf(d, x) ≈ pdf(numeric, x) atol = 1.0e-6 rtol = slack
                @test logpdf(d, x) ≈ logpdf(numeric, x) atol = slack
            end
            # A batch takes the same closed form.
            batch = collect(xs)
            for f in (cdf, pdf, logpdf)
                @test f(d, batch) ≈ map(x -> f(d, x), batch) rtol = 1.0e-14
            end
        end
    end
end

@testitem "the log and survival of a window agree with its cdf" begin
    using Distributions

    for (delay, window) in (
                (Gamma(2.0, 1.5), Uniform(0.0, 2.0)),
                (LogNormal(1.5, 0.5), Uniform(0.0, 3.0)),
                (Weibull(1.5, 2.0), Uniform(0.0, 1.5)),
            ), d in (convolved(delay, window), convolved(window, delay))
        xs = range(-1.0, 20.0; length = 40)
        for x in xs
            F, S = cdf(d, x), ccdf(d, x)
            # A tail rounds towards one, so its log is no better than that.
            @test F > 0 ? isapprox(logcdf(d, x), log(F); atol = 1.0e-12) :
                logcdf(d, x) == -Inf
            @test logccdf(d, x) ≈ log(S) atol = 1.0e-12
            @test F + S ≈ 1.0 atol = 1.0e-12
        end
        @test issorted(map(x -> -ccdf(d, x), xs))

        for (x, F) in ((-Inf, 0.0), (Inf, 1.0))
            @test cdf(d, x) == F && ccdf(d, x) == 1 - F
            @test logcdf(d, x) == log(F) && logccdf(d, x) == log(1 - F)
            @test pdf(d, x) == 0.0 && logpdf(d, x) == -Inf
        end
        for f in (cdf, logcdf, ccdf, logccdf, pdf, logpdf)
            @test isnan(f(d, NaN))
        end
    end

    narrow = convolved(Gamma(2.0, 1.0), Uniform(0.0, 1.0e-6))
    @test cdf(narrow, 25.0) <= 1.0
    @test logcdf(narrow, 25.0) <= 0.0

    # At the lower end of the support and just inside it, and far above.
    d = convolved(Gamma(2.0, 1.5), Uniform(1.0, 3.0))
    @test minimum(d) == 1.0
    @test cdf(d, 1.0) == pdf(d, 1.0) == 0.0
    @test cdf(d, 1.5) > 0.0 && pdf(d, 1.5) > 0.0
    @test isfinite(logpdf(d, 1000.0))
end

@testitem "a window differentiates in the parameters of the delay" begin
    using Distributions, ForwardDiff

    h = 1.0e-6
    for (delay, window, θ, x) in (
                (Gamma, Uniform(0.0, 2.0), [2.0, 1.5], 3.0),
                (LogNormal, Uniform(0.0, 3.0), [1.5, 0.5], 4.0),
                (Weibull, Uniform(0.0, 1.5), [1.5, 2.0], 2.5),
            ), f in (cdf, logcdf, ccdf, logccdf)
        value(v) = f(convolved(delay(v...), window), x)
        differences = map(1:2) do i
            e = h .* (1:2 .== i)
            (value(θ .+ e) - value(θ .- e)) / 2h
        end
        @test ForwardDiff.gradient(value, θ) ≈ differences atol = 1.0e-6
    end

    # The second derivative in the shape, against 60 digit arithmetic, for
    # windows down to one far narrower than the delay.
    for (θ, w, x, expected) in (
            ([2.0, 1.5], 1.0, 3.0, -0.25206364921496666),
            ([100.0, 2.0], 1.0, 160.0, -0.00876369700944641),
            ([100.0, 2.0], 0.001, 160.0, -0.008749943207551304),
            ([20.0, 2.0], 0.001, 12.0, -0.04685115831693783),
        )
        value(v) = logcdf(convolved(Gamma(v...), Uniform(0.0, w)), x)
        @test ForwardDiff.hessian(value, θ)[1] ≈ expected rtol = 1.0e-3
    end
end

# A tail passes between a continued fraction and an incomplete gamma at 0.6 of
# the shape plus one, and at 2 or 1.5 of the shape, in units of the scale. The
# narrower windows have an end on each side, where a mismatch would show most.
# The expected values come from 120 digit arithmetic.
@testitem "a window of a Gamma holds across the forms of its tails" begin
    using Distributions, ForwardDiff

    for (f, θ, w, x, expected, slopes) in (
            (
                logccdf, [0.05, 1.7], 0.05, 3.42, -5.933444592093043,
                [21.484489868305133, 1.60238941779445],
            ),
            (
                logccdf, [0.7, 3.0], 1.0, 5.9, -2.3446092742341684,
                [2.1679631819102068, 0.6685134250185252],
            ),
            (
                logccdf, [0.7, 3.0], 1.0, 6.5, -2.567791823921723,
                [2.2468644091436016, 0.7368689307543561],
            ),
            (
                logcdf, [5.3, 0.8], 1.0, 3.5, -1.292045425094902,
                [-0.561059654175693, -3.057688568501047],
            ),
            (
                logcdf, [5.3, 0.8], 0.05, 3.05, -1.2777674823038851,
                [-0.5676485519988661, -3.093429967606471],
            ),
            (
                logccdf, [5.3, 0.8], 1.0, 6.8, -2.008088244164229,
                [0.6670938135488036, 5.235655180822087],
            ),
        )
        value(v) = f(convolved(Gamma(v...), Uniform(0.0, w)), x)
        @test value(θ) ≈ expected rtol = 1.0e-7
        @test ForwardDiff.gradient(value, θ) ≈ slopes rtol = 1.0e-5
    end
end

# A law of mean near zero has a partial mean far above it that is tiny,
# with a derivative that is not.
@testitem "a window far above a Normal differentiates in its mean" begin
    using Distributions, ForwardDiff

    means, points = (0.0, 1.0e-6, 1.0e-3, 0.5), (5.0, 10.0, 15.0, 25.0, 45.0)
    for mean in means, x in points, f in (ccdf, logccdf)
        value(v) = f(convolved(Normal(v, 1.0), Uniform(0.0, 1.0)), mean + x)
        # Only where the two stand apart matters.
        slope = -ForwardDiff.derivative(
            t -> f(convolved(Normal(mean, 1.0), Uniform(0.0, 1.0)), t), mean + x
        )
        @test ForwardDiff.derivative(value, mean) ≈ slope rtol = 1.0e-8
    end
end

@testitem "the mean of a delay below and above a point" begin
    using ConvolvedDistributions: partial_expectation, upper_partial_expectation
    using Distributions

    for delay in (
            Gamma(2.0, 1.5), Gamma(0.5, 3.0), Gamma(10.0, 0.2),
            LogNormal(1.5, 0.5), LogNormal(1.5, 9.0), Weibull(2.0, 1.5),
            Weibull(1.5, 2.0), Weibull(0.7, 3.0),
        )
        below = partial_expectation(delay)
        above = upper_partial_expectation(delay)
        for t in (0.5, 2.0, 8.0)
            @test below(t) + above(t) ≈ mean(delay) rtol = 1.0e-10
        end
        @test below(0.0) == 0.0
        @test above(0.0) ≈ mean(delay) rtol = 1.0e-14
        for t in (-1.0e-12, -1.0)
            @test below(t) == 0.0
            @test above(t) ≈ mean(delay) rtol = 1.0e-14
        end
    end

    # The mean is infinite.
    @test_throws DomainError partial_expectation(LogLogistic(2.0, 1.0))
    @test_throws DomainError upper_partial_expectation(LogLogistic(2.0, 0.8))

    # All of the mass is far above these points.
    for shape in (1.0097410503568854e32, 5.363748528908569e195)
        delay = Gamma(shape, 1.0)
        for t in (0.5, 1.0, 4.0, 100.0)
            @test partial_expectation(delay)(t) ≈ 0.0 atol = 1.0e-6
            @test upper_partial_expectation(delay)(t) ≈ mean(delay) rtol =
                1.0e-6
        end
    end
end

@testitem "the two tails and partial means of a law add up" begin
    using ConvolvedDistributions: _family, _numbers, _origin, _setup, _tails_at
    using Distributions

    for delay in (
            Gamma(2.0, 1.5), Gamma(0.5, 3.0), Gamma(10.0, 0.2),
            LogNormal(1.5, 0.5), LogNormal(1.5, 9.0), Weibull(2.0, 1.5),
            Weibull(0.7, 3.0), Exponential(2.0), InverseGamma(2.5, 3.0),
            LogLogistic(3.0, 2.5), Pareto(2.5, 1.2), Beta(2.0, 3.0),
            Uniform(1.0, 4.0), Normal(3.0, 1.3),
        )
        L, p, o = _family(delay), _numbers(delay), _origin(delay)
        shared = _setup(L, p...)
        for x in (-1.0, 0.0, 0.3, 0.9, 2.0, 3.5, 8.0)
            _, F, below = _tails_at(L, (false, false), x - o, p, shared)
            _, S, above = _tails_at(L, (true, true), x - o, p, shared)
            @test F ≈ cdf(delay, x) atol = 1.0e-9
            @test S ≈ ccdf(delay, x) atol = 1.0e-9
            @test below + above ≈ mean(delay) - o rtol = 1.0e-8
        end
    end

    # A shape so large that its gamma function overflows, as a sampler can
    # propose. All of the mass is far above these points.
    for shape in (1.0097410503568854e32, 5.363748528908569e195)
        d = convolved(Uniform(0.0, 1.0), Gamma(shape, 1.0))
        for t in (0.5, 1.0, 4.0, 100.0)
            @test !any(isnan, (cdf(d, t), pdf(d, t), logpdf(d, t)))
        end
    end
end

@testitem "the closed form of a window is only for a sum of two" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    delay, window = Gamma(2.0, 1.5), Uniform(0.0, 2.0)
    for d in (
            convolved(delay, window; method = NumericSolver()),
            convolved(delay, window, Normal(0.0, 1.0)),
            difference(delay, window), product(delay, window),
            # No finite mean, which the closed form uses.
            convolved(InverseGamma(0.8, 1.0), window),
            convolved(LogLogistic(2.0, 0.8), window),
            convolved(LogLogistic(2.0, 1.0), window),
        )
        @test evaluation_path(d, cdf) === :numeric
        @test 0.0 < cdf(d, 3.0) < 1.0
        @test cdf(d, 3.0) + ccdf(d, 3.0) ≈ 1.0 atol = 1.0e-7
        @test isfinite(logcdf(d, 3.0)) && isfinite(logccdf(d, 3.0))
    end
    # The density has a closed form for any delay in a sum of two.
    for (d, route) in (
            (convolved(InverseGamma(0.8, 1.0), window), :analytic),
            (convolved(delay, window; method = NumericSolver()), :numeric),
            (convolved(delay, window, Normal(0.0, 1.0)), :numeric),
        )
        @test evaluation_path(d, pdf) === route
    end
end

@testitem "Uniform-window ccdf stays accurate where 1 - cdf cancels" begin
    using ConvolvedDistributions: integrate, GaussLegendre
    using Distributions

    reference(component, window, x) = integrate(
        GaussLegendre(; n = 256), t -> ccdf(component, t),
        x - maximum(window), x - minimum(window)
    ) /
        (maximum(window) - minimum(window))

    d = convolved(LogNormal(1.0, 0.5), Uniform(0.5, 1.5))
    component, window = LogNormal(1.0, 0.5), Uniform(0.5, 1.5)
    for x in (50.0, 100.0, 200.0)
        # The last window is narrow for where it is, and averages two points.
        @test ccdf(d, x) ≈ reference(component, window, x) rtol =
            (x < 200 ? 1.0e-10 : 1.0e-7)
    end
    @test 1 - cdf(d, 200.0) == 0.0
    @test ccdf(d, 200.0) > 0.0

    dg = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    cg, wg = Gamma(2.0, 1.5), Uniform(0.0, 1.0)
    @test ccdf(dg, 20.0) ≈ reference(cg, wg, 20.0) rtol = 1.0e-10
    @test ccdf(dg, 30.0) ≈ reference(cg, wg, 30.0) rtol = 1.0e-6

    dw = convolved(Weibull(1.5, 2.0), Uniform(0.0, 0.5))
    cw, ww = Weibull(1.5, 2.0), Uniform(0.0, 0.5)
    @test ccdf(dw, 20.0) ≈ reference(cw, ww, 20.0) rtol = 1.0e-2
end

@testitem "Gamma uniform-window ccdf matches naive 1-cdf deep in the tail" begin
    using Distributions

    # `Gamma`'s dedicated survival form should stay no worse than the
    # naive `1 - cdf` anywhere, matching the pattern for LogNormal/
    # Weibull uniform-window pairs, where the dedicated form is orders
    # of magnitude MORE accurate than `1 - cdf` in the far tail.
    dist = Gamma(2.0, 3.0)
    primary = Uniform(0.0, 1.0)
    d = convolved(primary, dist)
    for k in 8:12
        x = maximum(primary) + quantile(dist, 1 - 10.0^(-k))
        naive = 1 - cdf(d, x)
        dedicated = ccdf(d, x)
        @test dedicated ≈ naive rtol = 1.0e-2
    end
end

@testitem "uniform-window density narrow-window sweep stays accurate" begin
    using Distributions

    # w shrinking from 1e-1 to 1e-6: the linear-space subtraction that
    # would cancel is exactly what the closed form's cancellation guard
    # exists for. Reference each point against `NumericSolver`, which
    # itself degrades as the window narrows, so the tolerance loosens
    # with `w` -- what matters is that the closed form does not degrade
    # faster than quadrature does, and never returns NaN/negative.
    delay = Gamma(2.0, 1.5)
    for w in (1.0e-1, 1.0e-2, 1.0e-3, 1.0e-4, 1.0e-5, 1.0e-6)
        d = convolved(delay, Uniform(0.0, w))
        dn = convolved(delay, Uniform(0.0, w); method = NumericSolver())
        for x in (0.1, 3.0, 10.0)
            p = pdf(d, x)
            @test isfinite(p)
            @test p >= 0.0
            @test p ≈ pdf(dn, x) rtol = 1.0e-3
            @test isfinite(logpdf(d, x))
        end
    end
end

@testitem "uniform-window density deep tails stay finite and accurate" begin
    using Distributions

    # Far enough into the tail that a component's own AD-safe CDF/CCDF
    # loses precision (Gamma's logccdf_ad_safe saturates to -Inf around
    # here); the closed form must not inherit that as a spurious zero.
    cases = [
        Gamma(2.0, 1.5) => 100.0,
        LogNormal(1.5, 0.5) => 1.0e6,
        Weibull(1.5, 2.0) => 100.0,
        Normal(2.0, 1.0) => 60.0,
        Exponential(2.0) => 800.0,
    ]

    for (delay, x) in cases
        primary = Uniform(0.0, 2.0)
        d = convolved(delay, primary)
        dn = convolved(delay, primary; method = NumericSolver())

        p, pn = pdf(d, x), pdf(dn, x)
        lp, lpn = logpdf(d, x), logpdf(dn, x)
        @test isfinite(lp)
        @test !isnan(p)
        # The numeric path sums densities in linear space and can
        # underflow to exactly zero this deep even when the analytic
        # log-space form still resolves a finite (very negative) value
        # -- that asymmetry is expected, not a bug, so only check
        # agreement when the numeric path itself stayed finite.
        if isfinite(lpn)
            @test lp ≈ lpn rtol = 1.0e-2
        end
    end

    # Below the delay's support and at +-Inf: genuinely zero, not a
    # numerical artifact of the guard above.
    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    @test pdf(d, -10.0) == 0.0
    @test logpdf(d, -10.0) == -Inf
    @test pdf(d, Inf) == 0.0
    @test logpdf(d, Inf) == -Inf
    @test pdf(d, -Inf) == 0.0
    @test logpdf(d, -Inf) == -Inf
end

@testitem "uniform-window pairs: rand matches cdf (Monte Carlo)" begin
    using Distributions, Random

    # Seeded, generous-tolerance sampler-vs-cdf check (S9b.4): a coarse
    # net for rand/cdf disagreement, not a precision test -- S9b.2/S9b.3
    # already cover accuracy.
    Random.seed!(1234)
    cases = [
        Gamma(2.0, 1.5) => Uniform(0.0, 2.0),
        LogNormal(1.5, 0.5) => Uniform(0.0, 3.0),
        Weibull(1.5, 2.0) => Uniform(0.0, 1.5),
    ]
    n = 20_000
    for (delay, primary) in cases
        d = convolved(delay, primary)
        samples = rand(d, n)
        m, s = mean(d), std(d)
        for x in (m - s, m, m + s)
            empirical = mean(y -> y <= x, samples)
            @test empirical ≈ cdf(d, x) atol = 0.02
        end
    end
end

@testitem "Uniform-window analytic path is faster than quadrature (S9b.6)" begin
    using Distributions
    using BenchmarkTools

    # A generous factor: not a tight timing pin, just enough to catch the
    # analytic path being silently bypassed (mirrors CensoredDistributions'
    # `primarycensored_cdf` performance test). Uses the batched `cdf`:
    # dispatch picks the closed form per point with no route lookup
    # (S1.5), so this is a closed-form-vs-quadrature comparison either
    # way.
    cases = [
        (Gamma(2.0, 1.5), "Gamma"), (LogNormal(1.5, 0.5), "LogNormal"),
        (Weibull(1.5, 2.0), "Weibull"),
    ]
    for (delay, name) in cases
        @testset "$name + Uniform cdf speedup" begin
            primary = Uniform(0.0, 2.0)
            d_analytic = convolved(delay, primary)
            d_numeric = convolved(delay, primary; method = NumericSolver())
            xs = rand(delay, 200)

            t_a = @belapsed cdf($d_analytic, $xs)
            t_n = @belapsed cdf($d_numeric, $xs)
            @test t_a < t_n / 2
        end
    end
end

@testitem "a window beside a delay with no finite mean, and in Float32" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # The LogLogistic survival stays accurate deep in the upper tail, where
    # the CDF rounds to one: S(u) ~ (a / u)^b there, so the window average is
    # a / (w (b - 1)) times the difference of the powers.
    a_ll, b_ll, w_ll = 2.0, 3.0, 2.0
    d_tail = convolved(LogLogistic(a_ll, b_ll), Uniform(0.0, w_ll))
    for x in (2.0e4, 2.0e8)
        ref = a_ll^b_ll / (w_ll * (b_ll - 1)) *
            ((x - w_ll)^(1 - b_ll) - x^(1 - b_ll))
        @test ccdf(d_tail, x) ≈ ref rtol = 1.0e-6
        @test logccdf(d_tail, x) ≈ log(ref) atol = 1.0e-6
    end

    # Pareto with alpha <= 1 has finite CDF/K1 closed form for all alpha > 0,
    # and infinite upper partial expectation so ccdf must avoid Inf - Inf = NaN.
    for alpha in (0.5, 1.0)
        delay = Pareto(alpha, 1.0)
        primary = Uniform(0.0, 2.0)
        d_p = convolved(delay, primary)
        d_n = convolved(delay, primary; method = NumericSolver())
        @test evaluation_path(d_p, cdf) === :analytic
        for x in (0.5, 1.5, 2.5, 5.0, 20.0)
            @test cdf(d_p, x) ≈ cdf(d_n, x) atol = 1.0e-6
            c = ccdf(d_p, x)
            @test isfinite(c) && !isnan(c) && (0.0 <= c <= 1.0)
            @test c ≈ 1.0 - cdf(d_p, x) atol = 1.0e-12
            @test isfinite(logccdf(d_p, x)) || x < minimum(d_p)
        end
    end

    # Normal extremes and Float32 preservation
    d_norm = convolved(Normal(2.0f0, 1.0f0), Uniform(0.0f0, 2.0f0))
    @test cdf(d_norm, -Inf32) == 0.0f0
    @test cdf(d_norm, Inf32) == 1.0f0
    @test cdf(d_norm, -50.0f0) >= 0.0f0 && !isnan(cdf(d_norm, -50.0f0))
    @test ccdf(d_norm, 50.0f0) >= 0.0f0 && !isnan(ccdf(d_norm, 50.0f0))
    @test cdf(d_norm, 3.0f0) isa Float32

    d_exp = convolved(Exponential(2.0f0), Uniform(0.0f0, 1.0f0))
    @test cdf(d_exp, 1.5f0) isa Float32
    @test cdf(d_exp, 1.0e-6) ≈ cdf(
        convolved(
            Exponential(2.0), Uniform(0.0, 1.0); method = NumericSolver()
        ),
        1.0e-6
    ) atol = 1.0e-12
end

@testitem "a delay beside a tilted window matches quadrature" setup = [
    TiltedSum,
] begin
    using Distributions
    using Integrals: QuadGKJL

    pmin, pmax = 0.0, 2.0
    xs = (-1.0, 0.5, 1.5, 3.0, 6.0, 12.0)

    # Numeric reference for ExponentiallyTilted(pmin, pmax, r) + delay
    function ref_tilted_cdf(delay, pmin, pmax, r, x)
        w = pmax - pmin
        denom = abs(r) < 1.0e-10 ? w : expm1(r * w) / r
        val = ConvolvedDistributions.integrate(
            QuadGKJL(),
            u -> begin
                dens = abs(r) < 1.0e-10 ? inv(w) : exp(r * (u - pmin)) / denom
                cdf(delay, x - u) * dens
            end, pmin, pmax
        )
        return clamp(val, 0.0, 1.0)
    end
    function ref_tilted_pdf(delay, pmin, pmax, r, x)
        w = pmax - pmin
        denom = abs(r) < 1.0e-10 ? w : expm1(r * w) / r
        val = ConvolvedDistributions.integrate(
            QuadGKJL(),
            u -> begin
                dens = abs(r) < 1.0e-10 ? inv(w) : exp(r * (u - pmin)) / denom
                pdf(delay, x - u) * dens
            end, pmin, pmax
        )
        return max(val, 0.0)
    end

    for r in (-0.3, 0.0, 1.0e-12, 0.25, 0.6)
        for delay in (
                Normal(2.0, 1.0),
                Exponential(2.0),
                Gamma(2.5, 1.5),
                Erlang(3, 1.2),
                Chisq(4.0),
                Uniform(0.5, 2.5),
                LogNormal(1.0, 0.5),
            )
            for x in xs
                c_got = cdf(tilted(delay, pmin, pmax, r), x)
                c_ref = ref_tilted_cdf(delay, pmin, pmax, r, x)
                @test c_got ≈ c_ref atol = 1.0e-8 rtol = 1.0e-6
                @test logcdf(tilted(delay, pmin, pmax, r), x) ≈
                    (c_got <= 0 ? -Inf : log(c_got)) atol = 1.0e-12
                p_got = pdf(tilted(delay, pmin, pmax, r), x)
                p_ref = ref_tilted_pdf(delay, pmin, pmax, r, x)
                @test p_got ≈ p_ref atol = 1.0e-7 rtol = 1.0e-5
            end
        end
    end

    # Gamma rate limit (-r >= 1/theta) falls back cleanly to quadrature
    g = Gamma(2.0, 2.0) # rate = 0.5
    @test cdf(tilted(g, 0.0, 2.0, -0.5), 3.0) ≈
        ref_tilted_cdf(g, 0.0, 2.0, -0.5, 3.0) atol = 1.0e-8
    @test cdf(tilted(g, 0.0, 2.0, -0.8), 3.0) ≈
        ref_tilted_cdf(g, 0.0, 2.0, -0.8, 3.0) atol = 1.0e-8

    # Large r * x stays finite (no exp(r * d) / exp(log_prefac) overflow)
    @test isfinite(
        cdf(tilted(Normal(1000.0, 2.0), 0.0, 2.0, 1.0), 1002.0)
    )
    @test isfinite(cdf(tilted(Exponential(1.0), 0.0, 2.0, 1.0), 1000.0))
    @test cdf(tilted(Normal(0.0, 1.0), 0.0, 1.0, 1.0), 1000.0) ≈ 1.0
    @test pdf(tilted(Normal(0.0, 1.0), 0.0, 1.0, 1.0), 1000.0) == 0.0
    @test cdf(tilted(Normal(0.0, 1.0), 0.0, 1.0, -1.0), -1000.0) == 0.0
    @test pdf(tilted(Normal(0.0, 1.0), 0.0, 1.0, -1.0), -1000.0) == 0.0
end

@testitem "a window with no tilt has slopes and takes a duck type" setup = [
    TiltedSum,
] begin
    using Distributions
    using ForwardDiff

    pmin, pmax = 0.0, 2.0
    eps_fd = 1.0e-6
    for delay in (
            Gamma(2.5, 1.5),
            Normal(2.0, 1.0),
            Exponential(2.0),
            Uniform(0.5, 2.5),
            Erlang(3, 1.2),
            Chisq(4.0),
            LogNormal(1.0, 0.5),
        )
        for x in (1.5, 3.5)
            dc_ad = ForwardDiff.derivative(
                r -> cdf(tilted(delay, pmin, pmax, r), x), 0.0
            )
            dc_fd = (
                cdf(tilted(delay, pmin, pmax, eps_fd), x) -
                    cdf(tilted(delay, pmin, pmax, -eps_fd), x)
            ) / (2 * eps_fd)
            @test isfinite(dc_ad)
            @test abs(dc_ad) > 0
            @test dc_ad ≈ dc_fd atol = 1.0e-7 rtol = 1.0e-5

            dp_ad = ForwardDiff.derivative(
                r -> pdf(tilted(delay, pmin, pmax, r), x), 0.0
            )
            dp_fd = (
                pdf(tilted(delay, pmin, pmax, eps_fd), x) -
                    pdf(tilted(delay, pmin, pmax, -eps_fd), x)
            ) / (2 * eps_fd)
            @test isfinite(dp_ad)
            @test abs(dp_ad) > 0
            @test dp_ad ≈ dp_fd atol = 1.0e-7 rtol = 1.0e-5
        end
    end

    # Float32 return type and duck-typed component safety
    single = tilted(Normal(2.0f0, 1.0f0), 0.0f0, 2.0f0, 0.0f0)
    @test cdf(single, 3.0f0) isa Float32
    @test pdf(single, 3.0f0) isa Float32

    struct DuckTiltedExp{T <: Real}
        rate::T
    end
    Distributions.cdf(d::DuckTiltedExp, x::Real) =
        x <= 0 ? zero(float(x)) : -expm1(-d.rate * x)
    Distributions.pdf(d::DuckTiltedExp, x::Real) =
        x < 0 ? zero(float(x)) : d.rate * exp(-d.rate * x)
    Distributions.minimum(::DuckTiltedExp) = 0.0
    Distributions.maximum(::DuckTiltedExp) = Inf

    duck_d = DuckTiltedExp(0.5)
    @test cdf(tilted(duck_d, 0.0, 2.0, 0.2), 2.5) ≈
        cdf(tilted(Exponential(2.0), 0.0, 2.0, 0.2), 2.5) atol = 1.0e-8
    @test pdf(tilted(duck_d, 0.0, 2.0, 0.2), 2.5) ≈
        pdf(tilted(Exponential(2.0), 0.0, 2.0, 0.2), 2.5) atol = 1.0e-8
end

@testitem "the log CDF of a window is finite in the lower tail" begin
    using Distributions

    # Reference: `F_S(x) = ∫₀ʰ F(u) du / w` for a window clipped at zero,
    # integrated in log space with the delay's own `logcdf`. The integrand is a
    # smooth polynomial-like curve, so a 64-node rule is exact to rounding.
    function log_window_mass(delay, h, w)
        nodes, weights = ConvolvedDistributions._GL(64).nodes,
            ConvolvedDistributions._GL(64).weights
        logs = [
            log(weights[i] * h / 2) + logcdf(delay, h * (nodes[i] + 1) / 2)
                for i in eachindex(nodes)
        ]
        top = maximum(logs)
        return top + log(sum(exp.(logs .- top))) - log(w)
    end

    for (shape, x) in ((100.0, 1.0e-3), (5.0, 1.0e-60), (5.0, 0.4), (30.0, 0.9))
        delay = Gamma(shape, 1.0)
        d = convolved(delay, Uniform(0.0, 1.0))
        reference = log_window_mass(delay, x, 1.0)
        @test isfinite(logcdf(d, x))
        @test logcdf(d, x) ≈ reference rtol = 1.0e-7
        @test cdf(d, x) ≈ exp(reference) rtol = 1.0e-10
    end
end

# The expected logs come from 77 digit arithmetic, on both sides of where a tail
# is too small to square.
@testitem "the log of a window has no step where its tail underflows" begin
    using Distributions, ForwardDiff

    window = Uniform(0.0, 1.0)
    for (delay, f, x, expected) in (
            (Gamma(2.0, 1.5), logccdf, 520.0, -340.4647038449546),
            (Gamma(2.0, 1.5), logccdf, 600.0, -393.6551781941384),
            (LogNormal(1.5, 0.1), logccdf, 60.0, -337.84150208516786),
            (LogNormal(1.5, 0.1), logccdf, 65.0, -359.1232615179462),
            (Gamma(1.0e4, 1.0e-3), logccdf, 14.0, -386.1228993512923),
            (Gamma(1.0e4, 1.0e-3), logcdf, 7.0, -577.1326995458688),
            (Gamma(50.0, 1.0), logcdf, 0.01, -387.2828874196125),
            (LogNormal(1.5, 0.1), logcdf, 0.3, -376.60131730215306),
            (Normal(0.0, 1.0), logccdf, 45.0, -976.4888645958599),
            (Normal(0.0, 0.01), logccdf, 1.3, -462.3298239465862),
            (Normal(0.0, 1.0), logcdf, -40.0, -808.29856835662),
            (Weibull(2.0, 1.0), logccdf, 40.0, -1525.3570372880642),
            (Exponential(1.0), logccdf, 900.0, -899.4586751453871),
            (Pareto(3.0, 1.0), logccdf, 1.0e90, -621.6979751083924),
            (LogLogistic(1.0, 20.0), logccdf, 1.0e12, -552.6204223185609),
        )
        @test f(convolved(delay, window), x) ≈ expected atol = 1.0e-5
    end

    # Near a bound, what a truncated law has cut off counts. Far enough out, all
    # that it keeps underflows.
    for (lo, hi, x, expected) in (
            (0.0, 700.0, 700.5, -462.8919674865762),
            (500.0, Inf, 510.0, -6.296224867466513),
            (1300.0, Inf, 1310.0, -6.307652229470778),
        )
        d = convolved(truncated(Gamma(2.0, 1.5), lo, hi), window)
        @test logccdf(d, x) ≈ expected atol = 1.0e-5
        slope = (logccdf(d, x + 1.0e-4) - logccdf(d, x - 1.0e-4)) / 2.0e-4
        at_point = ForwardDiff.derivative(t -> logccdf(d, t), x)
        @test at_point ≈ slope rtol = 1.0e-4
    end
    # Both tails of a far truncation change with the shape about as fast as each
    # other, so their errors show in what is left.
    in_shape(k) = logccdf(
        convolved(truncated(Gamma(k, 1.5), 100.0, Inf), window), 103.0
    )
    @test ForwardDiff.derivative(in_shape, 2.0) ≈ 0.023800454272 rtol = 1.0e-5
end

@testitem "a window far narrower than the delay stays accurate" begin
    using Distributions

    # Reference: the mean of the delay's CDF (or survival) over the window by a
    # 64-node rule, which has no cancellation to lose.
    function window_mean(f, l, h)
        rule = ConvolvedDistributions._GL(64)
        mid, half = (l + h) / 2, (h - l) / 2
        return sum(
            rule.weights[i] * f(mid + half * rule.nodes[i])
                for i in eachindex(rule.nodes)
        ) / 2
    end

    cases = (
        (LogNormal(1.0, 0.5), 1.0e-9, 3.0, 1.0e-12),
        (LogNormal(1.0, 0.5), 1.0e-5, 3.0, 1.0e-9),
        (Weibull(2.0, 3.0), 1.0e-8, 2.5, 1.0e-12),
        (Gamma(4.0, 1.5), 1.0e-9, 5.0, 1.0e-12),
        (Gamma(4.0, 1.5), 1.0e-5, 5.0, 1.0e-9),
    )
    for (delay, w, x, rtol) in cases
        d = convolved(delay, Uniform(0.0, w))
        cdf_mean = window_mean(u -> cdf(delay, u), x - w, x)
        ccdf_mean = window_mean(u -> ccdf(delay, u), x - w, x)
        @test cdf(d, x) ≈ cdf_mean rtol = rtol
        @test ccdf(d, x) ≈ ccdf_mean rtol = rtol
    end

    # The window is narrower than the rounding of the point.
    wide = LogNormal(1.5, 9.0)
    for delay in (wide, truncated(wide, 1.0, 1.0e30))
        @test ccdf(convolved(delay, Uniform(0.0, 1.0)), 1.0e18) ≈
            ccdf(delay, 1.0e18) rtol = 1.0e-10
    end
end

@testitem "a batch through a window matches one point at a time" begin
    using Distributions
    using ConvolvedDistributions: uniform_window_ccdf, uniform_window_cdf

    # A regular grid spaced by the window width shares the component CDF
    # between adjacent windows; the other grids cover points below the
    # support, at infinity, repeated, out of order and off the grid.
    grids = (
        collect(0.0:1.0:40.0), collect(0.25:0.5:15.0),
        [-2.0, 0.0, 0.5, 1.0, 1.5, 3.0, 7.0, Inf],
        [5.0, 3.0, 4.0, 4.0, 1.0e7, 0.2], collect(0.0f0:1.0f0:20.0f0),
        Float64[],
    )
    comps = (
        Gamma(2.0, 1.5), Gamma(0.7, 3.0), LogNormal(1.5, 0.75),
        Weibull(1.5, 3.0), Exponential(2.0), Normal(5.0, 2.0),
    )
    windows = (Uniform(0.0, 1.0), Uniform(0.0, 0.5), Uniform(-1.0, 2.0))
    convolved_ccdf = ConvolvedDistributions.convolved_ccdf
    for c in comps, w in windows, xs in grids
        d = convolved(c, w)
        @test isequal(
            cdf(d, xs),
            [cdf(d, x) for x in xs]
        )
        @test isequal(uniform_window_cdf(c, w, xs), cdf(d, xs))
        @test isequal(
            uniform_window_ccdf(c, w, xs), [ccdf(d, x) for x in xs]
        )
        @test isequal(
            convolved_ccdf(d, d.components, xs, d.method),
            [ccdf(d, x) for x in xs]
        )
    end

    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    xs = collect(0.0:1.0:40.0)
    @test cdf(d, xs) == [cdf(d, x) for x in xs]
end

@testitem "the gradient of a batch through a window" begin
    using Distributions
    using ForwardDiff

    xs = collect(0.0:1.0:30.0)
    w = Uniform(0.0, 1.0)
    shared(θ) = sum(cdf(convolved(Gamma(θ[1], θ[2]), w), xs))
    function pointwise(θ)
        d = convolved(Gamma(θ[1], θ[2]), w)
        return sum(cdf(d, x) for x in xs)
    end
    θ = [2.0, 1.5]
    @test ForwardDiff.gradient(shared, θ) ≈
        ForwardDiff.gradient(pointwise, θ) rtol = 1.0e-12
end

@testitem "Uniform-window tails are accurate for a delay with a huge mean" begin
    using Distributions

    # Survival and CDF by a tanh-sinh quadrature at 40 digits, for windows of
    # width 1 and 7. The mean of these delays is far larger than the values
    # asked about, up to overflow, and is infinite for some.
    references = (
        (LogNormal(1.5, 2), 20.0, 1.0, 0.23112946555183, 0.76887053444817),
        (LogNormal(1.5, 2), 1.0e4, 7.0, 5.78659675527334e-5, 0.99994213403244),
        (LogNormal(1.5, 9), 20.0, 1.0, 0.435114747351544, 0.564885252648456),
        (LogNormal(1.5, 9), 1.0e4, 7.0, 0.195814863403972, 0.804185136596028),
        (LogNormal(1.5, 40), 20.0, 7.0, 0.487079008230351, 0.512920991769649),
        (LogNormal(1.5, 200), 20.0, 1.0, 0.497067192542812, 0.502932807457188),
        (Weibull(0.05, 2), 20.0, 1.0, 0.326086425870238, 0.673913574129762),
        (Weibull(0.05, 2), 1.0e4, 7.0, 0.216345391179918, 0.783654608820082),
        (Weibull(0.02, 2), 20.0, 1.0, 0.351130908616495, 0.648869091383505),
        (InverseGamma(1.0001, 3), 20.0, 1.0, 0.1425895028606, 0.8574104971394),
        (InverseGamma(1.5, 3), 1.0e7, 1.0, 1.236077316686e-10, 0.9999999998764),
        (Pareto(0.3, 1.5), 1.0e7, 1.0, 0.00897072171088804, 0.991029278289112),
        (Pareto(1, 1.5), 20.0, 1.0, 0.0769399415813258, 0.923060058418674),
        (Pareto(1, 1.5), 1.0e7, 7.0, 1.50000052500025e-7, 0.999999849999948),
    )
    for (delay, x, w, above, below) in references
        window = Uniform(0.0, w)
        for d in (convolved(delay, window), convolved(window, delay))
            @test ccdf(d, x) ≈ above rtol = 1.0e-7
            @test logccdf(d, x) ≈ log(above) atol = 1.0e-7
            @test cdf(d, x) ≈ below rtol = 1.0e-7
            @test logcdf(d, x) ≈ log(below) atol = 1.0e-7
        end
        delay isa Union{LogNormal, Weibull} || continue
        d = convolved(delay, window)
        xs = [x, x + w]
        above_each =
            ConvolvedDistributions.convolved_ccdf(d, d.components, xs, d.method)
        @test above_each ≈
            ccdf.(d, xs) rtol = 1.0e-7
    end
    # Log masses of one day, by integrals in extended precision.
    masses = (
        (LogNormal(2.1, 8), 10.0, -5.299619027116),
        (LogNormal(2.1, 40), 9.0, -6.802980274253),
        (LogNormal(2.1, 89), 9.0, -7.602734463486),
        (Weibull(0.05, 2), 10.0, -6.299963636774),
        (Weibull(0.01, 2), 10.0, -7.906213198689),
    )
    for (delay, day, logmass) in masses
        d = convolved(delay, Uniform(0.0, 1.0))
        @test log(cdf(d, day + 1) - cdf(d, day)) ≈ logmass atol = 1.0e-8
        @test log(ccdf(d, day) - ccdf(d, day + 1)) ≈ logmass atol = 1.0e-8
    end
    # The mean overflows.
    d = convolved(Weibull(0.003, 2.0), Uniform(0.0, 1.0))
    @test ccdf(Weibull(0.003, 2.0), 20.0) < ccdf(d, 20.0) <
        ccdf(Weibull(0.003, 2.0), 19.0)
end

@testitem "The gradient of a batch whose windows meet" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: convolved_ccdf

    # Points one window width apart share a CDF, and the first is exactly the
    # width of the window away from its start.
    xs = [0.3, 1.0, 2.0, 3.0, 3.0, 5.0, 9.0, 40.0]
    delays = (
        θ -> Gamma(θ[3], θ[4]), θ -> LogNormal(θ[3] / 4, θ[4] / 2),
        θ -> Weibull(θ[3], θ[4]), θ -> Exponential(θ[4]),
        θ -> Normal(θ[3], θ[4]), θ -> Pareto(θ[3], θ[4] / 4),
        θ -> InverseGamma(θ[3], θ[4]), θ -> LogLogistic(θ[4], θ[3]),
        θ -> Beta(θ[3], θ[4]), θ -> Chisq(θ[4]),
    )
    window(θ) = Uniform(θ[1], θ[1] + θ[2])
    function survival(d, w, x)
        law = convolved(d, w)
        return convolved_ccdf(law, law.components, x, law.method)
    end
    probability(d, w, x) = cdf(convolved(d, w), x)
    θ = [0.0, 1.0, 2.0, 1.3]
    for delay in delays, f in (probability, survival)
        batch(q) = sum(abs2, f(delay(q), window(q), xs))
        alone(q) = sum(x -> abs2(f(delay(q), window(q), x)), xs)
        @test ForwardDiff.gradient(batch, θ) ≈
            ForwardDiff.gradient(alone, θ) rtol = 1.0e-6
        # In the points: the density of the sum.
        d, w = delay(θ), window(θ)
        slopes = ForwardDiff.gradient(x -> sum(f(d, w, x)), xs)
        density = [(cdf(d, x) - cdf(d, x - 1)) for x in xs]
        sign = f === survival ? -1 : 1
        @test sign * slopes ≈ density rtol = 1.0e-8
    end

    # The value from a central difference of the exact mean of the CDF.
    total(w) = sum(
        x -> cdf(convolved(Gamma(2.0, 1.0), Uniform(0.0, w)), x), 1.0:3.0
    )
    batched(w) = sum(cdf(convolved(Gamma(2.0, 1.0), Uniform(0.0, w)), 1.0:3.0))
    @test ForwardDiff.derivative(batched, 1.0) ≈ -0.3907 atol = 1.0e-4
    @test ForwardDiff.derivative(batched, 1.0) ≈
        ForwardDiff.derivative(total, 1.0)

    # Second derivatives, away from the corner at the width of the window.
    smooth = [0.3, 1.5, 2.5, 3.5]
    curve(q) = sum(cdf(convolved(Gamma(q[3], q[4]), window(q)), smooth))
    pointwise(q) =
        sum(x -> cdf(convolved(Gamma(q[3], q[4]), window(q)), x), smooth)
    @test ForwardDiff.hessian(curve, [0.0, 1.0, 2.0, 1.3])[1:2, 1:2] ≈
        ForwardDiff.hessian(pointwise, [0.0, 1.0, 2.0, 1.3])[1:2, 1:2]
end

@testitem "the density differentiates inside the first window" begin
    using Distributions
    using ForwardDiff

    laws = (
        (θ -> Exponential(θ[1]), [1.5]),
        (θ -> LogLogistic(θ[1], θ[2]), [1.0, 2.0]),
        (θ -> LogLogistic(θ[1], θ[2]), [2.0, 3.0]),
        (θ -> Uniform(θ[1], θ[2]), [0.0, 3.0]),
        (θ -> Gamma(θ[1], θ[2]), [0.5, 2.0]),
        (θ -> Weibull(θ[1], θ[2]), [1.0, 2.0]),
        (θ -> LogNormal(θ[1], θ[2]), [1.0, 0.5]),
    )
    h = 1.0e-6
    for (make, θ) in laws, x in (0.3, 0.9), f in (pdf, logpdf)
        g(v) = f(convolved(make(v), Uniform(0.0, v[end])), x)
        batch(v) = sum(f(convolved(make(v), Uniform(0.0, v[end])), [x, 1.8]))
        for s in (g, batch)
            v = [θ; 1.0]
            fd = map(eachindex(v)) do i
                e = h .* (eachindex(v) .== i)
                (s(v .+ e) - s(v .- e)) / 2h
            end
            @test ForwardDiff.gradient(s, v) ≈ fd rtol = 1.0e-6 atol = 1.0e-8
        end
    end

    # The window reaches past the upper end of the delay.
    top(v) = logpdf(convolved(Uniform(0.0, v[1]), Uniform(0.0, v[2])), 3.4)
    @test ForwardDiff.gradient(top, [3.0, 1.0]) ≈
        [1 / 0.6 - 1 / 3, 1 / 0.6 - 1] rtol = 1.0e-10
end

@testitem "the log CDF of a window keeps its digits close to one" begin
    using Distributions

    delays = (
        Gamma(2.0, 1.5), Gamma(0.5, 3.0), LogNormal(1.3, 0.55),
        Weibull(0.7, 2.0), Exponential(2.0), Normal(5.0, 2.0),
        LogLogistic(3.0, 4.0), Pareto(3.0, 1.0), InverseGamma(3.0, 5.0),
    )
    for delay in delays, w in (0.1, 1.0, 7.0),
            p in (0.98, 0.999, 0.9998, 0.99995, 1 - 1.0e-9)

        d = convolved(delay, Uniform(0.0, w))
        x = quantile(delay, p) + 0.6 * w
        @test logcdf(d, x) ≈ log1p(-ccdf(d, x)) rtol = 1.0e-9
    end
end

@testitem "a window keeps its digits in single precision" setup = [
    TiltedSum,
] begin
    using ConvolvedDistributions: logmass
    using Distributions

    single(d) = typeof(d).name.wrapper(Float32.(params(d))...)
    double(d) = typeof(d).name.wrapper(Float64.(params(d))...)
    laws = (
        Gamma(0.6, 3.0), Gamma(20.0, 0.5), LogNormal(1.5, 0.5),
        Weibull(0.7, 3.0), Exponential(2.0), Normal(5.0, 2.0),
        LogLogistic(3.0, 2.5), Uniform(1.0, 4.0), InverseGamma(2.5, 3.0),
        Pareto(2.5, 1.2), Beta(2.0, 3.0),
    )
    for law in map(single, laws), width in (1.0f0, 0.2f0),
            level in (0.1, 0.5, 0.95, 0.999)

        exact = double(law)
        x = Float32(quantile(exact, level) + 0.6width)
        d = convolved(law, Uniform(0.0f0, width))
        d64 = convolved(exact, Uniform(0.0, Float64(width)))
        for f in (cdf, ccdf, logcdf, logccdf, pdf, logpdf)
            @test f(d, x) isa Float32
            @test f(d, x) ≈ f(d64, Float64(x)) rtol = 1.0e-6 atol = 1.0e-6
        end
        @test logmass(d, x - 1, x) ≈
            logmass(d64, Float64(x - 1), Float64(x)) rtol = 1.0e-5
        law isa Union{InverseGamma, Pareto, Beta, Uniform} && continue
        for f in (cdf, ccdf, pdf), r in (1.2f0, -0.3f0)
            single = f(tilted(law, 0.0f0, width, r), x)
            wide = tilted(exact, 0.0, Float64(width), Float64(r))
            @test single ≈ f(wide, Float64(x)) rtol = 1.0e-6
        end
    end
end

@testitem "a window keeps its slopes in single precision" setup = [
    TiltedSum,
] begin
    using ConvolvedDistributions: logmass
    using Distributions, ForwardDiff

    makes = (p -> Gamma(p...), p -> LogNormal(p...), p -> Normal(p...))
    window(w) = Uniform(zero(w), w)
    quantities = (
        (d, x, w) -> cdf(convolved(d, window(w)), x),
        (d, x, w) -> sum(cdf(convolved(d, window(w)), [x, x + w])),
        (d, x, w) -> logmass(convolved(d, window(w)), x, x + w),
        (d, x, w) -> logpdf(convolved(d, window(w)), x),
        (d, x, w) -> ccdf(tilted(d, zero(w), w, w / 2), x),
    )
    p = [2.0, 0.5]
    for make in makes, f in quantities
        exact = ForwardDiff.gradient(q -> f(make(q), 2.5, 0.25), p)
        single(q) = f(make(q), 2.5f0, 0.25f0)
        @test single(Float32.(p)) isa Float32
        slopes = ForwardDiff.gradient(single, Float32.(p))
        @test eltype(slopes) === Float32
        @test slopes ≈ exact rtol = 1.0e-5
    end
end

@testitem "a window that ends on the mean of a Normal has a Hessian" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: logmass

    # Against central differences of the gradient, for a day either side.
    F(p) = logmass(convolved(Normal(p...), Uniform(0.0, 1.0)), 6.0, 7.0)
    p = [5.0, 2.0]
    slopes = map(1:2) do i
        e = 1.0e-5 .* (1:2 .== i)
        slope(q) = ForwardDiff.gradient(F, q)
        (slope(p + e) - slope(p - e)) / 2.0e-5
    end
    @test ForwardDiff.hessian(F, p) ≈ reduce(hcat, slopes) rtol = 1.0e-6
end

@testitem "a mass of a Weibull has an accurate gradient in its shape" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: logmass

    F(p) = logmass(convolved(Weibull(p...), Uniform(0.0, 1.0)), 9.0, 10.0)
    p = [0.5, 3.0]
    slopes = map(1:2) do i
        e = 1.0e-5 .* (1:2 .== i)
        (F(p + e) - F(p - e)) / 2.0e-5
    end
    @test ForwardDiff.gradient(F, p) ≈ slopes rtol = 1.0e-7
end

@testitem "a partial mean may be passed for a law the package knows" begin
    using Distributions
    using ConvolvedDistributions: uniform_window_cdf

    delay = Gamma(3.0, 1.2)
    window = Uniform(0.0, 2.0)
    k, θ = shape(delay), scale(delay)
    below = t -> k * θ * cdf(Gamma(k + 1, θ), t)
    for x in (0.2, 0.7, 1.2, 1.9)
        @test cdf(convolved(delay, window), x) ≈
            uniform_window_cdf(delay, window, x, below) rtol = 1.0e-9
    end
end

@testitem "a delay that is not a Distribution takes a window" begin
    using ConvolvedDistributions: AnalyticalSolver, Convolved,
        ConvolvedDistributions, uniform_window_ccdf, uniform_window_cdf
    using Distributions

    # It has no density, and no method that says what numbers it holds.
    struct PlainWaiting{T <: Real}
        scale::T
    end
    Base.minimum(::PlainWaiting) = 0.0
    Base.maximum(::PlainWaiting) = Inf
    Distributions.cdf(d::PlainWaiting, t::Real) = -expm1(-t / d.scale)
    Distributions.ccdf(d::PlainWaiting, t::Real) = exp(-t / d.scale)
    ConvolvedDistributions.partial_expectation(d::PlainWaiting) =
        t -> d.scale - (t + d.scale) * exp(-t / d.scale)
    ConvolvedDistributions.upper_partial_expectation(d::PlainWaiting) =
        t -> (t + d.scale) * exp(-t / d.scale)

    own, window = PlainWaiting(2.0), Uniform(0.0, 1.0)
    law = convolved(Exponential(2.0), window)
    points = [-1.0, 0.5, 1.5, 3.0, 40.0]
    @test uniform_window_cdf(own, window, points) ≈ cdf(law, points)
    @test uniform_window_ccdf(own, window, points) ≈ ccdf.(law, points)
    @test uniform_window_cdf(own, window, 3.0) ≈ cdf(law, 3.0)
    @inferred uniform_window_cdf(own, window, points)
    @test_throws "`partial_expectation` has no method for a `String`" (
        uniform_window_cdf("delay", window, 3.0)
    )

    # A sum takes it too, for a method of the user's own.
    ConvolvedDistributions.convolved_cdf(
        ::Convolved, (window, delay)::Tuple{Uniform, PlainWaiting}, x::Real,
        ::AnalyticalSolver
    ) = uniform_window_cdf(delay, window, x)
    @test cdf(convolved(window, own), 3.0) ≈ cdf(law, 3.0)
end

@testitem "a delay of one's own is answered by its partial means" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: ConvolvedDistributions, partial_expectation,
        uniform_window_ccdf, uniform_window_cdf, upper_partial_expectation

    # It has no `pdf` or `quantile`, so quadrature would throw.
    struct OwnWaiting{T <: Real} <: ContinuousUnivariateDistribution
        scale::T
    end
    Distributions.partype(::OwnWaiting{T}) where {T} = T
    Base.minimum(::OwnWaiting) = 0.0
    Base.maximum(::OwnWaiting) = Inf
    Distributions.cdf(d::OwnWaiting, t::Real) = -expm1(-t / d.scale)
    Distributions.ccdf(d::OwnWaiting, t::Real) = exp(-t / d.scale)
    below(d) = t -> d.scale - (t + d.scale) * exp(-t / d.scale)
    above(d) = t -> (t + d.scale) * exp(-t / d.scale)

    points = [-1.0, 0.0, 0.5, 1.5, 2.5, 3.0, 40.0, 3.0, 1.0e8, Inf]
    for scale in (0.05, 2.0, 1.0f0), window in (
                Uniform(0.0, 1.0), Uniform(-1.0, 2.5), Uniform(2.0, 2.01),
            )

        own, law = OwnWaiting(scale), convolved(Exponential(scale), window)
        F(x) = uniform_window_cdf(own, window, x, below(own))
        S(x) = uniform_window_ccdf(own, window, x, below(own), above(own))
        @test F(points) ≈ cdf(law, points) rtol = 1.0e-7
        @test S(points) ≈ map(x -> ccdf(law, x), points) rtol = 1.0e-7
        @test F(points) == map(F, points)
        @test S(points) == map(S, points)
    end
    window = Uniform(0.0, 1.0)
    # A small survival keeps its digits.
    own = OwnWaiting(2.0)
    @test uniform_window_ccdf(own, window, 200.0, below(own), above(own)) ≈
        ccdf(convolved(Exponential(2.0), window), 200.0) rtol = 1.0e-10
    @inferred uniform_window_cdf(own, window, 3.0, below(own))
    @inferred uniform_window_ccdf(own, window, points, below(own), above(own))

    slope(f) = ForwardDiff.derivative(f, 2.0)
    @test slope(
        s -> uniform_window_cdf(
            OwnWaiting(s), window, 3.0, below(OwnWaiting(s))
        )
    ) ≈ slope(s -> cdf(convolved(Exponential(s), window), 3.0))

    # Methods for the partial means serve calls that do not pass them.
    @test_throws "Add `ConvolvedDistributions.partial_expectation(" (
        uniform_window_cdf(own, window, 3.0)
    )
    @test_throws "Add `ConvolvedDistributions.upper_partial_expectation(" (
        uniform_window_ccdf(own, window, 3.0, below(own))
    )
    ConvolvedDistributions.partial_expectation(d::OwnWaiting) = below(d)
    ConvolvedDistributions.upper_partial_expectation(d::OwnWaiting) = above(d)
    @test Base.invokelatest(uniform_window_cdf, own, window, points) ==
        uniform_window_cdf(own, window, points, below(own))
    @test Base.invokelatest(uniform_window_ccdf, own, window, points) ==
        uniform_window_ccdf(own, window, points, below(own), above(own))
end

@testitem "the logs of a window are never NaN, however far out" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: logmass

    delays = (
        (p -> Gamma(p...), ([0.01, 50.0], [1.0e5, 1.0e-4], [1.0e7, 1.0e-6])),
        (p -> LogNormal(p...), ([1.5, 1.0e-3], [-3.0, 40.0])),
        (p -> Weibull(p...), ([0.02, 10.0], [60.0, 0.5], [1.0e3, 10.0])),
        (p -> InverseGamma(p...), ([1.01, 0.5], [1.0e4, 1.0e5])),
        (p -> LogLogistic(p...), ([10.0, 1.01], [0.5, 1.0e3])),
        (p -> Pareto(p...), ([0.1, 0.5], [1.0e4, 10.0])),
        (p -> Beta(p...), ([0.1, 0.1], [1.0e3, 1.0])),
        (p -> Normal(p...), ([0.0, 1.0e-3], [10.0, 1.0e3])),
        (p -> Exponential(only(p)), ([0.01], [1.0e3])),
        (p -> Uniform(p...), ([1.0, 1.01], [-3.0, 7.0])),
    )
    points = (1.0e-6, 0.999, 1.0, 6.0, 9.0, 10.5, 12.0, 100.0, 1.0e5, 1.0e9)
    quantities = (logcdf, logccdf, (d, x) -> logmass(d, x - 1, x))
    faults = Any[]
    for (make, laws) in delays, p in laws, w in (1.0e-3, 1.0, 20.0),
            x in points, f in quantities

        F(p) = f(convolved(make(p), Uniform(0.0, w)), x)
        value, slopes = F(p), ForwardDiff.gradient(F, p)
        value <= 1.0e-12 && all(isfinite, slopes) ||
            push!(faults, (make(p), w, x, value, slopes))
    end
    @test faults == []
end
