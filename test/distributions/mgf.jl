@testitem "mgf of a sum is the product of the component mgfs" begin
    using Distributions
    using ConvolvedDistributions: integrate
    using Integrals: QuadGKJL

    # Components with a closed-form mgf.
    d = convolved(Gamma(2.0, 1.0), Gamma(3.0, 1.0))
    for t in (-1.0, -0.1, 0.0, 0.3)
        @test mgf(d, t) ≈ mgf(Gamma(5.0, 1.0), t) atol = 1.0e-14
    end
    @test mgf(convolved(Normal(1.0, 1.0), Normal(0.0, 2.0)), 0.4) ≈
        mgf(Normal(1.0, sqrt(5.0)), 0.4) atol = 1.0e-14

    # A LogNormal has no mgf in Distributions.jl; the quadrature matches an
    # independent adaptive integral.
    ln = LogNormal(1.6, 0.5)
    for t in (-2.0, -0.1, -0.01)
        ref = integrate(QuadGKJL(), x -> exp(t * x) * pdf(ln, x), 0.0, Inf)
        @test mgf(convolved(Gamma(2.5, 2.0), ln), t) ≈
            mgf(Gamma(2.5, 2.0), t) * ref atol = 1.0e-10
    end
    @test mgf(convolved(ln, ln), 0.0) ≈ 1.0 atol = 1.0e-10

    # Where the integral may diverge the quadrature is refused.
    @test_throws ArgumentError mgf(convolved(Gamma(2.5, 2.0), ln), 0.1)

    # Count laws go through their pgf.
    dc = convolved(Poisson(2.0), NegativeBinomial(3.0, 0.4))
    @test mgf(dc, -0.2) ≈
        mgf(Poisson(2.0), -0.2) * mgf(NegativeBinomial(3.0, 0.4), -0.2) atol =
        1.0e-14
end

@testitem "mgf of a difference and of a compound sum" begin
    using Distributions
    using ConvolvedDistributions: integrate
    using Integrals: QuadGKJL

    dd = difference(Normal(1.0, 1.0), Normal(0.0, 2.0))
    @test mgf(dd, 0.3) ≈ mgf(Normal(1.0, sqrt(5.0)), 0.3) atol = 1.0e-14

    # Gamma - LogNormal: M_X(t) M_Y(-t) at a t both factors accept.
    ln = LogNormal(0.5, 0.4)
    dg = difference(Gamma(2.0, 1.0), ln)
    t = 0.1
    m_y = integrate(QuadGKJL(), x -> exp(-t * x) * pdf(ln, x), 0.0, Inf)
    @test mgf(dg, t) ≈ mgf(Gamma(2.0, 1.0), t) * m_y atol = 1.0e-10

    # Poisson(λ) many Exponential: exp(λ (M - 1)).
    dp = compound(Poisson(2.0), Exponential(1.0))
    @test mgf(dp, -0.5) ≈
        exp(2.0 * (mgf(Exponential(1.0), -0.5) - 1)) atol = 1.0e-14
    # Poisson(λ) many Gamma(a, θ): exp(λ (M - 1)), with M the Gamma mgf.
    dg2 = compound(Poisson(1.5), Gamma(2.0, 0.5))
    @test mgf(dg2, -0.3) ≈
        exp(1.5 * (mgf(Gamma(2.0, 0.5), -0.3) - 1)) atol = 1.0e-14
end

@testitem "mgf gradient matches finite differences" begin
    using Distributions
    using ForwardDiff

    f(μ) = mgf(convolved(Gamma(2.5, 2.0), LogNormal(μ, 0.5)), -0.1)
    h = 1.0e-5
    fd = (f(1.6 + h) - f(1.6 - h)) / (2h)
    @test ForwardDiff.derivative(f, 1.6) ≈ fd atol = 1.0e-9
end
