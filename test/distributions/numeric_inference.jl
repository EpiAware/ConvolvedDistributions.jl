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
    ds64 = (
        convolved(
            Gamma(2.0, 1.0), LogNormal(0.5, 0.5); method = NumericSolver()
        ),
        difference(Gamma(2.0, 1.0), Gamma(3.0, 1.0); method = NumericSolver()),
        product(Gamma(2.0, 1.0), Gamma(3.0, 1.0); method = NumericSolver()),
        ratio(Gamma(2.0, 1.0), Gamma(3.0, 1.0); method = NumericSolver()),
    )
    for (d, d64) in zip(ds, ds64), f in (cdf, logcdf, pdf, logpdf)
        @test (@inferred(f(d, 2.0f0)); true)
        # Float32 components and point give a Float32 result, matching the
        # Float64 answer to single precision.
        @test f(d, 2.0f0) isa Float32
        @test f(d, 2.0f0) ≈ f(d64, 2.0) rtol = 1.0f-4
    end
end

@testitem "NumericSolver keeps Float64 and widens mixed Float32/Float64 to Float64" begin
    using Distributions, Test

    d64 = convolved(
        Gamma(2.0, 1.0), LogNormal(0.5, 0.5); method = NumericSolver()
    )
    @test cdf(d64, 2.0) isa Float64
    @test cdf(d64, 2.0f0) isa Float64

    d32 = convolved(
        Gamma(2.0f0, 1.0f0), LogNormal(0.5f0, 0.5f0); method = NumericSolver()
    )
    @test cdf(d32, 2.0) isa Float64
    @test cdf(d32, 2.0f0) isa Float32
end

@testitem "NumericSolver ratio cdf at zero infers one type for Float32" begin
    using Distributions, Test

    d = ratio(
        Normal(0.0f0, 1.0f0), Normal(2.0f0, 0.5f0); method = NumericSolver()
    )
    @test (@inferred(cdf(d, 0.0f0)); true)
    @test cdf(d, 0.0f0) isa Float32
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

@testitem "Duck-typed components work inside a numeric convolved" begin
    using Distributions, Test

    struct CdfPdfGamma
        d::Gamma{Float64}
    end
    Distributions.cdf(x::CdfPdfGamma, t::Real) = cdf(x.d, t)
    Distributions.pdf(x::CdfPdfGamma, t::Real) = pdf(x.d, t)
    Distributions.logpdf(x::CdfPdfGamma, t::Real) = logpdf(x.d, t)
    Base.minimum(::CdfPdfGamma) = 0.0
    Base.maximum(::CdfPdfGamma) = Inf

    real_g = Gamma(2.0, 1.0)
    duck_g = CdfPdfGamma(real_g)
    other = LogNormal(0.5, 0.5)
    solver = NumericSolver()

    d_real = convolved(other, real_g; method = solver)
    d_duck = convolved(other, duck_g; method = solver)
    for x in (1.0, 3.0, 8.0)
        @test cdf(d_duck, x) ≈ cdf(d_real, x) rtol = 1.0e-6
        @test pdf(d_duck, x) ≈ pdf(d_real, x) rtol = 1.0e-6
    end
end

@testitem "_window_quantile bracketing keeps non-quantile errors and handles unstable cdf" begin
    using Distributions, Test
    import ConvolvedDistributions: _window_quantile

    # An invalid probability is still an error, not a bracketed bound.
    @test_throws ArgumentError _window_quantile(Gamma(2.0, 1.5), NaN)

    # A `cdf` whose return type depends on its input (Float32 below the
    # median, Float64 above) must not break the bracketing.
    struct UnstableCdf end
    Distributions.cdf(::UnstableCdf, t::Real) =
        t < 1 ? Float32(cdf(Normal(1.0, 1.0), t)) : cdf(Normal(1.0, 1.0), t)
    q = _window_quantile(UnstableCdf(), 0.9)
    @test q ≈ quantile(Normal(1.0, 1.0), 0.9) atol = 1.0e-4
end

