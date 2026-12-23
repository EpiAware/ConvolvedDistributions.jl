# Tests for the uniform-window analytic pair methods (#77):
# Gamma/LogNormal/Weibull + Uniform for the CDF, any delay + Uniform for
# the density, and the solver-method dispatch scoping they run through.

@testitem "Gamma + Uniform analytic pair matches numeric quadrature" begin
    using Distributions

    cases = ((2.0, 1.5, 0.0, 2.0), (0.5, 3.0, 1.0, 1.0), (5.0, 0.8, 0.0, 4.0))
    for (shape, scale, pmin, pwidth) in cases
        delay = Gamma(shape, scale)
        primary = Uniform(pmin, pmin + pwidth)
        d_analytic = convolved(delay, primary)
        d_numeric = convolved(delay, primary; method = NumericSolver())
        for x in (0.1, 0.5, 1.0, 2.0, 3.0, 6.0, 15.0)
            @test cdf(d_analytic, x) ≈ cdf(d_numeric, x) atol = 1.0e-9
            @test logcdf(d_analytic, x) ≈ logcdf(d_numeric, x) atol = 1.0e-6
            @test pdf(d_analytic, x) ≈
                pdf(d_numeric, x) atol = 1.0e-6 rtol = 1.0e-3
            @test logpdf(d_analytic, x) ≈ logpdf(d_numeric, x) atol = 1.0e-4
        end
        # Below the primary's minimum the CDF is exactly zero.
        @test cdf(d_analytic, pmin - 1.0) == 0.0
    end
end

@testitem "LogNormal + Uniform analytic pair matches numeric quadrature" begin
    using Distributions

    cases = ((1.5, 0.5, 0.0, 3.0), (0.0, 1.0, 0.0, 1.0), (2.0, 0.3, 1.0, 2.0))
    for (mu, sigma, pmin, pwidth) in cases
        delay = LogNormal(mu, sigma)
        primary = Uniform(pmin, pmin + pwidth)
        d_analytic = convolved(delay, primary)
        d_numeric = convolved(delay, primary; method = NumericSolver())
        for x in (0.1, 0.5, 1.0, 2.0, 3.0, 6.0, 15.0)
            @test cdf(d_analytic, x) ≈ cdf(d_numeric, x) atol = 1.0e-9
            @test logcdf(d_analytic, x) ≈ logcdf(d_numeric, x) atol = 1.0e-6
            @test pdf(d_analytic, x) ≈
                pdf(d_numeric, x) atol = 1.0e-6 rtol = 1.0e-3
            @test logpdf(d_analytic, x) ≈ logpdf(d_numeric, x) atol = 1.0e-3
        end
        @test cdf(d_analytic, pmin - 1.0) == 0.0
    end
end

@testitem "Weibull + Uniform analytic pair matches numeric quadrature" begin
    using Distributions

    cases = ((1.5, 2.0, 0.0, 1.5), (0.7, 1.0, 0.0, 2.0), (3.0, 4.0, 1.0, 1.0))
    for (k, lambda, pmin, pwidth) in cases
        delay = Weibull(k, lambda)
        primary = Uniform(pmin, pmin + pwidth)
        d_analytic = convolved(delay, primary)
        d_numeric = convolved(delay, primary; method = NumericSolver())
        for x in (0.1, 0.5, 1.0, 2.0, 3.0, 6.0, 15.0)
            @test cdf(d_analytic, x) ≈ cdf(d_numeric, x) atol = 1.0e-6
            # `k = 0.7`'s density is near-singular at 0, so `NumericSolver`'s
            # own fixed-panel pdf quadrature (not the closed form, which
            # matches a finite difference of the cdf above to ~1e-9) is
            # only accurate to ~0.5% there -- rtol reflects that reference
            # limit, not the closed form's own accuracy. Since `logcdf`
            # now routes through the same closed form as `cdf` rather
            # than a fresh quadrature, its agreement with the numeric
            # arm's `logcdf` inherits the same ~0.5% ceiling.
            @test pdf(d_analytic, x) ≈
                pdf(d_numeric, x) atol = 1.0e-6 rtol = 1.0e-2
            @test logpdf(d_analytic, x) ≈ logpdf(d_numeric, x) atol = 1.0e-2
            @test logcdf(d_analytic, x) ≈ logcdf(d_numeric, x) atol = 1.0e-4
        end
        @test cdf(d_analytic, pmin - 1.0) == 0.0
    end
end

