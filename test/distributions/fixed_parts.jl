@testitem "A step of fixed length moves the rest of a sum" begin
    using Distributions

    gamma, lognormal = Gamma(2.0, 1.5), LogNormal(0.5, 0.6)
    others = (
        (gamma,), (gamma, lognormal), (gamma, Poisson(2.0)),
        (censored(gamma; upper = 4.0),), (truncated(gamma; upper = 6.0),),
        (censored(gamma; upper = 4.0), lognormal),
    )
    for rest in others, shift in (2, 2.5, -1.5)
        plain = length(rest) == 1 ? only(rest) : convolved(rest)
        for moved in (
                convolved(rest..., Dirac(shift)),
                convolved(Dirac(shift - 1), rest..., Dirac(1)),
            )
            @test minimum(moved) ≈ minimum(plain) + shift
            for x in (0.5, 3.0, 4.0, 9.0)
                @test pdf(moved, x + shift) ≈ pdf(plain, x)
                @test logpdf(moved, x + shift) ≈ logpdf(plain, x)
                @test cdf(moved, x + shift) ≈ cdf(plain, x)
                @test ccdf(moved, x + shift) ≈ ccdf(plain, x)
            end
            @test quantile(moved, 0.3) ≈ quantile(plain, 0.3) + shift
        end
    end
    moved = convolved(gamma, lognormal, Dirac(2.5); method = NumericSolver())
    @test cdf(moved, 5.0) ≈ cdf(convolved(gamma, lognormal), 2.5)
    @test mean(moved) ≈ mean(gamma) + mean(lognormal) + 2.5
    @test logpdf(moved, [4.0, 6.0]) ≈ [logpdf(moved, 4.0), logpdf(moved, 6.0)]
end

@testitem "Fixed steps alone add up to a fixed step" begin
    using Distributions

    @test convolved(Dirac(2.5), Dirac(1)) == Dirac(3.5)
    @test convolved(Dirac(2), Dirac(1)) === Dirac(3)
    @test convolved([Dirac(0.5), Dirac(1.0), Dirac(2.0)]) == Dirac(3.5)
    @test convolved(Dirac(2.5), 3) == Dirac(7.5)
end

@testitem "A fixed step beside discrete parts keeps their atoms" begin
    using Distributions

    for shift in (2, 0.1, 2.5), k in (0, 1, 5)
        d = convolved(Poisson(2.0), Dirac(shift))
        @test pdf(d, k + shift) ≈ pdf(Poisson(2.0), k)
        @test cdf(d, k + shift) ≈ cdf(Poisson(2.0), k)
    end
    # 0.1 + 0.2 is not quite 0.3.
    steps = DiscreteNonParametric([0.1, 1.1], [0.4, 0.6])
    for d in (convolved(steps, Dirac(0.2)), convolved(Dirac(0.2), steps))
        @test pdf(d, 0.3) ≈ 0.4
        @test cdf(d, 1.3) ≈ 1
    end
    d = convolved(Poisson(2.0), steps, Dirac(0.2))
    @test pdf(d, 0.3) ≈ 0.4 * exp(-2)
end

@testitem "The type of a sum with a fixed step is inferred" begin
    using Distributions

    gamma, lognormal = Gamma(2.0, 1.5), LogNormal(0.5, 0.6)
    @test (@inferred convolved(gamma, Dirac(2.5))) isa
        Distributions.AffineDistribution
    @inferred convolved(gamma, Dirac(2), lognormal)
    @inferred convolved(gamma, Poisson(2.0), Dirac(2.5))
    @inferred convolved(Poisson(2.0), Dirac(2))
    @inferred convolved(Dirac(2.5), Dirac(1))
end

@testitem "What a fixed step cannot be added to is refused" begin
    using Distributions

    struct Waits end
    Distributions.cdf(::Waits, x::Real) = -expm1(-x)
    @test_throws "`UnivariateDistribution`" convolved(Waits(), Dirac(2.5))
    @test_throws "no `pdf`" convolved(Dirac(2.5), "a day")
    @test_throws "the number 3" convolved(Dirac(2.5), 3.0, Gamma())
end
