@testitem "top share of a negative binomial against its mixture" begin
    using ConvolvedDistributions: top_share, top_fraction
    using Distributions
    using Integrals: IntegralProblem, QuadGKJL, solve

    m, k = 2.5, 0.16
    law = NegativeBinomial(k, k / (k + m))
    # The masses of the Gamma mixture of Poissons, by quadrature, with the
    # rates on the log scale as their density diverges at zero.
    rates = Gamma(k, m / k)
    function mass(n)
        f(u, _) = pdf(Poisson(exp(u)), n) * pdf(rates, exp(u)) * exp(u)
        problem = IntegralProblem(f, (-250.0, log(10000.0)))
        return solve(problem, QuadGKJL(); reltol = 1.0e-12).u
    end
    most = 4000
    p = [mass(n) for n in 0:most]
    for top in (0.1, 0.2, 0.3)
        # Units ranked from the largest down.
        total, taken = 0.0, 0.0
        for n in most:-1:0
            taken >= top && break
            part = min(p[n + 1], top - taken)
            total += n * part
            taken += part
        end
        @test top_share(law; top) ≈ total / m rtol = 1.0e-8
        @test top_fraction(law; share = total / m) ≈ top rtol = 1.0e-7
    end
end

@testitem "top share and top fraction undo each other" begin
    using ConvolvedDistributions: compound, convolved, top_share, top_fraction
    using Distributions

    laws = (
        Poisson(1.5), Geometric(0.3), NegativeBinomial(0.16, 0.06),
        Binomial(9, 0.4), DiscreteNonParametric([0, 1, 20], [0.5, 0.45, 0.05]),
        convolved(Poisson(1.0), Geometric(0.3)),
        compound(Poisson(1.0), Geometric(0.3)),
    )
    for law in laws, x in (1.0e-6, 0.05, 0.3, 0.8, 0.95)
        top = top_fraction(law; share = x)
        @test top_share(law; top) ≈ x rtol = 1.0e-7
        # Past the units of size zero every fraction holds the whole total.
        x < 1 - pdf(law, 0) || continue
        share = top_share(law; top = x)
        @test top_fraction(law; share) ≈ x rtol = 1.0e-7
    end
    for law in laws
        @test top_share(law; top = 1) ≈ 1
        @test top_fraction(law; share = 1) ≈ 1 - pdf(law, 0)
    end
    @test @inferred(top_share(Poisson(1.5); top = 0.2)) isa Float64
    @test @inferred(top_fraction(Poisson(1.5); share = 0.2)) isa Float64
end

@testitem "top share of a continuous law" begin
    using ConvolvedDistributions: ConvolvedDistributions, top_share,
        top_fraction, upper_partial_expectation
    using Distributions

    # Forms known for these families.
    lognormal_share(x) = ccdf(Normal(), cquantile(Normal(), x) - 1.2)
    known = (
        Exponential(2.0) => x -> x * (1 - log(x)),
        Uniform(0.0, 3.0) => x -> 1 - (1 - x)^2,
        Pareto(1.5, 2.0) => x -> x^(1 / 3),
        LogNormal(0.3, 1.2) => lognormal_share,
    )
    for (law, share) in known, top in (0.001, 0.2, 0.5, 0.99)
        @test top_share(law; top) ≈ share(top) rtol = 1.0e-10
        @test top_fraction(law; share = share(top)) ≈ top rtol = 1.0e-10
    end

    # A small shape puts nearly all units next to zero.
    laws = (
        Gamma(0.16, 2.5 / 0.16), Gamma(40.0, 0.1), Weibull(0.5, 1.0),
        Beta(0.3, 4.0), Uniform(1.0, 3.0), InverseGamma(1.5, 2.0),
        LogLogistic(2.0, 1.3), Chisq(3), Erlang(3, 1.0), first.(known)...,
    )
    for law in laws
        for x in (1.0e-6, 0.05, 0.3, 0.8, 0.95, 0.9999)
            top = top_fraction(law; share = x)
            @test top_share(law; top) ≈ x rtol = 1.0e-8
        end
        @test top_share(law; top = 1) ≈ 1
        @test top_fraction(law; share = 1) ≈ 1
        @test @inferred(top_share(law; top = 0.2)) isa Float64
        @test @inferred(top_fraction(law; share = 0.2)) isa Float64
    end

    # The spread in how many people each case infects adds to the inequality.
    m, k = 2.5, 0.16
    counts = NegativeBinomial(k, k / (k + m))
    @test top_share(Gamma(k, m / k); top = 0.2) < top_share(counts; top = 0.2)

    # A law that is not a `Distribution`.
    struct Sized end
    law = Exponential(2.0)
    for f in (:pdf, :ccdf, :logccdf)
        @eval Distributions.$f(::Sized, x::Real) = $f($law, x)
    end
    Distributions.mean(::Sized) = 2.0
    Distributions.minimum(::Sized) = 0.0
    Distributions.maximum(::Sized) = Inf
    @test_throws "no method for a `Sized`" top_share(Sized(); top = 0.2)
    ConvolvedDistributions.upper_partial_expectation(::Sized) =
        upper_partial_expectation(law)
    @test top_share(Sized(); top = 0.2) ≈ top_share(law; top = 0.2)
    @test top_fraction(Sized(); share = 0.2) ≈ top_fraction(law; share = 0.2)
end

