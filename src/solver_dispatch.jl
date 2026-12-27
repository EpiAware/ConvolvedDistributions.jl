# Solver-method dispatch for `Convolved`, generalised to any number
# of components: the components travel together as a
# TUPLE, e.g. `convolved_cdf(d, components, x, method)`, so a pair
# closed form is just a method on a two-element tuple TYPE
# (`Tuple{Gamma, Uniform}`, plus its mirrored order) and nothing in the
# public surface is restricted to exactly two components. The
# `AnalyticalSolver` generic itself implements pairwise analytic
# collapse for any `n`: it looks for one component pair `convolve_pair`
# resolves analytically, collapses it into a reduced `Convolved`, and
# recurses (`_collapse_analytic_pair`/`_analytic` below);
# when no pair collapses, it falls through to the `NumericSolver` arm,
# which routes to the exact discrete lattice fold or Gauss-Legendre
# quadrature via `_convolved_cdf_route`/`_convolved_pdf_route`
# (Convolved.jl). A registered pair-specific closed form (e.g. the
# Gamma+Uniform uniform-window forms in `src/uniform_window.jl`) is
# simply a more specific method on that pair's tuple type, so ordinary
# multiple dispatch prefers it over the generic `Tuple` fallback -- no
# route lookup needed for evaluation itself.
#
# `cdf`/`pdf`/`logpdf` repeat the skeleton for `x::AbstractVector{<:Real}`
#, so a batched call also collapses/dispatches per component
# tuple rather than falling back to per-point scalar solves.

@doc "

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
"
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

@doc "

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
"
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

@doc "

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
"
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
# pairwise collapse, or `nothing` when the fold gets stuck. Used both for
# `_maybe_analytic(d::Convolved)` (TestUtils' generic "is `d` fully
# analytic" check) and, at construction time only, to help resolve
# `evaluation_path` (see `_resolve_closed_form` below).
function _fully_collapse(components::Tuple)
    remaining = components
    while length(remaining) > 1
        reduced = _collapse_analytic_pair(remaining)
        reduced === nothing && return nothing
        remaining = reduced
    end
    return remaining[1]
end

@doc "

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
"
difference_pair(x, y) = nothing

function difference_pair(x::Normal, y::Normal)
    return Normal(
        mean(x) - mean(y), sqrt(var(x) + var(y)); check_args = false
    )
end

@doc "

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
"
product_pair(x, y) = nothing

function product_pair(x::LogNormal, y::LogNormal)
    μx, σx = params(x)
    μy, σy = params(y)
    return LogNormal(μx + μy, sqrt(σx^2 + σy^2); check_args = false)
end

@doc "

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
"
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

@doc "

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
``\\mathrm{pgf}_Z(s) = \\mathrm{pgf}_N(\\mathrm{pgf}_X(s))``: a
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
"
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
# One function for each quantity of each law
# ---------------------------------------------------------------------------

# One point or a batch.
const _Points = Union{Real, AbstractVector{<:Real}}

# The closed form of a pair, or `nothing`.
_closed_pair(::Difference, parts) = difference_pair(parts...)
_closed_pair(::Product, parts) = product_pair(parts...)
_closed_pair(::Ratio, parts) = ratio_pair(parts...)
_closed_pair(::Compound, parts) = compound_pair(parts...)

# `direct` of the closed form `law` of `d`.
_closed(direct::F, d, law, x::Real) where {F} = _evaluate(direct, d, law, x)
_closed(direct::F, d, law, xs) where {F} =
    map(x -> _evaluate(direct, d, law, x), xs)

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

for (L, stem, value) in (
            (:Convolved, :convolved, "the sum of `parts`"),
            (:Difference, :difference, "`parts[1] - parts[2]`"),
            (:Product, :product, "`parts[1] * parts[2]`"),
            (:Ratio, :ratio, "`parts[1] / parts[2]`"),
            (
                :Compound, :compound,
                "the sum of `parts[1]` independent draws of `parts[2]`",
            ),
        ),
        (quantity, words, batch, direct, route, fourier, kind) in _QUANTITIES

    generic = Symbol(stem, :_, quantity)
    X = batch && L in (:Convolved, :Compound) ? _Points : Real
    x = quantity === :quantile ? "probability `x`" : "`x`"
    points = batch && L === :Convolved ?
        "\nSet [`has_point_method`](@ref) as well for a vector of points to " *
        "use that\nmethod at each point." : ""
    doc = """
        $generic(d, parts, x, method)

    The $words of $value at $x, by the solver `method`.
    `d` is the law that `parts` came from.
    A package adds a closed form for its own laws with a method for a more
    specific tuple of `parts` and an `AnalyticalSolver`.$points

    See also: [`$L`](@ref)
    """
    @eval begin
        @doc $doc function $generic(
                ::AbstractConvolvedDistribution, ::Tuple, x::$X,
                method::AbstractSolverMethod
            )
            name = $(string(generic))
            error("$name not implemented for method type $(typeof(method))")
        end
        $generic(d::$L, parts::Tuple, x::$X, method::AnalyticalSolver) =
            _analytic($generic, $direct, d, parts, x, method)
        $generic(d::$L, ::Tuple, x::$X, ::NumericSolver) = $route(d, x)
    end
    kind === nothing ? @eval(_inverts(::typeof($generic)) = true) :
        @eval(_quantity(::typeof($generic)) = $kind)
    L in (:Convolved, :Difference) && @eval $generic(
        d::$L, ::Tuple, x::$X, method::FourierSolver
    ) = $fourier(d, method.n, x)
