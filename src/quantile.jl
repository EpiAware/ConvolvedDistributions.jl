# Public entry point for the shared numeric quantile (inverse-CDF)
# inversion. `Convolved`/`Difference`/`Product` have no closed-form
# quantile in general, so their `Distributions.quantile` methods invert
# `cdf` numerically; other EpiAware packages facing the same problem
# (e.g. CensoredDistributions' `PrimaryCensored`/`IntervalCensored`) can
# reuse the same solve instead of each carrying their own copy.
#
# The stub is declared here so the name is public and documented from
# the core package, but the method itself -- and the Optimization.jl /
# OptimizationOptimJL.jl dependency it needs -- lives in
# ConvolvedDistributionsOptimizationExt, keeping the core package
# dependency-light. Loading both trigger packages loads the extension,
# which adds the method.

@doc "

Numerically invert `cdf(d, ·) = p` for the quantile of `d` at `p`.

No closed form is assumed for `d`: the quantile is found by minimising a
clamped-logit-transformed residual between `cdf(d, q)` and `p` with a
Nelder-Mead solve, started from the caller-supplied `initial_guess`. The
logit transform keeps the objective steep in the far tails, where a
plain squared residual on `cdf` is nearly flat in `q` and lets the
solve stop early.

# Arguments
- `d`: The distribution to invert.
- `p`: The target probability; must lie in `[0, 1]`.
- `initial_guess`: A length-1 vector giving the Nelder-Mead starting
  point.

# Keyword Arguments
- `postprocess`: Applied to the solved quantile before it is returned
  (e.g. to snap it onto a discrete grid). Defaults to `identity`.
- `check_nan`: Reject a `NaN` `p` with an `ArgumentError` when `true`
  (the default). With `check_nan = false` a `NaN` `p` skips validation
  and the solve errors at the convergence check instead; it never
  returns a value for a `NaN` target.
- `solver`: The Optim.jl solver passed to `solve`. Defaults to
  `NelderMead()`.
- `atol`, `rtol`: The absolute and relative tolerances of the solve, both
  `1e-8` by default; Optimization.jl's `abstol` and `reltol`.
- `maxiters`: The iteration limit of the solve, `10000` by default.
- `solve_kwargs...`: Any further keywords, passed through to `solve`.

# Returns
- The quantile `q` such that `cdf(d, q) ≈ p`, after `postprocess`.

Requires Optimization.jl and OptimizationOptimJL.jl to be loaded (this
method lives in the `ConvolvedDistributionsOptimizationExt` extension).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using Optimization, OptimizationOptimJL

d = Normal(0.0, 1.0)
ConvolvedDistributions.quantile_by_optimisation(d, 0.5, [0.0])

# output

0.0
```

See also: [`cdf`](@ref)
"
function quantile_by_optimisation end

# Declared here so the name is public and documented from the core
# package; default methods for Convolved/Difference/Product/Ratio sit
# with each type, since none needs the solver dependency.

@doc "

Called as `quantile_initial_guess(d, p)`, gives the `initial_guess` for
[`quantile_by_optimisation`](@ref)'s Nelder-Mead solve, as a length-1
vector.

Each of `Convolved`, `Difference`, `Product`, and `Ratio` ships a default
method. A downstream package overrides it for a more specific type to
supply a domain-specific starting guess without forking the quantile
machinery. The override needs the concrete parametrised component type
and an explicit `p::Real`: `Convolved`'s type parameters are invariant,
and an untyped `p` is ambiguous with the generic fallback.

Validates `p` and throws `ArgumentError` for an out-of-range or `NaN` `p`
before building any guess; an override should preserve that behaviour.

# Examples
```julia
using ConvolvedDistributions, Distributions

d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 2.0))
ConvolvedDistributions.quantile_initial_guess(
    d::ConvolvedDistributions.Convolved{
        Tuple{Gamma{Float64}, Uniform{Float64}}},
    p::Real) = [3.0]
