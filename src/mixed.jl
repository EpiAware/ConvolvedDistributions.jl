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

The support of `family(p)` must be the same for every `p`, so a family such as
`p -> Uniform(0, p)` is refused with an error.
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
  or `p -> Binomial(10, p)`. The support of what it returns must not depend on
  the parameter.
  If it is a function that captures a value, such as `σ` in
  `m -> Normal(m, σ)`, a compiled ReverseDiff tape gives an error when it is
  replayed. A callable struct that holds the value in a field does not, if the
  field can hold any type of number.
- `law`: A continuous law of the parameter, with support inside the
  parameters `family` accepts. It need not subtype `Distribution`: it needs
  `pdf`, `cdf`, `minimum` and `maximum`, plus `mean` and `var` for the
  moments and `rand` for sampling. Under AD it also needs a differentiable
  `pdf` and an `EpiAwareADTools.map_params` method, which rebuilds the law
  with a function applied to each parameter.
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
    S = support_kind(typeof(family(_median_parameter(law))))
    return Mixed{_family_type(family), typeof(law), S}(family, law)
end
# A type is its own `Type{T}`, so `Poisson` and `Binomial` stay distinct.
_family_type(family) = typeof(family)
_family_type(::Type{T}) where {T} = Type{T}

# The parameter window the quadrature integrates over must lie inside the
# parameters `family` accepts, so a bad pairing fails at construction.
function _check_parameter_support(family, law)
    _check_law_methods(law, "mixed(family, law)")
    _check_continuous_law(law)
    _check_spread(law, x -> "family($x)")
    lo, hi = _fourier_leaf_bounds(law)
    try
        family(lo)
        family(hi)
    catch err
        err isa Union{ArgumentError, DomainError} || rethrow()
        throw(
            ArgumentError(
                "mixed(family, law) requires a law whose support " *
                    "[$lo, $hi] lies inside the parameters `family` accepts"
            )
        )
    end
    # Not at an end, where a family can lose part of its support, as it does at
    # a probability of zero.
    middle = _median_parameter(law)
    _check_fixed_support(family, (lo + middle) / 2, middle)
    return nothing
end

function _check_fixed_support(family, p, q)
    at_p, at_q = _support_ends(family(p)), _support_ends(family(q))
    all(map((a, b) -> isapprox(a, b; nans = true), at_p, at_q)) || throw(
        ArgumentError(
            "mixed(family, law) needs the support of `family(p)` to be the " *
                "same for every `p`, but that of `family($p)` is " *
                "[$(at_p[1]), $(at_p[2])] and that of `family($q)` is " *
                "[$(at_q[1]), $(at_q[2])]"
        )
    )
    return nothing
end
_support_ends(d) =
    (_support_bound(minimum, d, -Inf), _support_bound(maximum, d, Inf))

# A law that is not a `Distribution` must still have the methods a caller
# uses, so a missing one is named rather than left as a `MethodError` from
# inside the quadrature, and a value that is not a law at all gets the same
# error. `minimum` and `maximum` exist for any iterable, so they are called
# rather than looked up. `ofpoint` are the methods called at a point, and
# `point` is one of the kind the caller uses.
function _check_law_methods(
        law, who, oflaw = (maximum,), ofpoint = (pdf, cdf), point = 0.5
    )
    for f in ofpoint
        applicable(f, law, point) ||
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
    return nothing
end

function _missing_law_method(f, law, who)
    return "$who needs the method `$f` on a value of type " *
        "$(typeof(law)), which has none"
end

# A discrete law would give a probability of zero at every point the family
# can reach, so it is refused rather than mixed over.
function _check_continuous_law(law)
    if law isa DiscreteUnivariateDistribution ||
            support_kind(typeof(law)) === Discrete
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

const _MixedPoisson = Mixed{Type{Poisson}}

# `E[g(family(p))]` over the parameter law. For the mass or CDF at `x`, `g`
# changes where the CDF at `x` does.
_mix(g, d::Mixed) = _expectation(p -> g(d.family(p)), d.law, _NO_POINTS)
_mix(g, d::Mixed, x) =
    _expectation(p -> g(d.family(p)), d.law, _family_points(d, x))

struct _FamilyCDF{F, X}
    family::F
    x::X
