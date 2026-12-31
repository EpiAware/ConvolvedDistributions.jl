# A `Gamma` by its mean, which counts how often it is converted.
@testsnippet GammaByMean begin
    using Distributions
    using ConvolvedDistributions: ConvolvedDistributions as CD, mass, logmass

    struct ByMean{T <: Real} <: ContinuousUnivariateDistribution
        mean::T
        shape::T
    end
    ByMean(mean, shape) = ByMean(promote(mean, shape)...)
    const CONVERTED = Ref(0)
    plain(d::ByMean) = Gamma(d.shape, d.mean / d.shape)
    CD.has_native_law(d::ByMean) = d.mean > 0
    CD.native_law(d::ByMean) = (CONVERTED[] += 1; plain(d))
    Distributions.params(d::ByMean) = (d.mean, d.shape)
    Distributions.partype(::ByMean{T}) where {T} = T
    Distributions.minimum(::ByMean) = 0.0
    Distributions.maximum(::ByMean) = Inf
    Distributions.mean(d::ByMean) = d.mean
    Distributions.var(d::ByMean) = d.mean^2 / d.shape
    Distributions.quantile(d::ByMean, p::Real) = quantile(plain(d), p)
    for (f, none) in (
            (:pdf, 0), (:cdf, 0), (:ccdf, 1), (:logpdf, -Inf), (:logcdf, -Inf),
            (:logccdf, 0),
        )
        @eval Distributions.$f(d::ByMean, x::Real) =
            d.mean > 0 ? $f(plain(d), x) : oftype(float(x), $none)
    end
end

@testitem "a law by other parameters is computed as its family" setup = [
    GammaByMean,
] begin
    by_mean = ByMean(6.0, 2.0)
    family, other = plain(by_mean), LogNormal(1.0, 0.5)
    window = Uniform(0.0, 1.0)
    tilted = ExponentiallyTilted(0.0, 1.0, 0.4)
    mix(a, b) = MixtureModel(ContinuousUnivariateDistribution[a, b], [0.3, 0.7])
    makes = (
        d -> convolved(d, window), d -> convolved(tilted, d),
        d -> convolved(d, d), d -> convolved(d, window, window),
        d -> convolved(truncated(d; upper = 20.0), window),
        d -> convolved(censored(d; upper = 20.0), window),
        d -> convolved(1 + 2 * d, window),
        d -> convolved(MixtureModel([d, d], [0.3, 0.7]), window),
        d -> convolved(mix(d, other), window),
        d -> convolved(mix(other, d), tilted),
        d -> convolved(convolved(d, window), other),
        d -> difference(d, other), d -> product(d, other),
        d -> ratio(other, d),
    )
    xs = [2.2, 4.2, 9.0]
    for make in makes
        d, expected = make(by_mean), make(family)
        for f in (pdf, cdf, ccdf, logpdf, logcdf, logccdf)
            @test f(d, 4.2) == f(expected, 4.2)
        end
        @test cdf.(d, xs) == cdf.(expected, xs)
        @test logpdf(d, xs) == logpdf(expected, xs)
        @test mass(d, 2.0, 5.0) == mass(expected, 2.0, 5.0)
        @test logmass(d, 2.0, 5.0) == logmass(expected, 2.0, 5.0)
        @test quantile(d, 0.4) ≈ quantile(expected, 0.4) rtol = 1.0e-12
        @test CD.evaluation_path(d) == CD.evaluation_path(expected)
    end
    single = ByMean(6.0f0, 2.0f0)
    @test cdf(convolved(single, Uniform(0.0f0, 1.0f0)), 4.0f0) isa Float32
end

