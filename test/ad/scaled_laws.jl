# The infinite end of a scaled law is its scale times infinity, whose slope a
# reverse pass multiplies by zero. The law here is a user's own, so no rule for
# common laws takes it.
@testsnippet ScaledLaws begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: ConvolvedDistributions, logmass,
        truncated_ad_safe
    import ForwardDiff

    # Waits that end at `cap`, or never do.
    struct Waiting{T <: Real} <: ContinuousUnivariateDistribution
        scale::T
        cap::T
    end
    Distributions.params(d::Waiting) = (d.scale, d.cap)
    Distributions.partype(::Waiting{T}) where {T} = T
    Distributions.minimum(::Waiting) = 0.0
    Distributions.maximum(d::Waiting) = d.cap
    ConvolvedDistributions.map_params(g::G, d::Waiting) where {G} =
        Waiting(g(d.scale), g(d.cap))
    held(d::Waiting) = isinf(d.cap) ? one(d.scale) : -expm1(-d.cap / d.scale)
    Distributions.pdf(d::Waiting, x::Real) =
        0 <= x <= d.cap ? exp(-x / d.scale) / (d.scale * held(d)) :
        zero(x / d.scale)
    Distributions.logpdf(d::Waiting, x::Real) = log(pdf(d, x))
    Distributions.cdf(d::Waiting, x::Real) =
        x <= 0 ? zero(x / d.scale) : x >= d.cap ? one(x / d.scale) :
        -expm1(-x / d.scale) / held(d)

    waiting(scale) = Waiting(scale, oftype(scale, Inf))
    other() = LogNormal(1.0, 0.5)
    scaled(x) = x[1] + x[2] * waiting(x[3])
    from_zero(x) = x[2] * waiting(x[3])
    mixture(x) =
        MixtureModel([scaled(x), x[2] * waiting(2.0 * x[3])], [0.4, 0.6])
    cut(x) = truncated_ad_safe(from_zero(x); upper = 20.0)
    functions = (
        x -> logpdf(convolved(scaled(x), other()), 6.0),
        x -> logmass(convolved(scaled(x), Uniform(0.0, 1.0)), 2.0, 5.0),
        x -> logpdf(convolved(mixture(x), other()), 6.0),
        x -> logpdf(convolved(cut(x), other()), 6.0),
        x -> logpdf(product(from_zero(x), other()), 6.0),
        x -> logpdf(ratio(other(), scaled(x)), 2.0),
        x -> cdf(difference(other(), scaled(x)), 0.5),
    )
    const at = [0.5, 1.2, 2.0]
end

@testitem "Enzyme takes a scaled law of a user's own" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] setup = [ScaledLaws] begin
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity

    modes = (Forward, Reverse)
    for f in functions
        expected = ForwardDiff.gradient(f, at)
        for mode in (modes..., map(set_runtime_activity, modes)...)
            slopes = Enzyme.gradient(mode, Enzyme.Const(f), at)[1]
            @test collect(slopes) ≈ expected rtol = 1.0e-6
        end
    end
end

@testitem "Mooncake takes a scaled law of a user's own" tags = [
    :ad, :mooncake, :mooncake_reverse, :mooncake_forward,
] setup = [ScaledLaws] begin
    using DifferentiationInterface: AutoMooncake, AutoMooncakeForward, gradient
    import Mooncake

    for f in functions
        expected = ForwardDiff.gradient(f, at)
        for backend in (AutoMooncake(), AutoMooncakeForward())
            @test gradient(f, backend, at) ≈ expected rtol = 1.0e-6
        end
    end
end

@testitem "A compiled tape asks again whether an end is infinite" tags = [
    :ad, :reversediff_compiled,
] setup = [ScaledLaws] begin
    import ReverseDiff

    f(x) = logpdf(convolved(x[1] * Waiting(x[2], x[3]), other()), 4.0)
    points = ([1.1, 2.0, 3.0], [1.1, 2.0, Inf], [-1.1, 2.0, 3.0])
    for recorded in points, replayed in points
        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        slopes = similar(replayed)
        ReverseDiff.gradient!(slopes, tape, replayed)
        @test slopes[1:2] ≈ ForwardDiff.gradient(f, replayed)[1:2]
    end
end