end

# ---------------------------------------------------------------------------
# Closed-form resolution
# ---------------------------------------------------------------------------
#
# `evaluation_path`/`has_closed_form`/`is_exact` must answer without a
# method-table probe on every `pdf`/`cdf` call -- the actual evaluation
# above never runs one; it is plain dispatch, falling back to the
# `NumericSolver` arm exactly like CensoredDistributions'
# `primarycensored_cdf`. A `which()` comparison against the generic
# `Tuple` fallback IS still how the family-specific pair closed forms
# (uncollapsible via `convolve_pair`, e.g. the Gamma+Uniform
# uniform-window forms) get detected for `evaluation_path`'s per-quantity
# report. It runs only when `evaluation_path`/`has_closed_form`/`is_exact`
# is asked, from `_is_analytic` below, and its answer is cached per type
# combination (`_MORE_SPECIFIC_PAIR_CACHE`). Construction and evaluation never
# run it: building a `Convolved` inside a differentiated function (every
# gradient evaluation of a model) costs a field copy, not six lock-and-`Dict`
# lookups.

# Whether `generic`'s `AnalyticalSolver` method for `components` resolves
# to something more specific than the untyped-`Tuple` fallback -- i.e. a
# registered pair-specific closed form rather than the collapse-or-numeric
# fallback itself. Called only from `_resolve_closed_form`, at
# construction.
#
# Type-keyed cache, not a per-call `which()` probe: the answer is
# entirely a function of `typeof(generic)`/`typeof(components)`/
# `typeof(method)`, so it is computed once per distinct type combination
# and reused after that. A `Convolved` rebuilt on every gradient
# evaluation inside a Turing model then only ever does a `Dict` lookup
# and a cheap `Base.get_world_counter()` read, not a `which()` call --
# `which()` is what was landing in the AD tape as a `foreigncall`
# Mooncake forward mode has no `frule!!` for; `get_world_counter()`
# traces through it cleanly. The lock guards concurrent first-touch
# writes from a multi-threaded sampler (e.g. parallel NUTS chains); a
# `Dict` read/write race, unlike a stale answer, would corrupt the cache
# outright.
#
# Each entry is stamped with the world it was resolved in and
# recomputed once the world has moved on, so a pair-specific method
# defined after a type combination was first cached (e.g. a downstream
# package loaded mid-session, or a new method added interactively) is
# picked up on the next construction rather than staying invisible for
# the rest of the process.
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

# Per-quantity closed-form answer for `components` under `method`,
# resolved once at construction (see the section banner above).
# `NumericSolver` always answers `false` for every quantity -- that
# method explicitly requests the numeric path. Under `AnalyticalSolver`,
# a quantity is analytic when the whole tuple collapses to one
# distribution via pairwise `convolve_pair` (every quantity is then
# analytic, since a genuine `Distributions.jl` object answers all of
# them) OR a pair-specific method is registered for that particular
# quantity (checked per quantity: a pair may register a closed form for
# some quantities and not others).
function _resolve_closed_form(::Tuple, ::AbstractSolverMethod)
    return NamedTuple{_CONVOLVED_QUANTITY_KEYS}(ntuple(_ -> false, 6))
end

function _resolve_closed_form(components::Tuple, method::AnalyticalSolver)
    collapses = _fully_collapse(components) !== nothing
    cdf_ok = _uniform_window_cdf_supported(components)
    flags = map(_CONVOLVED_QUANTITY_KEYS, _CONVOLVED_QUANTITY_GENERICS) do k, g
        is_cdf_q = k === :cdf || k === :logcdf || k === :ccdf || k === :logccdf
        collapses ||
            (
            (is_cdf_q ? cdf_ok : true) &&
                _more_specific_pair_method(g, components, method)
        )
    end
    return NamedTuple{_CONVOLVED_QUANTITY_KEYS}(flags)
end

# `Convolved`'s `evaluation_path` route check: the answer
# `_resolve_closed_form` gives for the component and method types, looked
# up when asked and never on a `pdf`/`cdf` call. Three-or-more components,
# `Difference`, `Product`, and `Ratio` answer via
# `interface.jl`'s generic `_maybe_analytic`-based fallback instead,
# unaffected by this override.
function _is_analytic(d::Convolved, f::F) where {F}
    i = findfirst(==(nameof(f)), _CONVOLVED_QUANTITY_KEYS)
    i === nothing && return _maybe_analytic(d) !== nothing
    return _resolve_closed_form(d.components, d.method)[i]
end
