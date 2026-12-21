# Pluggable numerical integration.
#
# Every integral in the package routes through `integrate`, which
# dispatches on the solver type. The package ships one lightweight default
# solver, `GaussLegendre`, implemented directly with `FastGaussQuadrature`
# nodes (no heavy dependency). Loading the optional Integrals.jl extension
# adds an `integrate` method for any Integrals.jl algorithm
# (e.g. `QuadGKJL()`, `HCubatureJL()`), so a user can pass an Integrals.jl
# solver and have that integral routed through `IntegralProblem`/`solve`.

@doc "

Fixed-node Gauss-Legendre quadrature solver (the package default).

Integrates with a Gauss-Legendre rule of `n` nodes, evaluated as a bare
weighted dot product (see [`gl_integrate`](@ref)). The constant control
flow and the accumulator type being seeded from the integrand make this
the AD-safe default: every supported AD backend can differentiate through
it, unlike adaptive schemes whose node count depends on integrand values.

The node count is part of the type, `GaussLegendre{n, D}`, and the reference
nodes and weights are a compile-time constant of it, not stored in the solver.
`D` marks the default payload an argument-free solver holds (see
[`is_default_payload`](@ref)).
A solver held inside a law that an AD backend differentiates is therefore
empty, and the differentiated hot path is a pure weighted sum with no shared
mutable state.

`n = 64` is accurate to about `1e-13` on the smooth, density-weighted
integrands used in this package. This is the core default and needs no
heavy dependency. Load Integrals.jl and pass an Integrals.jl algorithm
(e.g. `QuadGKJL()`) when adaptive accuracy matters more than
differentiability. AD support for an Integrals.jl-backed solver is
backend-dependent: ForwardDiff, ReverseDiff, and Mooncake's forward mode
differentiate through it correctly, but Mooncake's reverse mode and
Enzyme (both modes) cannot build a derivative rule through the adaptive
control flow and raise a clear error rather than returning a wrong
gradient.

# Examples
```jldoctest
using ConvolvedDistributions

# A 64-node rule; integrate x^2 over [0, 1] (exact value 1/3)
solver = ConvolvedDistributions.GaussLegendre(; n = 64)
approx = ConvolvedDistributions.integrate(solver, x -> x^2, 0.0, 1.0)

# output

0.3333333333333333
```

# See also
- [`gl_integrate`](@ref): The underlying quadrature reduction.
- [`integrate`](@ref): The pluggable entry point dispatching on a solver.
"
struct GaussLegendre{N, D} end

# Fixed Gauss-Legendre rule carrying its own reference nodes/weights on
# `[-1, 1]`. Holding the nodes/weights directly, as tuples, (and calling the
# integrand inline in `_gl_reduce`) rather than going through an Integrals.jl
# `IntegralProblem`/`solve` boundary lets Julia specialise on the
# integrand's concrete return type, so `Dual`s and AD tangents propagate
# and the result type is inferred. This is the AD-safe pattern from
# epiforecasts/BVDOutbreakSize `src/integrate.jl`.
struct _GL{N, W}
    nodes::N
    weights::W
end

_GL(n::Int) = _GL(FastGaussQuadrature.gausslegendre(n)...)

# Number of Gauss-Legendre nodes for the scalar convolution quadrature's
# single-window fallback. A window containing none of the `_PANEL_PROBS`
# quantile breaks (it sits within one quantile band of the integration
# component, or in a far tail) has a smooth integrand throughout, so the
# rule converges spectrally: n = 192 is accurate to ~1e-13 there.
# Windows that do contain breaks are split into quantile-spaced panels
# instead (see `_panel_integrate` in `src/Convolved.jl`).
const _CONVOLVED_NODES = 192

# Default rule for the convolution quadrature, built once at load.
const _CONVOLVED_GL = _GL(_CONVOLVED_NODES)

# Interior split probabilities for the quantile-panelled quadrature
#. Integration windows are split at the integration
# component's quantiles so node density follows its mass: a heavy tail
# stretches the window to the 1 - 1e-8 quantile (~4.5e3 for
# LogNormal(0, 1.5)) while the integrand's mass sits near O(1), and a
# single fixed rule then starves the mass region of nodes (measured
# ~1.4e-2 CDF error on the issue's Gamma x LogNormal(0, 1.5) product).
# The probabilities step geometrically toward each tail so no outer
# panel spans orders of magnitude of density; the bulk breaks give
# panels of roughly equal mass. A full-support window yields 12 panels
# x 16 nodes = 192 evaluations, the cost of one 192-node window.
const _PANEL_PROBS = (
    1.0e-6, 1.0e-4, 0.01, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99,
    1 - 1.0e-4, 1 - 1.0e-6,
)

