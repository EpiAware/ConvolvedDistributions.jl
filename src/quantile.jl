# Quantiles by inverting a `cdf`: the public search, and the numeric quantile of
# the package's own laws built on it.

# Support bound of `dist` as a plain `Float64`, or `default` when `dist` has no
# `minimum`/`maximum` method. `Base.minimum`/`maximum` exist for any
# iterable, so `applicable` cannot tell a missing support method from a
# present one; only the `MethodError` is swallowed and any other error
# propagates.
function _support_bound(f, dist, default)
    return try
        Float64(primal(f(dist)))
    catch e
        e isa MethodError ? default : rethrow()
    end
end

@doc raw"""
    cdf_bracket_quantile(dist, p; tail = :lower, start = nothing)

The smallest `x` with `cdf(dist, x) >= p`, found by bracketing and bisecting.

Use it for a law that has a `cdf` but no `quantile`.
`minimum` and `maximum` bound the search where `dist` has them.
That holds where the `cdf` jumps, where it is flat and far into a tail, and a
law on the whole numbers, by [`support_kind`](@ref), gives an integer.
Where the `cdf` never reaches `p`, as for a law that may not occur, it is
`maximum(dist)`.

The `cdf` is evaluated on values stripped with `primal`, so the result is a
plain `Float64` that carries no gradient.

# Arguments
- `dist`: a distribution, or any object with `cdf(dist, x)`.
- `p`: target probability in `[0, 1]`, or its log in `[-Inf, 0]` with
  `tail = :logcdf`, or the log of the survival there with `tail = :logccdf`.

# Keyword arguments
- `tail`: `:lower` (the default) searches the `cdf` for `p`. `:upper` searches
  the `logccdf` for `log1p(-p)`, which is accurate where `1 - cdf` would round
  to zero; `dist` then needs a `logccdf` method. `:logcdf` and `:logccdf` take
  `p` as a log, for a probability or a survival too small for `p` to hold.
- `start`: a point to search from. A good one saves evaluations and does not
  change the answer.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

q = ConvolvedDistributions.cdf_bracket_quantile(Gamma(2.0, 1.5), 0.5)
q ≈ quantile(Gamma(2.0, 1.5), 0.5)

# output

true
```

```jldoctest
using ConvolvedDistributions, Distributions

# A quantile far in the upper tail, where `cdf` is within rounding of one.
p = 1 - 1.0e-12
q = ConvolvedDistributions.cdf_bracket_quantile(
    Exponential(1.0), p; tail = :upper
)
isapprox(q, -log1p(-p); rtol = 1.0e-10)

# output

true
```

```jldoctest
using ConvolvedDistributions, Distributions

# The same quantile from its log survival target, far beyond `1 - p` rounding.
q = ConvolvedDistributions.cdf_bracket_quantile(
    Exponential(1.0), -100.0; tail = :logccdf
)
isapprox(q, 100.0; rtol = 1.0e-10)

# output

true
```
"""
function cdf_bracket_quantile(
        dist, p::Real; tail::Symbol = :lower,
        start::Union{Nothing, Real} = nothing
    )::Float64
    tail in (:lower, :upper, :logcdf, :logccdf) || throw(
        ArgumentError(
            "`tail` must be :lower, :upper, :logcdf or :logccdf, got :$tail."
        )
    )
    log_target = tail in (:logcdf, :logccdf)
    (log_target ? p <= 0 : 0 <= p <= 1) || throw(
        DomainError(
            p, log_target ? "`p` must lie in [-Inf, 0]." :
                "`p` must lie in [0, 1]."
        )
    )
    lo = _support_bound(minimum, dist, -Inf)
    hi = _support_bound(maximum, dist, Inf)
    least, most = tail === :logcdf ? (-Inf, 0.0) :
        tail === :logccdf ? (0.0, -Inf) : (0.0, 1.0)
    p == least && return lo
    p == most && return hi
    # `level` increases, and first reaches `target` at the quantile.
    pf = Float64(primal(p))
    target = tail === :upper ? -log1p(-pf) : tail === :logccdf ? -pf : pf
    level(x) = Float64(
        primal(
            tail === :lower ? cdf(dist, x) : tail === :logcdf ?
                logcdf(dist, x) : -logccdf(dist, x)
        )
    )
    # A law on the integers is only asked for its `cdf` at integers.
    lattice = support_kind(typeof(dist)) === Discrete
    snap = lattice ? round : identity
    x = _search_start(start, lo, hi)
    bracket = _bracket_level(level, target, lo, hi, snap(x), snap)
    return _first_reaching(level, target, bracket..., snap)
