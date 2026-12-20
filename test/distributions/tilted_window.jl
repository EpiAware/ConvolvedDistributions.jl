@testsnippet TiltedReference begin
    using Distributions
    using Integrals: IntegralProblem, QuadGKJL, solve

    # 256-bit quadrature reference for the CDF, survival and density of
    # `delay + Z`, with `Z` tilted by `r` on `[pmin, pmax]`.
    function _big_delay(d::Weibull)
        return Weibull(big(shape(d)), big(scale(d)))
    end
    _big_delay(d::LogNormal) = LogNormal(big(d.μ), big(d.σ))
    _big_delay(d::LogLogistic) = LogLogistic(big.(params(d))...)

    function _big_integral(f, lo, hi)
        lo < hi || return zero(lo)
        prob = IntegralProblem((u, _) -> f(u), (lo, hi))
        return solve(prob, QuadGKJL(); reltol = 1.0e-25, abstol = 0).u
    end

    function tilted_reference(delay, pmin, pmax, r, x)
        return setprecision(BigFloat, 256) do
            pmin, pmax, r, x = big.((pmin, pmax, r, x))
            db = _big_delay(delay)
            dens(u) = r * exp(r * (u - pmin)) / expm1(r * (pmax - pmin))
            hi = min(pmax, x)
            c = _big_integral(u -> cdf(db, x - u) * dens(u), pmin, hi)
            s = _big_integral(u -> ccdf(db, x - u) * dens(u), pmin, hi) +
                _big_integral(dens, max(x, pmin), pmax)
            p = _big_integral(u -> pdf(db, x - u) * dens(u), pmin, hi)
            Float64.((c, s, p))
        end
    end
end

@testitem "tilted_window_* series families match 256-bit quadrature" setup = [
    TiltedReference,
] begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_ccdf,
        tilted_window_logcdf, tilted_window_pdf, _tilted_series_parts

    pmin, pmax = 0.5, 2.5
    delays = (
        Weibull(1.5, 5.0), Weibull(0.7, 2.0),
        LogNormal(1.0, 0.5), LogNormal(1.5, 1.2),
        LogLogistic(4.0, 3.0), LogLogistic(2.0, 1.5),
    )
    xs = (pmin + 1.0e-6, 0.8, 3.0, 6.5, 15.0, 40.0, 120.0)
    n_series = Ref(0)
    for delay in delays, r in (-1.0, -0.3, -0.02, 0.02, 0.3, 1.0), x in xs
        c_ref, s_ref, p_ref = tilted_reference(delay, pmin, pmax, r, x)
        c = tilted_window_cdf(delay, pmin, pmax, r, x)
        s = tilted_window_ccdf(delay, pmin, pmax, r, x)
        p = tilted_window_pdf(delay, pmin, pmax, r, x)
        @test c ≈ c_ref rtol = 1.0e-8
        @test s ≈ s_ref rtol = 1.0e-8
        @test p ≈ p_ref rtol = 1.0e-8
        # Absolute near log(1) = 0, relative in the lower tail.
        @test tilted_window_logcdf(delay, pmin, pmax, r, x) ≈ log(c_ref) rtol =
            1.0e-8 atol = 1.0e-12
        n_series[] += _tilted_series_parts(delay, r, pmax - pmin, x - pmin).ok
    end
    # Most of the grid goes through the series rather than the fallback.
    @test n_series[] >= 180
end

@testitem "tilted_window_* series families in the far tails" setup = [
    TiltedReference,
] begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_ccdf,
        tilted_window_pdf, _tilted_series_parts

    pmin, pmax = 0.0, 2.0
    # (delay, r, x, whether the series rather than quadrature is expected)
    cases = (
        # Far lower tail: the CDF is tiny and carried by the series.
        (Weibull(1.5, 5.0), 0.3, 1.0e-6, true),
        (Weibull(0.7, 2.0), -0.3, 1.0e-8, true),
        (LogNormal(1.0, 0.5), 0.3, 0.15, true),
        (LogNormal(1.5, 1.2), -1.0, 1.0e-3, true),
        (LogLogistic(4.0, 3.0), 0.3, 1.0e-4, true),
        (LogLogistic(2.0, 1.5), -1.0, 1.0e-6, true),
        # Far upper tail: the survival is tiny.
        (Weibull(1.5, 5.0), -0.3, 60.0, true),
        (Weibull(1.5, 5.0), 0.3, 60.0, false),
        (LogNormal(1.0, 0.5), -0.3, 60.0, true),
        (LogNormal(1.0, 0.5), 0.3, 60.0, false),
        (LogLogistic(4.0, 3.0), -0.1, 500.0, true),
        (LogLogistic(4.0, 3.0), -0.3, 500.0, false),
        (LogLogistic(4.0, 3.0), 0.3, 1.0e4, false),
    )
    for (delay, r, x, series) in cases
        @test _tilted_series_parts(delay, r, pmax - pmin, x - pmin).ok ==
            series
        c_ref, s_ref, p_ref = tilted_reference(delay, pmin, pmax, r, x)
        @test c_ref < 1.0e-6 || s_ref < 1.0e-6
        @test tilted_window_cdf(delay, pmin, pmax, r, x) ≈ c_ref rtol = 1.0e-8
        @test tilted_window_ccdf(delay, pmin, pmax, r, x) ≈ s_ref rtol =
            1.0e-8
        @test tilted_window_pdf(delay, pmin, pmax, r, x) ≈ p_ref rtol = 1.0e-8
    end
