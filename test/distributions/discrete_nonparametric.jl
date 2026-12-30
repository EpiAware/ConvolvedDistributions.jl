@testsnippet AtomCases begin
    using Distributions

    # Brute-force reference: every atom of `a` against every atom of `b`
    # under `op`, keyed on the rounded value so one-ulp neighbours land on
    # one key, exactly what the package's own merge must reproduce.
    function brute_force_atoms(op, a, b)
        acc = Dict{Float64, Float64}()
        for (x, px) in zip(support(a), probs(a)),
                (y, py) in zip(support(b), probs(b))

            k = round(op(x, y); digits = 9)
            acc[k] = get(acc, k, 0.0) + px * py
        end
        return acc
    end

    # The collapsed atom set must carry the reference's atoms (up to the
    # one-ulp differences the rounding above absorbs) and masses, and a
    # lookup on each of its own support points must reproduce its mass:
    # `pdf` on an atom set is an exact-equality lookup, as it is on a
    # `DiscreteNonParametric` itself.
    function check_atoms(d, ref)
        atoms = ConvolvedDistributions._maybe_analytic(d)
        ks = sort(collect(keys(ref)))
        @test length(support(atoms)) == length(ks)
        @test support(atoms) ≈ ks
        @test probs(atoms) ≈ [ref[k] for k in ks]
        @test sum(probs(atoms)) ≈ 1.0
        for (x, p) in zip(support(atoms), probs(atoms))
            @test pdf(d, x) ≈ p
        end
        return nothing
    end

    a3 = DiscreteNonParametric([0.0, 1.0, 2.0], [0.2, 0.3, 0.5])
    half = DiscreteNonParametric([0.0, 0.5, 1.0], [0.2, 0.3, 0.5])
    thirds = DiscreteNonParametric([0.3, 0.6, 1.2, 2.4], [0.1, 0.2, 0.3, 0.4])
    positive = DiscreteNonParametric([0.5, 1.0, 2.5], [0.25, 0.5, 0.25])
end

@testitem "two DiscreteNonParametric components collapse exactly" setup = [AtomCases] begin
    using ConvolvedDistributions: evaluation_path, is_exact

    d = convolved(a3, a3)
    truth = [0.04, 0.12, 0.29, 0.3, 0.25]
    @test evaluation_path(d) === :analytic
    @test is_exact(d)
    @test Distributions.value_support(typeof(d)) === Continuous
    @test [pdf(d, x) for x in 0.0:4.0] ≈ truth
    @test [cdf(d, x) for x in 0.0:4.0] ≈ cumsum(truth)
    @test [logpdf(d, x) for x in 0.0:4.0] ≈ log.(truth)
    @test pdf(d, 0.5) == 0.0
    @test logpdf(d, 0.5) == -Inf
    @test ccdf(d, 2.0) ≈ 0.55
    @test mean(d) ≈ 2 * mean(a3)
    @test var(d) ≈ 2 * var(a3)
    @test minimum(d) == 0.0
    @test maximum(d) == 4.0
    @test quantile(d, 0.5) == 3.0
    @test quantile(d, 0.1) == 1.0

    # The closed form is what `strict = true` promises.
    @test convolved(a3, a3; strict = true) isa ConvolvedDistributions.Convolved
    ConvolvedDistributions.TestUtils.test_analytic_skips_quadrature(d; x = 2.0)
end

