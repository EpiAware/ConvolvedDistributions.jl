# A central difference in a shape against today's derivative code, for the other
# laws with a shape: the largest relative error, and the time of each.
using EpiAwareADTools, Distributions, ForwardDiff, BenchmarkTools
using SpecialFunctions: beta_inc, gamma_inc
const FD = ForwardDiff
δ(k) = 1.0e-4 * min(k, 1.0)
central(f, k) = (f(k + δ(k)) - f(k - δ(k))) / 2δ(k)
laws = (
    ("Beta a", k -> Beta(k, 3.0), (0.01, 0.2, 0.5, 0.9, 0.99)),
    ("Beta b", k -> Beta(2.5, k), (0.01, 0.2, 0.5, 0.9, 0.99)),
    ("FDist", k -> FDist(k, 7.0), (0.1, 1.0, 4.0, 20.0)),
    ("TDist", k -> TDist(k), (-8.0, -1.0, 0.5, 3.0, 9.0)),
    ("InverseGamma", k -> InverseGamma(k, 3.0), (0.2, 1.0, 5.0, 40.0)),
    ("Poisson", k -> Poisson(k), (0, 3, 12, 40)),
    ("NegativeBinomial r", k -> NegativeBinomial(k, 0.3), (0, 3, 12, 60)),
)
for (n, law, xs) in laws, (name, hook, plain) in (
        ("cdf", cdf_ad_safe, cdf), ("ccdf", ccdf_ad_safe, ccdf),
        ("logcdf", logcdf_ad_safe, logcdf), ("logccdf", logccdf_ad_safe, logccdf),
    )
    worst = maximum(
        begin
                want = FD.derivative(k -> hook(law(k), x), k)
                got = central(k -> plain(law(k), x), k)
                abs(want) < 1.0e-12 ? 0.0 : abs(got / want - 1)
            end for k in (0.3, 1.5, 6.0, 30.0) for x in xs
    )
    x = xs[2]
    today = @belapsed FD.derivative(k -> $hook($law(k), $x), 6.0)
    new = @belapsed central(k -> $plain($law(k), $x), 6.0)
    println(rpad(n, 20), rpad(name, 8), " error ", round(worst; sigdigits = 2),
        "   today ", round(1.0e9today; digits = 0), " ns, central difference ", round(1.0e9new; digits = 0), " ns")
end
