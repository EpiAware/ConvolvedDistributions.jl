# Tests for the solver-method dispatch mechanism itself (#77/#92), not
# the specific analytic pairs it hosts (see uniform_window.jl). Mirrors
# CensoredDistributions' `test/censoring/primarycensored_cdf.jl`; its
# "Solver is actually used" testset (proving a custom solver payload
# reaches quadrature) has no equivalent here, since `NumericSolver`
# rejects any non-default payload at construction (S4.5) rather than
# threading one through -- "Force numerical method" below is the
# closest analogue, proving the numeric path is reached and differs
# from the analytic sentinel value.

@testitem "Convolved cdf dispatch" begin
    using ConvolvedDistributions: convolved_cdf, Convolved, AnalyticalSolver,
        NumericSolver, AbstractSolverMethod
    using Distributions

    struct DispatchTestDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::DispatchTestDelay) = 0.0
    Base.maximum(::DispatchTestDelay) = Inf
    Distributions.cdf(::DispatchTestDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::DispatchTestDelay, x::Real) = exp(-x)

    # A downstream analytic pair is just a method on a two-element tuple
    # TYPE (review A, #80) -- no registration call, plain dispatch picks
    # it up over the generic `Tuple` fallback.
    analytic_called = Ref(false)
    function ConvolvedDistributions.convolved_cdf(
            ::Convolved, ::Tuple{DispatchTestDelay, Uniform}, x::Real,
            ::AnalyticalSolver
        )
        analytic_called[] = true
        return 0.12345
    end
    # Mirrored order (S1.5): dispatch never swaps arguments itself, so a
    # downstream method for one order needs its mirror defined too.
    function ConvolvedDistributions.convolved_cdf(
            d::Convolved, components::Tuple{Uniform, DispatchTestDelay},
            x::Real, m::AnalyticalSolver
        )
        return ConvolvedDistributions.convolved_cdf(
            d, reverse(components), x, m
        )
    end

    @testset "Dispatch to analytical method" begin
        analytic_called[] = false
        d = convolved(DispatchTestDelay(), Uniform(0.0, 1.0))
        @test cdf(d, 2.0) == 0.12345
        @test analytic_called[]
    end

    @testset "Force numerical method" begin
        analytic_called[] = false
        d = convolved(
            DispatchTestDelay(), Uniform(0.0, 1.0); method = NumericSolver()
        )
        result = cdf(d, 2.0)
        @test !analytic_called[]
        @test result != 0.12345
        @test 0 < result < 1
    end

    @testset "Fallback for unsupported distributions" begin
        # No `convolved_cdf` method for Exponential + Exponential (unequal
        # rate), so this falls through the `AnalyticalSolver` generic to
        # quadrature.
        d = convolved(Exponential(2.0), Exponential(3.0))
        result = cdf(d, 2.0)
        @test 0 < result < 1
    end

    @testset "Unknown solver type errors" begin
        struct BrokenMethod <: AbstractSolverMethod end
        d = Convolved(
            (Gamma(2.0, 1.0), Uniform(0.0, 1.0));
            method = BrokenMethod()
        )
        @test_throws ErrorException convolved_cdf(
            d, (Gamma(2.0, 1.0), Uniform(0.0, 1.0)), 1.0, BrokenMethod()
        )
    end

    @testset "Reversed component order" begin
        # Resolved by the mirrored method above, at compile time --
        # no runtime route lookup.
        forward = convolved(DispatchTestDelay(), Uniform(0.0, 1.0))
        reversed = convolved(Uniform(0.0, 1.0), DispatchTestDelay())
        @test cdf(reversed, 2.0) == cdf(forward, 2.0) == 0.12345
    end
end

@testitem "Unknown solver type errors for every convolved_* generic" begin
    # "Convolved cdf dispatch" above pins this for the scalar cdf arm only.
    # Every convolved_* generic shares the same skeleton (a plain `error`
    # for a solver type that is neither `AnalyticalSolver` nor
    # `NumericSolver`), including the scalar/vector-`x` pairs and the two
    # quantities with no evaluation point (`quantile`, `minimum`) -- this
    # exercises all of them so the shared skeleton shape stays proven for
    # every quantity, not just `cdf`.
    using ConvolvedDistributions: convolved_cdf, convolved_logcdf,
        convolved_ccdf, convolved_logccdf,
        convolved_pdf, convolved_logpdf,
        convolved_quantile, convolved_minimum,
        Convolved, AbstractSolverMethod
    using Distributions

    struct BrokenMethod <: AbstractSolverMethod end

    components = (Gamma(2.0, 1.0), Uniform(0.0, 1.0))
    d = Convolved(components; method = BrokenMethod())
    xs = [1.0, 2.0]

    @test_throws ErrorException convolved_cdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_cdf(
        d, components, xs, BrokenMethod()
    )
    @test_throws ErrorException convolved_logcdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_ccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_logccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_pdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_pdf(
        d, components, xs, BrokenMethod()
    )
    @test_throws ErrorException convolved_logpdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException convolved_logpdf(
        d, components, xs, BrokenMethod()
    )
    @test_throws ErrorException convolved_quantile(
        d, components, 0.5, BrokenMethod()
    )
    @test_throws ErrorException convolved_minimum(
        d, components, BrokenMethod()
    )