@testitem "Weibull partial_expectation guard: non-positive input" begin
    using ConvolvedDistributions: partial_expectation
    using Distributions

    # `partial_expectation(component::Weibull)` guards `t <= 0` and
    # returns exactly zero there rather than evaluating the closed
    # form; this is unreachable from `uniform_window_cdf` itself, so
    # exercise the closure directly at and below the boundary.
    for (k, lambda) in ((2.0, 1.5), (1.5, 2.0), (0.7, 3.0))
        M = partial_expectation(Weibull(k, lambda))
        @test M(0.0) == 0.0
        @test M(-1.0) == 0.0
        @test M(-1.0e-12) == 0.0
    end
end

@testitem "Gamma partial_expectation/upper_partial_expectation survive extreme shape" begin
    # `Γ(k+1)` overflows to `Inf` for an extreme shape (e.g. k ~ 1e32),
    # and `y^k` also overflows for `y = t/θ` not tiny, so the remainder
    # term computed as `y^k * exp(-y) / Γ(k+1)` would be an `Inf * 0`
    # indeterminate returning `NaN`, even though the term is genuinely
    # negligible there. The log-space form must underflow to `0`
    # correctly instead. Both components below have `θ = 1`, so `y = t`
    # is never tiny for the tested `t` and the overflow is genuinely
    # exercised (a large `θ` alongside a large `k` keeps `y` small enough
    # that `y^k` underflows cleanly on its own, without needing the fix).
    using ConvolvedDistributions: partial_expectation, upper_partial_expectation
    using Distributions

    for component in (
            Gamma(1.0097410503568854e32, 1.0),
            Gamma(5.363748528908569e195, 1.0),
        )
        pe = partial_expectation(component)
        upe = upper_partial_expectation(component)
        for t in (1.0, 4.0, 100.0)
            @test !isnan(pe(t))
            @test !isnan(upe(t))
            # Both terms are negligible in the extreme left tail of a
            # distribution centred at an astronomically large mean, so
            # the lower partial expectation is ~0 and the upper one is
            # ~the whole mean.
            @test pe(t) ≈ 0.0 atol = 1.0e-6
            @test upe(t) ≈ mean(component) rtol = 1.0e-6
        end
    end

    # Ordinary shapes must still round-trip: pe(t) + upe(t) == mean.
    for component in (Gamma(2.0, 1.5), Gamma(0.5, 3.0), Gamma(10.0, 0.2))
        pe = partial_expectation(component)
        upe = upper_partial_expectation(component)
        for t in (0.5, 2.0, 8.0)
            @test pe(t) + upe(t) ≈ mean(component) rtol = 1.0e-10
        end
    end
end

@testitem "Weibull upper_partial_expectation guard: non-positive input" begin
    using ConvolvedDistributions: upper_partial_expectation
    using Distributions

    # `upper_partial_expectation(component::Weibull)` guards `t <= 0`
    # and returns exactly `mean(component)` there rather than
    # evaluating the closed form; this is unreachable from
    # `uniform_window_ccdf` itself, so exercise the closure directly
    # at and below the boundary.
    for (k, lambda) in ((2.0, 1.5), (1.5, 2.0), (0.7, 3.0))
        component = Weibull(k, lambda)
        N = upper_partial_expectation(component)
        m = mean(component)
        @test N(0.0) == m
        @test N(-1.0) == m
        @test N(-1.0e-12) == m
    end
end

@testitem "Native analytic pairs used by AnalyticalSolver by default" begin
    using ConvolvedDistributions
    using ConvolvedDistributions: evaluation_path
    using Distributions

    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    @test d.method isa AnalyticalSolver
    @test evaluation_path(d, cdf) === :analytic

    # Batched and scalar CDF agree exactly (both route through the same
    # closed form, no quadrature panel-grid drift possible).
    xs = [0.5, 1.0, 2.0, 3.0]
    @test cdf(d, xs) == [cdf(d, x) for x in xs]
end

# ForwardDiff gradients of cdf/logcdf through the closed form, checked
# against central finite differences (same pattern as the Difference.jl
# ForwardDiff gradient test).

