# The solver functions, one for each quantity, which serve all five laws. Each
# takes the law, a tuple of the laws it combines, the point and the solver, as
# in `convolved_cdf(d, parts, x, method)`. A closed form is a method for a more
# specific type of law and tuple, such as `Convolved` and
# `Tuple{Gamma, Uniform}`, so multiple dispatch prefers it.
#
# The `AnalyticalSolver` method of a sum takes any number of parts: it looks for
# a pair that `convolve_pair` adds up, replaces the pair by its sum, and starts
# again. The other laws have two parts and ask their own `*_pair` function. With
# no closed form, the numeric route is an exact sum over counts or quadrature.
#
# A vector of points goes the same way for the laws that share work between
# them, which are a sum and a random sum.

@doc raw"""

    convolve_pair(a, b)

The analytic sum distribution for `a + b`, or `nothing` when no closed
form is registered for the pair. This is the extension point a
downstream package adds a method to, to teach `convolved` a closed
form for its own distribution type: dispatch (not `try`/`catch`) keeps
the path differentiable under every AD backend, and returning
`nothing` (rather than throwing) is what tells the caller to fall back
to pairwise collapse or numeric quadrature instead.

For the built-in families, `Gamma` and `Exponential` additionally need
matching scales, and `Binomial` and `NegativeBinomial` matching success
probabilities.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyPairDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.convolve_pair(::MyPairDelay, ::MyPairDelay)
    return Exponential(2.0)
end
```

See also: [`convolve_power`](@ref)
"""
convolve_pair(a, b) = nothing

convolve_pair(a::Normal, b::Normal) =
    Normal(a.μ + b.μ, sqrt(a.σ^2 + b.σ^2); check_args = false)

# Two laws whose scales, or success probabilities, agree sum to one with that
# parameter. When they are separate parameters that only happen to agree, each
# must still get its own derivative. The log of the characteristic function is
# linear in the shape (or count), so the mean of the two weighted by shape
# matches the sum to first order in their difference.
_shared_parameter(n, p, m, q) = (n * p + m * q) / (n + m)

function convolve_pair(a::Exponential, b::Exponential)
    scale(a) ≈ scale(b) || return nothing
    return Gamma(2, (scale(a) + scale(b)) / 2; check_args = false)
end

function convolve_pair(a::Gamma, b::Gamma)
    scale(a) ≈ scale(b) || return nothing
    θ = _shared_parameter(shape(a), scale(a), shape(b), scale(b))
    return Gamma(shape(a) + shape(b), θ; check_args = false)
end

convolve_pair(a::Poisson, b::Poisson) =
    Poisson(a.λ + b.λ; check_args = false)

function convolve_pair(a::Binomial, b::Binomial)
    succprob(a) ≈ succprob(b) || return nothing
    n, m = ntrials(a), ntrials(b)
    n + m == 0 && return a
    p = _shared_parameter(n, succprob(a), m, succprob(b))
    return Binomial(n + m, p; check_args = false)
end

function convolve_pair(a::NegativeBinomial, b::NegativeBinomial)
    succprob(a) ≈ succprob(b) || return nothing
    r, s = params(a)[1], params(b)[1]
    p = _shared_parameter(r, succprob(a), s, succprob(b))
    return NegativeBinomial(r + s, p; check_args = false)
end

@doc raw"""

    convolve_power(d, k)

The analytic distribution of the sum of `k` iid copies of `d`, or
`nothing` when no closed form is registered for the family. This is
the extension point `convolved(d, k)` calls first, before falling back
to `k - 1` applications of [`convolve_pair`](@ref) or numeric
quadrature; a downstream package adds a method here to give its own
distribution type an `O(1)` repeat instead of the built `k`-component
fold.

For the built-in families this is registered directly rather than
routed through repeated `convolve_pair` collapse, since a family
closed under addition has a direct `k`-fold formula (e.g.
`Gamma(shape, scale)` becomes `Gamma(k * shape, scale)`). `Exponential`
is the one family whose repeat is not itself an `Exponential`: `k` iid
`Exponential(θ)` sum to `Gamma(k, θ)`.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyPowerDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.convolve_power(::MyPowerDelay, k::Integer)
    return Exponential(2.0 * k)
end
```

See also: [`convolve_pair`](@ref)
"""
convolve_power(d::UnivariateDistribution, k::Integer) = nothing

