# The probability a law puts on an interval, and its log.

@testitem "the mass of an interval counts its upper end only" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions

    counts = (
        Poisson(3.0), convolved(Poisson(3.0), Geometric(0.4)),
        difference(Poisson(3.0), Poisson(2.0)),
        compound(Poisson(3.0), Poisson(2.0)),
        DiscreteNonParametric([1, 2, 5], [0.5, 0.3, 0.2]),
    )
    ends = (
        (-1, 0), (0, 1), (2, 7), (-Inf, 3), (4, Inf), (-Inf, Inf), (2.5, 4.5),
        (3, 3), (5, 2),
    )
    for d in counts, (from, to) in ends
        expected = sum(k -> from < k <= to ? pdf(d, k) : 0.0, -60:200)
        @test mass(d, from, to) ≈ expected atol = 1.0e-9
        @test logmass(d, from, to) ≈ log(mass(d, from, to)) rtol = 1.0e-9
    end

    delay = Gamma(2.0, 1.5)
    held = censored(delay, 1.0, 8.0)
    @test mass(held, 1.0, 2.0) ≈ cdf(delay, 2.0) - cdf(delay, 1.0)
    @test mass(held, 0.5, 1.0) ≈ cdf(delay, 1.0)
    @test mass(held, 7.0, 8.0) ≈ ccdf(delay, 7.0)

    total = compound(Poisson(3.0), delay)
    @test mass(total, -1.0, 0.0) ≈ pdf(total, 0.0)
    @test mass(total, 0.0, Inf) ≈ 1 - pdf(total, 0.0)
end

@testitem "the mass of an interval works for a law of one's own" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions
    using ForwardDiff: derivative

    # It gives no `partype`.
    struct Waiting{T <: Real} <: ContinuousUnivariateDistribution
        rate::T
    end
    function Distributions.cdf(d::Waiting, x::Real)
        p = -expm1(-d.rate * x)
        return x <= 0 ? zero(p) : p
    end
    Distributions.minimum(::Waiting) = 0.0
    Distributions.maximum(::Waiting) = Inf
    Distributions.params(d::Waiting) = (d.rate,)

    @test mass(Waiting(2.0), 1.0, 2.0) ≈ exp(-2) - exp(-4)
    @test logmass(Waiting(2.0), 1.0, 2.0) ≈ log(exp(-2) - exp(-4))
    @test logmass(Waiting(2.0), -3.0, -1.0) == -Inf
    slope = 2 * exp(-4) - exp(-2)
    @test derivative(r -> mass(Waiting(r), 1.0, 2.0), 2.0) ≈ slope
    @test derivative(r -> logmass(Waiting(r), 1.0, 2.0), 2.0) ≈
        slope / (exp(-2) - exp(-4))

    # One that is no `Distribution`.
    struct Wrapped
        law::Gamma{Float64}
    end
    for f in (:cdf, :ccdf)
        @eval Distributions.$f(d::Wrapped, x::Real) = $f(d.law, x)
    end
    Base.minimum(::Wrapped) = 0.0
    Base.maximum(::Wrapped) = Inf
    law = Gamma(2.0, 1.5)
    @test mass(Wrapped(law), 0.0, 2.0) ≈ mass(law, 0.0, 2.0)
    @test logmass(Wrapped(law), 1.0, 2.0) ≈ logmass(law, 1.0, 2.0)
end