@testitem "Gamma + Uniform analytic pair cdf/logcdf ForwardDiff gradient" begin
    using Distributions, ForwardDiff

    fc = θ -> cdf(convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), 3.0)
    flc = θ -> logcdf(convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), 3.0)
    θ = [2.0, 1.5]

    gc = ForwardDiff.gradient(fc, θ)
    glc = ForwardDiff.gradient(flc, θ)
    @test all(isfinite, gc)
    @test all(isfinite, glc)

    h = 1.0e-6
    for i in eachindex(θ)
        θp = copy(θ)
        θm = copy(θ)
        θp[i] += h
        θm[i] -= h
        @test gc[i] ≈ (fc(θp) - fc(θm)) / (2h) atol = 1.0e-6
        @test glc[i] ≈ (flc(θp) - flc(θm)) / (2h) atol = 1.0e-6
    end

    # Batched cdf differentiates too, and matches the pointwise gradient.
    fb = θ -> sum(
        cdf(convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), [1.0, 3.0])
    )
    gb = ForwardDiff.gradient(fb, θ)
    @test all(isfinite, gb)
end

@testitem "LogNormal + Uniform pair cdf/logcdf ForwardDiff gradient" begin
    using Distributions, ForwardDiff

    fc = θ -> cdf(convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, 3.0)), 4.0)
    flc = θ -> logcdf(
        convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, 3.0)), 4.0
    )
    θ = [1.5, 0.5]

    gc = ForwardDiff.gradient(fc, θ)
    glc = ForwardDiff.gradient(flc, θ)
    @test all(isfinite, gc)
    @test all(isfinite, glc)

    h = 1.0e-6
    for i in eachindex(θ)
        θp = copy(θ)
        θm = copy(θ)
        θp[i] += h
        θm[i] -= h
        @test gc[i] ≈ (fc(θp) - fc(θm)) / (2h) atol = 1.0e-6
        @test glc[i] ≈ (flc(θp) - flc(θm)) / (2h) atol = 1.0e-6
    end
end

@testitem "Weibull + Uniform pair cdf/logcdf ForwardDiff gradient" begin
    using Distributions, ForwardDiff

    fc = θ -> cdf(convolved(Weibull(θ[1], θ[2]), Uniform(0.0, 1.5)), 2.5)
    flc = θ -> logcdf(convolved(Weibull(θ[1], θ[2]), Uniform(0.0, 1.5)), 2.5)
    θ = [1.5, 2.0]

    gc = ForwardDiff.gradient(fc, θ)
    glc = ForwardDiff.gradient(flc, θ)
    @test all(isfinite, gc)
    @test all(isfinite, glc)

    h = 1.0e-6
    for i in eachindex(θ)
        θp = copy(θ)
        θm = copy(θ)
        θp[i] += h
        θm[i] -= h
        @test gc[i] ≈ (fc(θp) - fc(θm)) / (2h) atol = 1.0e-6
        @test glc[i] ≈ (flc(θp) - flc(θm)) / (2h) atol = 1.0e-6
    end
end

@testitem "Uniform-window logcdf/ccdf/logccdf are analytic, both orders" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    pairs = (
        (Gamma(2.0, 1.5), Uniform(0.0, 2.0)),
        (LogNormal(1.5, 0.5), Uniform(0.0, 3.0)),
        (Weibull(1.5, 2.0), Uniform(0.0, 1.5)),
    )
    for (component, window) in pairs
        for d in (convolved(component, window), convolved(window, component))
            @test evaluation_path(d, logcdf) === :analytic
            @test evaluation_path(d, ccdf) === :analytic
            @test evaluation_path(d, logccdf) === :analytic

            lo = minimum(d)
            hi = isfinite(lo) ? lo + 20.0 : 20.0
            grid = range(lo - 1.0, hi; length = 40)
            for x in grid
                cdf_val = cdf(d, x)
                logcdf_val = logcdf(d, x)
                if cdf_val > 0
                    # `cdf` rounds towards one, so its log is good to a
                    # float's resolution there and no better.
                    @test logcdf_val ≈ log(cdf_val) atol = 1.0e-14
                else
                    @test logcdf_val == -Inf
                end

                ccdf_val = ccdf(d, x)
                logccdf_val = logccdf(d, x)
                if ccdf_val > 0
                    @test logccdf_val == log(ccdf_val)
                else
                    @test logccdf_val == -Inf
                end

                @test cdf_val + ccdf_val ≈ 1.0 atol = 1.0e-12
                @test 0.0 <= ccdf_val <= 1.0
            end
            @test issorted(-[ccdf(d, x) for x in grid])
        end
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
        @test ccdf(d, x) ≈ reference(component, window, x) rtol = 1.0e-10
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

