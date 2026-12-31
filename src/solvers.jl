# Solver-method types shared by the convolution distributions.
#
# `Convolved`, `Difference`, and `Product` are parameterised on a solver method
# that selects the CDF/PDF backend: prefer an analytic form where one exists, or
# force the numeric Gauss-Legendre quadrature. The default constructors wrap
# the package's lightweight `GaussLegendre` solver.

@doc raw"""
Abstract type for solver methods used in CDF/PDF computation.

Subtypes determine whether analytical solutions are preferred or
numerical integration is forced.

# See also
- [`AnalyticalSolver`](@ref): prefer closed forms, fall back to
  quadrature.
- [`NumericSolver`](@ref): always use quadrature.
"""
abstract type AbstractSolverMethod end

# The default solver payload: a fixed 64-node `GaussLegendre` rule. The
# numeric paths of `Convolved`, `Difference`, `Product`, and `Ratio` use
# their native quantile-panelled quadrature when the payload is this
# default, and route through the pluggable `integrate(solver, …)` contract
# otherwise (a custom `GaussLegendre(n)`, or an Integrals.jl algorithm
# when the extension is loaded).
_default_solver_payload() = _default_gl_payload()

@doc raw"""
Solver that attempts analytical solutions when available, falling back to
numerical integration.

Stores a numerical integration solver for use when no analytical solution
exists for a given distribution pair. When the numeric path is reached the
stored payload is honoured: the default `GaussLegendre(; n = 64)` keeps the
native quantile-panelled quadrature, which is within about `1e-6` in a CDF or
a density. A log density is off by up to a few `1e-4` far in a tail, where less
than `1e-9` of the mass lies beyond. A custom `GaussLegendre(n)` takes `n`
nodes in each panel instead, for more accuracy, and an Integrals.jl algorithm
(with the extension loaded) routes the integration window through
`IntegralProblem`/`solve`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: GaussLegendre

# No closed form, so this is integrated with 256 nodes in each panel.
fine = AnalyticalSolver(GaussLegendre(; n = 256))
d = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5); method = fine)
round(cdf(d, 5.0); digits = 6)

# output

0.261512
```

# See also
- [`NumericSolver`](@ref): force the quadrature path.
- [`GaussLegendre`](@ref): the default fallback quadrature solver.
"""
struct AnalyticalSolver{S} <: AbstractSolverMethod
    "Fallback solver for when no analytical solution exists."
    solver::S

    AnalyticalSolver(solver::S) where {S} = new{S}(solver)
end

@doc raw"""
Solver that always uses numerical integration.

Forces numerical computation even when analytical solutions are available,
useful for testing and validation.

The `solver` field contains the numerical integration solver to use, and it
is honoured by the numeric path: the default payload
`GaussLegendre(; n = 64)` keeps the native quantile-panelled quadrature, a
custom `GaussLegendre(n)` raises the nodal accuracy, and an Integrals.jl
algorithm (with the extension loaded) routes the integration window
through `IntegralProblem`/`solve`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

exact = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
numeric = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
isapprox(cdf(numeric, 2.0), cdf(exact, 2.0); atol = 1e-6)

# output

true
```

# See also
- [`AnalyticalSolver`](@ref): the default, preferring closed forms.
- [`GaussLegendre`](@ref): the default quadrature solver.
"""
struct NumericSolver{S} <: AbstractSolverMethod
    "Numerical integration solver to use."
    solver::S

    NumericSolver(solver::S) where {S} = new{S}(solver)
end

AnalyticalSolver() = AnalyticalSolver(_default_solver_payload())
NumericSolver() = NumericSolver(_default_solver_payload())

# The default rule is left out, so that a law prints as its parts.
function Base.show(io::IO, s::Union{AnalyticalSolver, NumericSolver})
    print(io, nameof(typeof(s)), "(")
    is_default_payload(s.solver) || print(io, s.solver)
    return print(io, ")")
end

@doc raw"""
Solver that evaluates continuous additive trees (`Convolved` and `Difference`)
via a 1D characteristic-function Fourier cosine (COS) expansion.

Uses `n` cosine modes on a fixed primal support window, computing real and
imaginary characteristic-function components purely in real arithmetic so
automatic differentiation preserves parameter derivatives across backends.
A vector of points shares one expansion, so one call is quicker than one for
each point.

[`AnalyticalSolver`](@ref) selects it for a continuous sum or difference tree of
three or more leaves with no closed form, where the densities are smooth, the
value is not far in a tail, and it is faster than quadrature. That is so for a
batch of more than a few points, for five or more leaves, and for one point
where every leaf has its characteristic function in closed form, as `Normal` and
`Gamma` do.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

parts = (Gamma(2.0, 1.0), Gamma(3.0, 0.7), LogNormal(0.8, 0.4))
fourier = convolved(parts; method = FourierSolver(; n = 1024))
quadrature = convolved(parts; method = NumericSolver())
isapprox(cdf(fourier, 6.0), cdf(quadrature, 6.0); atol = 1e-6)

# output

true
```

# See also
- [`AnalyticalSolver`](@ref): the default, preferring closed forms then
  multi-term Fourier inversion.
- [`NumericSolver`](@ref): always uses real-space quadrature.
"""
struct FourierSolver <: AbstractSolverMethod
    "Number of cosine expansion modes."
    n::Int

    function FourierSolver(n::Int)
        n >= 8 || throw(
            ArgumentError("FourierSolver requires n >= 8, got $n")
        )
        return new(n)
    end
end

FourierSolver(; n::Int = 512) = FourierSolver(n)