@testitem "the mass of a delay seen through a window" begin
    using ConvolvedDistributions: mass, logmass
    using Distributions, ForwardDiff

    window = Uniform(0.0, 1.0)
    makes = (
        p -> Gamma(p...), p -> LogNormal(p...),
        p -> truncated(Gamma(p...), 0.5, 40.0),
        p -> censored(LogNormal(p...), 0.5, 1.0e4),
        p -> Weibull(p...),
    )
    p = [2.0, 0.5]
    for make in makes
        d = convolved(make(p), window)
        @test isnan(mass(d, NaN, 2.0)) && isnan(logmass(d, 2.0, NaN))
        @test mass(d, 3.0, 3.0) == mass(d, -3.0, -1.0) == 0.0
        for x in (-Inf, 3.0, Inf)
            @test mass(d, x, x) == 0.0
            @test logmass(d, x, x) == -Inf
        end
        for (from, to) in ((-1.0, 0.8), (1.0, 2.0), (2.0, 9.0), (3.0, Inf))
            F(p) = logmass(convolved(make(p), window), from, to)
            @test mass(d, from, to) ≈ cdf(d, to) - cdf(d, from) atol = 1.0e-12
            @test F(p) ≈ log(mass(d, from, to)) rtol = 1.0e-12
            @test mass(convolved(window, make(p)), from, to) ==
                mass(d, from, to)
            differences = map(1:2) do i
                e = 1.0e-5 .* (1:2 .== i)
                (F(p .+ e) - F(p .- e)) / 2.0e-5
            end
            @test ForwardDiff.gradient(F, p) ≈ differences rtol = 1.0e-4
        end
    end

    # The mass underflows long before its log does.
    for make in (p -> Gamma(p...), p -> LogNormal(p[1], p[2] / 10))
        F(p) = logmass(convolved(make(p), window), 2000.0, 2001.0)
        @test mass(convolved(make(p), window), 2000.0, 2001.0) == 0.0
        @test -1.0e5 < F(p) < -1000.0
        slopes = ForwardDiff.gradient(F, p)
        @test all(isfinite, slopes) && all(>(0), slopes)
    end

    # The log has no step where the mass starts to underflow.
    d = convolved(Gamma(2.0, 20.0), window)
    logs = [logmass(d, x, x + 1.0) for x in 7000.0:7300.0]
    @test all(<(0.03), abs.(diff(logs) .+ 0.05))
    @test any(<(-360), logs)

    # Far out, against 300 bit values.
    d = convolved(LogNormal(1.5, 0.5), window)
    for (day, value) in (
            (100.0, -24.113545878125812), (200.0, -34.377966662384594),
            (2000.0, -82.26870156332636),
        )
        @test logmass(d, day, day + 1) ≈ value atol = 1.0e-10
    end

    # The tails of a narrow delay underflow between its forms, on either side.
    for (shape, x) in ((1.0e4, 15.0), (1.0e4, 7.5), (1.0e5, 12.0), (1.0e5, 9.0))
        F(p) = logccdf(convolved(Gamma(p...), window), x)
        G(p) = logcdf(convolved(Gamma(p...), window), x)
        M(p) = logmass(convolved(Gamma(p...), window), x - 1, x)
        θ = [shape, 10 / shape]
        for f in (F, G, M)
            @test isfinite(f(θ))
            @test all(isfinite, ForwardDiff.gradient(f, θ))
        end
    end
    narrow = convolved(Gamma(1.0e4, 1.0e-3), window)
    @test logccdf(narrow, 15.0) ≈ -645.5428216901947
    @test logmass(narrow, 14.0, 15.0) ≈ -386.12290008733686
end

@testitem "the mass up to the end of a law that may never happen" begin
    using ConvolvedDistributions: ConvolvedDistributions, mass, logmass
    using Distributions

    # It happens by time 3 with a chance of 0.7.
    struct Ending <: ContinuousUnivariateDistribution end
    Distributions.minimum(::Ending) = 0.0
    Distributions.maximum(::Ending) = 3.0
    Distributions.cdf(::Ending, x::Real) = 0.7 * clamp(x / 3, 0, 1)^2
    Distributions.ccdf(d::Ending, x::Real) = 1 - cdf(d, x)
    Distributions.partype(::Ending) = Float64
    ConvolvedDistributions.occurrence_probability(::Ending) = 0.7

    law = Ending()
    for to in (3.0 - 1.0e-9, 3.0, 3.0 + 1.0e-9, 8.0, Inf)
        # What never happens is not in the interval.
        @test mass(law, -1.0, to) ≈ 0.7 rtol = 1.0e-8
        @test mass(law, 1.5, to) ≈ 0.7 * 3 / 4 rtol = 1.0e-8
        @test logmass(law, 1.5, to) ≈ log(0.7 * 3 / 4) rtol = 1.0e-8
    end
    @test mass(law, 3.0, 8.0) == 0
    @test logmass(law, 3.0, 8.0) == -Inf
