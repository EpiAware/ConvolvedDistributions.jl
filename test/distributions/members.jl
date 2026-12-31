# What every combination does: a sum, a difference, a product, a ratio and a
# random sum. What only one of them does is tested in the file named after it.

# A uniform law that is not a `Distribution`, with each method a part can need.
@testsnippet DuckParts begin
    using Distributions, Random

    struct DuckUniform
        a::Float64
        b::Float64
    end
    same_law(d::DuckUniform) = Uniform(d.a, d.b)
    for f in (:logpdf, :pdf, :cdf, :ccdf, :logcdf, :logccdf, :quantile)
        @eval Distributions.$f(d::DuckUniform, x::Real) = $f(same_law(d), x)
    end
    for f in (:minimum, :maximum, :mean, :var, :params)
        @eval Distributions.$f(d::DuckUniform) = $f(same_law(d))
    end
    Base.rand(rng::AbstractRNG, d::DuckUniform) = rand(rng, same_law(d))
    Base.eltype(::Type{DuckUniform}) = Float64

    # A count that is not a `Distribution`, known as one by its `eltype`.
    struct DuckPoisson end
    for f in (:logpdf, :pdf)
        @eval Distributions.$f(::DuckPoisson, x::Real) = $f(Poisson(3.0), x)
    end
    Base.minimum(::DuckPoisson) = 0
    Base.maximum(::DuckPoisson) = Inf
    Base.eltype(::Type{DuckPoisson}) = Int
end

@testitem "a combination holds its parts and its solver" begin
    using ConvolvedDistributions: Convolved, Difference, Product, Ratio
    using Distributions, Random

    x, y, n = Gamma(2.0, 1.0), LogNormal(0.5, 0.4), Poisson(3.0)
    @test components(convolved(x, y)) === (x, y)
    @test components === Distributions.components
    for (build, T, fields, parts) in (
            (convolved, Convolved, (), (x, y)),
            (difference, Difference, (:x, :y), (x, y)),
            (product, Product, (:x, :y), (x, y)),
            (ratio, Ratio, (:x, :y), (x, y)),
            (compound, Compound, (:count, :summand), (n, x)),
            (compound, Compound, (:count, :summand), (n, Poisson(2.0))),
        )
        d = build(parts...)
        @test d isa T
        isempty(fields) ||
            @test map(f -> getproperty(d, f), fields) == parts
        @test params(d) == map(params, parts)
        @test eltype(d) == eltype(parts[2])
        @test sampler(d) === d
        @test rand(MersenneTwister(3), d) isa eltype(d)
        @test d.method isa AnalyticalSolver
        @test build(parts...; method = NumericSolver()).method isa NumericSolver
    end
end

@testitem "the support of a combination follows from its parts" begin
    using Distributions

    x, y = Gamma(3.0, 1.0), Gamma(2.0, 1.0)
    standard = Normal(0.0, 1.0)
    for (d, ends) in (
            (convolved(x, standard), (-Inf, Inf)),
            (convolved(Uniform(0.0, 1.0), Uniform(0.0, 2.0)), (0.0, 3.0)),
            (difference(x, y), (-Inf, Inf)),
            (difference(Uniform(0.0, 1.0), Uniform(0.0, 2.0)), (-2.0, 1.0)),
            (difference(standard, standard), (-Inf, Inf)),
            (difference(Poisson(2.0), Poisson(3.0)), (-Inf, Inf)),
            (product(x, y), (0.0, Inf)),
            (product(Uniform(0.0, 2.0), Uniform(0.0, 3.0)), (0.0, 6.0)),
            (product(Uniform(1.0, 2.0), Uniform(3.0, 4.0)), (3.0, 8.0)),
            (ratio(x, y), (0.0, Inf)),
            (ratio(Uniform(1.0, 2.0), Uniform(1.0, 2.0)), (0.5, 2.0)),
            (ratio(Uniform(1.0, 2.0), Uniform(-2.0, -1.0)), (-2.0, -0.5)),
            (ratio(standard, standard), (-Inf, Inf)),
            (ratio(Uniform(1.0, 2.0), Uniform(0.0, 1.0)), (1.0, Inf)),
        )
        @test collect(extrema(d)) ≈ collect(ends)
    end
