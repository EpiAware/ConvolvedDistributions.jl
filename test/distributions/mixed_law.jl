# `mixed`: a family whose parameter has a law of its own, which is integrated
# over.

@testitem "a mixed law holds its family and the law of its parameter" begin
    using ConvolvedDistributions: Mixed
    using Distributions

    law = Gamma(2.0, 1.0)
    count = mixed(Poisson, law)
    @test count isa Mixed{Type{Poisson}, <:Gamma, Discrete}
    @test params(count) == (law,)
    @test mixed(p -> Binomial(5, p), Beta(2.0, 3.0)) isa
        Mixed{<:Function, <:Beta, Discrete}
end

@testitem "a mixed law with a closed form" begin
    using ConvolvedDistributions: pgf
    using Distributions

    function check(d, exact, ks)
        for k in ks
            @test pdf(d, k) ≈ pdf(exact, k) rtol = 1.0e-7
            @test logpdf(d, k) ≈ logpdf(exact, k) rtol = 1.0e-7
            @test cdf(d, k) ≈ cdf(exact, k) rtol = 1.0e-10
        end
        @test mean(d) ≈ mean(exact) rtol = 1.0e-7
        @test var(d) ≈ var(exact) rtol = 1.0e-7
        @test extrema(d) == extrema(exact)
    end
    # The shape and scale of a `Gamma` rate give a `NegativeBinomial`. The
    # density of the rate is infinite at zero for a shape below one.
    for (a, b) in (
            (0.05, 100.0), (0.2, 5.0), (0.5, 4.0), (1.0, 1.0e3), (2.0, 3.0),
            (2.0, 1.0e4),
        )
        exact = NegativeBinomial(a, 1 / (1 + b))
        # The closed form, and the same by quadrature.
        for (family, atol) in ((Poisson, 1.0e-12), (r -> Poisson(r), 1.0e-7))
            d = mixed(family, Gamma(a, b))
            check(d, exact, [0:10:200; round(Int, mean(exact))])
            @test sum(k -> pdf(d, k), 0:100) ≈ cdf(exact, 100) rtol = 1.0e-10
            for s in (-0.5, 0.0, 0.3, 1.0)
                @test pgf(d, s) ≈ pgf(exact, s) atol = atol
            end
        end
    end
    # The shapes of a `Beta` probability give a `BetaBinomial`.
    binomial(p) = Binomial(5, p)
    for (a, b) in (
            (4.0, 2.0), (4.0, 0.9), (4.0, 0.45), (0.5, 0.5), (0.3, 3.0),
            (0.1, 2.0),
        )
        d = mixed(binomial, Beta(a, b))
        check(d, BetaBinomial(5, a, b), 0:5)
        @test sum(k -> pdf(d, k), 0:5) ≈ 1 rtol = 1.0e-10
        @test pdf(d, 2.5) == pdf(d, 6) == 0
        @test logpdf(d, 6) == -Inf
    end
    # About 1% of this law is closer to one than a `Float64` can be.
    d = mixed(binomial, Beta(0.1, 0.1))
    exact = BetaBinomial(5, 0.1, 0.1)
    @test pdf.(d, 0:5) ≈ pdf.(exact, 0:5) rtol = 1.0e-7
    @test sum(k -> pdf(d, k), 0:5) ≈ 1 rtol = 1.0e-7
    @test mean(d) ≈ mean(exact) rtol = 1.0e-7
end

@testitem "a Poisson with a LogNormal or a Weibull rate" begin
    using ConvolvedDistributions: pgf
    using Distributions, Random

    for rate in (LogNormal(0.5, 1.0), Weibull(1.5, 2.0))
        d = mixed(Poisson, rate)
        masses = pdf.(d, 0:400)
        @test sum(masses) ≈ 1 atol = 1.0e-6
        @test cdf(d, 5) ≈ sum(masses[1:6]) atol = 1.0e-8
        for k in (-1, 1.5)
            @test pdf(d, k) == 0
            @test !insupport(d, k)
        end
        @test cdf(d, -1) == 0

        @test mean(d) ≈ mean(rate)
        @test var(d) ≈ mean(rate) + var(rate)
        @test sum((0:400) .* masses) ≈ mean(d) atol = 1.0e-4
        @test pgf(d, 0.4) ≈ sum(masses .* 0.4 .^ (0:400)) atol = 1.0e-6

        rng = Xoshiro(1)
        draws = [rand(rng, d) for _ in 1:200_000]
        @test mean(draws) ≈ mean(d) atol = 0.05 * (1 + mean(d))
    end
end