@testitem "NumericSolver Uniform + Gamma infer one type for Float32, both orders" begin
    using Distributions, Test
    using ConvolvedDistributions: Convolved

    u = Uniform(1.0f0, 2.0f0)
    g = Gamma(2.0f0, 1.5f0)
    for comps in ((u, g), (g, u))
        d = Convolved(comps; method = NumericSolver())
        for f in (cdf, logcdf, pdf, logpdf), x in (2.5f0, 0.5f0, Inf32)
            @test (@inferred(f(d, x)); true)
        end
    end
end

@testitem "A duck type with params but no quantile uses the cdf bracket" begin
    using Distributions, Test
    import ConvolvedDistributions: _window_quantile

    # `params` makes `primal_distribution` succeed, but there is no
    # `quantile`, so a bare `quantile` call would reach `Statistics.quantile`.
    struct DE{T}
        rate::T
    end
    Distributions.params(d::DE) = (d.rate,)
    Distributions.cdf(d::DE, x::Real) =
        x <= 0 ? zero(x / 1) : -expm1(-d.rate * x)
    Distributions.logcdf(d::DE, x::Real) = log(cdf(d, x))
    Distributions.ccdf(d::DE, x::Real) = x <= 0 ? one(x / 1) : exp(-d.rate * x)
    Distributions.logccdf(d::DE, x::Real) = log(ccdf(d, x))
    Distributions.pdf(d::DE, x::Real) =
        x < 0 ? zero(x / 1) : d.rate * exp(-d.rate * x)
    Distributions.logpdf(d::DE, x::Real) = log(pdf(d, x))
    Base.minimum(::DE) = 0.0
    Base.maximum(::DE) = Inf

    for p in (0.01, 0.5, 0.99)
        @test _window_quantile(DE(0.5), p) ≈
            quantile(Exponential(2.0), p) rtol = 1.0e-8
    end

    d = convolved(Uniform(0.0, 1.0), DE(0.5); method = NumericSolver())
    ref = convolved(
        Uniform(0.0, 1.0), Exponential(2.0); method = NumericSolver()
    )
    for x in (0.5, 1.5, 4.0)
        @test cdf(d, x) ≈ cdf(ref, x) rtol = 1.0e-6
    end
end

@testitem "A duck type with its own quantile inverts through it, without a cdf" begin
    using Distributions, Test
    import ConvolvedDistributions: _window_quantile

    struct QuantileOnly{T}
        rate::T
    end
    Distributions.params(d::QuantileOnly) = (d.rate,)
    Distributions.quantile(d::QuantileOnly, p::Real) = -log1p(-p) / d.rate

    @test _window_quantile(QuantileOnly(0.5), 0.9) ≈
        quantile(Exponential(2.0), 0.9)

    # No `params` either: the duck type is used directly.
    struct BareQuantile end
    Distributions.quantile(::BareQuantile, p::Real) = 10p
    @test _window_quantile(BareQuantile(), 0.3) ≈ 3.0
end

@testitem "cdf_bracket_quantile inverts a cdf for bounded and unbounded supports" begin
    using Distributions, Test
    using ConvolvedDistributions: cdf_bracket_quantile

    # Both bounds finite, one bound finite (either side), neither finite.
    for (d, ps) in (
                (Uniform(1.0, 3.0), (0.0, 0.25, 0.5, 1.0)),
                (Gamma(2.0, 1.5), (0.01, 0.5, 0.99)),
                (Normal(-3.0, 2.0), (1.0e-6, 0.5, 1 - 1.0e-6)),
                (truncated(Normal(0.0, 1.0), upper = 1.0), (0.1, 0.5, 0.9)),
            ), p in ps
        @test cdf_bracket_quantile(d, p) ≈ quantile(d, p) atol = 1.0e-8
    end

    @test_throws DomainError cdf_bracket_quantile(Normal(), 1.5)
    @test_throws DomainError cdf_bracket_quantile(Normal(), -0.1)

    # A missing `cdf` method is an error, not a silent bound.
    struct NoCdf end
    @test_throws MethodError cdf_bracket_quantile(NoCdf(), 0.5)
end