end

@testitem "nothing lies outside the support" begin
    using Distributions

    unit, y = Uniform(0.0, 1.0), LogNormal(0.5, 0.4)
    for (d, below, inside, above) in (
            (convolved(Uniform(0.0, 2.0), Uniform(0.0, 3.0)), -1.0, 2.5, 6.0),
            (difference(unit, Uniform(0.0, 2.0)), -3.0, -0.5, 2.0),
            (product(Uniform(1.0, 2.0), Uniform(3.0, 4.0)), 2.9, 5.0, 8.1),
            (ratio(Uniform(1.0, 2.0), Uniform(3.0, 4.0)), 0.2, 0.3, 0.7),
        )
        @test insupport(d, inside)
        for z in (below, above)
            @test !insupport(d, z)
            @test pdf(d, z) == 0.0
            @test logpdf(d, z) == -Inf
        end
        @test cdf(d, below) == 0.0 && logccdf(d, below) == 0.0
        @test cdf(d, above) == 1.0 && logccdf(d, above) == -Inf
    end
    # A batch with points on both sides, and one that is all outside.
    d = convolved(unit, Uniform(0.0, 2.0))
    @test cdf(d, [-1.0, 1.0, 4.0]) == [0.0, cdf(d, 1.0), 1.0]
    @test logpdf(d, [-1.0, 1.0, 4.0]) ≈ [-Inf, logpdf(d, 1.0), -Inf]
    for f in (cdf, pdf)
        @test f(d, [-3.0, -2.0, -1.0]) == zeros(3)
    end
    # The end of a half line carries no density.
    for d in (
                convolved(Gamma(3.0, 1.0), y),
                product(Gamma(3.0, 1.0), y), ratio(Gamma(3.0, 1.0), y),
            ),
            z in (0.0, -1.0)
        @test pdf(d, z) == 0.0
        @test logpdf(d, z) == -Inf
        @test cdf(d, z) == 0.0
    end
end

@testitem "closed forms, and quadrature on the same pairs" begin
    using ConvolvedDistributions: _maybe_analytic
    using Distributions

    for (build, parts, law, zs) in (
            (
                convolved, (Normal(1.0, 2.0), Normal(-0.5, 1.5)),
                Normal(0.5, 2.5), -5.0:1.0:8.0,
            ),
            (
                convolved,
                (Normal(1.0, 2.0), Normal(-0.5, 1.5), Normal(0.5, 1.0)),
                Normal(1.0, sqrt(7.25)), -5.0:1.0:8.0,
            ),
            (
                convolved, (Gamma(2.0, 1.5), Gamma(3.0, 1.5)),
                Gamma(5.0, 1.5), 0.5:1.0:12.0,
            ),
            (
                convolved, (Exponential(1.5), Exponential(1.5)),
                Gamma(2.0, 1.5), 0.3:1.0:10.0,
            ),
            (
                difference, (Normal(5.0, 1.5), Normal(2.0, 2.0)),
                Normal(3.0, 2.5), -6.0:1.0:10.0,
            ),
            (
                product, (LogNormal(0.5, 0.4), LogNormal(1.0, 0.3)),
                LogNormal(1.5, 0.5), 0.5:1.0:15.5,
            ),
            (
                ratio, (Normal(0.0, 2.0), Normal(0.0, 0.5)),
                Cauchy(0.0, 4.0), (-20.0, -5.0, -1.0, 0.0, 1.0, 5.0, 20.0),
            ),
            (
                ratio, (Gamma(2.0, 1.5), Gamma(3.0, 0.5)),
                3.0 * BetaPrime(2.0, 3.0), (1.0e-3, 0.1, 1.0, 5.0, 10.0, 1.0e3),
            ),
            (
                ratio, (Chisq(4), Chisq(6)), (4 / 6) * FDist(4, 6),
                (0.1, 1.0, 3.0, 8.0),
            ),
        )
        d = build(parts...)
        numeric = build(parts...; method = NumericSolver())
        @test _maybe_analytic(d) !== nothing
        @test _maybe_analytic(numeric) === nothing
        for z in zs
            for f in (cdf, ccdf, pdf)
                @test f(d, z) ≈ f(law, z) atol = 1.0e-10
            end
            for f in (logpdf, logcdf, logccdf)
                @test f(d, z) ≈ f(law, z) atol = 1.0e-8
            end
            @test cdf(numeric, z) ≈ cdf(law, z) atol = 1.0e-6
            @test pdf(numeric, z) ≈ pdf(law, z) atol = 1.0e-6
        end
        for f in (mean, var, std)
            @test isequal(f(d), f(law)) || f(d) ≈ f(law)
        end
    end
