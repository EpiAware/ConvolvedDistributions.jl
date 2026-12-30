# What only a sum does. What every combination does is in `members.jl`.

@testitem "a sum is built from two or more laws" begin
    using ConvolvedDistributions: Convolved
    using Distributions

    a, b, c = Gamma(2.0, 1.0), LogNormal(1.5, 0.5), Normal(0.0, 1.0)
    @test components(convolved(a, b)) == (a, b)
    @test components(convolved([a, b, c])) == (a, b, c)
    @test components(convolved((a, c))) == (a, c)
    @test_throws ArgumentError convolved([a])
    @test_throws ArgumentError convolved((a,))

    # The type itself takes one part, as splitting a longer sum leaves one.
    @test Convolved((a,)) isa Convolved
    @test_throws ArgumentError Convolved(())
    @test_throws ArgumentError Convolved((a, 1.0))
end

@testitem "a sum of one law is that law" begin
    using ConvolvedDistributions: Convolved, _maybe_analytic
    using Distributions

    for (law, xs) in ((Normal(1.0, 2.0), [-1.0, 1.0, 3.0]), (Poisson(2.0), 0:5))
        d = Convolved((law,); method = NumericSolver())
        @test _maybe_analytic(d) === nothing
        @test Distributions.value_support(typeof(d)) ===
            Distributions.value_support(typeof(law))
        for f in (pdf, cdf)
            @test f(d, xs) == f.(law, xs)
            @test f.(d, xs) == f.(law, xs)
        end
        for f in (logpdf, logcdf)
            @test f.(d, xs) ≈ f.(law, xs) atol = 1.0e-12
        end
        @test logpdf(d, xs) ≈ logpdf.(law, xs) atol = 1.0e-12
    end
end

@testitem "a batch of points gives what each point gives" begin
    using Distributions, ForwardDiff

    # A law with no `eltype`, which `Base` then gives as `Any`.
    struct NoEltype end
    for f in (:pdf, :logpdf, :cdf, :quantile)
        @eval Distributions.$f(::NoEltype, x::Real) = $f(Gamma(2.0, 1.0), x)
    end
    Base.minimum(::NoEltype) = 0.0
    Base.maximum(::NoEltype) = Inf

    x, y = Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    three = convolved(x, Gamma(1.5, 2.0), y; method = NumericSolver())
    for (d, xs) in (
                (convolved(x, y), collect(0.5:0.5:20.0)),
                (three, [2.0, 6.0, 15.0]),
                (three, Real[2, 6.0]),
                (convolved(NoEltype(), y), [0.5, 2.0, 6.0]),
                (convolved(Uniform(), NoEltype()), [0.5, 2.0, 6.0]),
                # A part with no lower end, and a closed form.
                (convolved(x, Normal(0.0, 1.0)), [-1.0, 0.5, 2.0, 4.0]),
                (convolved(Normal(0.0, 1.0), Normal(1.0, 2.0)), [1.0, 3.5]),
            ), f in (pdf, logpdf, cdf)
        @test f(d, xs) ≈ f.(d, xs) rtol = 1.0e-13
    end

    # The gradient in the parameters, with the fitted part in each place, and
    # in the points.
    first_part(θ) = convolved(Gamma(θ[1], θ[2]), y)
    last_part(θ) = convolved(y, Gamma(θ[1], θ[2]))
    each(f, d, xs) = sum(x -> f(d, x), xs)
    θ, few, many = [2.0, 1.0], [1.0, 2.0, 3.0], collect(0.5:0.5:8.0)
    for f in (pdf, logpdf, cdf), law in (first_part, last_part)
        batch(xs) = ForwardDiff.gradient(θ -> sum(f(law(θ), xs)), θ)
        single(xs) = ForwardDiff.gradient(θ -> each(f, law(θ), xs), θ)
        @test batch(few) ≈ single(few) rtol = 1.0e-10
        @test batch(many) ≈ single(many) rtol = 1.0e-10
    end
    d = convolved(x, y)
    for f in (pdf, logpdf, cdf)
        batch = ForwardDiff.gradient(z -> sum(f(d, z)), few)
        single = ForwardDiff.gradient(z -> each(f, d, z), few)
        @test batch ≈ single rtol = 1.0e-8
    end
end

@testitem "every quantity takes a batch for every combination" begin
    using Distributions

    x, y = Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    laws = (
        convolved(x, y), difference(x, y), product(x, y), ratio(x, y),
        compound(Poisson(3.0), x),
    )
    points = [0.5, 2.0, 6.0]
    for d in laws, f in (pdf, logpdf, cdf, logcdf, ccdf, logccdf)
        @test (@inferred f(d, points)) ≈ map(z -> f(d, z), points) rtol =
            1.0e-13
        @test f(d, 1:3) ≈ f(d, [1.0, 2.0, 3.0])
        @test isempty(f(d, Float64[]))
        @test parentmodule(which(f, typeof((d, points)))) ===
            ConvolvedDistributions
    end
