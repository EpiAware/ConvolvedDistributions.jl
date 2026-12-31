@testitem "a law is put back together from its numbers" begin
    using Distributions, EpiAwareADTools
    using ConvolvedDistributions: _in_numbers, _taken_apart, _from_numbers

    goes_apart(d, x = 1.0) = _in_numbers(typeof((d,)), typeof(x))
    # The numbers, in the order `map_params` visits them.
    function visited(d)
        seen = Float64[]
        EpiAwareADTools.map_params(v -> (push!(seen, v); v), d)
        return seen
    end
    function is_put_back(d)
        numbers = _taken_apart((d,))
        return collect(numbers) == visited(d) &&
            only(_from_numbers(typeof((d,)), numbers)) === d
    end

    for law in (
            Beta(2.0, 3.0), Exponential(2.0), Gamma(2.0, 1.5),
            LogLogistic(2.0, 3.0), LogNormal(0.5, 0.4), Normal(1.0, 2.0),
            Pareto(2.5, 1.2), Uniform(1.0, 3.0), Weibull(1.5, 2.0),
            Chisq(3.0), Bernoulli(0.3), Geometric(0.3),
            NegativeBinomial(2.0, 0.4), Poisson(3.0), TDist(4.0),
        )
        @test goes_apart(law)
        @test is_put_back(law)
    end

    g, l = Gamma(2.0, 1.5), LogNormal(0.5, 0.4)
    cut = truncated(g; upper = 9.0)
    combined = [
        cut, truncated(g, 0.5, 9.0), convolved(g, l), convolved(cut, l),
        difference(g, cut), product(g, l), ratio(l, g),
        compound(Poisson(2.0), g), mixed(Poisson, l),
        truncated(convolved(g, l); upper = 8.0),
        convolved(g, l; method = NumericSolver()), 2.0 * g + 1.0,
        product(2.0 * g, l),
    ]
    for d in combined
        @test goes_apart(d)
        @test is_put_back(d)
    end
    @test goes_apart(g, [1.0, 2.0])
    @test goes_apart(g, 1:3)
end

@testitem "a law that is not a few plain numbers is left whole" begin
    using Distributions
    using ConvolvedDistributions: _in_numbers

    struct OwnLaw <: ContinuousUnivariateDistribution
        rate::Float64
    end
    goes_apart(d, x = 1.0) = _in_numbers(typeof((d,)), typeof(x))
    g, l = Gamma(2.0, 1.5), LogNormal(0.5, 0.4)
    scaled(s) = r -> Poisson(s * r)
    for d in (
            OwnLaw(2.0), convolved(g, OwnLaw(2.0)), Gamma(2.0f0, 1.5f0),
            Binomial(3, 0.5), VonMises(0.5, 2.0), MixtureModel([g, g]),
            mixed(p -> Binomial(10, p), Beta(2.0, 3.0)),
            mixed(scaled(2.0), l), convolved(g, l, l),
        )
        @test !goes_apart(d)
    end
    @test !goes_apart(g, 1.0f0)
    @test !goes_apart(g, big(1.0))
end

@testitem "a point on the end of a support stays there with slopes" begin
    using Distributions, ForwardDiff
    using ConvolvedDistributions: ConvolvedDistributions, _RuleTag,
        _value_and_slopes, _OnNumbers, _taken_apart, _direct, _mass

    dual(x, s) = ForwardDiff.Dual{_RuleTag}(x, s)
    @test dual(1.0, 2.0) == 1.0 == dual(1.0, -2.0)
    @test dual(1.0, 2.0) <= 1.0 && !(dual(1.0, -2.0) < 1.0)
    @test iszero(dual(0.0, 1.0)) && dual(1.0, 2.0) < dual(2.0, -1.0)

    # Every number has a slope of either sign, and neither may move the value.
    g, u = Gamma(2.0, 1.5), Uniform(1.0, 3.0)
    CD = ConvolvedDistributions
    for (d, f, x) in (
            (compound(Poisson(3.0), g), CD.convolved_pdf, 0.0),
            (convolved(Pareto(2.5, 1.0), u), CD.convolved_cdf, 4.0),
            (convolved(Poisson(3.0), u), CD.convolved_pdf, 1.0),
            (product(Uniform(0.0, 1.0), g), CD.convolved_cdf, 0.0),
            (ratio(Exponential(2.0), g), CD.convolved_pdf, 0.0),
            (
                product(truncated(Poisson(3.0), 1, 15), g), CD.convolved_pdf,
                1.2,
            ),
        )
        args = (d, f)
        call = _OnNumbers{typeof(_direct), typeof(args)}()
        numbers = (x, _taken_apart(args)...)
        value = _direct(d, x, f)
        slopes = map((1.0, -1.0)) do sign
            y = call(map(v -> dual(v, sign), numbers)...)
            @test ForwardDiff.value(y) ≈ value
            only(ForwardDiff.partials(y))
        end
        @test first(slopes) ≈ -last(slopes)
    end
end
