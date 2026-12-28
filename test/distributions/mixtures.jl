@testitem "a sum with a mixture is the sum over its parts" begin
    using Distributions

    # The quantiles of the mixture do not show the narrow part.
    narrow, wide, weight = Normal(4.5, 0.003), Gamma(3.0, 1.0), 0.3
    delay, window = Gamma(2.0, 1.5), Uniform(0.0, 1.0)
    mix(a, b, w = weight) = MixtureModel([a, b], [w, 1 - w])
    points = (2.0, 4.6, 5.0, 8.0, 12.0)
    function test_parts(combine, law, a, b, w = weight)
        for f in (pdf, cdf, ccdf), x in points
            expected = w * f(combine(a), x) + (1 - w) * f(combine(b), x)
            @test f(combine(law), x) ≈ expected rtol = 1.0e-7 atol = 1.0e-14
        end
    end

    combinations = (
        d -> convolved(d, delay), d -> convolved(delay, d),
        d -> convolved(d, window), d -> convolved(d, delay, window),
        d -> difference(d, delay), d -> difference(delay, d),
    )
    for combine in combinations
        test_parts(combine, mix(narrow, wide), narrow, wide)
    end
    spike = LogNormal(1.5, 0.001)
    for combine in (d -> product(d, delay), d -> ratio(d, delay))
        test_parts(combine, mix(spike, wide), spike, wide)
    end
    # Two mixtures at once.
    other = mix(Gamma(9.0, 0.5), LogNormal(0.5, 0.4))
    test_parts(
        d -> convolved(d, other), mix(narrow, wide), narrow, wide
    )

    # A mixture that is truncated, scaled or censored.
    sum_with = first(combinations)
    test_parts(sum_with, 2.0 * mix(narrow, wide), 2.0 * narrow, 2.0 * wide)
    cut(d) = censored(d; lower = 1.0, upper = 6.0)
    test_parts(sum_with, cut(mix(narrow, wide)), cut(narrow), cut(wide))
    held(d) = truncated(d; upper = 6.0)
    kept = weight * cdf(narrow, 6.0), (1 - weight) * cdf(wide, 6.0)
    test_parts(
        sum_with, held(mix(narrow, wide)), held(narrow), held(wide),
        kept[1] / sum(kept)
    )
    # A part that the truncation removes.
    test_parts(
        sum_with, held(mix(Uniform(8.0, 9.0), wide)), held(wide), held(wide)
    )

    # A mixture inside a mixture, and a count beside two mixtures.
    test_parts(
        sum_with, MixtureModel([mix(narrow, wide), wide], [0.5, 0.5]),
        narrow, wide, weight / 2
    )
    test_parts(
        d -> convolved(Poisson(2.0), d, other), mix(narrow, wide), narrow, wide
    )

    # A part with no weight.
    test_parts(sum_with, mix(narrow, wide, 0.0), narrow, wide, 0.0)
end

@testitem "a narrow part against a sharp one" begin
    using Distributions

    # So narrow that it only moves the delay beside it.
    delay, wide = Gamma(2.0, 1.5), Gamma(3.0, 1.0)
    d = convolved(MixtureModel([Normal(4.5, 1.0e-5), wide], [0.3, 0.7]), delay)
    for x in (5.0, 8.0, 12.0), f in (pdf, cdf)
        moved = 0.3 * f(delay, x - 4.5) + 0.7 * f(convolved(wide, delay), x)
        @test f(d, x) ≈ moved rtol = 1.0e-7
        @test f(d, [x, x + 1])[1] ≈ moved rtol = 1.0e-7
    end
end

