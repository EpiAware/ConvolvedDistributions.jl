# Gradients on every backend, tapes replayed elsewhere, and bounded laws.
using EpiAwareADTools, Distributions, ConvolvedDistributions, ForwardDiff, ReverseDiff, Enzyme, Mooncake, DifferentiationInterface, ADTypes
const DI = DifferentiationInterface
const D = @__DIR__
foreach(f -> include(joinpath(D, f)), ("node.jl", "batch.jl", "tails.jl", "windows.jl"))
const W = Main.Windows; const T = Main.Tails
B = ("FD" => AutoForwardDiff(), "RD" => AutoReverseDiff(), "RDc" => AutoReverseDiff(compile = true), "MR" => AutoMooncake(), "MF" => AutoMooncakeForward(), "EF" => AutoEnzyme(mode = Enzyme.Forward), "ER" => AutoEnzyme(mode = Enzyme.Reverse))
fdiff(f, q) = [(h = 1.0e-3 * max(0.1, abs(q[i])); g(s) = (r = copy(q); r[i] += s * h; f(r)); (45(g(1) - g(-1)) - 9(g(2) - g(-2)) + (g(3) - g(-3))) / 60h) for i in eachindex(q)]
# `at`: where the tape is prepared; `q`: where the gradient is asked for.
function check(name, f, q; at = q, want = fdiff(f, q), rtol = 1.0e-6)
    res = map(B) do (n, b)
        try
            p = DI.prepare_gradient(f, b, at); g = DI.gradient(f, p, b, q); isapprox(g, want; rtol, atol = 1.0e-9) ? "ok" : "BAD " * string(g)
        catch e
            "ERR " * first(replace(sprint(showerror, e), "\n" => " "), 120)
        end
    end
    println(rpad(name, 46), all(==("ok"), res) ? "all 7 ok" : join(string.(first.(B), "=", res), "  "), "   ", round.(want, sigdigits = 8))
    return flush(stdout)
end
const u = Uniform(0.0, 1.0); const days = collect(0.0:15)
for (N, L) in (("Gamma", Gamma), ("LogNormal", LogNormal)), (qn, q) in (("below", W.below), ("logbelow", W.logbelow), ("logabove", W.logabove))
    y = collect(1.0:6)
    check("$N $qn points and bounds", t -> sum(q(L(t[1], t[2]), Uniform(t[3], t[4]), [t[5], t[5] + 1.0, t[5] + 4])), [2.0, 1.5, 0.2, 1.2, 1.7])
    check("$N $qn single, points and bounds", t -> q(L(t[1], t[2]), Uniform(t[3], t[4]), t[5]), [2.0, 1.5, 0.2, 1.2, 1.7])
    check("$N $qn tape prepared far away", t -> sum(q(L(t[1], t[2]), u, y)), [2.0, 1.5]; at = [9.0, 0.2])
    check("$N $qn single, tape far away", t -> q(L(t[1], t[2]), u, 2.0), [2.0, 1.5]; at = [9.0, 0.2])
end
# An end exactly on the support, and points on and below it.
for (N, L) in (("Gamma", Gamma), ("LogNormal", LogNormal))
    check("$N ends on the support", t -> sum(W.below(L(t[1], t[2]), u, [-1.0, 0.0, 1.0, 2.0])), [2.0, 1.5])
    check("$N ccdf, end on the support, in its bounds", t -> sum(W.above(L(t[1], t[2]), Uniform(t[3], t[3] + 1), [1.0, 2.0])), [2.5, 1.5, 0.0])
end
# Second derivatives.
for (N, L) in (("Gamma", Gamma), ("LogNormal", LogNormal))
    f = t -> sum(W.logbelow(L(t[1], t[2]), Uniform(0 * t[3], t[3]), [1.0, 2.0, 3.0]))
    H = try
        ForwardDiff.hessian(f, [2.0, 1.5, 1.0])
    catch e
        println(N, " hessian ", first(sprint(showerror, e), 150)); continue
    end
    HF = reduce(hcat, [fdiff(t -> ForwardDiff.gradient(f, t)[i], [2.0, 1.5, 1.0]) for i in 1:3]); println("$N second derivatives, largest error ", maximum(abs.(H - HF)))
end
# The CensoredDistributions cases: intervals of one day.
score(d) = (
    c = W.below(d, u, days); s = W.above(d, u, days); r = 0 * c[1]; for i in 2:16
        r += log(c[i] > 0.5 ? s[i - 1] - s[i] : c[i] - c[i - 1])
    end; r
)
c1 = t -> score(truncated_ad_safe(Gamma(t[1], t[2]); upper = 15.0)); c2 = t -> score(censored(Gamma(t[1], t[2]); upper = 15.0)); c3 = t -> score(truncated_ad_safe(Gamma(t[1], 2.0); upper = 10t[2]))
for (n, f, v, g) in (("truncated at 15", c1, -58.9314301, [11.656786, 26.48262]), ("censored at 15", c2, -58.93892296, [11.641954, 26.437198]), ("truncated at 10θ", c3, -50.05247373, [7.5582368, -0.31257946]))
    println(
        n, " value ", try
            f([2.0, 1.5])
        catch e
            first(sprint(showerror, e), 300)
        end, " wanted ", v
    ); check(n, f, [2.0, 1.5]; want = g)
end
for b in (14.4, 14.9)
    check("bound of a truncated Gamma at $b", t -> score(truncated_ad_safe(Gamma(2.0, 2.0); upper = t[1])), [b])
end
for (lo, hi) in ((1.5, Inf), (1.5, 9.0), (2.0, 9.0)), mk in (truncated_ad_safe, censored)
    x = collect(1.0:12); d0(t) = mk(Gamma(t[1], t[2]), lo + 0 * t[1], hi)
    ref = [(h = X; n = 20000; sum(cdf(mk(Gamma(2.0, 1.5), lo, hi), X - 1 + (k - 0.5) / n) for k in 1:n) / n) for X in x]
    try
        println(nameof(mk), " ", (lo, hi), " largest value error against midpoint sums ", maximum(abs.(W.below(d0([2.0, 1.5]), u, x) - ref)))
    catch e
        println(first(sprint(showerror, e), 200))
    end
    check("$(nameof(mk)) $lo $hi", t -> sum(W.below(mk(Gamma(t[1], t[2]), lo, hi), u, x)), [2.0, 1.5])
end
# The coordinator's case: the mass at a censoring point.
check("mass at the censoring point", q -> T.logabove(Gamma(q[1] + 1, q[2]), 2.5), [1.0, 1.1]; want = [0.80374, 1.4348], rtol = 1.0e-4)

# Values with every pairing of tails, wide windows included, by midpoint sums.
for d in (Gamma(2.0, 1.5), Gamma(100.0, 0.05), LogNormal(1.0, 0.5)), w in (1.0, 7.0, 100.0)
    x = [0.3, 1.0, 2.0, 4.0, 6.0, 12.0, 60.0, 99.0]
    n = 40000
    sums = [sum(cdf(d, X - w * (k - 0.5) / n) for k in 1:n) / n for X in x]
    println(d, " width ", w, " ", maximum(abs.(W.below(d, Uniform(0.0, w), x) - sums)))
end
