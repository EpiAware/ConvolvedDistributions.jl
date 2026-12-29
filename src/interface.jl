# ============================================================================
# Abstract type hierarchy: the multi-base algebraic-combination family
# ============================================================================
#
# Mirrors the CensoredDistributions.jl family model: related concrete types
# share one supertype, and the documented interface contract plus any shared
# behaviour hang off the abstract. This package has a single family — the
# algebraic combinations `Convolved`, `Difference`, `Product`, `Ratio`, and
# `Compound` — so one abstract type carries the contract that a future
# member (e.g. a min/max order statistic) implements and
# `TestUtils.test_convolved_interface` verifies.

@doc "

Supertype of the distributions of `X op Y` for independent components —
the generalised convolutions. [`Convolved`](@ref) is the classical sum,
[`Difference`](@ref) the reflected form (`Z = X - Y`), [`Product`](@ref)
the Mellin form (`Z = X * Y`), [`Ratio`](@ref) the Mellin-quotient form
(`Z = X / Y`), and [`Compound`](@ref) the random-length sum
(`Z = X_1 + ... + X_N`); further operations (order statistics) fit the
same family.

Parametric on variate form and value support (`Distribution{F, S}`), so
the univariate members stay `UnivariateDistribution`s and existing
dispatch is unchanged. `S` is DERIVED from a member's own components via
`ConvolvedDistributions._components_support`: `Discrete` when every
component is an integer-lattice discrete distribution (discrete with
`eltype <: Integer`), `Continuous` otherwise — never hardcoded. A member
typed `Discrete` MUST provide an exact route for its density and CDF,
because [`is_exact`](@ref) reports exactness from the `S` type parameter
alone; a `Discrete`-typed member with no exact route makes that report a
lie.

Required of a concrete subtype:

- `params(d)`;
- `logpdf(d, x)` finite on its support;
- `Base.show(io, d)`.

Verify a subtype with
`ConvolvedDistributions.TestUtils.test_convolved_interface`, and family
membership with `ConvolvedDistributions.TestUtils.test_abstract_membership`.

# See also
- [`Convolved`](@ref), [`Difference`](@ref), [`Product`](@ref),
  [`Ratio`](@ref), [`Compound`](@ref): the concrete members.
- `ConvolvedDistributions.TestUtils`: the interface verifiers for a new
  subtype.
"
abstract type AbstractConvolvedDistribution{
    F <: Distributions.VariateForm,
    S <: Distributions.ValueSupport,
} <: Distributions.Distribution{F, S} end

# ---------------------------------------------------------------------------
# Derived value support
# ---------------------------------------------------------------------------
#
# A member's `S` type parameter is DERIVED from its components rather than
# hardcoded: `Discrete` only when every component is discrete AND
# integer-supported (`support_kind`), `Continuous` otherwise. A
# discrete component on a non-integer grid (e.g. a `DiscreteNonParametric`
# on halves) reports `Continuous`: the exact discrete routes below scan the
# integer lattice, and typing a combination `Discrete` with no route that
# can actually evaluate it is the failure mode to avoid (a discrete⊛discrete
# combination mistyped `Continuous` would be silently zeroed under
# quadrature; the inverse mistyping is no better). Extending the exact route
# to a non-integer grid would lift the restriction. Dispatch (not a runtime
# `if`) computes this so it folds to a compile-time constant inside each
# inner constructor, which keeps `@code_warntype` and JET clean.

@doc raw"""

    support_kind(::Type{D})

`Discrete` where a law of type `D` takes only whole numbers, and `Continuous`
otherwise.

A combination of laws on the whole numbers, such as [`convolved`](@ref) of two
of them, is a sum over those numbers and not an integral.
It differs from `Distributions.value_support`, which is `Discrete` for point
masses at any values.

By default a `Distribution` takes only whole numbers if it is discrete and its
`eltype` is an `Integer` type, and any other type of law if its `eltype` is one.
Add a method for a law of your own that takes only whole numbers but draws them
as floats.

# Arguments
- `D`: The type of the law.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: support_kind

# A delay in whole days, drawn as a `Float64`.
struct WholeDays <: DiscreteUnivariateDistribution
    mean::Float64
end
Base.eltype(::Type{WholeDays}) = Float64
Distributions.minimum(::WholeDays) = 0
Distributions.maximum(::WholeDays) = Inf
Distributions.pdf(d::WholeDays, x::Real) = pdf(Poisson(d.mean), x)
ConvolvedDistributions.support_kind(::Type{WholeDays}) = Discrete

pdf(convolved(WholeDays(2.0), WholeDays(1.0)), 3) ≈ pdf(Poisson(3.0), 3)

# output

true
```
"""
support_kind(::Type{D}) where {D} = _on_integers(Base.eltype(D))
support_kind(::Type{D}) where {D <: UnivariateDistribution} =
    Distributions.value_support(D) === Discrete ?
    _on_integers(Base.eltype(D)) : Continuous
