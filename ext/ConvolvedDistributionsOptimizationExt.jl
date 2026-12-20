module ConvolvedDistributionsOptimizationExt

# Optional Nelder-Mead inverse-CDF: `quantile_by_optimisation`, for a
# distribution the core package cannot invert itself.
#
# A continuous `Convolved`, `Difference`, `Product`, `Ratio` or `Compound`
# is inverted in core by a bracketed solve on its `cdf`
# (`_quantile_by_bracket`), which needs no solver package. This extension
# keeps the Nelder-Mead solve for an integer-lattice fold whose exact lattice
# scan is unreachable, and for callers of `quantile_by_optimisation` on their
# own distribution. The solver stack (Optimization.jl + OptimizationOptimJL.jl)
# is a weak dependency.
# Ported from CensoredDistributions `src/utils/quantile_optimization.jl`.
#
# For a `Discrete`-typed `d` this inverts an EXACT cdf but
# still returns a non-lattice `Float64`, not the exact integer quantile
# (a lattice-scan quantile would give that).

using ConvolvedDistributions: Convolved, Difference, Product, Ratio, Compound,
    _validate_quantile_p
import ConvolvedDistributions: quantile_by_optimisation, quantile_initial_guess,
    _lattice_numeric_quantile
using Distributions: UnivariateDistribution, cdf, insupport
using Optimization: OptimizationFunction, OptimizationProblem, solve,
    ReturnCode
using OptimizationOptimJL: NelderMead

# Log-odds transform used to steepen the tail objective below. Clamping
# keeps the residual finite when `cdf` under/overflows to exactly 0 or 1
# (or drifts just outside [0, 1] through quadrature error).
function _clamped_logit(p::Real)
    pf = float(p)
    pc = clamp(pf, eps(typeof(pf)), 1 - eps(typeof(pf)))
    return log(pc) - log1p(-pc)
end

# Minimises the squared log-odds residual, not the plain squared residual
# on `cdf`, because the latter is nearly flat in `q` in the far tails and
# the solve stopped early there.
function quantile_by_optimisation(
        d::UnivariateDistribution, p::Real,
        initial_guess::AbstractVector{<:Real};
        postprocess = identity, check_nan::Bool = true,
        solver = NelderMead(), atol::Real = 1.0e-8, rtol::Real = 1.0e-8,
        maxiters::Integer = 10000, solve_kwargs...
    )
    _validate_quantile_p(p; check_nan)

    # Boundary cases are exact: the support ends.
    p == 0 && return postprocess(minimum(d))
    p == 1 && return postprocess(maximum(d))

    target = _clamped_logit(p)
    objective = function (q, _)
        q_val = q[1]
        # Outside the support, apply a large penalty (growing with the
        # distance to the nearest finite support end) to guide the
        # optimisation back inside. 1e10 dominates the in-support
        # objective, which the logit clamp caps near (2 * logit(eps))^2
        # ~ 5e3.
        if !insupport(d, q_val)
            min_d = minimum(d)
            max_d = maximum(d)

            penalty = 1.0e10
            if q_val < min_d && isfinite(min_d)
                penalty += (q_val - min_d)^2
            elseif q_val > max_d && isfinite(max_d)
                penalty += (q_val - max_d)^2
            else
                penalty += q_val^2
            end
            return penalty
        end
        return (_clamped_logit(cdf(d, q_val)) - target)^2
    end

    optfun = OptimizationFunction(objective)
    prob = OptimizationProblem(optfun, initial_guess, nothing)

    sol = solve(
        prob, solver; abstol = atol, reltol = rtol, maxiters, solve_kwargs...
    )

    if sol.retcode == ReturnCode.Success || sol.retcode == ReturnCode.Default
        return postprocess(sol.u[1])
    end
    error("Quantile optimization failed to converge for p = $p")
end

# The integer-lattice arm of the numeric quantile: a Nelder-Mead solve from
# the normal-approximation guess.
function _lattice_numeric_quantile(
        d::Union{Convolved, Difference, Product, Ratio, Compound}, p::Real
    )
    return quantile_by_optimisation(d, p, quantile_initial_guess(d, p))
end

end # module