@testitem "slopes and curvatures of a continuous top share" begin
    using ConvolvedDistributions: top_share, top_fraction
    using Distributions, ForwardDiff

    # Where every unit is in, the smallest has size 2 and the mean is 6.
    law = Pareto(1.5, 2.0)
    slope(f) = ForwardDiff.derivative(f, 1.0)
    @test slope(x -> top_share(law; top = x)) ≈ 1 / 3
    @test slope(x -> top_fraction(law; share = x)) ≈ 3

    # The share is `x * (1 - log(x))`, and the fraction `1 - sqrt(1 - x)`.
    curvature(f) = ForwardDiff.hessian(z -> f(only(z)), [0.3])[1]
    @test curvature(x -> top_share(Exponential(2.0); top = x)) ≈ -1 / 0.3
    @test curvature(x -> top_fraction(Uniform(0.0, 3.0); share = x)) ≈
        0.7^(-3 / 2) / 4
end

@testitem "top share of a law with gaps" begin
    using ConvolvedDistributions: top_share, top_fraction
    using Distributions

    # A tenth of units have size 10 and the rest none.
    law = DiscreteNonParametric([0, 10], [0.9, 0.1])
    @test top_share(law; top = 0.05) ≈ 0.5
    @test top_fraction(law; share = 0.5) ≈ 0.05
    # A gap that starts below the mean.
    law = DiscreteNonParametric([0, 1, 20], [0.5, 0.45, 0.05])
    @test top_share(law; top = 0.05) ≈ 20 * 0.05 / mean(law)

    # Between these two parts every probability is zero in `Float64`, with a
    # twentieth of the mass above. The top 2% are all in the upper part.
    law = MixtureModel([Poisson(0.1), Poisson(2000)], [0.95, 0.05])
    @test iszero(pdf(law, 500))
    counts = 3000:-1:1000
    p = pdf.(law, counts)
    above = cumsum(p)
    i = findfirst(>=(0.02), above)
    whole = sum(counts[j] * p[j] for j in 1:(i - 1))
    expected = (whole + counts[i] * (0.02 - above[i - 1])) / mean(law)
    @test top_share(law; top = 0.02) ≈ expected rtol = 1.0e-8
    @test top_fraction(law; share = expected) ≈ 0.02 rtol = 1.0e-8
end

@testitem "top share of a point mass and of a tiny fraction" begin
    using ConvolvedDistributions: top_share, top_fraction
    using Distributions

    # Its mean is an integer.
    @test top_share(Dirac(3); top = 0.5) ≈ 0.5
    @test top_fraction(Dirac(3); share = 0.5) ≈ 0.5
    # Rounding in the sums does not shrink with the fraction.
    laws = (Poisson(1.5), Poisson(7.3), NegativeBinomial(0.5, 0.2))
    for law in laws, x in (1.0e-17, 1.0e-30, 1.0e-300)
        @test 0 <= top_share(law; top = x) <= 1.0e-12
        @test 0 <= top_fraction(law; share = x) <= 1.0e-12
    end
end

@testitem "top share and extinction refuse what they cannot use" begin
    using ConvolvedDistributions: ConvolvedDistributions,
        extinction_probability, top_share, top_fraction
    using Distributions

    law = NegativeBinomial(0.5, 0.2)
    for x in (0, -0.1, 1.5)
        @test_throws "`top` must be above 0" top_share(law; top = x)
        @test_throws "`share` must be above 0" top_fraction(law; share = x)
    end
    @test_throws "mean 0" top_share(Poisson(0.0); top = 0.5)
    @test_throws "mean 0" top_fraction(Poisson(0.0); share = 0.5)
    # Nearly all of the total is in counts of a billion and more.
    vast = NegativeBinomial(1.0e-8, 1.0e-12)
    @test_throws "the law is spread" top_fraction(vast; share = 0.2)
    @test_throws "0 or more" extinction_probability(law; generations = -1)
    for bad in (2.0, 3, [0.2, 0.8], nothing, "law")
        @test_throws ArgumentError top_share(bad; top = 0.2)
        @test_throws ArgumentError top_fraction(bad; share = 0.2)
        @test_throws ArgumentError extinction_probability(bad; generations = 5)
    end
    @test_throws "non-negative counts" top_share(Poisson(2.0) - 1; top = 0.2)
    for f in (l -> top_share(l; top = 0.2), l -> top_fraction(l; share = 0.2))
        @test_throws "non-negative sizes" f(Normal(1.0, 1.0))
        @test_throws "finite mean" f(Pareto(0.9, 1.0))
        @test_throws "Add `ConvolvedDistributions.upper_partial" f(
            convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
        )
    end
    @test_throws "`pgf`" extinction_probability(Gamma(); generations = 5)

    # A law that is not a `Distribution`, with its methods on a supertype.
    abstract type CountLaw end
    struct Counted <: CountLaw end
    Distributions.pdf(::CountLaw, x::Real) = pdf(Poisson(2.0), x)
    Distributions.mean(::CountLaw) = 2.0
    Distributions.minimum(::CountLaw) = 0
    Distributions.maximum(::CountLaw) = Inf
    Base.eltype(::Type{<:CountLaw}) = Int
    @test top_share(Counted(); top = 0.2) == top_share(Poisson(2.0); top = 0.2)
    @test_throws "`pgf`" extinction_probability(Counted(); generations = 5)
    ConvolvedDistributions.pgf(::CountLaw, s::Real) = exp(2 * (s - 1))
    @test extinction_probability(Counted(); generations = 5) ==
        extinction_probability(Poisson(2.0); generations = 5)
end
