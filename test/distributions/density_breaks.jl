# A gated delay: an `Exponential` that starts when a gate opens and can no
# longer happen once it closes. Its density jumps at both times, and its support
# says nothing about them. `GateLaw` says where they are and `PlainGate` does
# not.
@testsnippet GateLaws begin
    using ConvolvedDistributions: ConvolvedDistributions, density_breaks,
        occurrence_probability
    using Distributions
    using EpiAwareADTools: EpiAwareADTools, primal

    for name in (:GateLaw, :PlainGate)
        @eval begin
            struct $name{T <: Real} <: ContinuousUnivariateDistribution
                scale::T
                open::T
                close::T
            end
            $name(s, a, b) = $name(promote(s, a, b)...)
            Distributions.params(d::$name) = (d.scale, d.open, d.close)
            Distributions.minimum(::$name) = 0.0
            Distributions.maximum(::$name) = Inf
            Distributions.insupport(::$name, x::Real) = x >= 0
            function Distributions.pdf(d::$name, x::Real)
                p = exp(-(x - d.open) / d.scale) / d.scale
                return d.open <= x < d.close ? p : zero(p)
            end
            Distributions.logpdf(d::$name, x::Real) = log(pdf(d, x))
            function Distributions.cdf(d::$name, x::Real)
                held = min(max(x, d.open), d.close)
                return -expm1(-(held - d.open) / d.scale)
            end
            Distributions.ccdf(d::$name, x::Real) = 1 - cdf(d, x)
            ConvolvedDistributions.occurrence_probability(d::$name) =
                cdf(d, d.close)
        end
    end
    ConvolvedDistributions.density_breaks(d::GateLaw) = (d.open, d.close)

    # `f(w)` averaged over the gated delay, with breaks at `at` too.
    function over_gate(f, d, at...)
        breaks = sort!(unique!([clamp(b, d.open, d.close) for b in at]))
        ends = unique!([d.open; breaks; d.close])
        p(w) = exp(-(w - d.open) / d.scale) / d.scale
        return sum(1:(length(ends) - 1)) do i
            simpson(w -> f(w) * p(w), ends[i], ends[i + 1])
        end
    end
    function simpson(f, a, b; n = 10_000)
        h = (b - a) / n
        inner = sum(i -> (isodd(i) ? 4 : 2) * f(a + i * h), 1:(n - 1))
        return h * (f(a) + inner + f(b)) / 3
    end
end

@testitem "a delay whose density jumps inside its support" setup = [
    GateLaws,
] begin
    delay = Gamma(2.0, 1.0)
    zs = (1.0, 1.5, 2.0, 3.0, 3.5, 4.0, 5.0, 9.0)
    for (law, atol) in ((GateLaw, 1.0e-12), (PlainGate, 3.0e-7))
        g = law(2.0, 1.0, 3.0)
        for f in (pdf, cdf), z in zs
            sum_ref = over_gate(w -> f(delay, z - w), g, z)
            @test f(convolved(delay, g), z) ≈ sum_ref atol = atol
            @test f(convolved(g, delay), z) ≈ sum_ref atol = atol
        end
        for z in zs
            @test cdf(difference(delay, g), z - 2) ≈
                over_gate(w -> cdf(delay, z - 2 + w), g, 2 - z) atol = atol
            @test cdf(product(delay, g), z) ≈
                over_gate(w -> cdf(delay, z / w), g) atol = atol
            @test cdf(ratio(delay, g), z) ≈
                over_gate(w -> cdf(delay, z * w), g) atol = atol
        end

        # Truncated and scaled, which moves the jumps.
        held = truncated(g; upper = 2.5)
        moved = 2.0 * g + 1.0
        for z in zs
            @test cdf(convolved(delay, held), z) ≈
                over_gate(w -> cdf(delay, z - w), law(2.0, 1.0, 2.5), z) /
                cdf(g, 2.5) atol = 4 * atol
            @test cdf(convolved(delay, moved), z) ≈
                over_gate(w -> cdf(delay, z - 2w - 1), g, (z - 1) / 2) atol =
                atol
        end
    end
end

# Both ways of integrating beside a window, compiled together, can be more than
# Enzyme reverse manages.
@testitem "a law that lists its breaks never compiles the window rule" setup = [
    GateLaws,
] begin
    using ConvolvedDistributions: _has_window_rule
    answer(delay) = Base.promote_op(
        Val ∘ _has_window_rule, Tuple{typeof(delay), Uniform{Float64}}
    )
    @test answer(GateLaw(2.0, 1.0, 3.0)) === Val{false}
    @test answer(Gamma(2.0, 1.0)) !== Val{false}
    @test _has_window_rule((Gamma(2.0, 1.0), Uniform()))
end