end
(f::_FamilyCDF)(p) = Float64(primal(cdf(f.family(p), f.x)))

# The parameters at which the CDF of the family at `x` passes each mesh level,
# in increasing order. For a `Poisson` they are the quantiles of a `Gamma`.
@noinline function _family_points(d::_MixedPoisson, x)
    k = floor(Float64(primal(x)))
    k >= 0 || return _NO_POINTS
    return _mesh_points(Gamma(k + 1, 1.0), Float64)
end
@noinline function _family_points(d::Mixed, x)
    # The `cdf` of a family's law may take plain numbers alone.
    d, at = _primal_law(d), primal(x)
    lo, hi = _fourier_leaf_bounds(d.law)
    applicable(cdf, d.family(lo), at) || return _NO_POINTS
    # At the largest count the CDF is one whatever the parameter, and its mass
    # changes where the CDF one below does.
    cdf(d.family(lo), at) == cdf(d.family(hi), at) && (at -= 1)
    below = _FamilyCDF(d.family, at)
    isinf(maximum(d.law)) && (hi = _past_family(below, lo, hi))
    return _family_levels(below, lo, hi)
end

# A count in the far tail comes from parameters past the quantiles of the law.
function _past_family(below, lo, hi)
    for _ in 1:_FAMILY_STEPS
        abs(below(lo) - below(hi)) > 1 - _CONVOLVED_TAIL && break
        hi += hi - lo
    end
    return hi
end

function _family_levels(below, lo, hi)
    least, most = minmax(below(lo), below(hi))
    falls = below(lo) == most
    # A law that spans many orders of magnitude is searched on the log scale.
    to, from = lo >= 0 && hi > 100 * lo ?
        (p -> log(max(p, floatmin())), exp) : (identity, identity)
    # A point right by an end away from zero would send a panel in there, where
    # the distance from the end has few digits.
    apart = _FAMILY_APART * (hi - lo)
    low, high = to === identity ? lo + apart : lo, hi - apart
    points = map(_MESH_LEVELS) do level
        least < level < most || return NaN
        a, b = to(lo), to(hi)
        close = _FAMILY_CLOSE * min(level, 1 - level)
        for _ in 1:_FAMILY_STEPS
            m = (a + b) / 2
            p = below(from(m))
            abs(p - level) <= close && break
            (p > level) == falls ? (a = m) : (b = m)
        end
        point = from((a + b) / 2)
        return low < point < high ? point : NaN
    end
    return falls ? reverse(points) : points
end

# A point only has to place a panel, so its probability may be off by this much
# of the level. The steps have to reach a family far narrower than the law.
const _FAMILY_CLOSE = 0.1
const _FAMILY_STEPS = 60
const _FAMILY_APART = 1.0e-5

_representative(d::Mixed) = d.family(_median_parameter(d.law))

Distributions.params(d::Mixed) = (d.law,)
# The family may hold parameters too, so its type counts. It is read without a
# call where the compiler can tell it.
function EpiAwareADTools.safe_partype(d::Mixed{F}) where {F}
    P = safe_partype(d.law)
    T = Base.promote_op(_zero_at, F, float(P))
    T <: Real && isconcretetype(T) || (T = typeof(_zero_of(_representative(d))))
    return promote_type(P, T)
end
_zero_at(family, p) = _zero_of(family(p))
_zero_of(law) = zero(safe_partype(law))
Base.minimum(d::Mixed) = minimum(_representative(d))
Base.maximum(d::Mixed) = maximum(_representative(d))
Distributions.insupport(d::Mixed, x::Real) = insupport(_representative(d), x)
Base.eltype(::Type{<:Mixed{F, D, Discrete}}) where {F, D} = Int
Base.eltype(::Type{<:Mixed{F, D, Continuous}}) where {F, D} = Float64

Distributions.mean(d::Mixed) = _replayed(_mix_mean, d, 1)
_mix_mean(d, _) = _mix(mean, d)
Distributions.var(d::Mixed) = _replayed(_mix_var, d, 1)
function _mix_var(d, _)
    second_moment = _mix(m -> var(m) + mean(m)^2, d)
    return second_moment - _mix_mean(d, 1)^2
end
Distributions.mean(d::_MixedPoisson) = mean(d.law)
Distributions.var(d::_MixedPoisson) = mean(d.law) + var(d.law)

