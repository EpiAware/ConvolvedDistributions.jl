@testitem "panel_points are the quantiles unless a law says otherwise" begin
    using ConvolvedDistributions: panel_points
    using Distributions

    levels = (1.0e-6, 0.1, 0.5, 0.9, 1 - 1.0e-6)
    for d in (
            Gamma(2.0, 1.5), Normal(1.0, 2.0), Poisson(3.0),
            truncated(LogNormal(0.5, 0.4); upper = 5.0),
        )
        @test panel_points(d, levels) == map(p -> quantile(d, p), levels)
        @test @inferred(panel_points(d, levels)) isa NTuple{5, Float64}
    end
    @test panel_points(Gamma(2.0f0, 1.5f0), (0.1, 0.5)) isa NTuple{2, Float32}
    x, y = Gamma(2.0, 1.5), LogNormal(0.5, 0.4)
    @test panel_points(convolved(x, y), levels) ==
        panel_points(x, levels) .+ panel_points(y, levels)
end

@testitem "a law's own panel_points take the place of its quantiles" begin
    using ConvolvedDistributions: ConvolvedDistributions
    using Distributions, ForwardDiff

    # A `Gamma` that counts the calls of its `cdf`, which is searched for its
    # quantiles, and of its own points.
    const calls, passes = Ref(0), Ref(0)
    struct SlowQuantile{T <: Real} <: ContinuousUnivariateDistribution
        shape::T
    end
    law(d) = Gamma(d.shape, 1.5)
    Distributions.params(d::SlowQuantile) = (d.shape,)
    Distributions.partype(::SlowQuantile{T}) where {T} = T
    Base.minimum(::SlowQuantile) = 0.0
    Base.maximum(::SlowQuantile) = Inf
    for f in (:pdf, :logpdf, :ccdf)
        @eval Distributions.$f(d::SlowQuantile, x::Real) = $f(law(d), x)
    end
    function Distributions.cdf(d::SlowQuantile, x::Real)
        calls[] += 1
        return cdf(law(d), x)
    end
    Distributions.mean(d::SlowQuantile) = mean(law(d))
    Distributions.var(d::SlowQuantile) = var(law(d))

    own, other = SlowQuantile(2.0), LogNormal(0.5, 0.4)
    before = cdf(convolved(own, other), 4.0)
    calls_before = calls[]
    # Points on plain numbers that are each up to 1% off.
    function ConvolvedDistributions.panel_points(
            d::SlowQuantile{Float64}, levels::Tuple
        )
        passes[] += 1
        off = ntuple(i -> 1 + 0.01 * (-1)^i, length(levels))
        return map(p -> quantile(law(d), p), levels) .* off
    end
    calls[] = 0
    @test cdf(convolved(own, other), 4.0) ≈ before atol = 1.0e-7
    @test calls[] < calls_before / 2
    for d in (convolved(own, other), convolved(own, other, Gamma(1.5, 1.0)))
        same = convolved(map(c -> c === own ? law(own) : c, d.components)...)
        for f in (cdf, pdf, logpdf, logccdf), x in (1.0, 4.0, 15.0)
            @test f(d, x) ≈ f(same, x) atol = 1.0e-7
        end
    end
    @test cdf(difference(own, other), 1.0) ≈
        cdf(difference(law(own), other), 1.0) atol = 1.0e-7
    slope(make) = ForwardDiff.derivative(
        s -> logpdf(convolved(make(s), other), 4.0), 2.0
    )
    @test slope(SlowQuantile) ≈ slope(s -> Gamma(s, 1.5)) rtol = 1.0e-5
    @test passes[] > 0
end
