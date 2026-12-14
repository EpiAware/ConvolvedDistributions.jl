# ============================================================================
# Mixed Poisson law: a Poisson count with a random rate
# ============================================================================

@doc raw"""
    MixedPoisson(rate)

A count ``N`` with ``N \mid \lambda \sim \mathrm{Poisson}(\lambda)`` and
``\lambda`` drawn from the non-negative continuous law `rate`.
Offspring laws with more dispersion than a negative binomial, such as the
Poisson-lognormal and the Poisson-Weibull, are mixed Poisson laws.

The mass function integrates ``\mathrm{Poisson}(\lambda)`` against the density
of `rate` over its quantile panels, and the mean and variance follow from the
rate's moments: ``E[N] = E[\lambda]`` and
``\mathrm{Var}[N] = E[\lambda] + \mathrm{Var}[\lambda]``.
The probability generating function is the rate's mgf at ``s - 1``.

Build one with [`mixed`](@ref).

# Arguments
- `rate`: A continuous distribution with non-negative support.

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
struct MixedPoisson{R <: ContinuousUnivariateDistribution} <: DiscreteUnivariateDistribution
    "The law of the Poisson rate."
    rate::R

    function MixedPoisson(rate::R) where {R <: ContinuousUnivariateDistribution}
        minimum(rate) >= 0 || throw(
            ArgumentError(
                "mixed(Poisson, rate) requires a rate law with non-negative " *
                    "support, got minimum = $(minimum(rate))"
            )
        )
        return new{R}(rate)
    end
end

@doc raw"""
    mixed(Poisson, rate)

The mixed Poisson law whose rate is drawn from `rate`; see [`MixedPoisson`](@ref).

# Arguments
- `Poisson`: The count family; only `Poisson` is defined.
- `rate`: A continuous distribution with non-negative support.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, LogNormal(0.5, 1.0))
(mean(d) ≈ mean(LogNormal(0.5, 1.0)), var(d) > mean(d))

# output

(true, true)
```
"""
mixed(::Type{Poisson}, rate::ContinuousUnivariateDistribution) = MixedPoisson(rate)

Distributions.params(d::MixedPoisson) = (d.rate,)
Base.minimum(::MixedPoisson) = 0
Base.maximum(::MixedPoisson) = Inf
Distributions.insupport(::MixedPoisson, k::Real) = isinteger(k) && k >= 0
Base.eltype(::Type{<:MixedPoisson}) = Int
Distributions.mean(d::MixedPoisson) = mean(d.rate)
Distributions.var(d::MixedPoisson) = mean(d.rate) + var(d.rate)

# `E[Poisson(λ)(k)]` over the rate law, on the quantile panels of the rate
# between its 1e-12 and 1 - 1e-12 quantiles (its support where bounded).
function _mixed_poisson_pmf(rate, k::Integer)
    k < 0 && return zero(float(partype(rate)))
    lo, hi = _fourier_leaf_bounds(rate)
    return _panel_integrate(λ -> pdf(Poisson(λ), k) * pdf_ad_safe(rate, λ), lo, hi, rate)
end

function Distributions.pdf(d::MixedPoisson, k::Integer)
    return max(_mixed_poisson_pmf(d.rate, k), zero(float(partype(d.rate))))
end
Distributions.pdf(d::MixedPoisson, x::Real) = isinteger(x) ? pdf(d, Int(x)) : zero(float(partype(d.rate)))
function Distributions.logpdf(d::MixedPoisson, x::Real)
    insupport(d, x) || return oftype(float(partype(d.rate)), -Inf)
    return log(pdf(d, Int(x)))
end
function Distributions.cdf(d::MixedPoisson, x::Real)
    x < 0 && return zero(float(partype(d.rate)))
    return min(sum(j -> pdf(d, j), 0:floor(Int, x)), one(float(partype(d.rate))))
end

# `pgf(s) = E[e^{λ (s - 1)}]`, the rate's mgf at `s - 1`.
pgf(d::MixedPoisson, s::Real) = _mgf(d.rate, s - 1)

function Base.rand(rng::AbstractRNG, d::MixedPoisson)
    return rand(rng, Poisson(rand(rng, d.rate)))
end