@testitem "Uniform-window Gamma pair survives extreme shape on the analytic path" begin
    # Gamma + Uniform is a registered analytic pair, so `convolved`'s
    # default `AnalyticalSolver` routes through `partial_expectation`/
    # `upper_partial_expectation(::Gamma)` directly, rather than through
    # `_window_quantile`'s numeric quadrature path (which the same
    # extreme-shape class of parameter also affects, for a component
    # with no registered analytic pair).
    using Distributions

    for shape_param in (
            1.0097410503568854e32, 5.363748528908569e195,
        )
        d = convolved(Uniform(0.0, 1.0), Gamma(shape_param, 1.0))
        for x in (0.5, 1.0, 5.0, 100.0)
            @test !isnan(cdf(d, x))
            @test !isnan(pdf(d, x))
            @test !isnan(logpdf(d, x))
        end
    end
end

@testitem "Uniform-window cdf/ccdf are probabilities at the extremes" begin
    using Distributions

    pairs = (
        (Gamma(2.0, 1.5), Uniform(0.0, 2.0)),
        (LogNormal(1.5, 0.5), Uniform(0.0, 3.0)),
        (Weibull(1.5, 2.0), Uniform(0.0, 1.5)),
    )
    for (component, window) in pairs
        d = convolved(component, window)
        @test cdf(d, Inf) == 1.0
        @test logcdf(d, Inf) == 0.0
        @test ccdf(d, Inf) == 0.0
        @test logccdf(d, Inf) == -Inf

        @test cdf(d, -Inf) == 0.0
        @test ccdf(d, -Inf) == 1.0

        @test isnan(cdf(d, NaN))
        @test isnan(logcdf(d, NaN))
        @test isnan(ccdf(d, NaN))
        @test isnan(logccdf(d, NaN))
    end

    narrow = convolved(Gamma(2.0, 1.0), Uniform(0.0, 1.0e-6))
    @test cdf(narrow, 25.0) <= 1.0
    @test logcdf(narrow, 25.0) <= 0.0
end

@testitem "Uniform-window ccdf/logccdf ForwardDiff gradient" begin
    using Distributions, ForwardDiff

    cases = (
        (
            θ -> convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), [2.0, 1.5],
            3.0,
        ),
        (
            θ -> convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, 3.0)),
            [1.5, 0.5],
            4.0,
        ),
        (
            θ -> convolved(Weibull(θ[1], θ[2]), Uniform(0.0, 1.5)), [1.5, 2.0],
            2.5,
        ),
    )
    for (build, θ, x) in cases
        fq = θ -> ccdf(build(θ), x)
        flq = θ -> logccdf(build(θ), x)

        gq = ForwardDiff.gradient(fq, θ)
        glq = ForwardDiff.gradient(flq, θ)
        @test all(isfinite, gq)
        @test all(isfinite, glq)

        h = 1.0e-6
        for i in eachindex(θ)
            θp = copy(θ)
            θm = copy(θ)
            θp[i] += h
            θm[i] -= h
            @test gq[i] ≈ (fq(θp) - fq(θm)) / (2h) atol = 1.0e-6
            @test glq[i] ≈ (flq(θp) - flq(θm)) / (2h) atol = 1.0e-6
        end
    end
end

@testitem "solver dispatch scoping: NumericSolver bypass" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    d = convolved(
        Gamma(2.0, 1.5), Uniform(0.0, 2.0); method = NumericSolver()
    )
    @test evaluation_path(d, cdf) === :numeric
    @test evaluation_path(d, pdf) === :numeric

    da = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    @test cdf(d, 3.0) ≈ cdf(da, 3.0) atol = 1.0e-9
end

@testitem "solver dispatch scoping: three-component bypass" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    d3 = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0), Normal(0.0, 1.0))
    @test evaluation_path(d3, cdf) === :numeric
    @test evaluation_path(d3, pdf) === :numeric
end

@testitem "solver dispatch scoping: reversed component order" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    forward = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    reversed = convolved(Uniform(0.0, 2.0), Gamma(2.0, 1.5))

    @test evaluation_path(reversed, cdf) === :analytic
    @test cdf(reversed, 3.0) ≈ cdf(forward, 3.0)
    @test pdf(reversed, 3.0) ≈ pdf(forward, 3.0)
    @test logpdf(reversed, 3.0) ≈ logpdf(forward, 3.0)
end

@testitem "solver dispatch scoping: Difference/Product get no swap retry" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # Difference/Product are not commutative, so a swapped-order match
    # would silently compute the wrong quantity. Neither pair here has a
    # closed form for cdf (Difference/Product never try the S1
    # component-swap retry), so this confirms the plain fallback runs.
    d = difference(Gamma(2.0, 1.0), Uniform(0.0, 2.0))
    p = product(Gamma(2.0, 1.0), Uniform(0.0, 2.0))
    @test evaluation_path(d, cdf) === :numeric
    @test evaluation_path(p, cdf) === :numeric