end

@testitem "Analytic collapse works for any component count (review A)" begin
    using ConvolvedDistributions: evaluation_path
    using Distributions

    # Three components, no arm restricted to exactly two: the two
    # equal-scale Gammas are not adjacent, so this exercises the
    # any-pair search, not just a left-to-right adjacent fold.
    d = convolved(Gamma(2.0, 1.5), Normal(0.0, 1.0), Gamma(3.0, 1.5))
    ref_gammas = convolve(Gamma(2.0, 1.5), Gamma(3.0, 1.5))
    ref = convolved(ref_gammas, Normal(0.0, 1.0); method = NumericSolver())
    for x in (0.5, 2.0, 5.0)
        @test cdf(d, x) ≈ cdf(ref, x)
        @test pdf(d, x) ≈ pdf(ref, x)
    end
    # Collapsing to two components (one analytic, one raw) rather than
    # falling straight to three-way quadrature is not fully analytic
    # (the Gamma/Normal pair itself has no closed form), so this reports
    # :numeric, matching the reduced quadrature `cdf` actually runs.
    @test evaluation_path(d) === :numeric

    # Four equal-scale Gammas, scrambled: every pair collapses, so the
    # fold reduces all the way to one distribution regardless of which
    # pair it happens to pick first, and reports :analytic.
    d4 = convolved(
        Gamma(1.0, 1.5), Gamma(3.0, 1.5), Gamma(2.0, 1.5), Gamma(4.0, 1.5)
    )
    @test evaluation_path(d4) === :analytic
end

@testitem "evaluation_path covers every quantity's route check" begin
    # #92's per-quantity route check (`_resolve_closed_form`, resolved
    # once at construction -- review B) is only ever exercised through
    # `evaluation_path`'s default `(pdf, cdf)` or an explicit `cdf`/`pdf`
    # elsewhere in the suite, so the `logcdf`/`ccdf`/`logccdf`/`logpdf`
    # entries go untouched without this.
    #
    # The uniform-window pair (Gamma + Uniform) registers a pair-specific
    # closed form for every quantity -- `pdf`/`logpdf`/`cdf` and also
    # `logcdf`/`ccdf`/`logccdf` -- so `:analytic` is the correct answer
    # across the board for this pair.
    using ConvolvedDistributions: evaluation_path
    using Distributions

    analytic = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
    numeric = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))

    @test evaluation_path(analytic, logpdf) === :analytic
    for f in (logcdf, ccdf, logccdf, logpdf)
        @test evaluation_path(numeric, f) === :numeric
    end
    for f in (logcdf, ccdf, logccdf)
        @test evaluation_path(analytic, f) === :analytic
    end
end

@testitem "_more_specific_pair_method caches by type, not component values" begin
    # The answer depends only on TYPES, never on the component's runtime
    # parameter values -- two `Gamma`/`Uniform` pairs with different
    # parameters must resolve identically, and a cache warmed by one pair
    # must not leak into an unrelated type combination.
    using ConvolvedDistributions: _more_specific_pair_method, convolved_pdf
    using Distributions

    m = AnalyticalSolver()
    r1 = _more_specific_pair_method(
        convolved_pdf, (Gamma(2.0, 1.5), Uniform(0.0, 2.0)), m
    )
    r2 = _more_specific_pair_method(
        convolved_pdf, (Gamma(5.0, 0.3), Uniform(-1.0, 4.0)), m
    )
    @test r1 == r2 == true

    # `Poisson + Uniform` is NOT a fair "no specific method" case here:
    # the mixed discrete/continuous lattice fold registers its own
    # `AnalyticalSolver` method for any discrete-component pair, so it is
    # more specific than the generic `Tuple` fallback too, just not a
    # closed form in the collapse sense `has_closed_form` reports.
    # `Cauchy + Weibull` has no registered pair method at all.
    r3 = _more_specific_pair_method(
        convolved_pdf, (Cauchy(0.0, 1.0), Weibull(2.0, 1.0)), m
    )
    @test r3 == false
end

