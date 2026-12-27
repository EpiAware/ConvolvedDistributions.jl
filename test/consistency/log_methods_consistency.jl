# The quantities of one law have to agree with each other, whichever route finds
# each of them.

@testsnippet LawsOfEachRoute begin
    using Distributions

    delay, spread = Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    centred, off = Normal(0.0, 2.0), Normal(1.0, 0.5)
    unit = Uniform(0.0, 1.0)
    wide, wider = Uniform(0.0, 2.0), Uniform(0.0, 3.0)
    weibull = Weibull(1.5, 2.0)
    laws = [
        # Closed forms.
        convolved(Normal(1.0, 2.0), Normal(-0.5, 1.5)),
        convolved(Gamma(2.0, 1.5), Gamma(3.0, 1.5)),
        convolved(Exponential(2.0), Exponential(2.0)),
        convolved(Gamma(2.0, 1.5), wide),
        difference(Normal(5.0, 1.0), Normal(2.0, 1.0)),
        product(spread, LogNormal(1.0, 0.3)),
        ratio(centred, Normal(0.0, 0.5)),
        ratio(Gamma(2.0, 1.5), Gamma(3.0, 0.5)),
        compound(Poisson(2.0), Bernoulli(0.3)),
        # Quadrature, in both orders, bounded and not.
        convolved(delay, spread), convolved(spread, delay),
        convolved(wide, wider), convolved(unit, delay), convolved(weibull, off),
        convolved(delay, Gamma(1.5, 2.0), spread),
        difference(Gamma(3.0, 1.0), delay), difference(spread, delay),
        difference(unit, wide), difference(weibull, off),
        product(delay, spread), product(weibull, delay),
        product(Uniform(0.5, 2.0), Uniform(0.5, 3.0)),
        # The second ratio has a denominator that reaches zero.
        ratio(delay, spread), ratio(spread, wide),
        # A part that is itself a combination.
        convolved(convolved(delay, off), LogNormal(0.3, 0.2)),
        difference(convolved(delay, off), LogNormal(0.3, 0.2)),
        product(convolved(delay, unit), LogNormal(0.3, 0.2)),
        ratio(convolved(delay, unit), Gamma(3.0, 1.0)),
        # Sums of a random number of terms: one pass, a mixture, and nested.
        compound(Poisson(3.0), Poisson(2.0)),
        compound(NegativeBinomial(3.0, 0.4), Geometric(0.3)),
        compound(
            DiscreteNonParametric([0, 1, 3, 5], [0.2, 0.3, 0.3, 0.2]),
            Poisson(2.0)
        ),
        compound(Poisson(3.0), delay),
        compound(Binomial(8, 0.4), Exponential(1.5)),
        compound(Poisson(2.0), compound(Poisson(1.5), Poisson(1.0))),
    ]
end

@testitem "every quantity agrees with the others" setup = [
    LawsOfEachRoute,
] begin
    # Points across the bulk, with the two ends of the support where finite.
    function points(d)
        d isa DiscreteUnivariateDistribution && return collect(0:15)
        lo, hi = extrema(d)
        isfinite(lo) || return collect(range(-10.0, 10.0; length = 12))
        hi = isfinite(hi) ? hi - 1.0e-6 : lo + 15.0
        first_point = d isa Compound ? [lo] : Float64[]
        return [first_point; range(lo + 1.0e-6, hi; length = 12)]
    end
    agrees(logged, value; tol...) =
        value > 0 ? isapprox(logged, log(value); tol...) : logged == -Inf

    for d in laws
        @testset "$(nameof(typeof(d))) of $(params(d))" begin
            xs = points(d)
            for x in xs
                @test pdf(d, x) >= 0
                @test agrees(logpdf(d, x), pdf(d, x); rtol = 1.0e-8)
                @test agrees(logcdf(d, x), cdf(d, x); atol = 1.0e-8)
                @test agrees(logccdf(d, x), ccdf(d, x); atol = 1.0e-6)
                # The window of the `cdf` leaves out up to 1e-8 at each end.
                @test cdf(d, x) + ccdf(d, x) ≈ 1.0 atol = 2.0e-8
            end
            @test all(>=(-1.0e-9), diff(map(x -> cdf(d, x), xs)))

            # A vector of points has a method of its own for these two.
            if d isa Union{ConvolvedDistributions.Convolved, Compound}
                for f in (pdf, cdf)
                    @test f(d, xs) ≈ map(x -> f(d, x), xs) atol = 1.0e-8
                end
                logs = map(x -> logpdf(d, x), xs)
                @test logpdf(d, xs) ≈ logs atol = 1.0e-6 rtol = 1.0e-6
            end
        end
    end
end