# A member has it from its parts, whatever type its draws have.
support_kind(
    ::Type{<:AbstractConvolvedDistribution{Univariate, S}}
) where {S} = S
support_kind(::Type{<:Truncated{D}}) where {D} = support_kind(D)
# `Distributions` draws whole numbers from any mixture of discrete laws.
support_kind(::Type{<:UnivariateMixture{Discrete, C}}) where {C} =
    support_kind(C)
# The bounds, the shift and the scale have to be whole as well as the law.
support_kind(::Type{W}) where {
    D, W <: Union{
        Distributions.Censored{D, Discrete},
        Distributions.AffineDistribution{<:Real, Discrete, D},
    },
} = _combine_support(_on_integers(Base.eltype(W)), support_kind(D))
_on_integers(::Type{<:Integer}) = Discrete
_on_integers(::Type) = Continuous

# Any continuous (or non-integer-lattice discrete) component makes the
# combination continuous.
_combine_support(::Type{Discrete}, ::Type{Discrete}) = Discrete
function _combine_support(
        ::Type{<:Distributions.ValueSupport},
        ::Type{<:Distributions.ValueSupport},
    )
    return Continuous
end

# `f` of every part, combined by `op`. It is written out as one call, as the
# compiler may not finish inferring `sum(f, parts)` over a tuple of laws inside
# a differentiated function.
_over_parts(op::O, f::F, parts::Tuple) where {O, F} = op(map(f, parts)...)

_components_support(c::Tuple{Any}) = support_kind(typeof(c[1]))
function _components_support(c::Tuple)
    return _combine_support(
        support_kind(typeof(c[1])),
        _components_support(Base.tail(c))
    )
end

# ---------------------------------------------------------------------------
# Mixed discrete/continuous fold trait
# ---------------------------------------------------------------------------
#
# A combination of exactly one integer-lattice discrete component and one other
# is typed `Continuous` by `_combine_support` above, so its type parameter
# cannot select the exact fold (`mixed_fold.jl`). `_mixed_slot` reports which
# component is the discrete one, as `Val(1)`, `Val(2)` or `nothing`. It reads
# only types, so it is a compile-time constant. The pdf and cdf routes and
# `is_exact` all ask it, so what is reported is what runs.
_mixed_slot(::Type{Discrete}, ::Type{Discrete}) = nothing
_mixed_slot(::Type{Discrete}, ::Type{<:Distributions.ValueSupport}) = Val(1)
_mixed_slot(::Type{<:Distributions.ValueSupport}, ::Type{Discrete}) = Val(2)
function _mixed_slot(
        ::Type{<:Distributions.ValueSupport},
        ::Type{<:Distributions.ValueSupport}
    )
    return nothing
end

# The fold evaluates only `UnivariateDistribution`s. Quadrature takes a
# duck-typed component, and any other number of components.
_mixed_slot(::Tuple) = nothing
function _mixed_slot(
        (x, y)::Tuple{UnivariateDistribution, UnivariateDistribution}
    )
    return _mixed_slot(
        support_kind(typeof(x)), support_kind(typeof(y))
    )
end
_mixed_slot(::AbstractConvolvedDistribution) = nothing

# The pair as `(discrete component, other component)`.
_split_mixed(::Val{1}, (x, y)) = (x, y)
_split_mixed(::Val{2}, (x, y)) = (y, x)