end

@testitem "the density agrees with simulation" begin
    using Distributions, Random, Statistics

    x, y = Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    d = convolved(x, y)
    rng = MersenneTwister(123)
    draws = [rand(rng, x) + rand(rng, y) for _ in 1:4_000_000]
    h = 0.05
    for z in (2.0, 3.0, 5.0)
        near = mean(z - h .< draws .<= z + h) / 2h
        @test pdf(d, z) ≈ near rtol = 2.0e-2
    end
end

@testitem "a sum inside a sum" begin
    using Distributions

    # The part integrated over is itself a sum, with no ends to its support.
    inner = convolved(Normal(1.0, 2.0), Normal(0.5, 1.5))
    d = convolved(Normal(0.0, 1.0), inner; method = NumericSolver())
    law = Normal(1.5, sqrt(7.25))
    for x in (-2.0, 0.0, 1.5, 4.0)
        @test cdf(d, x) ≈ cdf(law, x) atol = 1.0e-5
        @test pdf(d, x) ≈ pdf(law, x) atol = 1.0e-5
    end
end

@testitem "a part whose quantile fails gets a finite window" begin
    # An extreme parameter (e.g. a Gamma shape of `1e32`, the kind a
    # sampler can propose during warm-up before it has found the typical
    # set) makes `quantile` throw a `DomainError` deep inside
    # `SpecialFunctions`/`StatsFuns`, for `p` on either side of 0.5.
    using ConvolvedDistributions: _window_quantile
    using Distributions

    comp = Gamma(1.0097410503568854e32, 1.009741050356885e32)
    @test_throws DomainError quantile(comp, 0.3)
    @test_throws DomainError quantile(comp, 0.7)

    @test _window_quantile(comp, 0.3) == -1.0e100
    @test _window_quantile(comp, 0.7) == 1.0e100

    # A non-`DomainError` failure is not silently converted to a
    # sentinel; it propagates.
    @test_throws ArgumentError _window_quantile(Gamma(2.0, 1.5), NaN)
end

@testitem "extreme parameters give no NaN" begin
    using Distributions

    for comp in (
            Gamma(1.0097410503568854e32, 1.009741050356885e32),
            Gamma(5.363748528908569e195, 1.0),
        )
        d = convolved(Uniform(0.0, 1.0), comp; method = NumericSolver())
        for x in (0.5, 1.0, 5.0, 100.0, 1.0e10)
            # `pdf`/`cdf` at these `x` are legitimately (near-)zero, deep
            # in the component's extreme left tail, so `logpdf` is `-Inf`
            # there -- exactly the "sampler can reject" contract this
            # test wants. `!isnan`, not `isfinite`, is the right pin.
            @test !isnan(cdf(d, x))
            @test !isnan(pdf(d, x))
            @test !isnan(logpdf(d, x))
        end
    end
end

@testitem "counts with a closed form, and the same by adding up" begin
    using ConvolvedDistributions: evaluation_path, is_exact
    using ConvolvedDistributions.TestUtils: test_analytic_skips_quadrature
    using Distributions

    for (parts, law) in (
            ((Poisson(3.0), Poisson(2.0)), Poisson(5.0)),
            ((Binomial(4, 0.3), Binomial(5, 0.3)), Binomial(9, 0.3)),
            (
                (NegativeBinomial(5, 0.5), NegativeBinomial(3, 0.5)),
                NegativeBinomial(8, 0.5),
            ),
        )
        d = convolved(parts...)
        @test evaluation_path(d) === :analytic
        test_analytic_skips_quadrature(d; x = 4)
        numeric = convolved(parts...; method = NumericSolver())
        @test evaluation_path(numeric) === :numeric
        @test is_exact(numeric)
        for k in 0:9
            @test pdf(d, k) ≈ pdf(law, k) rtol = 1.0e-12
            @test pdf(numeric, k) ≈ pdf(law, k) atol = 1.0e-12
            @test cdf(numeric, k) ≈ cdf(law, k) atol = 1.0e-12
        end
    end

    @test pdf(convolved(Poisson(3.0), Poisson(2.0)), 4) == pdf(Poisson(5.0), 4)

    # Unequal probabilities have no closed form, but the sum is still exact.
    x, y = Binomial(4, 0.3), Binomial(5, 0.4)
    d = convolved(x, y)
    @test evaluation_path(d) === :numeric
    @test is_exact(d)
    @test pdf(d, 6) ≈ sum(k -> pdf(x, k) * pdf(y, 6 - k), 0:6)
