@testsnippet TiltedSum begin
    tilted(delay, a, b, r; kwargs...) =
        convolved(delay, ExponentiallyTilted(a, b, r); kwargs...)
end

@testsnippet TiltedReference begin
    using Distributions
    using Integrals: IntegralProblem, QuadGKJL, solve

    # 256-bit quadrature reference for the CDF, survival and density of
    # `delay + Z`, with `Z` tilted by `r` on `[pmin, pmax]`.
    function _big_delay(d::Weibull)
        return Weibull(big(shape(d)), big(scale(d)))
    end
    _big_delay(d::LogNormal) = LogNormal(big(d.μ), big(d.σ))
    _big_delay(d::Normal) = Normal(big(d.μ), big(d.σ))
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
            dens(u) = iszero(r) ? inv(pmax - pmin) :
                r * exp(r * (u - pmin)) / expm1(r * (pmax - pmin))
            hi = min(pmax, x)
            c = _big_integral(u -> cdf(db, x - u) * dens(u), pmin, hi)
            s = _big_integral(u -> ccdf(db, x - u) * dens(u), pmin, hi) +
                _big_integral(dens, max(x, pmin), pmax)
            p = _big_integral(u -> pdf(db, x - u) * dens(u), pmin, hi)
            Float64.((c, s, p))
        end
    end
end

@testitem "a delay beside a tilted window matches 256-bit quadrature" setup = [
    TiltedReference, TiltedSum,
] begin
    pmin, pmax = 0.5, 2.5
    delays = (
        Weibull(1.5, 5.0), Weibull(0.7, 2.0),
        LogNormal(1.0, 0.5), LogNormal(1.5, 1.2),
        LogLogistic(4.0, 3.0), LogLogistic(2.0, 1.5),
    )
    xs = (pmin + 1.0e-6, 0.8, 3.0, 6.5, 15.0, 40.0, 120.0)
    for delay in delays, r in (-1.0, -0.3, -0.02, 0.02, 0.3, 1.0), x in xs
        c_ref, s_ref, p_ref = tilted_reference(delay, pmin, pmax, r, x)
        c = cdf(tilted(delay, pmin, pmax, r), x)
        s = ccdf(tilted(delay, pmin, pmax, r), x)
        p = pdf(tilted(delay, pmin, pmax, r), x)
        @test c ≈ c_ref rtol = 1.0e-8
        @test s ≈ s_ref rtol = 1.0e-8
        @test p ≈ p_ref rtol = 1.0e-8
        # Absolute near log(1) = 0, relative in the lower tail.
        @test logcdf(tilted(delay, pmin, pmax, r), x) ≈ log(c_ref) rtol =
            1.0e-8 atol = 1.0e-12
    end
end

@testitem "a delay beside a tilted window in the far tails" setup = [
    TiltedReference, TiltedSum,
] begin
    pmin, pmax = 0.0, 2.0
    cases = (
        # Far lower tail: the CDF is tiny.
        (Weibull(1.5, 5.0), 0.3, 1.0e-6),
        (Weibull(0.7, 2.0), -0.3, 1.0e-8),
        (LogNormal(1.0, 0.5), 0.3, 0.15),
        (LogNormal(1.5, 1.2), -1.0, 1.0e-3),
        (LogLogistic(4.0, 3.0), 0.3, 1.0e-4),
        (LogLogistic(2.0, 1.5), -1.0, 1.0e-6),
        # Far upper tail: the survival is tiny.
        (Weibull(1.5, 5.0), -0.3, 60.0),
        (Weibull(1.5, 5.0), 0.3, 60.0),
        (LogNormal(1.0, 0.5), -0.3, 60.0),
        (LogNormal(1.0, 0.5), 0.3, 60.0),
        (LogLogistic(4.0, 3.0), -0.1, 500.0),
        (LogLogistic(4.0, 3.0), -0.3, 500.0),
        (LogLogistic(4.0, 3.0), 0.3, 1.0e4),
    )
    for (delay, r, x) in cases
        c_ref, s_ref, p_ref = tilted_reference(delay, pmin, pmax, r, x)
        @test c_ref < 1.0e-6 || s_ref < 1.0e-6
        @test cdf(tilted(delay, pmin, pmax, r), x) ≈ c_ref rtol = 1.0e-8
        @test ccdf(tilted(delay, pmin, pmax, r), x) ≈ s_ref rtol =
            1.0e-8
        @test pdf(tilted(delay, pmin, pmax, r), x) ≈ p_ref rtol = 1.0e-8
    end