@testitem "mixture_parts gives the laws a mixture is made of" begin
    using ConvolvedDistributions: mixture_parts
    using Distributions
    using Test: @inferred

    # One part is the law itself, also inside another.
    plain = Gamma(2.0, 1.5)
    for d in (
            plain, Poisson(3.0), truncated(plain; upper = 6.0),
            censored(plain; upper = 6.0), LocationScale(1.0, 2.0, plain),
            convolved(plain, plain),
        )
        @test @inferred(mixture_parts(d)) === ((1, d),)
    end

    narrow, wide = Normal(4.5, 0.003), Gamma(3.0, 1.0)
    mixture = MixtureModel([narrow, wide], [0.3, 0.7])
    counts = MixtureModel([Poisson(2.0), Poisson(9.0)], [0.4, 0.6])
    @test collect(mixture_parts(mixture)) == [(0.3, narrow), (0.7, wide)]
    laws = (
        mixture, counts, 2.0 * mixture + 1.0,
        truncated(mixture; lower = 1.0, upper = 6.0),
        truncated(mixture; upper = 4.5), censored(mixture; upper = 4.5),
        truncated(censored(2.0 * mixture; upper = 7.0); lower = 1.0),
    )
    for d in laws
        parts = mixture_parts(d)
        @test length(parts) == 2
        @test sum(first, parts) ≈ 1
        for x in (1.0, 2.0, 4.0, 4.499, 4.6, 5.0, 8.0)
            for f in (pdf, cdf)
                @test sum(p * f(c, x) for (p, c) in parts) ≈
                    f(d, x) rtol = 1.0e-12 atol = 1.0e-15
            end
        end
    end

    # Parts of one type are inferred.
    one_type = MixtureModel([Gamma(2.0, 1.0), wide], [0.3, 0.7])
    for d in (
            one_type, counts, 2.0 * one_type, truncated(one_type; upper = 6.0),
            censored(one_type; upper = 6.0),
        )
        @test length(@inferred(mixture_parts(d))) == 2
    end

    # A mixture of mixtures gives the parts of each.
    twice = MixtureModel([mixture, 2.0 * mixture], [0.5, 0.5])
    @test map(first, mixture_parts(twice)) ≈ [0.15, 0.35, 0.15, 0.35]
    @test map(last, mixture_parts(twice))[1:2] == [narrow, wide]

    # A part the truncation removes.
    cut = truncated(MixtureModel([Uniform(8.0, 9.0), wide]); upper = 6.0)
    ((weight, part),) = mixture_parts(cut)
    @test weight ≈ 1
    @test part.untruncated === wide
    @test maximum(part) == 6.0
end

@testitem "map_parts changes the law of each part" begin
    using ConvolvedDistributions: map_parts, mixture_parts
    using Distributions

    a, b = Gamma(2.0, 1.0), Normal(4.5, 0.5)
    twice(d) = 2.0 * d
    expected = [(0.7, 2.0 * a), (0.3, 2.0 * b)]
    parts = mixture_parts(MixtureModel([a, b], [0.7, 0.3]))
    # Pairs that a package made itself are taken too.
    for given in (parts, collect(parts), Tuple(parts))
        @test collect(map_parts(twice, given)) == expected
    end
    @test map_parts(twice, mixture_parts(a)) === ((1, 2.0 * a),)
end

@testitem "a law of your own shows the mixture it holds" begin
    using ConvolvedDistributions: ConvolvedDistributions, map_parts,
        mixture_parts
    using Distributions

    # `law` moved by a fixed time, with no sign that it is a mixture.
    struct MovedLaw{D} <: ContinuousUnivariateDistribution
        law::D
        by::Float64
    end
    Base.minimum(d::MovedLaw) = minimum(d.law) + d.by
    Base.maximum(d::MovedLaw) = maximum(d.law) + d.by
    for f in (:pdf, :logpdf, :cdf, :logcdf, :ccdf, :logccdf)
        @eval Distributions.$f(d::MovedLaw, x::Real) = $f(d.law, x - d.by)
    end
    Distributions.quantile(d::MovedLaw, p::Real) = quantile(d.law, p) + d.by
    ConvolvedDistributions.mixture_parts(d::MovedLaw) =
        map_parts(c -> MovedLaw(c, d.by), mixture_parts(d.law))

    delay = Gamma(2.0, 1.5)
    mixture = MixtureModel([Normal(4.5, 0.003), Gamma(3.0, 1.0)], [0.3, 0.7])
    for f in (pdf, cdf, ccdf), x in (4.0, 5.6, 6.0, 9.0)
        for inner in (mixture, Gamma(3.0, 1.0))
            whole = convolved(inner, delay)
            @test f(convolved(MovedLaw(inner, 1.0), delay), x) ≈
                f(whole, x - 1) rtol = 1.0e-9
        end
        @test f(difference(MovedLaw(mixture, 1.0), delay), x) ≈
            f(difference(mixture, delay), x - 1) rtol = 1.0e-9
        # Inside a law that truncates it.
        held = truncated(MovedLaw(mixture, 1.0); upper = 7.0)
        @test f(convolved(held, delay), x) ≈
            f(convolved(truncated(mixture; upper = 6.0), delay), x - 1) rtol =
            1.0e-9
    end
end

@testitem "gradients of a truncated delay that is very sharp" begin
    using Distributions
    import ForwardDiff
    using EpiAwareADTools: truncated_ad_safe

    # Near zero the CDF of a sharp `Weibull` underflows.
    sharp(t) = Weibull(100.0, 9.9 * t)
    mixed(t) = MixtureModel([sharp(t), Weibull(80.0, 1.2 * t)], [0.4, 0.6])
    delay = Weibull(20.0, 8.8)
    for law in (sharp, mixed), f in (cdf, ccdf, logpdf), x in (9.1, 10.2)
        held(t) = truncated_ad_safe(law(t); upper = 5.0)
        score(t) = f(convolved(held(t), delay), x)
        step = 1.0e-5
        slope = (score(1 + step) - score(1 - step)) / 2step
        @test ForwardDiff.derivative(score, 1.0) ≈ slope rtol = 1.0e-5 atol =
            1.0e-8
    end
end