@testitem "_more_specific_pair_method picks up a method defined after first cache" begin
    # The cache is keyed on the world it was resolved in, not just on
    # type: a pair-specific method registered for a type combination
    # after that combination's answer was already cached must be picked
    # up on the next call, not stay invisible for the rest of the
    # session.
    using ConvolvedDistributions:
        _more_specific_pair_method, convolved_pdf, Convolved
    using Distributions

    struct _WorldInvalidationProbe <:
        Distributions.ContinuousUnivariateDistribution
    end

    m = AnalyticalSolver()
    before = _more_specific_pair_method(
        convolved_pdf, (Normal(0.0, 1.0), _WorldInvalidationProbe()), m
    )
    @test before == false

    function ConvolvedDistributions.convolved_pdf(
            ::Convolved, ::Tuple{Normal, _WorldInvalidationProbe},
            x::Real, ::AnalyticalSolver
        )
        return 0.0
    end

    after = _more_specific_pair_method(
        convolved_pdf, (Normal(0.0, 1.0), _WorldInvalidationProbe()), m
    )
    @test after == true
end

@testitem "Convolved quantile dispatch: analytic without Optimization.jl" begin
    using ConvolvedDistributions
    using Distributions

    # #92/S2.4 regression: this must not require Optimization.jl to be
    # loaded, and must not run a Nelder-Mead solve, for a pair whose sum
    # names a distribution. `==` (not `≈`) is the load-bearing check: a
    # Nelder-Mead solve would not land on the exact bit pattern.
    # TestItemRunner can share a worker process across files, so another
    # testitem may already have loaded Optimization.jl by the time this
    # one runs; this test only asserts what holds regardless of load
    # order, not that the extension is absent.

    d = convolved(Normal(1.0, 2.0), Normal(3.0, 4.0))
    ref = Normal(4.0, sqrt(20.0))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test quantile(d, p) == quantile(ref, p)
    end

    dg = convolved(Gamma(2.0, 1.5), Gamma(3.0, 1.5))
    refg = convolve(Gamma(2.0, 1.5), Gamma(3.0, 1.5))
    @test quantile(dg, 0.5) == quantile(refg, 0.5)

    de = convolved(Exponential(2.0), Exponential(2.0))
    refe = convolve(Exponential(2.0), Exponential(2.0))
    @test quantile(de, 0.5) == quantile(refe, 0.5)
end

