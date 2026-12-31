# ============================================================================
# Probability generating function
# ============================================================================
#
# pgf(d, s) = E[s^X] for a discrete univariate distribution, mirroring
# Distributions.jl's mgf(d, t)/cf(d, t) calling convention
# (`pgf(d::UnivariateDistribution, s)`). No upstream `pgf` exists in
# Distributions.jl and none has been proposed there, so the primitive is
# defined here; keeping the signature convention identical means a future
# upstream migration is a cheap rename, not a redesign.
#
# The generic carries no fallback body: a distribution with no registered
# method (a closed form below, or the `DiscreteUnivariateDistribution`
# series fallback) raises a plain `MethodError` rather than silently
# returning a wrong or partial answer.

@doc raw"""

Probability generating function, ``\mathrm{pgf}(d, s) = \mathbb{E}[s^X]``,
for a discrete univariate distribution `d`.

Mirrors the `Distributions.mgf`/`Distributions.cf` calling convention
(`pgf(d::UnivariateDistribution, s)`). Closed forms are registered for
the standard count families (`Poisson`, `Bernoulli`, `Binomial`,
`Geometric`, `NegativeBinomial`); any other `DiscreteUnivariateDistribution`
falls back to a truncated series. There is no method for a continuous
distribution, and no fallback silently truncates a series it cannot
bound — both raise rather than return an approximate or wrong answer.

# Arguments
- `d`: A discrete univariate distribution.
- `s`: The generating-function argument. `|s| <= 1` is always accepted;
  a specific method may accept a wider domain where its series converges
  (see `Geometric`/`NegativeBinomial` below).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.pgf(Poisson(2.0), 0.5)
ConvolvedDistributions.pgf(Binomial(5, 0.3), -1.0)

# output

0.010239999999999996
```
"""
function pgf end

# ---------------------------------------------------------------------------
# Closed forms
# ---------------------------------------------------------------------------

@doc raw"""

Closed-form pgf of a `Poisson`: ``\exp(\lambda (s - 1))``. Entire in `s`
(the series converges for every `s`), so there is no domain guard.
"""
function pgf(d::Poisson, s::Real)
    return exp(d.λ * (s - 1))
end

@doc raw"""

Closed-form pgf of a `Bernoulli`: ``1 - p + p s``, the `n = 1` case of
`Binomial`'s pgf.
"""
function pgf(d::Bernoulli, s::Real)
    return 1 - d.p + d.p * s
end

@doc raw"""

Closed-form pgf of a `Binomial`: ``(1 - p + p s)^n``. A polynomial in
`s`, so there is no domain guard.
"""
function pgf(d::Binomial, s::Real)
    return (1 - d.p + d.p * s)^d.n
end

# Shared |s| < 1/(1-p) domain guard for Geometric/NegativeBinomial: both
# closed forms divide by `1 - (1-p)s`, singular at `s = 1/(1-p)` and
# sign-flipped beyond it, so a series value outside the guard would be a
# silently wrong answer rather than the true (divergent) sum.
function _pgf_ratio_domain_guard(fam::Symbol, p::Real, s::Real)
    bound = 1 / (1 - p)
    abs(s) < bound || throw(
        DomainError(
            s,
            "pgf(::$fam, s) requires |s| < 1/(1-p) = $bound"
        )
    )
    return nothing
end

@doc raw"""

Closed-form pgf of a `Geometric`: ``p / (1 - (1-p) s)`` for
``|s| < 1/(1-p)`` (the `r = 1` case of `NegativeBinomial`'s pgf). Raises
a `DomainError` outside that domain — the series diverges there.
"""
function pgf(d::Geometric, s::Real)
    _pgf_ratio_domain_guard(:Geometric, d.p, s)
    return d.p / (1 - (1 - d.p) * s)
end