function convolve_power(d::Normal, k::Integer)
    μ, σ = params(d)
    return Normal(k * μ, sqrt(k) * σ; check_args = false)
end

convolve_power(d::Exponential, k::Integer) =
    Gamma(k, scale(d); check_args = false)

function convolve_power(d::Gamma, k::Integer)
    α, θ = params(d)
    return Gamma(k * α, θ; check_args = false)
end

convolve_power(d::Poisson, k::Integer) =
    Poisson(k * params(d)[1]; check_args = false)

function convolve_power(d::Binomial, k::Integer)
    n, p = params(d)
    return Binomial(k * n, p; check_args = false)
end

function convolve_power(d::NegativeBinomial, k::Integer)
    r, p = params(d)
    return NegativeBinomial(k * r, p; check_args = false)
end

convolve_power(d::Geometric, k::Integer) =
    NegativeBinomial(k, succprob(d); check_args = false)
convolve_power(d::Bernoulli, k::Integer) =
    Binomial(k, succprob(d); check_args = false)

# ---------------------------------------------------------------------------
# Pairwise analytic collapse: the n-component fold
# ---------------------------------------------------------------------------

@doc raw"""

    _collapse_analytic_pair(components::Tuple)

Scan every component pair (not just adjacent ones, so a non-analytic
component sitting between two collapsible ones does not block them) for
one where [`convolve_pair`](@ref) succeeds; replace that pair with the
resulting distribution and return the reduced tuple, or `nothing` when
no pair collapses. Written as head/tail `Tuple` recursion (dispatching
on the empty- and single-element base cases below), rather than
building the result through a mutable `Vector`, so it stays
`@inferred`-stable for the common small-`n` case instead of widening to
`Any`.
"""
_collapse_analytic_pair(::Tuple{}) = nothing
_collapse_analytic_pair(::Tuple{Any}) = nothing

function _collapse_analytic_pair(components::Tuple)
    head = components[1]
    rest = Base.tail(components)
    found = _collapse_with_head(head, rest)
    found === nothing || return found
    reduced_rest = _collapse_analytic_pair(rest)
    reduced_rest === nothing && return nothing
    return (head, reduced_rest...)
end

# Try `head` against each element of `rest` in turn; on a match, return
# the reduced tuple with `head` and that element merged (dropped from
# their original positions, `merged` taking the earlier one), else
# `nothing`.
_collapse_with_head(head, ::Tuple{}) = nothing

function _collapse_with_head(head, rest::Tuple)
    merged = convolve_pair(head, rest[1])
    merged === nothing || return (merged, Base.tail(rest)...)
    found = _collapse_with_head(head, Base.tail(rest))
    found === nothing && return nothing
    return (found[1], rest[1], Base.tail(found)...)
end

# Fold `components` down to a single analytic distribution by repeated
# pairwise collapse, or `nothing` when the fold gets stuck.
function _fully_collapse(components::Tuple)
    remaining = components
    while length(remaining) > 1
        reduced = _collapse_analytic_pair(remaining)
        reduced === nothing && return nothing
        remaining = reduced
    end
    return remaining[1]
end

@doc raw"""

    difference_pair(x, y)

The analytic distribution for `x - y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `difference` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyDiffDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.difference_pair(::MyDiffDelay, ::MyDiffDelay)
    return Normal(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)
"""
difference_pair(x, y) = nothing

function difference_pair(x::Normal, y::Normal)
    return Normal(
        mean(x) - mean(y), sqrt(var(x) + var(y)); check_args = false
    )
end

@doc raw"""

    product_pair(x, y)

The analytic distribution for `x * y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `product` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyProdDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.product_pair(::MyProdDelay, ::MyProdDelay)
    return LogNormal(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)
"""
product_pair(x, y) = nothing

