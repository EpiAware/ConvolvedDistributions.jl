@testitem "Auto Fourier route sizes its terms to the window and spread" begin
    using ConvolvedDistributions: _auto_fourier_terms, _should_auto_fourier
    using Distributions

    narrow = convolved(
        LogNormal(0.5, 0.4), LogNormal(0.6, 0.3),
        LogNormal(0.4, 0.5), LogNormal(0.7, 0.2)
    )
    moderate = convolved(
        LogNormal(0.8, 0.6), LogNormal(0.6, 0.5),
        LogNormal(0.5, 0.6), LogNormal(0.7, 0.5)
    )
    wide = convolved(
        LogNormal(1.0, 0.9), LogNormal(0.8, 0.7),
        LogNormal(0.5, 0.8), LogNormal(0.7, 0.6)
    )

    @test _should_auto_fourier(narrow, narrow.method)
    @test _should_auto_fourier(moderate, moderate.method)
    # A window this much wider than the spread would need more terms than
    # the cap, so the quadrature route is kept.
    @test _auto_fourier_terms(wide) > 2048
    @test !_should_auto_fourier(wide, wide.method)
    @test _auto_fourier_terms(moderate) > _auto_fourier_terms(narrow)

    # The default route agrees with a converged Fourier reference where the
    # old fixed 512 terms left errors near 1e-6.
    ref = convolved(
        LogNormal(0.8, 0.6), LogNormal(0.6, 0.5),
        LogNormal(0.5, 0.6), LogNormal(0.7, 0.5);
        method = FourierSolver(; n = 2048)
    )
    for x in (0.5, 2.0, 5.0, 10.0, 30.0)
        @test pdf(moderate, x) ≈ pdf(ref, x) atol = 1.0e-9
        @test cdf(moderate, x) ≈ cdf(ref, x) atol = 1.0e-9
    end
end

@testitem "Wide three-component law keeps the quadrature route and converges" begin
    using ConvolvedDistributions: _should_auto_fourier, GaussLegendre
    using Distributions

    comps = (LogNormal(1.0, 0.9), LogNormal(0.8, 0.7), LogNormal(0.5, 0.8))
    d = convolved(comps...)
    @test !_should_auto_fourier(d, d.method)
    fine = convolved(comps...; method = NumericSolver(GaussLegendre(; n = 192)))
    for x in (0.5, 2.0, 5.0, 10.0, 30.0)
        @test pdf(d, x) ≈ pdf(fine, x) atol = 1.0e-5
        @test cdf(d, x) ≈ cdf(fine, x) atol = 1.0e-6
    end
end

@testitem "Auto Fourier terms clamp for an extreme component" begin
    using ConvolvedDistributions: _auto_fourier_terms, _should_auto_fourier
    using Distributions

    # An optimiser line search can step to a Gamma whose window is hundreds of
    # orders of magnitude wider than any usable term count; the count must not
    # overflow an integer.
    gt = Gamma(2.2437921678994247e29, 4.074368655183154e32)
    inc = LogNormal(1.6, 0.5)
    si = convolved(gt, difference(inc, inc))
    @test _auto_fourier_terms(si) > 2048
    @test !_should_auto_fourier(si, si.method)
    for f in (logpdf, pdf, cdf)
        value = f(si, 3.0)
        @test !isnan(value)
        @test value != Inf
    end
end

@testitem "One point of a three-delay sum is cheap and matches a batch" begin
    using Distributions

    # A serial interval: a generation time plus the difference of two
    # incubation periods, whose characteristic function is not closed form.
    incubation = LogNormal(1.6, 0.5)
    d = convolved(Gamma(2.5, 2.0), difference(incubation, incubation))
    xs = [-15.0, -3.0, 3.0, 20.0]
    for f in (cdf, pdf, logpdf)
        @test f.(d, xs) ≈ f(d, xs) rtol = 1.0e-6
        f(d, 3.0)
        @test (@allocated f(d, 3.0)) < 100_000
    end
end

@testitem "One point of a three-delay sum is accurate in both tails" begin
    using Distributions

    # Log CDF and log survival by a trapezoid rule over two of the delays, each
    # on the scale of its quantiles.
    a, b, c = LogNormal(0.5, 0.4), LogNormal(1.0, 0.5), LogNormal(1.5, 0.5)
    sums = (
        convolved(a, b, c), convolved(c, a, b), convolved(b, c, a),
        convolved(a, convolved(b, c)), convolved(convolved(c, a), b),
    )
    delays = (
        (3.0, 4.315798546874e-5, 0.999956842014574),
        (15.0, 0.927722057496343, 0.0722779425037005),
        (80.0, 0.999999990958741, 9.0413014e-9),
        (150.0, 0.999999999998208, 1.7922992e-12),
    )
    onset, infectiousness = LogNormal(1.6, 0.5), Gamma(2.5, 2.0)
    intervals = (
        convolved(infectiousness, difference(onset, onset)),
        convolved(difference(onset, onset), infectiousness),
        difference(convolved(infectiousness, onset), onset),
    )
    serial = (
        (-60.0, 6.5254722e-8, 0.999999934745278),
        (3.0, 0.352770961030701, 0.647229038969299),
        (100.0, 0.999999998992515, 1.00748539423e-9),
    )
    for (laws, values) in ((sums, delays), (intervals, serial))
        for d in laws, (x, below, above) in values
            @test logcdf(d, x) ≈ log(below) atol = 2.0e-7
            @test logccdf(d, x) ≈ log(above) atol = 2.0e-7
        end
    end
end
