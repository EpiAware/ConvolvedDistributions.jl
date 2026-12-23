# A window over a LogNormal with no branch on a value, for a tracer such as
# Reactant. It has the main formula only: no short rule for a narrow window and
# no logs for an underflow, as `ifelse` would have to work out both every time.
using ConvolvedDistributions, Distributions, EpiAwareADTools, ForwardDiff
using SpecialFunctions: erfc
foreach(
    f -> include(joinpath(@__DIR__, f)),
    ("node.jl", "batch.jl", "tails.jl", "windows.jl")
)
const W = Main.Windows
function lognormal_window(x, a, b, μ, σ)
    w = b - a
    h = x - a
    l = h - w
    z(t) = (log(ifelse(t > 0, t, one(t))) - μ) / σ
    z_h, z_l = z(h), z(l)
    s = ifelse(z_h > 0, -1, 1)
    r = ifelse(z_h > σ, -1, 1)
    tail(sign, z, t) =
        ifelse(t > 0, erfc(-sign * z / sqrt(2.0)) / 2, ifelse(sign > 0, 0.0, 1.0))
    E = exp(μ + σ^2 / 2) * r * (tail(r, z_h - σ, h) - tail(r, z_l - σ, l))
    v = (h * tail(s, z_h, h) - l * tail(s, z_l, l) - s * E) / w
    return ifelse(h > 0, ifelse(s > 0, v, 1 - v), 0.0)
end
xs = collect(1.0:30.0)
u = Uniform(0.0, 1.0)
new = W.below(LogNormal(1.0, 0.5), u, xs)
println(maximum(abs.(lognormal_window.(xs, 0.0, 1.0, 1.0, 0.5) .- new)))
one_by_one(x, p) = sum(z -> W.below(LogNormal(p[1], p[2]), Uniform(0.0, 1.0), z), x)
no_branch(x, p) = sum(z -> lognormal_window(z, 0.0, 1.0, p[1], p[2]), x)
batch(x, p) = sum(W.below(LogNormal(p[1], p[2]), Uniform(0.0, 1.0), x))
function best(g)
    g()
    return minimum(@elapsed(for _ in 1:200
        g()
    end) for _ in 1:200) / 200 * 1.0e6
end
for (n, f) in (("one by one", one_by_one), ("no branch", no_branch), ("batch", batch))
    g = p -> f(xs, p)
    println(
        n, "  value ", best(() -> g([1.0, 0.5])), " ForwardDiff ",
        best(() -> ForwardDiff.gradient(g, [1.0, 0.5]))
    )
end
