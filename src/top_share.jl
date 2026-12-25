# How unequally a total is shared out between units whose sizes are counts.

@doc raw"""
    top_share(law; top)

The share of the total held by the largest `top` fraction of units, where the
size of each unit is a draw from the count `law`.

With mean ``m`` and ``z`` the `1 - top` quantile of the law, it is

```math
\frac{1}{m}\left(
    \sum_{k > z} k\, p(k) + z \left(\mathrm{top} - P(K > z)\right)
\right),
```

so units of size ``z`` are split where the fraction ends among them.
For the number of people each case infects, this is the share of transmission
that comes from the most infectious cases.

[`top_fraction`](@ref) is the inverse.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and an integer `eltype`.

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
"""
@inline function top_share(law; top::Real)
    _check_count_law(law, "top_share", (mean, maximum), (pdf,))
    _check_fraction(top, "top")
    return _replayed(_top_share, law, top)
end
function _top_share(law, top)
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
of each unit is a draw from the count `law`.

This is the inverse of [`top_share`](@ref), so
`top_share(law; top = top_fraction(law; share = s))` is `s`.
For the number of people each case infects, this is the fraction of cases behind
a given share of transmission.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and an integer `eltype`.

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
    _check_count_law(law, "top_fraction", (mean, maximum), (pdf,))
    _check_fraction(share, "share")
    return _replayed(_top_fraction, law, share)
end
function _top_fraction(law, share)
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
    0 < x <= 1 ||
        throw(ArgumentError("`$name` must be above 0 and at most 1, got $x"))
    return nothing
end

# A count law of any type, with the methods its caller uses: `ofpoint` are those
# called at a point.
function _check_count_law(law, who, oflaw, ofpoint)
    for f in ofpoint
        applicable(f, law, 0) ||
            throw(ArgumentError(_missing_law_method(f, law, who)))
    end
    for f in (minimum, oflaw...)
        try
            f(law)
        catch err
            err isa MethodError || rethrow()
            throw(ArgumentError(_missing_law_method(f, law, who)))
        end
    end
    eltype(law) <: Integer && minimum(law) >= 0 || throw(
        ArgumentError(
            "$who needs a law of non-negative counts, not one with eltype " *
                "$(eltype(law)) and minimum $(minimum(law))"
        )
    )
    return nothing
end
