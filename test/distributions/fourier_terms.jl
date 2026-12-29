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
    xs = [0.5, 1.0, 2.0, 3.0, 5.0, 7.0, 10.0, 30.0]
    @test pdf(moderate, xs) ≈ pdf(ref, xs) atol = 1.0e-9
    @test cdf(moderate, xs) ≈ cdf(ref, xs) atol = 1.0e-9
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

@testitem "The Fourier route is taken only where it is faster" begin
    using ConvolvedDistributions: _is_fourier_faster
    using Distributions

    gamma(k) = Gamma(k, 1.0 / k)
    waits(k) = LogNormal(0.1 * k, 0.4)
    point = 3.0
    batch(n) = fill(point, n)

    # Every characteristic function is in closed form.
    @test _is_fourier_faster(convolved(gamma(1), gamma(2), gamma(3)), point)
    # Two or four laws need a table.
    two = convolved(gamma(2), waits(1), waits(2))
    four = convolved(waits(1), waits(2), waits(3), waits(4))
    for (d, turn) in ((two, 4), (four, 7))
        @test !_is_fourier_faster(d, point)
        @test !_is_fourier_faster(d, batch(turn - 1))
        @test _is_fourier_faster(d, batch(turn))
    end
    # One table among four laws pays for itself at one point.
    one_table = convolved(gamma(1), gamma(2), gamma(3), waits(1))
    @test _is_fourier_faster(one_table, point)
    # One half of the sum is itself three laws.
    @test _is_fourier_faster(convolved(four, waits(5)), point)
    @test _is_fourier_faster(difference(two, waits(5)), point)
    @test !_is_fourier_faster(difference(waits(5), waits(1)), point)

    # The value does not depend on the route by more than the documented error.
    xs = collect(1.0:9.0)
    for d in (two, four)
        @test pdf(d, xs) ≈ [pdf(d, x) for x in xs] atol = 1.0e-7
        @test cdf(d, xs) ≈ [cdf(d, x) for x in xs] atol = 1.0e-7
    end
end
