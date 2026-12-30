# Shared vocabulary owned by this package: how a wrapper distribution exposes
# the distribution it wraps, the quantity observed of it and the probability
# that its event occurs.

@doc raw"""
    occurrence_probability(d)

Total probability that the event described by `d` ever occurs.

A proper distribution always produces an outcome, so the fallback returns `1.0`.
The result lies in ``[0, 1]``, and it is the limit of the `cdf` as the argument
grows: a defective law's `cdf` is its proper `cdf` scaled by the occurrence
probability `p`, so `cdf(d, Inf) == p`.
Its `ccdf` is `1 - cdf`, so it counts the mass that never occurs as the event
`X = Inf`: `ccdf(d, Inf) == 1 - p`, not zero.
The survival conditional on occurrence is `1 - cdf(d, x) / p`.
Its `quantile` inverts that `cdf`, so a level above `p` gives the upper end of
the support.
Wrapper packages add methods for types that can fail to occur, for example a
censored or competing-risk distribution whose total mass is below one.

A combination of independent events occurs exactly when every part occurs, so
a [`Convolved`](@ref) has the product of its components' occurrence
probabilities, and a `Difference`, `Product` or `Ratio` the product of its pair.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.occurrence_probability(Gamma(2.0, 1.5))

# output

1.0
```
"""
occurrence_probability(d) = 1.0

@doc raw"""
    get_dist(d)

The distribution that `d` immediately wraps.

The fallback returns `d` itself (`===`) when nothing is wrapped, so an
unwrapped distribution is its own wrapped distribution.
Methods for the `Distributions` wrappers live here: a `Truncated` returns its
`untruncated` distribution, a `Censored` its `uncensored` distribution, and a
`Product` or vector-valued `product_distribution` of univariate distributions the
vector of its component distributions.
Wrapper packages add a method for their own types only.
The combination types of this package unwrap to their components, so
`get_dist_recursive` of a `Convolved` is the vector of its innermost components.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = truncated(Gamma(2.0, 1.5); upper = 4.0)
ConvolvedDistributions.get_dist(d) == Gamma(2.0, 1.5)

# output

true
```
"""
get_dist(d) = d
get_dist(d::Distributions.Truncated) = d.untruncated
get_dist(d::Distributions.Censored) = d.uncensored
get_dist(d::Distributions.Product) = collect(d.v)
get_dist(d::Distributions.ProductDistribution{1, 0}) = collect(d.dists)

@doc raw"""
    get_dist_recursive(d)

The innermost base distribution beneath every wrapper of `d`.

This is the fixed point of [`get_dist`](@ref): it unwraps one layer at a time
until `get_dist` returns its argument.
When a layer unwraps to a vector of distributions, as a `Product` does, the
recursion is applied to each element and a vector is returned.
Wrapper packages only add a [`get_dist`](@ref) method for their own types.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = truncated(truncated(Gamma(2.0, 1.5); upper = 8.0); upper = 4.0)
ConvolvedDistributions.get_dist_recursive(d) == Gamma(2.0, 1.5)

# output

true
```
"""
function get_dist_recursive(d)
    next = get_dist(d)
    next === d && return d
    next isa AbstractVector && return map(get_dist_recursive, next)
    return get_dist_recursive(next)
end

@doc raw"""
    has_weight(d)

Whether the `logpdf` of `d` carries a weight that its other methods leave out.

The weight belongs to an observation of `d` and not to its law, so it has no
meaning inside a sum, difference, product, ratio or compound, and these refuse a
part that has one.
The fallback asks the distribution that `d` wraps, through [`get_dist`](@ref),
and is `false` when nothing is wrapped.
A package with a weighted type adds a method that returns `true`.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.has_weight(truncated(Gamma(2.0, 1.5); upper = 4.0))

# output

false
```
"""
function has_weight(d)
    inner = get_dist(d)
    inner === d && return false
    return inner isa AbstractVector ? any(has_weight, inner) : has_weight(inner)
end
# The parts of a combination were checked when it was built.
has_weight(::AbstractConvolvedDistribution) = false

@doc raw"""
    observed_distribution(d)

The univariate distribution of the quantity observed of `d`.

A distribution is its own observed quantity, so the fallback returns `d` itself.
A package that composes delays adds a method for a type that holds several and is
observed as one, such as a chain of delays observed as its total.
Code that needs a total delay can then ask for it without depending on that
package.
A type with no single observed quantity should throw an `ArgumentError`.

# Arguments
- `d`: a distribution, or a type composed of several.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

mean(ConvolvedDistributions.observed_distribution(Gamma(2.0, 1.5)))

# output

3.0
```
"""
observed_distribution(d) = d