@testitem "Difference cdf dispatch" begin
    using ConvolvedDistributions: difference_cdf, Difference, AnalyticalSolver,
        NumericSolver, AbstractSolverMethod
    using Distributions

    struct DispatchTestDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::DispatchTestDelay) = 0.0
    Base.maximum(::DispatchTestDelay) = Inf
    Distributions.cdf(::DispatchTestDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::DispatchTestDelay, x::Real) = exp(-x)

    # A downstream analytic pair is just a method on a two-element tuple
    # TYPE -- no registration call, plain dispatch picks it up over the
    # generic `Tuple` fallback. Difference is not commutative, so unlike
    # Convolved there is no mirrored-order method to add.
    analytic_called = Ref(false)
    function ConvolvedDistributions.difference_cdf(
            ::Difference, ::Tuple{DispatchTestDelay, Uniform}, z::Real,
            ::AnalyticalSolver
        )
        analytic_called[] = true
        return 0.54321
    end

    @testset "Dispatch to analytical method" begin
        analytic_called[] = false
        d = difference(DispatchTestDelay(), Uniform(0.0, 1.0))
        @test cdf(d, 2.0) == 0.54321
        @test analytic_called[]
    end

    @testset "Force numerical method" begin
        analytic_called[] = false
        d = difference(
            DispatchTestDelay(), Uniform(0.0, 1.0); method = NumericSolver()
        )
        result = cdf(d, 2.0)
        @test !analytic_called[]
        @test result != 0.54321
        @test 0 < result < 1
    end

    @testset "Fallback for unsupported distributions" begin
        # No `difference_cdf` method for Gamma - LogNormal, so this falls
        # through the `AnalyticalSolver` generic to quadrature.
        d = difference(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
        result = cdf(d, 1.0)
        @test 0 < result < 1
    end

    @testset "Unknown solver type errors" begin
        struct BrokenMethod <: AbstractSolverMethod end
        d = Difference(
            Gamma(2.0, 1.0), Uniform(0.0, 1.0);
            method = BrokenMethod()
        )
        @test_throws ErrorException difference_cdf(
            d, (Gamma(2.0, 1.0), Uniform(0.0, 1.0)), 1.0, BrokenMethod()
        )
    end
end

@testitem "Unknown solver type errors for every difference_* generic" begin
    # "Difference cdf dispatch" above pins this for the scalar cdf arm only.
    # Every difference_* generic shares the same skeleton (a plain `error`
    # for a solver type that is neither `AnalyticalSolver` nor
    # `NumericSolver`), so this exercises all of them, not just `cdf`.
    using ConvolvedDistributions: difference_cdf, difference_logcdf,
        difference_ccdf, difference_logccdf,
        difference_pdf, difference_logpdf,
        difference_quantile, Difference,
        AbstractSolverMethod
    using Distributions

    struct BrokenMethod <: AbstractSolverMethod end

    components = (Gamma(2.0, 1.0), Uniform(0.0, 1.0))
    d = Difference(components...; method = BrokenMethod())

    @test_throws ErrorException difference_cdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_logcdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_ccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_logccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_pdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_logpdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException difference_quantile(
        d, components, 0.5, BrokenMethod()
    )
end

@testitem "Difference quantile dispatch: analytic without Optimization.jl" begin
    # Mirrors "Convolved quantile dispatch" above: the `AnalyticalSolver`
    # arm must resolve a Normal-Normal pair without Optimization.jl loaded
    # and without running a Nelder-Mead solve. `==` (not `≈`) is the
    # load-bearing check: a Nelder-Mead solve would not land on the exact
    # bit pattern.
    using ConvolvedDistributions: difference_quantile, AnalyticalSolver
    using Distributions

    d = difference(Normal(1.0, 2.0), Normal(3.0, 4.0))
    ref = Normal(1.0 - 3.0, sqrt(2.0^2 + 4.0^2))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test difference_quantile(d, (d.x, d.y), p, AnalyticalSolver()) ==
            quantile(ref, p)
    end
end

@testitem "Product cdf dispatch" begin
    using ConvolvedDistributions: product_cdf, Product, AnalyticalSolver,
        NumericSolver, AbstractSolverMethod
    using Distributions

    struct DispatchTestFactor <: ContinuousUnivariateDistribution end
    Base.minimum(::DispatchTestFactor) = 0.0
    Base.maximum(::DispatchTestFactor) = Inf
    Distributions.cdf(::DispatchTestFactor, x::Real) = 1 - exp(-x)
    Distributions.pdf(::DispatchTestFactor, x::Real) = exp(-x)

    # A downstream analytic pair is just a method on a two-element tuple
    # TYPE -- no registration call, plain dispatch picks it up over the
    # generic `Tuple` fallback. Product is not commutative in argument
    # position (though the product itself is), so, as for Difference,
    # there is no mirrored-order method to add here.
    analytic_called = Ref(false)
    function ConvolvedDistributions.product_cdf(
            ::Product, ::Tuple{DispatchTestFactor, Uniform}, z::Real,
            ::AnalyticalSolver
        )
        analytic_called[] = true
        return 0.13579
    end

    @testset "Dispatch to analytical method" begin
        analytic_called[] = false
        d = product(DispatchTestFactor(), Uniform(0.0, 1.0))
        @test cdf(d, 2.0) == 0.13579
        @test analytic_called[]
    end

    @testset "Force numerical method" begin
        analytic_called[] = false
        d = product(
            DispatchTestFactor(), Uniform(0.0, 1.0); method = NumericSolver()
        )
        result = cdf(d, 2.0)
        @test !analytic_called[]
        @test result != 0.13579
        @test 0 < result < 1
    end

    @testset "Fallback for unsupported distributions" begin
        # No `product_cdf` method for Gamma * Weibull, so this falls
        # through the `AnalyticalSolver` generic to quadrature.
        d = product(Gamma(3.0, 1.0), Weibull(2.0, 1.0))
        result = cdf(d, 1.0)
        @test 0 < result < 1
    end

    @testset "Unknown solver type errors" begin
        struct BrokenMethod <: AbstractSolverMethod end
        d = Product(
            Gamma(2.0, 1.0), Uniform(0.0, 1.0);
            method = BrokenMethod()
        )
        @test_throws ErrorException product_cdf(
            d, (Gamma(2.0, 1.0), Uniform(0.0, 1.0)), 1.0, BrokenMethod()
        )
    end
end

@testitem "Unknown solver type errors for every product_* generic" begin
    # "Product cdf dispatch" above pins this for the scalar cdf arm only.
    # Every product_* generic shares the same skeleton (a plain `error`
    # for a solver type that is neither `AnalyticalSolver` nor
    # `NumericSolver`), so this exercises all of them, not just `cdf`.
    using ConvolvedDistributions: product_cdf, product_logcdf,
        product_ccdf, product_logccdf,
        product_pdf, product_logpdf,
        product_quantile, Product,
        AbstractSolverMethod
    using Distributions

    struct BrokenMethod <: AbstractSolverMethod end

    components = (Gamma(2.0, 1.0), Uniform(0.0, 1.0))
    d = Product(components...; method = BrokenMethod())

    @test_throws ErrorException product_cdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_logcdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_ccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_logccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_pdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_logpdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException product_quantile(
        d, components, 0.5, BrokenMethod()
    )
end

@testitem "Product quantile dispatch: analytic without Optimization.jl" begin
    # Mirrors "Difference quantile dispatch" above: the `AnalyticalSolver`
    # arm must resolve a LogNormal*LogNormal pair without Optimization.jl
    # loaded and without running a Nelder-Mead solve. `==` (not `≈`) is
    # the load-bearing check: a Nelder-Mead solve would not land on the
    # exact bit pattern.
    using ConvolvedDistributions: product_quantile, AnalyticalSolver
    using Distributions

    d = product(LogNormal(1.0, 0.5), LogNormal(0.5, 0.25))
    ref = LogNormal(1.0 + 0.5, sqrt(0.5^2 + 0.25^2))
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test product_quantile(d, (d.x, d.y), p, AnalyticalSolver()) ==
            quantile(ref, p)
    end
end

@testitem "Ratio cdf dispatch" begin
    using ConvolvedDistributions: ratio_cdf, Ratio, AnalyticalSolver,
        NumericSolver, AbstractSolverMethod
    using Distributions

    struct DispatchTestQuotient <: ContinuousUnivariateDistribution end
    Base.minimum(::DispatchTestQuotient) = 0.0
    Base.maximum(::DispatchTestQuotient) = Inf
    Distributions.cdf(::DispatchTestQuotient, x::Real) = 1 - exp(-x)
    Distributions.pdf(::DispatchTestQuotient, x::Real) = exp(-x)
    # `Ratio`'s numeric path windows the numerator's own effective
    # support (`_ratio_x_window`, unlike Difference/Product's window,
    # which only ever touches the Uniform side), so the unbounded
    # `DispatchTestQuotient` needs `params` for `_window_quantile`'s
    # AD-strip (`primal_distribution`) to rebuild it, and its own
    # `quantile` -- `Distributions.quantile` has no generic bisection
    # fallback for an arbitrary `UnivariateDistribution`, so without
    # this the call falls through to `Statistics.quantile`'s
    # empirical-iterator method instead.
    Distributions.params(::DispatchTestQuotient) = ()
    Distributions.quantile(::DispatchTestQuotient, p::Real) = -log1p(-p)

    # A downstream analytic pair is just a method on a two-element tuple
    # TYPE -- no registration call, plain dispatch picks it up over the
    # generic `Tuple` fallback. As for Difference/Product, there is no
    # mirrored-order method to add here.
    analytic_called = Ref(false)
    function ConvolvedDistributions.ratio_cdf(
            ::Ratio, ::Tuple{DispatchTestQuotient, Uniform}, z::Real,
            ::AnalyticalSolver
        )
        analytic_called[] = true
        return 0.2468
    end

    @testset "Dispatch to analytical method" begin
        analytic_called[] = false
        d = ratio(DispatchTestQuotient(), Uniform(0.5, 1.0))
        @test cdf(d, 2.0) == 0.2468
        @test analytic_called[]
    end

    @testset "Force numerical method" begin
        analytic_called[] = false
        d = ratio(
            DispatchTestQuotient(), Uniform(0.5, 1.0); method = NumericSolver()
        )
        result = cdf(d, 2.0)
        @test !analytic_called[]
        @test result != 0.2468
        @test 0 < result < 1
    end

    @testset "Fallback for unsupported distributions" begin
        # No `ratio_cdf` method for Gamma / Weibull, so this falls through
        # the `AnalyticalSolver` generic to quadrature.
        d = ratio(Gamma(3.0, 1.0), Weibull(2.0, 1.0))
        result = cdf(d, 1.0)
        @test 0 < result < 1
    end

    @testset "Unknown solver type errors" begin
        struct BrokenMethod <: AbstractSolverMethod end
        d = Ratio(
            Gamma(2.0, 1.0), Uniform(0.0, 1.0);
            method = BrokenMethod()
        )
        @test_throws ErrorException ratio_cdf(
            d, (Gamma(2.0, 1.0), Uniform(0.0, 1.0)), 1.0, BrokenMethod()
        )
    end
end

@testitem "Unknown solver type errors for every ratio_* generic" begin
    # "Ratio cdf dispatch" above pins this for the scalar cdf arm only.
    # Every ratio_* generic shares the same skeleton (a plain `error` for
    # a solver type that is neither `AnalyticalSolver` nor
    # `NumericSolver`), so this exercises all of them, not just `cdf`.
    using ConvolvedDistributions: ratio_cdf, ratio_logcdf,
        ratio_ccdf, ratio_logccdf,
        ratio_pdf, ratio_logpdf,
        ratio_quantile, Ratio,
        AbstractSolverMethod
    using Distributions

    struct BrokenMethod <: AbstractSolverMethod end

    components = (Gamma(2.0, 1.0), Uniform(0.0, 1.0))
    d = Ratio(components...; method = BrokenMethod())

    @test_throws ErrorException ratio_cdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_logcdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_ccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_logccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_pdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_logpdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException ratio_quantile(
        d, components, 0.5, BrokenMethod()
    )
end

@testitem "Ratio quantile dispatch: analytic without Optimization.jl" begin
    # Mirrors "Difference quantile dispatch" above: the `AnalyticalSolver`
    # arm must resolve a zero-mean Normal/Normal pair (Cauchy) without
    # Optimization.jl loaded and without running a Nelder-Mead solve.
    # `==` (not `≈`) is the load-bearing check: a Nelder-Mead solve would
    # not land on the exact bit pattern; `Cauchy`'s own `quantile` is a
    # closed form, so this is exact regardless.
    using ConvolvedDistributions: ratio_quantile, AnalyticalSolver
    using Distributions

    d = ratio(Normal(0.0, 2.0), Normal(0.0, 4.0))
    ref = Cauchy(0.0, 2.0 / 4.0)
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test ratio_quantile(d, (d.x, d.y), p, AnalyticalSolver()) ==
            quantile(ref, p)
    end
end

@testitem "convolve_pair is a public downstream extension point" begin
    # Proves the extension point is genuinely dispatched to, not merely
    # present: a spy records whether the override ran (so the assertion
    # does not depend on the numeric outcome matching by coincidence),
    # and the result is checked against the override's own distribution,
    # not the generic collapse-or-quadrature fallback. `ExtPairDelay` is
    # a plain, non-parametric struct (unlike `Gamma`/`Uniform`) so the
    # dispatch cannot fall prey to Julia's type-parameter invariance.
    using ConvolvedDistributions: convolve_pair, evaluation_path
    using Distributions

    struct ExtPairDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::ExtPairDelay) = 0.0
    Base.maximum(::ExtPairDelay) = Inf
    Distributions.cdf(::ExtPairDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::ExtPairDelay, x::Real) = exp(-x)

    called = Ref(false)
    override = Exponential(5.0)
    function ConvolvedDistributions.convolve_pair(
            ::ExtPairDelay, ::ExtPairDelay
        )
        called[] = true
        return override
    end

    try
        d = convolved(ExtPairDelay(), ExtPairDelay())
        @test called[]
        @test evaluation_path(d) === :analytic
        @test cdf(d, 2.0) == cdf(override, 2.0)
    finally
        # Delete the method rather than rely on the throwaway type alone:
        # `ExtPairDelay` is local to this testitem's module, but the
        # method itself lives on the shared `convolve_pair` generic in
        # `ConvolvedDistributions`, which persists for the rest of the
        # test run unless removed.
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.convolve_pair,
                    Tuple{ExtPairDelay, ExtPairDelay}
                )
            )
        )
    end