@testitem "A MixtureModel component works under the NumericSolver, with ForwardDiff" begin
    using Distributions, ForwardDiff, Test

    # `primal_distribution` of a mixture needs EpiAwareADTools 0.2.5.
    mixture(a) = MixtureModel([Gamma(2.0, 1.0), Gamma(4.0, a)], [0.4, 0.6])
    ref_gamma = Gamma(3.0, 1.0)

    d = convolved(mixture(1.5), ref_gamma; method = NumericSolver())
    @test 0 < cdf(d, 6.0) < 1
    @test cdf(d, 80.0) ≈ 1 atol = 1.0e-6
    @test pdf(d, 6.0) > 0

    # The mixture's mass is a weighted sum of the two Gamma convolutions.
    d1 = convolved(Gamma(2.0, 1.0), ref_gamma; method = NumericSolver())
    d2 = convolved(Gamma(4.0, 1.5), ref_gamma; method = NumericSolver())
    @test cdf(d, 6.0) ≈ 0.4 * cdf(d1, 6.0) + 0.6 * cdf(d2, 6.0) atol = 1.0e-6

    # Gradients flow through the mixture parameter.
    f(a) = cdf(convolved(mixture(a), ref_gamma; method = NumericSolver()), 6.0)
    g = ForwardDiff.derivative(f, 1.5)
    @test isfinite(g)
    @test g ≈ (f(1.5 + 1.0e-6) - f(1.5 - 1.0e-6)) / 2.0e-6 rtol = 1.0e-4
end

@testitem "cdf_bracket_quantile upper tail uses the log survival function" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    for d in (Normal(1.0, 2.0), Gamma(2.0, 1.5), LogNormal(0.2, 0.7))
        for p in (0.1, 0.5, 0.9, 0.999)
            q = cdf_bracket_quantile(d, p; tail = :upper)
            @test q ≈ quantile(d, p) atol = 1.0e-8
        end
    end

    # Where `cdf` is within rounding of one, only the log survival function
    # resolves the quantile: the Exponential quantile is `-log1p(-p)`.
    p = 1 - 1.0e-12
    q = cdf_bracket_quantile(Exponential(1.0), p; tail = :upper)
    @test q ≈ -log1p(-p) rtol = 1.0e-10

    q0 = cdf_bracket_quantile(Uniform(1.0, 3.0), 0.0; tail = :upper)
    @test q0 ≈ 1.0 atol = 1.0e-9
    @test_throws DomainError cdf_bracket_quantile(Normal(), 1.5; tail = :upper)
    @test_throws DomainError cdf_bracket_quantile(
        Normal(), 0.5; tail = :logccdf
    )

    # A target of one is the upper end of the support, not a bracket artefact.
    for tail in (:lower, :upper)
        @test cdf_bracket_quantile(Normal(), 1.0; tail) == Inf
        @test cdf_bracket_quantile(Uniform(1.0, 3.0), 1.0; tail) == 3.0
    end
    @test cdf_bracket_quantile(Normal(), -Inf; tail = :logccdf) == Inf
    @test_throws ArgumentError cdf_bracket_quantile(
        Normal(), 0.5; tail = :middle
    )
end

@testitem "cdf_bracket_quantile resolves a deep-tail log survival" begin
    using Distributions
    using ConvolvedDistributions: cdf_bracket_quantile

    # Survival `exp(-100)` is far below where `-expm1(lp)` rounds to one.
    q = cdf_bracket_quantile(Exponential(1.0), -100.0; tail = :logccdf)
    @test q ≈ 100.0 rtol = 1.0e-10

    q = cdf_bracket_quantile(Normal(), -100.0; tail = :logccdf)
    @test q ≈ invlogccdf(Normal(), -100.0) atol = 1.0e-8

    # It agrees with the probability form where both resolve.
    p = 0.99
    @test cdf_bracket_quantile(Gamma(2.0, 1.5), log1p(-p); tail = :logccdf) ≈
        cdf_bracket_quantile(Gamma(2.0, 1.5), p; tail = :upper) atol = 1.0e-8
end

