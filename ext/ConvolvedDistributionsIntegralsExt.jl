module ConvolvedDistributionsIntegralsExt

# Optional Integrals.jl backend for the pluggable integration interface.
#
# Loading Integrals.jl adds an `integrate` method for any Integrals.jl
# algorithm, so a user can pass e.g. `QuadGKJL()` or `HCubatureJL()` as the
# `solver` and have that integral routed through an `IntegralProblem`/`solve`.
# Without this extension the package uses its lightweight default
# `GaussLegendre` solver and never touches Integrals.jl.

import ConvolvedDistributions: integrate, gl_integrate, _adaptive_breaks,
    _fixed, _PANEL_GL, primal
using Integrals: Integrals, IntegralProblem, solve
# `AbstractIntegralAlgorithm` is the common supertype of every Integrals.jl
# algorithm (QuadGKJL, HCubatureJL, ...). Reached through Integrals.jl's own
# SciMLBase so the extension needs no separate SciMLBase dependency.
const AbstractIntegralAlgorithm = Integrals.SciMLBase.AbstractIntegralAlgorithm
const QuadGK = Integrals.QuadGK

# Route a scalar integral through Integrals.jl. The integrand is wrapped to
# the `(u, p)` signature Integrals.jl expects (the package's integrands are
# already closed over their parameters, so `p` is unused). `solve(...)[1]`
# returns the scalar integral value, matching the `integrate` contract. The
# solution's value type does not infer, so the result is converted to the type
# of integrand times width, which keeps the caller's return type concrete.
function integrate(
        solver::AbstractIntegralAlgorithm, f::F, lower, upper
    ) where {F}
    prob = IntegralProblem((u, _) -> f(u), (lower, upper))
    ftype = Base.promote_op(f, typeof(lower))
    T = Base.promote_op(*, ftype, typeof(upper - lower))
    return convert(T, solve(prob, solver)[1])::T
end

# `QuadGKJL` over a finite window: adaptive Gauss-Kronrod subdivision decides
# where to split the
# window, and the integral is then summed with a fixed Gauss-Legendre rule on
# each segment. The adaptive pass (`_adaptive_breaks`) runs on primal values
# and carries no derivative of its own, so every AD backend differentiates
# only the fixed-node sum, whose derivative is the derivative of the integral
# up to the adaptive tolerance. The outermost segment ends are the live
# `lower`/`upper`, so the gradient flows through the window bounds.
function integrate(solver::Integrals.QuadGKJL, f::F, lower, upper) where {F}
    # An infinite end has no fixed-node rule: Integrals.jl's variable
    # transformation handles it, as for any other algorithm.
    isfinite(lower) && isfinite(upper) ||
        return invoke(
        integrate, Tuple{AbstractIntegralAlgorithm, Any, Any, Any},
        solver, f, lower, upper
    )
    breaks = _adaptive_breaks(solver, f, lower, upper)
    n = length(breaks)
    n == 0 && return _segment(f, lower, upper)
    acc = _segment(f, lower, _fixed(breaks, 1))
    for i in 1:(n - 1)
        acc += _segment(f, _fixed(breaks, i), _fixed(breaks, i + 1))
    end
    return acc + _segment(f, _fixed(breaks, n), upper)
end

@noinline _segment(f::F, a, b) where {F} = gl_integrate(f, a, b, _PANEL_GL)

# Segment edges of QuadGK's adaptive subdivision, found on primal values.
@noinline function _adaptive_breaks(
        solver::Integrals.QuadGKJL, f::F, lower, upper
    ) where {F}
    lo = Float64(primal(lower))
    hi = Float64(primal(upper))
    hi > lo || return Float64[]
    segbuf = QuadGK.alloc_segbuf(Float64, Float64, Float64)
    QuadGK.quadgk(
        t -> Float64(primal(f(t))), lo, hi;
        order = solver.order, segbuf = segbuf
    )
    edges = sort!(unique!([s.b for s in segbuf]))
    return filter!(b -> lo < b < hi, edges)
end

end
