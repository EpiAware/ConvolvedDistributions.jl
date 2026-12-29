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
every component is on the integer lattice (discrete
by [`support_kind`](@ref)), `Convolved` is itself `Discrete` and its
density/CDF are computed by an exact fold over the integer lattice
instead of quadrature (see [`is_exact`](@ref)). Otherwise it is
`Continuous`. The lattice fold costs `O(window)` lattice
points per evaluation (and multiplies across nested components), so
evaluating at a very large point is correspondingly expensive; no cap is
imposed.

A duck-typed component is taken as continuous unless its `Base.eltype` is
an `Integer` type or it has a method of [`support_kind`](@ref), so a discrete
one must define one of the two to reach the exact fold.
Without it the leaf is integrated by quadrature over a comb of point
masses and the answer is wrong with no error.

Counts beside other components are summed over: the density or CDF is
that of the sum of the other components, averaged over the values of the
sum of the counts. A duck-typed count beside a continuous component throws
an `ArgumentError`.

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

A closed form that needs two parameters to be equal has the right value and
gradient when they are separate and happen to agree, but not the right second
derivatives. A Laplace approximation meets this if the best fit has the two
exactly equal. Pass `method = NumericSolver()` and differentiate with
ForwardDiff there, or move one parameter by a small amount such as `1e-5`.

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

const _SingleConvolved = Convolved{<:Tuple{UnivariateDistribution}}

@doc "

Create the distribution of a sum of independent delays (a convolution).

Accepts either two or more positional component distributions, or a
single vector/tuple of components.

A `Dirac` component is a delay of fixed length, which may be a parameter to
fit. It moves the sum of the others, so the result is that sum plus the fixed
length.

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
  or a method of [`support_kind`](@ref) to reach the exact lattice route.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the default)
  or [`NumericSolver`](@ref). `NumericSolver` forces numeric quadrature
  even when an analytic convolution is available.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Convolved`](@ref) distribution of the sum of the components. With a
  `Dirac` beside a continuous component it is the law of the others plus a
  number, and with every component a `Dirac` it is a `Dirac`.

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
round(cdf(dn, 2.0); digits = 10)

# A step of fixed length moves the rest
moved = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5), Dirac(2.5))
cdf(moved, 7.5) == cdf_at_5

# output

true
```

