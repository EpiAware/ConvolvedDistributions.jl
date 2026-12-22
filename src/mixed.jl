# ============================================================================
# Mixed law: a family of laws with a random parameter
# ============================================================================

@doc raw"""
    Mixed{F, D, S}

A law ``X`` with ``X \mid p \sim \mathrm{family}(p)`` and the parameter ``p``
drawn once from the continuous law `law`: the marginal law of `X`.
`family` is any callable from a parameter to a distribution, so
`Poisson` gives the mixed Poisson laws (Poisson-lognormal, Poisson-Weibull,
the negative binomial for a Gamma rate), `p -> Binomial(n, p)` gives the
beta-binomial for a Beta `p`, and `p -> compound(summand, Bernoulli(p))`
gives a random-sum law whose count is thinned by a random probability.
`F` is the type of `family`, `D` the type of `law` and `S` the value support of
the laws `family` returns.

The mass or density, the distribution function and the probability generating
function average the fixed-parameter quantity over the quantile panels of
`law`, and the mean and variance follow from the laws of total expectation and
total variance:
``E[X] = E_p[E[X \mid p]]`` and
``\mathrm{Var}[X] = E_p[\mathrm{Var}[X \mid p]] + \mathrm{Var}_p[E[X \mid p]]``.
A mixed Poisson law has them in closed form from the moments of `law`, and its
probability generating function is the mgf of `law` at ``s - 1``.
A draw takes `p` from `law`, then a draw from `family(p)`.

The laws `family` returns must share one support, whatever the parameter.
Build one with [`mixed`](@ref).

# Fields
- `family`: A callable from a parameter to a distribution.
- `law`: The continuous law of the parameter.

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
struct Mixed{F, D, S <: ValueSupport} <: Distribution{Univariate, S}
    "The callable from a parameter to a distribution."
    family::F
    "The law of the parameter."
    law::D
end

@doc raw"""
    mixed(family, law)

The law of `family(p)` with the parameter `p` drawn from `law`; see
[`Mixed`](@ref).

# Arguments
- `family`: A callable from a parameter to a distribution, such as `Poisson`
  or `p -> Binomial(10, p)`.
- `law`: A continuous law of the parameter, with support inside the
  parameters `family` accepts. It need not subtype `Distribution`: it needs
  `pdf`, `cdf`, `minimum` and `maximum`, plus `mean` and `var` for the
  moments and `rand` for sampling. Under AD it also needs a
  `EpiAwareADTools.primal_distribution` method that returns the same law on
  primal parameters, so the quadrature window carries no gradient, and a
  differentiable `pdf`.
  A duck-typed law must be continuous; a discrete one gives a mass function
  that is zero everywhere.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, LogNormal(0.5, 1.0))
(mean(d) ≈ mean(LogNormal(0.5, 1.0)), var(d) > mean(d))

# output

(true, true)
```

```jldoctest
using ConvolvedDistributions, Distributions

# A Beta probability of success gives the beta-binomial.
d = mixed(p -> Binomial(5, p), Beta(2.0, 3.0))
isapprox(pdf(d, 2), pdf(BetaBinomial(5, 2.0, 3.0), 2); atol = 1.0e-12)

# output

