@doc """

Distribution of a sum of independent random variables (a convolution).

`Convolved` represents ``X = X_1 + X_2 + \\dots + X_n`` where the
``X_i`` are independent univariate distributions. It is the keystone
primitive for multi-delay epidemiological models, where an observed
delay is the sum of several independent stages (e.g.
onset-to-death = onset-to-admission ``\\oplus`` admission-to-death).

Components may have negative support (for example a `Normal` capturing
pre-symptomatic transmission timing); `minimum` and `maximum` are the
sums of the component supports, taking the value ``\\pm\\infty`` where a
component is unbounded.

# Value support

The value support is derived from the components, not hardcoded: when
every component is an integer-lattice discrete distribution (discrete
with `eltype <: Integer`), `Convolved` is itself `Discrete` and its
density/CDF are computed by an exact fold over the integer lattice
instead of quadrature (see [`is_exact`](@ref)). Otherwise it is
`Continuous`, as before. The lattice fold costs `O(window)` lattice
points per evaluation (and multiplies across nested components), so
evaluating at a very large point is correspondingly expensive; no cap is
imposed.

A duck-typed component carries no `Distributions.value_support`, so its
support is read from `Base.eltype` alone. Base's fallback returns `Any`,
which reads as continuous. A discrete duck-typed leaf must therefore
define `Base.eltype` as an `Integer` type to reach the exact fold.
Without it the leaf is integrated by quadrature over a comb of point
masses and the answer is silently wrong.

A two-component `Convolved` with exactly one integer-lattice discrete
side and one non-integer-lattice side also evaluates exactly, by summing
the other side's density/CDF over the discrete component's own lattice
window rather than falling back to quadrature, which cannot
integrate a component whose density is a comb of point masses. Three or
more components with a mixed discrete/continuous split do not get this
treatment yet and fall back to ordinary quadrature over the discrete
side's near-zero-everywhere density -- tracked separately, not attempted
here.

# CDF computation

The CDF is computed by integrating one component out against the CDF of
the others:

```math
F_X(x) = \\int F_{R}(x - t)\\, f_{C}(t)\\, \\mathrm{d}t
```

where ``C`` is the last component (the integration variable) and ``R``
is the convolution of the remaining components. For more than two
components the remaining convolution is folded recursively.

Where an analytical convolution is available (`Distributions.convolve`
applies, e.g. `Normal`+`Normal`, equal-scale `Gamma`, equal-rate
`Exponential`, `Poisson`+`Poisson`, equal-`p` `Binomial`/
`NegativeBinomial`) the two-component result is taken directly from the
convolved distribution unless a [`NumericSolver`](@ref) method is set. All
other `Continuous`-typed cases use AD-safe fixed-node Gauss-Legendre
quadrature: the integral is mapped from the fixed reference domain
``(-1, 1)`` onto the real bounds inside the integrand and reduced as a
bare weighted dot product (`gl_integrate`), which lets every AD backend
specialise on the integrand's own type so component `Dual`s and tangents
propagate. A `Discrete`-typed `Convolved` never reaches quadrature at
all — see "Value support" above.

The `method` field selects the CDF/PDF backend: an [`AnalyticalSolver`](@ref)
(the default) uses the analytic convolution when one exists and falls back to
the numeric path otherwise, while a [`NumericSolver`](@ref) forces that
numeric path even when an analytic convolution exists; the latter is useful
for validation and debugging. For a `Continuous`-typed `Convolved` the
numeric path is quadrature; for a `Discrete`-typed one it is the exact
integer-lattice fold, never quadrature — `NumericSolver` means "skip the
closed form", not "run Gauss-Legendre".

[`evaluation_path`](@ref)'s per-quantity answer is resolved when it is asked
for, from the component and method types, and cached per type
combination. Construction does no method-table lookup.

# See also
- [`convolved`](@ref): Constructor function
"""
struct Convolved{
        C <: Tuple, M <: AbstractSolverMethod,
        S <: Distributions.ValueSupport,
    } <:
    AbstractConvolvedDistribution{Distributions.Univariate, S}
    "Tuple of independent component distributions to be summed."
    components::C
    "Solver method choosing the analytic vs numeric quadrature backend."
    method::M

    function Convolved(
            components::C;
            method::AbstractSolverMethod = AnalyticalSolver()
        ) where {
            C <: Tuple,
        }
        _check_components(components)
        S = _components_support(components)
        return new{C, typeof(method), S}(components, method)
    end

    function Convolved(components::C, method::M) where {
            C <: Tuple, M <: AbstractSolverMethod,
        }
        _check_components(components)
        S = _components_support(components)
        return new{C, M, S}(components, method)
    end
end

const _DiscreteConvolved = Convolved{<:Tuple, <:AbstractSolverMethod, Discrete}

const _MixedableConvolved = Convolved{
    <:Tuple{<:UnivariateDistribution, <:UnivariateDistribution},
    <:AbstractSolverMethod, Continuous,
}

function _has_mixed_fold(
        ::Convolved{
            <:Tuple{
                D1, D2,
            },
        }
    ) where {
        D1 <: UnivariateDistribution, D2 <: UnivariateDistribution,
    }
    return _mixed_slot(_component_support(D1), _component_support(D2)) !==
        nothing
end

const _SingleConvolved = Convolved{<:Tuple{UnivariateDistribution}}

@doc "

Create the distribution of a sum of independent delays (a convolution).

Accepts either two or more positional component distributions, or a
single vector/tuple of components. Returns a [`Convolved`](@ref)
distribution.

# Arguments
- `components`: Two or more `UnivariateDistribution`s, or a vector/tuple
  of them. A component may instead be duck-typed, implementing the
  Distributions.jl univariate interface without subtyping
  `UnivariateDistribution`. Construction does not check which methods a
  component has: what it needs depends on where it sits and which
  quantity is asked for, and a missing method fails on the call itself,
  naming what to define. Verify a leaf up front with
  `TestUtils.test_component_interface`.

  A duck-typed component may sit in any position, including the
  quadrature's integration slot, and supports the CDF quantities as
  well as the densities. It never has a registered
  [`convolve_pair`](@ref) closed form, so it always routes through
  numeric quadrature rather than an analytic fast path. A discrete
  duck-typed component must define `Base.eltype` as an `Integer` type
  to reach the exact lattice route; Base's `eltype` fallback is `Any`,
  which reads as continuous.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the default)
  or [`NumericSolver`](@ref). `NumericSolver` forces numeric quadrature
  even when an analytic convolution is available.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Convolved`](@ref) distribution of the sum of the components.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Sum of two delays
d = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
cdf_at_5 = cdf(d, 5.0)

# Sum of three delays from a vector
d3 = convolved([Gamma(2.0, 1.0), Gamma(1.0, 1.0), Normal(0.0, 1.0)])
mean_sample = rand(d3)

# Force numeric quadrature even for an analytic pair
dn = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
cdf_numeric = cdf(dn, 2.0)

# output

0.6726395669907115
```