function product_pair(x::LogNormal, y::LogNormal)
    μx, σx = params(x)
    μy, σy = params(y)
    return LogNormal(μx + μy, sqrt(σx^2 + σy^2); check_args = false)
end

@doc raw"""

    ratio_pair(x, y)

The analytic distribution for `x / y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `ratio` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyRatioDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.ratio_pair(::MyRatioDelay, ::MyRatioDelay)
    return Cauchy(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)
"""
ratio_pair(x, y) = nothing

# Normal(0, σx) / Normal(0, σy) ~ Cauchy(0, σx / σy). Only the zero-mean
# case is analytic: the general Marsaglia-Hinkley density has no
# elementary closed form and no `Distributions.jl` type, so non-zero
# means stay on the numeric path. The gradient in a mean is zero there by
# symmetry; the `Ratio` docstring has what that leaves out.
function ratio_pair(x::Normal, y::Normal)
    μx, σx = params(x)
    μy, σy = params(y)
    (iszero(μx) && iszero(μy)) || return nothing
    return Cauchy(zero(σx / σy), σx / σy)
end

# Gamma(αx, θx) / Gamma(αy, θy) ~ (θx / θy) * BetaPrime(αx, αy). Unequal
# scales are supported (unlike `convolve_pair(::Gamma, ::Gamma)`, which
# needs equal scales) since the scale ratio simply factors out. The
# affine wrapper is returned even when θx == θy so the return type stays
# value-independent.
function ratio_pair(x::Gamma, y::Gamma)
    αx, θx = params(x)
    αy, θy = params(y)
    return (θx / θy) * BetaPrime(αx, αy)
end

# Chisq(ν1) / Chisq(ν2) ~ (ν1 / ν2) * FDist(ν1, ν2). Registered
# separately from the Gamma rule because Chisq is its own Distributions.jl
# type; equivalent to it since Chisq(ν) == Gamma(ν / 2, 2) and the scales
# cancel in the Gamma rule above.
function ratio_pair(x::Chisq, y::Chisq)
    νx, = params(x)
    νy, = params(y)
    return (νx / νy) * FDist(νx, νy)
end

@doc raw"""

    compound_pair(count, summand)

The analytic distribution of the random sum `X_1 + ... + X_N` with
`N ~ count` and i.i.d. `X_i ~ summand`, or `nothing` when no closed
form is registered for the pair. This is the extension point a
downstream package adds a method to, to teach `compound` a closed form
for its own count or summand type: dispatch (not `try`/`catch`) keeps
the path differentiable under every AD backend, and returning
`nothing` (rather than throwing) is what tells the caller to fall back
to the exact recursion instead.

The built-in pairs are the Bernoulli-thinning identities, verified
through the generating-function composition
``\mathrm{pgf}_Z(s) = \mathrm{pgf}_N(\mathrm{pgf}_X(s))``: a
`Bernoulli(q)` summand thins `Poisson(λ)` to `Poisson(λ q)`,
`Binomial(n, p)` to `Binomial(n, p q)`, and `NegativeBinomial(r, p)`
or `Geometric(p)` to the same family with success probability
`p / (1 - (1 - p)(1 - q))`.

# Arguments
- `count`: The distribution of the number of terms `N`.
- `summand`: The distribution of each term `X_i`.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyCount <: DiscreteUnivariateDistribution end
function ConvolvedDistributions.compound_pair(::MyCount, ::Bernoulli)
    return Poisson(1.0)
end
```

See also: [`convolve_pair`](@ref), [`pgf`](@ref)
"""
compound_pair(count, summand) = nothing

# Poisson(λ) thinned by Bernoulli(q): pgf exp(λ (1 - q + q s - 1)) =
# exp(λ q (s - 1)).
function compound_pair(count::Poisson, summand::Bernoulli)
    λ, = params(count)
    q, = params(summand)
    return Poisson(λ * q)
end

# Binomial(n, p) thinned by Bernoulli(q): pgf (1 - p + p (1 - q + q s))^n
# = (1 - p q + p q s)^n.
function compound_pair(count::Binomial, summand::Bernoulli)
    n, p = params(count)
    q, = params(summand)
    return Binomial(n, p * q)
