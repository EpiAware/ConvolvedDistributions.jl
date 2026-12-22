@testitem "mixed over a callable matches the beta-binomial" begin
    using Distributions

    ref = BetaBinomial(5, 2.0, 3.0)
    d = mixed(p -> Binomial(5, p), Beta(2.0, 3.0))
    @test d isa ConvolvedDistributions.Mixed{<:Function, <:Beta, Discrete}
    for k in 0:5
        @test pdf(d, k) ≈ pdf(ref, k) atol = 1.0e-12
        @test cdf(d, k) ≈ cdf(ref, k) atol = 1.0e-12
        @test logpdf(d, k) ≈ logpdf(ref, k) atol = 1.0e-10
    end
    @test pdf(d, 2.5) == 0
    @test logpdf(d, 6) == -Inf
    @test pdf(d, 6) == 0
    @test mean(d) ≈ mean(ref)
    @test var(d) ≈ var(ref)
    @test minimum(d) == 0
    @test maximum(d) == 5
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

@testitem "mixed rejects a discrete mixing law" begin
    using Distributions

    # A discrete law gives a probability of zero at every reachable point,
    # which used to return a mass function that was `0` everywhere.
    for law in (Poisson(2.0), Binomial(5, 0.4), Geometric(0.3))
        err = try
            mixed(p -> Binomial(5, 0.3), law)
        catch e
            e
        end
        @test err isa ArgumentError
        @test occursin("continuous", err.msg)
    end
end

@testitem "mixed Poisson through a callable equals the family form" begin
    using Distributions

    by_type = mixed(Poisson, Gamma(2.0, 1.0))
    by_function = mixed(λ -> Poisson(λ), Gamma(2.0, 1.0))
    for k in 0:6
        @test pdf(by_function, k) ≈ pdf(by_type, k) atol = 1.0e-12
        @test cdf(by_function, k) ≈ cdf(by_type, k) atol = 1.0e-12
    end
    @test mean(by_function) ≈ mean(by_type)
    @test var(by_function) ≈ var(by_type)
    @test ConvolvedDistributions.pgf(by_function, 0.3) ≈
        ConvolvedDistributions.pgf(by_type, 0.3) atol = 1.0e-12
end

@testitem "mixed random sum with a random thinning probability" begin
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

@testitem "mixed over a callable rejects a parameter window the family refuses" begin
    using Distributions

    @test_throws ArgumentError mixed(p -> Binomial(5, p), Normal(0.5, 0.2))
    @test_throws ArgumentError mixed(Poisson, Normal(1.0, 0.5))
end

@testitem "mixed over a callable differentiates the mixing law's parameters" begin
    using Distributions
    using ForwardDiff

    f(θ) = logpdf(mixed(p -> Binomial(5, p), Beta(θ[1], θ[2])), 2)
    θ = [2.0, 3.0]
    g = ForwardDiff.gradient(f, θ)
    h = 1.0e-6
    for i in 1:2
        e = zeros(2)
        e[i] = h
        @test g[i] ≈ (f(θ + e) - f(θ - e)) / (2h) atol = 1.0e-7
    end

    # The mean of the mixture is 5 a / (a + 3), so its derivative at a = 2 is
    # 5 * 3 / (a + 3)^2.
    mean_of(a) = mean(mixed(p -> Binomial(5, p), Beta(a, 3.0)))
    @test ForwardDiff.derivative(mean_of, 2.0) ≈ 15 / 25 atol = 1.0e-8
end

@testitem "mixed rejects a family whose support moves with the parameter" begin
    using Distributions

    err = try
        mixed(s -> Uniform(0, s), Uniform(1, 3))
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("share one support", err.msg)
    @test_throws ArgumentError mixed(a -> Pareto(2.0, a), Uniform(1, 3))
end

@testitem "mixed takes a family undefined at the open end of the law" begin
    using Distributions

    # A zero scale is no Gamma, and no LogNormal scale is zero.
    d = mixed(s -> Gamma(2.0, s), LogNormal(0.0, 0.5))
    @test mean(d) ≈ 2 * mean(LogNormal(0.0, 0.5))
    @test 0 < cdf(d, 2.0) < 1
end

@testitem "mixed has a quantile" begin
    using Distributions

    # A Gamma mixture of Poissons is a negative binomial, and a Normal mixture
    # of Normals is a Normal.
    counts = mixed(Poisson, Gamma(2.0, 1.0))
    normal = mixed(x -> Normal(x, 1.0), Normal(0.0, 2.0))
    total = Normal(0.0, sqrt(5.0))
    for p in (0.05, 0.4, 0.5, 0.95)
        @test quantile(counts, p) == quantile(NegativeBinomial(2.0, 0.5), p)
        @test quantile(normal, p) ≈ quantile(total, p) atol = 1.0e-8
    end
    @test quantile(counts, 0.0) == 0
    @test quantile(counts, 1.0) == Inf
    @test median(counts) isa Int
    @test_throws ArgumentError quantile(normal, 1.1)
end
