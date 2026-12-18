@testitem "Convolved construction allocates nothing and does no closed-form lookup" begin
    using ConvolvedDistributions, Distributions, Test

    build_gamma_uniform() = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    build_numeric() = convolved(
        Gamma(2.0, 1.5), Exponential(1.0); method = NumericSolver()
    )
    build_gamma_uniform()
    build_numeric()
    # Construction is a field copy: no `Dict`, no lock, no heap.
    @test (@allocated build_gamma_uniform()) == 0
    @test (@allocated build_numeric()) == 0

    # The route report is still answered, from the component types.
    d = build_gamma_uniform()
    @test ConvolvedDistributions.evaluation_path(d) === :analytic
    @test ConvolvedDistributions.has_closed_form(d)
    @test ConvolvedDistributions.is_exact(d)
    @test ConvolvedDistributions.evaluation_path(build_numeric()) === :numeric
    @test !ConvolvedDistributions.has_closed_form(build_numeric())
    @test !hasfield(typeof(d), :_closed_form)
end

@testitem "Gamma partial expectation reuses a CDF value and stays identical" begin
    using ConvolvedDistributions, Distributions, Test
    using ConvolvedDistributions: partial_expectation, cdf_ad_safe
    using ConvolvedDistributions.SpecialFunctions: loggamma

    # The pre-change formula, one `cdf_ad_safe` call inside the closure.
    function reference(component, t)
        k, θ = shape(component), scale(component)
        y = t / θ
        rem = exp(k * log(y) - y - loggamma(k + 1))
        return k * θ * (cdf_ad_safe(component, t) - rem)
    end

    for g in (Gamma(2.0, 1.5), Gamma(0.7, 3.0), Gamma(15.0, 0.4)),
            t in (0.3, 1.0, 4.0, 25.0)
        pe = partial_expectation(g)
        @test pe(t) == reference(g, t)
        @test pe(t, cdf_ad_safe(g, t)) == reference(g, t)
    end
    # Erlang and Chisq go through the same Gamma form.
    @test partial_expectation(Erlang(3, 1.2))(2.0) ==
        partial_expectation(Gamma(3.0, 1.2))(2.0)
    @test partial_expectation(Chisq(4.0))(2.0) ==
        partial_expectation(Gamma(2.0, 2.0))(2.0)

    # The window CDF itself allocates nothing.
    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    allocated(d, x) = @allocated cdf(d, x)
    cdf(d, 1.5)
    @test allocated(d, 1.5) == 0
end