true
```
"""
function mixed(family, law)
    _check_parameter_support(family, law)
    S = _component_support(typeof(family(_median_parameter(law))))
    # A type is its own `Type{T}`, so `Poisson` and `Binomial` stay distinct.
    F = family isa Type ? Type{family} : typeof(family)
    return Mixed{F, typeof(law), S}(family, law)
end

# `family` must accept the parameters the quadrature reaches, and give each the
# same support, so a bad pairing fails at construction. The outer quantiles
# stand for the ends of the law, where a family can be undefined, as
# `Gamma(2.0, 0.0)` is, or degenerate, as `Poisson(0.0)` is.
function _check_parameter_support(family, law)
    _check_law_methods(law, "mixed(family, law)")
    _check_continuous_law(law)
    lo = _window_quantile(law, _FOURIER_TAIL)
    hi = _window_quantile(law, 1 - _FOURIER_TAIL)
    s1, s2 = try
        map(p -> (minimum(family(p)), maximum(family(p))), (lo, hi))
    catch err
        err isa Union{ArgumentError, DomainError} || rethrow()
        throw(
            ArgumentError(
                "mixed(family, law) requires a law whose support " *
                    "[$lo, $hi] lies inside the parameters `family` accepts"
            )
        )
    end
    s1 == s2 || throw(
        ArgumentError(
            "mixed(family, law) requires laws that share one support, but " *
                "`family` gives $s1 at the parameter $lo and $s2 at $hi"
        )
    )
    return nothing
end

# A law that is not a `Distribution` must still have the methods a caller
# uses, so a missing one is named rather than left as a `MethodError` from
# inside the quadrature, and a value that is not a law at all gets the same
# error. `minimum` and `maximum` exist for any iterable, so they are called
# rather than looked up.
function _check_law_methods(law, who)
    for f in (pdf, cdf)
        applicable(f, law, 0.5) ||
            throw(ArgumentError(_missing_law_method(f, law, who)))
    end
    for f in (minimum, maximum)
        try
            f(law)
        catch err
            err isa MethodError || rethrow()
            throw(ArgumentError(_missing_law_method(f, law, who)))
        end
    end
    return nothing
end

function _missing_law_method(f, law, who)
    return "$who needs the method `$f` on a value of type " *
        "$(typeof(law)), which has none"
end

# A discrete law would give a probability of zero at every point the family
# can reach, so it is refused rather than mixed over.
function _check_continuous_law(law)
    if law isa DiscreteUnivariateDistribution || eltype(law) <: Integer
        throw(
            ArgumentError(
                "mixed(family, law) needs a continuous law of the " *
                    "parameter, not the discrete law $(typeof(law))"
            )
        )
    end
    return nothing
end

# The median parameter on primal values, so a differentiated `law` never puts
# a tangent through the median.
_median_parameter(law) = _window_quantile(law, 0.5)

# `E[g(family(p))]` over the parameter law, on the quantile panels of the law
# between its 1e-12 and 1 - 1e-12 quantiles (its support where bounded).
function _mix(g, d::Mixed)
    lo, hi = _fourier_leaf_bounds(d.law)
    integrand(p) = g(d.family(p)) * pdf_ad_safe(d.law, p)
    return _panel_integrate(integrand, lo, hi, d.law)
end

function EpiAwareADTools.primal_distribution(d::Mixed{F, D, S}) where {F, D, S}
    law = primal_distribution(d.law)
    return Mixed{F, typeof(law), S}(d.family, law)
end

_representative(d::Mixed) = d.family(_median_parameter(d.law))

Distributions.params(d::Mixed) = (d.law,)
Base.minimum(d::Mixed) = minimum(_representative(d))
Base.maximum(d::Mixed) = maximum(_representative(d))
Distributions.insupport(d::Mixed, x::Real) = insupport(_representative(d), x)
Base.eltype(::Type{<:Mixed{F, D, Discrete}}) where {F, D} = Int
Base.eltype(::Type{<:Mixed{F, D, Continuous}}) where {F, D} = Float64

Distributions.mean(d::Mixed) = _mix(m -> component_moment(mean, m), d)
function Distributions.var(d::Mixed)
    second_moment = _mix(d) do m
        component_moment(var, m) + component_moment(mean, m)^2
    end
    return second_moment - mean(d)^2
end
const _MixedPoisson = Mixed{Type{Poisson}}
Distributions.mean(d::_MixedPoisson) = component_moment(mean, d.law)
Distributions.var(d::_MixedPoisson) =
    component_moment(mean, d.law) + component_moment(var, d.law)

function Distributions.pdf(d::Mixed, x::Real)
    insupport(d, x) || return zero(float(safe_partype(d.law)))
    return max(_mix(m -> pdf(m, x), d), zero(float(safe_partype(d.law))))
end
function Distributions.logpdf(d::Mixed, x::Real)
    insupport(d, x) || return float(safe_partype(d.law))(-Inf)
    return log(pdf(d, x))
end
function Distributions.cdf(d::Mixed, x::Real)
    one_ = one(float(safe_partype(d.law)))
    return clamp(_mix(m -> cdf(m, x), d), zero(one_), one_)
end

function Distributions.quantile(d::Mixed, p::Real)
    _validate_quantile_p(p)
    p == 0 && return minimum(d)
    p == 1 && return maximum(d)
    return _numeric_quantile(d, p)
end
_quantile_start(d::Mixed, p) = _window_quantile(_representative(d), p)

# `pgf(s) = E[pgf_family(p)(s)]`; for a mixed Poisson law it is the mgf of
# the rate law at `s - 1`.
pgf(d::Mixed, s::Real) = _mix(m -> pgf(m, s), d)
pgf(d::_MixedPoisson, s::Real) = _mgf(d.law, s - 1)

function Base.rand(rng::AbstractRNG, d::Mixed)
    return rand(rng, d.family(rand(rng, d.law)))
end