# Whether the exact discrete route (the additive lattice fold in
# `src/lattice.jl`, the `Product` divisor fold, the `Compound` lattice
# recursion, or the mixed discrete/continuous fold) is available
# for `d`. `Discrete`-typed `d` (every component integer-lattice
# discrete, by `support_kind` above) always has one;
# `Continuous`-typed `d` has one exactly when `_mixed_slot(d)` finds one
# (a two-component pair with exactly one integer-lattice discrete
# side), or when the member declares its continuous route exact itself
# (`Compound`, whose continuous route is a finite mixture of closed
# forms rather than quadrature; see Compound.jl). This is the SAME
# predicate `is_exact` reads below and the route functions
# (`_convolved_pdf_route` and its `Difference`/`Product`/`Compound`
# counterparts) dispatch on, so a reported exactness can never drift
# from the route actually executed.
_exact_discrete_route(::AbstractConvolvedDistribution) = false
function _exact_discrete_route(
        ::AbstractConvolvedDistribution{<:Distributions.VariateForm, Discrete}
    )
    return true
end
function _exact_discrete_route(
        d::AbstractConvolvedDistribution{
            <:Distributions.VariateForm, Continuous,
        }
    )
    return _mixed_slot(d) !== nothing
end

# Off-lattice points carry no mass on a discrete combination; the concrete
# `insupport` methods gate on this before the range check, so (for example)
# `insupport(convolved(Poisson(2.0), Poisson(3.0)), 2.5)` is `false`.
_on_lattice(::AbstractConvolvedDistribution, ::Real) = true
function _on_lattice(
        ::AbstractConvolvedDistribution{<:Distributions.VariateForm, Discrete},
        x::Real
    )
    return isinteger(x)
end

# ---------------------------------------------------------------------------
# Queryable evaluation path: no silent numeric fallback
# ---------------------------------------------------------------------------
#
# `evaluation_path`/`has_closed_form` answer per quantity without
# evaluating it. `Difference`/`Product`/`Ratio` answer through this
# generic default: `_maybe_analytic` either builds the analytic
# distribution or returns `nothing` -- checking whether it can be built
# is not evaluating the quantity, and every quantity is analytic
# together (a genuine `Distributions.jl` object answers all of them), so
# one check covers `pdf`/`cdf`/... alike. `Convolved` overrides this
# with a per-type answer instead (solver_dispatch.jl): its pair-specific closed
# forms (e.g. the Gamma+Uniform uniform-window forms) are NOT
# `_maybe_analytic`-visible
# (they compute a quantity directly, with no analytic distribution
# object behind them), so it needs a per-quantity answer this generic
# default cannot give. Recursion through nesting falls out for free
# either way: a nested combination only matches a component-typed
# analytic method when it names a leaf distribution, so a nested
# `Convolved`/`Difference`/`Product`/`Ratio` component falls through to
# `:numeric`, exactly mirroring what evaluation does.

# Whether `d` has an exact route for quantity function `f`, without
# evaluating `f`. Reuses each type's own `_maybe_analytic`.
function _is_analytic(d::AbstractConvolvedDistribution, f)
    return _maybe_analytic(d) !== nothing
end

@doc "

Report which route `d` will take for `quantities`, without evaluating
any of them: `:analytic` when every quantity in `quantities` has an
exact closed form, `:numeric` otherwise. `quantities` is a single
Distributions.jl generic (e.g. `cdf`) or a tuple of them, defaulting to
`(pdf, cdf)` — density and CDF both exact, the route `strict = true`
demands.

`:numeric` covers two different underlying routes: Gauss-Legendre
quadrature for a continuous combination, and the exact discrete fold
(`src/lattice.jl`, or the `Product` divisor fold) for an all-discrete
integer-lattice combination. `evaluation_path` does not distinguish
them — widening its two-valued contract would break downstream code
that branches on it — so use [`is_exact`](@ref) when the
distinction matters (whether evaluating `d` carries any quadrature
error at all).

Recurses through nesting: a combination with any non-analytic component
(including a nested
[`Convolved`](@ref)/[`Difference`](@ref)/[`Product`](@ref)/[`Ratio`](@ref)/
[`Compound`](@ref) using [`NumericSolver`](@ref), or one with no
matching closed form) reports `:numeric`, since evaluating it falls back
to quadrature (or an exact recursion) somewhere in the recursion.

# Arguments
- `d`: The combination to report the route for.
- `quantities`: A quantity (e.g. `cdf`) or tuple of them; default
  `(pdf, cdf)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Normal + Normal has an analytic convolution
d = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
ConvolvedDistributions.evaluation_path(d)

# Gamma + Uniform has an exact cdf and pdf but no analytic convolution
dg = convolved(Gamma(2.0, 1.0), Uniform(0.0, 2.0))
ConvolvedDistributions.evaluation_path(dg, cdf)

# Gamma + LogNormal has no closed form for either quantity
dn = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
ConvolvedDistributions.evaluation_path(dn)

# output

:numeric
```