end

function _search_start(start, lo, hi)
    x = start === nothing ? NaN : Float64(primal(start))
    isfinite(x) && return clamp(x, lo, hi)
    return isfinite(lo) ? lo : isfinite(hi) ? hi : 0.0
end

# `(a, la, b, lb)` with `la = level(a) < target <= level(b) = lb`, by doubling
# steps from `x`. A quantile at an end of the support, or at infinity, is
# returned as both `a` and `b`.
function _bracket_level(level::F, target, lo, hi, x, snap::S) where {F, S}
    step = iszero(x) || x == lo ? 1.0 : abs(x) / 4
    snap === round && (step = max(round(step), 1.0))
    lx = level(x)
    if lx < target
        while true
            next = min(x + step, hi)
            next > x && isfinite(next) || return hi, target, hi, target
            ln = level(next)
            ln < target || return x, lx, next, ln
            x, lx, step = next, ln, 2step
        end
    end
    while true
        next = max(x - step, lo)
        next < x && isfinite(next) || return lo, target, lo, target
        ln = level(next)
        ln < target && return next, ln, x, lx
        x, lx, step = next, ln, 2step
    end
    return
end

# The smallest `x` in `(a, b]` with `level(x) >= target`, where `la` and `lb`
# are the levels at the ends and `la < target <= lb`.
#
# A step to where the levels put the crossing lands close to it, but leaves the
# end on its other side far away. The next step then goes twice as far as the
# crossing from the near end, which brings in the other one. Where the two do
# not halve the bracket, at a jump or a flat stretch, it is bisected. A jump is
# followed to the float, and a smooth `level` until it no longer changes across
# the bracket.
function _first_reaching(
        level::F, target, a::Float64, la, b::Float64, lb, snap::S
    ) where {F, S}
    lattice = snap === round
    tol = 1.0e-13 * abs(target)
    fa, fb = la - target, lb - target
    # The last end given up, for a quadratic through three points.
    c, fc = NaN, NaN
    slow = bisections = 0
    while lattice ? b - a > 1 : nextfloat(a) < b
        # Around zero no width is small relative to the ends.
        narrow = b - a <= 1.0e-10 * abs(b) || a <= 0 <= b
        !lattice && narrow && fb - fa <= tol && break
        width = b - a
        x = NaN
        if slow < 2
            per_level = width / (fb - fa)
            x = if slow == 0
                _crossing(a, fa, b, fb, c, fc)
            else
                -fa < fb ? a - 2fa * per_level : b - 2fb * per_level
            end
            # Kept off the ends by enough to move the level by half its
            # tolerance, so that the far end closes in too.
            margin = max(4 * eps(max(abs(a), abs(b))), tol / 2 * per_level)
            margin = min(margin, width / 2)
            x = snap(clamp(x, a + margin, b - margin))
        end
        if !(a < x < b)
            # Every other bisection halves the number of floats rather than the
            # width, for a quantile many orders of magnitude inside the bracket.
            bisections += 1
            x = isodd(bisections) ? a + width / 2 : _middle_float(a, b)
            x = lattice ? clamp(round(x), a + 1, b - 1) :
                clamp(x, nextfloat(a), prevfloat(b))
            slow = 0
        end
        fx = level(x) - target
        if fx < 0
            c, fc, a, fa = a, fa, x, fx
        else
            c, fc, b, fb = b, fb, x, fx
        end
        slow = b - a > width / 2 ? slow + 1 : 0
    end
    return b
end

# Where the levels put the crossing: on the inverse quadratic through three
# points, or on a line where that leaves the bracket.
function _crossing(a, fa, b, fb, c, fc)
    line = a - fa * (b - a) / (fb - fa)
    (isfinite(fc) && fc != fa && fc != fb) || return line
    x = a * fb * fc / ((fa - fb) * (fa - fc)) +
        b * fa * fc / ((fb - fa) * (fb - fc)) +
        c * fa * fb / ((fc - fa) * (fc - fb))
    return a < x < b ? x : line