@doc raw"""

Closed-form pgf of a `NegativeBinomial`: ``(p / (1 - (1-p) s))^r`` for
``|s| < 1/(1-p)``. Raises a `DomainError` outside that domain — the
series diverges there.
"""
function pgf(d::NegativeBinomial, s::Real)
    _pgf_ratio_domain_guard(:NegativeBinomial, d.p, s)
    return (d.p / (1 - (1 - d.p) * s))^d.r
end

# ---------------------------------------------------------------------------
# Truncated-series fallback
# ---------------------------------------------------------------------------

# Mass tolerance for the truncated-series fallback: the sum stops once the
# accumulated probability mass is within this of 1. The branch that uses
# it requires `|s| <= 1`, so by the triangle inequality the dropped tail's
# contribution to the pgf value itself is bounded by the same quantity
# (`|sum_{k>K} s^k p_k| <= sum_{k>K} p_k = 1 - mass`) — one mass check
# doubles as the remainder-tail bound.
const _PGF_SERIES_TOL = 1.0e2 * eps(Float64)

# Term budget before the fallback raises rather than returning a partial
# sum: a distribution whose mass approaches 1 too slowly (e.g. an
# extreme-tailed Geometric) cannot be truncated safely.
const _PGF_SERIES_MAX_TERMS = 100_000

@doc "

Probability generating function for a discrete distribution with no
registered closed form: the series
``\\sum_{k \\ge \\mathrm{minimum}(d)} s^k \\, \\mathrm{pdf}(d, k)``.

A finite support sums exactly. An infinite support truncates once the
accumulated probability mass is within `1 - $(_PGF_SERIES_TOL)` of 1,
which (since `|s| <= 1` is required here) bounds the dropped tail's
contribution to the returned value by the same amount. Raises an
`ArgumentError` for a distribution unbounded below (the sum has no
starting point), a `DomainError` for `|s| > 1` with unbounded support
(the tail cannot be bounded without a closed form), and an
`ErrorException` if the mass tolerance is not reached within
`$(_PGF_SERIES_MAX_TERMS)` terms — never a silent partial sum.
"
function pgf(d::DiscreteUnivariateDistribution, s::Real)
    lo = minimum(d)
    isfinite(lo) || throw(
        ArgumentError(
            "pgf fallback requires a distribution bounded below; " *
                "minimum($(nameof(typeof(d)))) is not finite"
        )
    )
    lo_i = Int(lo)
    hi = maximum(d)
    isfinite(hi) && return _pgf_series_sum(d, s, lo_i, Int(hi))

    abs(s) <= 1 || throw(
        DomainError(
            s,
            "pgf fallback for $(nameof(typeof(d))) (unbounded support, no " *
                "closed form registered) requires |s| <= 1 to bound the tail"
        )
    )
    return _pgf_series_sum(d, s, lo_i, nothing)
end

# Shared truncated-series loop. `hi === nothing` sums until the mass
# tolerance is met (unbounded support), otherwise it sums the exact
# finite range `[lo, hi]`. The accumulator is seeded from the first term
# so its element type follows `s` and `pdf(d, ·)` — dual numbers from
# either propagate.
function _pgf_series_sum(d, s::Real, lo::Int, hi::Union{Int, Nothing})
    p0 = pdf(d, lo)
    acc = s^lo * p0
    mass = p0
    k = lo
    while hi === nothing ? mass < 1 - _PGF_SERIES_TOL : k < hi
        k += 1
        if hi === nothing && k - lo > _PGF_SERIES_MAX_TERMS
            throw(
                ErrorException(
                    "pgf fallback for $(nameof(typeof(d))) did not reach the " *
                        "mass tolerance within $_PGF_SERIES_MAX_TERMS terms; " *
                        "the tail could not be bounded"
                )
            )
        end
        pk = pdf(d, k)
        acc += s^k * pk
        mass += pk
    end
    return acc
end

# ---------------------------------------------------------------------------
# Structural extension: Convolved (sum of independents)
# ---------------------------------------------------------------------------

