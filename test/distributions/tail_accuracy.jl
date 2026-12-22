@testsnippet BigFloatTail begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions.SpecialFunctions: erfc

    setprecision(BigFloat, 200)

    # Five-point Gauss-Legendre, composite, evaluated in `BigFloat`: the
    # reference survival integrals below have no `Float64` floor, underflow or
    # cancellation, unlike the quantities under test.
    const GL_NODES = (
        -0.906179845938664, -0.5384693101056831, 0.0,
        0.5384693101056831, 0.906179845938664,
    )
    const GL_WEIGHTS = (
        0.23692688505618908, 0.47862867049936647, 0.5688888888888889,
        0.47862867049936647, 0.23692688505618908,
    )

    function big_integral(f, lo, hi; panels = 400)
        lo, hi = BigFloat(lo), BigFloat(hi)
        h = (hi - lo) / panels
        acc = BigFloat(0)
        for p in 0:(panels - 1)
            m = lo + p * h + h / 2
            for i in 1:5
                acc += GL_WEIGHTS[i] * f(m + h / 2 * BigFloat(GL_NODES[i]))
            end
        end
        return acc * h / 2
    end

    # Survival functions in `BigFloat`.
    gamma2(θ) = t -> (u = t / BigFloat(θ); exp(-u) * (1 + u))
    gamma3(θ) = t -> (u = t / BigFloat(θ); exp(-u) * (1 + u + u^2 / 2))
    weibull(k, λ) =
        t -> t <= 0 ? BigFloat(1) : exp(-(t / BigFloat(λ))^BigFloat(k))
    function lognormal(μ, σ)
        return t ->
        erfc((log(t) - BigFloat(μ)) / (BigFloat(σ) * sqrt(BigFloat(2)))) / 2
    end

    # log P(A + U(0, w) > x) = log of the survival averaged over the window.
    function log_window_survival(survival, w, x)
        return Float64(log(big_integral(survival, x - w, x) / w))
    end
end

@testitem "Uniform-window logccdf stays accurate deep in the upper tail" setup = [BigFloatTail] begin
    using Test

    cases = (
        ("Gamma", Gamma(2.0, 1.5), gamma2(1.5), 2.0, (60.0, 80.0, 150.0)),
        (
            "Weibull", Weibull(1.5, 3.0), weibull(1.5, 3.0), 1.0,
            (20.0, 35.0, 40.0),
        ),
        (
            "LogNormal", LogNormal(1.0, 0.75), lognormal(1.0, 0.75), 1.0,
            (100.0, 300.0, 1000.0),
        ),
    )
    for (name, component, survival, w, xs) in cases, x in xs
        reference = log_window_survival(survival, w, x)
        analytic = convolved(component, Uniform(0.0, w))
        numeric = convolved(
            component, Uniform(0.0, w); method = NumericSolver()
        )
        @test isfinite(logccdf(analytic, x))
        @test logccdf(analytic, x) ≈ reference rtol = 1.0e-9
        @test logccdf(numeric, x) ≈ reference rtol = 1.0e-9
        @test ccdf(analytic, x) ≈ exp(reference) rtol = 1.0e-9
        # Close to one the log CDF comes from the survival.
        @test logcdf(analytic, x) ≈ log1p(-exp(reference)) rtol = 1.0e-9
        @test logcdf(numeric, x) ≈ log1p(-exp(reference)) rtol = 1.0e-9
        # `truncated` takes its normaliser from `logcdf`.
        t = truncated(analytic; lower = x)
        @test logpdf(t, x + 1) ≈
            logpdf(analytic, x + 1) - reference rtol = 1.0e-6
    end
end

@testitem "Truncation far in the tail keeps every window family finite" begin
    using Distributions

    for component in (
            Gamma(2.0, 1.0), LogNormal(0.0, 0.5), Weibull(1.5, 1.0),
            Exponential(1.0), Normal(0.0, 1.0), LogLogistic(4.0, 1.0),
            Gamma(0.5, 1.0),
        )
        d = convolved(component, Uniform(0.0, 1.0))
        for q in (1.0e-3, 1.0e-10, 1.0e-20)
            lower = cquantile(component, q) + 1.0
            t = truncated(d; lower = lower)
            x = lower + 0.5
            @test logpdf(t, x) ≈ logpdf(d, x) - logccdf(d, lower) rtol = 1.0e-6
        end
    end
end

@testitem "Numeric logccdf of a two-component sum stays accurate in the upper tail" setup = [BigFloatTail] begin
    using Test

    numeric = convolved(
        Gamma(2.0, 1.5), Gamma(3.0, 1.0); method = NumericSolver()
    )
    for x in (20.0, 40.0, 80.0, 120.0)
        density(t) = (t / BigFloat(1.5)^2) * exp(-t / BigFloat(1.5))
        reference = Float64(
            log(
                big_integral(
                    t -> density(t) * gamma3(1.0)(x - t), 0, x; panels = 800
                ) +
                    gamma2(1.5)(BigFloat(x))
            )
        )
        @test isfinite(logccdf(numeric, x))
        @test logccdf(numeric, x) ≈ reference rtol = 1.0e-9
        @test ccdf(numeric, x) ≈ exp(reference) rtol = 1.0e-9
    end
    # The body of the distribution is unchanged: survival plus CDF is one.
    for x in (1.0, 3.0, 8.0)
        @test ccdf(numeric, x) + cdf(numeric, x) ≈ 1 atol = 1.0e-10
    end
end
