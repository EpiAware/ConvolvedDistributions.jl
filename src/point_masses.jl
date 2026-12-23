# Continuous laws with point masses at the ends of their support, as a censored
# delay has. A mass adds a term of its own to an integral over the law, and
# what is left between the masses has a density.

# The point masses of `d`, as `(place, mass)`, on live values.
_masses(d) = ()
_masses(d::Distributions.Censored{<:ContinuousUnivariateDistribution}) = (
    _lower_mass(d.uncensored, d.lower)...,
    _upper_mass(d.uncensored, d.upper)...,
)
_lower_mass(d, ::Nothing) = ()
_lower_mass(d, x) = ((x, cdf_ad_safe(d, x)),)
_upper_mass(d, ::Nothing) = ()
_upper_mass(d, x) = ((x, _survival(d, x)),)
_masses(d::Distributions.AffineDistribution) =
    map(((x, m),) -> (d.μ + d.σ * x, m), _masses(d.ρ))

# The law between the masses. It holds less than all of the mass.
_between_masses(d) = d
function _between_masses(
        d::Distributions.Censored{<:ContinuousUnivariateDistribution}
    )
    inner = d.uncensored
    lo = d.lower === nothing ? minimum(inner) : _max2(d.lower, minimum(inner))
    hi = d.upper === nothing ? maximum(inner) : _min2(d.upper, maximum(inner))
    return _Between(inner, lo, hi)
end
_between_masses(d::Distributions.AffineDistribution) =
    isempty(_masses(d.ρ)) ? d :
    Distributions.AffineDistribution(d.μ, d.σ, _between_masses(d.ρ))

# The part of `inner` on `[lo, hi]`, not scaled up to a mass of one.
struct _Between{D <: ContinuousUnivariateDistribution, A <: Real, B <: Real} <:
    ContinuousUnivariateDistribution
    inner::D
    lo::A
    hi::B
end
Distributions.partype(d::_Between{D, A, B}) where {D, A, B} =
    promote_type(safe_partype(d.inner), A, B)
Base.minimum(d::_Between) = d.lo
Base.maximum(d::_Between) = d.hi
Distributions.insupport(d::_Between, x::Real) = d.lo <= x <= d.hi
occurrence_probability(d::_Between) = _segment_mass(d.inner, d.lo, d.hi)
_has_survival(::_Between) = true
density_breaks(d::_Between) = density_breaks(d.inner)
_has_shape(d::_Between) = _has_shape(d.inner)
function Distributions.pdf(d::_Between, x::Real)
    f = pdf_ad_safe(d.inner, x)
    return insupport(d, x) ? f : zero(f)
end
Distributions.logpdf(d::_Between, x::Real) = log(pdf(d, x))
Distributions.cdf(d::_Between, x::Real) =
    _segment_mass(d.inner, d.lo, _min2(_max2(x, d.lo), d.hi))
Distributions.ccdf(d::_Between, x::Real) =
    _segment_mass(d.inner, _max2(_min2(x, d.hi), d.lo), d.hi)
_asks_quantile(d::_Between) = _asks_quantile(d.inner)
# Where the CDF reaches `p`, which it does up to the mass of the law.
function Distributions.quantile(d::_Between, p::Real)
    F = cdf(d.inner, d.lo) + p
    return clamp(quantile(d.inner, min(F, one(F))), d.lo, d.hi)
end
_primal_law(d::_Between) =
    _Between(_primal_law(d.inner), primal(d.lo), primal(d.hi))

# A law with its masses, for its CDF and survival through the AD-safe ones of
# the delay inside it.
_with_masses(d) = d
_with_masses(d::Distributions.Censored{<:ContinuousUnivariateDistribution}) =
    _WithMasses(d.uncensored, minimum(d), maximum(d))
_with_masses(d::Distributions.AffineDistribution) = isempty(_masses(d.ρ)) ? d :
    Distributions.AffineDistribution(d.μ, d.σ, _with_masses(d.ρ))

struct _WithMasses{
        D <: ContinuousUnivariateDistribution, A <: Real, B <: Real,
    } <: ContinuousUnivariateDistribution
    inner::D
    lo::A
    hi::B
end
Distributions.partype(d::_WithMasses{D, A, B}) where {D, A, B} =
    promote_type(safe_partype(d.inner), A, B)
Base.minimum(d::_WithMasses) = d.lo
Base.maximum(d::_WithMasses) = d.hi
# There is a mass at the lower end.
_none_below(d::_WithMasses, x) = primal(x) < primal(d.lo)
function Distributions.pdf(d::_WithMasses, x::Real)
    f = pdf_ad_safe(d.inner, x)
    return d.lo < x < d.hi ? f : zero(f)
end
Distributions.logpdf(d::_WithMasses, x::Real) = log(pdf(d, x))
function Distributions.cdf(d::_WithMasses, x::Real)
    F = cdf_ad_safe(d.inner, x)
    return x < d.lo ? zero(F) : x >= d.hi ? one(F) : F
end
function Distributions.ccdf(d::_WithMasses, x::Real)
    S = _survival(d.inner, x)
    return x < d.lo ? one(S) : x >= d.hi ? zero(S) : S
end

# Whether `d` has point masses that `_masses` does not give, as a sum does of
# which every part has some. No integral over it can see them.
_hides_masses(d) = false
_has_masses(d) = !isempty(_masses(d)) || _hides_masses(d)
_hides_masses(d::Convolved) = all(_has_masses, d.components)
_hides_masses(d::Union{Difference, Product, Ratio}) =
    _has_masses(d.x) && _has_masses(d.y)