@testitem "DiscreteNonParametric collapse handles any grid" setup = [AtomCases] begin
    using ConvolvedDistributions: is_exact

    # A non-integer grid, a mismatched pair of grids, and an irregular one.
    for (x, y) in ((half, half), (half, thirds), (thirds, a3))
        d = convolved(x, y)
        @test is_exact(d)
        check_atoms(d, brute_force_atoms(+, x, y))
    end

    # Coincident sums from different atom pairs merge into one atom: the
    # mass at 1.0 comes from both 0.0 + 1.0 and 0.5 + 0.5.
    d = convolved(half, half)
    @test pdf(d, 1.0) ≈ 0.2 * 0.5 + 0.3 * 0.3 + 0.5 * 0.2
    @test length(support(ConvolvedDistributions._maybe_analytic(d))) == 5

    # Sums that differ by one ulp (`0.1 + 0.5` and `0.2 + 0.4`) are one
    # atom, not two, carrying the mass of both pairs.
    x = DiscreteNonParametric([0.1, 0.2], [0.5, 0.5])
    y = DiscreteNonParametric([0.4, 0.5], [0.5, 0.5])
    dxy = convolved(x, y)
    atoms = ConvolvedDistributions._maybe_analytic(dxy)
    @test length(support(atoms)) == 3
    @test probs(atoms) ≈ [0.25, 0.5, 0.25]
    @test pdf(dxy, 0.6) ≈ 0.5

    # Atoms in a dense run each within `tol` of their neighbour must not
    # chain transitively into a single group when their total span exceeds
    # `tol`.
    step = 40 * eps(Float64)
    xs = [1.0 + k * step for k in 0:5]
    ws = fill(1.0 / length(xs), length(xs))
    merged = ConvolvedDistributions._merge_atoms(xs, ws)
    @test length(support(merged)) == 3
    @test probs(merged) ≈ [2 / 6, 2 / 6, 2 / 6]
    @test sum(probs(merged)) ≈ 1.0
end

@testitem "DiscreteNonParametric sums tell rounding from a real difference" begin
    using Distributions
    atoms(xs) = DiscreteNonParametric(xs, fill(1 / length(xs), length(xs)))

    # `0.1 + 0.2` is not `0.3` in floating point, but it is the same point.
    d = convolved(atoms([0.1, 0.2]), atoms([0.1, 0.2]))
    @test pdf(d, 0.3) ≈ 0.5
    @test logpdf(d, 0.3) ≈ log(0.5)
    @test pdf(d, [0.2, 0.3, 0.4]) ≈ [0.25, 0.5, 0.25]
    @test cdf(d, 0.3) ≈ 0.75
    @test ccdf(d, 0.3) ≈ 0.25
    @test pdf(d, 0.3 + 1.0e-9) == 0
    @test cdf(d, 0.3 - 1.0e-9) ≈ 0.25
    @test pdf(difference(atoms([1.1, 2.3]), atoms([1.0, 2.0])), 0.1) ≈ 0.25
    @test cdf(difference(atoms([1.1, 2.3]), atoms([1.0, 2.0])), 0.1) ≈ 0.5
    @test pdf(product(atoms([0.1, 0.7]), atoms([3.0, 5.0])), 0.3) ≈ 0.25
    @test pdf(ratio(atoms([0.3, 0.7]), atoms([0.1, 1.0])), 3.0) ≈ 0.25
    @test quantile(d, 0.5) ≈ 0.3
    three = convolved(atoms([0.1, 0.2]), atoms([0.1, 0.2]), atoms([0.3]))
    @test pdf(three, 0.6) ≈ 0.5

    # Points far smaller than the largest one are still apart.
    d = convolved(
        DiscreteNonParametric([1.0, 2.0, 2.0e8], [0.4, 0.4, 0.2]),
        atoms([0.0, 1.0])
    )
    @test pdf.(d, 1:3) ≈ [0.2, 0.4, 0.2]
    small = atoms([1.0e-5, 2.0e-5])
    @test cdf(product(small, small), 1.5e-10) ≈ 0.25
end