end

# The float halfway between two others in the order of the floats.
function _middle_float(a::Float64, b::Float64)
    index(x) = (i = reinterpret(Int64, x); i < 0 ? typemin(Int64) - i : i)
    i, j = index(a), index(b)
    m = i + (j >> 1) - (i >> 1)
    return reinterpret(Float64, m < 0 ? typemin(Int64) - m : m)
end

# ---------------------------------------------------------------------------
# The numeric quantile of a law
# ---------------------------------------------------------------------------

function _validate_quantile_p(p::Real; check_nan::Bool = true)
    0 <= p <= 1 || !check_nan && isnan(p) ||
        throw(ArgumentError("p must be in [0, 1], got $p"))
    return nothing
end

# `quantile` of every law: the ends of the support, which some closed forms
# refuse, then the per-law `generic`, such as `convolved_quantile`.
function _direct_quantile(d, p, generic::F) where {F}
    _validate_quantile_p(p)
    p == 0 && return minimum(d)
    p == 1 && return maximum(d)
    return generic(d, _parts(d), p, d.method)
end

# Above this a continuous quantile is found from the log survival, which
# resolves the levels next to one. A lattice law keeps the `cdf`, where a level
# equal to one of its steps compares exactly, unless the `cdf` rounds to below
# the level however far out.
const _QUANTILE_UPPER = 0.9

# The quantile of a law with no closed form. A law on the integer lattice has an
# integer quantile, which carries no derivative. At an end of the support the
# quantile is that end.
function _numeric_quantile(d, p::Real)
    q, density = _quantile_search(d, p)
    support_kind(typeof(d)) === Discrete && return q
    iszero(density) && return float(q)
    return _with_derivatives(_level_miss, q, density, d, p)
end
_level_miss(q, d, p) = p - cdf(d, q)

@doc raw"""

    root_with_derivatives(miss, q, slope, args...)

The root `q` of `miss(q, args...)` with the derivatives that `args` give it.

A root found by a search, such as a quantile found from its `cdf`, has the right
value and no derivative.
This returns the same value, and derivatives of any order with ForwardDiff
nested in itself, or once in Enzyme or Mooncake.

# Arguments
- `miss`: a function that is zero at the root and falls as `q` grows, such as
  `(q, d, p) -> p - cdf(d, q)`. It must not capture a number that is fitted;
  pass that in `args`.
- `q`: the root, found on plain numbers.
- `slope`: how fast `miss` falls there, also a plain number. For a quantile it
  is the density at `q`.
- `args`: what the root depends on.

Find `q` and `slope` in one function wrapped in
`EpiAwareADTools.nondifferentiable`.
No backend then differentiates the search, and a compiled ReverseDiff tape runs
it again at new values.

# Examples
```jldoctest
using ConvolvedDistributions, ForwardDiff
using ConvolvedDistributions: root_with_derivatives

# The square root of `x`, from a root found by hand.
root(x) = root_with_derivatives((q, x) -> x - q^2, 3.0, 6.0, x)
slope(x) = ForwardDiff.derivative(root, x)

(root(9.0), slope(9.0), ForwardDiff.derivative(slope, 9.0)) .≈
    (3, 1 / 6, -1 / 108)

# output

(true, true, true)
```

See also: [`cdf_bracket_quantile`](@ref)
"""
function root_with_derivatives(
        miss::F, q, slope, args::Vararg{Any, N}
    ) where {F, N}
    y = _with_derivatives(miss, q, slope, args...)
    return _may_be_nested(y) ? _derivative_step(miss, y, slope, args...) : y
end
# Enzyme cannot tell when it is inside itself, so its extension says that any
# plain number might be. The laws here do not compile that way, so their
# quantiles go without the step it costs.
_may_be_nested(y) = false

function _with_derivatives(
        miss::F, q, slope, args::Vararg{Any, N}
    ) where {F, N}
    y = _derivative_step(miss, q, slope, args...)
    for _ in 2:(_orders(typeof(y)) + _hidden_orders(y))
        y = _derivative_step(miss, y, slope, args...)
    end
    return y
