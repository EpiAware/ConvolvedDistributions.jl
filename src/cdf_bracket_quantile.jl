# Quantile by bracketing and bisecting a `cdf`, for components that expose a
# `cdf` but no usable `quantile` (duck-typed components).

# Support bound of `dist` as a plain `Float64`, or `default` when `dist` has no
# `minimum`/`maximum` method. `Base.minimum`/`maximum` exist for any
# iterable, so `applicable` cannot tell a missing support method from a
# present one; only the `MethodError` is swallowed and any other error
# propagates.
function _support_bound(f, dist, default)
    return try
        float(primal(f(dist)))
    catch e
        e isa MethodError ? default : rethrow()
    end
end

@doc raw"""
    cdf_bracket_quantile(dist, p; tail = :lower, maxexpand = 1024, niter = 60)

Quantile of `dist` at probability `p`, found by bracketing and bisecting its
`cdf`, or its `logccdf` with `tail = :upper` or `tail = :logccdf`.

Use this for a duck-typed component that exposes `cdf` (and, optionally,
`minimum` and `maximum`) but no `quantile`.
Every `cdf` value and support bound is stripped with `primal`, so the result
is a plain `Float64` constant on every AD backend: a window or bracket choice
carries no gradient.

The search is monotone.
When both support bounds are finite it bisects between them.
When one is finite it doubles a step outward from that bound until the `cdf`
crosses `p`, then bisects.
When neither is finite it starts at zero and walks in the direction `p` lies.
A missing `minimum` or `maximum` method is read as an unbounded side.
A target of one (log survival `-Inf`) returns `maximum(dist)`.
Any other error, including a `MethodError` from `cdf`, propagates.

This is a local search rather than a root-finding dependency: it is one short
monotone loop over a constant window, and it keeps this package free of a
direct `Roots.jl` dependency.

# Arguments
- `dist`: a distribution, or any object with `cdf(dist, x)`.
- `p`: target probability in `[0, 1]`, or with `tail = :logccdf` the log
  survival target `log(1 - q)` in `[-Inf, 0]`.

# Keyword arguments
- `tail`: `:lower` (the default) brackets the `cdf` against `p`. `:upper`
  brackets the `logccdf` against `log1p(-p)`, which keeps a quantile in the
  upper tail accurate where `1 - cdf` would round to zero; `dist` then needs a
  `logccdf` method. `:logccdf` takes `p` as the log survival target itself, so
  a quantile with survival below about `1.0e-16` stays resolved where
  `log1p(-p)` would lose it.
- `maxexpand`: maximum number of outward doublings, default `1024`.
- `niter`: number of bisection halvings, default `60`.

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
        dist, p::Real; tail::Symbol = :lower, maxexpand::Int = 1024,
        niter::Int = 60
    )
    tail in (:lower, :upper, :logccdf) || throw(
        ArgumentError("`tail` must be :lower, :upper or :logccdf, got :$tail.")
    )
    lp = tail === :logccdf
    (lp ? p <= zero(p) : zero(p) <= p <= one(p)) || throw(
        DomainError(
            p, lp ? "`p` must lie in [-Inf, 0]." : "`p` must lie in [0, 1]."
        )
    )
    lo = _support_bound(minimum, dist, -Inf)
    hi = _support_bound(maximum, dist, Inf)
    (lp ? p == -Inf : p == one(p)) && return hi
    # `F` is increasing and `target` is where it crosses at the quantile.
    if tail === :lower
        F = x -> float(primal(cdf(dist, x)))
        target = float(primal(p))
    else
        F = x -> -float(primal(logccdf(dist, x)))
        target = lp ? -float(primal(p)) : -log1p(-float(primal(p)))
    end
    if isfinite(lo) && isfinite(hi)
        a, b = lo, hi
    else
        anchor = isfinite(lo) ? lo : (isfinite(hi) ? hi : 0.0)
        dir = if isfinite(lo)
            1.0
        elseif isfinite(hi)
            -1.0
        else
            F(anchor) < target ? 1.0 : -1.0
        end
        step = 1.0
        prev = anchor
        x = anchor + dir * step
        for _ in 1:maxexpand
            (dir > 0 ? F(x) >= target : F(x) <= target) && break
            prev = x
            step *= 2
            x = anchor + dir * step
        end
        a, b = dir > 0 ? (prev, x) : (x, prev)
    end
    # Next to a finite end where the density is infinite, a quantile can be many
    # orders of magnitude closer to the end than halvings of the bracket reach.
    while a == lo
        x = lo + (b - lo) / 1024
        lo < x && F(x) >= target || break
        b = x
    end
    while b == hi
        x = hi - (hi - a) / 1024
        x < hi && F(x) < target || break
        a = x
    end
    for _ in 1:niter
        mid = (a + b) / 2
        if F(mid) < target
            a = mid
        else
            b = mid
        end
    end
    return (a + b) / 2
end
