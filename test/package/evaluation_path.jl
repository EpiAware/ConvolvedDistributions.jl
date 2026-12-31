# Which route a law takes, asked without evaluating it, and the demand for an
# exact one when it is built.

@testitem "the route of each kind of law" begin
    using ConvolvedDistributions: evaluation_path, has_closed_form, is_exact
    using ConvolvedDistributions.TestUtils: test_analytic_skips_quadrature
    using Distributions

    unit, gamma, spread = Normal(0.0, 1.0), Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    inner, closed_inner = convolved(gamma, spread), convolved(unit, unit)
    flip = Bernoulli(0.3)
    # Each law can be asked to be exact when it is built. A closed form is, and
    # so are the sums over a count, which is not a closed form.
    for (build, parts, closed, exact) in (
            (convolved, (Normal(1.0, 2.0), Normal(-0.5, 1.5)), true, true),
            (convolved, (Exponential(2.0), Exponential(2.0)), true, true),
            (convolved, (Gamma(2.0, 1.5), Gamma(3.0, 1.5)), true, true),
            (convolved, (Gamma(2.0, 1.5), Uniform(0.0, 2.0)), true, true),
            (difference, (Normal(5.0, 1.0), unit), true, true),
            (product, (spread, LogNormal(1.0, 0.3)), true, true),
            (ratio, (unit, unit), true, true),
            (ratio, (Gamma(2.0, 1.5), Gamma(3.0, 0.5)), true, true),
            (ratio, (Chisq(4), Chisq(6)), true, true),
            (compound, (Poisson(2.0), flip), true, true),
            (compound, (Geometric(0.3), flip), true, true),
            (compound, (NegativeBinomial(3.0, 0.4), flip), true, true),
            (convolved, (Poisson(1.0), Geometric(0.3)), false, true),
            (convolved, (Poisson(1.0), unit), false, true),
            (compound, (Poisson(3.0), Poisson(2.0)), false, true),
            (compound, (Poisson(3.0), gamma), false, true),
            # Quadrature: no form for the pair, or none for its parameters.
            (convolved, (gamma, spread), false, false),
            (convolved, (gamma, Gamma(3.0, 2.0)), false, false),
            (convolved, (Exponential(2.0), Exponential(3.0)), false, false),
            (difference, (Gamma(3.0, 1.0), gamma), false, false),
            (product, (gamma, Weibull(1.5, 1.0)), false, false),
            (ratio, (gamma, spread), false, false),
            (ratio, (Normal(1.0, 2.0), unit), false, false),
            # A part that is itself a combination, with a closed form or not.
            (convolved, (inner, unit), false, false),
            (convolved, (closed_inner, unit), false, false),
            (difference, (inner, gamma), false, false),
            (product, (inner, Weibull(1.5, 1.0)), false, false),
            (ratio, (inner, gamma), false, false),
            (ratio, (closed_inner, gamma), false, false),
        )
        d = build(parts...)
        for asked in ((d,), (d, cdf), (d, pdf))
            @test evaluation_path(asked...) === (closed ? :analytic : :numeric)
            @test has_closed_form(asked...) == closed
        end
        @test is_exact(d) == exact
        # It asserts nothing where there is no closed form.
        test_analytic_skips_quadrature(d; x = 1)

        if exact
            @test typeof(build(parts...; strict = true)) == typeof(d)
        else
            @test_throws ArgumentError build(parts...; strict = true)
        end

        # Asked for the numeric route, only the sums over a count stay exact.
        numeric = build(parts...; method = NumericSolver())
        @test evaluation_path(numeric) === :numeric
        counted = any(isa.(parts, DiscreteDistribution))
        @test is_exact(numeric) == (exact && counted)
    end

    # The error names both families.
    for name in ("Gamma", "LogNormal")
        @test_throws name convolved(gamma, spread; strict = true)
    end
    @test_throws ArgumentError convolved(
        unit, unit; method = NumericSolver(), strict = true
    )
end

@testitem "a law said to be exact takes its exact route" begin
    using ConvolvedDistributions: _mixed_pdf, _pdf_route
    using Distributions

    counts = convolved(Poisson(1.0), Geometric(0.3))
    @test pdf(counts, 2) === _mixed_pdf(Val(2), counts, 2)
    beside = convolved(Poisson(1.0), Normal(0.0, 1.0))
    @test pdf(beside, 2.0) === _mixed_pdf(Val(1), beside, 2.0)
    for (term, x) in ((Poisson(2.0), 4), (Gamma(2.0, 1.0), 2.0))
        d = compound(Poisson(3.0), term)
        @test pdf(d, x) === _pdf_route(d, x)
    end
end