end

@testitem "@inferred cdf/pdf for closed-form and non-closed-form pairs" begin
    using Distributions, Test

    for d in (
            convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0)),
            convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4)),
        )
        @test (@inferred(cdf(d, 1.0)); true)
        @test (@inferred(pdf(d, 1.0)); true)
        @test (@inferred(logpdf(d, 1.0)); true)
    end
end

@testitem "uniform-window density matches quadrature by family" begin
    using Distributions

    cases = [
        Gamma(2.0, 1.5) => Uniform(0.0, 2.0),
        LogNormal(1.5, 0.5) => Uniform(0.0, 3.0),
        Weibull(1.5, 2.0) => Uniform(0.0, 1.5),
        Normal(2.0, 1.0) => Uniform(-1.0, 1.0),
        Exponential(2.0) => Uniform(0.0, 2.0),
    ]

    for (delay, primary) in cases
        d = convolved(delay, primary)
        dn = convolved(delay, primary; method = NumericSolver())
        for x in (-5.0, -1.0, 0.5, 1.0, 3.0, 6.0, 15.0)
            @test pdf(d, x) ≈ pdf(dn, x) atol = 1.0e-6 rtol = 1.0e-3
            @test logpdf(d, x) ≈ logpdf(dn, x) atol = 1.0e-4 rtol = 1.0e-4
            @test pdf(d, x) >= 0.0
        end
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

@testitem "uniform-window pairs: edge cases" begin
    using Distributions

    # Boundary, far tail, NaN, non-zero minimum support, and the q = 0
    # branch (`l <= dmin` in `uniform_window_cdf`) that motivated
    # commit 640c2c2.
    delay = Gamma(2.0, 1.5)
    primary = Uniform(1.0, 3.0)
    d = convolved(delay, primary)
    dmin = minimum(delay) + minimum(primary)
    @test minimum(d) == dmin

    # Exactly at the support edge: zero, not a numerical artefact.
    @test cdf(d, dmin) == 0.0
    @test pdf(d, dmin) == 0.0

    # q = 0 branch: inside the window but the delay's own CDF window
    # collapses to its support minimum.
    @test cdf(d, dmin + 0.5) > 0.0
    @test pdf(d, dmin + 0.5) > 0.0

    # NaN propagates rather than erroring or returning a finite value.
    @test isnan(cdf(d, NaN))
    @test isnan(pdf(d, NaN))
    @test isnan(logpdf(d, NaN))

    # Far tail: finite (or -Inf for logpdf), non-negative, not NaN.
    @test pdf(d, 1000.0) >= 0.0
    @test !isnan(pdf(d, 1000.0))
    @test isfinite(logpdf(d, 1000.0))
end

@testitem "Uniform + Uniform tie-break for pdf/logpdf" begin
    using Distributions

    # `convolved_pdf`/`convolved_logpdf` mirror the (delay, primary) order
    # for every `UnivariateDistribution` delay, including `Uniform`
    # itself -- the resulting method collision at (Uniform, Uniform) is
    # resolved by a dedicated tie-break method (S1.5). Checked against
    # NumericSolver since the density is exact and symmetric either way.
    d = convolved(Uniform(0.0, 1.0), Uniform(0.5, 1.5))
    dn = convolved(
        Uniform(0.0, 1.0), Uniform(0.5, 1.5); method = NumericSolver()
    )
    for x in (0.2, 0.75, 1.2, 1.6)
        @test pdf(d, x) ≈ pdf(dn, x) atol = 1.0e-9
        @test logpdf(d, x) ≈ logpdf(dn, x) atol = 1.0e-6
    end
end

@testitem "vector-x pdf/logpdf agree with scalar, both component orders" begin
    using Distributions

    # Only `cdf`'s vector form is checked against its scalar counterpart
    # elsewhere in this file; `pdf`/`logpdf` have their own vector-`x`
    # skeleton methods (S1.4), mirrored the same way as the scalar ones,
    # so exercise all four combinations: (delay, primary) and
    # (primary, delay) order, `pdf` and `logpdf`.
    xs = [0.5, 1.0, 2.0, 3.0]

    forward = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    reversed = convolved(Uniform(0.0, 2.0), Gamma(2.0, 1.5))
    for d in (forward, reversed)
        @test pdf(d, xs) == [pdf(d, x) for x in xs]
        @test logpdf(d, xs) == [logpdf(d, x) for x in xs]
    end

    # The (Uniform, Uniform) tie-break also has its own vector-`x` method.
    du = convolved(Uniform(0.0, 1.0), Uniform(0.5, 1.5))
    @test pdf(du, xs) == [pdf(du, x) for x in xs]
    @test logpdf(du, xs) == [logpdf(du, x) for x in xs]

    # And the mirrored vector-`x` cdf, not just the forward order checked
    # above.
    @test cdf(reversed, xs) == [cdf(reversed, x) for x in xs]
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

