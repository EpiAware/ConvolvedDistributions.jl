@testitem "chain sizes against their recursion over the first case" begin
    using ConvolvedDistributions: chain_size, extinction_probability,
        occurrence_probability
    using Distributions

    # The generating function of the size of one chain is `H(s) = s G(H(s))`.
    # Iterating it on series up to `most` gives the masses with no formula.
    most = 25
    function masses(law, seeds)
        times(a, b) = [
            sum(a[j] * b[i + 1 - j] for j in 1:i; init = 0.0)
                for i in 1:(most + 1)
        ]
        one_chain = zeros(most + 1)
        p = pdf.(law, 0:most)
        for _ in 1:(most + 1)
            composed = zeros(most + 1)
            for k in most:-1:0
                composed = times(composed, one_chain)
                composed[1] += p[k + 1]
            end
            one_chain = [0.0; composed[1:most]]
        end
        out = one_chain
        for _ in 2:seeds
            out = times(out, one_chain)
        end
        return out
    end
    laws = (
        Poisson(0.7), Poisson(1.6), NegativeBinomial(0.3, 0.3),
        Geometric(0.4), Binomial(3, 0.3), Bernoulli(0.6),
        # With no named sum, and with gaps.
        DiscreteNonParametric([0, 1, 4], [0.6, 0.3, 0.1]),
        DiscreteNonParametric([0, 2], [0.7, 0.3]),
        mixed(Poisson, Gamma(0.5, 1.2)), mixed(Poisson, LogNormal(-0.5, 0.8)),
        compound(Poisson(0.5), Geometric(0.6)),
    )
    for law in laws, seeds in (1, 3)
        d = chain_size(law; seeds)
        reference = masses(law, seeds)
        sizes = 0:most
        @test pdf.(d, sizes) ≈ reference rtol = 1.0e-10
        @test cdf.(d, sizes) ≈ cumsum(reference) rtol = 1.0e-10
        @test ccdf.(d, sizes) ≈ 1 .- cumsum(reference) rtol = 1.0e-10
        ends = extinction_probability(law; generations = 5000)^seeds
        @test occurrence_probability(d) ≈ ends rtol = 1.0e-10
        @test cdf(d, Inf) ≈ ends
        @test ccdf(d, Inf) ≈ 1 - ends atol = 1.0e-12
    end
end

@testitem "moments, quantiles and small survivals of chain sizes" begin
    using ConvolvedDistributions: chain_size, occurrence_probability, pgf
    using Distributions

    for law in (Poisson(0.7), NegativeBinomial(0.5, 0.5)), seeds in (1, 4)
        d = chain_size(law; seeds)
        sizes = seeds:3000
        p = pdf.(d, sizes)
        @test sum(p) ≈ 1
        @test mean(d) ≈ sum(sizes .* p)
        @test var(d) ≈ sum((sizes .- mean(d)) .^ 2 .* p)
        # Where `1 - cdf` has few digits or none.
        for x in (150, 400)
            @test ccdf(d, x) ≈ sum(p[(x + 2 - seeds):end]) rtol = 1.0e-8
            @test logccdf(d, x) ≈ log(ccdf(d, x))
        end
        for level in (0.0, 0.3, 0.5, 0.95, 1 - 1.0e-6)
            q = quantile(d, level)
            @test q isa Int
            @test cdf(d, q) >= level * (1 - 1.0e-12)
            @test q == seeds || cdf(d, q - 1) < level
        end
        @test quantile(d, 1.0) == Inf
    end

    # Chains that may never end.
    for law in (Poisson(1.0), Poisson(1.5), Bernoulli(1.0), Poisson(1.0) + 1)
        d = chain_size(law)
        @test mean(d) == var(d) == Inf
        @test quantile(d, 1.0) == Inf
    end
    # The mean of a law with a long tail is not reached in a sensible time.
    spread = mixed(Poisson, LogNormal(0.7, 1.5))
    q = occurrence_probability(chain_size(spread))
    @test q ≈ pgf(spread, q) rtol = 1.0e-12
    @test iszero(occurrence_probability(chain_size(Bernoulli(1.0))))
    @test occurrence_probability(chain_size(Poisson(1.0))) == 1
    d = chain_size(Poisson(1.5))
    ends = occurrence_probability(d)
    @test quantile(d, ends - 1.0e-3) isa Int
    @test quantile(d, ends + 1.0e-3) == Inf

    # At a mean of one there is no size past which little is left.
    critical = chain_size(Poisson(1.0))
    @test cdf(critical, quantile(critical, 0.99)) >= 0.99
    @test isfinite(logpdf(critical, 10^9))
    for refused in (
            () -> quantile(critical, 1 - 1.0e-9), () -> cdf(critical, 10^9),
            () -> ccdf(critical, 10^9),
        )
        @test_throws "each case causes about one other" refused()
    end

    # No case causes another.
    d = chain_size(Poisson(0.0); seeds = 2)
    @test pdf(d, 2) == 1 && ccdf(d, 2) == 0