end

@testitem "a law added to itself has a closed form in many families" begin
    using Distributions

    for (law, k, total) in (
            (Gamma(2.0, 1.5), 5, Gamma(10.0, 1.5)),
            (Poisson(1.5), 4, Poisson(6.0)),
            (Exponential(2.0), 3, Gamma(3, 2.0)),
            (Normal(1.0, 2.0), 3, Normal(3.0, sqrt(3) * 2.0)),
            (Binomial(5, 0.3), 4, Binomial(20, 0.3)),
            (NegativeBinomial(3, 0.4), 2, NegativeBinomial(6.0, 0.4)),
        )
        @test convolved(law, k) == total
    end

    # It is found without building the parts.
    law = Gamma(2.0, 1.5)
    @test convolved(law, 1_000_000) == Gamma(2_000_000.0, 1.5)
    @test (@allocated convolved(law, 1_000_000)) < 1000
end

@testitem "a part that is not a Distribution, integrated over with no upper end" begin
    using ConvolvedDistributions: Convolved, _window_quantile
    using Distributions

    struct DuckExponential
        rate::Float64
    end
    same_law(d::DuckExponential) = Exponential(1 / d.rate)
    for f in (:logpdf, :pdf, :cdf, :ccdf, :logcdf, :logccdf, :quantile)
        @eval Distributions.$f(d::DuckExponential, x::Real) = $f(same_law(d), x)
    end
    for f in (:minimum, :maximum, :mean, :var)
        @eval Distributions.$f(d::DuckExponential) = $f(same_law(d))
    end
    Distributions.params(d::DuckExponential) = (d.rate,)
    Base.eltype(::Type{DuckExponential}) = Float64

    duck, x = DuckExponential(1.5), Normal(0.5, 1.0)
    # A vector of parts of different kinds is a `Vector{Any}`.
    for d in (convolved(x, duck), convolved(Any[x, duck]))
        same = convolved(x, same_law(duck))
        for f in (pdf, cdf, logpdf)
            @test f(d, 2.5) ≈ f(same, 2.5) rtol = 1.0e-6
        end
    end
    @test isfinite(_window_quantile(duck, 1.0e-8))

    # A number is not a part, but a whole number asks for that many.
    @test_throws ArgumentError convolved(duck, 1.0)
    @test_throws ArgumentError convolved(Gamma(2.0, 1.0), 2.0)
    @test convolved(Gamma(2.0, 1.0), 2) == Gamma(4.0, 1.0)

    # A part is only asked for a method when a quantity needs it.
    struct LogDensityOnly end
    Distributions.logpdf(::LogDensityOnly, x::Real) = logpdf(Normal(), x)
    thin = convolved(LogDensityOnly(), Gamma(2.0, 1.0))
    @test thin isa Convolved
    @test_throws MethodError pdf(thin, 1.0)
end

@testitem "test_component_interface tells required methods from optional ones" begin
    using Distributions, Random, Test
    using ConvolvedDistributions.TestUtils: test_component_interface,
        _has_component_method

    # Implements the required tier only: no `mean`, `var`, `rand`,
    # `quantile`, `params` or `eltype`. Usable until a quantity asks for
    # one, and continuous by default without `eltype`.
    struct BareDuck end
    Distributions.logpdf(::BareDuck, x::Real) = 0.0 <= x <= 1.0 ? 0.0 : -Inf
    Distributions.pdf(::BareDuck, x::Real) = 0.0 <= x <= 1.0 ? 1.0 : 0.0
    Distributions.minimum(::BareDuck) = 0.0
    Distributions.maximum(::BareDuck) = 1.0

    # The optional tier warns rather than failing, so the testset still
    # passes while naming what is missing. The `strict = true` promotion
    # is covered by the duck-typed testitem (passing) and the
    # `Base.eltype` testitem (failing).
    #
    # Matched in exact mode, so this pins one warning per missing method
    # and no more. Under `:any` six identical `(:warn,)` patterns would
    # all match a single record and prove only that something warned.
    res = @test_logs(
        (:warn, r"no `mean` method"),
        (:warn, r"no `var` method"),
        (:warn, r"no `rand` method"),
        (:warn, r"no `quantile` method"),
        (:warn, r"no `params` method"),
        (:warn, r"does not define `Base.eltype`"),
        test_component_interface(BareDuck(); x = 0.5)
    )
    @test res isa Test.AbstractTestSet

    # The verifier's own view of the leaf, which is what drives those
    # warnings. `minimum`, `maximum`, `mean`, `var`, `rand` and
    # `quantile` all have an `Any`-accepting generic in Base or
    # Statistics, so a method counts only when it is more specific than
    # that fallback.
    bare = f -> _has_component_method(f, BareDuck)
    @test all(bare, (:logpdf, :pdf, :minimum, :maximum))
    @test !any(bare, (:mean, :var, :rand, :quantile, :params))
    @test !any(bare, (:cdf, :ccdf, :logcdf, :logccdf))

    # A struct defining nothing implements nothing, so the required tier
    # fails on it rather than passing vacuously.
    struct DefinesNothing end
    every = (
        :logpdf, :pdf, :minimum, :maximum, :mean, :var, :rand, :quantile,
        :params, :cdf, :ccdf, :logcdf, :logccdf,
    )
    @test !any(f -> _has_component_method(f, DefinesNothing), every)

    # A real distribution answers true across the same list, so the
    # check is not merely refusing everything.
    @test all(f -> _has_component_method(f, Gamma{Float64}), every)