end

@testitem "quadrature agrees with simulation" begin
    using Distributions, Random, Statistics

    x, y = Gamma(3.0, 1.0), LogNormal(0.5, 0.4)
    total = convolved(Gamma(1.5, 1.0), Gamma(1.0, 2.0))
    two_sided = Normal(1.0, 1.0)
    # The error of 400,000 draws is about 8e-4 for a probability.
    n = 400_000
    rng = MersenneTwister(42)
    for (build, op, a, b, zs) in (
            (convolved, +, Gamma(2.0, 1.0), y, (1.5, 2.5, 4.0, 6.0)),
            # Families with no closed form together, and a part with no lower
            # end.
            (convolved, +, Gamma(2.0, 1.0), Gamma(3.0, 2.0), (5.0, 8.0)),
            (convolved, +, Exponential(1.0), Exponential(2.0), (1.0, 3.0)),
            (
                convolved, +, Gamma(2.0, 1.0), Normal(0.0, 1.0),
                (-1.0, 1.0, 3.0, 5.0),
            ),
            (difference, -, x, y, (-1.0, 0.5, 2.0, 4.0)),
            # A part that is itself a combination, and one with no lower end.
            (
                difference, -, convolved(Gamma(2.0, 1.0), y), total,
                (-2.0, 0.0, 1.5, 4.0),
            ),
            (
                difference, -, Gamma(2.0, 1.0), difference(x, y),
                (-3.0, -1.0, 0.5, 2.0),
            ),
            (product, *, x, y, (1.0, 3.0, 5.0, 10.0)),
            (product, *, Gamma(2.0, 1.0), total, (1.0, 4.0, 10.0, 20.0)),
            # A density that is infinite at zero.
            (product, *, y, Gamma(0.5, 1.0), (0.5, 2.0, 5.0)),
            (product, *, y, Gamma(0.3, 1.0), (0.5, 2.0, 5.0)),
            (ratio, /, x, y, (0.5, 1.0, 3.0, 10.0)),
            (ratio, /, two_sided, Gamma(0.5, 1.0), (-2.0, 0.5, 2.0, 5.0)),
            (ratio, /, two_sided, Gamma(0.3, 1.0), (-2.0, 0.5, 2.0, 5.0)),
            # A denominator that reaches zero.
            (ratio, /, y, Uniform(0.0, 2.0), (0.5, 1.0, 3.0, 10.0)),
        )
        d = build(a, b)
        draws = [op(rand(rng, a), rand(rng, b)) for _ in 1:n]
        for z in zs
            @test cdf(d, z) ≈ mean(draws .<= z) atol = 5.0e-3
        end
    end
end

