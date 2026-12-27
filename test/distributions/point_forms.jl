@testitem "a batch uses a closed form given for one point" begin
    using ConvolvedDistributions, Distributions, ForwardDiff
    using ConvolvedDistributions: Convolved, convolved_cdf, convolved_logpdf,
        has_point_method

    # An exponential delay with no density of its own, so that quadrature fails.
    struct OwnDelay{T <: Real} <: ContinuousUnivariateDistribution
        scale::T
    end
    Distributions.params(d::OwnDelay) = (d.scale,)
    Distributions.partype(::OwnDelay{T}) where {T} = T
    Base.minimum(::OwnDelay) = 0.0
    Base.maximum(::OwnDelay) = Inf
    Distributions.cdf(d::OwnDelay, x::Real) = cdf(Exponential(d.scale), x)
    known(d) = convolved(Exponential(d.components[2].scale), d.components[1])
    const OwnPair = Tuple{Uniform, OwnDelay}
    const calls = Ref(0)
    for (f, g) in ((:convolved_cdf, :cdf), (:convolved_logpdf, :logpdf))
        @eval function ConvolvedDistributions.$f(
                d::Convolved, ::OwnPair, x::Real, ::AnalyticalSolver
            )
            calls[] += 1
            return $g(known(d), x)
        end
        @eval ConvolvedDistributions.has_point_method(
            ::typeof($f), ::OwnPair
        ) = true
    end

    law(s) = convolved(Uniform(0.0, 1.0), OwnDelay(s))
    d, xs = law(2.0), [0.5, 1.0, 3.0]
    for f in (cdf, logpdf)
        calls[] = 0
        @test f(d, xs) == map(x -> f(d, x), xs) == f(known(d), xs)
        @test calls[] == 6
        @test (@inferred f(d, xs)) isa Vector{Float64}
        @test isempty(f(d, Float64[]))
        @test ForwardDiff.derivative(s -> sum(f(law(s), xs)), 2.0) ≈
            ForwardDiff.derivative(s -> sum(f(known(law(s)), xs)), 2.0)
    end
    @test !has_point_method(convolved_cdf, (Gamma(2.0, 1.0), OwnDelay(1.0)))
end