end

@testitem "convolve_power is a public downstream extension point" begin
    # Same proof shape as "convolve_pair is a public downstream extension
    # point" above, for the k-fold repeat hook.
    using ConvolvedDistributions: convolve_power
    using Distributions

    struct ExtPowerDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::ExtPowerDelay) = 0.0
    Base.maximum(::ExtPowerDelay) = Inf
    Distributions.cdf(::ExtPowerDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::ExtPowerDelay, x::Real) = exp(-x)

    called = Ref(false)
    closed = Exponential(9.0)
    function ConvolvedDistributions.convolve_power(
            ::ExtPowerDelay, k::Integer
        )
        called[] = true
        return closed
    end

    try
        result = convolved(ExtPowerDelay(), 4)
        @test called[]
        @test result === closed
    finally
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.convolve_power,
                    Tuple{ExtPowerDelay, Integer}
                )
            )
        )
    end
end

@testitem "difference_pair is a public downstream extension point" begin
    # Same proof shape as "convolve_pair is a public downstream extension
    # point": a spy records that the override actually ran, and the
    # throwaway type is non-parametric so type-parameter invariance
    # cannot silently prevent it being selected. The spy is read AFTER
    # the evaluation, not after construction: unlike `Convolved`, which
    # resolves its closed form once when built, this member consults the
    # pair hook when a quantity is asked for.
    using ConvolvedDistributions: difference_pair
    using Distributions

    struct ExtDiffDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::ExtDiffDelay) = 0.0
    Base.maximum(::ExtDiffDelay) = Inf
    Distributions.cdf(::ExtDiffDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::ExtDiffDelay, x::Real) = exp(-x)

    called = Ref(false)
    override = Normal(0.0, 2.0)
    function ConvolvedDistributions.difference_pair(
            ::ExtDiffDelay, ::ExtDiffDelay
        )
        called[] = true
        return override
    end

    try
        d = difference(ExtDiffDelay(), ExtDiffDelay())
        @test cdf(d, 0.5) == cdf(override, 0.5)
        @test called[]
    finally
        # The method lives on the shared generic in ConvolvedDistributions,
        # so it outlives this testitem's module unless removed.
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.difference_pair,
                    Tuple{ExtDiffDelay, ExtDiffDelay}
                )
            )
        )
    end
