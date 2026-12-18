@testitem "Numeric quadrature splits at the kinks of a sum of uniform windows" begin
    using Distributions
    using ForwardDiff

    # The remaining components `Uniform + Uniform` have a triangular density
    # with its apex strictly inside the integration window, so a panel rule
    # that does not split there converges only algebraically.
    u = Uniform(0.0, 1.0)
    g = Gamma(2.0, 1.0)
    numeric(c) = convolved(c...; method = NumericSolver())

    kinked = numeric((u, u, g))
    # The same sum with the Gamma integrated last has a smooth integrand, so
    # it is an independent reference.
    smooth = numeric((g, u, u))

    for x in (0.4, 1.5, 3.0, 4.5)
        @test cdf(kinked, x) ≈ cdf(smooth, x) atol = 1.0e-12
        @test pdf(kinked, x) ≈ pdf(smooth, x) atol = 1.0e-12
    end
    @test cdf(kinked, 3.0) ≈ 0.583112657473174 atol = 1.0e-12

    # Batched evaluation agrees with the scalar path.
    xs = [0.4, 1.5, 3.0, 4.5]
    @test cdf(kinked, xs) ≈ cdf.(Ref(kinked), xs) atol = 1.0e-14
    @test pdf(kinked, xs) ≈ pdf.(Ref(kinked), xs) atol = 1.0e-14

    # An exponential edge makes the same kind of kink.
    e = Exponential(1.0)
    ln = LogNormal(0.5, 0.4)
    @test cdf(numeric((u, e, ln)), 3.0) ≈
        cdf(numeric((ln, u, e)), 3.0) atol = 1.0e-11

    # The gradient agrees with finite differences of the same function.
    f(θ) = cdf(numeric((u, u, Gamma(θ, 1.0))), 3.0)
    h = 1.0e-5
    @test ForwardDiff.derivative(f, 2.0) ≈
        (f(2.0 + h) - f(2.0 - h)) / (2h) atol = 1.0e-9
end
