# The numeric route against closed forms. `NumericSolver` skips the closed form,
# so a pair that has one gives an exact reference for the quadrature.
@testsnippet ExactPairs begin
    using ConvolvedDistributions, Distributions

    numeric(verb, x, y) = verb(x, y; method = NumericSolver())

    # P(X / Y <= z) of two Gammas, as a Beta probability.
    struct GammaRatio
        beta::Beta{Float64}
        scale::Float64
    end
    GammaRatio(x, y) = GammaRatio(
        Beta(shape(x), shape(y)), scale(x) / scale(y)
    )
    share(d::GammaRatio, z) = z / (z + d.scale)
    exact_cdf(d::GammaRatio, z) = cdf(d.beta, share(d, z))
    exact_ccdf(d::GammaRatio, z) =
        cdf(Beta(d.beta.β, d.beta.α), d.scale / (z + d.scale))
    exact_pdf(d::GammaRatio, z) =
        pdf(d.beta, share(d, z)) * d.scale / (z + d.scale)^2

    # The difference of two exponentials with means `a` and `b`.
    struct ExponentialGap
        a::Float64
        b::Float64
    end
    exact_ccdf(d::ExponentialGap, z) = z >= 0 ?
        d.a / (d.a + d.b) * exp(-z / d.a) :
        1 - d.b / (d.a + d.b) * exp(z / d.b)
    exact_cdf(d::ExponentialGap, z) = z <= 0 ?
        d.b / (d.a + d.b) * exp(z / d.b) :
        1 - d.a / (d.a + d.b) * exp(-z / d.a)
    exact_pdf(d::ExponentialGap, z) =
        exp(z >= 0 ? -z / d.a : z / d.b) / (d.a + d.b)

    exact_cdf(d::Distribution, z) = cdf(d, z)
    exact_ccdf(d::Distribution, z) = exp(logccdf(d, z))
    exact_pdf(d::Distribution, z) = pdf(d, z)

    function check_exact(law, exact, points; rtol = 1.0e-9)
        for z in points
            p, q = exact_cdf(exact, z), exact_ccdf(exact, z)
            @test cdf(law, z) ≈ p rtol = rtol
            @test ccdf(law, z) ≈ q rtol = rtol
            @test pdf(law, z) ≈ exact_pdf(exact, z) rtol = rtol
            @test logccdf(law, z) ≈ (q > 0.5 ? log1p(-p) : log(q)) rtol = rtol
            @test logcdf(law, z) ≈ (p > 0.5 ? log1p(-q) : log(p)) rtol = rtol
        end
    end
end

@testitem "Quadrature matches closed forms where a density is rough at zero" setup = [ExactPairs] begin
    # The density of a `Gamma` diverges at zero for a shape below one and has a
    # kink there for any other shape that is not a whole number.
    shapes = (0.05, 0.2, 0.7, 1.0, 1.3, 2.0, 3.5)
    for a in shapes, b in shapes
        x, y = Gamma(a, 1.5), Gamma(b, 1.5)
        total = Gamma(a + b, 1.5)
        points = quantile.(total, (0.001, 0.1, 0.5, 0.9, 0.9999))
        # Small shapes put these quantiles below the smallest float.
        points = filter(>(1.0e-100), points)
        check_exact(numeric(convolved, x, y), total, points)
        check_exact(numeric(ratio, x, y), GammaRatio(x, y), (1.0e-3, 0.8, 40.0))
    end
end