ConvolvedDistributions.quantile_initial_guess(d, 0.3)
```

See also: [`quantile_by_optimisation`](@ref)
"
function quantile_initial_guess end

# Rounds a continuous Normal-approximation guess onto the integer lattice
# when `d` is integer-lattice discrete. `quantile_by_optimisation`'s
# objective penalises any evaluation point outside `insupport(d, ·)`
# steeply (`1e10 + q_val^2`, growing away from zero) to guide Nelder-Mead
# back inside the support; for an integer-lattice `d` a non-integer point
# is always outside it, so an unrounded continuous guess for an unbounded
# discrete pair (where the exact lattice quantile route is unreachable,
# see `quantile(::_DiscreteDifference, p)`/`quantile(::_DiscreteProduct,
# p)`) gets pulled toward zero by that penalty shape, independent of `p`
# or how good the guess itself was.
_discrete_guess(::Distributions.DiscreteUnivariateDistribution, guess::Real) =
    round(guess)
_discrete_guess(::UnivariateDistribution, guess::Real) = guess

# `quantile_initial_guess(d, p)` is a call argument, evaluated before
# `quantile_by_optimisation`'s body -- so its own `p`-range check never
# gets a chance to run first. Each `quantile_initial_guess` method builds
# its guess from a component's own `quantile(comp, p)` (or `1 - p`),
# which throws its own family-specific error for an out-of-range or `NaN`
# `p` (e.g. a bare `DomainError` from deep inside `Gamma`'s quantile), so
# each needs this same guard to surface the clean `ArgumentError` instead.
# Shared with `quantile_by_optimisation`'s own check (the
# `ConvolvedDistributionsOptimizationExt` extension), so the condition and
# message live in one place.
function _validate_quantile_p(p::Real; check_nan::Bool = true)
    check_nan && isnan(p) &&
        throw(ArgumentError("p must be in [0, 1], got $p"))
    (p < 0 || p > 1) && throw(ArgumentError("p must be in [0, 1], got $p"))
    return nothing
end

# ---------------------------------------------------------------------------
# Numeric quantile of a continuous fold: a bracketed solve on the cdf
# ---------------------------------------------------------------------------

# The quantile is a root of `cdf(d, q) - p`, found on primal values, so it
# carries no tangent and needs no solver package. It is bracketed from the
# initial guess by doubling steps inside the support, then refined by the
# Illinois form of regula falsi.
function _quantile_by_bracket(d, p::Real)
    _validate_quantile_p(p)
    pf = Float64(primal(p))
    pf == 0 && return Float64(minimum(d))
    pf == 1 && return Float64(maximum(d))
    dp = primal_distribution(d)
    lo, hi = Float64(minimum(dp)), Float64(maximum(dp))
    start = clamp(Float64(first(quantile_initial_guess(dp, pf))), lo, hi)
    f(x) = Float64(cdf(dp, x)) - pf
    a, b = _bracket_root(f, start, lo, hi)
    return _illinois_root(f, a, b)
end

# `[a, b]` inside `[lo, hi]` with `f(a) <= 0 <= f(b)`, where `f` is an
# increasing function, found by doubling steps away from `x`.
function _bracket_root(f, x::Float64, lo::Float64, hi::Float64)
    fx = f(x)
    fx == 0 && return x, x
    step = 0.25 * max(abs(x), 1.0)
    for _ in 1:200
        if fx < 0
            b = min(x + step, hi)
            f(b) >= 0 && return x, b
            x, step = b, 2step
        else
            a = max(x - step, lo)
            f(a) <= 0 && return a, x
            x, step = a, 2step
        end
    end
    error("could not bracket the quantile")
end

function _illinois_root(
        f, a::Float64, b::Float64; xtol = 1.0e-12, maxiter = 200
    )
    fa, fb = f(a), f(b)
    a == b && return a
    side = 0
    c = a
    for _ in 1:maxiter
        c = (fa * b - fb * a) / (fa - fb)
        isfinite(c) && a < c < b || (c = (a + b) / 2)
        fc = f(c)
        (fc == 0 || b - a <= xtol * max(1.0, abs(c))) && return c
        if fc > 0
            b, fb = c, fc
            side == -1 && (fa /= 2)
            side = -1
        else
            a, fa = c, fc
            side == 1 && (fb /= 2)
            side = 1
        end
    end
    return c
end

# A continuous fold is inverted in core; one on the integer lattice keeps the
# Nelder-Mead hook, which the Optimization.jl extension supplies.
function _numeric_quantile(d, p::Real)
    _component_support(typeof(d)) === Continuous &&
        return _quantile_by_bracket(d, p)
    return _lattice_numeric_quantile(d, p)
end

function _lattice_numeric_quantile(d::AbstractConvolvedDistribution, p::Real)
    error(
        "the numeric quantile of a $(nameof(typeof(d))) on the integer " *
            "lattice needs Optimization.jl and OptimizationOptimJL.jl loaded"
    )
end

for (generic, T) in (
            (:convolved_quantile, :Convolved),
            (:difference_quantile, :Difference),
        ), M in (:NumericSolver, :FourierSolver)
    @eval function $generic(d::$T, components::Tuple, p::Real, method::$M)
        return _numeric_quantile(d, p)
    end
end

function product_quantile(
        d::Product, components::Tuple, p::Real, method::NumericSolver
    )
    return _numeric_quantile(d, p)
end

function ratio_quantile(
        d::Ratio, components::Tuple, p::Real, method::NumericSolver
    )
    return _numeric_quantile(d, p)
end

# The atom at zero is answered first: for `p <= pdf(count, 0)` the quantile is
# exactly `0`, the point mass's share, which no solve on the continuous part
# could locate.
function compound_quantile(
        d::Compound, components::Tuple, p::Real, method::NumericSolver
    )
    p <= pdf(d.count, 0) && return zero(float(p))
    return _numeric_quantile(d, p)
end