_hides_masses(d::UnivariateMixture) = any(_hides_masses, components(d))
_hides_masses(d::Distributions.Truncated) = _has_masses(d.untruncated)

# An integral over a mixture is the sum of those over its parts, so a mixture
# with point masses is taken a part at a time.
_has_masses(d::UnivariateMixture) = any(_has_masses, components(d))
_mixes_masses(d) = false
_mixes_masses(d::UnivariateMixture) =
    any(c -> _has_masses(c) || !isempty(density_breaks(c)), components(d))
# Only for where the bulk of the mixture is.
function _between_masses(d::UnivariateMixture)
    _has_masses(d) || return d
    return Distributions.MixtureModel(map(_uncensored, components(d)), probs(d))
end
_uncensored(d) = d
_uncensored(d::Distributions.Censored) = d.uncensored
# `Distributions` fails to bracket one whose CDF jumps past the level.
_float_quantile(d::UnivariateMixture, p) = _has_masses(d) ?
    cdf_bracket_quantile(d, p) : float(quantile(d, p))
_none_below(d::UnivariateMixture, x) = _has_masses(d) ?
    primal(x) < primal(minimum(d)) : primal(x) <= primal(minimum(d))

function _mixture_integral(q, op, quad::F, C, R, z, tlo, thi, points) where {F}
    total = zero(_pair_float(C, R, typeof(float(z))))
    if _mixes_masses(C)
        for (c, p) in zip(components(C), probs(C))
            lo, hi = _max2(tlo, minimum(c)), _min2(thi, maximum(c))
            own = _part_points(c, points, true)
            total += p * _pair_integral(q, op, quad, c, R, z, lo, hi, own)
        end
        return total
    end
    for (r, p) in zip(components(R), probs(R))
        own = _part_points(r, points, false)
        total += p * _pair_integral(q, op, quad, C, r, z, tlo, thi, own)
    end
    return total
end
# The points of a pair with a part in place of `C` or of `R`.
@noinline function _part_points(part, p::_PairPoints{P}, of_c::Bool) where {P}
    d = _between_masses(part)
    x = _mesh_points(d, P)
    a, b = _mesh_powers(d, x), _peak_powers(d, x)
    return of_c ? _PairPoints{P}(x, p.r, a, p.rpowers, b, p.rpeaks) :
        _PairPoints{P}(p.c, x, p.cpowers, a, p.cpeaks, b)
end

# The two halves of a sum. Where every delay in one of them has point masses, a
# delay with some is on its own instead, so that the others keep one without.
function _groups(c::Tuple)
    first_half, second_half = _halves(c)
    _hides_masses(first_half) && return (first(c),), Base.tail(c)
    _hides_masses(second_half) && return Base.front(c), (last(c),)
    return first_half, second_half
end
_hides_masses(c::Tuple) = length(c) > 1 && all(_has_masses, c)

# The terms of an integral of `_pair_integral` for the masses of `C`, and for a
# density those of `R`. `S` and `D` are the laws between the masses. The density
# of two masses that meet is infinite at a point and is left out.
function _mass_terms(q, op, C, R, D, S, z, tlo, thi)
    of_c = sum(_masses(C); init = 0.0) do (t, m)
        primal(tlo) <= primal(t) <= primal(thi) || return zero(t * m * z)
        return m * _kernel_anywhere(q, op, S, z, t)
    end
    q isa _Density || return of_c
    return of_c + sum(_masses(R); init = 0.0) do (r, m)
        t = _inverse(op, z, r)
        # The density is that just above `z`, so of the two ends of `C` the one
        # that `t` moves past is left out.
        up = op isa _Quotient ? primal(r) < 0 : !(op isa _Gap)
        inside = up ? primal(tlo) <= primal(t) < primal(thi) :
            primal(tlo) < primal(t) <= primal(thi)
        inside && isfinite(primal(t)) || return zero(t * m)
        return m * pdf_ad_safe(D, t) * _inverse_slope(op, z, r) *
            _density_weight(op, t)
    end
end
# The kernel where the partner of `t` may be past the support.
function _kernel_anywhere(q, op, R, z, t)
    r = _partner(op, z, t)
    k = zero(float(r))
    primal(r) < primal(minimum(R)) && return k + _saturated(q, R, false)
    primal(r) >= primal(maximum(R)) && return k + _saturated(q, R, true)
    return k + _kernel(q, op, R, t, r)
end

# A delay with point masses at its ends, as `censored` gives, is integrated with
# them. A sum of only such delays has masses inside its support too, which an
# outer integral cannot see.
function _check_masses(d, residual::Tuple)
    # A count beside them is summed over, not integrated.
    _mixed_slot(_residual_pair(d, residual)) === nothing || return nothing
    length(residual) > 1 && any(_hides_masses, _nested_parts(d, residual)) ||
        return nothing
    throw(
        ArgumentError(
            "$(nameof(typeof(d))) of components $(_family_names(d)) would " *
                "integrate over a combination of delays that all have point " *
                "masses, which quadrature cannot see; combine each of them " *
                "with a delay that has none first"
        )
    )
end
_nested_parts(d, residual) = residual
function _nested_parts(d::Convolved, residual)
    length(residual) > 2 || return residual
    first_half, second_half = _groups(residual)
    return (
        _rest_distribution(first_half, d.method),
        _rest_distribution(second_half, d.method),
    )
end