# See also
- [`Convolved`](@ref): The distribution type
- [`evaluation_path`](@ref): Check the route without asserting it.
"
function convolved(
        components::AbstractVector;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    length(components) >= 2 ||
        throw(ArgumentError("convolved needs at least two components"))
    d = Convolved(Tuple(components); method = method)
    _check_route(d, strict)
    return d
end

function convolved(
        c1, c2, rest...;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    d = Convolved((c1, c2, rest...); method = method)
    _check_route(d, strict)
    return d
end

function convolved(
        components::Tuple;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    length(components) >= 2 ||
        throw(ArgumentError("convolved needs at least two components"))
    d = Convolved(components; method = method)
    _check_route(d, strict)
    return d
end

# The component-family names for a `strict = true` construction error
# (see `_check_strict` in interface.jl).
_family_names(d::Convolved) = nameof.(typeof.(d.components))

# What the numeric route integrates over once the pairwise analytic
# collapse (`_collapse_analytic_pair`, solver_dispatch.jl) has folded
# every pair it can: the stuck residue, or the components themselves
# under a `NumericSolver`, which requests no collapse at all. Read by
# the atoms guard (`_check_atoms_visible`, interface.jl).
function _residual_components(d::Convolved)
    d.method isa NumericSolver && return d.components
    remaining = d.components
    while length(remaining) > 1
        reduced = _collapse_analytic_pair(remaining)
        reduced === nothing && return remaining
        remaining = reduced
    end
    return remaining
end

# Build the k-fold `Convolved` from `k` copies of `d`; only reached once
# `convolved(d, k)` has ruled out an analytic closed form
# (`convolve_power`, solver_dispatch.jl) and the `k == 1` passthrough
# (`_repeat_combination`, interface.jl).
function _convolved_repeat_build(d::UnivariateDistribution, k::Integer)
    return convolved(ntuple(_ -> d, k))
end
function _convolved_repeat_build(d::UnivariateDistribution, ::Val{K}) where {K}
    return convolved(ntuple(_ -> d, Val(K)))
end

@doc raw"""

    convolved(d::UnivariateDistribution, k::Integer)
    convolved(d::UnivariateDistribution, k::Val)

Create the distribution of the sum of `k` independent copies of `d`.

Returns `d` itself for `k == 1`. For a family closed under addition
(`Normal`, `Gamma`, `Poisson`, `Binomial`, `NegativeBinomial`, and
`Exponential`, which sums to a `Gamma`) the closed form is returned
directly, in `O(1)` time regardless of `k` -- no `k`-length tuple is
built. Otherwise a [`Convolved`](@ref) of `k` copies of `d` is built and
returned, equivalent to `convolved(d, d, ..., d)` (`k` times).

# Inference

The `Convolved` component-tuple type carries the component count, so
the returned type depends on the VALUE of `k`, not just its type: with
a runtime `k::Integer`, `convolved(d, k)` is not type-inferable for a
family with no closed form (it is for a closed-form family, since the
result type there depends only on `d`'s type). Pass a literal `k` or
`convolved(d, Val(k))` for an inferable result on any family.

# Arguments
- `d`: The component distribution repeated `k` times.
- `k`: The repeat count, a positive `Integer` or `Val`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Closed form: exact, O(1).
convolved(Gamma(2.0, 1.5), 5)  # == Gamma(10.0, 1.5)

# No closed form: builds the 4-component `Convolved`.
convolved(LogNormal(0.0, 0.5), 4)

# Inference-stable path for a runtime k on any family.
convolved(LogNormal(0.0, 0.5), Val(4))

# output

Convolved distribution
Parameters:
  components = (LogNormal(0.0, 0.5), LogNormal(0.0, 0.5), LogNormal(0.0, 0.5), LogNormal(0.0, 0.5))
  method     = AnalyticalSolver{ConvolvedDistributions.GaussLegendre{64, true}}(GaussLegendre(64))
```

# See also
- [`Convolved`](@ref): The distribution type
- [`convolved`](@ref): The explicit n-ary constructor
"""
function convolved(d::UnivariateDistribution, k::Integer)
    return _repeat_combination(
        convolve_power, _convolved_repeat_build, d, k
    )
end

function convolved(d::UnivariateDistribution, k::Val)
    return _repeat_combination(
        convolve_power, _convolved_repeat_build, d, k
    )
end

# ---------------------------------------------------------------------------
# Interface: params / support / sampling
# ---------------------------------------------------------------------------

params(d::Convolved) = map(params, d.components)

@doc """
    components(d::Convolved)

The independent delay distributions whose sum `d` represents, returned as the
component tuple. The public accessor for peeling a `Convolved` apart without
reaching into its fields — a downstream `lower` bridge, for one, folds them
into a series phase-type chain. Extends `Distributions.components` (the standard
composite-distribution accessor), so it composes with `using Distributions`
rather than clashing with it.
"""
components(d::Convolved) = d.components

function Base.eltype(::Type{<:Convolved{C}}) where {C <: Tuple}
    return Base.promote_op(+, map(eltype, fieldtypes(C))...)
end

minimum(d::Convolved) = sum(minimum, d.components)
maximum(d::Convolved) = sum(maximum, d.components)

function insupport(d::Convolved, x::Real)
    return _on_lattice(d, x) && minimum(d) <= x <= maximum(d)
end

function Base.rand(rng::AbstractRNG, d::Convolved)
    return sum(c -> rand(rng, c), d.components)
end

sampler(d::Convolved) = d

# ---------------------------------------------------------------------------
# Moments: exact analytic sum of independent components
# ---------------------------------------------------------------------------
#
# A `Convolved` is a sum of independent components, so the mean and variance
# are exact and additive: `mean = sum(mean.(components))` and
# `var = sum(var.(components))`. No sampling, no discretisation. Each component
# must provide an analytic `mean`/`var`; a component without one errors from
# its own `mean`/`var` (no fallback). The moments flow through the component
# parameters, so the path is AD-safe.

# Per-component moments via the component's analytic `mean`/`var`. A nested
# `Convolved` is itself a `UnivariateDistribution`, so it recurses through this
# same additive sum via its own `mean`/`var`.
_component_mean(c) = mean(c)
_component_var(c) = var(c)

@doc "

Mean of the convolution: the exact sum of the component means.

A [`Convolved`](@ref) is a sum of independent components, so the mean is
``\\sum_i \\mathbb{E}[X_i]``. Each component must provide an analytic `mean`;
a component without one errors (there is no numeric fallback).

See also: [`var`](@ref), [`std`](@ref)
"
mean(d::Convolved) = sum(_component_mean, d.components)

@doc "

Variance of the convolution: the exact sum of the component variances.

Independence makes the variance additive, ``\\sum_i \\mathrm{Var}[X_i]``. As
for [`mean`](@ref), each component must provide an analytic `var` or the call
errors.

See also: [`mean`](@ref), [`std`](@ref)
"
var(d::Convolved) = sum(_component_var, d.components)

@doc "

Standard deviation of the convolution, ``\\sqrt{\\mathrm{Var}[X]}``.

See also: [`var`](@ref), [`mean`](@ref)
"
std(d::Convolved) = sqrt(var(d))

# ---------------------------------------------------------------------------
# Analytical fast path: pairwise collapse for any number of components
# ---------------------------------------------------------------------------
#
# `convolve_pair` (defined in solver_dispatch.jl, S1) returns the
# analytically convolved distribution when a closed form exists for a
# pair, otherwise `nothing`. Dispatch (rather than `try`/`catch`) keeps
# the path differentiable under every AD backend — Mooncake reverse
# cannot differentiate through `try`/`catch`. Both continuous and
# discrete families are enabled, wherever `Distributions.convolve`
# always succeeds for the given parameters; several families
# additionally need a matching parameter (`Gamma`/`Exponential` equal
# scale, `Binomial`/`NegativeBinomial` equal success probability,
# mirroring `Distributions._check_convolution_args`'s own guard) — else
# the runtime `convolve` would throw — so a parameter check guards those
# and falls through to the exact discrete lattice fold (still exact,
# just not a closed form) rather than to quadrature. Every component
# count routes through `convolve_pair` the SAME way, via
# `_collapse_analytic_pair`/`_fully_collapse` in solver_dispatch.jl
# a pair need not be adjacent, or even both original
# components (a partial fold's merged result can itself collapse
# further with a remaining raw component).

# The analytic convolution to use for `d` -- the fully collapsed single
# distribution `_fully_collapse` (solver_dispatch.jl) returns, or
# `nothing` when the fold gets stuck or when `d.method` is a
# `NumericSolver` requesting the numeric quadrature path.
function _maybe_analytic(d::Convolved)
    d.method isa NumericSolver && return nothing
    return _fully_collapse(d.components)
end

# Fraction of probability trimmed from each tail of an unbounded
# integration component when clamping an infinite quadrature window.
const _CONVOLVED_TAIL = 1.0e-8

# Quantile used only to pick a finite quadrature endpoint. Reconstructing
# the component from primal (AD-stripped) params via EpiAwareADTools'
# `primal_distribution` means `quantile` — and so `gamma_inc_inv` for a
# `Gamma` integration component — only ever sees plain `Float64`s. No AD
# backend differentiates through it, which is correct: the window choice
# carries no gradient (it is a fixed hyperparameter of the quadrature,
# like the node count). Live `Dual`/`TrackedReal` params must not reach
# `quantile`: Enzyme cannot push duals through
# `SpecialFunctions.gamma_inc_inv_qsmall` (`IllegalTypeAnalysisException`).
# `@noinline` so the call survives as a call site for the per-backend AD
# rules (the Enzyme `EnzymeRules` rule and the ChainRules
# `@non_differentiable` mark) to attach to; if it inlined, Enzyme would
# type-analyse `quantile`/`gamma_inc_inv` directly and abort.
#
# Wrapped in `float(...)`: `quantile` on a discrete distribution returns
# an `Int` for some families (`Poisson`) and a `Float64` for others
# (`Geometric`), so a caller that ternary-branches between this and an
# already-finite `Float64` bound (`_finite_window` below,
# `_difference_window`/`_product_mass_window` in Difference.jl/
# Product.jl) would otherwise infer a `Union{Int, Float64}` result —
# harmless for the continuous quadrature path (later arithmetic resolves
# it) but rejected outright by Enzyme's type analysis on the exact
# discrete lattice fold, the same class of union `_min2`/`_max2` guards
# against.
@noinline function _window_quantile(comp, p::Real)
    # A component without its own `quantile` method would reach
    # `Statistics.quantile(itr, p)` on a bare `quantile` call, so bracket the
    # quantile through `cdf` instead; otherwise invert through `quantile`,
    # rebuilding on primal parameters when the component has `params`.
    # A defective component's `cdf` levels off at its occurrence probability
    # `q`, so the quantile of the law conditional on occurrence is where the
    # `cdf` reaches `p * q`; without this the bracket never closes for large
    # `p`, and a `quantile` above the mass may throw.
    occ = primal(occurrence_probability(comp))
    pd = _primal_law(comp)
    T = _window_float(pd)
    level = _window_level(T, occ == 1 ? p : p * occ)
    _has_own_quantile(comp, p) ||
        return _window_bound(cdf_bracket_quantile(pd, level), p, T)
    q = try
        float(quantile(pd, level))
    catch e
        e isa DomainError ? NaN : rethrow()
    end
    return _window_bound(q, p, T)
end

# The primal law of a component, or the component itself when it names no
# parameters to rebuild from: a duck type is refused with an `ArgumentError`, and
# a `Distribution` with no `params` method fails inside `Distributions.params`.
function _primal_law(comp)
    return try
        primal_distribution(comp)
    catch e
        e isa ArgumentError ||
            e isa MethodError && e.f === Distributions.namedparams || rethrow()
        comp
    end
end

# The working float type of a quadrature window or panel break: the component's
# own `Float16`/`Float32` parameter type when it has one, so a `Float32` law
# gets `Float32` bounds, and `Float64` for everything else (a `Float64` law, a
# duck type with no parameters, `BigFloat`). The component here is primal, so
# an AD number never reaches the type.
_window_float(pd) = _small_float(float(safe_partype(pd)))
_small_float(::Type{T}) where {T <: Union{Float16, Float32}} = T
_small_float(::Type) = Float64

# `p` as a quantile level the window type `T` can hold. A level within half an
# epsilon of one rounds to one in `Float16`/`Float32`, where the quantile is the
# upper support bound (infinite for an unbounded law), so it is held just below.
_window_level(::Type{Float64}, p) = p
function _window_level(::Type{T}, p) where {T <: Union{Float16, Float32}}
    return T(min(p, 1 - eps(T) / 2))
end

# Whether `quantile(comp, p)` resolves to a method other than the generic
# `Statistics.quantile(itr, p)` fallback, which any duck type matches. The
# method lookup (`which`, about 20 microseconds) cannot run inside a generated
# function, so the answer is cached per type pair and refreshed when the world
# counter moves, so a `quantile` method defined later is still seen. The
# cached read is a few tens of nanoseconds and allocation free. Reads and
# writes of the cache take `_OWN_QUANTILE_LOCK`, so concurrent callers are
# safe. It is only called from `_window_quantile`, which every AD backend
# treats as non-differentiable (ChainRulesCore `@non_differentiable`, Enzyme
# `inactive`, Mooncake `@zero_derivative`), so no backend traces into it.
const _OWN_QUANTILE_CACHE = Dict{Tuple{DataType, DataType}, Tuple{UInt, Bool}}()
const _OWN_QUANTILE_LOCK = ReentrantLock()

function _has_own_quantile(comp, p)::Bool
    key = (typeof(comp), typeof(p))
    world = Base.tls_world_age()
    lock(_OWN_QUANTILE_LOCK)
    hit = try
        get(_OWN_QUANTILE_CACHE, key, nothing)
    finally
        unlock(_OWN_QUANTILE_LOCK)
    end
    hit !== nothing && hit[1] == world && return hit[2]
    own = parentmodule(which(quantile, Tuple{key[1], key[2]})) !== Statistics
    lock(_OWN_QUANTILE_LOCK)
    try
        _OWN_QUANTILE_CACHE[key] = (world, own)
    finally
        unlock(_OWN_QUANTILE_LOCK)
    end
    return own
end

# Finite window bound from a primal quantile `q` at probability `p`.
function _window_bound(q, p::Real, ::Type{T}) where {T}
    # `q` is primal and `T` is the window type, so a `Float32` law keeps
    # `Float32` bounds, and the sentinels below are held in the same type.
    isfinite(q) && return T(q)
    # An extreme parameter a sampler proposes during warm-up -- e.g. a
    # Gamma shape of `1e32` -- can push the inversion past what
    # `SpecialFunctions`/`StatsFuns` can compute, raising a `DomainError`
    # (not returning a non-finite value; the non-finite check above is
    # for a family whose `quantile` saturates instead of throwing). A
    # window/panel-break bound only needs to be finite and on the right
    # side of the distribution, not exact, so fall back to a very wide
    # but finite sentinel in the right tail direction instead of
    # propagating the failure. `_panel_breaks`'s own `lo < b < hi` filter
    # already excludes an out-of-window break correctly on its own; a
    # `_finite_window`-style caller gets a usable (if extreme) endpoint
    # instead of an unbounded or `NaN` one. Either way `pdf`/`cdf` stays
    # finite, so a sampler can reject the proposal on its own terms
    # instead of the chain ending outright.
    return p < 0.5 ? -_window_sentinel(T) : _window_sentinel(T)
end

# The wide finite sentinel in the window type: `1e100` where `Float64` holds
# it, and a value `Float32`/`Float16` can hold otherwise.
_window_sentinel(::Type{Float64}) = 1.0e100
_window_sentinel(::Type{Float32}) = 1.0f30
_window_sentinel(::Type{Float16}) = Float16(1.0e4)

# Composite window quantile for a `Convolved` component. A
# composite cannot round-trip through the generic `D(params...)` rebuild
# above, and its exact quantile is a numeric solve — but
# the window clamp only needs an effective-support bound. The sum of the
# per-component window quantiles at the same `p` over-covers either tail
# (union bound: if the sum lies beyond it, some component lies beyond
# its own `p`-quantile), so at most `length(components) *
# _CONVOLVED_TAIL` of mass is trimmed. This keeps the window cheap,
# extension-free and, like the generic method, a non-differentiated
# constant (`@noinline` so the per-backend AD rules attach to the call
# site).
@noinline function _window_quantile(d::Convolved, p::Real)
    return sum(c -> _window_quantile(c, p), d.components)
end

# Default `quantile_initial_guess`: sum of the component quantiles,
# exact when the components are degenerate and a good guess otherwise.
# A downstream package overrides this per type.
function quantile_initial_guess(d::Convolved, p::Real)
    _validate_quantile_p(p)
    return [sum(c -> float(quantile(c, p)), d.components)]
end

# Clamp an integration window to a finite range. Both the integrand's
# `f_C(t)` factor and (for the CDF) the transition of `F_R(x - t)` are
# negligible outside the integration component's effective support, so an
# infinite endpoint is replaced by an extreme quantile of `last_comp`.
# This lets the numeric path handle components unbounded on either side
# (e.g. Normal+Normal under a `NumericSolver`). The endpoint quantile is
# computed on AD-stripped params (`_window_quantile`) so the window stays
# a non-differentiated constant across every AD backend.
function _finite_window(last_comp, lower::Real, upper::Real)
    # The window type is `Float32`/`Float16` when both bounds are, else the
    # `Float64` quantile bound; `_window_cast` makes the ternaries infer one
    # type (the `+ 0.0` widens an `Int` bound).
    T = _small_float(promote_type(typeof(lower), typeof(upper)))
    lo = isfinite(lower) ? _window_cast(T, lower) :
        T(_window_quantile(last_comp, _CONVOLVED_TAIL))
    hi = isfinite(upper) ? _window_cast(T, upper) :
        T(_window_quantile(last_comp, 1 - _CONVOLVED_TAIL))
    return lo, hi
end

# A window bound `v` held in the window type `T`: widened by `+ 0.0` first so
# an `Int` bound becomes a float, then narrowed back for a `Float32`/`Float16`
# window (`_narrow` leaves any other type untouched).
@inline _window_cast(::Type{T}, v) where {T} = _narrow(T, v + 0.0)

# The discrete factor's own effective lattice window for a mixed
# discrete/continuous fold: its own support, with an unbounded
# end clamped at the `_CONVOLVED_TAIL` quantile -- the SAME clamp
# `_finite_window` above applies to an unbounded integration component,
# so the mixed fold trims at most the same ~1e-8 of mass (see
# `is_exact`'s tail-clamping note). Shared by the `Convolved`,
# `Difference` and `Product` mixed folds. `float(...)` on the
# already-finite branches matches `_window_quantile`'s own `float(...)`
# wrap, keeping the pair type-stable (the same union-avoidance as
# `_difference_window`).
function _mixed_discrete_window(D::UnivariateDistribution)
    dmin = minimum(D)
    dmax = maximum(D)
    lo = isfinite(dmin) ? float(dmin) :
        Float64(_window_quantile(D, _CONVOLVED_TAIL))
    hi = isfinite(dmax) ? float(dmax) :
        Float64(_window_quantile(D, 1 - _CONVOLVED_TAIL))
    return lo, hi
end

# Interior panel breaks for the quantile-panelled quadrature: the integration
# component's `_PANEL_PROBS` quantiles that fall
# strictly inside the primal window `(lo, hi)`, in increasing order
# (quantiles are monotone in `p`). Like the window clamp above, the
# breaks are quadrature hyperparameters — just *where* to split — so
# they are computed on AD-stripped params (`_window_quantile`) and stay
# non-differentiated constants across every AD backend.
@noinline function _panel_breaks(
        comp, lo::T, hi::T
    ) where {T <: Union{Float16, Float32, Float64}}
    # Sized once for every probability and shrunk to the interior count, so
    # the scalar quadrature allocates one small vector per call instead of
    # growing one `push!` at a time.
    breaks = Vector{T}(undef, length(_PANEL_PROBS))
    n = 0
    for p in _PANEL_PROBS
        b = T(_window_quantile(comp, p))
        if lo < b < hi
            n += 1
            @inbounds breaks[n] = b
        end
    end
    return resize!(breaks, n)
end

# Quantile-panelled scalar quadrature: integrate `f` over `[lo, hi]` by
# splitting the window at the integration component's quantile breaks
# and applying the `_PANEL_GL` rule per panel, so node density follows
# the component's mass even when a heavy tail stretches the window
#. The interior breaks are primal constants (see
# `_panel_breaks`); the outermost panels keep the live `lo`/`hi`
# endpoints, so gradient flow through the window bounds matches the old
# single-window rule. A window with no interior breaks (within one
# quantile band, or in a far tail) falls back to the single-window
# `_CONVOLVED_GL` rule unchanged.
function _panel_integrate(f::F, lo, hi, comp) where {F}
    T = _small_float(promote_type(typeof(primal(lo)), typeof(primal(hi))))
    lop, hip = T(primal(lo)), T(primal(hi))
    breaks = _panel_breaks(comp, lop, hip)
    isempty(breaks) && return gl_integrate(f, lo, hi)
    acc = gl_integrate(f, lo, first(breaks), _PANEL_GL)
    for i in 1:(length(breaks) - 1)
        acc += gl_integrate(f, breaks[i], breaks[i + 1], _PANEL_GL)
    end
    acc += gl_integrate(f, last(breaks), hi, _PANEL_GL)
    return acc
end

# `q` (an occurrence probability) as the working float type `T`: the mass a
# defective law's cdf saturates at. A plain `Float64` is converted to `T` so
# `Float32` routes keep one concrete type; an AD number (a defective
# parameter carrying a `Dual`) is kept as it is, so the gradient survives.
@inline _occ_as(::Type{T}, q::AbstractFloat) where {T <: AbstractFloat} = T(q)
@inline _occ_as(::Type{T}, q::Real) where {T} = q * one(T)

# Result type of the numeric quadrature at a point of type `T`: the Gauss
# nodes and weights are `Float64`, so a `Float16`/`Float32` point widens to
# `Float64`. The early returns (NaN, outside the support, empty window) use
# the same type so a numeric `cdf`/`pdf` infers one concrete type instead of
# `Union{Float32, Float64}`; a `Dual`/tracked point keeps its own type.
_quad_float(::Type{T}) where {T <: Real} = float(promote_type(T, Float64))

# Element type the scalar quadrature answers in: the `Float64` Gauss nodes and
# weights make every numeric result `Float64`, so a point and components that
# are all `Float16`/`Float32` get their result narrowed back to that type.
# Anything else (`Float64`, `Dual`, tracked reals, `BigFloat`) is unchanged.
_quad_eltype(d, z::Real) = float(promote_type(typeof(z), safe_partype(d)))
@inline _narrow(::Type{T}, v::Real) where {T <: Union{Float16, Float32}} = T(v)
@inline _narrow(::Type, v) = v

# ---------------------------------------------------------------------------
# Numeric convolution (AD-safe Gauss-Legendre dot product)
# ---------------------------------------------------------------------------

# Integrate the last component out against a function `kernel` of the
# remaining convolution `rest`. The "rest" distribution is itself a
# `Convolved` (or a single distribution) so both the CDF and PDF kernels
# fold recursively for more than two components.
# The one-element case is unwrapped rather than wrapped in a throwaway
# `Convolved`: `_numeric_pdf`/`_numeric_cdf` assume
# at least two components remain once quadrature is reached, an
# invariant a wrapped single component would violate.
_rest_distribution(c::Tuple{Any}, method) = c[1]
_rest_distribution(c::Tuple, method) = Convolved(c, method)

# Scalar min/max helpers, promoting to a common type first. Every
# continuous-only call site historically had `a` and `b` already the
# same type (Float64 bounds on both sides), so a bare `a < b ? a : b`
# was type-stable in practice; a discrete component's `minimum`/`maximum`
# is often `Int` (e.g. `minimum(Poisson) == 0`) while the other side is
# `Float64`, and without promotion the ternary infers a
# `Union{Int, Float64}` result. That union is harmless for the
# continuous numeric path (later arithmetic resolves it), but it reaches
# the differentiated closure on the exact discrete lattice fold and
# Enzyme's type analysis rejects unions outright
# (`IllegalTypeAnalysisException`), so promoting here — not deeper in
# the call chain — is what keeps every route AD-safe.
_min2(a, b) = ((pa, pb) = promote(a, b); pa < pb ? pa : pb)
_max2(a, b) = ((pa, pb) = promote(a, b); pa > pb ? pa : pb)

# ---------------------------------------------------------------------------
# Route selection: numeric quadrature vs the exact discrete lattice fold
# ---------------------------------------------------------------------------
#
# Dispatch on the `Discrete` type parameter (not a runtime `if`) selects
# the exact lattice fold (`_convolved_lattice_pdf`/`_convolved_lattice_cdf`,
# defined below) for an all-discrete-integer combination, and numeric
# quadrature otherwise. `is_exact` in `src/interface.jl` keys off the SAME
# `_exact_discrete_route` predicate these dispatch on, so a discrete
# combination's reported exactness cannot drift from the route actually
# executed.
_pdf_route(d::Convolved, x::Real) = _numeric_pdf(d, x)
_pdf_route(d::_DiscreteConvolved, x::Real) =
    _convolved_lattice_pdf(d, x)
_cdf_route(d::Convolved, x::Real) = _numeric_cdf(d, x)
_cdf_route(d::_DiscreteConvolved, x::Real) =
    _convolved_lattice_cdf(d, x)

# Mixed discrete/continuous route: `_convolved_mixed_pdf`/
# `_convolved_mixed_cdf` (defined below, after the exact discrete
# lattice fold) dispatch further on the `_mixed_slot` trait, falling
# back to plain quadrature (`Nothing` method) for an all-continuous
# pair. `_MixedableConvolved` is more specific than the bare `Convolved`
# method above, so it wins for any two-component `Continuous`-typed
# pair without changing which method a 3+-component or all-discrete
# `Convolved` resolves to.
function _pdf_route(d::_MixedableConvolved, x::Real)
    return _convolved_mixed_pdf(
        _mixed_slot(
            _component_support(typeof(d.components[1])),
            _component_support(typeof(d.components[2]))
        ), d, x
    )
end
function _cdf_route(d::_MixedableConvolved, x::Real)
    return _convolved_mixed_cdf(
        _mixed_slot(
            _component_support(typeof(d.components[1])),
            _component_support(typeof(d.components[2]))
        ), d, x
    )
end

function _pdf_route(d::Convolved, x::AbstractVector{<:Real})
    return _convolved_numeric_pdf_batched(d, x)
end
function _pdf_route(d::_DiscreteConvolved, x::AbstractVector{<:Real})
    return map(xi -> _convolved_lattice_pdf(d, xi), x)
end
# An all-continuous pair (`_mixed_slot === nothing`) keeps the shared
# composite-panel batch (`_convolved_numeric_pdf_batched`) rather than
# falling back to a per-point loop -- only a genuinely mixed pair pays
# the per-point lattice-sum cost, mirroring `_DiscreteConvolved`'s own
# per-point vector route above.
function _pdf_route(d::_MixedableConvolved, x::AbstractVector{<:Real})
    slot = _mixed_slot(
        _component_support(typeof(d.components[1])),
        _component_support(typeof(d.components[2]))
    )
    return _convolved_mixed_pdf_batched(slot, d, x)
end
function _convolved_mixed_pdf_batched(
        ::Nothing, d::Convolved, x::AbstractVector{<:Real}
    )
    return _convolved_numeric_pdf_batched(d, x)
end
function _convolved_mixed_pdf_batched(
        slot, d::Convolved, x::AbstractVector{<:Real}
    )
    return map(xi -> _convolved_mixed_pdf(slot, d, xi), x)
end
function _cdf_route(d::Convolved, x::AbstractVector{<:Real})
    return _convolved_numeric_cdf_batched(d, x)
end
function _cdf_route(d::_DiscreteConvolved, x::AbstractVector{<:Real})
    return map(xi -> _convolved_lattice_cdf(d, xi), x)
end
function _cdf_route(d::_MixedableConvolved, x::AbstractVector{<:Real})
    slot = _mixed_slot(
        _component_support(typeof(d.components[1])),
        _component_support(typeof(d.components[2]))
    )
    return _convolved_mixed_cdf_batched(slot, d, x)
end
function _convolved_mixed_cdf_batched(
        ::Nothing, d::Convolved, x::AbstractVector{<:Real}
    )
    return _convolved_numeric_cdf_batched(d, x)
end
function _convolved_mixed_cdf_batched(
        slot, d::Convolved, x::AbstractVector{<:Real}
    )
    return map(xi -> _convolved_mixed_cdf(slot, d, xi), x)
end

# Recursion bases / steps for the two kernels. For a single (degenerate)
# component the kernel is just that component's CDF/PDF; for a nested
# `Convolved` it recurses through its own route, so a nested discrete
# `rest` folds exactly (lattice) rather than through quadrature.
_convolution_cdf(d, x::Real) = cdf_ad_safe(d, x)
_convolution_cdf(d::Convolved, x::Real) = _cdf_route(d, x)

_convolution_pdf(d, x::Real) = pdf(d, x)
_convolution_pdf(d::Convolved, x::Real) = _pdf_route(d, x)

# Per-point window of the lattice fold: the integration component's support intersected with the range
# where `x - t` lands in the support of `rest`, then clamped finite.
# Returns a degenerate `(lower, lower)` window when it is empty.
function _pdf_point_window(last_comp, rest, x::Real)
    T = _point_window_float(last_comp, rest, x)
    lower = _narrow(T, _max2(minimum(last_comp), x - maximum(rest)))
    upper = _narrow(T, _min2(maximum(last_comp), x - minimum(rest)))
    upper <= lower && return (_window_cast(T, lower), _window_cast(T, lower))
    return _finite_window(last_comp, lower, upper)
end

# The window type at the point `x`: `Float32`/`Float16` only when `x` and both
# integration components' parameters are, else `Float64` (which `_narrow`
# leaves untouched, as it does a `Dual` or tracked real).
function _point_window_float(last_comp, rest, x)
    P = promote_type(typeof(x), safe_partype(last_comp), safe_partype(rest))
    return _small_float(float(P))
end

# Zero for the empty `saturated` branch, typed as `cdf_ad_safe` itself
# returns so both branches infer one type for `Float32` input. When
# inference gives no concrete type (a duck component whose `cdf` return type
# depends on its input), use the quadrature float type instead.
@inline function _empty_cdf_zero(comp, cut, x)
    T = Base.promote_op(cdf_ad_safe, typeof(comp), typeof(cut))
    return isconcretetype(T) ? zero(T) : zero(_quad_float(typeof(x)))
end

# ---------------------------------------------------------------------------
# Exact discrete lattice convolution
# ---------------------------------------------------------------------------
#
# Only reachable for a `_DiscreteConvolved` (every component
# integer-lattice discrete; see `_components_support`/`_exact_discrete_route`
# in `src/interface.jl`), via the route dispatch above. Replaces the
# quadrature integral with an exact sum over the same window the
# quadrature path uses, so no accuracy is traded away.

# Exact discrete convolution mass:
#   f_X(x) = Σ_t f_R(x - t) f_C(t)
# over the integer lattice points t of the integration component C, on
# the SAME window the quadrature path uses (`_pdf_point_window`): C's
# support intersected with the range where x - t lands in R's support.
# With every component non-negative that window is finite and the fold
# is exact; a component unbounded BELOW has its window clamped at the
# `_CONVOLVED_TAIL` quantile, trimming at most ~1e-8 of mass, exactly as
# on the quadrature path (this does not affect `is_exact` — see its
# docstring).
function _convolved_lattice_pdf(d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    insupport(d, x) || return zero(float(typeof(x)))

    last_comp = d.components[end]
    rest = _rest_distribution(d.components[1:(end - 1)], d.method)

    t0, t1 = _lattice_range(_pdf_point_window(last_comp, rest, x)...)
    t1 < t0 && return zero(float(typeof(x)))

    return _lattice_sum(
        t -> _convolution_pdf(rest, x - t) * pdf_ad_safe(last_comp, t),
        t0, t1
    )
end

# Exact discrete convolution CDF, keeping the quadrature path's
# decomposition:
#   F_X(x) = F_C(cut) + Σ_{cut < t <= upper} F_R(x - t) f_C(t),
# cut = x - max(R) (F_R is exactly 1 at or below it) and
# upper = min(max(C), x - min(R)) (F_R is exactly 0 strictly above it;
# t = upper itself contributes f_R(min R) and is kept). The cut is
# INCLUSIVE in `F_C(cut)`, so the fold starts strictly above it —
# unlike the continuous path, where that single point has measure zero.
function _convolved_lattice_cdf(d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    x < minimum(d) && return zero(float(typeof(x)))
    x >= maximum(d) &&
        return _occ_as(float(typeof(x)), occurrence_probability(d))

    last_comp = d.components[end]
    rest = _rest_distribution(d.components[1:(end - 1)], d.method)

    cmin = minimum(last_comp)
    cut = x - maximum(rest)
    upper = _min2(maximum(last_comp), x - minimum(rest))
    # The empty branch's zero takes the type `cdf_ad_safe` itself returns,
    # so the two branches infer one type for `Float32` input.
    saturated = cut > cmin ? cdf_ad_safe(last_comp, cut) :
        _empty_cdf_zero(last_comp, cut, x)
    saturated *= _occ_as(typeof(saturated), occurrence_probability(rest))
    lower, upper = _finite_window(last_comp, _max2(cmin, cut), upper)

    t0, t1 = cut > cmin ? _lattice_range_above(cut, upper) :
        _lattice_range(lower, upper)
    t1 < t0 && return clamp(saturated, zero(saturated), one(saturated))

    result = saturated + _lattice_sum(
        t -> _convolution_cdf(rest, x - t) * pdf_ad_safe(last_comp, t),
        t0, t1
    )
    return clamp(result, zero(result), one(result))
end

# ---------------------------------------------------------------------------
# Mixed discrete/continuous fold
# ---------------------------------------------------------------------------
#
# Only reachable for a `_MixedableConvolved` whose `_mixed_slot` resolves
# to `Val(1)`/`Val(2)` (exactly one of the two components is
# integer-lattice discrete; see `_has_mixed_fold` above). Addition
# commutes, so `Z = X + Y` folds the same way regardless of which slot
# the discrete factor sits in: writing its pmf as a lattice of point
# masses and substituting into the convolution integral collapses it to
# an exact sum over that lattice,
#   f_Z(z) = Σ_k P(D = k) f_C(z - k),   F_Z(z) = Σ_k P(D = k) F_C(z - k),
# evaluated on D's own effective window (`_mixed_discrete_window`,
# tail-clamped exactly as an unbounded integration component is on the
# all-discrete fold above). No continuous quadrature error survives: C's
# density/CDF is evaluated pointwise, not integrated, so this is exact
# in the same sense the all-discrete fold is (see `is_exact`).

# The mixed fold's early return at the support ends. Strictly outside
# the support the density is zero. AT an endpoint it depends on the
# non-lattice component `C`: a continuous `C` puts no mass on a point,
# so its density there is reported as zero exactly as the quadrature
# routes do; a discrete `C` off the integer lattice (typed `Continuous`
# by `_component_support` but a genuine `DiscreteUnivariateDistribution`,
# e.g. a `DiscreteNonParametric` on a fractional grid) carries an atom
# at each end of its support, which the fold must evaluate rather than
# drop. The CDF twins below return zero only strictly below the
# support for the same reason. Shared with the `Difference` and
# `Product` mixed folds.
function _mixed_pdf_outside(d, x::Real, C)
    (x < minimum(d) || x > maximum(d)) && return true
    C isa DiscreteUnivariateDistribution && return false
    return x == minimum(d) || x == maximum(d)
end

# Whether `y` lies inside the support of the non-lattice component `C`,
# on primal values: the support ends are hyperparameters of the fold,
# not differentiated quantities.
function _within_support(C, y)
    yp = Float64(primal(y))
    return Float64(primal(minimum(C))) <= yp <= Float64(primal(maximum(C)))
end

# The sub-range of the lattice window `t0:t1` whose points `inside`
# admits. Every mixed fold maps the lattice point to `C`'s argument
# monotonically, so the admitted points are contiguous and the two
# scans from the ends find them. The fold sums only over these: a
# density evaluated outside its own support is zero, but reverse-mode
# backends propagate a `NaN` gradient through it (a `Gamma` shape
# derivative below zero, say), so those terms must not reach the sum at
# all rather than contribute a zero.
function _restrict_to_support(inside::F, t0::Int, t1::Int) where {F}
    lo = t0
    while lo <= t1 && !inside(lo)
        lo += 1
    end
    hi = t1
    while hi >= lo && !inside(hi)
        hi -= 1
    end
    return lo, hi
end

function _convolved_mixed_pdf(::Val{1}, d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    D, C = d.components
    _mixed_pdf_outside(d, x, C) && return zero(float(typeof(x)))
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    t0, t1 = _restrict_to_support(k -> _within_support(C, x - k), t0, t1)
    t1 < t0 && return zero(float(typeof(x)))
    return _lattice_sum(
        k -> pdf_ad_safe(D, k) * pdf_ad_safe(C, x - k), t0, t1
    )
end
function _convolved_mixed_pdf(::Val{2}, d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    C, D = d.components
    _mixed_pdf_outside(d, x, C) && return zero(float(typeof(x)))
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    t0, t1 = _restrict_to_support(k -> _within_support(C, x - k), t0, t1)
    t1 < t0 && return zero(float(typeof(x)))
    return _lattice_sum(
        k -> pdf_ad_safe(D, k) * pdf_ad_safe(C, x - k), t0, t1
    )
end
_convolved_mixed_pdf(::Nothing, d::Convolved, x::Real) =
    _numeric_pdf(d, x)

function _convolved_mixed_cdf(::Val{1}, d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    x < minimum(d) && return zero(float(typeof(x)))
    x >= maximum(d) &&
        return _occ_as(float(typeof(x)), occurrence_probability(d))
    D, C = d.components
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    t1 < t0 && return zero(float(typeof(x)))
    result = _lattice_sum(
        k -> pdf_ad_safe(D, k) * cdf_ad_safe(C, x - k), t0, t1
    )
    return clamp(result, zero(result), one(result))
end
function _convolved_mixed_cdf(::Val{2}, d::Convolved, x::Real)
    isnan(x) && return convert(float(typeof(x)), NaN)
    x < minimum(d) && return zero(float(typeof(x)))
    x >= maximum(d) &&
        return _occ_as(float(typeof(x)), occurrence_probability(d))
    C, D = d.components
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    t1 < t0 && return zero(float(typeof(x)))
    result = _lattice_sum(
        k -> pdf_ad_safe(D, k) * cdf_ad_safe(C, x - k), t0, t1
    )
    return clamp(result, zero(result), one(result))
end
_convolved_mixed_cdf(::Nothing, d::Convolved, x::Real) =
    _numeric_cdf(d, x)

# ---------------------------------------------------------------------------
# Single-component fix: `Convolved((X,); method = NumericSolver())`
# ---------------------------------------------------------------------------
#
# `convolved(...)` always builds two or more components, but `Convolved`
# itself is public and its inner constructor permits one — reachable
# directly, bypassing `convolved`'s check. Under the default
# `AnalyticalSolver`, `_fully_collapse` already short-circuits a
# one-tuple to its single component, so `_maybe_analytic` never falls
# through to the numeric/lattice routes for that case. Under
# `NumericSolver`, `_maybe_analytic` always returns `nothing`, and the
# general fold's `_rest_distribution(d.components[1:(end - 1)])` then
# receives an EMPTY tuple and throws from `Convolved(())`
# ("Convolved needs at least one component"), so a single component is
# answered directly here.
_numeric_pdf(d::_SingleConvolved, x::Real) = pdf(d.components[1], x)
_numeric_cdf(d::_SingleConvolved, x::Real) = cdf(d.components[1], x)
function _convolved_numeric_pdf_batched(
        d::_SingleConvolved, x::AbstractVector{<:Real}
    )
    return map(xi -> pdf(d.components[1], xi), x)
end
function _convolved_numeric_cdf_batched(
        d::_SingleConvolved, x::AbstractVector{<:Real}
    )
    return map(xi -> cdf(d.components[1], xi), x)
end
_convolved_lattice_pdf(d::_SingleConvolved, x::Real) = pdf(d.components[1], x)
_convolved_lattice_cdf(d::_SingleConvolved, x::Real) = cdf(d.components[1], x)

# ---------------------------------------------------------------------------
# CDF / logcdf / pdf / logpdf
# ---------------------------------------------------------------------------

@doc "

Compute the cumulative distribution function.

Routes through [`convolved_cdf`](@ref) analytical
fast path where a component pair collapses (`d1 + d2` names a
distribution) or a component-specific method exists, otherwise AD-safe
numeric quadrature. Any number of components is handled uniformly --
there is no separate two-component-only path.

See also: [`logcdf`](@ref)
"
function cdf(d::Convolved, x::Real)
    return convolved_cdf(d, d.components, x, d.method)
end

@doc "

Compute the log cumulative distribution function.

See also: [`cdf`](@ref)
"
function logcdf(d::Convolved, x::Real)
    return convolved_logcdf(d, d.components, x, d.method)
end

@doc "

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never
occurs as the event `X = Inf`, so `ccdf(d, Inf)` is
`1 - occurrence_probability(d)` and not zero; the survival conditional on
occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See
[`occurrence_probability`](@ref).

See also: [`cdf`](@ref)
"
function ccdf(d::Convolved, x::Real)
    return convolved_ccdf(d, d.components, x, d.method)
end

function logccdf(d::Convolved, x::Real)
    return convolved_logccdf(d, d.components, x, d.method)
end

@doc "

Compute the probability density function.

Routes through [`convolved_pdf`](@ref) analytical
fast path where one applies, otherwise the AD-safe numeric density
convolution ``f_X(x) = \\int f_R(x - t) f_C(t) \\, dt``. Any number of
components is handled uniformly.

See also: [`logpdf`](@ref)
"
function pdf(d::Convolved, x::Real)
    return convolved_pdf(d, d.components, x, d.method)
end

@doc "

Compute the log probability density function.

See also: [`pdf`](@ref), [`logcdf`](@ref)
"
function logpdf(d::Convolved, x::Real)
    return convolved_logpdf(d, d.components, x, d.method)
end

@doc "

Compute the quantile (inverse CDF) of the convolution.

Routes through [`convolved_quantile`](@ref) exact
where the components collapse to a named distribution (e.g.
`Normal`+`Normal`, equal-scale `Gamma`, equal-rate `Exponential`). A
fold that gets stuck falls back to the numeric quantile in
`src/quantile.jl`, for any number of components. A `Discrete`-typed
convolution instead returns an exact lattice point from an upward
summation scan.

See also: [`cdf`](@ref)
"
function quantile(d::Convolved, p::Real)
    _validate_quantile_p(p)
    return convolved_quantile(d, d.components, p, d.method)
end

# Exact lattice quantile, more specific than the method above so it
# wins for a `Discrete`-typed convolution. `minimum(d)` is finite for every
# ordinary discrete component, but not for one unbounded below (e.g. a
# `Skellam` component); an interior `p` then has no lattice point to
# start the scan from and falls back to the method above via `invoke`.
# `p == 0`/`p == 1` stay exact either way (`_lattice_quantile` returns
# the bound itself).
function quantile(d::_DiscreteConvolved, p::Real)
    boundary = p == 0 || p == 1
    (boundary || isfinite(minimum(d))) && return _lattice_quantile(d, p)
    return invoke(quantile, Tuple{Convolved, Real}, d, p)
end

# ---------------------------------------------------------------------------
# Batched cdf / logpdf: a single quadrature solve for a vector of points
# ---------------------------------------------------------------------------

@doc "

Compute the CDF for a vector of evaluation points, analytically where
[`convolved_cdf`](@ref) has an exact route, otherwise in one batched
composite-quadrature pass.

Each numeric point is integrated over the same window the scalar path
picks, on a shared panel grid whose nodes and integration-component
density are evaluated once and reused across points, plus small
per-point end-correction integrals. Batched and scalar numeric results
therefore agree to well within ~1e-8 (typically near machine precision)
for batches spanning up to ~40x point ranges; extreme spans (100x and
beyond) stay within ~1e-6. See the FAQ.

See also: [`cdf`](@ref)
"
function cdf(d::Convolved, x::AbstractVector{<:Real})
    return convolved_cdf(d, d.components, x, d.method)
end

# Element type of a batched numeric result. `eltype(d)` stays `Float64` for a
# `Float32` law, so a `Float32` point and `Float32` parameters are read from
# the parameter type instead; anything else keeps the promotion with `eltype(d)`
# (AD numbers are promoted in later, from the quadrature result).
function _batched_eltype(d, x)
    T = promote_type(eltype(x), float(eltype(d)))
    S = _small_float(float(promote_type(eltype(x), safe_partype(d))))
    return S === Float64 ? T : S
end

# Batched numeric quadrature: the components' mesh points are found once and
# shared by every point, and each point is then integrated as in the scalar
# method.
function _convolved_numeric_cdf_batched(d::Convolved, x::AbstractVector{<:Real})
    T = _batched_eltype(d, x)
    points = _law_points(d, T)
    return map(xi -> _numeric_cdf(d, T(xi), points), x)
end

function _convolved_numeric_pdf_batched(d::Convolved, x::AbstractVector{<:Real})
    T = _batched_eltype(d, x)
    points = _law_points(d, T)
    return map(xi -> _numeric_pdf(d, T(xi), points), x)
end

@doc "

Compute densities for a vector of points (see the batched [`cdf`](@ref)
method for the analytic-vs-numeric routing).

See also: [`pdf`](@ref)
"
function pdf(d::Convolved, x::AbstractVector{<:Real})
    return convolved_pdf(d, d.components, x, d.method)
end

@doc "

Compute log densities for a vector of points, analytically where
[`convolved_logpdf`](@ref) has an exact route, otherwise as the log of
the batched PDF solve.

Each numeric point is integrated over the same window the scalar path
picks (shared composite panels plus per-point end corrections), so
batched and scalar numeric log densities agree to well within ~1e-8
even for wide batches (typically near machine precision; extreme
100x-plus point spans stay within ~1e-6).

See also: [`logpdf`](@ref), [`pdf`](@ref)
"
function logpdf(d::Convolved, x::AbstractVector{<:Real})
    return convolved_logpdf(d, d.components, x, d.method)
end

# Batched numeric logpdf: log of the shared composite-quadrature pdf
# batch (or, for a discrete-typed `d`, the exact lattice pmf batch via
# `_pdf_route`), promoted with its result type since
# `eltype(d)` misses AD tracers on the component parameters. Also
# the `NumericSolver` arm of the vector-`x` `convolved_logpdf` skeleton
# (solver_dispatch.jl).
function _batched_numeric_logpdf(d::Convolved, x::AbstractVector{<:Real})
    pdfs = _pdf_route(d, x)
    T = promote_type(eltype(x), float(eltype(d)), eltype(pdfs))
    # A plain loop with `d` passed to a helper, not a `map` closure that would
    # capture `d` (whose solver payload holds constant node arrays) next to
    # the differentiated parameters.
    out = Vector{T}(undef, length(x))
    for i in eachindex(x)
        out[i] = _logpdf_point(d, x[i], pdfs[i], T)
    end
    return out
end

function _logpdf_point(d, xi, p, ::Type{T}) where {T}
    insupport(d, xi) || return T(-Inf)
    return p <= 0 ? T(-Inf) : T(log(p))
end
