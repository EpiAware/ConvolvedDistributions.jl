# The exact fold of one integer-lattice component `D` with one other component
# `C`, for a sum, a difference or a product.
#
# With `D` written as point masses, the convolution integral is a sum over its
# lattice,
#   f_Z(z) = Σ_k P(D = k) f_C(c) |dc/dz|,
#   F_Z(z) = Σ_k P(D = k) P(C on the side of c where Z <= z),
# where `c` is the value of `C` that gives `Z = z` when `D = k`. `C` is
# evaluated pointwise and never integrated, so the only error is the tail of an
# unbounded `D` beyond `_CONVOLVED_TAIL`.
#
# `_mixed_slot` (interface.jl) says which component is `D`. Each operation
# supplies `c` and, where they differ from the defaults, the side, the density
# and the lattice.

_fold_pair(d::Convolved) = d.components
_fold_pair(d::Union{Difference, Product}) = (d.x, d.y)

function _mixed_slot(d::Union{Convolved, Difference, Product})
    return _mixed_slot(_fold_pair(d))
end

_fold_inverse(::Convolved, ::Val, z, k) = z - k
_fold_inverse(::Difference, ::Val{1}, z, k) = k - z
_fold_inverse(::Difference, ::Val{2}, z, k) = z + k
_fold_inverse(::Product, ::Val, z, k) = z / k

# The point of `C` to read for the lattice point `k`. A point of a discrete `C`
# that rounding moved off an atom is put back on it, as `1.1 - 1` is not `0.1`
# in floating point.
_fold_argument(d, slot, C, z, k) = _fold_inverse(d, slot, z, k)
function _fold_argument(d, slot, C::DiscreteUnivariateDistribution, z, k)
    c = _fold_inverse(d, slot, z, k)
    cp = float(primal(c))
    isfinite(cp) || return c
    # Subtracting loses digits relative to its terms, and dividing does not.
    size = d isa Product ? abs(cp) : max(abs(oftype(cp, primal(z))), abs(k))
    return oftype(float(c), _nearby_atom(C, cp, 4 * eps(size)))
end

# The atom of `C` within `tol` of `c`, or `c` if there is none.
_nearby_atom(C, c, tol) = c
_nearby_atom(C::Dirac, c, tol) = _snap(C.value, c, tol)
_nearby_atom(C::Distributions.Truncated, c, tol) =
    _nearby_atom(C.untruncated, c, tol)
function _nearby_atom(C::DiscreteNonParametric, c, tol)
    atoms = support(C)
    i = searchsortedfirst(atoms, c - tol)
    return i > length(atoms) ? c : _snap(atoms[i], c, tol)
end
function _snap(atom, c, tol)
    a = oftype(c, primal(atom))
    return abs(a - c) <= tol ? a : c
end

# `D - C <= z` is `C >= k - z`, so a discrete minuend reads the upper tail, with
# the atom of a discrete `C` at `k - z` itself.
_fold_below(::Any, ::Val, C, c) = cdf_ad_safe(C, c)
_fold_below(::Difference, ::Val{1}, C, c) = ccdf_ad_safe(C, c)
function _fold_below(
        ::Difference, ::Val{1}, C::DiscreteUnivariateDistribution, c
    )
    return ccdf_ad_safe(C, c) + pdf_ad_safe(C, c)
end

# `z = k c` scales a density by `1 / k` but not a probability mass, which is
# what a discrete `C` off the integer lattice has.
_fold_density(::Any, C, c, k) = pdf_ad_safe(C, c)
_fold_density(::Product, C, c, k) = pdf_ad_safe(C, c) / k
function _fold_density(::Product, C::DiscreteUnivariateDistribution, c, k)
    return pdf_ad_safe(C, c)
end

_fold_lattice(::Any, D) = _lattice_range(_mixed_discrete_window(D)...)
# `P(D = 0)` is zero by construction, but the `k = 0` term would divide by zero.
function _fold_lattice(::Product, D)
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    return max(t0, 1), t1
end

# The effective lattice window of `D`: its support, with an unbounded end
# clamped at the `_CONVOLVED_TAIL` quantile as `_finite_window` clamps an
# integration component. `float` keeps the pair type-stable.
function _mixed_discrete_window(D::UnivariateDistribution)
    dmin = minimum(D)
    dmax = maximum(D)
    lo = isfinite(dmin) ? float(dmin) :
        Float64(_window_quantile(D, _CONVOLVED_TAIL))
    hi = isfinite(dmax) ? float(dmax) :
        Float64(_window_quantile(D, 1 - _CONVOLVED_TAIL))
    return lo, hi
end

# Whether the density at `z` is zero without summing. A discrete `C` can have an
# atom at an end of the support, which rounding can put just outside `z`.
_mixed_pdf_outside(d, z::Real, C) = z <= minimum(d) || z >= maximum(d)
_mixed_pdf_outside(d, z::Real, C::DiscreteUnivariateDistribution) = false

# Whether `y` lies inside the support of `C`, on primal values.
function _within_support(C, y)
    yp = Float64(primal(y))
    return Float64(primal(minimum(C))) <= yp <= Float64(primal(maximum(C)))
end

# The part of `t0:t1` that `inside` admits. It is contiguous because `C`'s
# argument is monotone in the lattice point. A density outside its support is
# zero, but reverse-mode backends carry a `NaN` gradient through it (the shape
# of a `Gamma` below zero, say), so those terms must not enter the sum.
function _restrict_to_support(inside::F, t0::Int, t1::Int) where {F}
    lo = t0
    while lo <= t1 && !inside(lo)
        lo += 1
    end
    hi = t1
    while hi >= lo && !inside(hi)
        hi -= 1
    end
    return lo, hi
end

_mixed_pdf(::Nothing, d, z::Real) = _numeric_pdf(d, z)
function _mixed_pdf(slot::Val, d, z::Real)
    isnan(z) && return convert(float(typeof(z)), NaN)
    D, C = _split_mixed(slot, _fold_pair(d))
    _mixed_pdf_outside(d, z, C) && return zero(float(typeof(z)))
    t0, t1 = _fold_lattice(d, D)
    t0, t1 = _restrict_to_support(
        k -> _within_support(C, _fold_argument(d, slot, C, z, k)), t0, t1
    )
    t1 < t0 && return zero(float(typeof(z)))
    return _lattice_sum(t0, t1) do k
        pdf_ad_safe(D, k) *
            _fold_density(d, C, _fold_argument(d, slot, C, z, k), k)
    end
end

_mixed_cdf(::Nothing, d, z::Real) = _numeric_cdf(d, z)
function _mixed_cdf(slot::Val, d, z::Real)
    isnan(z) && return convert(float(typeof(z)), NaN)
    D, C = _split_mixed(slot, _fold_pair(d))
    z < minimum(d) && !(C isa DiscreteUnivariateDistribution) &&
        return zero(float(typeof(z)))
    z >= maximum(d) &&
        return _occ_as(float(typeof(z)), occurrence_probability(d))
    t0, t1 = _fold_lattice(d, D)
    t1 < t0 && return zero(float(typeof(z)))
    result = _lattice_sum(t0, t1) do k
        pdf_ad_safe(D, k) *
            _fold_below(d, slot, C, _fold_argument(d, slot, C, z, k))
    end
    return clamp(result, zero(result), one(result))
end
