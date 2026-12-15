@testitem "components built with truncated_ad_safe differentiate through Convolved" begin
    using Distributions
    using ForwardDiff
    using EpiAwareADTools: truncated_ad_safe

    # An exponential truncated from zero and a lognormal with no upper bound
    # both give `NaN` gradients through Distributions' `truncated`.
    function law(θ)
        return convolved(
            truncated_ad_safe(Exponential(θ[1]); lower = 0.0, upper = 6.0),
            truncated_ad_safe(LogNormal(θ[2], 0.4); lower = 0.5, upper = Inf)
        )
    end
    f(θ) = cdf(law(θ), 2.5)

    θ = [1.5, 0.3]
    g = ForwardDiff.gradient(f, θ)
    @test all(isfinite, g)
    for i in eachindex(θ)
        h = 1.0e-6
        up = copy(θ)
        up[i] += h
        dn = copy(θ)
        dn[i] -= h
        @test g[i] ≈ (f(up) - f(dn)) / (2h) atol = 1.0e-7
    end

    # The pdf and a numeric solve differentiate too.
    fp(θ) = pdf(law(θ), 2.5)
    @test all(isfinite, ForwardDiff.gradient(fp, θ))
    fn(θ) = cdf(
        convolved(
            truncated_ad_safe(Exponential(θ[1]); lower = 0.0, upper = 6.0),
            truncated_ad_safe(LogNormal(θ[2], 0.4); lower = 0.5, upper = Inf);
            method = NumericSolver()
        ), 2.5
    )
    @test ForwardDiff.gradient(fn, θ) ≈ g atol = 1.0e-8
end