# The combination types unwrap to their components: one `Distribution` per
# component for `Convolved` (any number), and the `X`/`Y` pair for the rest.
occurrence_probability(d::Convolved) =
    _over_parts(*, occurrence_probability, d.components)
function occurrence_probability(d::Union{Difference, Product, Ratio})
    return occurrence_probability(d.x) * occurrence_probability(d.y)
end
occurrence_probability(d::Distributions.AffineDistribution) =
    occurrence_probability(d.ρ)
# As one less what never occurs, which is exactly one where every part does.
function occurrence_probability(d::UnivariateMixture)
    laws, weights = components(d), probs(d)
    return 1 - sum(i -> _never_occurs(weights[i], laws[i]), eachindex(weights))
end
@noinline _never_occurs(weight, law) =
    weight * (1 - occurrence_probability(law))

get_dist(d::Convolved) = collect(d.components)
get_dist(d::Difference) = [d.x, d.y]
get_dist(d::Product) = [d.x, d.y]
get_dist(d::Ratio) = [d.x, d.y]
get_dist(d::Compound) = [d.count, d.summand]

# A combination has no `params` to rebuild it from, so EpiAwareADTools needs a
# method for each of its two ways to rebuild a law: `primal_distribution`, and
# `map_params`, which `forward_differentiated` goes through.
const _Combination = Union{Convolved, Difference, Product, Ratio, Compound}
EpiAwareADTools.primal_distribution(d::_Combination) =
    _rebuild(primal_distribution, d)
EpiAwareADTools.map_params(g::G, d::_Combination) where {G} =
    _rebuild(c -> map_params(g, c), d)

# `d` with `f` applied to each component, keeping the solver method.
_rebuild(f::F, d::Convolved) where {F} =
    Convolved(map(f, d.components), d.method)
_rebuild(f::F, d::Difference) where {F} =
    Difference(f(d.x), f(d.y); method = d.method)
_rebuild(f::F, d::Product) where {F} =
    Product(f(d.x), f(d.y); method = d.method)
_rebuild(f::F, d::Ratio) where {F} = Ratio(f(d.x), f(d.y); method = d.method)
_rebuild(f::F, d::Compound) where {F} =
    Compound(f(d.count), f(d.summand); method = d.method)

# A compound sum occurs when each of its `N` summands does, and `N = 0` counts
# as occurring: ``E[q^N]``, the count's probability generating function at the
# summand's occurrence probability `q`.
function occurrence_probability(d::Compound)
    return pgf(d.count, occurrence_probability(d.summand))
end

@doc raw"""
    density_breaks(d)

The points inside the support of `d` where its density jumps or has a corner.

A sum, difference, product or ratio ends a panel of its quadrature at each of
them, as a panel that crosses a jump loses accuracy.
A package whose distribution has such points, such as a delay with a hazard that
changes at given times, adds a method that returns them as a tuple or a vector.
The fallback returns `()`, and a method for a law that never has any does the
same: beside a uniform window that is quicker than an empty vector.
The ends of the support are known already and need not be listed.

A law that holds a mixture says so with
[`ConvolvedDistributions.mixture_parts`](@ref) instead.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.density_breaks(Gamma(2.0, 1.5))

# output

()
```
"""
density_breaks(d) = ()
density_breaks(d::Distributions.Truncated) = density_breaks(d.untruncated)
density_breaks(d::Distributions.Censored) = density_breaks(d.uncensored)
density_breaks(d::Distributions.AffineDistribution) =
    map(x -> d.μ + d.σ * x, density_breaks(d.ρ))
density_breaks(d::UnivariateMixture) =
    _joined(map(density_breaks, components(d)))
_joined(::AbstractVector{Tuple{}}) = ()
_joined(breaks) = reduce(vcat, map(collect, breaks))

# A combination has a corner where a jump of one part meets an end or a jump of
# another. One with a count has an end of the other part at each value of the
# count. Without either it lists none, though it may have corners at the ends
# alone, which the quadrature finds for itself.
function _places(d)
    support_kind(typeof(d)) === Discrete || return collect(
        promote(minimum(d), maximum(d), density_breaks(d)...)
    )
    # The values the count can take, but for a mass too small to matter.
    lo, hi = map(
        p -> _window_quantile(d, p), (_CONVOLVED_TAIL, 1 - _CONVOLVED_TAIL)
    )
    first, last = _lattice_range(lo, hi)
    return collect(Float64, first:last)