@doc raw"""

Probability generating function of a [`Convolved`](@ref) whose
components are all discrete: independence makes it the product of the
component transforms, ``\mathrm{pgf}_X(s) = \prod_i \mathrm{pgf}_{X_i}(s)``.

Checking each component with `applicable` (rather than an explicit
`DiscreteUnivariateDistribution` test) makes nesting recurse for free —
a nested `Convolved` component is itself checked the same way, so an
all-discrete combination at any depth works. A continuous component, or
one with no `pgf` method at all (`Difference`/`Product` do not define
one; a random-length sum composes through [`Compound`](@ref)'s own
method below instead), raises a descriptive `ArgumentError` naming the
offending component type(s).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = convolved(Poisson(2.0), Poisson(3.0))
ConvolvedDistributions.pgf(d, 0.5) ≈
    ConvolvedDistributions.pgf(Poisson(5.0), 0.5)

# output

true
```
"""
function pgf(d::Convolved, s::Real)
    bad = filter(c -> !applicable(pgf, c, s), d.components)
    isempty(bad) || throw(
        ArgumentError(
            "pgf(::Convolved, s) requires every component to have a pgf " *
                "method (discrete components only); no method for " *
                "$(nameof.(typeof.(bad)))"
        )
    )
    return _over_parts(*, c -> pgf(c, s), d.components)
end

# ---------------------------------------------------------------------------
# Structural extension: Compound (random-length sum of independents)
# ---------------------------------------------------------------------------

@doc raw"""

Probability generating function of a [`Compound`](@ref) whose summand
is discrete: conditioning on the count and using independence gives
the composition ``\mathrm{pgf}_Z(s) = \mathrm{pgf}_N(\mathrm{pgf}_X(s))``.

The summand is checked with `applicable` (as the `Convolved` method
does for its components), so a nested discrete `Compound` or
`Convolved` summand composes for free. A continuous summand, which has
no `pgf` method, raises a descriptive `ArgumentError` naming it. The
count always has one: it is integer-lattice discrete by construction,
and the truncated-series fallback covers any count family without a
closed form.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = compound(Poisson(2.0), Bernoulli(0.3))
ConvolvedDistributions.pgf(d, 0.5) ≈
    ConvolvedDistributions.pgf(Poisson(0.6), 0.5)

# output

true
```
"""
function pgf(d::Compound, s::Real)
    applicable(pgf, d.summand, s) || throw(
        ArgumentError(
            "pgf(::Compound, s) requires a summand with a pgf method " *
                "(a discrete summand); no method for " *
                "$(nameof(typeof(d.summand)))"
        )
    )
    return pgf(d.count, pgf(d.summand, s))
end

# ---------------------------------------------------------------------------
# Extinction of a branching process
# ---------------------------------------------------------------------------

@doc raw"""
    extinction_probability(law; generations)

The probability that a branching process has died out by generation
`generations`, starting from one unit, where the number of offspring of each
unit is a draw from the count `law`.

With ``G`` the probability generating function of `law`,

```math
q_g = G(q_{g - 1}), \qquad q_0 = 0.
```

As `generations` grows this tends to the probability that the process ever
dies out, which is 1 where the mean of `law` is below 1.

# Arguments
- `law`: a distribution of non-negative counts with a [`pgf`](@ref), a
  `minimum` and a [`support_kind`](@ref) of `Discrete`.

# Keyword arguments
- `generations`: the number of generations, 0 or more.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.5, 0.2)
q = ConvolvedDistributions.extinction_probability(law; generations = 50)
round(q; digits = 3)

# output

0.64
```
"""
function extinction_probability(law; generations::Integer)
    _check_count_law(law, "extinction_probability", (), (pgf,))
    generations >= 0 || throw(
        ArgumentError("`generations` must be 0 or more, got $generations")
    )
    q = zero(float(pgf(law, 0.0)))
    for _ in 1:generations
        q = pgf(law, q)
    end
    return q
end
