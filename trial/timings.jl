# Microseconds for the value and gradient, today's code and the trial's.
using EpiAwareADTools, Distributions, ConvolvedDistributions, ForwardDiff, ReverseDiff, Enzyme, Mooncake, DifferentiationInterface, ADTypes
const DI = DifferentiationInterface
const D = @__DIR__
foreach(f -> include(joinpath(D, f)), ("node.jl", "batch.jl", "tails.jl", "windows.jl"))
const W = Main.Windows
best(g; n = 60) = (
    g(); m = 1; while (
            @elapsed for _ in 1:m
                g()
            end
        ) < 5.0e-4
        m *= 2
    end; minimum(
        @elapsed(
            for _ in 1:m
                g()
            end
        ) for _ in 1:n
    ) / m * 1.0e6
)
B = ("FD" => AutoForwardDiff(), "RD" => AutoReverseDiff(), "MR" => AutoMooncake(), "MF" => AutoMooncakeForward(), "EF" => AutoEnzyme(mode = Enzyme.Forward), "ER" => AutoEnzyme(mode = Enzyme.Reverse))
r(x) = lpad(isnan(x) ? "ERR" : string(round(x, sigdigits = 3)), 7)
const xs = collect(1.0:30.0); const u = Uniform(0.0, 1.0)
println(rpad("30 days", 26), " value | ", join(first.(B), "      "), "     replay")
function show_(L, θ, n, sh, fo, fn, g0, xs)
    for (w, f) in (("old", fo), ("new", fn))
        out = [best(() -> f(θ, xs))]; bad = String[]
        for (bn, b) in B
            try
                p = DI.prepare_gradient(f, b, θ, DI.Constant(xs)); g = DI.gradient(f, p, b, θ, DI.Constant(xs)); isapprox(g, g0; rtol = 1.0e-9)||push!(bad, bn * string(g, g0)); push!(out, best(() -> DI.gradient(f, p, b, θ, DI.Constant(xs))))
            catch e
                push!(out, NaN); push!(bad, bn * " " * first(replace(sprint(showerror, e), "\n" => " "), 200))
            end
        end
        # Replays of a compiled tape, with the points in a closure as a model has them.
        let h = t -> f(t, xs), p = DI.prepare_gradient(h, AutoReverseDiff(compile = true), θ)
            g = DI.gradient(h, p, AutoReverseDiff(compile = true), θ); isapprox(g, g0; rtol = 1.0e-9)||push!(bad, "replay" * string(g, g0)); push!(out, best(() -> DI.gradient(h, p, AutoReverseDiff(compile = true), θ)))
        end
        println(rpad(string(nameof(L)), 9), " ", rpad(n, 8), rpad(sh, 7), " ", w, " ", join(r.(out), " "), "  ", isempty(bad) ? "" : bad); flush(stdout)
    end
    return
end
const T_ = Main.Tails
const ts = [0.37k for k in 1:50]
for (L, θ) in ((:LogNormal, [1.0, 0.5]), (:Gamma, [2.0, 1.5]))
    for (n, old, new) in (("cdf", :cdf_ad_safe, :(T_.below)), ("ccdf", :ccdf_ad_safe, :(T_.above)), ("logcdf", :logcdf_ad_safe, :(T_.logbelow)), ("logccdf", :logccdf_ad_safe, :(T_.logabove)))
        @eval let fo = (t, x) -> sum(z -> $old($L(t[1], t[2]), z), x), fn = (t, x) -> sum(z -> $new($L(t[1], t[2]), z), x)
            show_($L, $θ, $n, "tail", fo, fn, ForwardDiff.gradient(t -> fo(t, ts), $θ), ts)
        end
    end
    for (n, old, new) in (("cdf", :cdf, :(W.below)), ("ccdf", :ccdf, :(W.above)), ("logcdf", :logcdf, :(W.logbelow)), ("logccdf", :logccdf, :(W.logabove)))
        @eval let fo = (t, x) -> sum(z -> $old(convolved($L(t[1], t[2]), u), z), x), fn = (t, x) -> sum(z -> $new($L(t[1], t[2]), u, z), x)
            show_($L, $θ, $n, "single", fo, fn, ForwardDiff.gradient(t -> fo(t, xs), $θ), xs)
        end
        @eval let fo = (t, x) -> sum($old(convolved($L(t[1], t[2]), u), x)), fn = (t, x) -> sum($new($L(t[1], t[2]), u, x))
            show_($L, $θ, $n, "batch", fo, fn, ForwardDiff.gradient(t -> fo(t, xs), $θ), xs)
        end
    end
end