@testitem "Windows and panel breaks of a Float32 convolution are Float32" begin
    using Distributions, Test
    using ConvolvedDistributions: _window_quantile, _finite_window
    using ConvolvedDistributions: _panel_breaks, _cdf_point_window
    using ConvolvedDistributions: _pdf_point_window

    g = Gamma(2.0f0, 1.0f0)
    l = LogNormal(0.5f0, 0.5f0)
    n = Normal(1.0f0, 0.5f0)

    # The window quantile follows the parameter type of the law, in the bulk and
    # in the tail, where `1 - 1e-8` is not a `Float32`.
    for c in (g, l, n), p in (1.0e-8, 0.25, 0.5, 1 - 1.0e-8)
        @test @inferred(_window_quantile(c, p)) isa Float32
        @test isfinite(_window_quantile(c, p))
    end
    # The upper level is held at the largest `Float32` below one, so the
    # window trims about `eps(Float32) / 2` of mass rather than `1e-8`.
    @test _window_quantile(n, 1 - 1.0e-8) ≈
        quantile(Normal(1.0, 0.5), 1 - eps(Float32) / 2) rtol = 1.0e-5
    @test @inferred(_window_quantile(Gamma(2.0, 1.0), 0.5)) isa Float64

    # An unbounded Float32 window is finite and Float32.
    lo, hi = @inferred _finite_window(n, -Inf32, Inf32)
    @test lo isa Float32 && hi isa Float32
    @test isfinite(lo) && isfinite(hi) && lo < hi
    @test @inferred(_finite_window(n, 0.0f0, 1.0f0)) === (0.0f0, 1.0f0)

    # Per-point windows and panel breaks stay Float32 for a Float32 point.
    for (last_comp, rest) in ((l, g), (n, g))
        @test all(isa.(_cdf_point_window(last_comp, rest, 3.0f0), Float32))
        @test all(isa.(_pdf_point_window(last_comp, rest, 3.0f0), Float32))
    end
    lo, hi, _ = _cdf_point_window(l, g, 3.0f0)
    @test @inferred(_panel_breaks(l, lo, hi)) isa Vector{Float32}

    # A Float64 point or Float64 law keeps Float64 windows.
    @test all(isa.(_cdf_point_window(l, g, 3.0), Float64))
    w = _cdf_point_window(LogNormal(0.5, 0.5), Gamma(2.0, 1.0), 3.0f0)
    @test all(isa.(w, Float64))
    @test _panel_breaks(LogNormal(0.5, 0.5), 0.0, 5.0) isa Vector{Float64}
end

@testitem "A Float32 convolution agrees with Float64 to single precision" begin
    using Distributions, Test

    c32 = (Gamma(2.0f0, 1.0f0), LogNormal(0.5f0, 0.5f0))
    c64 = (Gamma(2.0, 1.0), LogNormal(0.5, 0.5))
    d32 = convolved(c32...; method = NumericSolver())
    d64 = convolved(c64...; method = NumericSolver())
    for x in (0.4f0, 1.0f0, 2.5f0, 6.0f0, 15.0f0)
        @test cdf(d32, x) isa Float32
        @test cdf(d32, x) ≈ cdf(d64, Float64(x)) rtol = 2.0e-4 atol = 1.0f-6
        @test pdf(d32, x) ≈ pdf(d64, Float64(x)) rtol = 2.0e-4 atol = 1.0f-6
    end
    # Three components: the nested convolution inside the integrand too.
    t32 = convolved(c32..., Gamma(3.0f0, 0.5f0); method = NumericSolver())
    t64 = convolved(c64..., Gamma(3.0, 0.5); method = NumericSolver())
    for x in (1.0f0, 4.0f0, 10.0f0)
        @test cdf(t32, x) isa Float32
        @test cdf(t32, x) ≈ cdf(t64, Float64(x)) rtol = 5.0e-4 atol = 1.0f-6
    end
end

