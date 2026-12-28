@doc """
    ConvolvedDistributions

The distribution of a sum, difference, product or ratio of independent
quantities, such as the total of an incubation period and a reporting delay.

- [`convolved`](@ref): the sum of two or more independent quantities.
- [`difference`](@ref): `X - Y`, such as the gap between two events.
- [`product`](@ref) and [`ratio`](@ref): `X * Y` and `X / Y`.
- [`compound`](@ref): the sum of a random number of values.
- [`mixed`](@ref): a distribution with a random parameter.

Each takes any univariate distribution from Distributions.jl and returns one.
An exact formula is used where one exists, a sum over whole numbers for counts,
and numerical integration otherwise; see [`is_exact`](@ref).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Sum of two independent delays
d = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
cdf(d, 5.0)

# Signed gap between two events
z = difference(Normal(5.0, 1.0), Normal(2.0, 1.0))
mean(z)

# A delay scaled by an independent multiplicative factor
w = product(Gamma(3.0, 1.0), LogNormal(0.0, 0.3))
mean(w)

# A rate: an independent count over an independent exposure time
r = ratio(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
mean(r)

# A random sum: a Poisson number of clusters, each Poisson-sized
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), round(pdf(c, 4); digits = 4)

# output

(6.0, 0.0991)
```
"""
module ConvolvedDistributions

using Random: AbstractRNG

# Functions extended with new methods.
import Distributions: params, components, insupport, pdf, logpdf, cdf, logcdf,
    ccdf, logccdf, mean, var, std, sampler, quantile
import Base: minimum, maximum

# Types, constructors, and helpers used without method extension.
using Distributions: Distributions, UnivariateDistribution,
    DiscreteUnivariateDistribution, ContinuousUnivariateDistribution,
    DiscreteNonParametric, UnivariateMixture,
    Continuous, Discrete, Beta, BetaPrime, Cauchy, Chi, Chisq,
    Dirac, Erlang, Exponential, FDist, Gamma, InverseGamma, Laplace, Levy,
    LogLogistic, LogNormal,
    Normal, Pareto, Poisson, Bernoulli, Binomial, Geometric, NegativeBinomial,
    TDist, Uniform, Weibull, dof, location, ntrials, succprob, scale, shape,
    meanlogx, stdlogx, quantile, support, probs, Distribution,
    Truncated, Univariate, ValueSupport

# Extended by the combination types in `mgf.jl`
import Distributions: mgf

using PrecompileTools: PrecompileTools
using ForwardDiff: ForwardDiff, Dual, Partials, partials
using IrrationalConstants: invsqrt2, invsqrt2π, logtwo
using LogExpFunctions: log1mexp, log1pexp, logaddexp, logistic
using SpecialFunctions: erfcx, gamma, gamma_inc, logbeta, logerfc, loggamma

# The shared EpiAware AD-safety layer: the tape-strip pair keeps quadrature
# hyperparameters (window endpoints, panel breaks) off the AD path, and the
# AD-safe evaluation hooks are the sanctioned extension points wrapper
# packages overload for their own component types (their Gamma methods carry
# the analytic gamma-CDF derivative rules on every supported backend).
# extended below for the survival-side reflection wrapper
import EpiAwareADTools
using EpiAwareADTools: primal, primal_distribution, pdf_ad_safe,
    cdf_ad_safe, ccdf_ad_safe, logcdf_ad_safe,
    logccdf_ad_safe, logpdf_ad_safe, safe_partype,
    forward_differentiated, map_params, truncated_ad_safe

import FastGaussQuadrature  # Gauss-Legendre nodes for the default solver
import SpecialFunctions     # gamma() for the native analytic-pair closed forms

# DocStringExtensions symbols for the @template conventions registered by
# src/docstrings.jl (all module-scope using/import live in this file).
using DocStringExtensions: @template, DOCSTRING, EXPORTS, IMPORTS, TYPEDEF,
    TYPEDFIELDS, TYPEDSIGNATURES

# Register the standard EpiAware docstring conventions before any docstrings
# are defined (see src/docstrings.jl).
include("docstrings.jl")

# Public convolution constructor, its dual difference constructor, the
# multiplicative product constructor (`Product` itself is public, not
# exported, to avoid clashing with Distributions' deprecated `Product`),
# the quotient ratio constructor, and the random-length compound
# constructor.
export convolved, Difference, difference, product, Ratio, ratio, Compound,
    compound, mixed, ExponentiallyTilted

# Solver methods for choosing the analytic-vs-numeric backend.
export AnalyticalSolver, NumericSolver, FourierSolver