end

@testitem "product_pair is a public downstream extension point" begin
    # Same proof shape as "convolve_pair is a public downstream extension
    # point": a spy records that the override actually ran, and the
    # throwaway type is non-parametric so type-parameter invariance
    # cannot silently prevent it being selected. The spy is read AFTER
    # the evaluation, not after construction: unlike `Convolved`, which
    # resolves its closed form once when built, this member consults the
    # pair hook when a quantity is asked for.
    using ConvolvedDistributions: product_pair
    using Distributions

    struct ExtProdDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::ExtProdDelay) = 0.0
    Base.maximum(::ExtProdDelay) = Inf
    Distributions.cdf(::ExtProdDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::ExtProdDelay, x::Real) = exp(-x)

    called = Ref(false)
    override = LogNormal(0.0, 1.0)
    function ConvolvedDistributions.product_pair(::ExtProdDelay, ::ExtProdDelay)
        called[] = true
        return override
    end

    try
        d = product(ExtProdDelay(), ExtProdDelay())
        @test cdf(d, 2.0) == cdf(override, 2.0)
        @test called[]
    finally
        # The method lives on the shared generic in ConvolvedDistributions,
        # so it outlives this testitem's module unless removed.
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.product_pair,
                    Tuple{ExtProdDelay, ExtProdDelay}
                )
            )
        )
    end