@testitem "mixed takes a duck-typed mixing law" begin
    using Distributions, Random
    import Distributions: pdf, cdf, logpdf, mean, var, minimum, maximum

    # Not a `Distribution`, and with no `quantile` or `params`.
    struct DuckLaw{D}
        law::D
    end
    for f in (:pdf, :cdf, :logpdf)
        @eval $f(d::DuckLaw, x::Real) = $f(d.law, x)
    end
    for f in (:mean, :var, :minimum, :maximum)
        @eval $f(d::DuckLaw) = $f(d.law)
    end
    Base.rand(rng::AbstractRNG, d::DuckLaw) = rand(rng, d.law)

    cases = (
        (p -> Binomial(5, p), Beta(2.0, 3.0)),
        (q -> Bernoulli(q), Beta(2.0, 4.0)),
        (Poisson, Gamma(2.0, 1.0)),
    )
    for (family, law) in cases
        reference = mixed(family, law)
        duck = mixed(family, DuckLaw(law))
        for k in 0:3
            @test pdf(duck, k) ≈ pdf(reference, k) atol = 1.0e-12
            @test cdf(duck, k) ≈ cdf(reference, k) atol = 1.0e-12
            @test logpdf(duck, k) ≈ logpdf(reference, k) atol = 1.0e-10
        end
        @test mean(duck) ≈ mean(reference)
        @test var(duck) ≈ var(reference)
        draw_duck = rand(MersenneTwister(1), duck)
        @test draw_duck == rand(MersenneTwister(1), reference)
    end

    # The mixed Poisson probability generating function is the law's mgf.
    pgf_duck = ConvolvedDistributions.pgf(
        mixed(Poisson, DuckLaw(Gamma(2.0, 1.0))), 0.4
    )
    pgf_law = ConvolvedDistributions.pgf(mixed(Poisson, Gamma(2.0, 1.0)), 0.4)
    @test pgf_duck ≈ pgf_law

    # A pairing the family refuses still fails at construction.
    @test_throws ArgumentError mixed(Poisson, DuckLaw(Normal(0.0, 1.0)))

    # A count thinned by a random probability, the shape of a controlled
    # reproduction number: the same as with the `Beta` law itself.
    thinned(q) = compound(Poisson(3.0), Bernoulli(q))
    thinned_duck = mixed(thinned, DuckLaw(Beta(2.0, 2.0)))
    thinned_law = mixed(thinned, Beta(2.0, 2.0))
    for k in 0:3
        @test pdf(thinned_duck, k) ≈ pdf(thinned_law, k) atol = 1.0e-10
    end
    @test mean(thinned_duck) ≈ mean(thinned_law)
end

@testitem "mixed names the method a duck-typed law is missing" begin
    using Distributions
    import Distributions: pdf, cdf, minimum, maximum

    # Each law type lacks one method.
    struct NoPdf end
    cdf(::NoPdf, x::Real) = x
    minimum(::NoPdf) = 0.0
    maximum(::NoPdf) = 1.0
    struct NoCdf end
    pdf(::NoCdf, x::Real) = x
    minimum(::NoCdf) = 0.0
    maximum(::NoCdf) = 1.0
    struct NoMaximum end
    pdf(::NoMaximum, x::Real) = x
    cdf(::NoMaximum, x::Real) = x
    minimum(::NoMaximum) = 0.0

    missing_one = ((NoPdf(), "pdf"), (NoCdf(), "cdf"), (NoMaximum(), "maximum"))
    for (law, name) in missing_one
        err = try
            mixed(p -> Bernoulli(p), law)
        catch e
            e
        end
        @test err isa ArgumentError
        @test occursin("`$name`", err.msg)
    end

    # A value that is not a law at all gets the same named error.
    for value in (3.0, nothing, [1.0, 2.0])
        err = try
            mixed(Poisson, value)
        catch e
            e
        end
        @test err isa ArgumentError
        @test occursin("`pdf`", err.msg)
    end

    # So does the mgf quadrature, rather than a `MethodError` from `cdf`.
    @test_throws ArgumentError ConvolvedDistributions._mgf_fallback(3.0, 0.5)
end

@testitem "a law of a parameter that is refused" begin
    using Distributions

    # A probability or a rate cannot be negative.
    @test_throws ArgumentError mixed(p -> Binomial(5, p), Normal(0.5, 0.2))
    @test_throws ArgumentError mixed(Poisson, Normal(1.0, 0.5))
    # The parameter is integrated over, which would miss point masses.
    for law in (Poisson(2.0), Binomial(5, 0.4), Geometric(0.3))
        @test_throws "continuous" mixed(p -> Binomial(5, 0.3), law)
    end
end

@testitem "a family whose support depends on the parameter is refused" begin
    using ConvolvedDistributions: compound
    using Distributions

    moving = (
        s -> Uniform(0.0, s), s -> Pareto(2.0, s), s -> s + Exponential(1.0),
        s -> truncated(Normal(0.0, 1.0); upper = s),
    )
    positive = 0.5 + LogNormal(0.0, 3.0)
    for family in moving, law in (Uniform(1.0, 3.0), positive)
        @test_throws "support of `family(p)`" mixed(family, law)
    end
    # The size of a `Binomial` can move with a parameter too.
    @test_throws "support of `family(p)`" mixed(
        n -> Binomial(round(Int, n), 0.5), Uniform(3.0, 20.0)
    )

    # The parameter moves the mass and leaves the support alone. An end that
    # differs by rounding is the same end.
    fixed = (
        s -> Beta(s, 2.0), s -> truncated(Normal(s, 1.0); lower = 0, upper = 4),
        s -> truncated(Exponential(s); upper = 7.0), s -> Dirac(3),
        s -> Uniform(0.1 + s - s, 1.0),
        s -> compound(Bernoulli(s / (1 + s)), Poisson(2.0)),
    )
    for family in fixed, law in (Uniform(1.0, 3.0), positive)
        @test mixed(family, law) isa ConvolvedDistributions.Mixed
    end
    # At each end one of the two values of a `Bernoulli` has no mass.
    @test mixed(Bernoulli, Beta(0.5, 0.5)) isa ConvolvedDistributions.Mixed