end
_meetings(op, xs, ys) =
    filter(isfinite ∘ primal, vec([op(x, y) for x in xs, y in ys]))
_smooth_parts(d, parts) = _mixed_slot(d) === nothing &&
    all(c -> isempty(density_breaks(c)), parts)
function density_breaks(d::Convolved)
    parts = _count_pair(d.components, d.method)
    _smooth_parts(d, parts) && return ()
    return mapreduce(_places, (xs, ys) -> _meetings(+, xs, ys), parts)
end
density_breaks(d::Difference) = _pair_breaks(-, d)
density_breaks(d::Product) = _pair_breaks(*, d)
density_breaks(d::Ratio) = _pair_breaks(/, d)
function _pair_breaks(op, d)
    _smooth_parts(d, (d.x, d.y)) && return ()
    return _meetings(op, _places(d.x), _places(d.y))
end

@doc raw"""
    mixture_parts(d)

The laws whose weighted sum is `d`, as `(weight, law)` pairs to iterate over.

A law that is not a mixture gives itself, with a weight of one.
A `MixtureModel` gives its components, also inside a law that is truncated,
censored, or shifted and scaled, and each part is then truncated, censored or
moved in the same way.
A part that a truncation removes is left out, and a part that is a mixture gives
its own parts.

Read the pairs in a loop, as in the example, and keep no list of them: a stored
pair can get a wrong derivative from Enzyme where the parts are of different
types.
[`ConvolvedDistributions.map_parts`](@ref) changes the law of each part.

An integral over a mixture is taken a part at a time, as a part much narrower
than the rest can otherwise be missed.
A package whose distribution wraps another adds a method, so that a mixture
inside it is seen.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: mixture_parts

d = MixtureModel([Gamma(2.0, 1.0), Normal(4.5, 0.01)], [0.7, 0.3])
for (weight, part) in mixture_parts(2.0 * d)
    println(weight, " of mean ", mean(part))
end

# output

0.7 of mean 4.0
0.3 of mean 9.0
```

A law of your own that is a mixture gives the parts of it:

```jldoctest
using ConvolvedDistributions, Distributions

struct MostlyGamma <: ContinuousUnivariateDistribution end
law(::MostlyGamma) =
    MixtureModel([Normal(4.5, 0.003), Gamma(3.0, 1.0)], [0.3, 0.7])
Base.minimum(::MostlyGamma) = -Inf
Base.maximum(::MostlyGamma) = Inf
for f in (:pdf, :logpdf, :cdf, :quantile)
    @eval Distributions.$f(d::MostlyGamma, x::Real) = $f(law(d), x)
end
ConvolvedDistributions.mixture_parts(d::MostlyGamma) =
    ConvolvedDistributions.mixture_parts(law(d))

d = MostlyGamma()
delay = Gamma(2.0, 1.5)
logpdf(convolved(d, delay), 8.0) ≈ logpdf(convolved(law(d), delay), 8.0)

# output

true
```

One that changes the law it holds changes each part in the same way, with
[`ConvolvedDistributions.map_parts`](@ref):

```julia
ConvolvedDistributions.mixture_parts(d::Delayed) =
    ConvolvedDistributions.map_parts(
        part -> Delayed(part, d.by),
        ConvolvedDistributions.mixture_parts(d.delay)
    )
```
"""
mixture_parts(d) = ((1, d),)
function mixture_parts(d::UnivariateMixture)
    parts = _Parts(probs(d), components(d))
    all(c -> _is_whole(mixture_parts(c)), parts.laws) && return parts
    return _Parts(
        [p * w for (p, m) in parts for (w, _) in mixture_parts(m)],
        [c for (_, m) in parts for (_, c) in mixture_parts(m)]
    )
end
mixture_parts(d::Distributions.AffineDistribution) =
    _map_parts(c -> d.μ + d.σ * c, d, mixture_parts(d.ρ))
mixture_parts(d::Distributions.Censored) = _map_parts(
    c -> Distributions.censored(c, d.lower, d.upper), d,
    mixture_parts(d.uncensored)
)
mixture_parts(d::Distributions.Truncated) =
    _truncated_parts(d, mixture_parts(d.untruncated))