# See also
- [`Convolved`](@ref): The distribution type
- [`evaluation_path`](@ref): Check the route without asserting it.
"
function convolved(
        components::AbstractVector;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    return convolved(Tuple(components); method = method, strict = strict)
end

function convolved(
        c1, c2, rest...;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    return convolved((c1, c2, rest...); method = method, strict = strict)
end

function convolved(
        components::Tuple;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    length(components) >= 2 ||
        throw(ArgumentError("convolved needs at least two components"))
    fixed, rest = _split_fixed(map(_as_table, components))
    isempty(fixed) && return _checked_sum(rest, method, strict)
    shift = _over_parts(+, c -> c.value, fixed)
    isempty(rest) && return Dirac(shift)
    _check_components(rest)
    length(rest) == 1 && return _moved_by(only(rest), shift)
    return _checked_sum(rest, method, strict) + shift
end
_moved_by(d::UnivariateDistribution, shift) = d + shift
_moved_by(d, shift) = throw(
    ArgumentError(
        "convolved can add a fixed step to a `UnivariateDistribution`, and " *
            "a $(typeof(d)) is not one"
    )
)
function _checked_sum(components, method, strict)
    d = Convolved(components; method = method)
    _check_route(d, strict)
    return d
end

# The `Dirac` components, which only move the others, and the rest. Beside
# discrete components alone they are left in, as rounding can put a point of a
# shifted law beside its atom.
function _split_fixed(components)
    rest = _not_fixed(components...)
    !isempty(rest) && all(_is_discrete_leaf, rest) && return (), components
    return _only_fixed(components...), rest
end
_only_fixed() = ()
_only_fixed(c, others...) = _only_fixed(others...)
_only_fixed(c::Dirac, others...) = (c, _only_fixed(others...)...)
_not_fixed() = ()
_not_fixed(c, others...) = (c, _not_fixed(others...)...)
_not_fixed(::Dirac, others...) = _not_fixed(others...)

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
    remaining = _sum_terms(d.components...)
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
  method     = AnalyticalSolver()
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

minimum(d::Convolved) = _over_parts(+, _lower, d.components)
maximum(d::Convolved) = _over_parts(+, _upper, d.components)

function insupport(d::Convolved, x::Real)
    return _on_lattice(d, x) && minimum(d) <= x <= maximum(d)
end

function Base.rand(rng::AbstractRNG, d::Convolved)
    return _over_parts(+, c -> rand(rng, c), d.components)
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
mean(d::Convolved) = _over_parts(+, _component_mean, d.components)

@doc "

Variance of the convolution: the exact sum of the component variances.

Independence makes the variance additive, ``\\sum_i \\mathrm{Var}[X_i]``. As
for [`mean`](@ref), each component must provide an analytic `var` or the call
errors.

See also: [`mean`](@ref), [`std`](@ref)
"
var(d::Convolved) = _over_parts(+, _component_var, d.components)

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
# (`Geometric`), and Enzyme rejects the union a caller would infer.
@noinline function _window_quantile(comp, p::Real)
    # Rebuilt on primal parameters when the component has `params`.
    # A defective component's `cdf` levels off at its occurrence probability
    # `q`, so the quantile of the law conditional on occurrence is where the
    # `cdf` reaches `p * q`; without this the bracket never closes for large
    # `p`, and a `quantile` above the mass may throw.
    occ = primal(occurrence_probability(comp))
    pd = _primal_law(comp)
    T = _window_float(pd)
    level = _window_level(T, occ == 1 ? p : p * occ)
    _asks_quantile(comp) ||
        return _window_bound(cdf_bracket_quantile(pd, level), p, T)
    # That of a `Beta` never returns for a parameter that is `NaN`.
    q = try
        _has_nan(pd) ? NaN : _float_quantile(pd, level)
    catch e
        e isa DomainError ? NaN : rethrow()
    end
    return _window_bound(q, p, T)
end

_has_nan(x::Real) = isnan(x)
_has_nan(d::UnivariateDistribution) =
    parentmodule(typeof(d)) === Distributions && any(_has_nan, params(d))
_has_nan(d::UnivariateMixture) = any(_has_nan, Distributions.components(d))
_has_nan(d::Distributions.Truncated) = _has_nan(d.untruncated)
_has_nan(_) = false

_float_quantile(d, p) = float(quantile(d, p))
# `Distributions` rounds the ends of a truncated count to `Int`, which an open
# upper end refuses, and has the root finder below for a truncated mixture.
function _float_quantile(
        d::Union{
            Distributions.Truncated{<:Any, Discrete},
            Distributions.Truncated{<:UnivariateMixture{Continuous}},
        }, p
    )
    x = _float_quantile(d.untruncated, d.lcdf + p * d.tp)
    return clamp(x, float(minimum(d)), float(maximum(d)))
end

# The primal law of a component, or the component itself when it names no
# parameters to rebuild from: a duck type is refused with an `ArgumentError`,
# and a `Distribution` with no `params` fails inside `Distributions.params`.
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

# Whether to ask a law for its quantiles rather than search its `cdf`. Those of
# Distributions.jl have a method of their own, if any law inside them does. Any
# other type is searched, unless it has no `cdf`: a missing `quantile` method
# cannot be seen by dispatch, as `Statistics.quantile` accepts anything.
_asks_quantile(d) = !hasmethod(cdf, Tuple{typeof(d), Float64})
_asks_quantile(d::UnivariateDistribution) =
    parentmodule(typeof(d)) === Distributions
_asks_quantile(d::Distributions.Truncated) = _asks_quantile(d.untruncated)
_asks_quantile(d::Distributions.Censored) = _asks_quantile(d.uncensored)
_asks_quantile(d::Distributions.AffineDistribution) = _asks_quantile(d.ρ)
_asks_quantile(d::UnivariateMixture) =
    all(_asks_quantile, Distributions.components(d))
# Distributions.jl has no quantile of a mixture of counts.
_asks_quantile(::UnivariateMixture{Discrete}) = false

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
    # propagating the failure. Either way `pdf`/`cdf` stays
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
    return _over_parts(+, c -> _window_quantile(c, p), d.components)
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
    for point in panel_points(_primal_law(comp), _PANEL_PROBS)
        b = T(point)
        if lo < b < hi
            n += 1
            @inbounds breaks[n] = b
        end
    end
    return resize!(breaks, n)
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

# Scalar min/max helpers. The arguments are promoted first, as the end of a
# discrete component is often an `Int`, and Enzyme refuses the union the ternary
# would then return. Values alone are compared, as `<` on ForwardDiff numbers
# goes on to their derivatives; where they are equal the second is returned.
_min2(a, b) = ((pa, pb) = promote(a, b); primal(pa) < primal(pb) ? pa : pb)
_max2(a, b) = ((pa, pb) = promote(a, b); primal(pa) > primal(pb) ? pa : pb)

# ---------------------------------------------------------------------------
# Route selection: numeric quadrature vs the exact fold over a count
# ---------------------------------------------------------------------------
#
# `_mixed_slot` decides which, and `is_exact` asks the same question
# (`_exact_discrete_route` in interface.jl), so what it reports is what runs.
_pdf_route(d::Convolved, x::Real) = _mixed_pdf(_mixed_slot(d), d, x)
_cdf_route(d::Convolved, x::Real) = _mixed_cdf(_mixed_slot(d), d, x)

# An all-continuous sum is one quadrature batch. A count is folded point by
# point.
function _pdf_route(d::Convolved, x::AbstractVector{<:Real})
    _mixed_slot(d) === nothing && return _convolved_numeric_pdf_batched(d, x)
    return map(xi -> _pdf_route(d, xi), x)
end
function _cdf_route(d::Convolved, x::AbstractVector{<:Real})
    _mixed_slot(d) === nothing && return _convolved_numeric_cdf_batched(d, x)
    return map(xi -> _cdf_route(d, xi), x)
end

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
_survives(::_SingleConvolved) = true
_ccdf_route(d::_SingleConvolved, x::Real) = ccdf(d.components[1], x)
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
    return _answer(convolved_cdf, d, x)
end

@doc "

Compute the log cumulative distribution function.

See also: [`cdf`](@ref)
"
function logcdf(d::Convolved, x::Real)
    return _answer(convolved_logcdf, d, x)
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
    return _answer(convolved_ccdf, d, x)
end

function logccdf(d::Convolved, x::Real)
    return _answer(convolved_logccdf, d, x)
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
    return _answer(convolved_pdf, d, x)
end

@doc "

Compute the log probability density function.

See also: [`pdf`](@ref), [`logcdf`](@ref)
"
function logpdf(d::Convolved, x::Real)
    return _answer(convolved_logpdf, d, x)
end

@doc "

Compute the quantile (inverse CDF) of the convolution.

Routes through [`convolved_quantile`](@ref) exact
where the components collapse to a named distribution (e.g.
`Normal`+`Normal`, equal-scale `Gamma`, equal-rate `Exponential`). A
fold that gets stuck inverts its `cdf` with
[`cdf_bracket_quantile`](@ref), for any number of components. A
`Discrete`-typed convolution has an integer quantile.

See also: [`cdf`](@ref)
"
function quantile(d::Convolved, p::Real)
    return _replayed(_direct_quantile, d, p, convolved_quantile)
end

# ---------------------------------------------------------------------------
# Batched cdf / logpdf: a single quadrature solve for a vector of points
# ---------------------------------------------------------------------------

@doc "

Compute the CDF for a vector of evaluation points, analytically where
[`convolved_cdf`](@ref) has an exact route, otherwise by quadrature.

Each numeric point is integrated as in the scalar method. The components'
quantiles, which place the quadrature panels, are found once for the batch.

See also: [`cdf`](@ref)
"
function cdf(d::Convolved, x::AbstractVector{<:Real})
    return _answer(convolved_cdf, d, x)
end

# `f(d, x, rest...)` at each of `xs`. A loop, as strict Enzyme refuses a closure
# over a law that holds constant arrays next to live parameters, as a mixture
# does with its weights.
function _at_each(f::F, d, xs, rest...) where {F}
    isempty(xs) && return map(x -> f(d, x, rest...), xs)
    first_value = f(d, first(xs), rest...)
    out = similar(xs, typeof(first_value))
    for (i, x) in zip(eachindex(out), xs)
        out[i] = i == firstindex(out) ? first_value : f(d, x, rest...)
    end
    return out
end

# A batch where a law has no way of its own to share work between points.
# `Distributions` has a deprecated method for it, which strict Enzyme refuses
# for a law that holds an array.
for f in (:pdf, :logpdf, :cdf, :logcdf, :ccdf, :logccdf)
    @eval $f(d::AbstractConvolvedDistribution, xs::AbstractVector{<:Real}) =
        _at_each($f, d, xs)
end

# Batched numeric quadrature: the components' mesh points are found once and
# shared by every point, and each point is then integrated as in the scalar
# method.
function _convolved_numeric_cdf_batched(d::Convolved, x::AbstractVector{<:Real})
    return _at_each(_numeric_cdf, d, x, _law_points(d, eltype(x)))
end

function _convolved_numeric_pdf_batched(d::Convolved, x::AbstractVector{<:Real})
    return _at_each(_numeric_pdf, d, x, _law_points(d, eltype(x)))
end

@doc "

Compute densities for a vector of points (see the batched [`cdf`](@ref)
method for the analytic-vs-numeric routing).

See also: [`pdf`](@ref)
"
function pdf(d::Convolved, x::AbstractVector{<:Real})
    return _answer(convolved_pdf, d, x)
end

@doc "

Compute log densities for a vector of points, analytically where
[`convolved_logpdf`](@ref) has an exact route, otherwise as the log of the
batched [`pdf`](@ref).

See also: [`logpdf`](@ref), [`pdf`](@ref)
"
function logpdf(d::Convolved, x::AbstractVector{<:Real})
    return _answer(convolved_logpdf, d, x)
end

# Batched numeric logpdf: log of the numeric pdf batch (or, for a
# discrete-typed `d`, the exact lattice pmf batch via `_pdf_route`). Also
# the `NumericSolver` arm of the vector-`x` `convolved_logpdf` skeleton
# (solver_dispatch.jl).
function _batched_numeric_logpdf(d::Convolved, x::AbstractVector{<:Real})
    pdfs = _pdf_route(d, x)
    T = eltype(pdfs)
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
    return T(_log_at(logpdf_ad_safe, d, xi, p))
end