end

@testitem "the mass of any interval matches exact arithmetic" begin
    using ConvolvedDistributions: logmass, mass
    using Distributions, ForwardDiff

    # The log mass of the law plus a uniform day on an interval, and its slopes,
    # from closed forms and differences of them in 400 bit arithmetic.
    references = (
        (
            Gamma, [0.5, 10.0], 0.09999999999999964, 62.568542494923804,
            -0.007965555065, [0.03850935, 9.11953e-5],
        ),
        (
            Gamma, [30.0, 0.16666666666666666], 3.1742581416494464,
            13.215838362577491,
            -0.002705746952, [0.001552446, 0.2162815],
        ),
        (
            Gamma, [1.0e6, 5.0e-6], 5.045, 5.2,
            -1.864330162, [-4.655023e-24, -9.352385e-13],
        ),
        (
            Weibull, [0.5, 5.0], 2.0, 17.0,
            -0.8723280766, [1.758038, 0.004666208],
        ),
        (
            Weibull, [10.0, 5.0], 4.0, 6.55,
            -0.04649108751, [0.01582931, 0.00403989],
        ),
        (
            Weibull, [1.0e6, 5.0], 5.35, 12.0,
            -0.4307873562, [4.440125e-12, 1.538467],
        ),
        (
            Exponential, [0.01], 0.04, 1.021,
            -0.03191152, [0.5459541],
        ),
        (
            Exponential, [1.0], 0.95, 4.0,
            -0.4592021011, [0.2188788],
        ),
        (
            Exponential, [30.0], 25.65, 30.35,
            -2.769232768, [-0.002849015],
        ),
        (
            InverseGamma, [1.5, 2.5], 3.7752551286084106, 5.35,
            -2.127574768, [-0.478589, 0.3404859],
        ),
        (
            InverseGamma, [30.0, 145.0], 4.726138721247417, 4.95,
            -2.433487893, [0.1157815, -0.02202179],
        ),
        (
            InverseGamma, [1.0e6, 4.999995e6], 4.95, 5.55,
            -0.5978370008, [9.090918e-6, -1.818184e-6],
        ),
        (
            LogNormal, [1.6094379124341003, 30.0], 2.0, 17.0,
            -3.437926576, [-2.520568e-5, -0.03331455],
        ),
        (
            LogNormal, [1.6094379124341003, 0.5], 4.25, 12.0,
            -0.4019563416, [0.7006025, -1.063405],
        ),
        (
            LogNormal, [1.6094379124341003, 1.0e-6], 4.99985, 4.99999,
            -16.97486387, [-2.679418e6, 6.358842e6],
        ),
        (
            Normal, [5.0, 1000.0], 4.35, 8006.0,
            -0.6922300343, [0.0007971526, -9.167254e-7],
        ),
        (
            Normal, [5.0, 1.0], 3.0, 5.0,
            -1.179220806, [-1.040408, 0.349288],
        ),
        (
            Normal, [5.0, 1.0e-6], 4.99997, 4.999998,
            -18.58429408, [-2.679417e6, 6.358834e6],
        ),
        (
            LogLogistic, [5.0, 1.2], 3.75, 5.35,
            -2.140919938, [-0.03346806, 0.7893615],
        ),
        (
            LogLogistic, [5.0, 10.0], 4.0, 4.85,
            -1.71407444, [-1.383153, -0.0465928],
        ),
        (
            LogLogistic, [5.0, 1.0e6], 4.99999, 5.35,
            -1.049823938, [-2.516569, 5.219088e-12],
        ),
        (
            Pareto, [0.3, 5.0], 4.95, 5.55,
            -4.748123703, [3.298429, -3.747131],
        ),
        (
            Pareto, [10.0, 5.0], 4.35, 5.35,
            -2.336867507, [0.0797557, -5.244138],
        ),
        (
            Pareto, [1.0e6, 5.0], 5.999995, 6.0000055,
            -11.69496965, [-1.805323e-7, 80033.28],
        ),
        (
            Beta, [0.5, 0.7], 0.731702672839271, 0.9666666666666668,
            -1.615449927, [-0.2902852, 0.4184067],
        ),
        (
            Beta, [30.0, 40.0], 0.4108268856169109, 1.4285714285714286,
            -0.03990658415, [-0.000711413, 0.001126087],
        ),
        (
            Beta, [10000.0, 10000.0], 0.4989393398282202, 0.5106066017177983,
            -4.639262187, [-0.001591423, 0.001598318],
        ),
        (
            Uniform, [1.0, 4.0], 1.6, 2.45,
            -1.359977053, [-0.1861472, -0.3333333],
        ),
        (
            Uniform, [5.0, 5.001], 4.994499999999999, 5.009500000000004,
            -4.710530702, [-55.55556, -55.55556],
        ),
        (
            Uniform, [5.0, 5.000001], 4.999970499999996, 5.5500005,
            -0.5978370008, [-0.9090909, -0.9090909],
        ),
    )
    for (law, p, from, to, value, slopes) in references
        F(p) = logmass(convolved(law(p...), Uniform(0.0, 1.0)), from, to)
        @test F(p) ≈ value rtol = 1.0e-6
        @test mass(convolved(law(p...), Uniform(0.0, 1.0)), from, to) ≈
            exp(value) rtol = 1.0e-6
        relative = ForwardDiff.gradient(F, p) .* p
        @test relative ≈ slopes .* p rtol = 1.0e-4 atol = 1.0e-10
    end
