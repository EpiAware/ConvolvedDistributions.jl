# Tests for the pluggable integration interface: the core default
# `GaussLegendre` solver, its numerical equivalence to an Integrals.jl
# GaussLegendre path, and the optional Integrals.jl extension routing.

@testitem "Default GaussLegendre integrate is accurate" begin
    using ConvolvedDistributions: integrate, GaussLegendre, gl_integrate

    solver = GaussLegendre(; n = 64)
    # ∫ x^2 dx over [0, 1] = 1/3
    @test integrate(solver, x -> x^2, 0.0, 1.0) ≈ 1 / 3 atol = 1.0e-13
    # ∫ exp(x) dx over [0, 2] = e^2 - 1
    @test integrate(solver, x -> exp(x), 0.0, 2.0) ≈ exp(2) - 1 atol = 1.0e-12
    # gl_integrate matches integrate through the default solver.
    @test gl_integrate(
        x -> x^2, 0.0, 1.0,
        ConvolvedDistributions._rule(solver)
    ) ≈ integrate(solver, x -> x^2, 0.0, 1.0)
    # Degenerate window returns a typed zero.
    @test integrate(solver, x -> x^2, 1.0, 1.0) == 0.0
end

@testitem "Convolution numeric path reproduces Integrals.jl GaussLegendre" begin
    using Distributions
    using Integrals: Integrals, IntegralProblem, solve

    # Convolution numeric path: compare the package's `convolved`
    # CDF against an independent Integrals.jl GaussLegendre solve of the
    # same convolution integral.
    function reference_conv_cdf(c1, c2, x; n = 192)
        lower = max(minimum(c2), x - maximum(c1))
        upper = min(maximum(c2), x - minimum(c1))
        upper <= lower && return cdf(c2, x - maximum(c1)) > 0 ? 1.0 : 0.0
        cut = x - maximum(c1)
        saturated = cut > minimum(c2) ? cdf(c2, cut) : 0.0
        integrand(t, x) = cdf(c1, x - t) * pdf(c2, t)
        prob = IntegralProblem(integrand, (lower, upper), x)
        val = saturated + solve(prob, Integrals.GaussLegendre(; n = n))[1]
        clamp(val, 0.0, 1.0)
    end

    c1 = Gamma(2.0, 1.0)
    c2 = LogNormal(0.5, 0.4)
    dc = convolved(c1, c2)
    for x in (1.0, 2.0, 3.0, 5.0)
        @test cdf(dc, x) ≈ reference_conv_cdf(c1, c2, x) atol = 1.0e-12
    end
end

@testitem "Integrals.jl extension routes QuadGKJL/HCubatureJL" begin
    using ConvolvedDistributions: integrate, GaussLegendre
    using Integrals: QuadGKJL, HCubatureJL

    default = GaussLegendre(; n = 64)
    for f in (x -> x^2, x -> exp(x), x -> sin(x) + 1)
        ref = integrate(default, f, 0.0, 1.5)
        @test integrate(QuadGKJL(), f, 0.0, 1.5) ≈ ref atol = 1.0e-10
        @test integrate(HCubatureJL(), f, 0.0, 1.5) ≈ ref atol = 1.0e-10
    end
end

@testitem "Integrals.jl solvers return a concrete type that AD can infer" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: integrate
    using Integrals: QuadGKJL, HCubatureJL

    f(u) = exp(-u^2)
    for solver in (QuadGKJL(), HCubatureJL())
        value = @inferred integrate(solver, f, 0.0, 1.5)
        @test value isa Float64
    end

    # The same holds for a convolution built on the solver, with a dual
    # parameter, so a gradient objective does not infer an abstract type.
    obj(θ) = cdf(
        convolved(
            Gamma(θ, 1.0), LogNormal(0.5, 0.4);
            method = NumericSolver(QuadGKJL())
        ), 2.0
    )
    @test @inferred(obj(2.0)) isa Float64
    @test isfinite(ForwardDiff.derivative(obj, 2.0))
end