# See also
- [`has_closed_form`](@ref): the boolean convenience form.
- [`is_exact`](@ref): whether evaluation carries any quadrature error.
"
function evaluation_path(
        d::AbstractConvolvedDistribution,
        quantities = (pdf, cdf)
    )
    qs = quantities isa Tuple ? quantities : (quantities,)
    law = _computed(d)
    return all(f -> _is_analytic(law, f), qs) ? :analytic : :numeric
end

@doc "

Whether `d` has an exact closed form for `quantities` —
`evaluation_path(d, quantities) === :analytic`. `quantities` defaults
to `(pdf, cdf)`, as for [`evaluation_path`](@ref).

# Arguments
- `d`: The combination to report the route for.
- `quantities`: A quantity (e.g. `cdf`) or tuple of them; default
  `(pdf, cdf)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
ConvolvedDistributions.has_closed_form(d)

# output

true
```

# See also
- [`evaluation_path`](@ref): the full `:analytic`/`:numeric` predicate.
- [`is_exact`](@ref): true for a closed form OR an exact discrete fold.
"
has_closed_form(
    d::AbstractConvolvedDistribution, quantities = (
        pdf, cdf,
    )
) = evaluation_path(d, quantities) === :analytic

@doc "

Whether evaluating `d`'s density and CDF carries no quadrature error.

`evaluation_path` and `is_exact` answer orthogonal questions — which
route, and whether that route is exact — so together they form a 2x2:

| | exact | inexact |
|---|---|---|
| `:analytic` | closed form | — |
| `:numeric` | discrete fold | Gauss-Legendre |

`is_exact(d) = has_closed_form(d) || ` [exact discrete route], where the
exact-discrete-route predicate is the SAME one the `Convolved`/
`Difference`/`Product` route functions dispatch on (`d`'s value-support
type parameter is `Discrete`), so the reported exactness cannot drift
from what evaluation actually does — the same no-drift discipline
[`evaluation_path`](@ref) keeps.

Tail clamping does not count as inexact. When a component is unbounded
(e.g. a `Difference` of two count distributions, unbounded below), the
discrete fold's window is clamped at the `_CONVOLVED_TAIL` quantile,
trimming roughly `1e-8` of mass — identical to the clamp the continuous
quadrature paths already apply. `is_exact` means \"no quadrature error\",
not \"no approximation whatsoever\"; window clamping is a separate,
documented approximation that applies equally on both routes, so it does
not flip `is_exact` to `false`.

A finite-support discrete component (`DiscreteNonParametric`) is typed
`Continuous` by the value-support derivation above, since its grid is a
runtime value, yet two of them collapse to one atom set in closed form,
and one next to a continuous component is a finite mixture of shifted
copies (see `src/discrete_nonparametric.jl`); both report `:analytic`
and `true` here. A discrete component no exact route can take is
refused at construction rather than integrated over.

Same-family collapse (`convolve_pair`, e.g. `Gamma`+`Gamma` or
`Exponential`+`Exponential`) is a third documented approximation this
predicate also treats as exact. The match test is `≈`, not `==`
(`scale(a) ≈ scale(b)`, `succprob(a) ≈ succprob(b)`), at `≈`'s default
relative tolerance (about `1.5e-8`), so a near-but-not-exactly-matching
pair still collapses and the answer differs from a true quadrature
evaluation by about that same order, not amplified. Collapsing skips
quadrature entirely, which is why the tolerance is wanted rather than
tightened to `==`. The collapse is also not quite commutative right at
the tolerance boundary: the result keeps the FIRST component's
parameter exactly, so swapping the argument order can shift the answer
by around the tolerance itself when the two parameters are close but
not equal.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: is_exact

# Closed form: exact.
is_exact(convolved(Normal(0.0, 1.0), Normal(1.0, 2.0)))

# No closed form, but both components are integer-lattice discrete: the
# exact lattice fold replaces quadrature, so this is exact too.
is_exact(convolved(Poisson(1.0), Geometric(0.3)))

