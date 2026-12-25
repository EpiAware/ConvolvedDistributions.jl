@testitem "a parameter that is NaN gives NaN" begin
    using ConvolvedDistributions: mass, partial_expectation,
        tilted_window_cdf, uniform_window_ccdf, uniform_window_cdf,
        upper_partial_expectation
    using Distributions

    unchecked(D, p...) = D(p...; check_args = false)
    delays = (
        unchecked(LogNormal, NaN, 1.0), unchecked(LogNormal, 1.0, NaN),
        unchecked(Gamma, NaN, 1.0), unchecked(Gamma, 2.0, NaN),
        unchecked(Weibull, NaN, 1.0), unchecked(Weibull, 2.0, NaN),
        unchecked(Normal, NaN, 1.0), unchecked(Normal, 1.0, NaN),
        unchecked(Exponential, NaN), unchecked(Beta, NaN, 1.0),
        unchecked(Beta, 2.0, NaN), unchecked(InverseGamma, NaN, 1.0),
        unchecked(InverseGamma, 3.0, NaN), unchecked(LogLogistic, NaN, 3.0),
        unchecked(LogLogistic, 1.0, NaN), unchecked(Pareto, NaN, 0.1),
        unchecked(Pareto, 3.0, NaN), unchecked(Uniform, NaN, 1.0),
        unchecked(Uniform, 0.0, NaN),
    )
    window, x = Uniform(0.0, 1.0), 0.7
    for delay in delays
        @test isnan(partial_expectation(delay)(x))
        @test isnan(upper_partial_expectation(delay)(x))
        @test isnan(uniform_window_cdf(delay, window, x))
        @test isnan(uniform_window_ccdf(delay, window, x))
        @test isnan(tilted_window_cdf(delay, 0.0, 1.0, 0.2, x))
        for other in (window, Gamma(2.0, 1.0)), f in (cdf, ccdf)
            @test isnan(f(convolved(delay, other), x))
        end
        @test isnan(mass(convolved(delay, window), 0.2, x))
        @test isnan(cdf(difference(delay, Gamma(2.0, 1.0)), x))
    end
    mixed = MixtureModel([delays[3], Gamma(2.0, 1.0)], [0.4, 0.6])
    @test isnan(cdf(convolved(mixed, LogNormal(1.0, 0.5)), x))
    cut = truncated(Gamma(2.0, 1.0); upper = NaN)
    @test isnan(cdf(convolved(cut, window), x))
end

@testitem "a closed form of laws with a NaN parameter gives NaN" begin
    using Distributions

    unchecked(D, p...) = D(p...; check_args = false)
    normal = unchecked(Normal, 1.0, NaN)
    lognormal = unchecked(LogNormal, 1.0, NaN)
    laws = (
        convolved(normal, Normal()), convolved(normal, 3),
        convolved(unchecked(Exponential, NaN), 3),
        convolved(unchecked(Gamma, NaN, 1.0), 3), difference(normal, Normal()),
        product(lognormal, LogNormal()), product(lognormal, 3),
    )
    for law in laws
        @test isnan(cdf(law, 1.0))
    end
    counts = (
        unchecked(Poisson, NaN), unchecked(Binomial, 3, NaN),
        unchecked(NegativeBinomial, 2.0, NaN), unchecked(Geometric, NaN),
        unchecked(Bernoulli, NaN),
    )
    for count in counts
        @test isnan(pdf(convolved(count, 3), 1))
    end
    @test isnan(pdf(convolved(counts[1], Poisson(1.0)), 1))
end