end

@testitem "the logs beside a tilted window go on where a value underflows" setup = [
    TiltedSum,
] begin
    using Distributions
    using ForwardDiff: gradient

    makes = (
        θ -> Normal(θ[1], θ[2]), θ -> Gamma(θ[1], θ[2]),
        θ -> Exponential(θ[2]), θ -> Erlang(3, θ[2]), θ -> Chisq(θ[1]),
        θ -> Weibull(θ[1], θ[2]),
        θ -> truncated(Gamma(θ[1], θ[2]); lower = 0.1),
    )
    window = Uniform(0.0, 1.0)
    xs = [45.0, 60.0, 500.0, 1200.0, 3.0e4]
    for make in makes, r in (0.4, -1.3), f in (logpdf, logccdf)
        law(θ) = tilted(make(θ), 0.0, 1.0, θ[3])
        θ = [2.0, 1.5, r]
        values = map(x -> f(law(θ), x), xs)
        @test all(isfinite, values)
        @test issorted(values; rev = true)
        @test all(x -> all(isfinite, gradient(θ -> f(law(θ), x), θ)), xs)
        # The tilt moves the log by no more than its range over the window.
        flat = map(x -> f(convolved(make(θ), window), x), xs)
        @test all(@. abs(values - flat) <= abs(r) + 1.0e-9 * abs(flat))
    end
    low = tilted(Normal(), 0.0, 1.0, 0.4)
    below = map(x -> logcdf(low, x), [-45.0, -90.0])
    @test all(isfinite, below)
    @test issorted(below; rev = true)
    @test logpdf(tilted(Gamma(2.0, 1.5), 0.0, 1.0, 0.4), -1.0) == -Inf

    # No step where the closed form hands over, near an `x` of 60.
    d = tilted(Normal(2.0, 1.5), 0.0, 1.0, 0.4)
    slopes = diff(map(x -> logpdf(d, x), 38.0:0.5:64.0))
    @test all(<(0), diff(slopes))
    @test maximum(abs, diff(slopes, dims = 1) .+ 0.5^2 / 1.5^2) < 1.0e-3

    @test logpdf(d, xs) ≈ map(x -> logpdf(d, x), xs) rtol = 1.0e-12
end

@testitem "a delay beside a tilted window near a tilt of zero" setup = [
    TiltedReference, TiltedSum,
] begin
    using ConvolvedDistributions: AnalyticalSolver, NumericSolver

    # Near r = 0 and under NumericSolver the quadrature is used.
    pmin, pmax = 0.5, 2.5
    for delay in (Weibull(1.5, 5.0), LogNormal(1.0, 0.5), LogLogistic(4.0, 3.0))
        for x in (0.9, 2.0, 6.5, 30.0)
            for (r, method) in (
                    (1.0e-6, AnalyticalSolver()), (0.3, NumericSolver()),
                )
                c_ref, s_ref, _ = tilted_reference(delay, pmin, pmax, r, x)
                @test cdf(tilted(delay, pmin, pmax, r; method), x) ≈
                    c_ref rtol = 1.0e-6
                @test ccdf(tilted(delay, pmin, pmax, r; method), x) ≈
                    s_ref rtol = 1.0e-6
            end
        end
    end
end

@testitem "a delay beside a tilted window differentiates" setup = [
    TiltedSum,
] begin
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
        for f in (cdf, ccdf, pdf)
            g = v -> f(tilted(make(v), 0.0, 2.0, v[3]), v[4])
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