@testitem "DiscreteNonParametric collapse folds n-ary and nests" setup = [AtomCases] begin
    using ConvolvedDistributions: evaluation_path, is_exact

    # Three atom sets fold pairwise into one.
    d3 = convolved(a3, half, thirds)
    @test evaluation_path(d3) === :analytic
    two = ConvolvedDistributions._maybe_analytic(convolved(a3, half))
    check_atoms(d3, brute_force_atoms(+, two, thirds))

    # Two atom sets and an integer-lattice count: the atom sets collapse,
    # and the residue is the mixed fold, which evaluates the collapsed
    # atom set pointwise.
    dm = convolved(a3, a3, Poisson(2.0))
    aa = ConvolvedDistributions._maybe_analytic(convolved(a3, a3))
    for k in 0:8
        ref = sum(
            pdf(aa, j) * pdf(Poisson(2.0), k - j) for j in 0:min(k, 4)
        )
        @test pdf(dm, k) ≈ ref
    end

    # A collapsed pair nests as a component of a further sum, collapsing
    # again with the outer atom set.
    inner = convolved(a3, half)
    outer = convolved(inner, thirds)
    @test evaluation_path(outer) === :analytic
    check_atoms(
        outer,
        brute_force_atoms(
            +, ConvolvedDistributions._maybe_analytic(inner), thirds
        )
    )
    @test pdf(outer, 1.3) ≈ pdf(d3, 1.3)

    # Nested or flat, the atoms go into a continuous component and the rest is
    # integrated.
    numeric = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
    flat = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4), thirds)
    @test evaluation_path(flat) === :numeric
    @test pdf(convolved(numeric, thirds), 3.0) ≈ pdf(flat, 3.0)
    s, p = support(thirds), probs(thirds)
    @test pdf(flat, 3.0) ≈
        sum(p[i] * pdf(numeric, 3.0 - s[i]) for i in 1:4) rtol = 1.0e-4
    @test cdf(flat, 3.0) ≈
        sum(p[i] * cdf(numeric, 3.0 - s[i]) for i in 1:4) rtol = 1.0e-4

    # The other members resolve a nested closed form the same way (both
    # argument orders, and `nothing` when the inner combination has no
    # closed form).
    @test evaluation_path(convolved(thirds, inner)) === :analytic
    @test pdf(convolved(thirds, inner), 1.3) ≈ pdf(outer, 1.3)
    @test ConvolvedDistributions.convolve_pair(thirds, numeric) === nothing
    @test ConvolvedDistributions.convolve_pair(numeric, thirds) === nothing
    @test evaluation_path(difference(inner, thirds)) === :analytic
    @test evaluation_path(difference(thirds, inner)) === :analytic
    @test pdf(difference(inner, thirds), 0.7) ≈
        pdf(difference(two, thirds), 0.7)
    @test ConvolvedDistributions.difference_pair(thirds, numeric) === nothing
    @test ConvolvedDistributions.difference_pair(numeric, thirds) === nothing
    pos_inner = convolved(positive, positive)
    @test evaluation_path(product(pos_inner, thirds)) === :analytic
    @test evaluation_path(product(thirds, pos_inner)) === :analytic
    @test ConvolvedDistributions.product_pair(thirds, numeric) === nothing
    @test ConvolvedDistributions.product_pair(numeric, thirds) === nothing
    @test evaluation_path(ratio(pos_inner, positive)) === :analytic
    @test ConvolvedDistributions.ratio_pair(numeric, positive) === nothing
end

@testitem "difference/product/ratio of DiscreteNonParametric pairs" setup = [AtomCases] begin
    using ConvolvedDistributions: evaluation_path, is_exact

    dd = difference(thirds, half)
    @test evaluation_path(dd) === :analytic
    @test is_exact(dd)
    check_atoms(dd, brute_force_atoms(-, thirds, half))
    @test mean(dd) ≈ mean(thirds) - mean(half)

    dp = product(thirds, positive)
    @test evaluation_path(dp) === :analytic
    @test is_exact(dp)
    check_atoms(dp, brute_force_atoms(*, thirds, positive))
    @test mean(dp) ≈ mean(thirds) * mean(positive)

    dr = ratio(thirds, positive)
    @test evaluation_path(dr) === :analytic
    @test is_exact(dr)
    check_atoms(dr, brute_force_atoms(/, thirds, positive))
    # The analytic ratio delegates its moments to the collapsed atom set.
    @test mean(dr) ≈ sum(
        px * py * x / y
            for (x, px) in zip(support(thirds), probs(thirds)),
            (y, py) in zip(support(positive), probs(positive))
    )

    # A denominator with an atom at zero is still rejected up front.
    @test_throws ArgumentError ratio(thirds, a3)
    @test ConvolvedDistributions.ratio_pair(thirds, a3) === nothing