@testitem "a jump or a point mass by the ends of a window" setup = [
    GateLaws,
] begin
    delay = Gamma(2.0, 1.0)
    # The chance of this delay and a day's window adding to at most `z`.
    integrated(x) = x <= 0 ? 0.0 : x - 2 + (x + 2) * exp(-x)
    windowed(z) = integrated(z) - integrated(z - 1)
    window = Uniform(0.0, 1.0)
    # Each jump and mass is inside the window, on an end of it or just outside.
    offsets = (0.0, 1.0e-9, 1.0e-3, 0.4, 1.0 - 1.0e-9, 1.0, 1.0 + 1.0e-9, 1.2)
    zs = sort!(unique!([b + o for b in (1.0, 3.0) for o in (offsets..., 5.0)]))
    for (law, atol) in ((GateLaw, 1.0e-12), (PlainGate, 3.0e-7))
        g = law(2.0, 1.0, 3.0)
        reference = map(zs) do z
            over_gate(w -> windowed(z - w), g, z, z - 1)
        end
        for parts in ((g, delay, window), (delay, window, g))
            d = convolved(parts...)
            @test cdf.(d, zs) ≈ reference atol = 2 * atol
            @test cdf(d, zs) ≈ reference atol = 2 * atol
        end
        alone = convolved(g, window)
        for z in zs
            exact = over_gate(w -> clamp(z - w, 0, 1), g, z, z - 1)
            @test cdf(alone, z) ≈ exact atol = atol
        end
        # Daily masses add up to the chance that the delay happens at all.
        d = convolved(g, delay, window)
        @test cdf(d, 60.0) ≈ occurrence_probability(g) atol = 2 * atol
    end

    atoms, weights = [1.0, 3.0], [0.3, 0.7]
    masses = DiscreteNonParametric(atoms, weights)
    for z in zs
        @test cdf(convolved(masses, window), z) ≈
            sum(weights .* clamp.(z .- atoms, 0, 1)) atol = 1.0e-14
        @test cdf(convolved(masses, delay, window), z) ≈
            sum(weights .* windowed.(z .- atoms)) atol = 1.0e-9
    end
end

@testitem "jumps of a delay inside a mixture or a sum" setup = [
    GateLaws,
] begin
    delay = Gamma(2.0, 1.0)
    g = GateLaw(2.0, 1.0, 3.0)
    @test density_breaks(Gamma(2.0, 1.0)) == ()
    @test density_breaks(truncated(g; upper = 2.5)) == (1.0, 3.0)
    @test density_breaks(censored(g; upper = 2.0)) == (1.0, 3.0)
    @test density_breaks(2.0 * g + 1.0) == (3.0, 7.0)

    # A mixture is taken a part at a time, with a known type for the total.
    clamp_at(b) = censored(LogNormal(); upper = b)
    for parts in ([g, g], [clamp_at(3.0), clamp_at(2.0)], [delay, delay])
        d = convolved(MixtureModel(parts, [0.4, 0.6]), delay)
        for f in (pdf, logpdf, cdf, logccdf)
            @test @inferred(f(d, 2.2)) isa Float64
        end
        @test @inferred(pdf(d, [2.2, 3.5])) isa Vector{Float64}
        @test @inferred(cdf(d, [2.2, 3.5])) isa Vector{Float64}
    end

    other = LogNormal(0.2, 0.5)
    mixture = MixtureModel([g, GateLaw(1.0, 0.5, 2.0)], [0.4, 0.6])
    @test density_breaks(mixture) == [1.0, 3.0, 0.5, 2.0]
    @test occurrence_probability(mixture) ≈ cdf(mixture, 50.0)
    @test isone(
        occurrence_probability(MixtureModel(fill(delay, 10), fill(0.1, 10)))
    )
    # Clamped at 2, with the rest of the mass there.
    clamped = censored(g; upper = 2.0)
    for z in (2.5, 5.0)
        @test cdf(convolved(delay, clamped), z) ≈
            over_gate(w -> cdf(delay, z - w), GateLaw(2.0, 1.0, 2.0)) +
            ccdf(g, 2.0) * cdf(delay, z - 2) atol = 1.0e-12
    end
    for z in (1.0, 2.2, 3.5, 6.0)
        @test cdf(convolved(delay, mixture), z) ≈
            0.4 * cdf(convolved(delay, g), z) +
            0.6 * cdf(convolved(delay, GateLaw(1.0, 0.5, 2.0)), z)
        rest = convolved(delay, other)
        three = convolved(g, delay, other; method = NumericSolver())
        @test cdf(three, z) ≈
            over_gate(w -> cdf(rest, z - w), g, z) atol = 2.0e-9
    end
end