end

@testitem "ratio_pair is a public downstream extension point" begin
    # Same proof shape as "convolve_pair is a public downstream extension
    # point": a spy records that the override actually ran, and the
    # throwaway type is non-parametric so type-parameter invariance
    # cannot silently prevent it being selected. The spy is read AFTER
    # the evaluation, not after construction: unlike `Convolved`, which
    # resolves its closed form once when built, this member consults the
    # pair hook when a quantity is asked for.
    using ConvolvedDistributions: ratio_pair
    using Distributions

    struct ExtRatioDelay <: ContinuousUnivariateDistribution end
    Base.minimum(::ExtRatioDelay) = 0.0
    Base.maximum(::ExtRatioDelay) = Inf
    Distributions.cdf(::ExtRatioDelay, x::Real) = 1 - exp(-x)
    Distributions.pdf(::ExtRatioDelay, x::Real) = exp(-x)

    called = Ref(false)
    override = Cauchy(0.0, 1.0)
    function ConvolvedDistributions.ratio_pair(::ExtRatioDelay, ::ExtRatioDelay)
        called[] = true
        return override
    end

    try
        d = ratio(ExtRatioDelay(), ExtRatioDelay())
        @test cdf(d, 0.5) == cdf(override, 0.5)
        @test called[]
    finally
        # The method lives on the shared generic in ConvolvedDistributions,
        # so it outlives this testitem's module unless removed.
        Base.delete_method(
            only(
                methods(
                    ConvolvedDistributions.ratio_pair,
                    Tuple{ExtRatioDelay, ExtRatioDelay}
                )
            )
        )
    end
end

@testitem "Compound cdf dispatch" begin
    using ConvolvedDistributions: compound_cdf, Compound, AnalyticalSolver,
        NumericSolver, AbstractSolverMethod
    using Distributions

    # A lattice summand carrying Poisson(2)'s masses, so the forced
    # numeric route (the Panjer recursion under a Poisson count) has an
    # exact reference: the same compound built on a real `Poisson(2.0)`.
    struct DispatchTestSummand <: DiscreteUnivariateDistribution end
    Base.minimum(::DispatchTestSummand) = 0
    Base.maximum(::DispatchTestSummand) = Inf
    Distributions.pdf(::DispatchTestSummand, k::Real) = pdf(Poisson(2.0), k)
    Distributions.cdf(::DispatchTestSummand, k::Real) = cdf(Poisson(2.0), k)
    Distributions.params(::DispatchTestSummand) = ()
    Distributions.quantile(::DispatchTestSummand, p::Real) =
        quantile(Poisson(2.0), p)

    # A downstream analytic pair is just a method on a two-element tuple
    # TYPE -- no registration call, plain dispatch picks it up over the
    # generic `Tuple` fallback. The count and summand slots are not
    # interchangeable, so there is no mirrored-order method to add.
    analytic_called = Ref(false)
    function ConvolvedDistributions.compound_cdf(
            ::Compound, ::Tuple{Poisson, DispatchTestSummand}, z::Real,
            ::AnalyticalSolver
        )
        analytic_called[] = true
        return 0.13579
    end

    @testset "Dispatch to analytical method" begin
        analytic_called[] = false
        d = compound(Poisson(3.0), DispatchTestSummand())
        @test cdf(d, 2.0) == 0.13579
        @test analytic_called[]
    end

    @testset "Force numerical method" begin
        analytic_called[] = false
        d = compound(
            Poisson(3.0), DispatchTestSummand(); method = NumericSolver()
        )
        ref = compound(Poisson(3.0), Poisson(2.0))
        result = cdf(d, 2.0)
        @test !analytic_called[]
        @test result != 0.13579
        @test result ≈ cdf(ref, 2.0) atol = 1.0e-12
    end

    @testset "Fallback for unsupported distributions" begin
        # No `compound_pair` for a Poisson count over a Poisson summand,
        # so this falls through the `AnalyticalSolver` generic to the
        # exact lattice recursion.
        d = compound(Poisson(3.0), Poisson(2.0))
        result = cdf(d, 4.0)
        @test 0 < result < 1
    end

    @testset "Unknown solver type errors" begin
        struct BrokenMethod <: AbstractSolverMethod end
        d = Compound(Poisson(3.0), Poisson(2.0); method = BrokenMethod())
        @test_throws ErrorException compound_cdf(
            d, (Poisson(3.0), Poisson(2.0)), 1.0, BrokenMethod()
        )
    end