end

@testitem "mixed random sum with a random probability" begin
    using Distributions
    using Random: Xoshiro

    # A Bernoulli count is linear in its probability, so the marginal law is
    # the compound with the mean probability.
    summand = Gamma(2.0, 1.0)
    d = mixed(p -> compound(Bernoulli(p), summand), Beta(2.0, 5.0))
    ref = compound(Bernoulli(2 / 7), summand)
    @test d isa ConvolvedDistributions.Mixed{<:Function, <:Beta, Continuous}
    for x in (0.0, 0.5, 1.5, 4.0)
        @test pdf(d, x) ≈ pdf(ref, x) atol = 1.0e-12
        @test cdf(d, x) ≈ cdf(ref, x) atol = 1.0e-12
    end
    @test mean(d) ≈ mean(ref)
    @test var(d) ≈ var(ref)
    rng = Xoshiro(2)
    draws = [rand(rng, d) for _ in 1:100_000]
    @test mean(draws) ≈ mean(d) atol = 0.05
end

@testitem "gradients of a mixed law match finite differences" begin
    using Distributions
    using ForwardDiff

    binomial(a) = mixed(p -> Binomial(5, p), Beta(a, 3.0))
    for (f, a) in (
            (a -> logpdf(binomial(a), 2), 2.0),
            (b -> logpdf(mixed(p -> Binomial(5, p), Beta(2.0, b)), 2), 3.0),
            (μ -> logpdf(mixed(Poisson, LogNormal(μ, 0.6)), 3), 0.5),
        )
        h = 1.0e-5
        @test ForwardDiff.derivative(f, a) ≈ (f(a + h) - f(a - h)) / 2h atol =
            1.0e-8
    end
    # The mean is `5a / (a + 3)`.
    @test ForwardDiff.derivative(a -> mean(binomial(a)), 2.0) ≈ 15 / 25
end

@testitem "Counts far from the bulk of a wide law" begin
    using Distributions

    # References by adaptive quadrature over the normal score of the rate, split
    # where the rate equals the count.
    references = (
        (0.5, 150, 0.005248915445721355), (0.5, 3000, 3.848983015183112e-12),
        (2.0, 0, 0.0070260268280999995), (2.0, 150, 0.0013286882796760544),
        (2.0, 3000, 2.1487132610135044e-5), (3.0, 3000, 2.6830066507758162e-5),
    )
    for (sdlog, k, p) in references
        # A callable has no closed form for its points.
        for family in (Poisson, r -> Poisson(r))
            d = mixed(family, LogNormal(5.0, sdlog))
            @test pdf(d, k) ≈ p rtol = 1.0e-10
        end
    end
end

@testitem "The mgf by quadrature of a rough or wide law" begin
    using Distributions

    # A sum multiplies the mgfs of its parts, and a part with a mgf of its own
    # does not need the quadrature.
    law(x) = convolved(x, Gamma(2.0, 1.0))
    part(x, t) = mgf(law(x), t) * (1 - t)^2
    references = (
        (LogNormal(1.0, 7.0), -1.0, 0.41267806634388654),
        (Weibull(0.5, 3.0), -2.0, 0.2915069322968455),
        (LogNormal(1.0, 0.5), -1.0e4, 2.0024407818553674e-54),
        (LogNormal(1.0, 2.0), -100.0, 0.003131988351230369),
        (truncated(Gamma(0.2, 5.0); lower = 0.0), -3.0, 16.0^-0.2),
    )
    for (x, t, value) in references
        @test part(x, t) ≈ value rtol = 1.0e-7
    end
end

@testitem "A family given as a function is right at any count" begin
    using Distributions

    laws = (
        LogNormal(8.0, 0.1), LogNormal(15.0, 0.1), LogNormal(23.0, 0.1),
        LogNormal(15.0, 1.5), Gamma(2.5, 1.0e6), Uniform(0.0, 1.0e7),
    )
    for law in laws, p in (0.001, 0.3, 0.9, 0.9999)
        k = round(Int, quantile(law, p))
        for (family, scale) in ((p -> Poisson(p), 1), (p -> Poisson(2p), 2))
            other = mixed(family, law)
            exact = mixed(Poisson, scale * law)
            # The log mass of a `Poisson` is a difference of terms this large.
            rtol = 1.0e-9 + 100 * eps() * k * log(k)
            @test pdf(other, scale * k) ≈ pdf(exact, scale * k) rtol = rtol
            @test cdf(other, scale * k) ≈ cdf(exact, scale * k) rtol = 1.0e-7
        end
    end
end