end

@testitem "a mass is a probability wherever its ends are" begin
    using ConvolvedDistributions: logmass, mass
    using Distributions, ForwardDiff

    # Laws about 5 with a spread of about `5c`, down to far narrower than a day.
    makes = (
        c -> (Gamma, [1 / c^2, 5 * c^2]),
        c -> (Weibull, [1.2 / c, 5.0]),
        c -> (InverseGamma, [2 + 1 / c^2, 5 * (1 + 1 / c^2)]),
        c -> (LogNormal, [log(5.0), c]),
        c -> (Normal, [5.0, 5 * c]),
        c -> (LogLogistic, [5.0, 1 + 1.8 / c]),
        c -> (Pareto, [1 / c, 5.0]),
        c -> (Exponential, [5 * c]),
        c -> (Uniform, [5.0 - c, 5.0 + c]),
    )
    faults = Any[]
    for make in makes, c in (1.0e-7, 0.003, 0.03, 0.3, 3.0), w in (0.5, 7.0)
        law, p = make(c)
        q, window = law(p...), Uniform(0.0, w)
        d = convolved(q, window)
        at = [quantile(q, z) for z in (1.0e-10, 0.01, 0.5, 1 - 1.0e-10)]
        for a in [0.05; at; at .- w; at .+ w; at .+ w / 2], l in (0.1, 1.0, 7.0)
            b = a + l
            F(p) = logmass(convolved(law(p...), window), a, b)
            exact = cdf(d, b) < 0.5 ? cdf(d, b) - cdf(d, a) :
                ccdf(d, a) - ccdf(d, b)
            m = mass(d, a, b)
            0 <= m <= 1 && abs(m - exact) < 1.0e-8 && F(p) <= 0 &&
                all(isfinite, ForwardDiff.gradient(F, p)) ||
                push!(faults, (q, w, a, b, m, exact, F(p)))
        end
    end
    @test faults == []

    # A shape at which neighbouring floating point numbers differ by two.
    d = convolved(Gamma(1.0e16, 5.0e-16), Uniform(0.0, 1.0))
    @test mass(d, 4.0, 5.0) ≈ 0.0 atol = 1.0e-7
    @test mass(d, 5.0, 6.0) ≈ 1.0 atol = 1.0e-7
end