include("integration.jl")
include("solvers.jl")
# The abstract family supertype `Convolved`/`Difference` subtype, carrying
# the documented interface contract (verified by `TestUtils`).
include("interface.jl")
# Shared exact-discrete-fold helpers: the integer-lattice sum
# used by the additive members (Convolved/Difference) and, indirectly,
# the Product divisor fold. Type-agnostic, so it sits before the members
# that use it.
include("lattice.jl")
include("Convolved.jl")
# Difference (Z = X - Y), the dual of Convolved. After Convolved.jl since it
# reuses `_window_quantile` / `_CONVOLVED_TAIL` for the quadrature window
# clamp, and before solver_dispatch.jl since the `difference_*` generics
# there dispatch on the `Difference` type itself.
include("Difference.jl")
# Product (Z = X * Y), the Mellin-convolution member for non-negative
# components. After Convolved.jl for `_window_quantile` /
# `_CONVOLVED_TAIL` / `_max2` / `_min2`, and before solver_dispatch.jl
# since the `product_*` generics there dispatch on the `Product` type
# itself.
include("Product.jl")
# Ratio (Z = X / Y), the quotient member. After Convolved.jl for
# `_window_quantile` / `_CONVOLVED_TAIL` / `_max2` / `_min2` /
# `_panel_integrate`, and before solver_dispatch.jl since the `ratio_*`
# generics there dispatch on the `Ratio` type itself.
include("Ratio.jl")
# The quadrature shared by the four pair operations above.
include("quadrature.jl")
# The exact fold of one integer-lattice component with one other component,
# shared by the sum, the difference and the product.
include("mixed_fold.jl")
# Compound (Z = X_1 + ... + X_N), the random-length sum. After
# Convolved.jl for `_window_quantile` / `_CONVOLVED_TAIL`, after Ratio.jl
# for the `_ratio_bound` support guard, and before solver_dispatch.jl
# since the `compound_*` generics there dispatch on the `Compound` type
# itself.
include("Compound.jl")
# Shared vocabulary (`get_dist`, `get_dist_recursive`,
# `occurrence_probability`), with methods for the combination types above:
# `get_dist` unwraps them to their components, and `occurrence_probability` is
# the product of the parts' occurrence probabilities (a `Compound` uses the
# count's probability generating function at the summand's).
include("vocabulary.jl")
# Solver-method dispatch: the per-quantity generics `Convolved`,
# `Difference`, `Product`, `Ratio`, and `Compound` call into (any number
# of components for `Convolved`, a fixed pair for the other four), and
# the native uniform-window forms hosted on them. After Convolved.jl,
# Difference.jl, Product.jl, Ratio.jl, and Compound.jl, whose numeric
# helpers and structs the `NumericSolver` arms reuse.
include("solver_dispatch.jl")
include("fourier.jl")
include("ExponentiallyTilted.jl")
include("tilted_window.jl")
include("mass.jl")
include("forward_rule.jl")
include("window_tails.jl")
include("window_helpers.jl")
include("uniform_window.jl")
include("mixture_window.jl")
include("moved_window.jl")
include("windowed_sum.jl")
include("point_masses.jl")
# Exact closed forms for finite-support discrete components
# (`DiscreteNonParametric`): two atom sets collapse to one, and an atom
# set next to a continuous component is a finite mixture of shifted or
# scaled copies. After solver_dispatch.jl, whose `*_pair` hooks these
# are methods of.
include("discrete_nonparametric.jl")
# The probability generating function primitive: closed forms for
# the standard count families, a truncated-series fallback for any other
# `DiscreteUnivariateDistribution`, the structural `Convolved` product,
# and the structural `Compound` composition. After Convolved.jl and
# Compound.jl since the structural methods dispatch on those types.
include("pgf.jl")
include("top_share.jl")
include("mgf.jl")
include("mixed.jl")

# Quantiles by inverting a `cdf`.
include("quantile.jl")
include("on_numbers.jl")
include("tape.jl")
include("chain_size.jl")
include("native_law.jl")

# Two distributions have no `+`, and `convolve` covers few pairs, so say what to
# use instead.
function _hint_combination(io, exc, argtypes, kwargs)
    verbs = (
        (+) => "convolved", Distributions.convolve => "convolved",
        (-) => "difference",
        (*) => "product", (/) => "ratio",
    )
    i = findfirst(v -> exc.f === first(v), verbs)
    i === nothing && return nothing
    length(argtypes) == 2 &&
        all(T -> T <: UnivariateDistribution, argtypes) || return nothing
    return print(io, "\nUse `$(last(verbs[i]))(x, y)` for two distributions.")
end
__init__() =
    Base.Experimental.register_error_hint(_hint_combination, MethodError)

# Interface-contract verifiers, shipped so downstream family members can
# self-verify (mirrors CensoredDistributions.TestUtils).
include("TestUtils.jl")

# Public API (not exported) - Julia 1.11+.
@static if VERSION >= v"1.11"
    include("public.jl")
end

end # module ConvolvedDistributions