end

# NegativeBinomial(r, p) thinned by Bernoulli(q): with
# c = 1 - (1 - p)(1 - q), the pgf (p / (1 - (1 - p)(1 - q + q s)))^r
# rearranges to ((p / c) / (1 - ((1 - p) q / c) s))^r, and
# 1 - p / c = (1 - p) q / c, so the result is NegativeBinomial(r, p / c).
function compound_pair(count::NegativeBinomial, summand::Bernoulli)
    r, p = params(count)
    q, = params(summand)
    return NegativeBinomial(r, _thinned_succprob(p, q))
end

# Geometric(p) is NegativeBinomial(1, p): the same identity.
function compound_pair(count::Geometric, summand::Bernoulli)
    p, = params(count)
    q, = params(summand)
    thinned = _thinned_succprob(p, q)
    # `Geometric(1)` is a point mass at zero, but Distributions evaluates its
    # density there as `0 * log1p(-1)`, a `NaN`. The same law as a
    # `NegativeBinomial(1, 1)` is exact.
    return thinned == 1 ? NegativeBinomial(one(thinned), thinned) :
        Geometric(thinned)
end

# `p / (1 - (1 - p)(1 - q))` written as `p / (p + q (1 - p))`: the same value,
# but exactly `1` at `q = 0`, where the first form rounds above one and
# `NegativeBinomial`/`Geometric` reject it.
_thinned_succprob(p, q) = p / (p + q * (1 - p))

# ---------------------------------------------------------------------------
# One function for each quantity
# ---------------------------------------------------------------------------

# One point or a batch.
const _Points = Union{Real, AbstractVector{<:Real}}

# The closed form of a pair, or `nothing`.
_closed_pair(::Convolved, parts) = _fully_collapse(parts)
_closed_pair(::Difference, parts) = difference_pair(parts...)
_closed_pair(::Product, parts) = product_pair(parts...)
_closed_pair(::Ratio, parts) = ratio_pair(parts...)
_closed_pair(::Compound, parts) = compound_pair(parts...)

# `direct` of the closed form `law` of `d`.
_closed(direct::F, d, law, x::Real) where {F} = _evaluate(direct, d, law, x)
_closed(direct::F, d, law, xs) where {F} =
    _at_each(_closed_at, d, xs, direct, law)
_closed_at(d, x, direct::F, law) where {F} = _evaluate(direct, d, law, x)

# The `AnalyticalSolver` method of `generic`: the closed form of the pair where
# it has one, and otherwise the numeric route.
function _analytic(
        generic::F, direct::G, d, parts::Tuple, x, method
    ) where {F, G}
    law = _closed_pair(d, parts)
    law === nothing && return _no_closed_form(generic, d, parts, x, method)
    return _closed(direct, d, law, x)
end
# A sum collapses one pair at a time, so any number of components works.
function _analytic(
        generic::F, direct::G, d::Convolved, parts::Tuple, x, method
    ) where {F, G}
    length(parts) == 1 && return _closed(direct, d, parts[1], x)
    x isa AbstractVector && has_point_method(generic, parts) &&
        return _at_each(_by_point_form, d, x, generic, parts, method)
    terms = _sum_terms(parts...)
    length(terms) > length(parts) &&
        return generic(Convolved(terms, method), terms, x, method)
    reduced = _collapse_analytic_pair(parts)
    reduced === nothing && return _no_closed_form(generic, d, parts, x, method)
    length(reduced) == 1 && return _closed(direct, d, reduced[1], x)
    return generic(Convolved(reduced, method), reduced, x, method)
end