@testitem "Difference, Product and Ratio windows of Float32 laws are Float32" begin
    using Distributions, Test
    using ConvolvedDistributions: _difference_window, _product_mass_window
    using ConvolvedDistributions: _product_pdf_window, _product_cdf_window
    using ConvolvedDistributions: _ratio_x_window, _ratio_y_branches

    g = Gamma(2.0f0, 1.0f0)
    g3 = Gamma(3.0f0, 1.0f0)
    n = Normal(1.0f0, 0.5f0)
    n2 = Normal(3.0f0, 0.5f0)
    z = 1.5f0

    dd = difference(g, g3; method = NumericSolver())
    @test all(isa.(@inferred(_difference_window(dd, Float32)), Float32))
    @test all(isa.(_difference_window(dd), Float64))

    pd = product(g, g3; method = NumericSolver())
    @test all(isa.(@inferred(_product_mass_window(pd, Float32)), Float32))
    @test all(isa.(@inferred(_product_pdf_window(pd, z)), Float32))
    @test all(isa.(@inferred(_product_cdf_window(pd, z)), Float32))
    @test all(isa.(_product_mass_window(pd), Float64))
    @test all(isa.(_product_pdf_window(pd, 1.5), Float64))

    rd = ratio(n, n2; method = NumericSolver())
    @test all(isa.(@inferred(_ratio_x_window(rd, Float32)), Float32))
    neg, pos = _ratio_y_branches(rd, Float32)
    @test all(isa.(neg, Float32)) && all(isa.(pos, Float32))
    @test all(isa.(_ratio_x_window(rd), Float64))
end

@testitem "Float32 difference, product and ratio agree with Float64" begin
    using Distributions, Test

    g32, g64 = Gamma(2.0f0, 1.0f0), Gamma(2.0, 1.0)
    h32, h64 = Gamma(3.0f0, 1.0f0), Gamma(3.0, 1.0)
    n32, n64 = Normal(1.0f0, 0.5f0), Normal(1.0, 0.5)
    m32, m64 = Normal(3.0f0, 0.5f0), Normal(3.0, 0.5)
    cases = (
        (
            difference(g32, h32; method = NumericSolver()),
            difference(g64, h64; method = NumericSolver()), (-2.0f0, 0.5f0),
        ),
        (
            product(g32, h32; method = NumericSolver()),
            product(g64, h64; method = NumericSolver()), (1.5f0, 6.0f0),
        ),
        (
            ratio(n32, m32; method = NumericSolver()),
            ratio(n64, m64; method = NumericSolver()), (0.2f0, 0.4f0),
        ),
    )
    for (d32, d64, xs) in cases, x in xs
        @test @inferred(cdf(d32, x)) isa Float32
        @test @inferred(pdf(d32, x)) isa Float32
        @test cdf(d32, x) ≈ cdf(d64, Float64(x)) rtol = 5.0e-4 atol = 1.0f-6
        @test pdf(d32, x) ≈ pdf(d64, Float64(x)) rtol = 5.0e-4 atol = 1.0f-6
    end
end

@testitem "The batched Float32 convolution stays Float32 end to end" begin
    using Distributions, Test
    using ConvolvedDistributions: _window_union, _cdf_point_window
    using ConvolvedDistributions: _convolved_quadrature_composite
    using ConvolvedDistributions: _convolution_cdf

    g = Gamma(2.0f0, 1.0f0)
    l = LogNormal(0.3f0, 0.5f0)
    d32 = convolved(g, l; method = NumericSolver())
    d64 = convolved(
        Gamma(2.0, 1.0), LogNormal(0.3, 0.5); method = NumericSolver()
    )
    x = Float32[0.4, 1.0, 2.5, 6.0, 15.0]

    @test @inferred(cdf(d32, x)) isa Vector{Float32}
    @test @inferred(pdf(d32, x)) isa Vector{Float32}
    @test cdf(d32, x) ≈ cdf(d64, Float64.(x)) rtol = 2.0e-4 atol = 1.0f-6
    @test pdf(d32, x) ≈ pdf(d64, Float64.(x)) rtol = 2.0e-4 atol = 1.0f-6
    # The batched and scalar paths agree to single precision.
    @test cdf(d32, x) ≈ map(xi -> cdf(d32, xi), x) rtol = 1.0f-4
    @test cdf(d64, Float64.(x)) isa Vector{Float64}
    @test cdf(d32, Float64.(x)) isa Vector{Float64}

    # The shared panel grid and its quadrature are Float32.
    wins = map(xi -> _cdf_point_window(l, g, xi), x)
    L, U = @inferred _window_union(wins)
    @test L isa Float32 && U isa Float32
    raw = @inferred _convolved_quadrature_composite(
        l, g, _convolution_cdf, x, wins, L, U
    )
    @test raw isa Vector{Float32}
end