Distributions.pdf(d::Mixed, x::Real) = _replayed(_mix_pdf, d, x)
function _mix_pdf(d, x)
    insupport(d, x) || return zero(float(safe_partype(d)))
    return max(_mix(m -> pdf(m, x), d, x), zero(float(safe_partype(d))))
end
Distributions.logpdf(d::Mixed, x::Real) = _replayed(_mix_logpdf, d, x)
function _mix_logpdf(d, x)
    insupport(d, x) || return float(safe_partype(d))(-Inf)
    return log(_mix_pdf(d, x))
end
# A `Poisson` with a `Gamma` rate is a `NegativeBinomial`.
const _GammaPoisson = Mixed{Type{Poisson}, <:Gamma}
function _count_law(d::_GammaPoisson)
    r, θ = params(d.law)
    return NegativeBinomial(r, inv(1 + θ); check_args = false)
end
convolve_power(d::_GammaPoisson, k::Integer) =
    convolve_power(_count_law(d), k)
Distributions.pdf(d::_GammaPoisson, x::Real) = _mix_pdf(d, x)
Distributions.logpdf(d::_GammaPoisson, x::Real) = _mix_logpdf(d, x)
_mix_pdf(d::_GammaPoisson, x) = exp(_mix_logpdf(d, x))
_mix_logpdf(d::_GammaPoisson, x) = logpdf_ad_safe(_count_law(d), x)
Distributions.cdf(d::Mixed, x::Real) = _replayed(_mix_cdf, d, x)
function _mix_cdf(d, x)
    one_ = one(float(safe_partype(d)))
    return clamp(_mix(m -> cdf_ad_safe(m, x), d, x), zero(one_), one_)
end

@doc raw"
The quantile of a mixed law, found by a search on its `cdf`.

It is an integer where the laws of the family are counts.

See also: [`Mixed`](@ref), [`cdf_bracket_quantile`](@ref)
"
Distributions.quantile(d::Mixed, p::Real) = _replayed(_mixed_quantile, d, p)
function _mixed_quantile(d, p)
    _validate_quantile_p(p)
    p == 0 && return minimum(d)
    p == 1 && return maximum(d)
    return _numeric_quantile(d, p)
end

EpiAwareADTools.map_params(g::G, d::Mixed) where {G} =
    _rebuild(part -> map_params(g, part), g, d)
EpiAwareADTools.primal_distribution(d::Mixed) =
    _rebuild(primal_distribution, primal, d)
function _rebuild(f::F, g::G, d::Mixed{<:Any, <:Any, S}) where {F, G, S}
    family, law = _rebuild_family(f, g, d.family), f(d.law)
    return Mixed{_family_type(family), typeof(law), S}(family, law)
end

# The parameters a function captures cannot be reached. Those a callable struct
# holds, as numbers or in laws, are in its fields, unless its type fixes theirs.
_rebuild_family(f, g, family::Union{Function, Type}) = family
function _rebuild_family(f::F, g::G, family::T) where {F, G, T}
    T.name.wrapper === T && all(isconcretetype, fieldtypes(T)) && return family
    fields = ntuple(i -> getfield(family, i), Val(fieldcount(T)))
    return T.name.wrapper(map(x -> _rebuild_field(f, g, x), fields)...)
end
_rebuild_field(
    f, g, x::Union{Function, Type, Integer, Nothing, Symbol, AbstractString}
) = x
_rebuild_field(f, g::G, x::Real) where {G} = g(x)
_rebuild_field(f, g::G, x::Union{Tuple, AbstractArray}) where {G} =
    map(v -> _rebuild_field(f, g, v), x)
_rebuild_field(f::F, g, x) where {F} = f(x)

# `pgf(s) = E[pgf_family(p)(s)]`; for a mixed Poisson law it is the mgf of
# the rate law at `s - 1`.
pgf(d::Mixed, s::Real) = _replayed(_mixed_pgf, d, s)
_mixed_pgf(d, s) = _mix(m -> pgf(m, s), d)
_mixed_pgf(d::_MixedPoisson, s) = _mgf(d.law, s - 1)

function Base.rand(rng::AbstractRNG, d::Mixed)
    return rand(rng, d.family(rand(rng, d.law)))
end
