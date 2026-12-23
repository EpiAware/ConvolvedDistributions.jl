# Which special cases a tolerance of 1e-6 in values and 1e-4 in gradients needs,
# on delays that common models use and on what a sampler might try.
using EpiAwareADTools, Distributions, ConvolvedDistributions, ForwardDiff
using SpecialFunctions: SpecialFunctions
const D = @__DIR__
foreach(f -> include(joinpath(D, f)), ("node.jl", "batch.jl", "tails.jl", "windows.jl", "lean.jl"))
const NEW = Main.Windows
const LEAN = Main.Lean
setprecision(BigFloat, 2200)
const b = big
function P(k, y)
    y <= 0 && return b(0)
    s = t = b(1)
    n = 0
    while t > s * b(2.0)^-2190
        n += 1
        t *= y / (k + n)
        s += t
    end
    return exp(k * log(y) - y) * s / SpecialFunctions.gamma(k + 1)
end
function Phi(z)
    s = t = b(z)
    n = 1
    while abs(t) > b(2.0)^-2190
        n += 2
        t *= z * z / n
        s += t
    end
    return b(1) / 2 + s * exp(-b(z)^2 / 2) / sqrt(2 * b(pi))
end
F(::Type{Gamma}, q, t) = P(q[1], t / q[2])
G(::Type{Gamma}, q, t) = P(q[1] + 1, t / q[2]), q[1] * q[2]
F(::Type{LogNormal}, q, t) = t <= 0 ? b(0) : Phi((log(t) - q[1]) / q[2])
G(::Type{LogNormal}, q, t) =
    (t <= 0 ? b(0) : Phi((log(t) - q[1]) / q[2] - q[2])), exp(q[1] + q[2]^2 / 2)
K(L, q, t) = t <= 0 ? b(0) : ((g, m) = G(L, q, t); t * F(L, q, t) - m * g)
window(L, q, w, x) = (K(L, q, x) - K(L, q, x - w)) / w
slope(f, q, i) = (δ = b(10.0)^-60; e = [j == i ? δ : b(0) for j in 1:2]; (f(q + e) - f(q - e)) / 2δ)

common = [
    (Gamma, [5.807, 0.948]), (Gamma, [2.8, 1.7]), (Gamma, [1.0, 7.0]), (Gamma, [4.0, 4.5]),
    (Gamma, [0.8, 6.0]), (Gamma, [15.0, 0.35]), (LogNormal, [1.621, 0.418]),
    (LogNormal, [0.58, 0.47]), (LogNormal, [2.9, 0.5]), (LogNormal, [1.4, 1.0]),
    (LogNormal, [2.2, 0.9]), (LogNormal, [0.2, 0.3]),
]
tried = [
    (Gamma, [0.1, 40.0]), (Gamma, [0.02, 5.0]), (Gamma, [100.0, 0.05]), (Gamma, [200.0, 0.5]),
    (Gamma, [2.0, 0.01]), (Gamma, [1.5, 300.0]), (LogNormal, [-3.0, 0.2]),
    (LogNormal, [5.0, 0.1]), (LogNormal, [1.0, 3.0]), (LogNormal, [0.0, 6.0]),
    (LogNormal, [2.0, 0.03]), (LogNormal, [1.0, 40.0]),
]
widths = [("day", 1.0), ("week", 7.0), ("hour", 1 / 24), ("minute", 1 / 1440)]
quantities = (("cdf", identity, :below), ("ccdf", p -> 1 - p, :above),
    ("logcdf", log, :logbelow), ("logccdf", p -> log(1 - p), :logabove))
old = Dict(:below => cdf, :above => ccdf, :logbelow => logcdf, :logabove => logccdf)
function errors(laws, floor)
    for (n, g, name) in quantities, (which, f) in (
            ("today", (d, u, x) -> old[name](convolved(d, u), x)),
            ("trial", getfield(NEW, name)), ("lean", getfield(LEAN, name)),
        )
        worst = Dict{String, Tuple{Float64, Any}}("v" => (0.0, nothing), "g" => (0.0, nothing))
        broken = 0
        for (L, q) in laws, (wn, w) in widths, x in (0.5, 1.0, 2.0, 3.0, 7.0, 14.0, 21.0, 40.0, 80.0)
            p = window(L, b.(q), b(w), b(x))
            u = Uniform(0.0, w)
            here = [wn, x, L, q]
            y = try f(L(q...), u, x) catch; NaN end
            dy = try ForwardDiff.gradient(t -> f(L(t[1], t[2]), u, x), q) catch; [NaN, NaN] end
            broken += !(isfinite(y) || (startswith(n, "log") && min(p, 1 - p) == 0)) || !all(isfinite, dy)
            floor < p && floor < 1 - p || continue
            want = g(p)
            dwant = [slope(r -> g(window(L, r, b(w), b(x))), b.(q), i) for i in 1:2]
            e = Float64(abs(y / want - 1))
            # A parameter's share, against the larger of the two.
            s = maximum(abs, dwant)
            de = Float64(maximum(abs.(dy .- dwant)) / s)
            e > worst["v"][1] && (worst["v"] = (e, here))
            de > worst["g"][1] && (worst["g"] = (de, here))
        end
        println(rpad(n, 8), rpad(which, 6), " value ", rpad(round(worst["v"][1]; sigdigits = 2), 8), worst["v"][2],
            "  gradient ", rpad(round(worst["g"][1]; sigdigits = 2), 8), worst["g"][2], "  not finite ", broken)
        flush(stdout)
    end
end
for (n, laws) in (("common delays", common), ("what a sampler tries", tried)), floor in (1.0e-9, 1.0e-100)
    println("== ", n, ", probabilities down to ", floor)
    errors(laws, floor)
end