@testitem "Quadrature is accurate far into both tails" setup = [ExactPairs] begin
    # Survival down to the smallest floats.
    check_exact(
        numeric(convolved, Gamma(2.0, 1.0), Gamma(3.0, 1.0)),
        Gamma(5.0, 1.0), (1.0e-3, 5.0, 40.0, 200.0, 650.0)
    )
    # Neither component has a finite support end.
    check_exact(
        numeric(convolved, Normal(1.0, 1.0), Normal(2.0, 3.0)),
        Normal(3.0, sqrt(10.0)), (-90.0, -10.0, 3.0, 20.0, 90.0)
    )
    check_exact(
        numeric(difference, Normal(1.0, 1.0), Normal(2.0, 3.0)),
        Normal(-1.0, sqrt(10.0)), (-90.0, -10.0, 3.0, 20.0, 90.0)
    )
    check_exact(
        numeric(difference, Exponential(1.0), Exponential(2.5)),
        ExponentialGap(1.0, 2.5), (-900.0, -30.0, -0.5, 0.5, 30.0, 600.0)
    )
    check_exact(
        numeric(product, LogNormal(0.0, 1.0), LogNormal(1.0, 0.5)),
        LogNormal(1.0, sqrt(1.25)), exp.((-30.0, -5.0, 1.0, 8.0, 30.0))
    )
    check_exact(
        numeric(ratio, LogNormal(0.0, 1.0), LogNormal(1.0, 0.5)),
        LogNormal(-1.0, sqrt(1.25)), exp.((-30.0, -5.0, 1.0, 8.0, 30.0))
    )
end

@testitem "Quadrature follows a power-law tail" setup = [ExactPairs] begin
    # The survival of a Cauchy from its angle, exact far out.
    struct ExactCauchy
        scale::Float64
    end
    exact_ccdf(d::ExactCauchy, z) = atan(d.scale, z) / π
    exact_cdf(d::ExactCauchy, z) = atan(d.scale, -z) / π
    exact_pdf(d::ExactCauchy, z) = d.scale / (π * (z^2 + d.scale^2))

    points = (-1.0e4, -1.0, 0.0, 0.5, 30.0, 1.0e6)
    for (a, b) in ((1.0, 1.0), (1.0, 20.0), (1.0e-3, 1.0))
        x, y = Cauchy(0.0, a), Cauchy(0.0, b)
        for verb in (convolved, difference)
            check_exact(
                numeric(verb, x, y), ExactCauchy(a + b), points; rtol = 1.0e-6
            )
        end
    end
    check_exact(
        numeric(product, LogNormal(0.0, 6.0), LogNormal(0.0, 2.0)),
        LogNormal(0.0, sqrt(40.0)), exp.((-30.0, -3.0, 0.0, 10.0, 40.0));
        rtol = 1.0e-6
    )
end

@testitem "Quadrature resolves a component much narrower than the other" setup = [ExactPairs] begin
    for (narrow, wide) in ((1.0e-3, 1.0), (1.0e-6, 1.0), (1.0, 1.0e4))
        x, y = Normal(0.0, narrow), Normal(1.0, wide)
        s = hypot(narrow, wide)
        points = 1.0 .+ s .* (-6.0, -1.0, 0.0, 1.0, 6.0)
        for (u, v) in ((x, y), (y, x))
            check_exact(numeric(convolved, u, v), Normal(1.0, s), points)
        end
        u, v = Exponential(narrow), Exponential(wide)
        check_exact(
            numeric(difference, u, v), ExponentialGap(narrow, wide),
            (-2.0 * wide, -narrow, narrow, 3.0 * narrow)
        )
    end
end