@doc raw"""
    has_point_method(quantity, components)

Whether `quantity`, such as [`convolved_cdf`](@ref), has a method for one point
of these `components` that a vector of points should use at each point.

Set it to `true` for a pair of your own that you give such a method.
Leave it for a pair that also has a method for a vector.

# Arguments
- `quantity`: the function with the method.
- `components`: the tuple of laws that are added.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: Convolved, convolved_cdf, has_point_method

const WindowedRayleigh = Tuple{Uniform, Rayleigh}
ConvolvedDistributions.convolved_cdf(
    d::Convolved, (u, r)::WindowedRayleigh, x::Real, ::AnalyticalSolver
) = cdf(convolved(r, u), x)
ConvolvedDistributions.has_point_method(
    ::typeof(convolved_cdf), ::WindowedRayleigh
) = true

d = convolved(Uniform(0.0, 1.0), Rayleigh(2.0))
cdf(d, [1.0, 3.0]) == [cdf(d, 1.0), cdf(d, 3.0)]

# output

true
```
"""
has_point_method(quantity, components) = false
_by_point_form(d, x, generic::F, parts, method) where {F} =
    generic(d, parts, x, method)

function _no_closed_form(generic::F, d, parts, x, method) where {F}
    if _inverts(generic) || !_is_additive(d)
        return generic(d, parts, x, NumericSolver(method.solver))
    end
    windowed = _windowed_sum(d, parts, method)
    windowed === nothing ||
        return generic(windowed, windowed.components, x, windowed.method)
    _is_fourier_faster(d, x) &&
        _should_auto_fourier(d, method, first(_quantity(generic))) &&
        return _auto_fourier(generic, d, parts, x, method)
    return generic(d, parts, x, NumericSolver(method.solver))
end
_inverts(generic) = false
_is_additive(d) = false
_is_additive(d::Difference) = true
_is_additive(d::Convolved) = _mixed_slot(d) === nothing
_windowed_sum(d, parts, method) = nothing
_windowed_sum(::Convolved, parts, method) = _windowed_sum(parts, method)

function _route_logpdf(d, x)
    p = _pdf_route(d, x)
    return _logpdf_point(d, x, p, typeof(p))
end
_route_logpdf(d::Convolved, xs::AbstractVector) = _batched_numeric_logpdf(d, xs)
_route_logpdf(d::Compound, x) =
    map(p -> p > 0 ? log(p) : oftype(p, -Inf), _pdf_route(d, x))

# Each quantity: what it is called in the docs, whether a sum takes a batch of
# points, its function for a closed form, its numeric route, and its Fourier
# route, with the number of derivatives of the `cdf` it takes and whether it is
# a log.
const _QUANTITIES = (
    (
        :cdf, "CDF", true, :cdf_ad_safe, :_cdf_route, :_fourier_cdf,
        (0, false),
    ),
    (
        :logcdf, "log CDF", false, :logcdf_ad_safe, :_route_logcdf,
        :_fourier_logcdf, (0, true),
    ),
    (
        :ccdf, "complementary CDF", false, :ccdf_ad_safe, :_route_ccdf,
        :_fourier_ccdf, (0, false),
    ),
    (
        :logccdf, "log complementary CDF", false, :logccdf_ad_safe,
        :_route_logccdf, :_fourier_logccdf, (0, true),
    ),
    (
        :pdf, "density", true, :pdf_ad_safe, :_pdf_route, :_fourier_pdf,
        (1, false),
    ),
    (
        :logpdf, "log density", true, :logpdf_ad_safe, :_route_logpdf,
        :_fourier_logpdf, (1, true),
    ),
    (
        :quantile, "quantile", false, :quantile, :_numeric_quantile,
        :_fourier_quantile, nothing,
    ),
)
_fourier_quantile(d, n, p) = _numeric_quantile(d, p)