end

@testitem "draws of chain sizes" begin
    using ConvolvedDistributions: chain_size, occurrence_probability
    using Distributions, Random

    rng = Xoshiro(20)
    laws = (
        Poisson(0.6), NegativeBinomial(0.5, 0.25),
        DiscreteNonParametric([0, 1, 4], [0.6, 0.3, 0.1]),
    )
    for law in laws
        d = chain_size(law; seeds = 2)
        draws = rand(rng, d, 20_000)
        @test eltype(draws) == (mean(law) <= 1 ? Int : Union{Int, Missing})
        ended = collect(skipmissing(draws))
        @test length(ended) / 20_000 ≈ occurrence_probability(d) atol = 0.02
        for x in (2, 4, 10)
            @test count(<=(x), ended) / 20_000 ≈ cdf(d, x) atol = 0.02
        end
    end
    @test size(rand(rng, chain_size(Poisson(0.5)), 2, 3)) == (2, 3)
end

@testitem "chain sizes as an ordinary distribution" begin
    using ConvolvedDistributions: ConvolvedDistributions, chain_size
    using Distributions

    d = chain_size(NegativeBinomial(0.5, 0.4); seeds = 2)
    @test minimum(d) == 2
    @test !insupport(d, 1) && !insupport(d, 2.5)
    @test logpdf(d, 1) == -Inf && pdf(d, 2.5) == 0
    @test isnan(cdf(d, NaN)) && isnan(ccdf(d, NaN))
    @test cdf(d, 7.4) == cdf(d, 7)
    # Clusters are seen only from three cases on, up to twenty.
    seen = truncated(d; lower = 3, upper = 20)
    @test sum(pdf(seen, n) for n in 3:20) ≈ 1
    @test pdf(seen, 5) ≈ pdf(d, 5) / (cdf(d, 20) - cdf(d, 2))
    limit = censored(d; upper = 20)
    @test pdf(limit, 20) ≈ ccdf(d, 19)
    @test @inferred(logpdf(d, 4)) isa Float64
    @test @inferred(ccdf(d, 4)) isa Float64

    @test_throws "`seeds`" chain_size(Poisson(0.5); seeds = 0)
    @test_throws "non-negative counts" chain_size(Gamma(2.0, 1.0))
    @test_throws ArgumentError chain_size(0.5)
end

@testitem "chains of which each case is seen by chance" begin
    using ConvolvedDistributions: chain_size, occurrence_probability,
        _compound_nmax
    using Distributions

    # A law of chains that all end, and one where some never do.
    for R in (0.6, 1.6)
        sizes = chain_size(NegativeBinomial(0.5, 0.5 / (0.5 + R)))
        seen = compound(sizes, Bernoulli(0.7))
        by_size(k) = sum(1:4000) do n
            pdf(sizes, n) * pdf(Binomial(n, 0.7), k)
        end
        counts = [3, 0, 1, 12, 3]
        @test pdf(seen, counts) ≈ by_size.(counts) rtol = 1.0e-8
        @test logpdf.(seen, counts) ≈ logpdf(seen, counts)
        # The largest size in the sum leaves out as little as it says.
        last = _compound_nmax(sizes)
        @test cdf(sizes, last) >= (1 - 1.0e-7) * occurrence_probability(sizes)
    end
end
