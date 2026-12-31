# How unequally a total is shared out between units of random size.

@doc raw"""
    top_share(law; top)

The share of the total held by the largest `top` fraction of units, where the
size of each unit is a draw from `law`.

With mean ``m`` and ``z`` the `1 - top` quantile of the law, it is

```math
\frac{1}{m}\left(
    E[X; X > z] + z \left(\mathrm{top} - P(X > z)\right)
\right),
```

so units of size ``z`` are split where the fraction ends among them.

For an outbreak the answer depends on what `law` describes:

- The number of people each case infects, a law of counts, gives the share of
  transmission from the cases that infected the most people.
- The reproduction number of each case, a continuous law, gives the share
  expected from the most infectious cases. It is smaller, as it leaves out the
  chance in how many people each one infects.

[`top_fraction`](@ref) is the inverse.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and a [`support_kind`](@ref) of `Discrete`, or a
  continuous distribution of non-negative sizes with a `mean`, a `pdf`, a
  `ccdf`, a `logccdf`, a `minimum`, a `maximum` and an
  [`upper_partial_expectation`](@ref).

# Keyword arguments
- `top`: the fraction of units, above 0 and at most 1.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.16, 0.16 / (0.16 + 2.5))
round(ConvolvedDistributions.top_share(law; top = 0.2); digits = 3)

# output

0.903
```

```jldoctest
using ConvolvedDistributions, Distributions

# The reproduction number of each case, whose counts follow the law above.
rate = Gamma(0.16, 2.5 / 0.16)
round(ConvolvedDistributions.top_share(rate; top = 0.2); digits = 3)

# output

0.883
```
"""
@inline function top_share(law; top::Real)
    _check_size_law(law, "top_share")
    _check_fraction(top, "top")
    return _replayed(_top_share, law, top)
end
_top_share(law, top) =
    _top_share(support_kind(typeof(law)), law, top)
function _top_share(::Type{Discrete}, law, top)
    m = _positive_mean(law)
    k, mass = 0, pdf(law, 0)
    total = zero(mass)
    while 1 - mass > top && !_is_tail_done(law, m, k, 1 - mass, one(mass))
        k += 1
        p = pdf(law, k)
        mass += p
        total += k * p
    end
    share = (m - total + k * (top - (1 - mass))) / m
    return clamp(share, zero(share), one(share))
end

@doc raw"""
    top_fraction(law; share)

The smallest fraction of units that holds `share` of the total, where the size
of each unit is a draw from `law`.

This is the inverse of [`top_share`](@ref), so
`top_share(law; top = top_fraction(law; share = s))` is `s`.
For the number of people each case infects, or the reproduction number of each
case, this is the fraction of cases behind a given share of transmission.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and a [`support_kind`](@ref) of `Discrete`, or a
  continuous distribution of non-negative sizes with a `mean`, a `pdf`, a
  `ccdf`, a `logccdf`, a `minimum`, a `maximum` and an
  [`upper_partial_expectation`](@ref).

# Keyword arguments
- `share`: the share of the total, above 0 and at most 1.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.16, 0.16 / (0.16 + 2.5))
round(ConvolvedDistributions.top_fraction(law; share = 0.8); digits = 3)

# output

0.135
```
"""
@inline function top_fraction(law; share::Real)
    _check_size_law(law, "top_fraction")
    _check_fraction(share, "share")
    return _replayed(_top_fraction, law, share)
end
_top_fraction(law, share) =
    _top_fraction(support_kind(typeof(law)), law, share)
function _top_fraction(::Type{Discrete}, law, share)
    m = _positive_mean(law)
    target = share * m
    k, mass = 0, pdf(law, 0)
    total = zero(mass)
    while m - total >= target && !_is_tail_done(law, m, k, m - total, m)
        k += 1
        p = pdf(law, k)
        mass += p
        total += k * p
    end
    # Every unit above `k`, then some of those of size `k`.
    fraction = (1 - mass) + (target - (m - total)) / k
    return clamp(fraction, zero(fraction), one(fraction))
end

# With a continuous law no units share a size, so what the top ones hold is the
# mean above `z`.
function _top_share(::Type{Continuous}, law, top)
    m = _positive_mean(law)
    above = _needed(upper_partial_expectation, law)
    z, slope = _size_of_top(law, top)
    # Where every unit is in, `z` does not move.
    iszero(slope) && return 1 + z * (top - primal(top)) / m
    z = _with_derivatives(_above_miss, z, slope, law, top)
    share = above(z) / m
    return clamp(share, zero(share), one(share))
