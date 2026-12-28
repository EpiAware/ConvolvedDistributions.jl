# The total size of a branching process, from the law of offspring.

@doc raw"""
The distribution of the total number of cases in chains of transmission, made by
[`chain_size`](@ref).

# Arguments
- `law`: the distribution of the number of cases that each case causes.
- `seeds`: the number of starting cases.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

sizes = ConvolvedDistributions.chain_size(Bernoulli(0.5))
# Each case passes the infection on to one other with probability a half.
round(pdf(sizes, 3); digits = 3)

# output

0.125
```

See also: [`chain_size`](@ref)
"""
struct ChainSize{D} <: DiscreteUnivariateDistribution
    "The law of the number of cases that each case causes."
    law::D
    "The number of starting cases."
    seeds::Int
end

@doc raw"""
    chain_size(law; seeds = 1)

The distribution of the total number of cases in the chains of transmission from
`seeds` starting cases, which it counts, where the number of cases that each
case causes is a draw from the count `law`.

With ``X_i`` independent draws of `law` and ``s`` the number of starting cases,

```math
P(N = n) = \frac{s}{n} P(X_1 + \dots + X_n = n - s), \qquad n \ge s.
```

Where each case causes more than one other on average, some chains never end.
The probabilities then add up to the probability that every chain ends, which is
[`occurrence_probability`](@ref), and not to one.
A chain that never ends counts as larger than any size, so it is in the `ccdf`,
and `rand` gives `missing` for it.
The `mean` and `var` are infinite where the mean of `law` is 1 or more.
Where it is close to 1, a `quantile` close to one, or a `cdf` or `ccdf` at a
very large size, can need too many sizes to add up, and is refused with an
error.

[`extinction_probability`](@ref) is the probability of ending by a given
generation.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `var`, a
  [`pgf`](@ref), a `pdf`, a `minimum`, a `maximum` and a
  [`support_kind`](@ref) of `Discrete`. One with a
  [`convolve_power`](@ref) is fast for large sizes.

# Keyword arguments
- `seeds`: the number of starting cases, 1 or more.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

sizes = ConvolvedDistributions.chain_size(Poisson(0.5); seeds = 2)
mean(sizes), round(pdf(sizes, 3); digits = 3)

# output

(4.0, 0.223)
```
"""
function chain_size(law; seeds::Integer = 1)
    _check_count_law(law, "chain_size", (mean, maximum), (pdf,))
    seeds >= 1 ||
        throw(ArgumentError("`seeds` must be 1 or more, got $seeds"))
    return ChainSize(law, Int(seeds))
end

Distributions.params(d::ChainSize) = (params(d.law)..., d.seeds)
Distributions.partype(d::ChainSize) = safe_partype(d)
EpiAwareADTools.safe_partype(d::ChainSize) = safe_partype(d.law)
EpiAwareADTools.map_params(g::G, d::ChainSize) where {G} =
    ChainSize(map_params(g, d.law), d.seeds)
EpiAwareADTools.primal_distribution(d::ChainSize) =
    ChainSize(primal_distribution(d.law), d.seeds)

Distributions.minimum(d::ChainSize) = d.seeds
Distributions.maximum(::ChainSize) = Inf
Distributions.insupport(d::ChainSize, x::Real) = isinteger(x) && x >= d.seeds

function Distributions.mean(d::ChainSize)
    m = float(mean(d.law))
    return m < 1 ? d.seeds / (1 - m) : oftype(m, Inf)
end
function Distributions.var(d::ChainSize)
    m = float(mean(d.law))
    return m < 1 ? d.seeds * var(d.law) / (1 - m)^3 : oftype(m, Inf)
end

function Distributions.logpdf(d::ChainSize, x::Real)
    insupport(d, x) || return float(safe_partype(d))(-Inf)
    return _log_size_mass(d, Int(x), _offspring_masses(d, Int(x)))
end
Distributions.pdf(d::ChainSize, x::Real) = exp(logpdf(d, x))

# The log probability of the size `n`, from the probability that `n` draws of
# the law add up to the rest.
_log_size_mass(d, n, masses) =
    log(d.seeds / n) + _log_power_mass(d.law, masses, n, n - d.seeds)
_log_power_mass(law, ::Nothing, n, total) =
    logpdf_ad_safe(_summand_power(law, n), total)
# A law with no named sum has the `n`-th power of its masses, which is what a
# `Binomial` count of `n` certain draws gives.
function _log_power_mass(law, masses, n, total)
    power = _lattice_pmf(Binomial(n, 1.0), masses[1:(total + 1)], nothing)
    return log(last(power))
end

# The masses of such a law that sizes up to `n` need, or `nothing` for a law
# with a named sum.
_offspring_masses(d, n) = _summand_power(d.law, 1) === nothing ?
    _summand_masses(d.law, n - d.seeds) : nothing

Distributions.cdf(d::ChainSize, x::Real) = _replayed(_chain_cdf, d, x)
function _chain_cdf(d, x)
    T = float(safe_partype(d))
    isnan(x) && return T(NaN)
    x < d.seeds && return zero(T)
    x == Inf && return occurrence_probability(d)
    p = _chain_sum(d, d.seeds, x)
    return min(p, one(p))
end