@testitem "The order of the components does not change the answer" begin
    using Distributions

    components = (
        Gamma(0.2, 1.0), Weibull(0.5, 2.0), Gamma(1.3, 0.01),
        LogNormal(0.0, 1.0), truncated(Gamma(0.3, 1.0), 0.0, 5.0),
        Beta(0.4, 0.6), Uniform(1.0, 2.0), Normal(4.0, 0.5),
    )
    for (i, x) in enumerate(components), y in components[(i + 1):end]
        for p in (0.01, 0.5, 0.99)
            z = quantile(x, p) + quantile(y, p)
            a, b = convolved(x, y), convolved(y, x)
            for f in (cdf, ccdf, pdf, logcdf, logccdf)
                @test f(a, z) ≈ f(b, z) rtol = 5.0e-8
            end
            # `Y - X` mirrors `X - Y`.
            z = quantile(x, p) - quantile(y, 1 - p)
            a, b = difference(x, y), difference(y, x)
            @test cdf(a, z) ≈ ccdf(b, -z) rtol = 5.0e-8
            @test pdf(a, z) ≈ pdf(b, -z) rtol = 5.0e-8
        end
    end

    # Next to an end away from zero, a density that diverges is known only to
    # the rounding of the point, which limits the accuracy.
    shifted = Gamma(0.2, 1.0) + 3.0
    for y in (Gamma(2.0, 1.0), Weibull(0.5, 2.0), Normal(4.0, 0.5))
        for z in (3.5, 5.0, 9.0)
            exact = cdf(convolved(Gamma(0.2, 1.0), y), z - 3.0)
            @test cdf(convolved(shifted, y), z) ≈ exact atol = 1.0e-8
            @test cdf(convolved(y, shifted), z) ≈ exact atol = 1.0e-8
        end
    end

    # A reference from adaptive quadrature on the quantile scale.
    @test cdf(convolved(LogNormal(0.0, 1.0), Gamma(0.2, 1.0)), 1.0) ≈
        0.419961328083599 rtol = 1.0e-12
end

@testitem "The numeric cdf is monotone and complements the survival" begin
    using Distributions

    laws = (
        convolved(Gamma(2.0, 1.0), LogNormal(0.0, 0.5)),
        convolved(Gamma(0.2, 1.0), Normal(0.0, 1.0)),
        difference(Gamma(2.0, 1.0), Weibull(0.5, 1.0)),
        product(Gamma(2.0, 1.0), Gamma(0.5, 1.0)),
        ratio(Gamma(2.0, 1.0), LogNormal(0.0, 1.0)),
    )
    for d in laws
        zs = [-exp.(6.0:-0.5:-3.0); exp.(-3.0:0.25:9.0)]
        @test issorted(cdf.(d, zs))
        @test issorted(ccdf.(d, zs); rev = true)
        @test cdf.(d, zs) .+ ccdf.(d, zs) ≈ ones(length(zs)) rtol = 1.0e-10
    end
end

@testitem "Gradients of the numeric route match closed forms at a rough end" begin
    using Distributions, ForwardDiff

    f(θ) = cdf(
        convolved(Gamma(θ[1], 1.0), Gamma(θ[2], 1.0); method = NumericSolver()),
        θ[3]
    )
    exact(θ) = cdf(Gamma(θ[1] + θ[2], 1.0), θ[3])
    for θ in ([0.2, 0.5, 1.0], [0.5, 0.2, 1.0], [1.3, 0.4, 2.0])
        h = 1.0e-5
        reference = map(1:3) do i
            step = [j == i ? h : 0.0 for j in 1:3]
            (exact(θ + step) - exact(θ - step)) / 2h
        end
        @test ForwardDiff.gradient(f, θ) ≈ reference rtol = 1.0e-6
    end
end

