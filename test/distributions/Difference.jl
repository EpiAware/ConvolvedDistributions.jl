@testitem "Difference of Convolved cdf ForwardDiff gradient" begin
    using Distributions, ForwardDiff

    # Gradient of the cdf w.r.t. the minuend's Gamma parameters through
    # the previously-throwing nested-Convolved window path (issue #45),
    # checked against central finite differences.
    f = θ -> cdf(
        difference(
            convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)),
            convolved(Gamma(1.5, 1.0), Gamma(1.0, 2.0))
        ),
        0.0
    )
    θ = [2.0, 1.0]
    g = ForwardDiff.gradient(f, θ)
    @test all(isfinite, g)

    h = 1.0e-6
    for i in eachindex(θ)
        θp = copy(θ)
        θm = copy(θ)
        θp[i] += h
        θm[i] -= h
        fd = (f(θp) - f(θm)) / (2h)
        @test g[i] ≈ fd atol = 1.0e-6
    end
end

# The AD-safety of Difference (gradients flowing through both the minuend X and
# the subtrahend Y parameters, on the numeric cross-correlation path) is covered
# by the multi-backend AD suite in `test/ADFixtures`, which has the AD backends
# as dependencies; the main test env does not.
