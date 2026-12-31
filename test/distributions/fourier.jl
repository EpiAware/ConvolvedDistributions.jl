@testitem "FourierSolver type contract and strict/evaluation_path behaviour" begin
    using ConvolvedDistributions: AbstractSolverMethod, evaluation_path,
        has_closed_form, is_exact
    using Distributions

    @test FourierSolver() isa AbstractSolverMethod
    @test FourierSolver(; n = 512) isa AbstractSolverMethod
    @test_throws ArgumentError FourierSolver(; n = 4)

    d = convolved(Gamma(2.5, 2.0), difference(Gamma(3.0, 1.5), Gamma(3.0, 1.5)))
    df = convolved(
        Gamma(2.5, 2.0), difference(Gamma(3.0, 1.5), Gamma(3.0, 1.5));
        method = FourierSolver()
    )
    @test evaluation_path(d) === :numeric
    @test evaluation_path(df) === :numeric
    @test !has_closed_form(df)
    @test !is_exact(df)
    @test_throws ArgumentError convolved(
        Gamma(2.0, 1.0), Gamma(3.0, 2.0);
        method = FourierSolver(), strict = true
    )

    # Infinite-variance families reject direct FourierSolver cleanly
    for bad in (Cauchy(), TDist(1.5), Pareto(1.5, 1.0), InverseGamma(1.5, 1.0))
        d_bad = convolved(bad, Gamma(2.0, 1.0); method = FourierSolver())
        @test_throws ArgumentError pdf(d_bad, 2.0)
        @test_throws ArgumentError cdf(d_bad, 2.0)
    end
end

@testitem "FourierSolver and AnalyticalSolver auto-routing for 3+ term trees" begin
    using Distributions
    using Integrals: QuadGKJL

    # Three normal laws have a closed form.
    gt_n = Normal(4.0, 1.2)
    ip1_n = Normal(5.0, 1.5)
    ip2_n = Normal(5.0, 1.5)
    si_n = convolved(gt_n, difference(ip2_n, ip1_n))
    ref_n = Normal(4.0, sqrt(1.2^2 + 2 * 1.5^2))
    for x in (-2.0, 0.0, 2.0, 4.0, 7.0, 10.0)
        @test pdf(si_n, x) ≈ pdf(ref_n, x) atol = 1.0e-9
        @test cdf(si_n, x) ≈ cdf(ref_n, x) atol = 1.0e-9
        @test ccdf(si_n, x) ≈ ccdf(ref_n, x) atol = 1.0e-9
        @test logpdf(si_n, x) ≈ logpdf(ref_n, x) atol = 1.0e-7
        @test logcdf(si_n, x) ≈ logcdf(ref_n, x) atol = 1.0e-7
        @test logccdf(si_n, x) ≈ logccdf(ref_n, x) atol = 1.0e-7
    end

    # A serial interval: a generation time and the gap of two incubation
    # periods.
    gt = Gamma(2.5, 2.0)
    ip = Gamma(3.0, 1.5)
    si_auto = convolved(gt, difference(ip, ip))
    si_fourier = convolved(
        gt, difference(ip, ip); method = FourierSolver(; n = 2048)
    )
    si_quad = convolved(
        gt, difference(ip, ip);
        method = NumericSolver(ConvolvedDistributions.GaussLegendre(; n = 96))
    )
    for x in (-6.0, -2.0, 0.0, 3.0, 6.0, 12.0, 18.0)
        @test pdf(si_auto, x) ≈ pdf(si_fourier, x) atol = 1.0e-12
        @test pdf(si_auto, x) ≈ pdf(si_quad, x) atol = 1.0e-7
        @test cdf(si_auto, x) ≈ cdf(si_quad, x) atol = 1.0e-7
    end

    si_diff = difference(convolved(gt, ip), ip)
    for x in (-4.0, 1.0, 5.0, 10.0)
        @test pdf(si_diff, x) ≈ pdf(si_auto, x) atol = 1.0e-9
        @test cdf(si_diff, x) ≈ cdf(si_auto, x) atol = 1.0e-9
    end

    # A pair with a closed form is one law before the parts are counted.
    collapsed = convolved(Normal(1.0, 1.0), Normal(2.0, 1.5), Gamma(2.0, 1.0))
    collapsed_ref = convolved(Normal(3.0, hypot(1.0, 1.5)), Gamma(2.0, 1.0))
    @test pdf(collapsed, 5.0) ≈ pdf(collapsed_ref, 5.0) atol = 1.0e-12

    # A `LogNormal` has no characteristic function of its own.
    d_ln = convolved(
        LogNormal(1.2, 0.4), difference(Gamma(2.5, 1.5), Gamma(2.5, 1.5))
    )
    d_ln_num = convolved(
        LogNormal(1.2, 0.4), difference(Gamma(2.5, 1.5), Gamma(2.5, 1.5));
        method = NumericSolver(QuadGKJL())
    )
    for x in (-2.0, 1.0, 3.5, 7.0, 12.0)
        @test pdf(d_ln, x) ≈ pdf(d_ln_num, x) atol = 1.0e-5
        @test cdf(d_ln, x) ≈ cdf(d_ln_num, x) atol = 1.0e-5
    end

    d_exp3 = convolved(Exponential(1.0), Exponential(2.0), Exponential(3.0))
    d_exp3_num = convolved(
        Exponential(1.0), Exponential(2.0), Exponential(3.0);
        method = NumericSolver(QuadGKJL())
    )
    for x in (1.0, 3.0, 6.0, 10.0)
        @test pdf(d_exp3, x) ≈ pdf(d_exp3_num, x) atol = 1.0e-4
        @test cdf(d_exp3, x) ≈ cdf(d_exp3_num, x) atol = 1.0e-4
    end
