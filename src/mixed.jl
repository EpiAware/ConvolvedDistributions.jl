# ============================================================================
# Mixed count law: a count family with a random parameter
# ============================================================================

@doc raw"""
    Mixed{F, D}

A count ``N`` with ``N \mid \lambda \sim \mathrm{Poisson}(\lambda)`` and
``\lambda`` drawn from the non-negative continuous law `rate`.
`F` is the count family, `Poisson` here, and `D` the type of the mixing law.
Offspring laws with more dispersion than a negative binomial, such as the
Poisson-lognormal and the Poisson-Weibull, are mixed Poisson laws.

The mass function integrates ``\mathrm{Poisson}(\lambda)`` against the density
of `rate` over its quantile panels, and the mean and variance follow from the
rate's moments: ``E[N] = E[\lambda]`` and
``\mathrm{Var}[N] = E[\lambda] + \mathrm{Var}[\lambda]``.
The probability generating function is the rate's mgf at ``s - 1``.

Build one with [`mixed`](@ref).

# Fields
- `law`: A continuous distribution with non-negative support.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, Gamma(2.0, 1.0))
# A Gamma mixture of Poissons is a negative binomial.
isapprox(pdf(d, 3), pdf(NegativeBinomial(2.0, 0.5), 3); atol = 1.0e-12)

# output

true
```

See also: [`mixed`](@ref)
"""
struct Mixed{F, D <: ContinuousUnivariateDistribution} <:
    DiscreteUnivariateDistribution
    "The law of the count family's mixed parameter."
    law::D

    function Mixed{F}(law::D) where {F, D <: ContinuousUnivariateDistribution}
        minimum(law) >= 0 || throw(
            ArgumentError(
                "mixed(Poisson, law) requires a law with non-negative " *
                    "support, got minimum = $(minimum(law))"
            )
        )
        return new{F, D}(law)
    end
end

@doc raw"""
    mixed(Poisson, law)

The mixed Poisson law whose rate is drawn from `law`; see [`Mixed`](@ref).

# Arguments
- `Poisson`: The count family; only `Poisson` is defined.
- `law`: A continuous distribution with non-negative support.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, LogNormal(0.5, 1.0))
(mean(d) ≈ mean(LogNormal(0.5, 1.0)), var(d) > mean(d))

# output

(true, true)
```
"""
function mixed(::Type{Poisson}, law::ContinuousUnivariateDistribution)
    return Mixed{Poisson}(law)
end

Distributions.params(d::Mixed{Poisson}) = (d.law,)
Base.minimum(::Mixed{Poisson}) = 0
Base.maximum(::Mixed{Poisson}) = Inf
Distributions.insupport(::Mixed{Poisson}, k::Real) = isinteger(k) && k >= 0
Base.eltype(::Type{<:Mixed{Poisson}}) = Int
Distributions.mean(d::Mixed{Poisson}) = mean(d.law)
Distributions.var(d::Mixed{Poisson}) = mean(d.law) + var(d.law)

# `E[Poisson(λ)(k)]` over the rate law, on the quantile panels of the rate
# between its 1e-12 and 1 - 1e-12 quantiles (its support where bounded).
function _mixed_poisson_pmf(rate, k::Integer)
    k < 0 && return zero(float(partype(rate)))
    lo, hi = _fourier_leaf_bounds(rate)
    integrand(λ) = pdf(Poisson(λ), k) * pdf_ad_safe(rate, λ)
    return _panel_integrate(integrand, lo, hi, rate)
end

function Distributions.pdf(d::Mixed{Poisson}, k::Integer)
    return max(_mixed_poisson_pmf(d.law, k), zero(float(partype(d.law))))
end
function Distributions.pdf(d::Mixed{Poisson}, x::Real)
    return isinteger(x) ? pdf(d, Int(x)) : zero(float(partype(d.law)))
end
function Distributions.logpdf(d::Mixed{Poisson}, x::Real)
    insupport(d, x) || return oftype(float(partype(d.law)), -Inf)
    return log(pdf(d, Int(x)))
end
function Distributions.cdf(d::Mixed{Poisson}, x::Real)
    x < 0 && return zero(float(partype(d.law)))
    return min(sum(j -> pdf(d, j), 0:floor(Int, x)), one(float(partype(d.law))))
end

# `pgf(s) = E[e^{λ (s - 1)}]`, the rate's mgf at `s - 1`.
pgf(d::Mixed{Poisson}, s::Real) = _mgf(d.law, s - 1)

function Base.rand(rng::AbstractRNG, d::Mixed{Poisson})
    return rand(rng, Poisson(rand(rng, d.law)))
end
