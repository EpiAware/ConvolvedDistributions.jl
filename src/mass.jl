@doc raw"""

    mass(d, from, to)

The probability that `d` puts after `from`, up to and including `to`.

For a count or a law with point masses, mass at `from` is left out and mass at
`to` is counted, so neighbouring intervals share nothing and miss nothing.
Either end can be infinite. The value is read from whichever tail is smaller,
so it stays right where the `cdf` rounds to one.

It works for any law with a `cdf`, `ccdf`, `minimum` and `maximum`. A law that
may never occur gives the probability of the interval itself, not divided by
that of occurring. A sum of a delay and a uniform window has a faster form.

# Arguments
- `d`: The distribution.
- `from`, `to`: The ends of the interval.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: mass

d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
mass(d, 2.0, 3.0) ≈ cdf(d, 3.0) - cdf(d, 2.0)

# output

true
```

# See also
- [`logmass`](@ref): its log
"""
mass(d, from::Real, to::Real) = _replayed(_mass, d, from, to)
function _mass(d, from, to)
    T = _quad_eltype(d, float(promote(from, to)[1]))
    (isnan(primal(from)) || isnan(primal(to))) && return T(NaN)
    primal(from) < primal(to) || return zero(T)
    _reaches_end(d, from) && return zero(T)
    starts, ends = _none_below(d, from), _reaches_end(d, to)
    total = occurrence_probability(d)
    starts && ends && return _narrow(T, total)
    if !ends
        F = cdf_ad_safe(d, to)
        starts && return _narrow(T, F)
        held = F - cdf_ad_safe(d, from)
        # The difference of two values near one has lost digits only if it is
        # small.
        primal(F) > 0.5 && primal(held) < 1.0e-4 || return _narrow(T, held)
    end
    above = ccdf_ad_safe(d, from)
    ends && return _narrow(T, above - (one(total) - total))
    return _narrow(T, above - ccdf_ad_safe(d, to))
end

@doc raw"""

    logmass(d, from, to)

The log of [`mass`](@ref), which stays finite where the mass itself underflows.

# Arguments
- `d`: The distribution.
- `from`, `to`: The ends of the interval.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: logmass

d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
isfinite(logmass(d, 2000.0, 2001.0))

# output

true
```

# See also
- [`mass`](@ref): the mass itself
"""
logmass(d, from::Real, to::Real) = _replayed(_logmass, d, from, to)
function _logmass(d, from, to, p = mass(d, from, to))
    _underflows(p) || return log(p)
    T = _quad_eltype(d, float(promote(from, to)[1]))
    _is_lost(d, from, to) && return T(-Inf)
    return _logmass_by_tails(T, d, from, to)
end
# Whether the log tails underflow as well. Their derivatives are infinite there,
# and reach a value that Enzyme does not use, so they must not be asked for.
@noinline _is_lost(d, from, to) =
    _logmass_by_tails(Float64, _primal_law(d), primal(from), primal(to)) == -Inf
# Enzyme reverse keeps what every tail needs in one nested type, and fails where
# that is too large. So this and `_mass` name each tail in few places, and which
# tails to use is found without a derivative.
function _logmass_by_tails(::Type{T}, d, from, to) where {T}
    nothing_there = T(-Inf)
    primal(from) < primal(to) || return nothing_there
    _reaches_end(d, from) && return nothing_there
    starts, ends = _none_below(d, from), _reaches_end(d, to)
    # The larger log tail, less the smaller. A log at zero has no derivative.
    if starts || _is_lower_half(d, to)
        larger = logcdf_ad_safe(d, to)
        starts && return _narrow(T, larger)
        smaller = logcdf_ad_safe(d, from)
    else
        larger = logccdf_ad_safe(d, from)
        ends && return _narrow(T, larger)
        smaller = logccdf_ad_safe(d, to)
    end
    primal(smaller) < primal(larger) || return nothing_there
    return _narrow(T, larger + log1mexp(smaller - larger))
end

@noinline _is_lower_half(d, x) = cdf_ad_safe(_primal_law(d), primal(x)) <= 0.5

_reaches_end(d, x) = primal(x) >= primal(_upper(d))
# Whether `d` has no mass at or below `x`.
function _none_below(d, x)
    lo = primal(_lower(d))
    return primal(x) < lo || (primal(x) == lo && !_starts_with_mass(d))
end
function _starts_with_mass(d)
    d isa Distributions.Distribution &&
        Distributions.value_support(typeof(d)) === Discrete && return true
    return any(((x, _),) -> primal(x) == primal(_lower(d)), _masses(d))
end
# The count may be zero.
_starts_with_mass(::Compound) = true
