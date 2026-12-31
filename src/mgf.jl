# ============================================================================
# Moment generating function of the combination types
# ============================================================================
#
# `Distributions.mgf(d, t) = E[exp(t X)]` for `Convolved`, `Difference` and
# `Compound`. A sum multiplies the mgfs of its independent parts, a difference
# evaluates the subtrahend at `-t`, and a compound sum composes the count's
# pgf with the summand's mgf. A component without an mgf in Distributions.jl
# (`LogNormal`, `Weibull`, `Beta`, ...) gets one by quadrature over its
# quantile panels, which is exact to about 1e-12 where the mgf is finite.

# The mgf of one component: its own `Distributions.mgf` where it has one, the
# pgf at `exp(t)` for a count law, and quadrature otherwise.
function _mgf(c, t::Real)
    return applicable(mgf, c, t) ? mgf(c, t) :
        _mgf_fallback(c, t)
end

_mgf_fallback(c::DiscreteUnivariateDistribution, t::Real) = pgf(c, exp(t))

function _mgf_fallback(c, t::Real)
    _check_law_methods(c, "the mgf by quadrature")
    # The integral is finite for sure only where `exp(t x)` decays across the
    # unbounded side of the support; anything else may diverge (a `LogNormal`
    # at `t > 0`), and quadrature would return a finite wrong number.
    if !((t <= 0 && isfinite(minimum(c))) || (t >= 0 && isfinite(maximum(c))))
        throw(
            ArgumentError(
                "mgf($(typeof(c)), $t) has no closed form in " *
                    "Distributions.jl and its quadrature is only taken where " *
                    "it converges: t <= 0 for a law bounded below, t >= 0 " *
                    "for one bounded above"
            )
        )
    end
    return _expectation(x -> exp(t * x), c, _decay_points(c, t))
end
# `exp(t x)` falls from the bounded end of the law like the survival of an
# `Exponential` with mean `1 / |t|`.
@noinline function _decay_points(c, t)
    rate = abs(Float64(primal(t)))
    s = Float64(primal(t < 0 ? minimum(c) : maximum(c)))
    rate > 0 && isfinite(s) || return _NO_POINTS
    distances = map(p -> -log1p(-p) / rate, _MESH_LEVELS)
    return t < 0 ? map(u -> s + u, distances) :
        map(u -> s - u, reverse(distances))
end

@doc raw"""
    mgf(d::Convolved, t)

Moment generating function ``E[e^{tX}]`` of a sum of independent components:
the product of the component mgfs.
A component without an mgf in Distributions.jl is integrated numerically, where
that integral converges: `t <= 0` for a law bounded below and `t >= 0` for one
bounded above, otherwise an `ArgumentError` is raised.

# Arguments
- `d`: The sum.
- `t`: The argument of the mgf.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = convolved(Gamma(2.0, 1.0), Gamma(3.0, 1.0))
mgf(d, -0.1) ≈ mgf(Gamma(5.0, 1.0), -0.1)

# output

true
```
"""
mgf(d::Convolved, t::Real) = _over_parts(*, c -> _mgf(c, t), d.components)

@doc raw"""
    mgf(d::Difference, t)

Moment generating function of ``X - Y``: ``M_X(t) M_Y(-t)``.
The two mgfs follow the rules of `mgf(::Convolved, t)`.

# Arguments
- `d`: The difference.
- `t`: The argument of the mgf.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = difference(Normal(1.0, 1.0), Normal(0.0, 2.0))
mgf(d, 0.3) ≈ mgf(Normal(1.0, sqrt(5.0)), 0.3)

# output

true
```
"""
mgf(d::Difference, t::Real) = _mgf(d.x, t) * _mgf(d.y, -t)

@doc raw"""
    mgf(d::Compound, t)

Moment generating function of a compound sum: the count's probability
generating function evaluated at the summand's mgf, ``\mathrm{pgf}_N(M_X(t))``.

# Arguments
- `d`: The compound sum.
- `t`: The argument of the mgf.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = compound(Poisson(2.0), Exponential(1.0))
mgf(d, -0.5) ≈ exp(2.0 * (mgf(Exponential(1.0), -0.5) - 1))

# output

true
```
"""
mgf(d::Compound, t::Real) = pgf(d.count, _mgf(d.summand, t))