@testitem "nothing is NaN far out or off the support" setup = [
    LawsOfEachRoute,
] begin
    # `NaN` itself is not checked: a closed form passes it on, and quadrature
    # reads it as off the support.
    for d in laws
        @testset "$(nameof(typeof(d))) of $(params(d))" begin
            lo, hi = extrema(d)
            if isfinite(lo)
                @test pdf(d, lo - 1.0) == cdf(d, lo - 1.0) == 0.0
                @test logpdf(d, lo - 1.0) == -Inf
            end
            if isfinite(hi)
                @test pdf(d, hi + 1.0) == ccdf(d, hi + 1.0) == 0.0
                @test logpdf(d, hi + 1.0) == -Inf
            end
            for x in (-1.0e10, 1.0e10, -Inf, Inf)
                @test pdf(d, x) >= 0.0
                @test 0.0 <= cdf(d, x) <= 1.0
                @test !isnan(logpdf(d, x)) && !isnan(logcdf(d, x))
            end
        end
    end
end

@testitem "every quantity agrees at the ends of the support" setup = [
    LawsOfEachRoute,
] begin
    for d in laws
        @testset "$(nameof(typeof(d))) of $(params(d))" begin
            for x in unique([float.(extrema(d))...; 0.0; -Inf; Inf])
                @test exp(logpdf(d, x)) ≈ pdf(d, x) rtol = 1.0e-8
                @test exp(logcdf(d, x)) ≈ cdf(d, x) atol = 1.0e-8
                @test exp(logccdf(d, x)) ≈ ccdf(d, x) atol = 1.0e-6
                @test cdf(d, x) + ccdf(d, x) ≈ 1.0 atol = 2.0e-8
            end
            @test logpdf(d, -Inf) == logpdf(d, Inf) == -Inf
            @test cdf(d, -Inf) == ccdf(d, Inf) == 0.0
        end
    end
end

@testitem "quadrature has no jump where its panels meet" begin
    using Distributions
    using ConvolvedDistributions: _PANEL_PROBS

    # Panels meet at quantiles of the part that is integrated over, which evenly
    # spaced points can miss.
    x, y = Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    joins = [quantile(y, p) for p in _PANEL_PROBS]
    @test !isempty(joins)
    h = 1.0e-6
    for d in (convolved(x, y), difference(x, y), product(x, y), ratio(x, y)),
            join in joins
        for z in (join - h, join, join + h)
            @test logpdf(d, z) ≈ log(pdf(d, z)) rtol = 1.0e-6
            @test logcdf(d, z) ≈ log(cdf(d, z)) atol = 1.0e-8
            @test cdf(d, z) + ccdf(d, z) ≈ 1.0 atol = 1.0e-8
        end
        # A smooth `cdf` moves by its density times the step.
        moved = cdf(d, join + h) - cdf(d, join - h)
        @test moved ≈ 2h * pdf(d, join) atol = 1.0e-9
        @test pdf(d, join - h) ≈ pdf(d, join + h) atol = 1.0e-6 rtol = 1.0e-3
    end
end

@testitem "Uniform-window analytic pdf/cdf are mutually consistent" begin
    using Distributions

    # The density is the derivative of the CDF, so this validates the
    # generic uniform-window density (S3.2) directly: `pdf` against a
    # central finite difference of `cdf`, and `cdf` against a Simpson's-
    # rule integral of `pdf`, across delay families and window widths
    # (including one no analytic cdf method covers, Normal, which still
    # gets the generic density).
    cases = [
        Gamma(2.0, 1.5) => Uniform(0.0, 2.0),
        LogNormal(1.5, 0.5) => Uniform(0.0, 3.0),
        Weibull(1.5, 2.0) => Uniform(0.0, 1.5),
        Normal(2.0, 1.0) => Uniform(-1.0, 1.0),
        Exponential(2.0) => Uniform(0.0, 2.0),
        Gamma(2.0, 1.5) => Uniform(0.0, 1.0e-3),
    ]

    # Composite Simpson's rule on an even number of panels.
    function simpson(f, lo, hi, n)
        n = iseven(n) ? n : n + 1
        h = (hi - lo) / n
        s = f(lo) + f(hi)
        for i in 1:(n - 1)
            s += (iseven(i) ? 2 : 4) * f(lo + i * h)
        end
        return s * h / 3
    end

    for (delay, primary) in cases
        d = convolved(delay, primary)
        lo = max(minimum(d), 0.0) + 0.5
        for x in (lo, lo + 1.0, lo + 3.0, lo + 8.0)
            h = 1.0e-5 * max(abs(x), 1.0)
            fd = (cdf(d, x + h) - cdf(d, x - h)) / (2h)
            @test pdf(d, x) ≈ fd rtol = 1.0e-4 atol = 1.0e-8

            integral = cdf(d, lo) + simpson(t -> pdf(d, t), lo, x, 2000)
            @test cdf(d, x) ≈ integral atol = 1.0e-5
        end
    end
end
