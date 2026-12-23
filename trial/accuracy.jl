# Values against 4,000-bit series that share none of our code.
using EpiAwareADTools, Distributions, ConvolvedDistributions, SpecialFunctions
const D = @__DIR__
foreach(f -> include(joinpath(D, f)), ("node.jl", "batch.jl", "tails.jl", "windows.jl"))
const W = Main.Windows; const T_ = Main.Tails; const CD = ConvolvedDistributions
setprecision(BigFloat, 4000); b = big
# Reference: plain series in 4000 bits.
function P(k, y)
    y <= 0 && return b(0); s = t = b(1);n = 0; while t > s * b(2.0)^-3990
        n += 1; t *= y / (k + n); s += t
    end
    return exp(k * log(y) - y) * s / SpecialFunctions.gamma(k + 1)
end
function Ph(z)
    s = t = b(z);n = 1; while abs(t) > b(2.0)^-3990
        n += 2; t *= z * z / n; s += t
    end
    return b(1) / 2 + s * exp(-b(z)^2 / 2) / sqrt(2 * b(pi))
end
F(d::Gamma, t) = t <= 0 ? b(0) : P(b(shape(d)), b(t) / b(scale(d)))
F(d::LogNormal, t) = t <= 0 ? b(0) : Ph((log(b(t)) - b(d.μ)) / b(d.σ))
sb(d::Gamma) = (t -> t <= 0 ? b(0) : P(b(shape(d)) + 1, b(t) / b(scale(d))), b(shape(d)) * b(scale(d)))
sb(d::LogNormal) = (t -> t <= 0 ? b(0) : Ph((log(b(t)) - b(d.μ)) / b(d.σ) - b(d.σ)), exp(b(d.μ) + b(d.σ)^2 / 2))
function ref(d, a, bb, x)
    G, m = sb(d); w = b(bb) - b(a); h = b(x) - b(a); l = h - w; K(t) = t <= 0 ? b(0) : t * F(d, t) - m * G(t)
    return (K(h) - K(l)) / w
end
# The formula itself, by tanh-sinh on the CDF at 300 bits.
function byint(d, a, bb, x)
    return setprecision(BigFloat, 300) do
        l = max(b(x) - b(bb), b(0)); h = b(x) - b(a); w = b(bb) - b(a); s = b(0); dt = b(1) / 32
        for j in -190:190
            t = j * dt; u = tanh(b(pi) / 2 * sinh(t)); wt = b(pi) / 2 * cosh(t) / cosh(b(pi) / 2 * sinh(t))^2; s += wt * F(d, (l + h) / 2 + (h - l) / 2 * u)
        end; s * dt * (h - l) / 2 / w
    end
end
setprecision(BigFloat, 300) do;
    global F0 = nothing
end
for (d, x) in ((Gamma(2.5, 1.5), 3.0), (Gamma(2.5, 1.5), 0.4), (LogNormal(1.0, 0.5), 4.0))
    println("formula check ", Float64(byint(d, 0.0, 1.0, x) / ref(d, 0.0, 1.0, x) - 1))
end
laws = length(ARGS) > 0 ? [LogNormal(0.0, 5.0), LogNormal(0.0, 40.0), Gamma(400.0, 0.005), Gamma(100.0, 0.05), LogNormal(1.0, 10.0)] : [Gamma(2.0, 1.5), Gamma(0.3, 2.0), Gamma(60.0, 0.2), Gamma(1.0, 1.0), Gamma(500.0, 0.02), Gamma(3.0, 1.0e-3), LogNormal(1.0, 0.5), LogNormal(0.2, 1.5), LogNormal(2.0, 0.05), LogNormal(0.0, 5.0), LogNormal(0.0, 40.0)]
isbad(e) = isnan(e)
fs = (("cdf", (d, w, x) -> cdf(convolved(d, w), x), W.below, p -> p), ("ccdf", (d, w, x) -> ccdf(convolved(d, w), x), W.above, p -> 1 - p), ("logcdf", (d, w, x) -> logcdf(convolved(d, w), x), W.logbelow, p -> log(p)), ("logccdf", (d, w, x) -> logccdf(convolved(d, w), x), W.logabove, p -> log(1 - p)))
for d in laws
    xs = Float64[]; for q in (1.0e-300, 1.0e-100, 1.0e-12, 1.0e-3, 0.1, 0.5, 0.9, 0.99, 1 - 1.0e-6)
        push!(xs, quantile(d, q))
    end
    for q in (1.0e-12, 1.0e-60, 1.0e-250, 1.0e-320)
        lo, hi = 0.0, 1.0e200; for _ in 1:1100
            m = (lo + hi) / 2; logccdf_ad_safe(d, m) > log(q) ? (lo = m) : (hi = m)
        end; push!(xs, hi)
    end
    filter!(x -> 0 < x < 1.0e150, xs); append!(xs, [0.01, 0.5, 1.0, 1.5])
    for (n, old, new, g) in fs
        eo = en = 0.0; wo = wn = (0.0, 0.0)
        for (a, bb) in ((0.0, 1.0), (0.0, 0.01), (0.5, 7.5), (0.0, 100.0)), x0 in xs
            x = x0 + a; p = ref(d, a, bb, x); b(2.0)^-3000 < p < 1 - b(2.0)^-3000 || continue; want = g(p)
            (want isa BigFloat && isfinite(want) && (abs(want) > 1.0e-300)) || continue
            w = Uniform(a, bb); e(v) = isnan(v) ? Inf : Float64(abs((v - want) / want))
            u = e(old(d, w, x)); v = e(new(d, w, x)); u > eo && (eo = u; wo = (bb - a, x)); v > en && (en = v; wn = (bb - a, x))
        end
        println(rpad(d, 38)[1:38], " ", rpad(n, 8), " old ", rpad(round(eo, sigdigits = 2), 9), rpad(round.(wo, sigdigits = 3), 20), " new ", rpad(round(en, sigdigits = 2), 9), round.(wn, sigdigits = 3)); flush(stdout)
    end
end
