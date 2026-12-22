# The panel edges of the quadrature are constants. Were one to carry a
# derivative, most of it would cancel between neighbouring panels, so a gradient
# would still pass at the tolerance of the scenarios. Forward modes run the same
# arithmetic, so they agree far more closely when it does not.
@testitem "Quadrature edges carry no derivative (Enzyme forward)" tags = [
    :ad, :enzyme, :enzyme_forward,
] begin
    using ConvolvedDistributions, Distributions
    using ADTypes: AutoEnzyme, AutoForwardDiff
    import DifferentiationInterface as DI
    import Enzyme, ForwardDiff
    using Integrals: QuadGKJL

    n = NumericSolver()
    q = NumericSolver(QuadGKJL())
    g(θ) = Gamma(θ[1], θ[2])
    routes = (
        θ -> cdf(convolved(g(θ), LogNormal(0.5, 0.4); method = n), 3.0),
        θ -> pdf(convolved(g(θ), LogNormal(0.5, 0.4); method = q), 3.0),
        θ -> cdf(convolved(g(θ), Normal(θ[1], 1.0); method = n), 3.0),
        θ -> ccdf(difference(g(θ), Normal(θ[2], 1.0); method = n), 3.0),
        θ -> pdf(product(g(θ), Gamma(0.4, θ[2]); method = n), 3.0),
        θ -> mgf(convolved(LogNormal(θ[1], θ[2]), Gamma(2.0, 1.0)), -0.7),
    )
    for f in routes
        θ = [2.0, 1.0]
        reference = DI.gradient(f, AutoForwardDiff(), θ)
        gradient = DI.gradient(f, AutoEnzyme(; mode = Enzyme.Forward), θ)
        @test gradient ≈ reference rtol = 1.0e-13
    end
end