@testitem "a delay beside a tilted window is type stable" setup = [
    TiltedSum,
] begin
    using Distributions
    using ForwardDiff

    for delay in (Weibull(1.5, 5.0), LogNormal(1.0, 0.5), LogLogistic(4.0, 3.0))
        for f in (cdf, ccdf, pdf)
            @test (@inferred f(tilted(delay, 0.0, 2.0, 0.25), 3.0)) isa Float64
            r = ForwardDiff.Dual(0.25, 1.0)
            slope = @inferred f(tilted(delay, 0.0, 2.0, r), 3.0)
            @test slope isa ForwardDiff.Dual
        end
    end
    small = (
        Weibull(1.5f0, 5.0f0), LogNormal(1.0f0, 0.5f0),
        LogLogistic(2.0f0, 3.0f0), Gamma(2.0f0, 1.5f0),
    )
    for delay in small, f in (cdf, ccdf, pdf)
        @test f(tilted(delay, 0.0f0, 2.0f0, 0.2f0), 3.0f0) isa Float32
    end
end

@testitem "the tilted closed forms agree with quadrature" setup = [
    TiltedSum,
] begin
    using Distributions

    delays = (
        Normal(10.0, 10.0), Normal(2.0, 0.3), Exponential(2.0),
        Uniform(0.5, 2.5), Gamma(2.0, 1.5), Gamma(0.5, 2.0), Erlang(3, 1.2),
        Chisq(4.0), LogNormal(1.5, 0.02), LogNormal(1.0, 0.5),
    )
    sizes = (1.0e-9, 1.0e-6, 1.0e-3, 0.03, 0.3, 1.0, 5.0, 50.0)
    for delay in delays, w in (1.0, 7.0), size in sizes, r in (-size, size)
        for x in (0.4, 2.0, 7.446, 15.0)
            for f in (cdf, ccdf, pdf)
                closed = tilted(delay, 0.0, w, r)
                numeric = tilted(delay, 0.0, w, r; method = NumericSolver())
                @test f(closed, x) ≈ f(numeric, x) rtol = 1.0e-6 atol = 1.0e-12
            end
        end
    end
end

@testitem "a batch beside a tilted window is each of its points" setup = [
    TiltedSum,
] begin
    using Distributions

    xs = [-1.0, 0.4, 2.0, 7.4, 15.0, 80.0]
    quick = (Exponential(2.0), Normal(2.0, 0.7), Gamma(2.0, 1.5), Chisq(4.0))
    for delay in quick, r in (-0.3, 1.2), f in (cdf, pdf, logpdf)
        d = tilted(delay, 0.0, 2.0, r)
        @test f(d, xs) == map(x -> f(d, x), xs)
        @test f(d, Float64[]) == Float64[]
    end
    # By quadrature, near no tilt and for a law with no quick form.
    others = ((Gamma(2.0, 1.5), 1.0e-6), (LogNormal(1.0, 0.5), 0.8))
    for (delay, r) in others, f in (cdf, pdf, logpdf)
        d = tilted(delay, 0.0, 2.0, r)
        @test f(d, xs) ≈ map(x -> f(d, x), xs) rtol = 1.0e-6
    end
end

@testitem "tilted windows where a closed form cancels" setup = [
    TiltedReference, TiltedSum,
] begin
    cases = (
        (LogNormal(1.5, 0.02), 7.0, 1.0e-9, 7.446),
        (Normal(10.0, 10.0), 1.0, 1.0, 8.0),
        (Normal(5.0, 2.0), 1.0, 5.0, 3.0),
        (Normal(5.0, 0.1), 30.0, 0.0, 17.3),
        (LogNormal(1.0, 0.5), 1.0, -50.0, 2.0),
    )
    for (delay, w, r, x) in cases
        c, s, p = tilted_reference(delay, 0.0, w, r, x)
        @test cdf(tilted(delay, 0.0, w, r), x) ≈ c rtol = 1.0e-10
        @test ccdf(tilted(delay, 0.0, w, r), x) ≈ s rtol = 1.0e-10
        @test pdf(tilted(delay, 0.0, w, r), x) ≈ p rtol = 1.0e-10
    end
