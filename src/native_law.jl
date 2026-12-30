# The law to compute with, where a law has another form. The closed forms go by
# the type of a law, so one stored by its mean and standard deviation has none
# of its own.

@doc raw"""
    native_law(d)

The law that `d` is computed as, which is `d` itself unless it has another form.

Closed forms are found from the type of a law.
A package whose distribution holds a family by other parameters, such as a
`Gamma` by its mean, gives the family here.
The densities, probabilities and quantiles of a combination then use the closed
forms of that family; its generating functions do not.
The combination still stores `d`, so its parameters do not change.

It is asked once for each call, or once for a batch, and only where
[`has_native_law`](@ref) is `true` for each part that has another form.
A truncated, censored, shifted or scaled law, a mixture, a combination, a
[`mixed`](@ref) law and a [`chain_size`](@ref) ask the laws they hold.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: ConvolvedDistributions as CD

struct GammaByMean{T} <: ContinuousUnivariateDistribution
    mean::T
end
CD.has_native_law(d::GammaByMean) = d.mean > 0
CD.native_law(d::GammaByMean) = Gamma(2.0, d.mean / 2)

d = convolved(GammaByMean(6.0), Uniform(0.0, 1.0))
cdf(d, 4.0) == cdf(convolved(Gamma(2.0, 3.0), Uniform(0.0, 1.0)), 4.0)

# output

true
```
"""
native_law(d) = d

@doc raw"""
    has_native_law(d)

Whether [`native_law`](@ref) can be asked for `d`, or `nothing` for a law that
has no other form.

It is `nothing` unless a package adds a method.
A method returns `true`, or `false` for parameters that have no native law, such
as those that are not valid.
The law, and any combination that holds it, is then computed as it stands, and
`native_law` never has to answer for them.
For one type it must always return `nothing` or always a `Bool`, so that the
compiler can drop the question for laws with no other form.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.has_native_law(Gamma(2.0, 1.5)) === nothing

# output

true
```
"""
has_native_law(d) = nothing

# The law that a value of `d` is found from. Its type depends on the values, so
# it is only for a question with no derivative.
_computed(d) = has_native_law(d) === true ? native_law(d) : d

# One part that is not valid keeps the whole as it stands.
_both(a::Bool, b::Bool) = a & b
_both(::Nothing, b) = b
_both(a::Bool, ::Nothing) = a
_both(a) = a
_both(a, b, c, rest...) = _both(_both(a, b), c, rest...)

has_native_law(d::Truncated) = has_native_law(d.untruncated)
native_law(d::Truncated) = Truncated(
    native_law(d.untruncated), d.lower, d.upper, d.loglcdf, d.lcdf, d.ucdf,
    d.tp, d.logtp
)
has_native_law(d::Distributions.Censored) = has_native_law(d.uncensored)
native_law(d::Distributions.Censored) = Distributions.Censored(
    native_law(d.uncensored), d.lower, d.upper; check_args = false
)
has_native_law(d::Distributions.AffineDistribution) = has_native_law(d.ρ)
native_law(d::Distributions.AffineDistribution) = d.μ + d.σ * native_law(d.ρ)
# Parts of types that are not known are asked one at a time, by `_of_part`.
has_native_law(d::UnivariateMixture) =
    isconcretetype(eltype(components(d))) ?
    mapfoldl(has_native_law, _both, components(d)) : nothing
native_law(d::Distributions.MixtureModel) =
    Distributions.MixtureModel(map(native_law, components(d)), d.prior)
has_native_law(d::_Combination) =
    _over_parts(_both, has_native_law, _parts(d))
native_law(d::_Combination) = _rebuild(native_law, d)
has_native_law(d::ChainSize) = has_native_law(d.law)
native_law(d::ChainSize) = ChainSize(native_law(d.law), d.seeds)
has_native_law(d::Mixed) = has_native_law(d.law)
function native_law(d::Mixed{F, <:Any, S}) where {F, S}
    law = native_law(d.law)
    return Mixed{F, typeof(law), S}(d.family, law)
end
