@testitem "The default solver payload is distinguishable from an explicit 64-node rule" begin
    using ConvolvedDistributions, Distributions, Test
    using ConvolvedDistributions: GaussLegendre, is_default_payload

    default = AnalyticalSolver().solver
    explicit = GaussLegendre(; n = 64)

    @test is_default_payload(default)
    @test is_default_payload(NumericSolver().solver)
    @test !is_default_payload(explicit)
    @test !is_default_payload(GaussLegendre(; n = 8))
    @test !is_default_payload(:not_a_solver)

    # Same rule and same numerics: equal, and the explicit one still takes the
    # native numeric path.
    @test default == explicit
    @test hash(default) == hash(explicit)
    @test default != GaussLegendre(; n = 8)

    d_default = convolved(
        Gamma(2.0, 1.0), LogNormal(0.5, 0.4); method = NumericSolver()
    )
    d_explicit = convolved(
        Gamma(2.0, 1.0), LogNormal(0.5, 0.4); method = NumericSolver(explicit)
    )
    for x in (0.5, 2.0, 6.0)
        @test cdf(d_explicit, x) == cdf(d_default, x)
    end
    # A solver the caller kept as the method's own payload stays non-default.
    @test !is_default_payload(NumericSolver(explicit).solver)
    @test is_default_payload(d_default.method.solver)
end

@testitem "The default marker is part of the type, so it infers" begin
    using ConvolvedDistributions, Distributions, Test
    using ConvolvedDistributions: GaussLegendre, is_default_payload

    default = AnalyticalSolver().solver
    explicit = GaussLegendre(; n = 64)
    @test typeof(default) !== typeof(explicit)
    @test default isa GaussLegendre{64, true}
    @test explicit isa GaussLegendre{64, false}
    @test @inferred(is_default_payload(default))
    @test !@inferred(is_default_payload(explicit))
    @test !@inferred(is_default_payload(:not_a_solver))

    # A solver passed as an argument keeps its marker in its type.
    for (m, expected) in (
            (AnalyticalSolver(), true), (NumericSolver(), true),
            (AnalyticalSolver(explicit), false),
            (NumericSolver(explicit), false),
        )
        @test @inferred(is_default_payload(m.solver)) === expected
    end
    keep(m) = m.solver
    @test @inferred(keep(NumericSolver())) isa GaussLegendre{64, true}
    @test @inferred(keep(NumericSolver(explicit))) isa GaussLegendre{64, false}

    # The marker is invisible to equality and hashing.
    @test default == explicit
    @test hash(default) == hash(explicit)
    @test default != GaussLegendre(; n = 8)
end
