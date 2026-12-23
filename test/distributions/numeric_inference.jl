@testitem "single precision parts give a single precision answer" begin
    using Distributions

    single(d) = typeof(d).name.wrapper(Float32.(params(d))...)
    g, h, l = Gamma(2.0, 1.0), Gamma(3.0, 1.0), LogNormal(0.5, 0.5)
    u = Uniform(1.0, 2.0)
    method = NumericSolver()
    # The last law has a denominator that crosses zero.
    for (build, parts, xs) in (
            (convolved, (g, l), (0.4, 1.0, 2.5, 6.0, 15.0)),
            (convolved, (g, l, Gamma(3.0, 0.5)), (1.0, 4.0, 10.0)),
            (convolved, (u, g), (0.5, 2.5, Inf)),
            (convolved, (g, u), (0.5, 2.5, Inf)),
            (difference, (g, h), (-2.0, 0.5, 2.0)),
            (product, (g, h), (1.5, 2.0, 6.0)),
            (ratio, (g, h), (0.2, 2.0)),
            (ratio, (Normal(1.0, 0.5), Normal(3.0, 0.5)), (0.0, 0.2, 0.4)),
        )
        d32 = build(map(single, parts)...; method)
        d64 = build(parts...; method)
        for x in xs, f in (cdf, pdf, logcdf, logpdf)
            value = @inferred f(d32, Float32(x))
            @test value isa Float32
            exact = f(d64, x)
            @test value == exact ||
                isapprox(value, exact; rtol = 5.0e-4, atol = 1.0e-6)
        end
        # A `Float64` law or point gives a `Float64`.
        @test @inferred(cdf(d64, 2.0f0)) isa Float64
        @test @inferred(cdf(d32, 2.0)) isa Float64

        build === convolved || continue
        batch = Float32.(collect(xs))
        for f in (cdf, pdf)
            @test @inferred(f(d32, batch)) isa Vector{Float32}
            @test f(d32, batch) ≈ map(x -> f(d32, x), batch) rtol = 1.0e-4
        end
        @test cdf(d64, Float64.(batch)) isa Vector{Float64}
        @test cdf(d32, Float64.(batch)) isa Vector{Float64}
    end
end

@testitem "the window of a part that lacks some methods" begin
    using Distributions
    using ConvolvedDistributions: _window_quantile

    # Only a `cdf`, with or without the ends of the support. The bound comes
    # from a search.
    struct OnlyCdf{D}
        law::D
    end
    Distributions.cdf(d::OnlyCdf, x::Real) = cdf(d.law, x)
    Base.minimum(::OnlyCdf{<:Gamma}) = 0.0
    Base.maximum(::OnlyCdf{<:Gamma}) = Inf
    for law in (Gamma(2.0, 1.0), Normal(3.0, 2.0)),
            p in (1.0e-8, 0.01, 0.5, 0.99, 1 - 1.0e-8)
        q = _window_quantile(OnlyCdf(law), p)
        @test q ≈ quantile(law, p) rtol = 1.0e-8
    end

    # A `cdf` that changes type at one.
    struct UnstableCdf end
    centred = Normal(1.0, 1.0)
    Distributions.cdf(::UnstableCdf, x::Real) =
        x < 1 ? Float32(cdf(centred, x)) : cdf(centred, x)
    @test _window_quantile(UnstableCdf(), 0.9) ≈ quantile(centred, 0.9) atol =
        1.0e-4

    # Only a `quantile`, with parameters and without.
    struct OnlyQuantile
        rate::Float64
    end
    Distributions.params(d::OnlyQuantile) = (d.rate,)
    Distributions.quantile(d::OnlyQuantile, p::Real) = -log1p(-p) / d.rate
    @test _window_quantile(OnlyQuantile(0.5), 0.9) ≈
        quantile(Exponential(2.0), 0.9)
    struct BareQuantile end
    Distributions.quantile(::BareQuantile, p::Real) = 10p
    @test _window_quantile(BareQuantile(), 0.3) ≈ 3.0

    @test_throws ArgumentError _window_quantile(Gamma(2.0, 1.5), NaN)
end

@testitem "a part with no quantile can be integrated over" begin
    using Distributions
    using ConvolvedDistributions: _window_quantile

    struct NoQuantile
        scale::Float64
    end
    same(d::NoQuantile) = Exponential(d.scale)
    for f in (:cdf, :logcdf, :ccdf, :logccdf, :pdf, :logpdf)
        @eval Distributions.$f(d::NoQuantile, x::Real) = $f(same(d), x)
    end
    # `params` lets the part be rebuilt, which leads on to a `quantile` that is
    # not there.
    struct NoQuantileNorParams
        law::Gamma{Float64}
    end
    Distributions.params(d::NoQuantile) = (d.scale,)
    for f in (:cdf, :pdf, :logpdf)
        @eval Distributions.$f(d::NoQuantileNorParams, x::Real) = $f(d.law, x)
    end
    for T in (NoQuantile, NoQuantileNorParams)
        @eval Base.minimum(::$T) = 0.0
        @eval Base.maximum(::$T) = Inf
    end

    method = NumericSolver()
    gamma = Gamma(2.0, 1.0)
    for (part, law) in (
                (NoQuantile(2.0), Exponential(2.0)),
                (NoQuantileNorParams(gamma), gamma),
            ), other in (Uniform(0.0, 1.0), LogNormal(0.5, 0.5))
        for p in (0.01, 0.5, 0.99)
            @test _window_quantile(part, p) ≈ quantile(law, p) rtol = 1.0e-8
        end
        d, exact = convolved(other, part; method), convolved(other, law; method)
        for x in (0.5, 1.5, 4.0, 8.0)
            @test cdf(d, x) ≈ cdf(exact, x) rtol = 1.0e-6
            @test pdf(d, x) ≈ pdf(exact, x) rtol = 1.0e-6
        end
    end
end

@testitem "a MixtureModel can be a part" begin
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

@testitem "The quadrature mesh of Float32 laws is Float32" begin
    using Distributions, Test
    using ConvolvedDistributions: _window_quantile, _mesh_points, _law_points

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

    @test all(isa.(@inferred(_mesh_points(g, Float32)), Float32))
    for law in (
            convolved(l, g), difference(l, g), product(l, g), ratio(n, l),
        )
        @test all(isa.(@inferred(_law_points(law, Float32)).c, Float32))
        # A Float64 point or law keeps a Float64 mesh.
        @test all(isa.(_law_points(law, Float64).c, Float64))
    end
    mixed_widths = convolved(l, Gamma(2.0, 1.0))
    @test all(isa.(_law_points(mixed_widths, Float32).c, Float64))
end