@testitem "A delay with an upper end is accurate wherever its ends fall" begin
    using Distributions
    using Integrals: IntegralProblem, QuadGKJL, solve

    # The reference integrates over the quantile scale of one delay, split where
    # the other reaches an end of its support.
    function total(X, Y, s)
        ends = filter(isfinite, [minimum(Y), maximum(Y)])
        breaks = sort(unique([0.0; cdf.(X, s .- ends); 1.0]))
        f(u, _) = cdf(Y, s - quantile(X, u))
        return sum(zip(breaks, breaks[2:end])) do piece
            solve(IntegralProblem(f, piece), QuadGKJL(); reltol = 1.0e-10).u
        end
    end
    short = truncated(Gamma(0.3, 2.0); upper = 3.0)
    late = truncated(Gamma(2.0, 1.5), 1.0, 6.0)
    pairs = (
        (Beta(0.4, 0.6), Exponential(2.0)), (Beta(0.5, 0.5), Exponential(2.0)),
        (Beta(0.5, 0.5), Beta(1.0, 1.0)), (Beta(0.4, 0.6), Beta(2.0, 3.0)),
        (Beta(0.4, 0.6), late), (short, Beta(0.5, 0.5)),
        (short, LogNormal(1.0, 0.5)), (late, Gamma(0.3, 2.0)),
        (Uniform(0.0, 2.0), short),
    )
    for (X, Y) in pairs
        top = maximum(X) + (isfinite(maximum(Y)) ? maximum(Y) : 4.0)
        for s in range(0.0, top; length = 40)[2:(end - 1)]
            exact = total(X, Y, s)
            for d in (convolved(X, Y), convolved(Y, X))
                @test cdf(d, s) ≈ exact atol = 1.0e-8
                @test ccdf(d, s) ≈ 1 - exact atol = 1.0e-8
            end
        end
        # Just past the middle of the first support, the far end is nearer than
        # the window is wide.
        s = minimum(X) + minimum(Y) + 0.502 * (maximum(X) - minimum(X))
        @test cdf(convolved(X, Y), s) ≈ total(X, Y, s) atol = 1.0e-8
    end
end

@testitem "A delay much shorter than a tilted window keeps its survival" begin
    using Distributions
    using ConvolvedDistributions: GaussLegendre
    import ForwardDiff

    # A window on [0, 1] with density proportional to `exp(r x)`, as a growing
    # epidemic gives the primary event.
    struct TiltedWindow{T <: Real} <: ContinuousUnivariateDistribution
        r::T
    end
    Base.minimum(::TiltedWindow) = 0.0
    Base.maximum(::TiltedWindow) = 1.0
    Distributions.params(d::TiltedWindow) = (d.r,)
    Distributions.pdf(d::TiltedWindow, x::Real) =
        insupport(d, x) ? d.r * exp(d.r * x) / expm1(d.r) : zero(d.r * x)
    Distributions.logpdf(d::TiltedWindow, x::Real) = log(pdf(d, x))
    Distributions.cdf(d::TiltedWindow, x::Real) =
        expm1(d.r * clamp(x, 0, 1)) / expm1(d.r)
    Distributions.insupport(::TiltedWindow, x::Real) = 0 <= x <= 1

    # The survival past the window, where the delay changes by `exp(λ)` over it.
    exact(λ, r, x) = -λ * x + log(r / expm1(r)) + r + λ +
        log1p(-exp(-(r + λ))) - log(r + λ)
    for λ in (5.0, 20.0, 50.0, 100.0, 200.0), x in (1.0, 1.5, 2.0),
            solver in (GaussLegendre(), GaussLegendre(; n = 8))
        method = AnalyticalSolver(solver)
        f((λ, r)) = logccdf(
            convolved(Exponential(1 / λ), TiltedWindow(r); method), x
        )
        θ = [λ, 0.5]
        @test f(θ) ≈ exact(λ, 0.5, x) atol = 1.0e-10
        @test ForwardDiff.gradient(f, θ) ≈
            ForwardDiff.gradient(q -> exact(q..., x), θ) rtol = 1.0e-10
    end
end

