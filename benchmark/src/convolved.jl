# Convolved (sum of independent components) on both backends. The
# Normal+Normal pair collapses to a closed-form Normal (`analytic`); the
# Gamma+LogNormal pair has no analytic convolution and runs the
# Gauss-Legendre quadrature (`numeric`). For each variant the scalar
# calls are broadcast over the shared points, and the `batched` rows hit
# the dedicated vector methods that share quadrature nodes across all
# evaluation points — the batched-vs-broadcast gap is the headline
# number for the numeric backend.

SUITE["Convolved"] = BenchmarkGroup()

const CONVOLVED_VARIANTS = [
    "analytic" => convolved(Normal(1.0, 0.5), Normal(0.5, 1.0)),
    "numeric" => convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4)),
]

for (name, d) in CONVOLVED_VARIANTS
    g = SUITE["Convolved"][name] = BenchmarkGroup()

    g["logpdf scalar"] = @benchmarkable logpdf($d, 3.0)
    g["pdf scalar"] = @benchmarkable pdf($d, 3.0)
    g["cdf scalar"] = @benchmarkable cdf($d, 3.0)
    g["logpdf broadcast"] = @benchmarkable logpdf.($d, $TEST_XS)
    g["logpdf batched"] = @benchmarkable logpdf($d, $TEST_XS)
    g["pdf batched"] = @benchmarkable pdf($d, $TEST_XS)
    g["cdf batched"] = @benchmarkable cdf($d, $TEST_XS)
    g["rand"] = @benchmarkable rand($d, 100)
    g["mean"] = @benchmarkable mean($d)
end

# Construction, including the analytic-form resolution.
SUITE["Convolved"]["analytic"]["construction"] = @benchmarkable convolved(
    Normal(1.0, 0.5), Normal(0.5, 1.0)
)
SUITE["Convolved"]["numeric"]["construction"] = @benchmarkable convolved(
    Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
)

# Gamma + Uniform window: the closed form behind primary-event censoring.
# The scalar CDF should cost one incomplete-gamma call per window endpoint,
# and construction should be a field copy (no closed-form lookup).
const CONVOLVED_WINDOW = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
SUITE["Convolved"]["uniform window"] = BenchmarkGroup()
SUITE["Convolved"]["uniform window"]["cdf scalar"] =
    @benchmarkable cdf($CONVOLVED_WINDOW, 1.5)
SUITE["Convolved"]["uniform window"]["logcdf in the upper tail"] =
    @benchmarkable logcdf($CONVOLVED_WINDOW, 12.0)
SUITE["Convolved"]["uniform window"]["cdf, delay of shape below one"] =
    @benchmarkable cdf(
    $(convolved(Gamma(0.7, 3.0), Uniform(0.0, 1.0))), 8.0
)
SUITE["Convolved"]["uniform window"]["logpdf scalar"] =
    @benchmarkable logpdf($CONVOLVED_WINDOW, 1.5)
SUITE["Convolved"]["uniform window"]["cdf of 30 days"] =
    @benchmarkable cdf($CONVOLVED_WINDOW, $(collect(1.0:30.0)))
SUITE["Convolved"]["uniform window"]["cdf of 30 days, truncated delay"] =
    @benchmarkable cdf(
    $(convolved(truncated(Gamma(2.0, 1.5), 0.0, 30.0), Uniform(0.0, 1.0))),
    $(collect(1.0:30.0))
)
SUITE["Convolved"]["uniform window"]["log mass of a day"] =
    @benchmarkable ConvolvedDistributions.logmass($CONVOLVED_WINDOW, 2.0, 3.0)
SUITE["Convolved"]["uniform window"]["log mass of a day, Weibull"] =
    @benchmarkable ConvolvedDistributions.logmass(
    $(convolved(Weibull(1.5, 4.0), Uniform(0.0, 1.0))), 11.0, 12.0
)
SUITE["Convolved"]["uniform window"]["construction"] = @benchmarkable convolved(
    Gamma(2.0, 1.5), Uniform(0.0, 1.0)
)

# A count beside two delays, for a small count and for one that varies far more
# than the delays do.
let delays = convolved(Gamma(2.0, 1.0), LogNormal())
    SUITE["Convolved"]["count and two delays"] = BenchmarkGroup()
    for mean in (2.0, 1000.0), f in (pdf, cdf)
        SUITE["Convolved"]["count and two delays"]["$f, mean $mean"] =
            @benchmarkable $f(d, x) setup = (
            d = convolved(Poisson($mean), $delays); x = $mean + 0.6
        )
    end
end

# The mass of each of 55 days, for a law that is not one of Distributions.jl.
# Last here, as an old version of the package may not load the fixtures.
import ADFixtures
let law = ADFixtures._DailyHazard(0.01 .+ 0.01 .* sin.((1:55) ./ 8))
    SUITE["Convolved"]["daily hazard"] = BenchmarkGroup()
    for f in (ConvolvedDistributions.mass, ConvolvedDistributions.logmass)
        SUITE["Convolved"]["daily hazard"]["$f of 55 days"] =
            @benchmarkable sum(x -> $f($law, x, x + 1), $(0.0:54.0))
    end
end
