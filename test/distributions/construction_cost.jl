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

@testitem "the CDF of a window allocates nothing" begin
    using ConvolvedDistributions, Distributions

    d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
    allocated(d, x) = @allocated cdf(d, x)
    cdf(d, 1.5)
    @test allocated(d, 1.5) == 0
end
