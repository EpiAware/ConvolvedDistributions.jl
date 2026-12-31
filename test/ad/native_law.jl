# A `Gamma` by its mean, computed as the `Gamma` it is.
@testsnippet FittedByMean begin
    using ConvolvedDistributions, Distributions
    using ConvolvedDistributions: ConvolvedDistributions as CD, logmass
    import ForwardDiff

    struct ByMean{T <: Real} <: ContinuousUnivariateDistribution
        mean::T
        shape::T
    end
    ByMean(mean, shape) = ByMean(promote(mean, shape)...)
    plain(d::ByMean) = Gamma(d.shape, d.mean / d.shape)
    CD.has_native_law(d::ByMean) = d.mean > 0
    CD.native_law(d::ByMean) = plain(d)
    CD.map_params(g::G, d::ByMean) where {G} = ByMean(g(d.mean), g(d.shape))
    Distributions.params(d::ByMean) = (d.mean, d.shape)
    Distributions.partype(::ByMean{T}) where {T} = T
    Distributions.minimum(::ByMean) = 0.0
    Distributions.maximum(::ByMean) = Inf
    Distributions.quantile(d::ByMean, p::Real) = quantile(plain(d), p)
    for (f, none) in (
            (:pdf, 0), (:cdf, 0), (:ccdf, 1), (:logpdf, -Inf), (:logcdf, -Inf),
            (:logccdf, 0),
        )
        @eval Distributions.$f(d::ByMean, x::Real) =
            d.mean > 0 ? $f(plain(d), x) : oftype(float(x), $none)
    end
    window = Uniform(0.0, 1.0)
end

@testitem "Enzyme takes a mixture of a fixed part and one by its mean" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] setup = [FittedByMean] begin
    using Enzyme: Enzyme, Forward, Reverse, set_runtime_activity

    fixed = LogNormal(1.0, 0.5)
    laws = (
        x -> MixtureModel([fixed, ByMean(x[1], 2.0)], [1 - x[2], x[2]]),
        x -> MixtureModel([ByMean(x[1], 2.0), fixed], [x[2], 1 - x[2]]),
        x -> MixtureModel(
            [Gamma(x[1], 1.3), ByMean(5.0, 2.0)], [x[2], 1 - x[2]]
        ),
        x -> ByMean(x[1], 1 + x[2]),
    )
    quantities = (
        d -> cdf(d, 4.2), d -> logmass(d, 3.0, 4.0),
        d -> sum(logpdf(d, [2.2, 9.0])),
    )
    x = [5.1, 0.3]
    modes = (Forward, Reverse)
    for law in laws, quantity in quantities
        f(x) = quantity(convolved(law(x), window))
        expected = ForwardDiff.gradient(f, x)
        for mode in (modes..., map(set_runtime_activity, modes)...)
            slopes = Enzyme.gradient(mode, Enzyme.Const(f), x)[1]
            @test collect(slopes) ≈ expected rtol = 1.0e-7
        end
    end
end

@testitem "A compiled tape asks again whether a law is valid" tags = [
    :ad, :reversediff_compiled,
] setup = [FittedByMean] begin
    import ReverseDiff

    valid, other, bad = [6.0, 2.0], [4.0, 3.0], [-1.0, 2.0]
    by_mean(x) = convolved(ByMean(x[1], x[2]), window)
    for f in (x -> logpdf(by_mean(x), 4.2), x -> cdf(by_mean(x), 4.2)),
            (recorded, replayed) in ((valid, other), (valid, bad), (bad, valid))

        tape = ReverseDiff.compile(ReverseDiff.GradientTape(f, recorded))
        slopes = similar(replayed)
        ReverseDiff.gradient!(slopes, tape, replayed)
        @test slopes ≈ ForwardDiff.gradient(f, replayed)
        @test ReverseDiff.value(tape.tape.output) ≈ f(replayed)
    end
end