# No closed form and a continuous component: Gauss-Legendre, inexact.
is_exact(convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5)))

# Same-family collapse within tolerance: exact, and order-dependent —
# the result keeps the first argument's scale.
is_exact(convolved(Gamma(2, 1.0), Gamma(3, 1.00000001)))

# output

true
```

# See also
- [`evaluation_path`](@ref): which route (`:analytic`/`:numeric`).
- [`has_closed_form`](@ref): the closed-form-only predicate.
"
function is_exact(d::AbstractConvolvedDistribution)
    return has_closed_form(d) || _exact_discrete_route(d)
end

# The component-family names named in a `strict = true` construction
# error, one method per concrete type (each knows its own fields):
# `_family_names(d::Convolved)` in Convolved.jl, `_family_names(d::Difference)`
# in Difference.jl, `_family_names(d::Product)` in Product.jl,
# `_family_names(d::Ratio)` in Ratio.jl, `_family_names(d::Compound)` in
# Compound.jl.

# Shared strict-construction check: called by each type's outer
# constructor function (`convolved`/`difference`/`product`/`ratio`)
# after building `d`. Errors, naming the component families, rather than
# silently returning an object that would fall back to quadrature —
# `strict = true` promises an exact route, and gates on
# `is_exact`, NOT `evaluation_path`, so the exact discrete fold (which
# reports `:numeric`) is accepted rather than wrongly rejected.
# ---------------------------------------------------------------------------
# Duck-typed component guard
# ---------------------------------------------------------------------------
#
# Every family constructor (`convolved`/`difference`/`product`/`ratio`)
# accepts duck-typed components -- types implementing the Distributions.jl
# univariate interface without subtyping `UnivariateDistribution` -- and
# deliberately checks none of the interface up front: which methods a
# component needs depends on where it sits and which quantity is asked
# for, and a missing method fails on the call itself, naming what to
# define (verify a leaf up front with `TestUtils.test_component_interface`).
#
# `Number` is the one exception, and every constructor rejects it. Base
# and Statistics define `minimum`, `maximum` and `mean` on numbers, so a
# scalar passed by mistake satisfies enough of the interface to fold
# silently: it does not throw, it returns `pdf` 0, `cdf` 0 and a moment
# shifted by its own value. A wrong number is worse than either error,
# and no real component is a `Number`. Shared by every member that accepts a
# duck-typed component (`Convolved`, `Compound`); the members typed on
# `UnivariateDistribution` never see a `Number`.
function _check_component(c, who)
    c isa Number && throw(ArgumentError(_number_advice(c, who)))
    c isa UnivariateDistribution || _check_is_law(c, who)
    _check_reversed(c, who)
    _check_parts_kind(c)
    has_weight(c) && throw(
        ArgumentError(
            "$who would drop the weight of its $(nameof(typeof(c))) part, as " *
                "a weight applies to an observation; put the weight outside, " *
                "on the result of $who"
        )
    )
    return nothing
end

function _number_advice(c, who)
    who == "compound" && return "compound takes two distributions, the " *
        "count and then the value of each, but got the number $c; for a " *
        "fixed count use `convolved(d, n)`"
    op = (; convolved = "+", difference = "-", product = "*", ratio = "/")
    return "$who takes distributions, but got the number $c; for a fixed " *
        "number use ordinary arithmetic, as in `d $(op[Symbol(who)]) $c`"
end

# The CDF of a law scaled by a negative number is the survival of the law
# inside, which counts an event that never occurs.
_check_reversed(c, who) = nothing
function _check_reversed(c::Distributions.AffineDistribution, who)
    primal(c.σ) < 0 && primal(occurrence_probability(c)) < 1 && throw(
        ArgumentError(
            "$who cannot use a delay that may never occur scaled by a " *
                "negative number, as its `cdf` counts the delays that do not " *
                "occur; subtract the delay with `difference` instead"
        )
    )
    return nothing
end

# The type of a mixture of different families does not say whether each is on
# whole numbers.
_check_parts_kind(c) = nothing
_check_parts_kind(c::Distributions.Truncated) = _check_parts_kind(c.untruncated)
_check_parts_kind(c::Distributions.Censored) = _check_parts_kind(c.uncensored)
_check_parts_kind(c::Distributions.AffineDistribution) = _check_parts_kind(c.ρ)
function _check_parts_kind(c::UnivariateMixture{Discrete})
    isconcretetype(eltype(components(c))) && return nothing
    for part in components(c)
        support_kind(typeof(part)) === Discrete || throw(
            ArgumentError(
                "a mixture of different discrete laws must have them all on " *
                    "whole numbers, and its $(nameof(typeof(part))) is not; " *
                    "use a `DiscreteNonParametric` for a finite set of values"
            )
        )
    end
    return nothing
end

# Construction checks no full method list for a duck-typed component (see the
# developer docs), but a value with neither a density nor a CDF is not a law: a
# `String`, a `Tuple` or a bare struct would fold silently and fail later with
# an unrelated error. It is refused here, naming the missing methods.
function _check_is_law(c, who)
    any(f -> applicable(f, c, 0.5), (pdf, logpdf, cdf)) ||
        throw(ArgumentError("$who takes distributions, but " * _not_a_law(c)))
    return nothing
end

_not_a_law(c) = "a value of type $(typeof(c)) is not one: it has no " *
    "`pdf`, `logpdf` or `cdf` method"
_not_a_law(c::Type{<:Distribution}) = "`$(nameof(c))` is a type; give it " *
    "parameters, as in `Gamma(2.0, 1.0)`"
_not_a_law(c::AbstractArray{<:Real}) = "got an array of numbers; if they " *
    "are data, first fit a distribution to them, as in `fit(Gamma, data)`"

# Reject a `Number` or a non-law among a tuple of components (the
# whole-argument `Convolved` constructor); the two-component constructors check
# `x` and `y` individually.
function _check_components(components::Tuple)
    length(components) >= 1 ||
        throw(ArgumentError("Convolved needs at least one component"))
    foreach(c -> _check_component(c, "convolved"), components)
    return nothing
end

function _check_strict(d::AbstractConvolvedDistribution, strict::Bool)
    strict || return nothing
    is_exact(d) && return nothing
    throw(
        ArgumentError(
            "$(nameof(typeof(d)))(...; strict = true) requires an exact " *
                "route (a closed form or the exact discrete fold), but no " *
                "exact route exists for components $(_family_names(d)); pass " *
                "strict = false to allow quadrature"
        )
    )
end

# ---------------------------------------------------------------------------
# Atoms the numeric route cannot see
# ---------------------------------------------------------------------------
#
# Gauss-Legendre quadrature integrates densities. A discrete component
# contributes point masses that no quadrature node lands on, so a route
# that integrates over one returns a density identically zero, silently.
# The integer-lattice folds, the mixed fold and the
# finite-support closed forms exist so a discrete component never
# reaches quadrature; this guard turns the cases none of them covers (a
# discrete component off the integer lattice with no closed form, a
# `Ratio` of discrete components, three or more components with a
# discrete member the two-component mixed fold cannot take) into a
# construction-time error naming the components, so a wrong number is
# never returned. Applied by every outer constructor
# (`convolved`/`difference`/`product`/`ratio`) together with the
# `strict` check, via `_check_route`.

# Shared construction check behind the public verbs: the atoms guard
# above, then the `strict = true` promise. It only throws or returns `nothing`,
# and the verb returns the law itself, so the Enzyme extension can mark this
# call inactive without making the returned law a constant.
function _check_route(d::AbstractConvolvedDistribution, strict::Bool)
    _check_atoms_visible(d)
    _check_strict(d, strict)
    return nothing
end

# A discrete leaf: a genuine `DiscreteUnivariateDistribution`, or a duck-typed
# component whose `support_kind` is `Discrete`. Any other duck-typed component
# is taken as continuous, as everywhere else in the package.
function _is_discrete_leaf(c)
    c isa DiscreteUnivariateDistribution && return true
    c isa UnivariateDistribution && return false
    return support_kind(typeof(c)) === Discrete
end

# Marked non-differentiable in the ChainRulesCore, Enzyme and Mooncake
# extensions: it only ever throws or returns, and the residual scan it
# runs (`_residual_components`) folds pairs into tuples of varying type,
# which a reverse pass would otherwise have to reconcile.
function _check_atoms_visible(d::AbstractConvolvedDistribution)
    residual = _residual_components(d)
    length(residual) > 1 && foreach(_check_spread, residual)
    _check_masses(d, residual)
    _quadrature_over_atoms(d, residual) || return nothing
    atoms = Tuple(nameof(typeof(c)) for c in residual if _is_discrete_leaf(c))
    throw(
        ArgumentError(
            "$(nameof(typeof(d))) of components $(_family_names(d)) would " *
                "evaluate by quadrature, which cannot see the point masses " *
                "of the discrete component(s) $atoms and would return a " *
                "density of zero everywhere; use integer-lattice discrete " *
                "components (see `support_kind`) for the exact lattice " *
                "fold, or finite-support `DiscreteNonParametric` components " *
                "for the exact closed form"
        )
    )
end

# A `Normal` or `LogNormal` with no spread is one value and has no density.
# `fixed` says what to use for the value `x`.
_one_atom(x) = "DiscreteNonParametric([$x], [1.0])"
_check_spread(c, fixed = _one_atom) = nothing
_check_spread(c::Distributions.Truncated, fixed::F = _one_atom) where {F} =
    _check_spread(c.untruncated, fixed)
function _check_spread(
        c::Union{Normal, LogNormal}, fixed::F = _one_atom
    ) where {F}
    iszero(primal(c.σ)) || return nothing
    throw(
        ArgumentError(
            "a $(nameof(typeof(c))) with σ = 0 has no density to integrate " *
                "over; for a fixed value use " *
                "`$(fixed(c isa Normal ? "μ" : "exp(μ)"))`"
        )
    )
end

# The components the numeric route would actually integrate over once
# every closed form has been taken: empty when the whole combination
# resolves analytically. `Convolved` overrides this with the residue of
# its n-ary pairwise collapse; the fixed-pair members answer through
# their own `_maybe_analytic`.
function _residual_components(d::AbstractConvolvedDistribution)
    return _maybe_analytic(d) === nothing ? (d.x, d.y) : ()
end

# Whether evaluating `d` would run quadrature over a discrete leaf:
# something remains to integrate, one of the residual components is a
# discrete leaf, and no exact fold (lattice or mixed) takes the residual
# instead. `_exact_fold_route` is per member: `Convolved`, `Difference`
# and `Product` have the folds, `Ratio` has none.
function _quadrature_over_atoms(
        d::AbstractConvolvedDistribution, residual::Tuple
    )
    length(residual) <= 1 && return false
    any(_is_discrete_leaf, residual) || return false
    return !_exact_fold_route(d, residual)
end

# The integer-lattice fold takes an all-lattice residual of any arity. The
# mixed fold takes one count and one other component, both genuine
# `UnivariateDistribution`s (see `_mixed_slot`), and a sum is regrouped into
# such a pair.
_residual_pair(d, residual::Tuple) = residual
function _exact_fold_route(d::AbstractConvolvedDistribution, residual::Tuple)
    all(c -> support_kind(typeof(c)) === Discrete, residual) &&
        return true
    return _mixed_slot(_residual_pair(d, residual)) !== nothing
end

# ---------------------------------------------------------------------------
# Shared repeat mechanism: `convolved(d, k)` / `product(d, k)`
# ---------------------------------------------------------------------------

# The repeat count itself, as a plain `Int`-like value, whether it
# arrived as a runtime `Integer` or as a compile-time `Val{K}`.
_repeat_count(k::Integer) = k
_repeat_count(::Val{K}) where {K} = K

@doc "

Validate a repeat count for `convolved(d, k)` / `product(d, k)`: must be
a positive integer, else throw an `ArgumentError`.
"
function _validate_repeat_count(k::Integer)
    k > 0 || throw(
        ArgumentError(
            "repeat count must be a positive integer, got $k"
        )
    )
    return nothing
end

@doc "

Shared mechanism behind `convolved(d, k)` and `product(d, k)`: validate
`k`, return `d` unchanged for `k == 1`, try the closed form for `k` iid
copies of `d` via `analytic(d, k)`, and only when that returns `nothing`
build the k-fold combination via `build(d, k)`. `k` is either a plain
`Integer` or a `Val{K}`; `build` receives it unchanged so it can offer
an inference-stable path for the `Val` case.
"
function _repeat_combination(
        analytic::A, build::B, d::UnivariateDistribution, k
    ) where {A, B}
    kk = _repeat_count(k)
    _validate_repeat_count(kk)
    kk == 1 && return d
    closed = analytic(d, kk)
    closed !== nothing && return closed
    return build(d, k)
end