end

@testitem "tilted_window_* series families fall back to quadrature" setup = [
    TiltedReference,
] begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_ccdf,
        AnalyticalSolver, NumericSolver

    # Near r = 0 and under NumericSolver the series is skipped, so these
    # exercise the quadrature CDF and survival, including x inside the window.
    pmin, pmax = 0.5, 2.5
    for delay in (Weibull(1.5, 5.0), LogNormal(1.0, 0.5), LogLogistic(4.0, 3.0))
        for x in (0.9, 2.0, 6.5, 30.0)
            for (r, method) in (
                    (1.0e-6, AnalyticalSolver()), (0.3, NumericSolver()),
                )
                c_ref, s_ref, _ = tilted_reference(delay, pmin, pmax, r, x)
                @test tilted_window_cdf(delay, pmin, pmax, r, x; method) ≈
                    c_ref rtol = 1.0e-6
                @test tilted_window_ccdf(delay, pmin, pmax, r, x; method) ≈
                    s_ref rtol = 1.0e-6
            end
        end
    end
end

@testitem "tilted_window_* series families differentiate" begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_ccdf,
        tilted_window_pdf, _tilted_series_parts
    using Distributions
    using ForwardDiff

    families = (
        (θ -> Weibull(θ[1], θ[2]), [1.5, 5.0]),
        (θ -> Weibull(θ[1], θ[2]), [0.7, 2.0]),
        (θ -> LogNormal(θ[1], θ[2]), [1.0, 0.5]),
        (θ -> LogLogistic(θ[1], θ[2]), [4.0, 3.0]),
    )
    h = 1.0e-6
    for (make, θ0) in families, r in (-0.4, 0.25), x in (0.5, 3.0, 9.0)
        @test _tilted_series_parts(make(θ0), r, 2.0, x).ok
        for f in (tilted_window_cdf, tilted_window_ccdf, tilted_window_pdf)
            g = v -> f(make(v), 0.0, 2.0, v[3], v[4])
            v0 = [θ0; r; x]
            ad = ForwardDiff.gradient(g, v0)
            fd = map(1:4) do i
                e = h .* (1:4 .== i)
                (g(v0 .+ e) - g(v0 .- e)) / (2h)
            end
            @test ad ≈ fd rtol = 1.0e-5 atol = 1.0e-9
        end
    end
end

@testitem "tilted_window_* series families are type stable" begin
    using ConvolvedDistributions: tilted_window_cdf, tilted_window_ccdf,
        tilted_window_pdf
    using Distributions
    using ForwardDiff

    for delay in (Weibull(1.5, 5.0), LogNormal(1.0, 0.5), LogLogistic(4.0, 3.0))
        for f in (tilted_window_cdf, tilted_window_ccdf, tilted_window_pdf)
            @test (@inferred f(delay, 0.0, 2.0, 0.25, 3.0)) isa Float64
            r = ForwardDiff.Dual(0.25, 1.0)
            @test (@inferred f(delay, 0.0, 2.0, r, 3.0)) isa ForwardDiff.Dual
        end
    end
    @test tilted_window_cdf(
        Weibull(1.5f0, 5.0f0), 0.0f0, 2.0f0, 0.2f0, 3.0f0
    ) isa Float32
    @test tilted_window_ccdf(
        LogNormal(1.0f0, 0.5f0), 0.0f0, 2.0f0, 0.2f0, 3.0f0
    ) isa Float32
    @test tilted_window_pdf(
        LogLogistic(2.0f0, 3.0f0), 0.0f0, 2.0f0, 0.2f0, 3.0f0
    ) isa Float32
end