# Per-panel (and per-correction) rule shared by the quantile-panelled
# scalar path and the batched composite path. Measured against adaptive
# references, 16 nodes per quantile panel hold the worst scalar case at
# ~5e-11 (machine precision in the bulk) and keep the batched-vs-scalar
# gap below ~1e-8 even for batches spanning a 40x range, at roughly the
# cost of a single fixed grid.
const _PANEL_GL = _GL(16)

# The reference rule held at the element type `T`. `Float64` (and every type
# that is not a `Float16`/`Float32`, such as a `Dual` or `BigFloat`) keeps the
# rule as built; a `Float16`/`Float32` bound gets the nodes and weights
# converted once, so the quadrature runs in that type instead of widening to
# `Float64`. The two default rules have their `Float32` copy built at load.
_as_eltype(rule::_GL, ::Type) = rule
function _as_eltype(rule::_GL, ::Type{T}) where {T <: Union{Float16, Float32}}
    return _GL(T.(rule.nodes), T.(rule.weights))
end

const _CONVOLVED_GL_F32 = _as_eltype(_CONVOLVED_GL, Float32)
const _PANEL_GL_F32 = _as_eltype(_PANEL_GL, Float32)

function _as_eltype(rule::_GL, ::Type{Float32})
    rule === _CONVOLVED_GL && return _CONVOLVED_GL_F32
    rule === _PANEL_GL && return _PANEL_GL_F32
    return _GL(Float32.(rule.nodes), Float32.(rule.weights))
end

# Number of Gauss-Legendre nodes for the default solver used by the solver
# types (analytic/numeric quadrature fallback).
const _DEFAULT_NODES = 64

# The node count is part of the type, `GaussLegendre{N, D}`, and the nodes and
# weights are not stored in the solver. `_rule` returns them as a constant
# built once per `N` when the method is compiled, so a solver
# held inside a law that an AD backend differentiates is empty: no pointer to
# constant memory, and no kilobyte-sized array copied into the differentiated
# struct. `gausslegendre` returns plain `Float64`s
# independent of any AD inputs.
@generated function _rule(::GaussLegendre{N}) where {N}
    return QuoteNode(_GL(N))
end

# `solver.n` is the node count carried by the type.
function Base.getproperty(::GaussLegendre{N, D}, s::Symbol) where {N, D}
    s === :n && return N
    s === :default && return D
    throw(ErrorException("type GaussLegendre has no field $s"))
end
Base.propertynames(::GaussLegendre) = (:n, :default)

# `GaussLegendre(; n)` is type-unstable in `n`, as the type carries it; it runs
# once, when a solver is built, and every integration specialises on the type.
GaussLegendre(; n::Int = _DEFAULT_NODES) = GaussLegendre{n, false}()

# The payload the argument-free solver constructors hold: the same 64-node rule
# an explicit `GaussLegendre(; n = 64)` builds, marked as the default.
_default_gl_payload() = GaussLegendre{_DEFAULT_NODES, true}()

# Two solvers are equal when they integrate the same way, whether or not one was
# marked as the default, so an explicit `GaussLegendre(; n = 64)` still takes
# the native numeric path; `is_default_payload` is what tells them apart. The
# marker is a type parameter, so that answer is known at compile time.
Base.:(==)(::GaussLegendre{N}, ::GaussLegendre{M}) where {N, M} = N == M
Base.hash(::GaussLegendre{N}, h::UInt) where {N} = hash(N, h)

@doc "

    is_default_payload(solver)

Whether `solver` is the quadrature payload held by an argument-free
[`AnalyticalSolver`](@ref)`()` or [`NumericSolver`](@ref)`()`, rather than one
the caller chose. An explicit `GaussLegendre(; n = 64)` has the same rule and
numerics as the default but is not the default payload, so a package that
substitutes its own default quadrature can leave a caller's explicit choice
alone.

# Arguments
- `solver`: A solver payload, such as a [`GaussLegendre`](@ref).

# Returns
- `true` for the default payload, `false` for any other payload.

