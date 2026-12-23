# Microseconds for the value and gradient, today's code and the trial's.
using EpiAwareADTools, Distributions, ConvolvedDistributions, ForwardDiff, ReverseDiff, Enzyme, Mooncake, DifferentiationInterface, ADTypes
const DI = DifferentiationInterface
const D = @__DIR__
foreach(f -> include(joinpath(D, f)), ("node.jl", "batch.jl", "tails.jl", "windows.jl", "lean.jl"))
const W = Main.Windows
B = ("FD" => AutoForwardDiff(), "RD" => AutoReverseDiff(), "MR" => AutoMooncake(), "MF" => AutoMooncakeForward(), "EF" => AutoEnzyme(mode = Enzyme.Forward), "ER" => AutoEnzyme(mode = Enzyme.Reverse))
r(x) = lpad(isnan(x) ? "ERR" : string(round(x, sigdigits = 3)), 7)
const xs = collect(1.0:30.0); const u = Uniform(0.0, 1.0)
println(rpad("30 days", 26), " value | ", join(first.(B), "      "), "     replay")
# The versions take turns, as the speed of a shared machine drifts.
function race(gs)
    foreach(g -> g(), gs)
    m = map(gs) do g
        n = 1
        while (@elapsed for _ in 1:n
                g()
            end) < 2.0e-4
            n *= 2
        end
        n
    end
    times = fill(Inf, length(gs))
    for _ in 1:400, i in eachindex(gs)
        t = @elapsed for _ in 1:m[i]
            gs[i]()
        end
        times[i] = min(times[i], 1.0e6t / m[i])
    end
    return times
end
function show_(L, θ, n, sh, fo, fn, fl, g0, xs)
    fs = [fo, fn, fl]
    out = [[t] for t in race([() -> f(θ, xs) for f in fs])]
    for (bn, b) in (B..., "replay" => AutoReverseDiff(compile = true))
        gs = map(fs) do f
            if bn == "replay"
                h = t -> f(t, xs)
                p = DI.prepare_gradient(h, b, θ)
                () -> DI.gradient(h, p, b, θ)
            else
                p = DI.prepare_gradient(f, b, θ, DI.Constant(xs))
                () -> DI.gradient(f, p, b, θ, DI.Constant(xs))
            end
        end
        for g in gs
            isapprox(g(), g0; rtol = 1.0e-6) || println("WRONG ", bn, g(), g0)
        end
        foreach(push!, out, race(gs))
    end
    for (w, o) in zip(("today", "trial", "lean"), out)
        println(
            rpad(string(nameof(L)), 10), rpad(n, 8), rpad(sh, 7),
            rpad(w, 6), join(r.(o), " ")
        )
    end
    flush(stdout)
    return
end
const T_ = Main.Tails
const LEAN = Main.Lean
const ts = [0.37k for k in 1:50]
for (L, θ) in ((:LogNormal, [1.0, 0.5]), (:Gamma, [2.0, 1.5]))
    for (n, name, hook) in (
            (:cdf, :below, :cdf_ad_safe), (:ccdf, :above, :ccdf_ad_safe),
            (:logcdf, :logbelow, :logcdf_ad_safe),
            (:logccdf, :logabove, :logccdf_ad_safe),
        )
        law = :($L(t[1], t[2]))
        rows = (
            ("tail", :ts, f -> :((t, x) -> sum(z -> $f($law, z), x)), hook, :(T_.$name), :(LEAN.$name)),
            ("single", :xs, f -> :((t, x) -> sum(z -> $f($law, u, z), x)), nothing, :(W.$name), :(LEAN.$name)),
            ("batch", :xs, f -> :((t, x) -> sum($f($law, u, x))), nothing, :(W.$name), :(LEAN.$name)),
        )
        for (sh, x, make, today, trial, lean) in rows
            old = sh == "tail" ? make(today) :
                sh == "single" ? :((t, x) -> sum(z -> $n(convolved($law, u), z), x)) :
                :((t, x) -> sum($n(convolved($law, u), x)))
            @eval let fo = $old, fn = $(make(trial)), fl = $(make(lean))
                g0 = ForwardDiff.gradient(t -> fo(t, $x), $θ)
                show_($L, $θ, $(string(n)), $sh, fo, fn, fl, g0, $x)
            end
        end
    end
end