@testitem "Extended Uniform-window closed forms match quadrature" begin
    using ConvolvedDistributions: evaluation_path, has_closed_form
    using Distributions

    families = (
        ("Exponential", Exponential(2.0), (0.1, 1.0, 3.0, 8.0, 20.0)),
        ("Normal", Normal(2.0, 1.2), (-2.0, 0.5, 2.5, 4.5, 8.0)),
        ("Beta", Beta(2.0, 3.0), (0.05, 0.3, 0.7, 1.2, 2.2)),
        ("Erlang", Erlang(3, 1.5), (0.5, 2.0, 4.5, 9.0, 15.0)),
        ("Chisq", Chisq(4.0), (0.5, 2.0, 4.5, 9.0, 16.0)),
        ("Uniform", Uniform(0.5, 2.5), (0.2, 0.8, 1.8, 3.0, 4.2)),
        (
            "InverseGamma(alpha>1)", InverseGamma(3.0, 2.0),
            (0.4, 1.0, 2.0, 4.0, 8.0),
        ),
        ("Pareto(alpha>1)", Pareto(2.5, 1.0), (1.1, 1.5, 2.5, 4.0, 8.0)),
        (
            "LogLogistic(beta>1)", LogLogistic(2.0, 3.0),
            (0.1, 1.0, 3.0, 8.0, 50.0),
        ),
        (
            "LogLogistic(beta near 1)", LogLogistic(3.0, 1.5),
            (0.1, 1.0, 3.0, 8.0, 50.0),
        ),
        # The inverse chi-squared with nu degrees of freedom is
        # `InverseGamma(nu / 2, 1 / 2)`, so it takes the InverseGamma closed
        # form.
        (
            "InverseChisq(nu=6)", InverseGamma(3.0, 0.5),
            (0.05, 0.2, 0.5, 1.0, 3.0),
        ),
    )

    for (name, delay, xs) in families
        @testset "$name + Uniform" begin
            primary = Uniform(0.0, 2.0)
            for (d_a, d_n) in (
                    (
                        convolved(delay, primary),
                        convolved(delay, primary; method = NumericSolver()),
                    ),
                    (
                        convolved(primary, delay),
                        convolved(primary, delay; method = NumericSolver()),
                    ),
                )
                @test evaluation_path(d_a, cdf) === :analytic
                @test has_closed_form(d_a, cdf)
                @test evaluation_path(d_a, ccdf) === :analytic
                @test evaluation_path(d_a, logcdf) === :analytic
                @test evaluation_path(d_a, logccdf) === :analytic
                for x in xs
                    @test cdf(d_a, x) ≈ cdf(d_n, x) atol = 1.0e-7 rtol = 1.0e-5
                    @test ccdf(d_a, x) ≈
                        ccdf(d_n, x) atol = 1.0e-7 rtol = 1.0e-5
                    @test logcdf(d_a, x) ≈ logcdf(d_n, x) atol = 1.0e-4
                    @test logccdf(d_a, x) ≈ logccdf(d_n, x) atol = 1.0e-4
                end
                xvec = collect(xs)
                @test cdf(d_a, xvec) ≈ [cdf(d_a, x) for x in xvec]
            end
        end
    end
end