@testitem "a law built on one by other parameters goes by its family" setup = [
    GammaByMean,
] begin
    using ConvolvedDistributions: chain_size, compound, mixed

    struct CountByMean{T <: Real} <: DiscreteUnivariateDistribution
        mean::T
    end
    CD.has_native_law(d::CountByMean) = d.mean > 0
    CD.native_law(d::CountByMean) = Poisson(d.mean)
    Distributions.params(d::CountByMean) = (d.mean,)
    Distributions.partype(::CountByMean{T}) where {T} = T
    Distributions.minimum(::CountByMean) = 0
    Distributions.maximum(::CountByMean) = Inf
    for f in (:mean, :var)
        @eval Distributions.$f(d::CountByMean) = $f(Poisson(d.mean))
    end
    for f in (:pdf, :logpdf, :cdf, :quantile)
        @eval Distributions.$f(d::CountByMean, x::Real) =
            $f(Poisson(d.mean), x)
    end

    by_mean = ByMean(6.0, 2.0)
    family = plain(by_mean)
    pairs = (
        (mixed(Poisson, by_mean), mixed(Poisson, family)),
        (compound(Poisson(2.0), by_mean), compound(Poisson(2.0), family)),
        (chain_size(CountByMean(0.8)), chain_size(Poisson(0.8))),
    )
    for (d, expected) in pairs, f in (cdf, ccdf)
        @test f(d, 4) == f(expected, 4)
    end
    for (d, expected) in pairs[1:2], f in (pdf, logpdf)
        @test f(d, 4) == f(expected, 4)
    end
    @test_throws ArgumentError compound(Poisson(2.0), ByMean(-1.0, 2.0))
end

@testitem "the law that is stored does not change" setup = [
    GammaByMean,
] begin
    by_mean = ByMean(6.0, 2.0)
    d = convolved(by_mean, Uniform(0.0, 1.0))
    cdf(d, 4.0)
    @test d.components[1] === by_mean
    @test params(d.components[1]) == (6.0, 2.0)
end

@testitem "a law is converted once a call" setup = [GammaByMean] begin
    d = convolved(ByMean(6.0, 2.0), Uniform(0.0, 1.0))
    function conversions(f)
        CONVERTED[] = 0
        f()
        return CONVERTED[]
    end
    @test conversions(() -> cdf(d, 4.0)) == 1
    @test conversions(() -> logmass(d, 4.0, 5.0)) == 1
    @test conversions(() -> quantile(d, 0.4)) == 1
    @test conversions(() -> logpdf(d, collect(1.0:200.0))) == 1
end

@testitem "a law that is not valid is computed as it stands" setup = [
    GammaByMean,
] begin
    bad, good = ByMean(-1.0, 2.0), ByMean(6.0, 2.0)
    window = Uniform(0.0, 1.0)
    CONVERTED[] = 0
    for d in (convolved(bad, window), convolved(bad, good, window))
        @test logpdf(d, 4.2) == -Inf
        @test logpdf(d, [2.2, 4.2]) == [-Inf, -Inf]
        @test cdf(d, 4.2) == 0
        @test logmass(d, 4.0, 5.0) == -Inf
    end
    @test CONVERTED[] == 0
end

@testitem "an ordinary law has no other form" begin
    using ConvolvedDistributions: has_native_law, native_law
    using Distributions
    using Test: @inferred

    mix = MixtureModel([Gamma(2.0, 1.5), Gamma(3.0, 1.0)], [0.3, 0.7])
    for d in (
            Gamma(2.0, 1.5), truncated(Gamma(2.0, 1.5); upper = 4.0), mix,
            1 + 2 * LogNormal(1.0, 0.5), convolved(mix, Uniform(0.0, 1.0)),
        )
        @test @inferred(has_native_law(d)) === nothing
    end
    @test native_law(Gamma(2.0, 1.5)) === Gamma(2.0, 1.5)
end

@testitem "a sum asks each of its laws for its other form" setup = [
    GammaByMean,
] begin
    using ConvolvedDistributions: convolved, has_native_law
    using Distributions

    valid, broken = ByMean(2.0, 1.0), ByMean(-2.0, 1.0)
    other = Weibull(2.0, 1.0)
    laws = (valid, broken, other)
    for a in laws, b in laws, c in laws
        d = convolved(a, b, c; strict = false)
        parts = (a, b, c)
        expected = all(==(other), parts) ? nothing : !(broken in parts)
        @test has_native_law(d) === expected
        @test has_native_law(convolved(convolved(a, b), c)) === expected
    end
end
