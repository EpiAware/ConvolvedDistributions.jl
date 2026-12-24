# The probability a law puts on an interval, and its log.

@testitem "the mass of an interval counts its upper end only" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions

    counts = (
        Poisson(3.0), convolved(Poisson(3.0), Geometric(0.4)),
        difference(Poisson(3.0), Poisson(2.0)),
        compound(Poisson(3.0), Poisson(2.0)),
        DiscreteNonParametric([1, 2, 5], [0.5, 0.3, 0.2]),
    )
    ends = (
        (-1, 0), (0, 1), (2, 7), (-Inf, 3), (4, Inf), (-Inf, Inf), (2.5, 4.5),
        (3, 3), (5, 2),
    )
    for d in counts, (from, to) in ends
        expected = sum(k -> from < k <= to ? pdf(d, k) : 0.0, -60:200)
        @test mass(d, from, to) ≈ expected atol = 1.0e-9
        @test logmass(d, from, to) ≈ log(mass(d, from, to)) rtol = 1.0e-9
    end

    delay = Gamma(2.0, 1.5)
    held = censored(delay, 1.0, 8.0)
    @test mass(held, 1.0, 2.0) ≈ cdf(delay, 2.0) - cdf(delay, 1.0)
    @test mass(held, 0.5, 1.0) ≈ cdf(delay, 1.0)
    @test mass(held, 7.0, 8.0) ≈ ccdf(delay, 7.0)

    total = compound(Poisson(3.0), delay)
    @test mass(total, -1.0, 0.0) ≈ pdf(total, 0.0)
    @test mass(total, 0.0, Inf) ≈ 1 - pdf(total, 0.0)
end

@testitem "the mass of an interval works for a law of one's own" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions
    using ForwardDiff: derivative

    # It gives no `partype`.
    struct Waiting{T <: Real} <: ContinuousUnivariateDistribution
        rate::T
    end
    function Distributions.cdf(d::Waiting, x::Real)
        p = -expm1(-d.rate * x)
        return x <= 0 ? zero(p) : p
    end
    Distributions.minimum(::Waiting) = 0.0
    Distributions.maximum(::Waiting) = Inf
    Distributions.params(d::Waiting) = (d.rate,)

    @test mass(Waiting(2.0), 1.0, 2.0) ≈ exp(-2) - exp(-4)
    @test logmass(Waiting(2.0), 1.0, 2.0) ≈ log(exp(-2) - exp(-4))
    @test logmass(Waiting(2.0), -3.0, -1.0) == -Inf
    slope = 2 * exp(-4) - exp(-2)
    @test derivative(r -> mass(Waiting(r), 1.0, 2.0), 2.0) ≈ slope
    @test derivative(r -> logmass(Waiting(r), 1.0, 2.0), 2.0) ≈
        slope / (exp(-2) - exp(-4))

    # One that is no `Distribution`.
    struct Wrapped
        law::Gamma{Float64}
    end
    for f in (:cdf, :ccdf)
        @eval Distributions.$f(d::Wrapped, x::Real) = $f(d.law, x)
    end
    Base.minimum(::Wrapped) = 0.0
    Base.maximum(::Wrapped) = Inf
    law = Gamma(2.0, 1.5)
    @test mass(Wrapped(law), 0.0, 2.0) ≈ mass(law, 0.0, 2.0)
    @test logmass(Wrapped(law), 1.0, 2.0) ≈ logmass(law, 1.0, 2.0)
end