end

@testitem "Unknown solver type errors for every compound_* generic" begin
    # "Compound cdf dispatch" above pins this for the scalar cdf arm only.
    # Every compound_* generic shares the same skeleton (a plain `error`
    # for a solver type that is neither `AnalyticalSolver` nor
    # `NumericSolver`), so this exercises all of them, not just `cdf`.
    using ConvolvedDistributions: compound_cdf, compound_logcdf,
        compound_ccdf, compound_logccdf,
        compound_pdf, compound_logpdf,
        compound_quantile, Compound,
        AbstractSolverMethod
    using Distributions

    struct BrokenMethod <: AbstractSolverMethod end

    components = (Poisson(3.0), Gamma(2.0, 1.0))
    d = Compound(components...; method = BrokenMethod())

    @test_throws ErrorException compound_cdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_logcdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_ccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_logccdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_pdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_logpdf(
        d, components, 1.0, BrokenMethod()
    )
    @test_throws ErrorException compound_quantile(
        d, components, 0.5, BrokenMethod()
    )
end

@testitem "Compound quantile dispatch: analytic without Optimization.jl" begin
    # Mirrors "Difference quantile dispatch" above: the `AnalyticalSolver`
    # arm must answer a registered thinning pair with the thinned
    # family's own `quantile`, without Optimization.jl loaded. `==` (not
    # `≈`) is the load-bearing check: a lattice scan or a solve would
    # not be guaranteed to land on the exact bit pattern.
    using ConvolvedDistributions: compound_quantile, AnalyticalSolver
    using Distributions

    d = compound(Poisson(2.0), Bernoulli(0.3))
    ref = Poisson(2.0 * 0.3)
    for p in (0.1, 0.25, 0.5, 0.75, 0.9)
        @test compound_quantile(
            d, (d.count, d.summand), p, AnalyticalSolver()
        ) == quantile(ref, p)
    end
end

@testitem "Separate parameters that agree each keep their gradient" begin
    using Distributions
    import ForwardDiff
    using ConvolvedDistributions: convolve_pair

    # Two laws with the same scale, or success probability, sum to one law. The
    # limit as separate parameters come together is the reference.
    pairs = (
        (Gamma, 2.0, Gamma, 3.0, 2.0, 0.5),
        (Gamma, 4.0, Gamma, 1.5, 2.0, 20.0),
        (NegativeBinomial, 2.5, NegativeBinomial, 1.5, 0.3, 3),
        (Binomial, 4, Binomial, 7, 0.3, 3),
    )
    for (A, n, B, m, p, x) in pairs
        @test convolve_pair(A(n, p), B(m, p)) isa A
        logprob(q) = logpdf(convolved(A(n, q[1]), B(m, q[2])), x)
        same = ForwardDiff.gradient(logprob, [p, p])
        near = ForwardDiff.gradient(logprob, [p - 1.0e-6, p + 1.0e-6])
        @test same ≈ near rtol = 1.0e-5
    end

    waits(q) = logcdf(convolved(Exponential(q[1]), Exponential(q[2])), 1.5)
    same = ForwardDiff.gradient(waits, [2.0, 2.0])
    @test same[1] ≈ same[2]
    near = ForwardDiff.gradient(waits, [2.0 - 1.0e-6, 2.0 + 1.0e-6])
    @test same ≈ near rtol = 1.0e-5

    # Reference values by quadrature over the two components.
    delays(q) = logcdf(convolved(Gamma(0.3, q[1]), Gamma(0.5, q[2])), 0.5)
    same = ForwardDiff.gradient(delays, [2.0, 2.0])
    @test same ≈ [-0.130191, -0.216986] atol = 1.0e-6
end