@doc raw"""
The probability that a sum, difference, product, ratio or random sum is at most
`x`, a number or a vector of numbers.

A closed form is used where the laws have one, and otherwise an exact sum over
counts or numerical integration; [`evaluation_path`](@ref) says which.
A sum, and a random sum of counts, shares work between the points of a vector,
so one call is quicker than one for each point.

See also: [`ccdf`](@ref), [`logcdf`](@ref), [`quantile`](@ref)
""" cdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The log of the [`cdf`](@ref) at `x`, a number or a vector of numbers, which
stays finite where the `cdf` underflows.
""" logcdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The probability that a sum, difference, product, ratio or random sum is above
`x`, a number or a vector of numbers.
This is `1 - cdf(d, x)` without the loss of digits.

A law that may never occur counts that as the event `X = Inf`, so
`ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero.
The survival of what does occur is `1 - cdf(d, x) / occurrence_probability(d)`.

See also: [`cdf`](@ref), [`logccdf`](@ref), [`occurrence_probability`](@ref)
""" ccdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The log of the [`ccdf`](@ref) at `x`, a number or a vector of numbers, which
stays finite where the `ccdf` underflows.
""" logccdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The density of a sum, difference, product, ratio or random sum at `x`, a number
or a vector of numbers, or its probability at `x` if it is a count.

It is found in the same way as the [`cdf`](@ref).
A random sum of continuous values has a point mass at zero, where no event
happens, and `pdf(d, 0)` is that mass.

See also: [`logpdf`](@ref)
""" pdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The log of the [`pdf`](@ref), which stays finite where the `pdf` underflows.
""" logpdf(::AbstractConvolvedDistribution, ::Real)

@doc raw"""
The smallest value whose [`cdf`](@ref) reaches `p`, for a sum, difference,
product, ratio or random sum.