end

@testitem "DiscreteNonParametric next to a continuous component is a mixture" setup = [AtomCases] begin
    using ConvolvedDistributions: evaluation_path, is_exact

    g = Gamma(2.0, 1.0)
    s, p = support(half), probs(half)

    d = convolved(half, g)
    @test evaluation_path(d) === :analytic
    @test is_exact(d)
    for z in (0.25, 1.0, 2.5, 6.0)
        @test pdf(d, z) ≈ sum(p[i] * pdf(g, z - s[i]) for i in 1:3)
        @test cdf(d, z) ≈ sum(p[i] * cdf(g, z - s[i]) for i in 1:3)
        @test pdf(convolved(g, half), z) ≈ pdf(d, z)
        @test ccdf(d, z) ≈ 1 - cdf(d, z)
    end
    @test mean(d) ≈ mean(half) + mean(g)
    @test var(d) ≈ var(half) + var(g)
    @test quantile(d, 0.5) ≈ quantile(
        ConvolvedDistributions._maybe_analytic(d), 0.5
    )
    ConvolvedDistributions.TestUtils.test_analytic_skips_quadrature(
        d; x = 1.0
    )

    # Both orders of the difference reflect correctly.
    dxy = difference(half, g)
    dyx = difference(g, half)
    for z in (-3.0, -0.5, 0.25, 1.0)
        @test pdf(dxy, z) ≈ sum(p[i] * pdf(g, s[i] - z) for i in 1:3)
        @test pdf(dyx, -z) ≈ pdf(dxy, z)
        @test cdf(dxy, z) ≈ sum(p[i] * ccdf(g, s[i] - z) for i in 1:3)
    end
    @test mean(dxy) ≈ mean(half) - mean(g)

    # A product scales the continuous factor by each positive atom.
    sp, pp = support(positive), probs(positive)
    dp = product(positive, g)
    @test evaluation_path(dp) === :analytic
    for z in (0.5, 2.0, 7.0)
        @test pdf(dp, z) ≈ sum(pp[i] * pdf(g, z / sp[i]) / sp[i] for i in 1:3)
        @test pdf(product(g, positive), z) ≈ pdf(dp, z)
        @test cdf(dp, z) ≈ sum(pp[i] * cdf(g, z / sp[i]) for i in 1:3)
    end
    @test mean(dp) ≈ mean(positive) * mean(g)

    # A ratio with an atom-set denominator scales the numerator by each
    # reciprocal atom; the other way round has no closed form.
    dr = ratio(g, positive)
    @test evaluation_path(dr) === :analytic
    for z in (0.5, 2.0, 7.0)
        @test pdf(dr, z) ≈ sum(pp[i] * pdf(g, z * sp[i]) * sp[i] for i in 1:3)
        @test cdf(dr, z) ≈ sum(pp[i] * cdf(g, z * sp[i]) for i in 1:3)
    end
    @test ConvolvedDistributions.ratio_pair(positive, g) === nothing
    @test ConvolvedDistributions.ratio_pair(g, a3) === nothing
end

@testitem "the survival of point masses and a delay is accurate far out" begin
    using Distributions
    atoms, weights = [0.5, 1.0, 2.0], [0.2, 0.3, 0.5]
    A = DiscreteNonParametric(atoms, weights)
    for Y in (Gamma(2.0, 1.0), LogNormal(0.5, 0.6), Weibull(1.5, 2.0))
        average(f) = sum(w * f(a) for (a, w) in zip(atoms, weights))
        for z in (3.0, 20.0, 60.0)
            d = convolved(A, Y)
            @test ccdf(d, z) ≈ average(a -> ccdf(Y, z - a))
            @test logccdf(d, z) ≈ log(average(a -> ccdf(Y, z - a)))
            @test ccdf(difference(Y, A), z) ≈ average(a -> ccdf(Y, z + a))
            @test cdf(difference(A, Y), -z) ≈ average(a -> ccdf(Y, a + z))
            @test ccdf(product(A, Y), z) ≈ average(a -> ccdf(Y, z / a))
            @test ccdf(ratio(Y, A), z) ≈ average(a -> ccdf(Y, z * a))
        end
    end
