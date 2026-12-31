# Adding a new combination

A combined distribution is a type built from two or more base distributions joined by an algebraic operation. The package ships five members. [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) is the sum `X + Y + ...`. [`Difference`](/lib/public#ConvolvedDistributions.Difference) is `Z = X - Y`. [`Product`](/lib/public#ConvolvedDistributions.Product) is `Z = X * Y`, the Mellin convolution. [`Ratio`](/lib/public#ConvolvedDistributions.Ratio) is `Z = X / Y`, the Mellin-quotient form. [`Compound`](/lib/public#ConvolvedDistributions.Compound) is `Z = X_1 + ... + X_N`, the random-length sum, evaluated by exact recursion rather than quadrature. The family is designed to grow, and a min or max order statistic is the natural next member. This page documents the contract a new member implements and the conventions the built-in members follow, using them as worked examples.

## The family supertype

`AbstractConvolvedDistribution{F, S}` in [`src/interface.jl`](https://github.com/EpiAware/ConvolvedDistributions.jl/blob/main/src/interface.jl) is the supertype of the multi-base algebraic combinations. It is parametric on variate form and value support for symmetry with the wider EpiAware family model (`Distribution{F, S}`), so a univariate member subtypes

```julia
AbstractConvolvedDistribution{Distributions.Univariate, S}
```

and remains a `UnivariateDistribution`, keeping all existing `Distributions.jl` dispatch. `S` is DERIVED from the member's own components, not hardcoded (`ConvolvedDistributions._components_support`, `src/interface.jl`): `Discrete` when every component is an integer-lattice discrete distribution (discrete with `eltype <: Integer`), `Continuous` otherwise. A member typed `Discrete` MUST provide an exact route for its density and CDF. The shared `is_exact` predicate reports it as exact automatically, keyed off the type parameter alone. A missing route therefore makes that report a lie (see the checklist). `Convolved`'s worked example (`_components_support(components)` in its inner constructor) is the pattern to copy, as the sketch below does.

## The contract

The documented interface contract on the abstract type requires of a concrete subtype:
- `params(d)` returning a tuple (the built-ins return the tuple of component parameter tuples);

- `logpdf(d, x)` finite at in-support points;

- `Base.show(io, d)` producing a non-empty display.

`ConvolvedDistributions.TestUtils.test_convolved_interface` verifies exactly this, and `test_abstract_membership` checks the hierarchy itself.

## Conventions the built-ins follow

Beyond the minimal contract, `Convolved`, `Difference`, `Product`, `Ratio`, and `Compound` share conventions a new member should copy so the family behaves uniformly.

**A solver-method field.** Each type carries a `method::AbstractSolverMethod` field, defaulting to `AnalyticalSolver()`. The CDF and PDF check for a closed form first and fall back to numeric quadrature; a `NumericSolver` forces the quadrature path, which is how the numeric machinery is validated against the analytic results. Select the analytic pairs by dispatch (as `convolve_pair` does), never by `try`/`catch` — Mooncake reverse cannot differentiate through `try`/`catch`.

**AD-safe quadrature.** A sum, difference, product or ratio of two components is one integral, `_pair_integral` in `src/quadrature.jl`. A new operation adds the map between the two components' values, as `_Sum` and `_Gap` do. Panels are placed from the quantiles of both components, and run on a log scale next to a support end where a density is not smooth. The mesh is found on values stripped of AD wrappers, so it is a constant on every backend.

**Clamped probability outputs.** `cdf` values are clamped to `[0, 1]`, `pdf` values to non-negative, and `logpdf` returns `-Inf` outside the support and for non-positive densities, so quadrature noise never produces an invalid probability.

**Exact moments where they exist.** The functions `mean`, `var`, and `std` use the exact algebra of the operation, not quadrature. That means sums of component moments for `Convolved`, differences and sums for `Difference`, and the laws of total expectation and total variance for `Compound`. A component without an analytic moment errors from its own `mean`/`var`; there is no numeric fallback.

**Support, sampling, and element type.** The functions `minimum` and `maximum` combine the component supports under the operation. The function `insupport` derives from them, and it checks `ConvolvedDistributions._on_lattice(d, x)` first, so an off-lattice point on a discrete-typed member is out of support. The function `rand` applies the operation to component draws. The function `Base.eltype` promotes the component element types, and without it `rand(rng, d, n)` falls back to `Vector{Any}`.

**Batched evaluation where it pays.** `Convolved` provides vector-argument `cdf`/`pdf`/`logpdf` methods that find the components' quantiles once for the batch. Optional, but worth copying for any member whose numeric path dominates.

**Quantiles stay in core.** There is no closed-form inverse CDF for a generic combination, so `quantile` inverts the `cdf` with `cdf_bracket_quantile`, in `src/quantile.jl`. A new member gets this once its `cdf` is correct. A `Discrete`-typed member's quantile is an integer.

## A worked sketch

A sketch of a `Largest` member, the maximum of independent components, where independence gives the closed form $F_Z(z) = \prod_i F_i(z)$:

```julia
struct Largest{C <: Tuple, S <: Distributions.ValueSupport} <:
       AbstractConvolvedDistribution{Distributions.Univariate, S}
    "Tuple of independent component distributions."
    components::C

    function Largest(components::C) where {C <: Tuple}
        length(components) >= 2 ||
            throw(ArgumentError("Largest needs at least two components"))
        all(c -> c isa UnivariateDistribution, components) ||
            throw(ArgumentError(
                "All components must be UnivariateDistributions"))
        S = ConvolvedDistributions._components_support(components)
        new{C, S}(components)
    end
end

# The user-facing constructor verb.
largest(components::UnivariateDistribution...) = Largest(components)

# --- the contract -----------------------------------------------------------

params(d::Largest) = map(params, d.components)

function logpdf(d::Largest, x::Real)
    insupport(d, x) || return oftype(float(x), -Inf)
    p = pdf(d, x)
    return p <= 0 ? oftype(float(x), -Inf) : log(p)
end

function Base.show(io::IO, d::Largest)
    print(io, "Largest(", join(string.(d.components), ", "), ")")
end

# --- the family conventions -------------------------------------------------

minimum(d::Largest) = maximum(map(minimum, d.components))
maximum(d::Largest) = maximum(map(maximum, d.components))
function insupport(d::Largest, x::Real)
    return ConvolvedDistributions._on_lattice(d, x) && minimum(d) <= x <= maximum(d)
end

Base.rand(rng::AbstractRNG, d::Largest) =
    maximum(map(c -> rand(rng, c), d.components))

function Base.eltype(::Type{<:Largest{C}}) where {C <: Tuple}
    return mapreduce(eltype, promote_type, fieldtypes(C))
end

# Independence: F_Z(z) = prod_i F_i(z), clamped against numeric noise.
function cdf(d::Largest, x::Real)
    result = prod(c -> cdf_ad_safe(c, x), d.components)
    return clamp(result, zero(result), one(result))
end

# Product rule: f_Z(z) = sum_i f_i(z) * prod_{j != i} F_j(z).
function pdf(d::Largest, x::Real)
    result = sum(eachindex(d.components)) do i
        fi = pdf(d.components[i], x)
        rest = prod(j -> j == i ? one(fi) : cdf_ad_safe(d.components[j], x),
            eachindex(d.components))
        fi * rest
    end
    return max(result, zero(result))
end
```

This sketch is illustrative rather than complete: no solver field, no batched methods, no exact discrete route, no lattice `quantile`. A real member needs one more piece. `is_exact` would report a discrete-typed `Largest` built this way as exact when it is not, which is the trap the checklist below warns about. A real member therefore ships the lattice fold alongside deriving `S`.

Route CDF evaluations through `cdf_ad_safe` (from [EpiAwareADTools.jl](https://github.com/EpiAware/EpiAwareADTools.jl), the shared home of the AD-safe hook family) rather than bare `cdf` so `Gamma` components differentiate on every backend. A wrapper package with its own component types extends the EpiAwareADTools hooks (`cdf_ad_safe`, `logcdf_ad_safe`, `ccdf_ad_safe`, `logccdf_ad_safe`, `pdf_ad_safe`) by depending on EpiAwareADTools directly. A member whose operation has no closed form at all (as for a general convolution) instead builds its `cdf`/`pdf` on `gl_integrate`, following `Convolved`'s numeric path.

## Verifying the new member

Verify the contract with the shipped `TestUtils` verifiers, the same entry points `test/package/interface.jl` uses for the built-ins:

```julia
using ConvolvedDistributions.TestUtils: test_convolved_interface,
                                        test_abstract_membership,
                                        test_discrete_pmf

test_convolved_interface(largest(Gamma(2.0, 1.0), LogNormal(0.5, 0.4));
    x = 3.0)
test_abstract_membership()

# A Discrete-typed member with a lattice fold also gets `test_discrete_pmf`
# (not the `Largest` sketch above, which has no exact discrete route):
test_discrete_pmf(convolved(Poisson(2.0), Poisson(3.0));
    support = 0:30)
```

The function `test_convolved_interface(d; x)` checks the subtyping, `params`, a finite `logpdf` at the in-support point `x`, and a non-empty `show`. The function `test_abstract_membership` asserts the built-in members sit in the right place in the hierarchy. When adding a member to this package, add your type to its tuple in `src/TestUtils.jl` so the meta-test covers it. The function `test_discrete_pmf(d; support)` is the verifier for any `Discrete`-typed family member. It asserts `value_support(typeof(d)) === Discrete` and non-negative masses summing to `≈ 1` over `support`. It asserts that `cdf` matches the running mass sum, that an off-lattice point carries no mass, and `is_exact(d)`. The last assertion catches a `Discrete`-typed member that forgot to ship an exact route (see the checklist item above). A downstream package defining its own member calls `test_convolved_interface` on its instances directly, and also `test_discrete_pmf` when the member is discrete.

## Verifying a duck-typed component

A component is not required to subtype `Distributions.UnivariateDistribution`. A _duck-typed_ leaf implements the univariate interface that `convolved` calls on it, without any distribution supertype. That interface covers the densities, the CDF quantities, the moments, sampling and element type. A downstream author can then use their own `Uniform`-ish type as a component of `convolved`, `difference`, `product`, or `ratio` without filing it in the package's type system. A duck-typed component has no registered closed form, so it always evaluates through numeric quadrature rather than an analytic fast path. To give a law of your own a closed form beside another, add a method of [`ConvolvedDistributions.convolved_cdf`](/lib/public#ConvolvedDistributions.convolved_cdf), or of its siblings, for the two and one point. Set [`ConvolvedDistributions.has_point_method`](/lib/public#ConvolvedDistributions.has_point_method) for a vector of points to use it at each point. It may sit in any position, including the integration slot ("last"), where the CDF quantities route through it.

Construction checks **no method list** beyond a density. A value with neither `pdf` nor `logpdf` (a `String`, a `Tuple`, a bare struct) is not a law, and construction throws an `ArgumentError` naming the missing method. Which methods a component needs depends on where it sits and which quantity is asked for. A fixed list would be too strict, because it rejects a type that dispatches through a supertype or gains the method later, and too incomplete. A missing method instead fails on the call itself, naming what to define. It is then only discovered mid-fold, in a `MethodError` the user has to interpret. The function `TestUtils.test_component_interface(c; x)` is the opt-in verifier that checks a leaf against those requirements before any fold runs. It splits core density and support methods, plus `integration_slot = true` CDF methods when last, from optional quantity-specific methods. The optional methods warn by default and fail under `strict = true`. See `?TestUtils.test_component_interface` for the full per-tier method list.

For a discrete leaf on an integer lattice, defining `Base.eltype` as an `Integer` type, or a method of [`support_kind`](/lib/public#ConvolvedDistributions.support_kind), is essential. Without either, `convolved` takes it as continuous and quietly routes it to quadrature instead of the exact discrete fold. A duck-typed discrete leaf can only be combined with other integer-lattice leaves. Beside a continuous leaf it would be integrated as a density, so the constructor throws an `ArgumentError` instead of returning a wrong number.

One check the verifier does NOT make is the atom at zero of a discrete denominator. A discrete leaf used as a [`ratio`](/lib/public#ConvolvedDistributions.ratio) _denominator_ must also define `Distributions.insupport` for the construction-time atom-at-zero check to apply. Without it the leaf is admitted and the check is skipped. This is deliberate, since `Distributions` defines `insupport` only for `UnivariateDistribution` subtypes and a raw `MethodError` at construction would be worse.

```julia
using Distributions
using ConvolvedDistributions.TestUtils: test_component_interface

# A Uniform on [a, b], implementing the univariate interface without
# subtyping `UnivariateDistribution`.
struct DuckUniform
    a::Float64
    b::Float64
end

Distributions.logpdf(d::DuckUniform, x::Real) =
    d.a <= x <= d.b ? -log(d.b - d.a) : -Inf
Distributions.pdf(d::DuckUniform, x::Real) =
    d.a <= x <= d.b ? 1 / (d.b - d.a) : 0.0
Distributions.cdf(d::DuckUniform, x::Real) =
    clamp((x - d.a) / (d.b - d.a), 0.0, 1.0)
Distributions.ccdf(d::DuckUniform, x::Real) = 1 - cdf(d, x)
Distributions.logcdf(d::DuckUniform, x::Real) = log(cdf(d, x))
Distributions.logccdf(d::DuckUniform, x::Real) = log(ccdf(d, x))
Distributions.quantile(d::DuckUniform, p::Real) = d.a + p * (d.b - d.a)
Distributions.params(d::DuckUniform) = (d.a, d.b)
Distributions.minimum(d::DuckUniform) = d.a
Distributions.maximum(d::DuckUniform) = d.b
Distributions.mean(d::DuckUniform) = (d.a + d.b) / 2
Distributions.var(d::DuckUniform) = (d.b - d.a)^2 / 12
Base.rand(rng::AbstractRNG, d::DuckUniform) = d.a + rand(rng) * (d.b - d.a)
Base.eltype(::Type{DuckUniform}) = Float64

duck = DuckUniform(0.0, 1.0)

# A complete leaf passes even in strict mode; `integration_slot = true`
# is right here because the leaf may be folded last (quadrature's
# integration variable), which also demands the CDF quantities.
test_component_interface(duck; x = 0.5, integration_slot = true,
    strict = true)
```

The family-member verifier `test_convolved_interface`, described in Verifying the new member above, checks a _family member_, which is something subtyping `AbstractConvolvedDistribution`. The function `test_component_interface` checks a _component_, the leaf such a member folds over. The first verifies the member you build. The second verifies each leaf you pass it, before the first density computation ever runs.

## Shared vocabulary

This package owns seven small generic functions that wrapper packages extend rather than redefine, so every package in the ecosystem shares one meaning for them. They are public, not exported: call or extend them as `ConvolvedDistributions.get_dist` and so on.
- `get_dist(d)` returns the distribution `d` immediately wraps, or `d` itself (`===`) when nothing is wrapped. A wrapper over several distributions returns a vector of them.

- `get_dist_recursive(d)` is the fixed point of `get_dist`: it unwraps one layer at a time, applying itself to each element when a layer unwraps to a vector. Define `get_dist` for your wrapper only; `get_dist_recursive` follows.

- `occurrence_probability(d)` is the probability that the event `d` describes ever occurs, in $[0, 1]$ and equal to the limit of `cdf(d, x)` as `x` grows. The fallback is `1.0` for a proper distribution. Define a method for a type whose total mass can fall below one, for example a defective or censored distribution. A defective law's `cdf` is its proper `cdf` scaled by that probability `p`, so `cdf(d, Inf) == p`; the window and quadrature code relies on this. Its `ccdf` is `1 - cdf`, so `ccdf(d, Inf) == 1 - p`; the survival conditional on occurrence is `1 - cdf(d, x) / p`. Its `quantile` follows the same convention: it inverts the defective `cdf`, so it is defined for levels up to `p` and a level above `p` is an error. The window code therefore asks a defective component for the level `u * p`, the quantile of the law conditional on occurrence at `u`.

- `observed_distribution(d)` is the distribution of the quantity observed of `d`, which is `d` itself unless the type says otherwise. Add a method for a type that holds several delays and is observed as their total.

- `has_weight(d)` is whether `logpdf(d, x)` carries a weight that the other methods of `d` leave out. The fallback asks what `d` wraps, so only the weighted type itself needs a method. A combination refuses a part with a weight.

- `density_breaks(d)` is the points inside the support where the density of `d` jumps or has a corner, and is empty unless the type says otherwise. Define a method for a delay that starts, stops or changes its hazard at given times. Without one, a sum with such a delay is less accurate, with no error.

- `density_scale(d)` is the width over which the density of `d` changes, and is `0.0` unless it is known. ComposedDistributions scores grouped records faster when every delay has one. Define a method for a type that holds another law, which passes on the one of that law, and for a smooth law of your own.

- `mixture_parts(d)` is the `(weight, law)` pairs whose weighted sum is `d`, and is `d` itself with a weight of one unless it is a mixture. Define a method for a type that holds another law, so that a mixture inside it is seen, and apply the type to each part with `map_parts`; [`ConvolvedDistributions.mixture_parts`](/lib/public#ConvolvedDistributions.mixture_parts) has an example. Without one, a part much narrower than the rest can be missed, with no error.

- `native_law(d)` is the law to compute with, and is `d` itself unless the type says otherwise. Define a method for a type that holds a known family by other parameters, and densities, probabilities and quantiles then use the closed forms of that family.

- `has_native_law(d)` is whether to ask for it, and is `nothing` for a type with no other form. Define it together with `native_law`, and return `false` for parameters that are not valid. A type that holds another law asks that law for both.

The built-in members follow these rules. The function `get_dist` of a `Convolved`, `Difference`, `Product`, `Ratio` or `Compound` is the vector of its components. The function `occurrence_probability` of a combination is the product of its parts, because independent events combine only when every part occurs. For a `Compound` it is the probability generating function of its count evaluated at the summand's occurrence probability, so a count of zero occurs. A new family member that holds other distributions should add a `get_dist` method and, when its parts can be defective, an `occurrence_probability` method.

```julia
import ConvolvedDistributions

struct Shifted{D}
    inner::D
    shift::Float64
end
ConvolvedDistributions.get_dist(d::Shifted) = d.inner
ConvolvedDistributions.occurrence_probability(d::Shifted) =
    ConvolvedDistributions.occurrence_probability(d.inner)
```

## Checklist
- [ ] Struct subtyping `AbstractConvolvedDistribution{Univariate, S}` with `S` DERIVED via `_components_support(...)` in the inner constructor (not hardcoded `Continuous`), and a validated inner constructor (throw an `ArgumentError` naming the restriction for out-of-scope components, as `Product` does for sign-crossing supports)

- [ ] If the member can be typed `Discrete` (every component an integer-lattice discrete distribution), it MUST provide an exact route, a lattice-style fold mirroring `src/lattice.jl`. The function `is_exact` reports it as exact automatically, keyed off the type parameter alone, so a missing route makes that report a lie.

- [ ] Lowercase constructor verb as the user-facing entry point; check the verb and type names against `names(Base)` and `names(Distributions)` first (`Product` is public-not-exported because Distributions exports a deprecated `Product`)

- [ ] The contract: `params`, finite in-support `logpdf`, `Base.show`

- [ ] Support (`minimum`/`maximum`/`insupport` gating on `_on_lattice`), `rand`, `sampler`, `Base.eltype`

- [ ] Analytic fast path by dispatch plus an AD-safe numeric fallback (and, if `Discrete`-typed, the exact discrete fold), with clamped `cdf`/`pdf`

- [ ] The full log family (`logcdf`, `ccdf`, `logccdf`), with the survival computed directly rather than as `1 - cdf`

- [ ] Include the new file after `src/Convolved.jl`, which owns the shared window helpers (`_window_quantile`, `_CONVOLVED_TAIL`, `_min2`/`_max2`)

- [ ] Exact analytic moments where the operation admits them

- [ ] A correct `cdf`, which `quantile` inverts

- [ ] Docstrings in the house style (`@doc` blocks, `# Examples`, `# See also`)

- [ ] Export the verb; mark the type `public` in `src/public.jl`

- [ ] Tests under `test/distributions/`, `test_convolved_interface` coverage in `test/package/interface.jl` (plus `test_discrete_pmf` coverage there if the member can be `Discrete`-typed), membership in `src/TestUtils.jl`, and ADFixtures gradient scenarios (numeric path w.r.t. each component, moments)

- [ ] Update the member lists in the prose surfaces: this page, the abstract-type docstring, the module docstring, the getting-started walkthrough and FAQ, the README why-bullets, and the release notes

- [ ] Benchmark rows under `benchmark/src/` wired into `benchmark/benchmarks.jl` and the suite tree in `docs/benchmarks.md`