end

@testitem "a duck-typed component's support comes from Base.eltype" begin
    using Distributions, Test
    const CD = ConvolvedDistributions

    # Two identical Poisson leaves, differing only in whether they
    # declare `Base.eltype`.
    struct SilentDuckPoisson end
    Distributions.logpdf(::SilentDuckPoisson, x::Real) =
        logpdf(Poisson(3.0), x)
    Distributions.pdf(::SilentDuckPoisson, x::Real) = pdf(Poisson(3.0), x)
    Distributions.minimum(::SilentDuckPoisson) = 0
    Distributions.maximum(::SilentDuckPoisson) = Inf

    struct LatticeDuckPoisson end
    Distributions.logpdf(::LatticeDuckPoisson, x::Real) =
        logpdf(Poisson(3.0), x)
    Distributions.pdf(::LatticeDuckPoisson, x::Real) = pdf(Poisson(3.0), x)
    Distributions.minimum(::LatticeDuckPoisson) = 0
    Distributions.maximum(::LatticeDuckPoisson) = Inf
    Base.eltype(::Type{LatticeDuckPoisson}) = Int

    # Base's `eltype` fallback is `Any`, which reads as continuous.
    @test Base.eltype(SilentDuckPoisson) === Any
    @test CD.support_kind(SilentDuckPoisson) === Continuous
    @test CD.support_kind(LatticeDuckPoisson) === Discrete

    # The declared leaf types the combination `Discrete` and takes the
    # exact lattice fold, matching the closed-form Poisson sum.
    d = convolved(LatticeDuckPoisson(), Poisson(2.0))
    @test Distributions.value_support(typeof(d)) === Discrete
    @test CD.is_exact(d)
    for k in 0:8
        @test pdf(d, k) ≈ pdf(Poisson(5.0), k) rtol = 1.0e-10
    end

    # The silent leaf types `Continuous`, so the pair would be integrated
    # by quadrature, which cannot see the real `Poisson`'s comb of point
    # masses: the public constructor refuses it rather than returning a
    # density of zero.
    d_silent = CD.Convolved((SilentDuckPoisson(), Poisson(2.0)))
    @test Distributions.value_support(typeof(d_silent)) === Continuous
    @test_throws ArgumentError convolved(SilentDuckPoisson(), Poisson(2.0))

    # The verifier names the gap rather than leaving it to be found in
    # the answers.
    @test_logs(
        (:warn, r"Base.eltype"), match_mode = :any,
        CD.TestUtils.test_component_interface(SilentDuckPoisson(); x = 3.0)
    )

    # `strict = true` promotes that warning to a failure. Asserting it
    # needs the failure counted rather than reported, so the verifier
    # runs inside a testset type that keeps results and reports none. A
    # plain `@testset` nested inside one of these inherits the type,
    # which is how the verifier's own testset is captured.
    struct Recorder <: Test.AbstractTestSet
        description::String
        results::Vector{Any}
    end
    Recorder(description::AbstractString) = Recorder(description, [])
    Test.record(ts::Recorder, res) = (push!(ts.results, res); res)
    function Test.finish(ts::Recorder)
        parent = Test.get_testset()
        parent isa Recorder && Test.record(parent, ts)
        return ts
    end
    nfails(::Test.Fail) = 1
    nfails(::Test.Result) = 0
    nfails(ts::Recorder) = sum(nfails, ts.results; init = 0)

    function strict_failures(c)
        return nfails(
            @testset Recorder "capture" begin
                CD.TestUtils.test_component_interface(
                    c; x = 3.0, strict = true
                )
            end
        )
    end

    # The two leaves are identical apart from `Base.eltype`, so the one
    # extra failure is the `eltype` check.
    @test strict_failures(SilentDuckPoisson()) ==
        strict_failures(LatticeDuckPoisson()) + 1