@testitem "Quadrature handles delays with no mean and steep ends" begin
    using Distributions

    # Survival and CDF by tanh-sinh quadrature at 40 digits.
    references = (
        (
            LogLogistic(3.0, 0.5), 0.3, 7.0,
            0.9926781773787, 0.007321822621292,
        ),
        (
            LogLogistic(3.0, 0.5), 20.0, 1.0,
            0.2817425564352, 0.7182574435648,
        ),
        (
            LogLogistic(3.0, 0.5), 10000.0, 7.0,
            0.01702854552952, 0.9829714544705,
        ),
        (
            InverseGamma(0.5, 2.0), 0.3, 7.0,
            0.9999987419755, 1.258024482867e-6,
        ),
        (
            InverseGamma(0.5, 2.0), 20.0, 1.0,
            0.3494120129874, 0.6505879870126,
        ),
        (
            InverseGamma(0.5, 2.0), 10000.0, 7.0,
            0.01595942044881, 0.9840405795512,
        ),
        (
            InverseGamma(0.99, 2.0), 0.3, 7.0,
            0.9999937326991, 6.267300864063e-6,
        ),
        (
            InverseGamma(0.99, 2.0), 20.0, 1.0,
            0.1001897571773, 0.8998102428227,
        ),
        (
            InverseGamma(0.99, 2.0), 10000.0, 7.0,
            0.0002187505189976, 0.999781249481,
        ),
    )
    for (delay, x, w, above, below) in references
        window = Uniform(0.0, w)
        for d in (convolved(delay, window), convolved(window, delay))
            @test ccdf(d, x) ≈ above rtol = 1.0e-9
            @test cdf(d, x) ≈ below rtol = 1.0e-9
        end
    end

    # CDF by adaptive quadrature over the log of the odds of the split.
    X, Y = Weibull(0.2, 1.0), InverseGamma(0.5, 2.0)
    values = (
        (0.608, 0.0046648914459726), (0.61799950663382, 0.0049728417079556),
    )
    for (s, value) in values
        @test cdf(convolved(X, Y), s) ≈ value rtol = 1.0e-10
        @test cdf(convolved(Y, X), s) ≈ value rtol = 1.0e-10
    end
end

@testitem "The derivative in a shape that is a whole number" begin
    using Distributions, ForwardDiff

    # The density has no kink at zero there, but its derivative in the shape
    # goes as the log. The references are closed forms: one `Gamma`, and the
    # ratio of two `Gamma`s as a `Beta`.
    n = NumericSolver()
    slope(f, a; h = 1.0e-3) = (
        8 * (f(a + h) - f(a - h)) - (f(a + 2 * h) - f(a - 2 * h))
    ) / (12 * h)
    orders = (
        (verb, x, y) -> verb(x, y; method = n),
        (verb, x, y) -> verb(y, x; method = n),
    )
    for a in (1.0, 2.0, 5.0), x in (0.5, 2.0, 5.0, 20.0), order in orders
        for f in (pdf, cdf, logccdf)
            law(t) = order(convolved, Gamma(t, 2.0), Gamma(1.3, 2.0))
            @test ForwardDiff.derivative(t -> f(law(t), x), a) ≈
                slope(t -> f(Gamma(t + 1.3, 2.0), x), a) atol = 1.0e-8
        end
    end
    for a in (1.0, 2.0, 5.0), x in (0.5, 2.0, 5.0, 20.0)
        share = x / (1 + x)
        above(t) = ratio(Gamma(t, 1.0), Gamma(1.3, 1.0); method = n)
        below(t) = ratio(Gamma(1.3, 1.0), Gamma(t, 1.0); method = n)
        @test ForwardDiff.derivative(t -> cdf(above(t), x), a) ≈
            slope(t -> cdf(Beta(t, 1.3), share), a) atol = 1.0e-8
        @test ForwardDiff.derivative(t -> cdf(below(t), x), a) ≈
            slope(t -> cdf(Beta(1.3, t), share), a) atol = 1.0e-8
    end
end