@testitem "moments of a combination" begin
    using Distributions, Random, Statistics

    x, y = Gamma(3.0, 1.0), LogNormal(0.0, 0.3)
    second(d) = var(d) + mean(d)^2
    unit = Uniform(0.0, 1.0)
    sum_of_three = convolved(x, y, Normal(-0.5, 0.8))
    for (d, m, v) in (
            (sum_of_three, mean(x) + mean(y) - 0.5, var(x) + var(y) + 0.64),
            (
                convolved(sum_of_three, Exponential(2.0)),
                mean(x) + mean(y) + 1.5, var(x) + var(y) + 4.64,
            ),
            (difference(x, y), mean(x) - mean(y), var(x) + var(y)),
            (
                product(x, y), mean(x) * mean(y),
                second(x) * second(y) - (mean(x) * mean(y))^2,
            ),
            # (1/3)(4/3) - (1/2)^2
            (product(unit, Uniform(0.0, 2.0)), 0.5, 7 / 36),
        )
        @test mean(d) ≈ m
        @test var(d) ≈ v
        @test std(d) ≈ sqrt(v)
        draws = rand(MersenneTwister(1), d, 400_000)
        @test mean(draws) ≈ m rtol = 0.02
        @test var(draws) ≈ v rtol = 0.05
    end
end

@testitem "the density has a total of one" begin
    using Distributions

    x, y = Gamma(3.0, 1.0), LogNormal(0.5, 0.4)
    wide, wider = Uniform(0.0, 2.0), Uniform(0.0, 3.0)
    # Midpoints, as the density of the product of two uniforms is infinite at 0.
    midpoints(lo, hi, h) = (lo + h / 2):h:hi
    for (d, lo, hi, h) in (
            (convolved(wide, wider), 0.0, 5.0, 0.01),
            (convolved(x, y), 0.0, 40.0, 0.02),
            (difference(wide, wider), -3.0, 2.0, 0.01),
            (difference(x, y), -8.0, 14.0, 0.02),
            (product(wide, wider), 0.0, 6.0, 0.01),
            (product(x, y), 0.0, 80.0, 0.02),
            (ratio(x, y), 0.0, 40.0, 0.02),
        )
        total = h * sum(z -> pdf(d, z), midpoints(lo, hi, h))
        @test total ≈ 1.0 atol = 3.0e-3
        # Far out the `cdf` is at its ends.
        @test cdf(d, -1.0e3) < 1.0e-50
        @test cdf(d, 1.0e4) ≈ 1.0 atol = 1.0e-6
    end
end

@testitem "swapping the parts of a pair" begin
    using Distributions

    x, y, rough = Gamma(3.0, 1.0), LogNormal(0.5, 0.4), Gamma(0.5, 1.0)
    # `X - Y` is `Y - X` reflected.
    d, swapped = difference(x, y), difference(y, x)
    for z in (-2.0, -0.5, 1.0, 3.0)
        @test cdf(d, z) ≈ ccdf(swapped, -z) atol = 1.0e-5
        @test pdf(d, z) ≈ pdf(swapped, -z) atol = 1.0e-5
    end
    @test extrema(d) == (-maximum(swapped), -minimum(swapped))

    for (a, b) in ((x, y), (y, rough))
        ab, ba = product(a, b), product(b, a)
        for z in (0.5, 2.0, 5.0, 10.0)
            @test cdf(ab, z) ≈ cdf(ba, z) atol = 1.0e-7
            @test pdf(ab, z) ≈ pdf(ba, z) atol = 1.0e-6
        end
        @test extrema(ab) == extrema(ba)
    end
end

@testitem "a combination can be truncated and censored" begin
    using Distributions

    x, y = Gamma(3.0, 1.0), LogNormal(0.5, 0.4)
    for (d, lo, inside, hi) in (
            (convolved(x, y), 1.0, 4.0, 8.0),
            (difference(x, y), -2.0, 1.0, 5.0),
            (product(x, y), 1.0, 4.0, 10.0),
        )
        kept = cdf(d, hi) - cdf(d, lo)
        cut = truncated(d, lo, hi)
        @test cdf(cut, lo - 0.5) == 0.0
        @test cdf(cut, hi + 1.0) == 1.0
        @test cdf(cut, inside) ≈ (cdf(d, inside) - cdf(d, lo)) / kept
        @test pdf(cut, inside) ≈ pdf(d, inside) / kept

        # Censoring moves what is outside onto the bounds.
        held = censored(d, lo, hi)
        @test cdf(held, lo - 0.5) == 0.0
        @test cdf(held, hi) == 1.0
        @test cdf(held, inside) ≈ cdf(d, inside)
        @test pdf(held, inside) ≈ pdf(d, inside)
        @test pdf(held, lo) ≈ cdf(d, lo)
        @test pdf(held, hi) ≈ ccdf(d, hi)
    end