end

@testitem "partype of a combination carries its components' parameter type" begin
    using ConvolvedDistributions, Distributions, ForwardDiff, Test

    D = ForwardDiff.Dual{Nothing, Float64, 1}
    dual(x) = ForwardDiff.Dual{Nothing}(x, 1.0)
    g = Gamma(dual(2.0), 1.0)
    ln = LogNormal(0.3, 0.5)

    @test partype(convolved(Gamma(2.0, 1.0), ln)) === Float64
    @test partype(convolved(g, ln)) === D
    @test partype(difference(g, ln)) === D
    @test partype(product(g, ln)) === D
    @test partype(ratio(g, ln)) === D
    @test partype(compound(Poisson(2.0), g)) === D
    @test @inferred(partype(convolved(g, ln))) === D

    # A uniform-window mass of a delay with `Dual` parameters keeps the
    # tangent, at an observation of 0 and at a positive one.
    f(θ, x) = begin
        c = convolved(Gamma(θ[1], 1.0), LogNormal(θ[2], 0.5))
        ConvolvedDistributions.uniform_window_cdf(
            c, Uniform(0.0, 1.0), x,
            t -> ConvolvedDistributions.gl_integrate(
                u -> u * pdf(c, u), zero(t), t
            )
        )
    end
    θ = [2.0, 0.3]
    for x in (0.0, 0.5, 3.0)
        grad = ForwardDiff.gradient(p -> f(p, x), θ)
        h = 1.0e-6
        fd = [
            (f([θ[1] + h, θ[2]], x) - f([θ[1] - h, θ[2]], x)) / 2h,
            (f([θ[1], θ[2] + h], x) - f([θ[1], θ[2] - h], x)) / 2h,
        ]
        @test grad ≈ fd atol = 1.0e-6
    end
end

@testitem "A nested Convolved matches its flat equivalent" begin
    using Distributions

    a, b, c = Gamma(2.0, 1.0), LogNormal(1.0, 0.5), Exponential(2.0)
    nested = convolved(convolved(a, b), c)
    flat = convolved(a, b, c)
    @test mean(nested) ≈ mean(flat)
    for x in (1.0, 5.0, 8.0, 20.0)
        @test pdf(nested, x) ≈ pdf(flat, x) rtol = 1.0e-6
        @test cdf(nested, x) ≈ cdf(flat, x) rtol = 1.0e-6
    end
end

@testitem "a vector of points of a closed form does not allocate at each" begin
    using Distributions

    function used(d, xs)
        logpdf(d, xs)
        return @allocated logpdf(d, xs)
    end
    d = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
    few, many = collect(range(0.0, 5.0, 10)), collect(range(0.0, 5.0, 1010))
    # Eight bytes a point for the result, and a little for the larger array.
    @test used(d, many) - used(d, few) < 1000 * 8 + 200
end

@testitem "tails of a sum at a vector of points match each point" begin
    using ConvolvedDistributions: ExponentiallyTilted
    using Distributions

    window = Uniform(0.0, 1.0)
    points = [-1.0, 0.0, 0.3, 1.0, 1.0, 2.5, 7.0, 60.0, Inf]
    sums = (
        # A method for a vector, and none as the mean is infinite.
        convolved(Gamma(2.0, 1.5), window),
        convolved(window, Weibull(1.5, 3.0)),
        convolved(truncated(LogNormal(1.5, 0.7); upper = 10.0), window),
        convolved(InverseGamma(0.8, 3.0), window),
        # A method for one point.
        convolved(MixtureModel([Gamma(2.0, 1.0), Gamma(4.0, 1.0)]), window),
        convolved(Gamma(2.0, 1.5), ExponentiallyTilted(0.0, 1.0, 0.2)),
        # A closed form, quadrature, Fourier and counts.
        convolved(Normal(), Normal(1.0, 2.0)),
        convolved(Gamma(2.0, 1.0), LogNormal(1.0, 0.5)),
        convolved(Gamma(2.0, 1.0), window; method = NumericSolver()),
        convolved(Gamma(2.0, 1.0), LogNormal(); method = FourierSolver()),
        convolved(Poisson(2.0), Binomial(5, 0.3)),
    )
    for d in sums, f in (ccdf, logcdf, logccdf)
        @test isequal(f(d, points), [f(d, x) for x in points])
        @test isempty(f(d, Float64[]))
    end
end