@testsnippet InteriorPeaks begin
    using Distributions

    # A difference peaks inside its support, where both parts are at an end. The
    # references integrate over the normal scores of the two parts with the
    # trapezoid rule, which is accurate where the third law is smooth.
    n = NumericSolver()
    third = LogNormal(1.0, 0.5)
    function scores(d, points)
        h = 17 / points
        zs = [-8.5 + i * h for i in 0:points]
        x(z) = z < 0 ? quantile(d, cdf(Normal(), z)) :
            cquantile(d, cdf(Normal(), -z))
        return map(x, zs), [pdf(Normal(), z) * h for z in zs]
    end
    function expected(f, a, b; points = 1200)
        xs, us = scores(a, points)
        ys, vs = scores(b, points)
        return sum(u * sum(vs .* f.(x .- ys)) for (x, u) in zip(xs, us))
    end
    function largest_error(a, b, x)
        gap = difference(a, b; method = n)
        below = expected(t -> cdf(third, x - t), a, b)
        above = expected(t -> ccdf(third, x - t), a, b)
        density = expected(t -> pdf(third, x - t), a, b)
        less = expected(t -> cdf(third, x + t), a, b)
        orders = ((third, gap), (gap, third))
        errors = map(orders) do parts
            law = convolved(parts...; method = n)
            max(
                abs(cdf(law, x) - below), abs(ccdf(law, x) - above),
                abs(pdf(law, x) - density)
            )
        end
        minus = cdf(difference(third, gap; method = n), x)
        return max(errors..., abs(minus - less))
    end
end

@testitem "A difference inside a sum or another difference" setup = [
    InteriorPeaks,
] begin
    pairs = (
        (Gamma(0.5, 2.0), Gamma(0.5, 3.0)), (Gamma(0.5, 2.0), Gamma(1.7, 1.0)),
        (Exponential(2.0), Exponential(2.0)),
        (Exponential(2.0), Gamma(0.5, 2.0)),
        (Weibull(0.6, 2.0), LogNormal(1.0, 1.5)),
        (LogNormal(1.6, 0.5), LogNormal(1.6, 0.5)),
    )
    for (a, b) in pairs, x in (-2.0, 0.5, 3.0, 6.0, 20.0)
        @test largest_error(a, b, x) < 5.0e-9
    end
    # Both parts also peak at their upper ends, which are not at zero.
    for x in (0.5, 3.0, 6.0)
        @test largest_error(Beta(0.4, 0.5), Beta(0.6, 0.3), x) < 1.0e-5
    end
end

@testitem "The serial interval of a heavy-tailed incubation period" begin
    using Distributions

    # References by quadrature over the normal score of one incubation period,
    # nested in one over the generation time.
    generation = Gamma(2.5, 2.0)
    references = (
        (7.0, 3.0, 0.4422368104), (7.0, 50.0, 0.7191943068),
        (7.0, -3.0, 0.3395551567), (4.0, 3.0, 0.4339271533),
        (4.0, 50.0, 0.7962300978),
    )
    for (sdlog, x, p) in references
        incubation = LogNormal(1.0, sdlog)
        gap = difference(incubation, incubation)
        @test cdf(convolved(generation, gap), x) ≈ p atol = 1.0e-7
        @test cdf(convolved(gap, generation), x) ≈ p atol = 1.0e-7
        @test ccdf(convolved(generation, gap), x) ≈ 1 - p atol = 1.0e-7
    end
end

@testitem "Serial intervals for the usual incubation periods" begin
    using Distributions

    # References by a trapezoid rule over the normal scores of the two
    # incubation periods, for the CDF at 3, 6 and -3.
    generation = Gamma(2.5, 2.0)
    references = (
        Gamma(0.5, 6.0) => (0.3608589363, 0.6056723912, 0.0824090168),
        Gamma(0.9, 5.0) => (0.377619686, 0.5846684968, 0.1082002201),
        Exponential(5.0) => (0.3827326237, 0.5792600146, 0.1183241044),
        Weibull(0.8, 5.0) => (0.3929582199, 0.5732807402, 0.1528138291),
        LogNormal(1.6, 0.5) => (0.352770961, 0.6067802093, 0.0501883019),
    )
    points = (3.0, 6.0, -3.0)
    for (incubation, values) in references, (x, p) in zip(points, values)
        gap = difference(incubation, incubation)
        for d in (convolved(generation, gap), convolved(gap, generation))
            @test cdf(d, x) ≈ p atol = 1.0e-9
            @test ccdf(d, x) ≈ 1 - p atol = 1.0e-9
        end
    end