end

@testitem "the survival differentiates by a window end at the point" setup = [
    TiltedSum,
] begin
    using Distributions
    using ForwardDiff

    # The point is the end of the window exactly.
    for delay in (Gamma(2.1, 1.3), Exponential(1.3), Gamma(1.7, 2.0))
        closed(b) = ccdf(tilted(delay, 0.0, b, -0.5), 1.0)
        numeric(b) =
            ccdf(tilted(delay, 0.0, b, -0.5; method = NumericSolver()), 1.0)
        uniform(b) = ccdf(
            convolved(delay, Uniform(0.0, b); method = NumericSolver()), 1.0
        )
        for f in (closed, numeric, uniform)
            fd = (f(1.0 + 1.0e-6) - f(1.0 - 1.0e-6)) / 2.0e-6
            @test ForwardDiff.derivative(f, 1.0) ≈ fd rtol = 1.0e-5
        end
    end
end

@testitem "gradients where the window meets the end of a delay" begin
    using Distributions
    using ForwardDiff

    # The lower end of each delay is `s`, and the window ends there exactly.
    delays = (
        (s, θ) -> s + Gamma(θ, 1.0),
        (s, θ) -> s + 2.0 * Gamma(θ, 0.5),
        (s, θ) -> truncated(LogNormal(0.3 * θ, 0.6); lower = s),
        (s, θ) -> Uniform(s, s + 3 * θ),
        (s, θ) -> Pareto(θ, s),
    )
    h = 1.0e-6
    for delay in delays, w in (1.0, 2.0), f in (cdf, ccdf, logccdf)
        # The shift, the shape, and the start and width of the window.
        v = [0.5, 2.0, 0.5, w]
        window(v) = Uniform(v[3], v[3] + v[4])
        x = 1.0 + w
        for g in (
                v -> f(convolved(delay(v[1], v[2]), window(v)), x),
                v -> f(convolved(window(v), delay(v[1], v[2])), x),
                v -> sum(
                    f(convolved(delay(v[1], v[2]), window(v)), [x, x + 1])
                ),
            )
            fd = map(1:4) do i
                e = h .* (1:4 .== i)
                (g(v .+ e) - g(v .- e)) / 2h
            end
            @test ForwardDiff.gradient(g, v) ≈ fd rtol = 1.0e-5 atol = 1.0e-6
        end
    end
end

@testitem "gradients where the window meets the upper end of a delay" begin
    using Distributions
    using ForwardDiff

    h = 1.0e-6
    delays = (θ -> Beta(θ, 1.0), θ -> Uniform(0.5 - θ / 4, θ / 2))
    for delay in delays, f in (cdf, ccdf, logccdf)
        window(v) = Uniform(v[2], v[2] + v[3])
        g(v) = f(convolved(delay(v[1]), window(v)), 1.0)
        gs(v) = sum(f(convolved(delay(v[1]), window(v)), [0.5, 1.0, 1.2]))
        v = [2.0, 0.0, 0.5]
        for k in (g, gs)
            fd = map(1:3) do i
                e = h .* (1:3 .== i)
                (k(v .+ e) - k(v .- e)) / 2h
            end
            @test ForwardDiff.gradient(k, v) ≈ fd rtol = 1.0e-5 atol = 1.0e-5
        end
    end
end