end

@testitem "every quantity at a point infers as Float64" begin
    using Distributions

    x, y = Gamma(3.0, 1.0), LogNormal(0.5, 0.4)
    centred = Normal(0.0, 2.0)
    for (d, z) in (
                (convolved(centred, Normal(1.0, 2.0)), 2.0),
                (convolved(x, y), 2.0),
                (difference(centred, Normal(1.0, 2.0)), 2.0),
                (difference(x, y), 2.0),
                (product(y, y), 2.0), (product(x, y), 2.0),
                (ratio(centred, centred), 2.0), (ratio(x, y), 2.0),
                (compound(Poisson(2.0), Bernoulli(0.3)), 1),
                (compound(Poisson(3.0), Poisson(2.0)), 4),
                (compound(Poisson(3.0), x), 2.0),
            ), f in (cdf, logcdf, ccdf, logccdf, pdf, logpdf)
        @test @inferred(f(d, z)) isa Float64
    end
end

@testitem "a heavy-tailed part keeps its accuracy" begin
    using Distributions

    # The integration window reaches 4,500 for this part, while the mass lies
    # near one. The references are adaptive quadrature at a relative 1e-13. The
    # first `cdf` of the two laws agrees, as this part is the law of its own
    # reciprocal. The window leaves out 1e-8 of a part that is taken away.
    x, heavy = Gamma(2.0, 1.0), LogNormal(0.0, 1.5)
    added = convolved(x, heavy)
    taken, scaled = difference(x, heavy), product(x, heavy)
    for (d, z, F, f, atol) in (
            (added, 3.0, 0.455300951911572, 0.180646198535104, 1.0e-9),
            (added, 10.0, 0.912194823510679, 0.0147490090653485, 1.0e-9),
            (taken, 0.0, 0.39674977955541, 0.205525747410054, 5.0e-8),
            (taken, 1.0, 0.631761989136144, 0.221923353983705, 5.0e-8),
            (scaled, 1.0, 0.39674977955541, 0.226346442279101, 1.0e-9),
            (scaled, 5.0, 0.756121355787196, 0.0376154454208233, 1.0e-9),
        )
        @test cdf(d, z) ≈ F atol = atol
        @test pdf(d, z) ≈ f atol = 1.0e-9
    end
end

@testitem "two counts give an exact count" begin
    using ConvolvedDistributions: is_exact
    using Distributions

    two, three = Poisson(2.0), Poisson(3.0)
    for (build, op, x, y, range) in (
            (difference, -, two, three, -40:40),
            (product, *, two, three, 0:200),
            (product, *, Binomial(3, 0.4), DiscreteUniform(0, 3), 0:9),
        )
        d = build(x, y)
        @test Distributions.value_support(typeof(d)) === Discrete
        @test is_exact(d)
        masses = Dict(k => 0.0 for k in range)
        for a in 0:80, b in 0:80
            k = op(a, b)
            haskey(masses, k) && (masses[k] += pdf(x, a) * pdf(y, b))
        end
        below = 0.0
        for k in range
            below += masses[k]
            @test pdf(d, k) ≈ masses[k] atol = 1.0e-10
            @test cdf(d, k) ≈ below atol = 1.0e-7
        end
        @test below ≈ 1.0 atol = 1.0e-6
        @test pdf(d, 2.5) == 0
        @test logpdf(d, 2.5) == -Inf
        @test !insupport(d, 2.5)
    end
end

