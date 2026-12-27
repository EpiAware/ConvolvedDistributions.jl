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
            @test f(combine(law), x) ≈ expected rtol = 1.0e-9 atol = 1.0e-14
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