end

@testitem "FourierSolver batched evaluation, Float32, and quantile" begin
    using Distributions

    d = convolved(Gamma(2.5, 2.0), difference(Gamma(3.0, 1.5), Gamma(3.0, 1.5)))
    xs = [-3.0, 0.0, 2.5, 5.0, 9.0, 15.0]
    @test pdf(d, xs) ≈ [pdf(d, x) for x in xs] atol = 1.0e-12
    @test cdf(d, xs) ≈ [cdf(d, x) for x in xs] atol = 1.0e-12
    @test logpdf(d, xs) ≈ [logpdf(d, x) for x in xs] atol = 1.0e-12

    df = convolved(
        Gamma(2.5, 2.0), difference(Gamma(3.0, 1.5), Gamma(3.0, 1.5));
        method = FourierSolver()
    )
    for p in (0.1, 0.5, 0.9)
        q = quantile(df, p)
        @test cdf(df, q) ≈ p atol = 1.0e-5
    end
    @test quantile(d, 0.5) ≈ quantile(df, 0.5) atol = 1.0e-4

    d32 = convolved(
        Gamma(2.5f0, 2.0f0),
        difference(Gamma(3.0f0, 1.5f0), Gamma(3.0f0, 1.5f0)),
    )
    @test pdf(d32, 3.0f0) isa Float32
    @test cdf(d32, 3.0f0) isa Float32
    @test pdf(d32, 3.0f0) ≈ Float32(pdf(d, 3.0)) rtol = 1.0f-3
    @test cdf(d32, 3.0f0) ≈ Float32(cdf(d, 3.0)) atol = 1.0f-3

    # Non-Distribution duck-typed continuous leaf works cleanly with
    # FourierSolver
    struct DuckFourierUniform{T <: Real}
        a::T
        b::T
    end
    Distributions.pdf(d::DuckFourierUniform, x::Real) =
        d.a <= x <= d.b ? inv(d.b - d.a) : zero(float(x))
    Distributions.cdf(d::DuckFourierUniform, x::Real) =
        clamp((x - d.a) / (d.b - d.a), zero(float(x)), one(float(x)))
    function Distributions.quantile(d::DuckFourierUniform, p::Real)
        return d.a + p * (d.b - d.a)
    end
    Distributions.params(d::DuckFourierUniform) = (d.a, d.b)
    Distributions.minimum(d::DuckFourierUniform) = d.a
    Distributions.maximum(d::DuckFourierUniform) = d.b

    d_duck = convolved(
        DuckFourierUniform(0.0, 1.0), Normal(0.0, 1.0), Exponential(1.0)
    )
    parts = (Uniform(0.0, 1.0), Normal(0.0, 1.0), Exponential(1.0))
    d_ref = convolved(parts...)
    d_uniform = convolved(parts...; method = FourierSolver())
    for d in (d_duck, d_uniform), x in (-1.0, 0.5, 1.5, 3.0)
        @test pdf(d, x) ≈ pdf(d_ref, x) atol = 1.0e-4
        @test cdf(d, x) ≈ cdf(d_ref, x) atol = 1.0e-4
    end

    # Post-collapse 2-leaf tree must NOT auto-route to FourierSolver
    d_post2 = difference(
        convolved(Gamma(2.0, 1.0), Gamma(3.0, 1.0)), LogNormal(1.0, 0.5)
    )
    @test !ConvolvedDistributions._should_auto_fourier(
        d_post2, AnalyticalSolver()
    )

    # Infinite-variance Levy, BetaPrime(beta <= 2), and FDist(nu2 <= 4) reject
    # FourierSolver
    for bad in (Levy(0.0, 1.0), BetaPrime(2.0, 2.0), FDist(2.0, 4.0))
        d_bad = convolved(
            bad, Normal(0.0, 1.0), Exponential(1.0); method = FourierSolver()
        )
        @test_throws ArgumentError pdf(d_bad, 2.0)
        @test_throws ArgumentError cdf(d_bad, 2.0)
    end
end

