# `quantile` (inverse CDF). The numeric variants evaluate a quadrature CDF at
# each step of the search, so these are the slowest rows in the suite and the
# most sensitive to CDF regressions.

SUITE["Quantile"] = BenchmarkGroup()

let
    conv_analytic = convolved(
        Normal(1.0, 0.5), Normal(0.5, 1.0)
    )
    conv_numeric = convolved(
        Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
    )
    diff_numeric = difference(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    prod_numeric = product(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))

    SUITE["Quantile"]["Convolved analytic"] = BenchmarkGroup()
    SUITE["Quantile"]["Convolved analytic"]["median"] = @benchmarkable quantile(
        $conv_analytic, 0.5
    )
    SUITE["Quantile"]["Convolved analytic"]["grid"] = @benchmarkable quantile.(
        $conv_analytic, $TEST_PS
    )

    SUITE["Quantile"]["Convolved numeric"] = BenchmarkGroup()
    SUITE["Quantile"]["Convolved numeric"]["median"] = @benchmarkable quantile(
        $conv_numeric, 0.5
    )

    SUITE["Quantile"]["Difference numeric"] = BenchmarkGroup()
    SUITE["Quantile"]["Difference numeric"]["median"] = @benchmarkable quantile(
        $diff_numeric, 0.5
    )

    SUITE["Quantile"]["Product numeric"] = BenchmarkGroup()
    SUITE["Quantile"]["Product numeric"]["median"] = @benchmarkable quantile(
        $prod_numeric, 0.5
    )

    SUITE["Quantile"]["Convolved numeric"]["upper tail"] =
        @benchmarkable quantile($conv_numeric, 1 - 1.0e-6)

    # The search on its own, for a law whose `cdf` costs little.
    SUITE["Quantile"]["cdf_bracket_quantile"] = BenchmarkGroup()
    SUITE["Quantile"]["cdf_bracket_quantile"]["Gamma"] = @benchmarkable begin
        ConvolvedDistributions.cdf_bracket_quantile($(Gamma(2.5, 1.7)), 0.55)
    end
end

# A sum with a law from outside Distributions that has a quantile of its own,
# which places the panels.
struct OutsideLaw <: ContinuousUnivariateDistribution
    shape::Float64
end
_inner(d::OutsideLaw) = Gamma(d.shape, 1.5)
Distributions.params(d::OutsideLaw) = (d.shape,)
Base.minimum(::OutsideLaw) = 0.0
Base.maximum(::OutsideLaw) = Inf
for f in (:pdf, :logpdf, :cdf, :ccdf, :quantile)
    @eval Distributions.$f(d::OutsideLaw, x::Real) = $f(_inner(d), x)
end
const OUTSIDE_SUM = convolved(OutsideLaw(2.0), LogNormal(1.0, 0.5))
SUITE["Quantile"]["panels of a law from outside"] =
    @benchmarkable cdf($OUTSIDE_SUM, 4.0)