end

@testitem "The order of the parts does not matter" begin
    using Distributions

    delays = (
        Gamma(0.5, 6.0), Gamma(1.0, 2.0), Gamma(2.5, 2.0), Exponential(5.0),
        Weibull(0.8, 5.0), Weibull(2.0, 3.0), LogNormal(1.6, 0.5),
        LogNormal(0.5, 1.2), InverseGamma(3.0, 8.0), Uniform(0.0, 2.0),
        Beta(2.0, 3.5), Normal(3.0, 2.0), Pareto(2.5, 1.0),
    )
    n = NumericSolver()
    parts = (
        delays...,
        difference(Gamma(0.5, 6.0), Exponential(5.0); method = n),
        difference(LogNormal(1.6, 0.5), Weibull(0.8, 5.0); method = n),
    )
    for i in eachindex(parts), j in 1:(i - 1), x in (-3.0, 0.5, 4.0, 15.0)
        d = convolved(parts[i], parts[j]; method = n)
        swapped = convolved(parts[j], parts[i]; method = n)
        for f in (cdf, ccdf, pdf)
            @test f(d, x) ≈ f(swapped, x) atol = 1.0e-8
        end
    end
end

@testitem "A flat window takes few panels and keeps its accuracy" begin
    using ConvolvedDistributions: _TiltedWindow, _pair, _law_points, _pair_mesh,
        _kinks
    using Distributions

    # The panels of the CDF at `x`.
    function panels(delay, window, x)
        d = convolved(delay, window; method = NumericSolver())
        op, C, R = _pair(d)
        p = _law_points(d, Float64)
        ends = (Float64(minimum(C)), Float64(maximum(C)))
        lower = max(x - maximum(R), ends[1])
        upper = min(x - minimum(R), ends[2])
        m = _pair_mesh(
            op, x, lower, upper, p.c, p.r, ends,
            (Float64(minimum(R)), Float64(maximum(R))),
            p.cpowers, p.rpowers, _kinks(C), _kinks(R)
        )
        return max(length(m.from_low.edges) - 1, 0) +
            max(length(m.from_high.edges) - 1, 0)
    end
    delays = (
        LogNormal(1.5, 0.5), Gamma(2.0, 3.0), Weibull(2.0, 3.0),
        Normal(5.0, 2.0),
    )
    for delay in delays, x in (3.0, 5.0, 8.0)
        @test panels(delay, Uniform(0.0, 1.0), x) <= 2
        @test panels(delay, _TiltedWindow(0.0, 1.0, 0.2), x) <= 3
        @test panels(delay, _TiltedWindow(0.0, 1.0, 5.0), x) <= 6
    end

    # Against the closed forms, for windows narrow and wide beside the delay.
    n = NumericSolver()
    narrow = (Normal(5.0, 0.3), Gamma(100.0, 0.05), LogNormal(1.5, 0.02))
    levels = (1.0e-9, 1.0e-4, 0.03, 0.5, 0.97, 1 - 1.0e-4, 1 - 1.0e-9)
    for delay in (delays..., narrow...), w in (0.01, 1.0, 30.0), p in levels
        x = quantile(delay, p) + 0.4 * w
        exact = convolved(delay, Uniform(0.0, w))
        for d in (
                convolved(delay, Uniform(0.0, w); method = n),
                convolved(Uniform(0.0, w), delay; method = n),
            )
            @test pdf(d, x) ≈ pdf(exact, x) rtol = 1.0e-9
            @test cdf(d, x) + ccdf(d, x) ≈ 1 rtol = 1.0e-12
        end
    end
end