# A small survival is a sum of its own, as `1 - cdf` loses it. That sum is long
# where each case causes about one other, and the survival is not small there.
const _SMALL_SURVIVAL = 1.0e-6
Distributions.ccdf(d::ChainSize, x::Real) = _replayed(_chain_ccdf, d, x)
function _chain_ccdf(d, x)
    p = 1 - _chain_cdf(d, x)
    (isnan(p) || primal(p) > _SMALL_SURVIVAL) && return p
    never = 1 - occurrence_probability(d)
    return x == Inf ? never : never + _chain_sum(d, floor(Int, x) + 1, Inf)
end
Distributions.logcdf(d::ChainSize, x::Real) = log(cdf(d, x))
Distributions.logccdf(d::ChainSize, x::Real) = log(ccdf(d, x))

function _chain_sum(d, from, to)
    last = _last_size(d, from, to)
    masses = _offspring_masses(d, last)
    return _lattice_sum(n -> exp(_log_size_mass(d, n, masses)), from, last)
end

# Where a sum of the masses from `from` to `to` can stop, or where it reaches
# `level`. Past the most likely sizes the masses fall at least as fast as
# `n^(-3 / 2)`, so those left out come to less than `2 n` times the last. A law
# with gaps has sizes of no mass, so the largest of the recent ones stands for
# the last. It is found on primal values, so it is a constant to every AD
# backend.
@noinline function _last_size(d, from::Int, to, level = Inf)
    dp = _primal_law(d)
    peak = dp.seeds / abs(1 - _slope(dp.law, _extinction_root(dp.law)))
    masses = _offspring_masses(dp, from)
    total, recent, n = 0.0, 0.0, from
    while n < to
        masses === nothing || n == from ||
            push!(masses, pdf(dp.law, n - dp.seeds))
        p = Float64(exp(_log_size_mass(dp, n, masses)))
        total += p
        total >= level && break
        recent = max(p, 0.9 * recent)
        n > peak && 2 * n * recent <= eps() * total && break
        n - from < _MOST_TERMS || _too_many_sizes()
        n += 1
    end
    return n > to ? floor(Int, to) : n
end

# Where each case causes about one other, the sizes that matter have no limit.
@noinline _too_many_sizes() = throw(
    ArgumentError(
        "this needs the probabilities of more than $_MOST_TERMS chain " *
            "sizes: each case causes about one other, so chains can be of " *
            "almost any size. Ask for a `quantile` further from the largest " *
            "probability, or the `cdf` or `ccdf` of a smaller size; a " *
            "`logpdf` works at any size"
    )
)

# The size at which the `cdf` reaches `p`, or `Inf` where it never does.
function Distributions.quantile(d::ChainSize, p::Real)
    _validate_quantile_p(p)
    level = Float64(primal(p))
    level < occurrence_probability(_primal_law(d)) || return Inf
    return _last_size(d, d.seeds, Inf, level)
end
# That is one pass over the sizes, where a search of the `cdf` takes many.
_asks_quantile(::ChainSize) = true

# The probability that every chain ends: that for one, `q`, is the smallest root
# of `q = pgf(law, q)`.
occurrence_probability(d::ChainSize) = _replayed(_all_end, d, 1)
function _all_end(d, _)
    q = _extinction_root(d.law)
    slope = _slope(d.law, q)
    # At a root of one, `q` stays there as the law changes. The slope is one at
    # any other only where each case causes exactly one more.
    (q == 1 || slope == 1) && return float(safe_partype(d))(q)
    return _with_derivatives(_ending_miss, q, 1 - slope, d.law)^d.seeds
end
_ending_miss(q, law) = pgf(law, q) - q

# Newton's method from zero rises to the smallest root, as the generating
# function is convex.
@noinline function _extinction_root(law)
    dp = _primal_law(law)
    iszero(pdf(dp, 0)) && return 0.0
    mean(dp) <= 1 && return 1.0
    q = 0.0
    for _ in 1:200
        step = (Float64(pgf(dp, q)) - q) / (1 - _slope(dp, q))
        q += step
        step <= 4 * eps(q) && break
    end
    return q
end

# The derivative of the generating function at `q`, `E[X q^(X - 1)]`.
@noinline function _slope(law, q::Float64)
    dp = _primal_law(law)
    m = Float64(mean(dp))
    q == 1 && return m
    k, seen, slope = 0, 0.0, 0.0
    # The terms past `k` add at most `m q^k`.
    while m * q^k > eps(slope) && !_is_tail_done(dp, m, k, m - seen, m)
        k += 1
        part = k * Float64(pdf(dp, k))
        seen += part
        slope += part * q^(k - 1)
    end
    return slope
end

# A generation at a time. Enough cases at once never all end, to the precision
# of the numbers.
function Base.rand(rng::AbstractRNG, d::ChainSize)
    q = _extinction_root(d.law)
    total = active = d.seeds
    while active > 0
        q^active < eps() && return missing
        active = _rand_power(rng, _summand_power(d.law, active), d.law, active)
        total += active
    end
    return total
end
_rand_power(rng, sum, law, n) = Int(rand(rng, sum))
_rand_power(rng, ::Nothing, law, n) = sum(_ -> Int(rand(rng, law)), 1:n)
# An array of draws has room for `missing` only where it is needed.
Base.rand(rng::AbstractRNG, d::ChainSize, n::Int, dims::Int...) =
    [rand(rng, d) for _ in CartesianIndices((n, dims...))]
