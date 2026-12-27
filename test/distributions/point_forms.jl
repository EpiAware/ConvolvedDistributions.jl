@testitem "a batch uses a closed form given for one point" begin
    using ConvolvedDistributions, Distributions, ForwardDiff
    using ConvolvedDistributions: Convolved, _has_point_form, convolved_cdf,
        convolved_logpdf, convolved_pdf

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
    # The package has forms of its own for neither of these.
    has(f, d) = _has_point_form(f, d, d.components, d.method)
    numeric = convolved(Gamma(2.0, 1.0), LogNormal(1.0, 0.5))
    for f in (convolved_cdf, convolved_pdf, convolved_logpdf)
        @test !has(f, numeric)
    end
    @test has(convolved_cdf, d)
end