@testitem "the mass of a delay seen through a window" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions, ForwardDiff

    window = Uniform(0.0, 1.0)
    makes = (
        p -> Gamma(p...), p -> LogNormal(p...),
        p -> truncated(Gamma(p...), 0.5, 40.0),
        p -> censored(LogNormal(p...), 0.5, 1.0e4),
        p -> Weibull(p...),
    )
    p = [2.0, 0.5]
    for make in makes
        d = convolved(make(p), window)
        @test isnan(mass(d, NaN, 2.0)) && isnan(logmass(d, 2.0, NaN))
        @test mass(d, 3.0, 3.0) == mass(d, -3.0, -1.0) == 0.0
        for x in (-Inf, 3.0, Inf)
            @test mass(d, x, x) == 0.0
            @test logmass(d, x, x) == -Inf
        end
        for (from, to) in ((-1.0, 0.8), (1.0, 2.0), (2.0, 9.0), (3.0, Inf))
            F(p) = logmass(convolved(make(p), window), from, to)
            @test mass(d, from, to) ≈ cdf(d, to) - cdf(d, from) atol = 1.0e-12
            @test F(p) ≈ log(mass(d, from, to)) rtol = 1.0e-12
            @test mass(convolved(window, make(p)), from, to) ==
                mass(d, from, to)
            differences = map(1:2) do i
                e = 1.0e-5 .* (1:2 .== i)
                (F(p .+ e) - F(p .- e)) / 2.0e-5
            end
            @test ForwardDiff.gradient(F, p) ≈ differences rtol = 1.0e-4
        end
    end

    # The mass underflows long before its log does.
    for make in (p -> Gamma(p...), p -> LogNormal(p[1], p[2] / 10))
        F(p) = logmass(convolved(make(p), window), 2000.0, 2001.0)
        @test mass(convolved(make(p), window), 2000.0, 2001.0) == 0.0
        @test -1.0e5 < F(p) < -1000.0
        slopes = ForwardDiff.gradient(F, p)
        @test all(isfinite, slopes) && all(>(0), slopes)
    end

    # The log has no step where the mass starts to underflow.
    d = convolved(Gamma(2.0, 20.0), window)
    logs = [logmass(d, x, x + 1.0) for x in 7000.0:7300.0]
    @test all(<(0.03), abs.(diff(logs) .+ 0.05))
    @test any(<(-360), logs)

    # Far out, against 300 bit values.
    d = convolved(LogNormal(1.5, 0.5), window)
    for (day, value) in (
            (100.0, -24.113545878125812), (200.0, -34.377966662384594),
            (2000.0, -82.26870156332636),
        )
        @test logmass(d, day, day + 1) ≈ value atol = 1.0e-10
    end

    # The tails of a narrow delay underflow between its forms, on either side.
    for (shape, x) in ((1.0e4, 15.0), (1.0e4, 7.5), (1.0e5, 12.0), (1.0e5, 9.0))
        F(p) = logccdf(convolved(Gamma(p...), window), x)
        G(p) = logcdf(convolved(Gamma(p...), window), x)
        M(p) = logmass(convolved(Gamma(p...), window), x - 1, x)
        p = [shape, 10 / shape]
        for f in (F, G, M)
            @test isfinite(f(p))
            @test all(isfinite, ForwardDiff.gradient(f, p))
        end
    end
    narrow = convolved(Gamma(1.0e4, 1.0e-3), window)
    @test logccdf(narrow, 15.0) ≈ -645.5428216901947
    @test logmass(narrow, 14.0, 15.0) ≈ -386.12290008733686
end

@testitem "the mass up to the end of a law that may never happen" begin
    using ConvolvedDistributions: ConvolvedDistributions, mass, logmass
    using Distributions

    # It happens by time 3 with a chance of 0.7.
    struct Ending <: ContinuousUnivariateDistribution end
    Distributions.minimum(::Ending) = 0.0
    Distributions.maximum(::Ending) = 3.0
    Distributions.cdf(::Ending, x::Real) = 0.7 * clamp(x / 3, 0, 1)^2
    Distributions.ccdf(d::Ending, x::Real) = 1 - cdf(d, x)
    Distributions.partype(::Ending) = Float64
    ConvolvedDistributions.occurrence_probability(::Ending) = 0.7

    law = Ending()
    for to in (3.0 - 1.0e-9, 3.0, 3.0 + 1.0e-9, 8.0, Inf)
        # What never happens is not in the interval.
        @test mass(law, -1.0, to) ≈ 0.7 rtol = 1.0e-8
        @test mass(law, 1.5, to) ≈ 0.7 * 3 / 4 rtol = 1.0e-8
        @test logmass(law, 1.5, to) ≈ log(0.7 * 3 / 4) rtol = 1.0e-8
    end
    @test mass(law, 3.0, 8.0) == 0
    @test logmass(law, 3.0, 8.0) == -Inf
end