@testitem "the rule over the window agrees with a solver of your choice" setup = [
    TiltedSum,
] begin
    using ConvolvedDistributions: ConvolvedDistributions as CD, GaussLegendre
    using Distributions

    # A user's own law, with and without a known scale.
    struct Scaled{D} <: ContinuousUnivariateDistribution
        law::D
    end
    struct Unscaled{D} <: ContinuousUnivariateDistribution
        law::D
    end
    for L in (:Scaled, :Unscaled)
        for f in (:cdf, :ccdf, :pdf, :logpdf, :quantile)
            @eval Distributions.$f(d::$L, x::Real) = $f(d.law, x)
        end
        @eval Distributions.minimum(d::$L) = minimum(d.law)
        @eval Distributions.maximum(d::$L) = maximum(d.law)
        @eval Distributions.params(d::$L) = params(d.law)
        @eval Distributions.partype(d::$L) = partype(d.law)
        @eval CD.map_params(g::G, d::$L) where {G} =
            $L(CD.map_params(g, d.law))
    end
    CD.density_scale(d::Scaled) = CD.density_scale(d.law)

    delays = (
        LogNormal(1.5, 0.8), LogNormal(1.0, 0.05), LogNormal(0.5, 2.0),
        Weibull(0.6, 3.0), Weibull(6.0, 3.0), Gamma(0.3, 2.0),
        truncated(LogNormal(1.5, 0.8); upper = 5.0),
        truncated(Weibull(2.0, 3.0); lower = 1.0),
        Scaled(Weibull(1.5, 3.0)), Unscaled(Weibull(1.5, 3.0)),
    )
    chosen = NumericSolver(GaussLegendre(n = 200))
    for delay in delays, r in (-0.9, 1.0e-7, 1.3, 30.0), w in (1.0, 7.0)
        window = ExponentiallyTilted(0.0, w, r)
        d = convolved(delay, window)
        expected = CD.Convolved((delay, window), chosen)
        for x in (0.3, 1.0, 2.4, 6.0, 12.0), f in (cdf, ccdf, pdf)
            @test f(d, x) ≈ f(expected, x) rtol = 1.0e-8 atol = 1.0e-14
        end
        @test cdf(convolved(window, delay), 2.4) == cdf(d, 2.4)
    end
end

@testitem "no jump where the number of panels changes" setup = [
    TiltedSum,
] begin
    using ConvolvedDistributions: _log_panel_edges, _panel_edges
    using Distributions
    using ForwardDiff: derivative

    for x in (0.8, 3.0), make in (s -> LogNormal(1.0, s), s -> Weibull(s, 3.0))
        f(s) = cdf(tilted(make(s), 0.0, 1.0, 0.9), x)
        panels(s) = length(
            x < 1 ? _log_panel_edges(make(s), 0.9, x) :
                _panel_edges(make(s), 0.9, x - 1, x)
        )
        sizes = range(0.05, 6.0; length = 2001)
        changes = [
            (a, b) for (a, b) in zip(sizes, sizes[2:end])
                if panels(a) != panels(b)
        ]
        @test !isempty(changes)
        for (a, b) in changes
            # Close in on the change, where each side has its own panels.
            for _ in 1:40
                mid = (a + b) / 2
                panels(mid) == panels(a) ? (a = mid) : (b = mid)
            end
            @test f(a) ≈ f(b) rtol = 1.0e-10 atol = 1.0e-14
            before, after = derivative(f, a), derivative(f, b)
            @test before ≈ after rtol = 1.0e-8 atol = 1.0e-12
        end
    end
end

@testitem "a law that does not give its parameter type" setup = [
    TiltedSum,
] begin
    using ConvolvedDistributions: ConvolvedDistributions as CD
    using Distributions
    using ForwardDiff: gradient

    struct Untyped{T <: Real} <: ContinuousUnivariateDistribution
        shape::T
        scale::T
    end
    plain(d) = Weibull(d.shape, d.scale)
    for f in (:cdf, :ccdf, :pdf, :logpdf)
        @eval Distributions.$f(d::Untyped, x::Real) = $f(plain(d), x)
    end
    Distributions.minimum(::Untyped) = 0.0
    Distributions.maximum(::Untyped) = Inf
    Distributions.params(d::Untyped) = (d.shape, d.scale)
    CD.density_scale(d::Untyped) = CD.density_scale(plain(d))

    for f in (cdf, ccdf, logpdf), x in (0.6, 4.0)
        value(law, θ) = f(tilted(law(θ[1], θ[2]), 0.0, 1.0, 0.8), x)
        slopes = gradient(θ -> value(Untyped, θ), [1.5, 3.0])
        @test slopes ≈ gradient(θ -> value(Weibull, θ), [1.5, 3.0])
    end
end
