# The integral over the law of a parameter, where the law or the family changes
# on a much smaller scale than the other.

@testitem "Mixed laws whose density is infinite at an end" begin
    using Distributions

    binomial(p) = Binomial(5, p)
    close(d, exact, ks) = all(ks) do k
        isapprox(pdf(d, k), pdf(exact, k); rtol = 1.0e-7) &&
            isapprox(cdf(d, k), cdf(exact, k); rtol = 1.0e-10)
    end
    # The shape and scale of a `Gamma` rate give a `NegativeBinomial`.
    for (a, b) in (
            (0.05, 100.0), (0.2, 5.0), (0.5, 4.0), (1.0, 1.0e3), (2.0, 3.0),
            (2.0, 1.0e4),
        )
        exact = NegativeBinomial(a, 1 / (1 + b))
        # The closed form, and the same by quadrature.
        for family in (Poisson, r -> Poisson(r))
            d = mixed(family, Gamma(a, b))
            @test close(d, exact, 0:10:200)
            @test close(d, exact, (round(Int, mean(exact)),))
            @test sum(k -> pdf(d, k), 0:100) ≈ cdf(exact, 100) rtol = 1.0e-10
        end
    end
    # The shapes of a `Beta` probability give a `BetaBinomial`.
    for (a, b) in (
            (4.0, 2.0), (4.0, 0.9), (4.0, 0.45), (0.5, 0.5), (0.3, 3.0),
            (0.1, 2.0),
        )
        d = mixed(binomial, Beta(a, b))
        exact = BetaBinomial(5, a, b)
        @test close(d, exact, 0:5)
        @test sum(k -> pdf(d, k), 0:5) ≈ 1 rtol = 1.0e-10
        @test mean(d) ≈ mean(exact) rtol = 1.0e-10
        @test var(d) ≈ var(exact) rtol = 1.0e-9
    end
    # About 1% of this law is closer to one than a `Float64` can be.
    d = mixed(binomial, Beta(0.1, 0.1))
    exact = BetaBinomial(5, 0.1, 0.1)
    @test pdf.(d, 0:5) ≈ pdf.(exact, 0:5) rtol = 1.0e-7
    @test sum(k -> pdf(d, k), 0:5) ≈ 1 rtol = 1.0e-7
    @test mean(d) ≈ mean(exact) rtol = 1.0e-7
end

@testitem "Counts far from the bulk of a wide law" begin
    using Distributions

    # References by adaptive quadrature over the normal score of the rate, split
    # where the rate equals the count.
    references = (
        (0.5, 150, 0.005248915445721355), (0.5, 3000, 3.848983015183112e-12),
        (2.0, 0, 0.0070260268280999995), (2.0, 150, 0.0013286882796760544),
        (2.0, 3000, 2.1487132610135044e-5), (3.0, 3000, 2.6830066507758162e-5),
    )
    for (sdlog, k, p) in references
        # A callable has no closed form for its points.
        for family in (Poisson, r -> Poisson(r))
            d = mixed(family, LogNormal(5.0, sdlog))
            @test pdf(d, k) ≈ p rtol = 1.0e-10
        end
    end
end

@testitem "The mgf by quadrature of a rough or wide law" begin
    using Distributions

    # A sum multiplies the mgfs of its parts, and a part with a mgf of its own
    # does not need the quadrature.
    law(x) = convolved(x, Gamma(2.0, 1.0))
    part(x, t) = mgf(law(x), t) * (1 - t)^2
    references = (
        (LogNormal(1.0, 7.0), -1.0, 0.41267806634388654),
        (Weibull(0.5, 3.0), -2.0, 0.2915069322968455),
        (LogNormal(1.0, 0.5), -1.0e4, 2.0024407818553674e-54),
        (LogNormal(1.0, 2.0), -100.0, 0.003131988351230369),
        (truncated(Gamma(0.2, 5.0); lower = 0.0), -3.0, 16.0^-0.2),
    )
    for (x, t, value) in references
        @test part(x, t) ≈ value rtol = 1.0e-10
    end
end

@testitem "A family given as a function is right at any count" begin
    using Distributions

    laws = (
        LogNormal(8.0, 0.1), LogNormal(15.0, 0.1), LogNormal(23.0, 0.1),
        LogNormal(15.0, 1.5), Gamma(2.5, 1.0e6), Uniform(0.0, 1.0e7),
    )
    for law in laws, p in (0.001, 0.3, 0.9, 0.9999)
        k = round(Int, quantile(law, p))
        for (family, scale) in ((p -> Poisson(p), 1), (p -> Poisson(2p), 2))
            other = mixed(family, law)
            exact = mixed(Poisson, scale * law)
            # The log mass of a `Poisson` is a difference of terms this large.
            rtol = 1.0e-9 + 100 * eps() * k * log(k)
            @test pdf(other, scale * k) ≈ pdf(exact, scale * k) rtol = rtol
            @test cdf(other, scale * k) ≈ cdf(exact, scale * k) rtol = 1.0e-7
        end
    end
end
