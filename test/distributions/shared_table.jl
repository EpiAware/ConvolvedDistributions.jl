@testitem "a batch of days by one table against each day alone" begin
    using ConvolvedDistributions: _cells
    using Distributions

    window = Uniform(0.0, 1.0)
    days = collect(1.0:40.0)
    sums = (
        convolved(Gamma(2.0, 3.0), LogNormal(1.6, 0.5)),
        # Both densities diverge at zero.
        convolved(Weibull(0.7, 4.0), Gamma(0.4, 9.0)),
        # A density that rises steeply from zero.
        convolved(InverseGamma(3.0, 8.0), Gamma(2.0, 3.0)),
        convolved(
            MixtureModel([Gamma(2.0, 2.0), LogNormal(2.0, 0.4)], [0.3, 0.7]),
            Weibull(1.5, 6.0)
        ),
        # A day-wide window, and one of two days.
        convolved(window, Gamma(2.0, 3.0), LogNormal(1.6, 0.5)),
        convolved(Uniform(0.0, 2.0), Gamma(1.5, 4.0), Weibull(1.2, 6.0)),
        # Three delays by quadrature.
        convolved(
            Gamma(2.0, 3.0), LogNormal(1.6, 0.5), Weibull(1.5, 6.0);
            method = NumericSolver()
        ),
    )
    for d in sums, f in (pdf, logpdf, cdf)
        batch = f(d, days)
        @test batch ≈ f.(d, days) rtol = 1.0e-7
        @test f(d, 1:40) ≈ batch rtol = 1.0e-13
        # Days that are repeated, missing, in no order, or not after the start.
        some = [9.0, 2.0, 0.0, 9.0, -3.0, 5.0, 7.0, 8.0]
        @test f(d, some) ≈ f.(d, some) rtol = 1.0e-7
    end
    d = first(sums)
    @test _cells(d, days).width == 1

    # Steps of another size, and a delay that needs two cells for each.
    weeks = convolved(Gamma(2.0, 3 / 7), LogNormal(-0.3, 0.5))
    @test cdf(weeks, (1:60) ./ 7) ≈ cdf.(weeks, (1:60) ./ 7) rtol = 1.0e-9

    # The probability above the last days keeps its digits.
    @test 1 .- cdf(d, [58.0, 59.0, 60.0, (1.0:57.0)...])[1:3] ≈
        ccdf.(d, 58.0:60.0) rtol = 1.0e-6
    single = convolved(Gamma(2.0f0, 3.0f0), LogNormal(1.6f0, 0.5f0))
    @test eltype(cdf(single, 1.0f0:9.0f0)) == Float32
end

@testitem "a batch that one table does not serve" begin
    using ConvolvedDistributions: _cells
    using Distributions

    x, y, days = Gamma(2.0, 3.0), LogNormal(1.6, 0.5), collect(1.0:20.0)
    served(d, xs) = !isempty(_cells(d, xs).below)
    numeric(parts...) = convolved(parts...; method = NumericSolver())
    @test served(numeric(x, y), days)
    # Points that share no step, or are few and far from the start.
    @test !served(numeric(x, y), [0.3, 1.0, sqrt(2), 7.1])
    @test !served(numeric(x, y), [100.0, 101.0])
    for xs in ([1.0, NaN], [2.0, Inf], Float64[])
        @test !served(numeric(x, y), xs)
    end
    # A delay much narrower than a day, one with most of its mass next to zero,
    # and ends or a jump that the nodes would not follow.
    for part in (
            LogNormal(1.6, 0.05), Gamma(0.05, 9.0), truncated(y, 0.5, 9.0),
            truncated(y; lower = 0.0), y + 1.0, Uniform(0.0, 4.0),
            Normal(5.0, 1.0),
        )
        d = numeric(x, part)
        @test !served(d, days)
        @test cdf(d, days) ≈ cdf.(d, days) rtol = 1.0e-12
    end
    # A solver that was asked for.
    solver = ConvolvedDistributions.GaussLegendre(; n = 32)
    @test !served(convolved(x, y; method = NumericSolver(solver)), days)
end

@testitem "a fitted delay moves between a table and single points" begin
    using ConvolvedDistributions: _cells
    using Distributions, ForwardDiff

    days = collect(1.0:30.0)
    laws = (
        s -> convolved(LogNormal(1.6, s), Gamma(2.0, 3.0)),
        s -> convolved(Gamma(2.0, s), LogNormal(1.6, 0.5)),
        s -> convolved(InverseGamma(3.0, s), Gamma(2.0, 3.0)),
        s -> convolved(Uniform(0.0, 1.0), Gamma(2.0, s), LogNormal(1.6, 0.5)),
    )
    parts(d) = length(d.components) == 3 ?
        ConvolvedDistributions._windowed_sum(d.components, d.method) : d
    for law in laws
        served(s) = !isempty(_cells(parts(law(s)), days).below)
        lo, hi = 0.02, 9.0
        @test !served(lo) && served(hi)
        while hi - lo > 1.0e-10
            s = (lo + hi) / 2
            served(s) ? (hi = s) : (lo = s)
        end
        loglik(s) = sum(logpdf(law(s), days))
        @test loglik(lo) ≈ loglik(hi) atol = 1.0e-6
        @test cdf(law(lo), days) ≈ cdf(law(hi), days) atol = 1.0e-8
        @test ForwardDiff.derivative(loglik, lo) ≈
            ForwardDiff.derivative(loglik, hi) rtol = 1.0e-5
    end
end

@testitem "derivatives of a batch of days in the days and the delays" begin
    using Distributions
    using ForwardDiff: gradient, hessian, jacobian

    θ, days = [2.1, 3.3, 1.55, 0.52], collect(1.0:12.0)
    laws = (
        t -> convolved(Gamma(t[1], t[2]), LogNormal(t[3], t[4])),
        t -> convolved(
            Uniform(0.0, 1.0), Gamma(t[1], t[2]), LogNormal(t[3], t[4])
        ),
    )
    batch(f, d, xs) = f(d, xs)
    single(f, d, xs) = map(x -> f(d, x), xs)
    for law in laws, f in (cdf, logpdf)
        total(by, t, xs) = sum(abs2, by(f, law(t), xs))
        both(by) = z -> total(by, z[1:4], z[5:end])
        z = vcat(θ, days)
        @test gradient(both(batch), z) ≈ gradient(both(single), z) rtol = 1.0e-5
        @test hessian(both(batch), z) ≈ hessian(both(single), z) rtol = 1.0e-5
        # Each of the two on its own, one inside the other.
        mixed(by) = jacobian(t -> gradient(xs -> total(by, t, xs), days), θ)
        @test mixed(batch) ≈ mixed(single) rtol = 1.0e-5
        curve(by) = hessian(t -> total(by, t, days), θ)
        @test curve(batch) ≈ curve(single) rtol = 1.0e-5
    end
end
