@testitem "NumericSolver cdf/pdf infer one type for Float32 input" begin
    using Distributions, Test

    g = Gamma(2.0f0, 1.0f0)
    l = LogNormal(0.5f0, 0.5f0)
    g3 = Gamma(3.0f0, 1.0f0)
    ds = (
        convolved(g, l; method = NumericSolver()),
        difference(g, g3; method = NumericSolver()),
        product(g, g3; method = NumericSolver()),
        ratio(g, g3; method = NumericSolver()),
    )
    for d in ds, f in (cdf, logcdf, pdf, logpdf)
        @test (@inferred(f(d, 2.0f0)); true)
        @test f(d, 2.0f0) isa Float64
    end
end

@testitem "NumericSolver ratio cdf at zero infers one type for Float32" begin
    using Distributions, Test

    d = ratio(
        Normal(0.0f0, 1.0f0), Normal(2.0f0, 0.5f0); method = NumericSolver()
    )
    @test (@inferred(cdf(d, 0.0f0)); true)
    @test cdf(d, 0.0f0) isa Float64
end

@testitem "Duck-typed components with only a cdf get a window quantile" begin
    using Distributions, Test
    import ConvolvedDistributions: _window_quantile

    # A component with no `params` or `quantile`: the window bound comes from
    # bracketing its `cdf`.
    struct CdfOnlyGamma
        d::Gamma{Float64}
    end
    Distributions.cdf(x::CdfOnlyGamma, t::Real) = cdf(x.d, t)
    Base.minimum(::CdfOnlyGamma) = 0.0
    Base.maximum(::CdfOnlyGamma) = Inf

    struct CdfOnlyNormal
        d::Normal{Float64}
    end
    Distributions.cdf(x::CdfOnlyNormal, t::Real) = cdf(x.d, t)

    for p in (1.0e-8, 0.01, 0.5, 0.99, 1 - 1.0e-8)
        @test _window_quantile(CdfOnlyGamma(Gamma(2.0, 1.0)), p) ≈
            quantile(Gamma(2.0, 1.0), p) rtol = 1.0e-8
        @test _window_quantile(CdfOnlyNormal(Normal(3.0, 2.0)), p) ≈
            quantile(Normal(3.0, 2.0), p) rtol = 1.0e-8
    end
end