@testitem "a part need not be a Distribution" setup = [DuckParts] begin
    using ConvolvedDistributions.TestUtils: test_component_interface

    duck, wide = DuckUniform(1.0, 2.0), DuckUniform(1.0, 3.0)
    g = Gamma(2.0, 1.0)
    test_component_interface(
        duck; x = 1.5, integration_slot = true, strict = true
    )
    test_component_interface(duck; x = 1.5)

    real(part) = part isa DuckUniform ? same_law(part) : part
    # In each position, as the second part is the one integrated over.
    for (build, parts) in (
            (convolved, (duck, g)), (convolved, (g, duck)),
            (difference, (duck, g)), (difference, (g, duck)),
            (product, (duck, g)), (product, (g, duck)),
            (ratio, (duck, wide)), (ratio, (g, duck)),
        )
        d = build(parts...)
        same = build(map(real, parts)...; method = NumericSolver())
        for f in (pdf, logpdf, cdf, ccdf, logcdf, logccdf)
            @test f(d, 1.0) ≈ f(same, 1.0) rtol = 1.0e-6
            @test f(d, [1.0, 2.5]) == [f(d, 1.0), f(d, 2.5)]
        end
        @test extrema(d) == extrema(same)
        build === ratio || @test mean(d) ≈ mean(same)
        build === ratio || @test var(d) ≈ var(same)
        @test rand(MersenneTwister(1), d) isa Real
    end

    # A number has a `minimum` and a `mean`, so it would give a wrong answer.
    for build in (difference, product, ratio), law in (duck, g)
        @test_throws ArgumentError build(law, 1.0)
        @test_throws ArgumentError build(2.0, law)
    end
end

@testitem "a part is asked for a method when it is needed" begin
    using Distributions

    struct DensityOnly end
    Distributions.logpdf(::DensityOnly, x::Real) = logpdf(Uniform(0.0, 1.0), x)
    struct NoCdf end
    for f in (:logpdf, :pdf)
        @eval Distributions.$f(::NoCdf, x::Real) = $f(Uniform(0.0, 1.0), x)
    end
    Base.minimum(::NoCdf) = 0.0
    Base.maximum(::NoCdf) = 1.0
    Base.eltype(::Type{NoCdf}) = Float64

    g = Gamma(2.0, 1.0)
    @test_throws MethodError pdf(difference(DensityOnly(), g), 1.0)
    # A product reads the support when it is built.
    @test_throws MethodError cdf(product(NoCdf(), g), 1.0)
end

@testitem "a count that is not a Distribution" setup = [DuckParts] begin
    using ConvolvedDistributions: is_exact

    for (build, range) in ((difference, -5:8), (product, 0:15))
        d = build(DuckPoisson(), Poisson(2.0))
        same = build(Poisson(3.0), Poisson(2.0))
        @test Distributions.value_support(typeof(d)) === Discrete
        @test is_exact(d)
        for k in range
            @test pdf(d, k) ≈ pdf(same, k) rtol = 1.0e-10
        end
        # Quadrature over the other part would miss the point masses.
        @test_throws ArgumentError build(DuckPoisson(), Gamma(2.0, 1.0))
    end
end

@testitem "a law combined with itself a number of times" begin
    using Distributions

    for (build, law, folded, closed) in (
            (
                convolved, LogNormal(0.5, 0.4),
                d -> convolved(d, d, d), Gamma(2.0, 1.5) => Gamma(10.0, 1.5),
            ),
            (
                product, Gamma(2.0, 1.0), d -> product(product(d, d), d),
                LogNormal(0.1, 0.2) => LogNormal(0.5, sqrt(5) * 0.2),
            ),
        )
        same = folded(law)
        for k in (3, Val(3)), z in (0.5, 1.0, 2.0, 4.0)
            @test pdf(build(law, k), z) ≈ pdf(same, z)
            @test cdf(build(law, k), z) ≈ cdf(same, z)
        end
        @test build(law, 1) === build(law, Val(1)) === law
        for k in (0, -3, Val(0))
            @test_throws ArgumentError build(law, k)
        end

        # The number of parts is in the type, unless there is a closed form.
        (one, five) = closed
        @test @inferred(build(one, 5)) == build(one, Val(5)) == five
        @inferred build(law, Val(3))
        @test_throws ErrorException @inferred build(law, 3)
    end
end