It is exact where the laws have a closed form.
Otherwise the `cdf` is inverted with [`cdf_bracket_quantile`](@ref).
It is an integer for a count.
""" quantile(::AbstractConvolvedDistribution, ::Real)

# The laws whose own solver is `FourierSolver`.
const _ByFourier = Union{
    Convolved{<:Tuple, <:FourierSolver},
    Difference{<:Any, <:Any, <:FourierSolver},
}

for (quantity, words, batch, direct, route, fourier, kind) in _QUANTITIES
    generic = Symbol(:convolved_, quantity)
    x, X = quantity === :quantile ? ("probability `x`", Real) : ("`x`", _Points)
    points = batch ?
        "\nFor a sum, set [`has_point_method`](@ref) as well for a vector of " *
        "points to use\nthat method at each point." : ""
    doc = """
        $generic(d, parts, x, method)

    The $words of `d` at $x, by the solver `method`.
    `d` is a sum, difference, product, ratio or random sum, and `parts` is the
    tuple of the laws it combines.

    To add a closed form for laws of your own, add a method for the type of `d`,
    the type of `parts` and an `AnalyticalSolver`, as in
    [Closed forms of your own](@ref own-closed-forms).$points

    See also: [`$quantity`](@ref), [`AnalyticalSolver`](@ref)
    """
    @eval @doc $doc function $generic(
            d::AbstractConvolvedDistribution, ::Tuple, x::$X,
            method::AbstractSolverMethod
        )
        error(
            $(string(generic)), " not implemented for a ", nameof(typeof(d)),
            ", a ", typeof(x), " and a ", nameof(typeof(method))
        )
    end
    kind === nothing ? @eval(_inverts(::typeof($generic)) = true) :
        @eval(_quantity(::typeof($generic)) = $kind)
    answer = quantity === :quantile ?
        :(_replayed(_direct_quantile, d, x, $generic)) :
        :(_answer($generic, d, x))

    for L in (:Convolved, :Difference, :Product, :Ratio, :Compound)
        # The other laws take one point of a batch at a time.
        shares = batch && L in (:Convolved, :Compound)
        XL = shares ? _Points : Real
        @eval begin
            $generic(d::$L, parts::Tuple, x::$XL, method::AnalyticalSolver) =
                _analytic($generic, $direct, d, parts, x, method)
            $generic(d::$L, ::Tuple, x::$XL, ::NumericSolver) = $route(d, x)
        end
        @eval $quantity(d::$L, x::Real) = $answer
        # Two methods, as one for both would be ambiguous with the vector method
        # of a law that shares no work.
        shares &&
            @eval $quantity(d::$L, x::AbstractVector{<:Real}) = $answer
    end

    # A sum has no way to share this one between points, unless its laws have a
    # method for a vector.
    batch || quantity === :quantile || @eval begin
        $generic(
            d::Convolved, parts::Tuple, xs::AbstractVector{<:Real},
            method::AnalyticalSolver
        ) = _at_each(_by_point_form, d, xs, $generic, parts, method)
        $generic(
            d::Convolved, ::Tuple, xs::AbstractVector{<:Real}, ::NumericSolver
        ) = _at_each($route, d, xs)
        $quantity(d::Convolved, xs::AbstractVector{<:Real}) =
            _answer($generic, d, xs)
    end

    # The points of a vector share one set of Fourier coefficients.
    @eval $generic(
        d::Union{Convolved, Difference}, ::Tuple, x::$X, method::FourierSolver
    ) = $fourier(d, method.n, x)
    X === Real ||
        @eval $quantity(d::_ByFourier, x::AbstractVector{<:Real}) = $answer
end

# ---------------------------------------------------------------------------
# Closed-form resolution
# ---------------------------------------------------------------------------
#
# `evaluation_path`, `has_closed_form` and `is_exact` ask these functions which
# quantities of a sum have a closed form. Building and evaluating a law never
# do: they rely on plain dispatch.

# Whether `generic` has a method for these `components` that is more specific
# than the one for any tuple, such as the closed form of a `Gamma` and a
# `Uniform`.
#
# The answer depends only on the types, so it is kept for each combination of
# them. It is found again once the world age has moved on, which picks up a
# method defined since. The lock is for threads that ask at the same time.
const _MORE_SPECIFIC_PAIR_CACHE = Dict{
    Tuple{DataType, DataType, DataType}, Tuple{UInt, Bool},
}()
const _MORE_SPECIFIC_PAIR_LOCK = ReentrantLock()

function _more_specific_pair_method(
        generic::F, components::Tuple,
        method::AnalyticalSolver
    ) where {F}
    key = (F, typeof(components), typeof(method))
    world = Base.get_world_counter()
    return lock(_MORE_SPECIFIC_PAIR_LOCK) do
        cached = get(_MORE_SPECIFIC_PAIR_CACHE, key, nothing)
        cached !== nothing && cached[1] == world && return cached[2]
        fallback = which(
            generic, Tuple{Convolved, Tuple, Real, AnalyticalSolver}
        )
        resolved = which(
            generic,
            Tuple{Convolved, typeof(components), Real, typeof(method)}
        )
        answer = resolved !== fallback
        _MORE_SPECIFIC_PAIR_CACHE[key] = (world, answer)
        return answer
    end
end

const _CONVOLVED_QUANTITY_KEYS = (
    :pdf, :logpdf, :cdf, :logcdf, :ccdf,
    :logccdf,
)
const _CONVOLVED_QUANTITY_GENERICS = (
    convolved_pdf, convolved_logpdf,
    convolved_cdf, convolved_logcdf, convolved_ccdf, convolved_logccdf,
)

# Whether each quantity of a sum of `components` has a closed form. All do when
# the components collapse to one distribution, and otherwise those with a method
# for these components.
function _resolve_closed_form(::Tuple, ::AbstractSolverMethod)
    return NamedTuple{_CONVOLVED_QUANTITY_KEYS}(ntuple(_ -> false, 6))
end

function _resolve_closed_form(components::Tuple, method::AnalyticalSolver)
    collapses = _fully_collapse(components) !== nothing
    cdf_ok = _uniform_window_cdf_supported(components)
    flags = map(_CONVOLVED_QUANTITY_KEYS, _CONVOLVED_QUANTITY_GENERICS) do k, g
        is_cdf_q = k === :cdf || k === :logcdf || k === :ccdf || k === :logccdf
        collapses || is_cdf_q && _has_partial_mean(components) ||
            (
            (is_cdf_q ? cdf_ok : true) &&
                _more_specific_pair_method(g, components, method)
        )
    end
    return NamedTuple{_CONVOLVED_QUANTITY_KEYS}(flags)
end

# The other laws use the general method in `interface.jl`.
function _is_analytic(d::Convolved, f::F) where {F}
    i = findfirst(==(nameof(f)), _CONVOLVED_QUANTITY_KEYS)
    i === nothing && return _maybe_analytic(d) !== nothing
    return _resolve_closed_form(d.components, d.method)[i]
end