@testitem "a law that wraps one with jumps lists its own" setup = [
    GateLaws,
] begin
    delay = Gamma(2.0, 1.0)
    g = GateLaw(2.0, 1.0, 3.0)
    half = Uniform(0.0, 0.5)
    double = Uniform(1.0, 2.0)
    places(d) = sort!(collect(density_breaks(d)))

    @test places(truncated(g; upper = 2.5)) == [1.0, 3.0]
    @test places(censored(g; lower = 0.5, upper = 2.5)) == [1.0, 3.0]
    @test places(g + 0.5) == [1.5, 3.5]
    @test places(-2.0 * g + 1.0) == [-5.0, -1.0]
    @test places(MixtureModel([2.0 * g, delay], [0.3, 0.7])) == [2.0, 6.0]
    @test issubset([1.0, 1.5, 3.0, 3.5], places(convolved(g, half)))
    @test issubset([0.5, 1.0, 2.5, 3.0], places(difference(g, half)))
    @test issubset([1.0, 2.0, 3.0, 6.0], places(product(g, double)))
    @test issubset([0.5, 1.0, 1.5, 3.0], places(ratio(g, double)))
    for d in (
            convolved(delay, half), difference(delay, half),
            product(delay, double), ratio(delay, double),
        )
        @test density_breaks(d) == ()
    end

    # Each as a part of a sum, by averaging over the gate or over the wrapper.
    for z in (2.2, 3.7, 6.0)
        inner = convolved(g, half)
        held = truncated(inner; upper = 3.0)
        by_hand = sum(((1.0, 1.5), (1.5, min(z, 3.0)))) do (a, b)
            simpson(v -> pdf(inner, v) * cdf(delay, z - v), a, b)
        end
        @test cdf(convolved(delay, held), z) ≈ by_hand / cdf(inner, 3.0) atol =
            1.0e-10
        # The average of `cdf(delay, z - w * u)` over `u` in `(1, 2)`.
        integrated(x) = x <= 0 ? 0.0 : x - 2 + (x + 2) * exp(-x)
        average(w) = (integrated(z - w) - integrated(z - 2w)) / w
        @test cdf(convolved(delay, product(g, double)), z) ≈
            over_gate(average, g, z, z / 2) atol = 1.0e-10
        mixture = MixtureModel([2.0 * g, half], [0.3, 0.7])
        @test cdf(convolved(delay, mixture), z) ≈
            0.3 * over_gate(w -> cdf(delay, z - 2w), g, z / 2) +
            0.7 * (integrated(z) - integrated(z - 0.5)) / 0.5 atol = 1.0e-10
    end

    # Reversed, a delay that may never occur has a CDF that counts that.
    @test_throws "difference" convolved(-1.0 * g, delay)
    @test convolved(-1.0 * delay, delay) isa ConvolvedDistributions.Convolved
end

@testitem "gradients in the times where a density jumps" setup = [
    GateLaws,
] begin
    using ForwardDiff

    h = 1.0e-6
    v = [2.0, 1.0, 3.0]
    cases = Iterators.product(
        (pdf, cdf, logccdf), (1.7, 3.4, 6.0), (true, false)
    )
    for (f, z, first_part) in cases
        k = function (v)
            g, delay = GateLaw(v...), Gamma(2.0, 1.0)
            d = first_part ? convolved(g, delay) : convolved(delay, g)
            return f(d, z)
        end
        fd = map(1:3) do i
            e = h .* (1:3 .== i)
            (k(v .+ e) - k(v .- e)) / 2h
        end
        @test ForwardDiff.gradient(k, v) ≈ fd rtol = 1.0e-6 atol = 1.0e-8
    end
end

@testitem "a shifted law at the lower end of its support" begin
    using ConvolvedDistributions, Distributions
    using EpiAwareADTools: cdf_ad_safe, ccdf_ad_safe

    delay = Gamma(2.0, 1.0)
    # With a mass there, and with none.
    for (d, mass) in (
            (censored(delay; lower = 1.0) + 2.0, cdf(delay, 1.0)),
            (delay + 2.0, 0.0),
        )
        @test cdf_ad_safe(d, minimum(d)) ≈ mass
        @test ccdf_ad_safe(d, minimum(d)) ≈ 1 - mass
        @test iszero(cdf_ad_safe(d, minimum(d) - 0.1))
    end
end

@testitem "density_scale is the width a density changes over" begin
    using ConvolvedDistributions: density_scale
    using Distributions, ForwardDiff

    g, n = Gamma(4.0, 1.5), Normal(3.0, 0.5)
    @test density_scale(n) == 0.5
    @test density_scale(g) ≈ 3 * 6 / (3 + 6)
    @test density_scale(truncated(g; upper = 9.0)) == density_scale(g)
    @test density_scale(2.0 * g + 1.0) ≈ 2 * density_scale(g)
    @test density_scale(MixtureModel([g, Gamma(400.0, 0.01)])) ==
        density_scale(Gamma(400.0, 0.01))
    @test density_scale(MixtureModel([g, n])) == 0.5
    # Its variance is too large for a number.
    @test isfinite(density_scale(LogNormal(0.0, 40.0)))
    @test isnan(density_scale(Gamma(NaN, 1.0; check_args = false)))

    # Not known, or infinite at a time after zero.
    steep = Gamma(0.5, 2.0)
    @test density_scale(steep) > 0
    @test density_scale(3.0 * steep) ≈ 3 * density_scale(steep)
    for law in (Beta(2.0, 3.0), Poisson(3.0), steep + 1.0, -1.0 * steep)
        @test density_scale(law) == 0
    end

    # It is a plain number, also while a parameter is differentiated.
    ForwardDiff.derivative(2.0) do s
        for law in (Gamma(s, 1.0), Normal(0.0, s), 2.0 * Gamma(s, s))
            @test @inferred(density_scale(law)) isa Float64
        end
        s
    end
end