@testitem "Uniform-window edge cases: infinite means, Normal extremes, Float32" begin
    using ConvolvedDistributions: evaluation_path, uniform_window_cdf,
        uniform_window_ccdf
    using Distributions

    # InverseGamma with alpha <= 1 falls back cleanly to numeric without
    # constructing negative-shape Gamma.
    d_ig = convolved(InverseGamma(0.8, 1.0), Uniform(0.0, 2.0))
    @test evaluation_path(d_ig, cdf) === :numeric
    @test 0.0 < cdf(d_ig, 2.0) < 1.0
    @test 0.0 < ccdf(d_ig, 2.0) < 1.0

    # LogLogistic with beta <= 1 has no finite mean, so it also falls back to
    # numeric rather than building a Beta with a non-positive parameter.
    for beta in (0.8, 1.0)
        d_ll = convolved(LogLogistic(2.0, beta), Uniform(0.0, 2.0))
        @test evaluation_path(d_ll, cdf) === :numeric
        @test 0.0 < cdf(d_ll, 3.0) < 1.0
        @test 0.0 < ccdf(d_ll, 3.0) < 1.0
        @test isfinite(logcdf(d_ll, 3.0))
        @test isfinite(logccdf(d_ll, 3.0))
    end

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

    # The public closures reject a shape with no finite mean.
    @test_throws DomainError ConvolvedDistributions.partial_expectation(
        LogLogistic(2.0, 1.0)
    )
    @test_throws DomainError ConvolvedDistributions.upper_partial_expectation(
        LogLogistic(2.0, 0.8)
    )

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

@testitem "tilted_window_* match quadrature" begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_logcdf,
        tilted_window_pdf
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
                c_got = tilted_window_cdf(delay, pmin, pmax, r, x)
                c_ref = ref_tilted_cdf(delay, pmin, pmax, r, x)
                @test c_got ≈ c_ref atol = 1.0e-8 rtol = 1.0e-6
                @test tilted_window_logcdf(delay, pmin, pmax, r, x) ≈
                    (c_got <= 0 ? -Inf : log(c_got)) atol = 1.0e-12
                p_got = tilted_window_pdf(delay, pmin, pmax, r, x)
                p_ref = ref_tilted_pdf(delay, pmin, pmax, r, x)
                @test p_got ≈ p_ref atol = 1.0e-7 rtol = 1.0e-5
            end
        end
    end

    # Gamma rate limit (-r >= 1/theta) falls back cleanly to quadrature
    g = Gamma(2.0, 2.0) # rate = 0.5
    @test tilted_window_cdf(g, 0.0, 2.0, -0.5, 3.0) ≈
        ref_tilted_cdf(g, 0.0, 2.0, -0.5, 3.0) atol = 1.0e-8
    @test tilted_window_cdf(g, 0.0, 2.0, -0.8, 3.0) ≈
        ref_tilted_cdf(g, 0.0, 2.0, -0.8, 3.0) atol = 1.0e-8

    # Large r * x stays finite (no exp(r * d) / exp(log_prefac) overflow)
    @test isfinite(
        tilted_window_cdf(Normal(1000.0, 2.0), 0.0, 2.0, 1.0, 1002.0)
    )
    @test isfinite(tilted_window_cdf(Exponential(1.0), 0.0, 2.0, 1.0, 1000.0))
    @test tilted_window_cdf(Normal(0.0, 1.0), 0.0, 1.0, 1.0, 1000.0) ≈ 1.0
    @test tilted_window_pdf(Normal(0.0, 1.0), 0.0, 1.0, 1.0, 1000.0) == 0.0
    @test tilted_window_cdf(Normal(0.0, 1.0), 0.0, 1.0, -1.0, -1000.0) == 0.0
    @test tilted_window_pdf(Normal(0.0, 1.0), 0.0, 1.0, -1.0, -1000.0) == 0.0
end

@testitem "tilted_window_* r = 0 AD derivatives and duck types" begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_pdf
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
                r -> tilted_window_cdf(delay, pmin, pmax, r, x), 0.0
            )
            dc_fd = (
                tilted_window_cdf(delay, pmin, pmax, eps_fd, x) -
                    tilted_window_cdf(delay, pmin, pmax, -eps_fd, x)
            ) / (2 * eps_fd)
            @test isfinite(dc_ad)
            @test abs(dc_ad) > 0
            @test dc_ad ≈ dc_fd atol = 1.0e-7 rtol = 1.0e-5

            dp_ad = ForwardDiff.derivative(
                r -> tilted_window_pdf(delay, pmin, pmax, r, x), 0.0
            )
            dp_fd = (
                tilted_window_pdf(delay, pmin, pmax, eps_fd, x) -
                    tilted_window_pdf(delay, pmin, pmax, -eps_fd, x)
            ) / (2 * eps_fd)
            @test isfinite(dp_ad)
            @test abs(dp_ad) > 0
            @test dp_ad ≈ dp_fd atol = 1.0e-7 rtol = 1.0e-5
        end
    end

    # Float32 return type and duck-typed component safety
    @test tilted_window_cdf(
        Normal(2.0f0, 1.0f0), 0.0f0, 2.0f0, 0.0f0, 3.0f0
    ) isa Float32
    @test tilted_window_pdf(
        Normal(2.0f0, 1.0f0), 0.0f0, 2.0f0, 0.0f0, 3.0f0
    ) isa Float32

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
    @test tilted_window_cdf(duck_d, 0.0, 2.0, 0.2, 2.5) ≈
        tilted_window_cdf(Exponential(2.0), 0.0, 2.0, 0.2, 2.5) atol = 1.0e-8
    @test tilted_window_pdf(duck_d, 0.0, 2.0, 0.2, 2.5) ≈
        tilted_window_pdf(Exponential(2.0), 0.0, 2.0, 0.2, 2.5) atol = 1.0e-8