end

@testitem "The mixture of a table and a law: bounds, quantiles, sampling" setup = [AtomCases] begin
    using Random: MersenneTwister
    using Statistics: mean as smean, var as svar

    g = Gamma(2.0, 1.0)
    u = Uniform(0.0, 1.0)

    # Positive-scale mixture over a bounded base exercises both support-end
    # saturation arms (`yp < lo` and `yp > hi`), bounds, and log quantities.
    d_pos = convolved(half, u)
    m_pos = ConvolvedDistributions._maybe_analytic(d_pos)
    @test minimum(m_pos) == 0.0
    @test maximum(m_pos) == 2.0
    @test insupport(m_pos, 0.5)
    @test !insupport(m_pos, -0.1)
    @test !insupport(m_pos, 2.1)
    @test pdf(m_pos, -0.5) == 0.0
    @test logpdf(m_pos, 0.75) ≈ log(pdf(m_pos, 0.75))
    @test cdf(m_pos, -0.5) == 0.0
    @test cdf(m_pos, 2.5) == 1.0
    @test cdf(m_pos, 0.75) ≈ 0.2 * 0.75 + 0.3 * 0.25
    @test logcdf(m_pos, 0.75) ≈ log(cdf(m_pos, 0.75))
    @test logccdf(m_pos, 0.75) ≈ log(ccdf(m_pos, 0.75))
    @test std(m_pos) ≈ sqrt(var(m_pos))

    # Negative-scale mixture over a bounded base exercises the reflected
    # support swap, both reflected saturation arms, and negative-scale
    # quantile bisection.
    d_neg = difference(half, u)
    m_neg = ConvolvedDistributions._maybe_analytic(d_neg)
    @test minimum(m_neg) == -1.0
    @test maximum(m_neg) == 1.0
    @test insupport(m_neg, 0.0)
    @test !insupport(m_neg, -1.5)
    @test !insupport(m_neg, 1.5)
    @test cdf(m_neg, -1.5) == 0.0
    @test cdf(m_neg, 1.5) == 1.0
    q_neg = quantile(m_neg, 0.4)
    @test cdf(m_neg, q_neg) ≈ 0.4 atol = 1.0e-10
    @test_throws ArgumentError quantile(m_neg, -0.1)
    @test_throws ArgumentError quantile(m_neg, 1.1)

    # Single-atom mixture hits the degenerate bracket (`lo == hi`) in
    # `quantile` directly.
    single = DiscreteNonParametric([1.5], [1.0])
    m_single = ConvolvedDistributions._maybe_analytic(convolved(single, g))
    @test quantile(m_single, 0.5) ≈ 1.5 + quantile(g, 0.5)

    # Draws match the analytic moments, with a positive and a negative scale.
    rng = MersenneTwister(2026)
    d_sum = convolved(half, g)
    m_sum = ConvolvedDistributions._maybe_analytic(d_sum)
    draws = rand(rng, m_sum, 40_000)
    @test smean(draws) ≈ mean(d_sum) atol = 0.05
    @test svar(draws) ≈ var(d_sum) rtol = 0.05

    d_diff = difference(half, g)
    m_diff = ConvolvedDistributions._maybe_analytic(d_diff)
    draws_diff = rand(rng, m_diff, 40_000)
    @test smean(draws_diff) ≈ mean(d_diff) atol = 0.05
    @test svar(draws_diff) ≈ var(d_diff) rtol = 0.05
end

