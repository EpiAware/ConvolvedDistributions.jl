@testitem "Ratio Normal/Normal with non-zero means stays numeric" begin
    using Distributions

    d = ratio(Normal(1.0, 2.0), Normal(0.0, 0.5))
    @test ConvolvedDistributions._maybe_analytic(d) === nothing
end

@testitem "Ratio rejects a denominator with mass at zero" begin
    using Distributions

    @test_throws ArgumentError ratio(Normal(0.0, 1.0), Poisson(2.0))
    @test_throws ArgumentError ratio(Normal(0.0, 1.0), Dirac(0.0))
    @test_throws ArgumentError ratio(
        Normal(0.0, 1.0), DiscreteUniform(-1, 1)
    )
    err = try
        ratio(Normal(0.0, 1.0), Poisson(2.0))
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("Poisson", err.msg)
end

@testitem "Ratio moments error without a closed form" begin
    using Distributions

    err = try
        mean(ratio(Gamma(3.0, 1.0), LogNormal(0.0, 1.0)))
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("Gamma", err.msg)
    @test occursin("LogNormal", err.msg)

    ref = 3.0 * BetaPrime(2.0, 3.0)
    dexact = ratio(Gamma(2.0, 1.5), Gamma(3.0, 0.5))
    @test mean(dexact) ≈ mean(ref)
    @test var(dexact) ≈ var(ref)
    @test std(dexact) ≈ std(ref)

    dcauchy = ratio(Normal(0.0, 1.0), Normal(0.0, 1.0))
    @test isnan(mean(dcauchy))
end

@testitem "Ratio nested in another combination" begin
    using Distributions

    # A well-behaved (non-negative numerator, non-negative denominator)
    # Ratio as the trailing (integration) component of an outer
    # Convolved evaluates fine: its own `_window_quantile` never falls
    # into the throwing branch. This includes a denominator whose
    # infimum is exactly zero (`Gamma`) -- `_check_denominator` already
    # forbids mass sitting at zero, so the composite quantile bound is
    # finite even though the denominator's support touches zero, and it
    # covers the package's own registered analytic pairs.
    ok = convolved(Normal(0.0, 1.0), ratio(Gamma(2.0, 1.0), Gamma(3.0, 1.0)))
    @test isfinite(cdf(ok, 2.0))

    # A bounded-away-from-zero denominator also nests, as a narrower
    # instance of the same non-negative regime.
    ok2 = convolved(
        Normal(0.0, 1.0), ratio(Gamma(2.0, 1.0), Uniform(1.0, 2.0))
    )
    @test isfinite(cdf(ok2, 2.0))

    # The workhorse numeric (non-analytic) pair nests too: the guard is
    # about sign, not about whether an analytic pair applies.
    ok3 = convolved(
        Normal(0.0, 1.0), ratio(Gamma(2.0, 1.0), LogNormal(0.0, 1.0))
    )
    @test isfinite(cdf(ok3, 2.0))

    # `_window_quantile(::Ratio, p)` is only reached when the Ratio is
    # the outer combination's trailing (integration) component: that is
    # the component whose infinite window ends get clamped via
    # `_window_quantile`. A
    # sign-crossing Ratio in that position has no cheap effective-support
    # bound and throws, naming its components.
    bad = convolved(
        Normal(0.0, 1.0), ratio(Normal(0.0, 1.0), Normal(0.0, 1.0))
    )
    err = try
        cdf(bad, 2.0)
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("Normal", err.msg)

    # A denominator reaching below zero throws even with a non-negative
    # numerator: `Y` must be confined to `[0, Inf)`, not just avoid an
    # atom at zero.
    bad2 = convolved(
        Normal(0.0, 1.0), ratio(Gamma(2.0, 1.0), Uniform(-1.0, 2.0))
    )
    err2 = try
        cdf(bad2, 2.0)
    catch e
        e
    end
    @test err2 isa ArgumentError
    @test occursin("Uniform", err2.msg)
end

@testitem "ratio's denominator atom check applies to duck-typed leaves" begin
    using Distributions, Random, Test

    # A discrete duck leaf with mass at zero is rejected as a
    # denominator, exactly as a real discrete distribution would be.
    struct DuckPoisson end
    Distributions.logpdf(::DuckPoisson, x::Real) = logpdf(Poisson(3.0), x)
    Distributions.pdf(::DuckPoisson, x::Real) = pdf(Poisson(3.0), x)
    Distributions.minimum(::DuckPoisson) = 0
    Distributions.maximum(::DuckPoisson) = Inf
    Distributions.insupport(::DuckPoisson, x::Real) = x >= 0
    Base.eltype(::Type{DuckPoisson}) = Int

    @test_throws ArgumentError ratio(Gamma(2.0, 1.0), DuckPoisson())

    # A discrete duck WITHOUT `insupport` still cannot be a denominator:
    # the ratio would run quadrature over its point masses, so the atoms
    # guard refuses it rather than the atom-at-zero check.
    struct NoInsupportDuckPoisson end
    Distributions.logpdf(::NoInsupportDuckPoisson, x::Real) =
        logpdf(Poisson(3.0), x)
    Distributions.pdf(::NoInsupportDuckPoisson, x::Real) =
        pdf(Poisson(3.0), x)
    Distributions.minimum(::NoInsupportDuckPoisson) = 0
    Distributions.maximum(::NoInsupportDuckPoisson) = Inf
    Base.eltype(::Type{NoInsupportDuckPoisson}) = Int

    @test_throws ArgumentError ratio(Gamma(2.0, 1.0), NoInsupportDuckPoisson())

    # A continuous duck reaching zero is NOT an atom (`pdf(0) > 0`
    # alone carries no mass), so construction is fine.
    struct DuckUniform
        a::Float64
        b::Float64
    end
    Distributions.logpdf(d::DuckUniform, x::Real) =
        d.a <= x <= d.b ? -log(d.b - d.a) : -Inf
    Distributions.pdf(d::DuckUniform, x::Real) =
        d.a <= x <= d.b ? 1 / (d.b - d.a) : 0.0
    Distributions.cdf(d::DuckUniform, x::Real) =
        clamp((x - d.a) / (d.b - d.a), 0.0, 1.0)
    Distributions.ccdf(d::DuckUniform, x::Real) = 1 - cdf(d, x)
    Distributions.logcdf(d::DuckUniform, x::Real) = log(cdf(d, x))
    Distributions.logccdf(d::DuckUniform, x::Real) = log(ccdf(d, x))
    Distributions.quantile(d::DuckUniform, p::Real) = d.a + p * (d.b - d.a)
    Distributions.params(d::DuckUniform) = (d.a, d.b)
    Distributions.minimum(d::DuckUniform) = d.a
    Distributions.maximum(d::DuckUniform) = d.b
    Distributions.mean(d::DuckUniform) = (d.a + d.b) / 2
    Distributions.var(d::DuckUniform) = (d.b - d.a)^2 / 12
    Base.rand(rng::AbstractRNG, d::DuckUniform) = d.a + rand(rng) * (d.b - d.a)
    Base.eltype(::Type{DuckUniform}) = Float64

    d = ratio(DuckUniform(1.0, 2.0), DuckUniform(0.0, 1.0))
    @test d isa ConvolvedDistributions.Ratio
    # An interior point (the lower support bound evaluates to 0 by the
    # conventional `z <= minimum(d)` edge check).
    @test pdf(d, 2.0) > 0
end