# Examples
```jldoctest
using ConvolvedDistributions

default = AnalyticalSolver().solver
explicit = ConvolvedDistributions.GaussLegendre(; n = 64)

(ConvolvedDistributions.is_default_payload(default),
    ConvolvedDistributions.is_default_payload(explicit),
    default == explicit)

# output

(true, false, true)
```
"
is_default_payload(::GaussLegendre{N, D}) where {N, D} = D
is_default_payload(::Any) = false

# Show a Gauss-Legendre solver as its type and node count, never its node and
# weight arrays, so a distribution holding a solver prints compactly.
function Base.show(io::IO, ::GaussLegendre{N}) where {N}
    print(io, "GaussLegendre(", N, ")")
    return nothing
end

# Reduce an integrand `g` over the reference domain `[-1, 1]` against the
# `rule`. Seeding `acc` with `weights[1] * g(nodes[1])` fixes the
# accumulator's element type from the integrand itself, so a component
# `Dual` flows into the result rather than being forced to `Float64`.
# Kept out of line: inlined into a law-taking kernel, Enzyme's ADCE pass
# segfaults on the resulting IR (Julia 1.13).
@noinline function _gl_reduce(g::G, rule::_GL) where {G}
    n, w = rule.nodes, rule.weights
    @inbounds acc = w[1] * g(n[1])
    @inbounds for i in 2:length(n)
        acc += w[i] * g(n[i])
    end
    return acc
end

@doc "

Integrate a scalar function `f` over `[lo, hi]` by fixed-node
Gauss-Legendre quadrature.

The reference domain `[-1, 1]` is mapped onto `[lo, hi]` inside the
integrand and the result reduced as a weighted dot product, so the
accumulator's element type is taken from the integrand and AD `Dual`s and
tangents propagate. Returns a typed zero when `hi <= lo`.

# Arguments
- `f`: The scalar integrand.
- `lo`: Lower integration bound.
- `hi`: Upper integration bound.
- `rule`: Gauss-Legendre rule to use (default: the 192-node convolution
  rule).

# Returns
- The quadrature approximation of the integral, typed by the integrand
  (a typed zero when `hi <= lo`).

# Examples
```jldoctest
using ConvolvedDistributions

# Integrate x^2 over [0, 1] (exact value 1/3)
approx = ConvolvedDistributions.gl_integrate(x -> x^2, 0.0, 1.0)

# output

0.3333333333333334
```

# See also
- [`GaussLegendre`](@ref): The default solver wrapping this rule.
- [`integrate`](@ref): The pluggable entry point.
"
function gl_integrate(f::F, lo, hi, rule::_GL = _CONVOLVED_GL) where {F}
    hi <= lo && return zero(f(lo))
    h = (hi - lo) / 2
    m = (lo + hi) / 2
    return h * _gl_reduce(s -> f(m + h * s), _as_eltype(rule, typeof(h)))
end

# Interior split points of an adaptive quadrature over `[lower, upper]`, found
# on primal values; the Integrals.jl extension adds the method for `QuadGKJL`. A
# fixed hyperparameter of the quadrature, so every AD backend treats it as a
# constant.
function _adaptive_breaks end

@doc "

Integrate a scalar function `f` over `[lower, upper]` using `solver`.

This is the pluggable integration entry point: every integral in the
package calls `integrate`, dispatching on the solver type. The default
[`GaussLegendre`](@ref) solver routes to [`gl_integrate`](@ref). Loading
the optional Integrals.jl extension adds a method for Integrals.jl
algorithms (e.g. `QuadGKJL()`), which builds an `IntegralProblem` and
calls `solve`.

# Arguments
- `solver`: The integration backend. `GaussLegendre` by default; any
  Integrals.jl algorithm when that extension is loaded.
- `f`: The scalar integrand.
- `lower`: Lower integration bound.
- `upper`: Upper integration bound.

# Returns
- The integral approximation computed by the chosen backend, typed by
  the integrand.

# Examples
```jldoctest
using ConvolvedDistributions

solver = ConvolvedDistributions.GaussLegendre(; n = 64)
approx = ConvolvedDistributions.integrate(solver, x -> x^2, 0.0, 1.0)

# output

0.3333333333333333
```

# See also
- [`GaussLegendre`](@ref): The default solver.
- [`gl_integrate`](@ref): The default quadrature reduction.
"
function integrate(solver::GaussLegendre, f::F, lower, upper) where {F}
    return gl_integrate(f, lower, upper, _rule(solver))
end