end
_above_miss(z, law, top) = ccdf_ad_safe(law, z) - top

function _top_fraction(::Type{Continuous}, law, share)
    m = _positive_mean(law)
    above = _needed(upper_partial_expectation, law)
    z, slope = _size_of_share(law, share)
    iszero(slope) &&
        return 1 + (share - primal(share)) * m / max(z, floatmin(Float64))
    z = _with_derivatives(_share_miss, z, slope, above, m, share)
    fraction = ccdf_ad_safe(law, z)
    return clamp(fraction, zero(fraction), one(fraction))
end
_share_miss(z, above::F, m, share) where {F} = above(z) / m - share

# The size that a fraction `top` of units is above, and the rate at which that
# fraction falls there, on primal values and with no derivative. The rate is
# zero at the smallest size, and held above zero elsewhere.
@noinline function _size_of_top(law, top)
    law = _primal_law(law)
    z = _size_at(x -> logccdf(law, x), top, law)
    z > minimum(law) || return z, 0.0
    return z, max(Float64(pdf(law, z)), floatmin(Float64))
end
# The same for the size above which units hold `share` of the total.
@noinline function _size_of_share(law, share)
    law = _primal_law(law)
    m, above = mean(law), _needed(upper_partial_expectation, law)
    z = _size_at(x -> log(max(above(x) / m, 0)), share, law)
    z > minimum(law) || return z, 0.0
    return z, max(Float64(z * pdf(law, z) / m), floatmin(Float64))
end

# Where a function that falls from one to zero over the support of `law`, given
# by its log, is `level`.
function _size_at(log_f::F, level, law)::Float64 where {F}
    lo, hi = Float64(minimum(law)), Float64(maximum(law))
    target = -log(Float64(primal(level)))
    target > 0 || return lo
    rise(x) = -Float64(log_f(x))
    start = clamp(Float64(mean(law)), lo, hi)
    bracket = _bracket_level(rise, target, lo, hi, start, identity)
    return _first_reaching(rise, target, bracket..., identity)
end

# Whether the counts past `k` can be left out, with `left` of `whole` still
# there. A law with a largest value ends there, whatever gaps it has. For one
# without, a zero probability past the mean ends it only once little is left: a
# mixture can have a gap where every probability is below the smallest float,
# with more mass beyond. Far enough out little is left, by Markov's bound,
# whatever rounding in the sums says.
@noinline function _is_tail_done(law, m, k, left, whole)
    left, whole = Float64(primal(left)), Float64(primal(whole))
    left <= 4 * eps(whole) && return true
    top = Float64(primal(maximum(law)))
    isfinite(top) && return k >= top
    mean = Float64(primal(m))
    if k > mean && iszero(primal(pdf(law, k))) &&
            (left <= _TAIL_LEFT * whole || k > mean / _TAIL_LEFT)
        return true
    end
    k < _MOST_TERMS || _too_many_counts()
    return false
end
const _TAIL_LEFT = sqrt(eps())

# The most probabilities a sum over a law goes through before it gives up.
const _MOST_TERMS = 10^7
@noinline _too_many_counts() = throw(
    ArgumentError(
        "this needs the probabilities of more than $_MOST_TERMS counts, as " *
            "the law is spread over so many"
    )
)

function _positive_mean(law)
    m = float(mean(law))
    m > 0 || throw(ArgumentError("a law with mean 0 has no total to share"))
    return m
end

function _check_fraction(x, name)
    0 < primal(x) <= 1 ||
        throw(ArgumentError("`$name` must be above 0 and at most 1, got $x"))
    return nothing
end

function _check_size_law(law, who)
    support_kind(typeof(law)) === Discrete &&
        return _check_count_law(law, who, (mean, maximum), (pdf,))
    _check_law_methods(law, who, (mean, maximum), (pdf, ccdf, logccdf))
    minimum(law) >= 0 || throw(
        ArgumentError(
            "$who needs a law of non-negative sizes, not one with minimum " *
                "$(minimum(law))"
        )
    )
    return nothing
end

# A count law of any type, with the methods its caller uses: `ofpoint` are those
# called at a point.
function _check_count_law(law, who, oflaw, ofpoint)
    _check_law_methods(law, who, oflaw, ofpoint, 0)
    support_kind(typeof(law)) === Discrete && minimum(law) >= 0 || throw(
        ArgumentError(
            "$who needs a law of non-negative counts, not a " *
                "$(nameof(typeof(law))) with eltype $(eltype(law)) and " *
                "minimum $(minimum(law))"
        )
    )
    return nothing
end