@testitem "quadrature over a discrete component is refused" setup = [AtomCases] begin
    g = Gamma(2.0, 1.0)

    # A discrete component off the integer lattice with no closed form:
    # a shifted count, a product with an atom at zero, a ratio numerator.
    err = try
        convolved(Poisson(3.0) + 0.5, g)
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("quadrature", err.msg)
    @test occursin("AffineDistribution", err.msg)
    @test_throws ArgumentError difference(g, Poisson(3.0) + 0.5)
    @test_throws ArgumentError product(a3, g)
    @test_throws ArgumentError ratio(a3, g)
    @test_throws ArgumentError ratio(Poisson(3.0), g)
    @test !ConvolvedDistributions._exact_fold_route(ratio(g, g), (a3, g))

    # Forcing the numeric path on an atom-set pair is refused rather than
    # returning a density of zero.
    @test_throws ArgumentError convolved(a3, a3; method = NumericSolver())

    # A count next to two continuous components that collapse to one.
    ok = convolved(Poisson(1.0), g, Gamma(3.0, 1.0))
    @test pdf(ok, 2.0) ≈ pdf(convolved(Poisson(1.0), Gamma(5.0, 1.0)), 2.0)

    # The routes with an exact fold are untouched.
    @test convolved(Poisson(1.0), g) isa ConvolvedDistributions.Convolved
    @test convolved(Poisson(1.0), Geometric(0.3)) isa
        ConvolvedDistributions.Convolved
    @test product(DiscreteUniform(1, 5), g) isa ConvolvedDistributions.Product
end

@testitem "mixed fold keeps the boundary atom of an atom set" setup = [AtomCases] begin
    using ConvolvedDistributions: evaluation_path, is_exact

    d = convolved(a3, Poisson(1.0))
    @test evaluation_path(d) === :numeric
    @test is_exact(d)
    for k in 0:6
        ref = sum(pdf(a3, j) * pdf(Poisson(1.0), k - j) for j in 0:min(k, 2))
        @test pdf(d, k) ≈ ref
        @test pdf(convolved(Poisson(1.0), a3), k) ≈ ref
    end
    @test pdf(d, 0.0) ≈ 0.2 * exp(-1.0)
    @test cdf(d, 0.0) ≈ 0.2 * exp(-1.0)
    @test cdf(d, -0.5) == 0.0
    @test pdf(d, 0.5) == 0.0

    # A fractional grid next to a count: the atom at the lower end and
    # the interior points are both exact.
    dh = convolved(half, Poisson(1.0))
    for z in (0.0, 0.5, 1.0, 1.5, 3.0)
        ref = sum(
            pdf(half, z - k) * pdf(Poisson(1.0), k) for k in 0:floor(Int, z)
        )
        @test pdf(dh, z) ≈ ref
    end

    # Difference and product: the boundary atoms survive there too.
    dd = difference(a3, Poisson(1.0))
    @test pdf(dd, 2.0) ≈ 0.5 * exp(-1.0)
    @test pdf(difference(Poisson(1.0), a3), -2.0) ≈ 0.5 * exp(-1.0)
    dp = product(positive, DiscreteUniform(1, 3))
    @test pdf(dp, 0.5) ≈ 0.25 / 3
    @test pdf(dp, 7.5) ≈ 0.25 / 3
    @test pdf(product(DiscreteUniform(1, 3), positive), 7.5) ≈ 0.25 / 3

    # A continuous component still reports a zero density at an endpoint
    # (`Exponential` rather than `Uniform`, whose pair takes the
    # uniform-window closed form instead of the mixed fold).
    dc = convolved(Poisson(1.0), Exponential(1.0))
    @test pdf(dc, 0.0) == 0.0
    @test pdf(dc, 0.5) ≈
        sum(pdf(Poisson(1.0), k) * pdf(Exponential(1.0), 0.5 - k) for k in 0:0)
end