@testitem "a solver of the caller's own gives the default's answer" begin
    using Distributions
    using ConvolvedDistributions: GaussLegendre
    using Integrals: QuadGKJL, HCubatureJL

    gamma, slow = Gamma(2.0, 1.0), Gamma(3.0, 1.0)
    spread = LogNormal(0.5, 0.4)
    points = [1.0, 2.0, 3.0, 5.0, 8.0]
    for (build, parts) in (
                (convolved, (gamma, spread)), (difference, (gamma, slow)),
                (product, (gamma, spread)), (ratio, (gamma, spread)),
            ), (method, atol) in (
                (NumericSolver(GaussLegendre(; n = 256)), 1.0e-8),
                (NumericSolver(QuadGKJL()), 1.0e-6),
                (AnalyticalSolver(HCubatureJL()), 1.0e-6),
            )
        d, default = build(parts...; method), build(parts...)
        for f in (cdf, pdf)
            values = map(x -> f(default, x), points)
            @test map(x -> f(d, x), points) ≈ values atol = atol
            build === convolved && @test f(d, points) ≈ values atol = atol
        end
        # One rule over the whole window would miss the mass here.
        @test cdf(d, 1.0e6) > 0.999
    end
end

@testitem "the default solver is marked in its type" begin
    using ConvolvedDistributions: GaussLegendre, is_default_payload
    using Distributions

    explicit = GaussLegendre(; n = 64)
    for method in (AnalyticalSolver, NumericSolver)
        @test @inferred(is_default_payload(method().solver))
        @test !@inferred(is_default_payload(method(explicit).solver))
        keep(m) = m.solver
        @test @inferred(keep(method())) isa GaussLegendre{64, true}
        @test @inferred(keep(method(explicit))) isa GaussLegendre{64, false}
    end
    @test !is_default_payload(GaussLegendre(; n = 8))
    @test !@inferred(is_default_payload(:not_a_solver))

    # It is the same rule all the same, and gives the same numbers.
    default = NumericSolver().solver
    @test default == explicit
    @test hash(default) == hash(explicit)
    @test default != GaussLegendre(; n = 8)
    parts = (Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    marked = convolved(parts...; method = NumericSolver())
    given = convolved(parts...; method = NumericSolver(explicit))
    @test is_default_payload(marked.method.solver)
    for x in (0.5, 2.0, 6.0)
        @test cdf(given, x) == cdf(marked, x)
    end
end

@testitem "GaussLegendre is empty plain data with a constant rule" begin
    using ConvolvedDistributions: GaussLegendre, integrate, _rule

    # The node count is in the type and the rule is a constant of it, so a
    # solver held in a law that an AD backend differentiates holds no data.
    for n in (4, 8, 16, 64, 192)
        solver = GaussLegendre(; n)
        @test solver isa GaussLegendre{n}
        @test solver.n == n
        @test isbitstype(typeof(solver))
        @test sizeof(solver) == 0
        @test length(_rule(solver).nodes) == n
        @test length(_rule(solver).weights) == n
        @test integrate(solver, x -> x^3, 0.0, 2.0) ≈ 4.0 atol = 1.0e-12
    end

    @test isbitstype(typeof(NumericSolver().solver))
    @test isbitstype(typeof(AnalyticalSolver().solver))
end

@testitem "gl_integrate runs in the element type of its bounds" begin
    using ConvolvedDistributions: gl_integrate, GaussLegendre, integrate
    using ConvolvedDistributions: _PANEL_GL, _rule

    for T in (Float16, Float32, Float64)
        r = @inferred gl_integrate(x -> x^2, T(0), T(1))
        @test r isa T
        @test r ≈ 1 / 3 atol = 10 * eps(T)
    end
    # A non-default rule and a solver payload follow the same path.
    r = @inferred gl_integrate(x -> exp(x), 0.0f0, 2.0f0, _PANEL_GL)
    @test r isa Float32
    @test r ≈ exp(2.0f0) - 1 rtol = 1.0f-5
    s = @inferred integrate(GaussLegendre(; n = 32), x -> x^3, 0.0f0, 1.0f0)
    @test s isa Float32
    @test s ≈ 0.25f0 atol = 1.0f-6
    # Mixed precision bounds promote and keep the wider type.
    @test gl_integrate(x -> x, 0.0f0, 1.0) isa Float64
end