end
# Each step is zero in value and makes one more order of derivative right.
function _derivative_step(miss::F, q, slope, args::Vararg{Any, N}) where {F, N}
    left = miss(q, args...)
    return q + (left - primal(left)) / slope
end
# How many times over a number is differentiated.
_orders(::Type) = 1
_orders(::Type{<:Dual{<:Any, V}}) where {V} = 1 + _nested(V)
_nested(::Type{V}) where {V} = V <: AbstractFloat ? 0 : _orders(V)
# Enzyme or Mooncake around ForwardDiff does not show in the type. Their
# extensions add that.
_hidden_orders(y) = 0

# The quantile and the density there, on primal values and with no derivative.
# The density is zero for a count and at an end of the support. Where it is zero
# inside the support the derivative has no bound, so it is held just above.
@noinline function _quantile_search(d, p::Real)
    level = Float64(primal(p))
    dp = _primal_law(d)
    lattice = support_kind(typeof(d)) === Discrete
    search(tail) = cdf_bracket_quantile(
        dp, level; start = _quantile_start(dp, level), tail
    )
    if lattice
        q = search(:lower)
        isfinite(q) || (q = search(:upper))
        return (isfinite(q) ? Int(q) : q), 0.0
    end
    q = search(level > _QUANTILE_UPPER ? :upper : :lower)
    minimum(dp) < q < maximum(dp) || return q, 0.0
    return q, max(Float64(primal(pdf(dp, q))), floatmin(Float64))
end

# Where to search from: the components' own quantiles combined.
_quantile_start(d, p) = _window_quantile(d, p)
function _quantile_start(d::Ratio, p)
    signed = minimum(d.x) < 0 || minimum(d.y) < 0
    return signed ? nothing : _window_quantile(d, p)
end
_quantile_start(d::Mixed, p) = _window_quantile(_representative(d), p)
function _quantile_start(d::Compound, p)
    return _window_quantile(d.count, p) * _window_quantile(d.summand, 0.5)
end

# ---------------------------------------------------------------------------
# The Nelder-Mead inversion, whose method is in the Optimization extension
# ---------------------------------------------------------------------------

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

Called as `quantile_initial_guess(d, p)`, gives an `initial_guess` for
[`quantile_by_optimisation`](@ref), as a length-1 vector.
It serves only that function: a method for your own law does not change where
`quantile` searches.

It has a method for each law of the package, and throws an `ArgumentError` for a
`p` outside `[0, 1]`.

See also: [`quantile_by_optimisation`](@ref)
"
function quantile_initial_guess end

# On the integer lattice a guess between two integers is outside the support.
_discrete_guess(::Distributions.DiscreteUnivariateDistribution, guess::Real) =
    round(guess)
_discrete_guess(::UnivariateDistribution, guess::Real) = guess

function quantile_initial_guess(d::Convolved, p::Real)
    _validate_quantile_p(p)
    return [_over_parts(+, c -> float(quantile(c, p)), d.components)]
end

function quantile_initial_guess(d::Difference, p::Real)
    _validate_quantile_p(p)
    return [_discrete_guess(d, mean(d) + std(d) * quantile(Normal(), p))]
end

function quantile_initial_guess(d::Product, p::Real)
    _validate_quantile_p(p)
    guess = mean(d) + std(d) * quantile(Normal(), p)
    dmin = minimum(d)
    clamped = isfinite(dmin) ? max(guess, nextfloat(float(dmin))) : guess
    return [_discrete_guess(d, clamped)]
end

function quantile_initial_guess(d::Ratio, p::Real)
    _validate_quantile_p(p)
    g = float(quantile(d.x, p)) / float(quantile(d.y, 1 - p))
    isfinite(g) && return [g]
    m = float(quantile(d.x, 0.5)) / float(quantile(d.y, 0.5))
    return [isfinite(m) ? m : zero(m)]
end

function quantile_initial_guess(d::Compound, p::Real)
    _validate_quantile_p(p)
    guess = mean(d) + std(d) * quantile(Normal(), p)
    clamped = max(guess, float(minimum(d)))
    return [_discrete_guess(d, clamped)]
end