@testitem "DiscreteNonParametric closed forms differentiate" setup = [AtomCases] begin
    using ForwardDiff

    s = [0.0, 1.0, 2.0]
    g = Gamma(2.0, 1.0)

    # Gradient of the collapsed pair's mass with respect to the atom
    # weights, against the enumerated form.
    f(p) = pdf(convolved(DiscreteNonParametric(s, p), a3), 2.0)
    p0 = [0.2, 0.3, 0.5]
    grad = ForwardDiff.gradient(f, p0)
    @test grad ≈ [pdf(a3, 2.0), pdf(a3, 1.0), pdf(a3, 0.0)]

    # Through the shift mixture, with respect to both the weights and the
    # continuous parameter.
    h(θ) = pdf(
        convolved(
            DiscreteNonParametric(s, θ[1:3] ./ sum(θ[1:3])), Gamma(θ[4], 1.0)
        ), 1.5
    )
    θ0 = [0.2, 0.3, 0.5, 2.0]
    gh = ForwardDiff.gradient(h, θ0)
    @test all(isfinite, gh)
    ref = ForwardDiff.gradient(
        θ -> sum(
            θ[i] / sum(θ[1:3]) * pdf(Gamma(θ[4], 1.0), 1.5 - s[i])
                for i in 1:3
        ), θ0
    )
    @test gh ≈ ref
end

@testitem "a batch of a table has one type, also outside the support" begin
    using Distributions
    using ForwardDiff: gradient

    table(θ) = DiscreteNonParametric([0.5, θ[1]], [θ[3], 1 - θ[3]])
    delay(θ) = Gamma(2.0, θ[2])
    laws = (
        θ -> convolved(table(θ), delay(θ)), θ -> difference(table(θ), delay(θ)),
        θ -> difference(delay(θ), table(θ)), θ -> product(table(θ), delay(θ)),
        θ -> ratio(delay(θ), table(θ)), θ -> convolved(table(θ), table(θ)),
        θ -> difference(table(θ), table(θ)), θ -> product(table(θ), table(θ)),
        θ -> ratio(table(θ), table(θ)),
    )
    # Below the support, inside it and above it, in either order.
    points = ([-900.0, 0.9, 30.0], [30.0, 0.9, -900.0])
    finite(values) = sum(v -> isfinite(v) ? v : zero(v), values)
    θ = [1.3, 0.9, 0.4]
    for law in laws, f in (logpdf, ccdf)
        for xs in points
            each(t) = [f(law(t), x) for x in xs]
            @test f(law(θ), xs) == each(θ)
            @test gradient(t -> finite(f(law(t), xs)), θ) ≈
                gradient(t -> finite(each(t)), θ)
        end
    end
    for law in laws
        batch = pdf(law(Float32.(θ)), Float32.(first(points)))
        @test isconcretetype(eltype(batch))
    end
end

@testitem "logs of a table beside a law past its end and far out" begin
    using Distributions
    using ForwardDiff: gradient

    table(θ) = DiscreteNonParametric([0.5, θ[1]], [0.4, 0.6])
    delay(θ) = Gamma(θ[2], 1.0)
    θ = [1.3, 2.0]
    past_end = (
        (θ -> logccdf(difference(table(θ), delay(θ)), 3.1)),
        (θ -> logcdf(convolved(table(θ), delay(θ)), 0.2)),
        (θ -> logpdf(convolved(table(θ), delay(θ)), 0.2)),
    )
    for f in past_end
        @test f(θ) == -Inf
        @test gradient(f, θ) == zeros(2)
    end
    # The value itself underflows here, and its log does not.
    p, v = [0.4, 0.6], [0.5, 1.3]
    log_sum(terms) = maximum(terms) + log(sum(exp.(terms .- maximum(terms))))
    far_out = (
        (θ -> logpdf(convolved(table(θ), delay(θ)), 900.0)) =>
            log_sum(log.(p) .+ logpdf.(delay(θ), 900.0 .- v)),
        (θ -> logccdf(convolved(table(θ), delay(θ)), 900.0)) =>
            log_sum(log.(p) .+ logccdf.(delay(θ), 900.0 .- v)),
        (θ -> logcdf(difference(table(θ), delay(θ)), -900.0)) =>
            log_sum(log.(p) .+ logccdf.(delay(θ), 900.0 .+ v)),
    )
    for (f, expected) in far_out
        @test f(θ) ≈ expected
        slope = (f(θ .+ [0, 1.0e-5]) - f(θ .- [0, 1.0e-5])) / 2.0e-5
        @test gradient(f, θ)[2] ≈ slope rtol = 1.0e-6
    end
end