# One part is the law itself.
_map_parts(f, d, ::Tuple{Any}) = ((1, d),)
_map_parts(f, d, parts) = map_parts(f, parts)
_truncated_parts(d, ::Tuple{Any}) = ((1, d),)
function _truncated_parts(d, parts)
    cut = map_parts(c -> truncated_ad_safe(c, d.lower, d.upper), parts)
    kept = _Parts(
        [p for (p, c) in cut if primal(c.tp) > 0],
        [c for (_, c) in cut if primal(c.tp) > 0]
    )
    return _Parts([p * c.tp / d.tp for (p, c) in kept], kept.laws)
end

# The parts of a mixture as pairs `(weight, law)`. A pair of a number and a law
# whose type is not known gets a wrong derivative from Enzyme, or none, once it
# is stored. So the two are kept apart, and a pair is made where it is read, in
# a call that knows its type.
struct _Parts{W, L}
    weights::W
    laws::L
end
Base.length(parts::_Parts) = length(parts.weights)
Base.iterate(parts::_Parts, i = 1) = i > length(parts) ? nothing :
    (_one_part(parts.weights[i], parts.laws[i]), i + 1)
@noinline _one_part(weight, law) = (weight, law)
# The same without that call, for a loop that only hands each law to a function.
_unpaired(parts) = parts
_unpaired(parts::_Parts) = zip(parts.weights, parts.laws)

@doc raw"""

    map_parts(f, parts)

The `parts` that [`mixture_parts`](@ref) gives, with `f` applied to the law of
each and the weights as they were.

Use it for a law of your own that changes the law it holds.
A list of new pairs would lose derivatives in Enzyme where the parts are of
different types.

# Arguments
- `f`: a function of one distribution that gives another.
- `parts`: the pairs of a weight and a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: map_parts, mixture_parts

d = MixtureModel([Gamma(2.0, 1.0), Normal(4.5, 0.5)], [0.7, 0.3])
parts = map_parts(part -> 2.0 * part, mixture_parts(d))
[(weight, mean(part)) for (weight, part) in parts]

# output

2-element Vector{Tuple{Float64, Float64}}:
 (0.7, 4.0)
 (0.3, 9.0)
```
"""
map_parts(f, parts::_Parts) = _Parts(parts.weights, map(f, parts.laws))
map_parts(f, ((weight, law),)::Tuple{Any}) = ((weight, f(law)),)
map_parts(f, parts) =
    _Parts([p for (p, _) in parts], [f(c) for (_, c) in parts])

@doc raw"""
    density_scale(law)

The width over which the density of `law` changes, or `0.0` when it is not
known.

A package that scores many dates with one set of points uses it to tell whether
those points are close enough together.
It is known for a `Gamma`, `Exponential`, `Weibull`, `LogNormal`, `Normal` and
`Uniform`, for one of these that is truncated, shifted or scaled, and for a
mixture of any of them.

Add a method for a law of your own whose density is smooth between its ends and
its [`density_breaks`](@ref), and is not infinite except at zero.
Its standard deviation will do for a law with one peak and no sharp start.

# Arguments
- `law`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.density_scale(Normal(5.0, 2.0)),
ConvolvedDistributions.density_scale(Beta(2.0, 3.0))

# output

(2.0, 0.0)
```
"""
density_scale(law) = 0.0
density_scale(law::Normal) = Float64(primal(std(law)))
density_scale(law::Union{Exponential, Gamma, LogNormal, Uniform, Weibull}) =
    _skewed_scale(primal_distribution(law))
density_scale(law::Distributions.Truncated) = density_scale(law.untruncated)
density_scale(law::UnivariateMixture) =
    minimum(density_scale, components(law))
# A density that is infinite at zero would be so at another time.
density_scale(law::Distributions.AffineDistribution) =
    iszero(law.μ) && law.σ > 0 || !_starts_infinite(law.ρ) ?
    Float64(primal(abs(law.σ))) * density_scale(law.ρ) : 0.0

# This is well below the standard deviation for a skewed law, whose mass sits
# near its start.
function _skewed_scale(law)
    s, m = Float64(std(law)), Float64(mean(law) - minimum(law))
    isnan(s) && return s
    isfinite(s) && isfinite(m) && return s * m / (s + m)
    return Float64(quantile(law, 0.75) - quantile(law, 0.25))
end
function _starts_infinite(law)
    plain = primal_distribution(law)
    return isinf(pdf(plain, minimum(plain)))
end
