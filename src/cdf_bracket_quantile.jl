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
    cdf_bracket_quantile(dist, p; maxexpand = 1024, niter = 60)

Quantile of `dist` at probability `p`, found by bracketing and bisecting its
`cdf`.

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
Any other error, including a `MethodError` from `cdf`, propagates.

This is a local search rather than a root-finding dependency: it is one short
monotone loop over a constant window, and it keeps this package free of a
direct `Roots.jl` dependency.

# Arguments
- `dist`: a distribution, or any object with `cdf(dist, x)`.
- `p`: target probability in `[0, 1]`.

# Keyword arguments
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
"""
function cdf_bracket_quantile(
        dist, p::Real; maxexpand::Int = 1024, niter::Int = 60
    )
    zero(p) <= p <= one(p) ||
        throw(DomainError(p, "`p` must lie in [0, 1]."))
    lo = _support_bound(minimum, dist, -Inf)
    hi = _support_bound(maximum, dist, Inf)
    F(x) = float(primal(cdf(dist, x)))
    if isfinite(lo) && isfinite(hi)
        a, b = lo, hi
    else
        anchor = isfinite(lo) ? lo : (isfinite(hi) ? hi : 0.0)
        dir = if isfinite(lo)
            1.0
        elseif isfinite(hi)
            -1.0
        else
            F(anchor) < p ? 1.0 : -1.0
        end
        step = 1.0
        prev = anchor
        x = anchor + dir * step
        for _ in 1:maxexpand
            (dir > 0 ? F(x) >= p : F(x) <= p) && break
            prev = x
            step *= 2
            x = anchor + dir * step
        end
        a, b = dir > 0 ? (prev, x) : (x, prev)
    end
    for _ in 1:niter
        mid = (a + b) / 2
        if F(mid) < p
            a = mid
        else
            b = mid
        end
    end
    return (a + b) / 2
end