@testitem "Default solver on a nested convolution matches the numeric route" begin
    using Distributions
    using ForwardDiff

    inner(θ) = convolved(Gamma(2.0, 1.0), LogNormal(θ, 0.4))
    mk(θ, m) = convolved(Uniform(0.0, 1.0), inner(θ); method = m)
    ref_value = 0.2180166577159912
    ref_gradient = -0.3907320607

    f(m) = θ -> cdf(mk(θ, m), 3.0)
    @test f(AnalyticalSolver())(0.5) ≈ ref_value atol = 1.0e-9
    @test f(NumericSolver())(0.5) ≈ ref_value atol = 1.0e-9
    @test ForwardDiff.derivative(f(AnalyticalSolver()), 0.5) ≈
        ref_gradient atol = 1.0e-8
    @test ForwardDiff.derivative(f(NumericSolver()), 0.5) ≈ ref_gradient atol =
        1.0e-8
end

@testitem "Leaf characteristic function grid matches direct quadrature at large n" begin
    using ConvolvedDistributions: _leaf_cf_grid, _fourier_leaf_bounds,
        _rule, GaussLegendre, gl_integrate
    using Distributions

    rule = _rule(GaussLegendre(; n = 64))
    # Direct sum of the characteristic function at one frequency.
    function direct(leaf, edges, w)
        re = sum(1:(length(edges) - 1)) do i
            gl_integrate(
                t -> pdf(leaf, t) * cos(w * t), edges[i], edges[i + 1], rule
            )
        end
        im = sum(1:(length(edges) - 1)) do i
            gl_integrate(
                t -> pdf(leaf, t) * sin(w * t), edges[i], edges[i + 1], rule
            )
        end
        return re, im
    end

    # Equally spaced frequencies, as the Fourier route builds them, for narrow
    # leaves, a wider one with longer support, and heavy-tailed leaves whose
    # outer panel spans a long range. The reference grid is too coarse for the
    # highest frequencies of the longest support, so that leaf stops at 512.
    cases = (
        (LogNormal(0.5, 0.4), (64, 512, 2048)),
        (Weibull(1.5, 5.0), (64, 512, 2048)),
        (Gamma(1.5, 3.0), (64, 512, 2048)),
        (LogNormal(0.8, 0.6), (64, 512, 2048)),
        (LogNormal(1.0, 0.9), (64, 512)),
    )
    for (leaf, ns) in cases
        lo, hi = _fourier_leaf_bounds(leaf)
        edges = range(lo, hi; length = 4001)
        for n in ns
            ws = [k * pi / 40 for k in 1:(n - 1)]
            re, im = _leaf_cf_grid(leaf, ws)
            for k in (1, n ÷ 2, n - 1)
                re_ref, im_ref = direct(leaf, edges, ws[k])
                @test re[k] ≈ re_ref atol = 1.0e-8
                @test im[k] ≈ im_ref atol = 1.0e-8
            end
        end
    end
end

@testitem "safe_partype reads the components of every combination" begin
    using Distributions, ForwardDiff
    using EpiAwareADTools: safe_partype

    a = Normal(1.0f0, 2.0f0)
    b = Gamma(2.0f0, 1.0f0)
    D = ForwardDiff.Dual{Nothing, Float64, 1}
    dual = Gamma(ForwardDiff.Dual(2.0, 1.0), 1.0)

    @test safe_partype(convolved(a, b)) === Float32
    @test safe_partype(difference(a, b)) === Float32
    @test safe_partype(product(Gamma(2.0f0, 1.0f0), Gamma(3.0f0, 1.0f0))) ===
        Float32
    @test safe_partype(ratio(Gamma(2.0f0, 1.0f0), Gamma(3.0f0, 1.0f0))) ===
        Float32
    @test safe_partype(compound(Poisson(2.0), b)) === Float64

    # A nested combination carries the dual of its inner component.
    @test safe_partype(convolved(a, dual)) <: ForwardDiff.Dual
    @test safe_partype(difference(convolved(a, dual), b)) <: ForwardDiff.Dual
    @test safe_partype(convolved(a, difference(a, dual), b)) <: D
end

@testitem "A vector of points shares one set of Fourier coefficients" begin
    using Distributions

    # A `LogNormal` that counts the calls to its density.
    struct Counted <: ContinuousUnivariateDistribution
        law::LogNormal{Float64}
        calls::Base.RefValue{Int}
    end
    for f in (:minimum, :maximum, :mean, :var, :std)
        @eval Distributions.$f(d::Counted) = $f(d.law)
    end
    for f in (:cdf, :logpdf, :quantile)
        @eval Distributions.$f(d::Counted, x::Real) = $f(d.law, x)
    end
    function Distributions.pdf(d::Counted, x::Real)
        d.calls[] += 1
        return pdf(d.law, x)
    end

    law = Counted(LogNormal(0.5, 0.4), Ref(0))
    xs = [-1.0, 1.0, 3.0, 5.0, 9.0, Inf]
    method = FourierSolver()
    for d in (
                convolved(law, Gamma(2.0, 1.0); method),
                difference(law, Gamma(2.0, 1.0); method),
            ),
            f in (pdf, logpdf, cdf, logcdf, ccdf, logccdf)
        by_point = map(x -> f(d, x), xs)
        law.calls[] = 0
        f(d, 3.0)
        for_one = law.calls[]
        @test for_one > 0
        @test f(d, xs) == by_point
        @test law.calls[] == 2 * for_one
    end
end