end

@testitem "Gamma + Uniform lower-tail logcdf is finite and matches log-space quadrature" begin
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
        @test logcdf(d, x) ≈ reference rtol = 1.0e-10
        @test cdf(d, x) ≈ exp(reference) rtol = 1.0e-10
    end

    # The series and the integration-by-parts form agree where both are
    # accurate.
    delay = Gamma(3.0, 1.2)
    window = Uniform(0.0, 2.0)
    k, θ = shape(delay), scale(delay)
    closure = t -> k * θ * cdf(Gamma(k + 1, θ), t)
    for x in (0.2, 0.7, 1.2, 1.9)
        @test cdf(convolved(delay, window), x) ≈
            ConvolvedDistributions.uniform_window_cdf(
            delay, window, x, closure
        ) rtol = 1.0e-9
    end
end

@testitem "Uniform-window CDF and CCDF stay accurate for a window far narrower than the delay" begin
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
        (LogNormal(1.0, 0.5), 1.0e-9, 3.0),
        (Weibull(2.0, 3.0), 1.0e-8, 2.5),
        (Gamma(4.0, 1.5), 1.0e-9, 5.0),
    )
    for (delay, w, x) in cases
        d = convolved(delay, Uniform(0.0, w))
        cdf_mean = window_mean(u -> cdf(delay, u), x - w, x)
        ccdf_mean = window_mean(u -> ccdf(delay, u), x - w, x)
        @test cdf(d, x) ≈ cdf_mean rtol = 1.0e-12
        @test ccdf(d, x) ≈ ccdf_mean rtol = 1.0e-12
    end
end

@testitem "Vector uniform_window_cdf and ccdf match the scalar methods" begin
    using Distributions
    const CD = ConvolvedDistributions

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
    for c in comps, w in windows, xs in grids
        pe = CD.partial_expectation(c)
        upe = CD.upper_partial_expectation(c)
        @test isequal(
            CD.uniform_window_cdf(c, w, xs),
            [CD.uniform_window_cdf(c, w, x, pe) for x in xs]
        )
        @test isequal(
            CD.uniform_window_ccdf(c, w, xs),
            [CD.uniform_window_ccdf(c, w, x, pe, upe) for x in xs]
        )
    end

    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    xs = collect(0.0:1.0:40.0)
    @test cdf(d, xs) == [cdf(d, x) for x in xs]
end

@testitem "Vector uniform_window_cdf ForwardDiff gradient" begin
    using Distributions
    using ForwardDiff
    const CD = ConvolvedDistributions

    xs = collect(0.0:1.0:30.0)
    w = Uniform(0.0, 1.0)
    shared(θ) = sum(CD.uniform_window_cdf(Gamma(θ[1], θ[2]), w, xs))
    function pointwise(θ)
        c = Gamma(θ[1], θ[2])
        pe = CD.partial_expectation(c)
        return sum(CD.uniform_window_cdf(c, w, x, pe) for x in xs)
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
        @test ConvolvedDistributions.uniform_window_ccdf(delay, window, xs) ≈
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
    using ConvolvedDistributions: partial_expectation, uniform_window_ccdf,
        upper_partial_expectation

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
    survival(d, w, x::Real) = uniform_window_ccdf(
        d, w, x, partial_expectation(d), upper_partial_expectation(d)
    )
    survival(d, w, x) = uniform_window_ccdf(d, w, x)
    probability(d, w, x) = cdf(convolved(d, w), x)
    θ = [0.0, 1.0, 2.0, 1.3]
    for delay in delays, f in (probability, survival)
        batch(q) = sum(abs2, f(delay(q), window(q), xs))
        alone(q) = sum(x -> abs2(f(delay(q), window(q), x)), xs)
        @test ForwardDiff.gradient(batch, θ) ≈
            ForwardDiff.gradient(alone, θ) rtol = 1.0e-12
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
