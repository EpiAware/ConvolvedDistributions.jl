# The exact fold of one integer-lattice component `D` with one other component
# `C`, for a sum, a difference or a product.
#
# With `D` written as point masses, the convolution integral is a sum over its
# lattice,
#   f_Z(z) = Σ_k P(D = k) f_C(c) |dc/dz|,
#   F_Z(z) = Σ_k P(D = k) P(C on the side of c where Z <= z),
# where `c` is the value of `C` that gives `Z = z` when `D = k`. `C` is
# evaluated pointwise and never integrated, and the sum runs until its terms no
# longer count (`_search_range`).
#
# `_mixed_slot` (interface.jl) says which component is `D`. Each operation
# supplies `c` and, where it differs from the default, what it reads there.
#
# A sum or a difference of counts is the same fold, with `C` a count too. A sum
# of several counts takes the last as `D` and the sum of the rest as `C`. With
# other components beside them, `D` is the sum of the counts.
# A product of counts has shorter sums of its own for the density and the CDF
# (Product.jl), and uses this one for the survival.

const _DiscreteLaw = Union{_DiscreteConvolved, _DiscreteDifference}

_fold_pair(d::Convolved) = _count_pair(d.components, d.method)
_fold_pair(d::_DiscreteConvolved) = (
    _rest_distribution(Base.front(d.components), d.method), last(d.components),
)
_fold_pair(d::Union{Difference, Product}) = (d.x, d.y)

function _mixed_slot(d::Union{Convolved, Difference, Product})
    return _mixed_slot(_fold_pair(d))
end
# Several components as the sum of the counts and the sum of the rest, or as
# they are where they are all of one kind.
_count_pair(c::Tuple{Any, Any}, method) = c
function _count_pair(c::Tuple, method)
    counts, rest = _split_counts(c...)
    (isempty(counts) || isempty(rest)) && return c
    return _rest_distribution(counts, method), _rest_distribution(rest, method)
end
_residual_pair(d::Convolved, residual::Tuple) = _count_pair(residual, d.method)
_split_counts() = (), ()
function _split_counts(c, others...)
    counts, rest = _split_counts(others...)
    support_kind(typeof(c)) === Discrete && return (c, counts...), rest
    return counts, (c, rest...)
end

_mixed_slot(d::_DiscreteConvolved) = _count_slot(d.components)
_mixed_slot(::_DiscreteDifference) = Val(2)
_count_slot(::Tuple{Any}) = nothing
_count_slot(::Tuple) = Val(2)

_fold_inverse(::Convolved, ::Val, z, k) = z - k
_fold_inverse(::Difference, ::Val{1}, z, k) = k - z
_fold_inverse(::Difference, ::Val{2}, z, k) = z + k
_fold_inverse(::Product, ::Val, z, k) = z / k

# The point of `C` to read for the lattice point `k`. A point of a discrete `C`
# that rounding moved off an atom is put back on it.
_fold_argument(d, slot, C, z, k) = _fold_inverse(d, slot, z, k)
function _fold_argument(d, slot, C::DiscreteUnivariateDistribution, z, k)
    c = _fold_inverse(d, slot, z, k)
    # Subtracting loses digits relative to its terms, and dividing does not.
    largest = d isa Product ? abs(c) : max(abs(z), abs(k))
    return _nearby_atom(C, c, largest)
end

# The lattice position at which `C` takes the value `c`: `_fold_inverse`
# solved for `k`.
_fold_position(::Convolved, ::Val, z, c) = z - c
_fold_position(::Difference, ::Val{1}, z, c) = z + c
_fold_position(::Difference, ::Val{2}, z, c) = c - z
_fold_position(::Product, ::Val, z, c) = z / c

# What each term reads from `C` at `c`. `D - C <= z` is `C >= k - z`, so a
# discrete minuend reads the other tail, with the atom of a discrete `C` at `c`.
_fold_value(::_Below, d, ::Val, C, c, k) = cdf_ad_safe(C, c)
_fold_value(::_Above, d, ::Val, C, c, k) = ccdf_ad_safe(C, c)
_fold_value(::_Below, ::Difference, ::Val{1}, C, c, k) =
    ccdf_ad_safe(C, c) + _atom(C, c)
_fold_value(::_Above, ::Difference, ::Val{1}, C, c, k) =
    cdf_ad_safe(C, c) - _atom(C, c)
_fold_value(::_Density, d, ::Val, C, c, k) = pdf_ad_safe(C, c)
# `z = k c` scales a density by `1 / k` but not a probability mass, which is
# what a discrete `C` off the integer lattice has.
_fold_value(::_Density, ::Product, ::Val, C, c, k) = pdf_ad_safe(C, c) / k
function _fold_value(
        ::_Density, ::Product, ::Val, C::DiscreteUnivariateDistribution, c, k
    )
    return pdf_ad_safe(C, c)
end

# Whether that can be other than zero, for a probability.
_fold_counts(::_Below, d, ::Val, C, c) = c >= minimum(C)
_fold_counts(::_Above, d, ::Val, C, c) = c < maximum(C)
_fold_counts(::_Below, ::Difference, ::Val{1}, C, c) = c <= maximum(C)
_fold_counts(::_Above, ::Difference, ::Val{1}, C, c) = c > minimum(C)
# A density is zero on both sides; `_restrict_to_support` drops those terms.
_fold_counts(::_Density, d, ::Val, C, c) = true
_fold_counts(::_Density, ::Difference, ::Val{1}, C, c) = true

_atom(C, c) = false
_atom(C::DiscreteUnivariateDistribution, c) = pdf_ad_safe(C, c)

_fold_minimum(::Any, D) = minimum(D)
# `P(D = 0)` is zero by construction, but the `k = 0` term would divide by zero.
_fold_minimum(::Product, D) = max(minimum(D), 1)

# The lattice points the fold sums over: those that can change the result in
# double precision. The mass of `D` past an end bounds what is left out there,
# so an end moves out until that mass is negligible against the largest term
# seen. In a far tail that term is where `C`, not `D`, is near its middle.
# It is found on primal values, so it is a constant to every AD backend.
# This gives the range, the largest term seen and where it is. That term is
# `NaN` where the search was skipped.
@noinline function _search_range(q::_Quantity, d, slot::Val, z)
    D, C = map(_primal_law, _split_mixed(slot, _fold_pair(d)))
    zp = Float64(primal(z))
    bottom, top = Float64(_fold_minimum(d, D)), Float64(maximum(D))
    few = _few_terms(q, d, slot, C, zp, bottom, top)
    few === nothing || return few..., NaN, 0
    t0, t1 = _lattice_range(_mixed_discrete_window(D)...)
    isfinite(bottom) && (t0 = max(t0, ceil(Int, bottom)))
    # A large count is far from the end of its support.
    t1 - t0 > _FEW_TERMS &&
        (t0 = max(t0, floor(Int, _window_quantile(D, _CONVOLVED_TAIL))))
    t1 < t0 && return t0, t1, NaN, 0
    seen = _Seen(0.0, t0, q isa _Density ? 0.0 : 1.0, t0, t1)
    ends = (max(bottom, -1.0e15), min(top, 1.0e15))
    for position in (t0 + (t1 - t0) ÷ 3, t0 + 2 * (t1 - t0) ÷ 3)
        seen = _look(seen, q, d, slot, D, C, zp, float(position), ends)
    end
    if seen.largest < _FOLD_BULK
        for position in _far_positions(d, slot, zp, C)
            seen = _look(seen, q, d, slot, D, C, zp, position, ends)
            seen = _look(seen, q, d, slot, D, C, zp, position + 1, ends)
        end
    end
    # A density can be higher than at the points seen.
    margin = q isa _Density ? 1.0e-3 : 1.0
    cut = margin * _FOLD_CUT * seen.largest
    negligible = cut / max(seen.height, floatmin())
    # A law whose tail barely falls would otherwise run on without end.
    reach = 10 * (t1 - t0 + 1)
    last = Int(min(top, seen.hi + reach))
    first = Int(max(bottom, seen.lo - reach))
    t1 = _first_in(t1, last, k -> !(_count_above(D, k) > negligible))
    t0 = -_first_in(-t0, -first, k -> !(cdf(D, -k - 1) > negligible))
    # Terms on the side of `C`'s support where nothing is read are all zero.
    counts(k) = _fold_counts(q, d, slot, C, _fold_argument(d, slot, C, zp, k))
    t0 = _first_in(t0, t1 + 1, counts)
    t1 = -_first_in(-t1, -t0 + 1, k -> counts(-k))
    return t0, t1, seen.largest, clamp(seen.at, t0, max(t0, t1))
end

# Where what is read from `C` has settled at its limit, zero or one, at an end
# of the range, a term is that limit times the mass of `D`, and `C` is not
# evaluated. Beside a count that varies far more than `C` that is most terms.
function _settled_fold(q::_Quantity, d, slot::Val, z)
    t0, t1, s0, s1 = _settled_range(q, d, slot, z)
    total = _fold(q, d, slot, z, s0, s1)
    D, _ = _split_mixed(slot, _fold_pair(d))
    below, above = _limits(q, d, slot)
    # As the masses one by one: the CDF of a count need not have a gradient.
    masses(a, b) = _lattice_sum(k -> pdf_ad_safe(D, k), a, b)
    s0 > t0 && below == 1 && (total += masses(t0, s0 - 1))
    s1 < t1 && above == 1 && (total += masses(s1 + 1, t1))
    return total
end
@noinline function _settled_range(q::_Quantity, d, slot::Val, z)
    t0, t1, largest, middle = _search_range(q, d, slot, z)
    D, C = map(_primal_law, _split_mixed(slot, _fold_pair(d)))
    # A sum over counts alone is cheap, and a law that may not occur has other
    # limits.
    (
        C isa DiscreteUnivariateDistribution ||
            support_kind(typeof(C)) === Discrete || !(largest > 0) ||
            !isone(occurrence_probability(C))
    ) && return t0, t1, t0, t1
    # Finding where `C` settles costs more than a short sum, unless each value
    # of `C` is itself an integral.
    C isa AbstractConvolvedDistribution || t1 - t0 > _SHORT_SUM ||
        return t0, t1, t0, t1
    zp = Float64(primal(z))
    below, above = _limits(q, d, slot)
    negligible = _FOLD_CUT * largest
    function unsettled(k, limit)
        c = _fold_argument(d, slot, C, zp, k)
        return !_is_settled(q, d, slot, C, c, k, limit, negligible)
    end
    # From each end to the largest term, which is never left out.
    s0 = _first_in(t0, middle, k -> unsettled(k, below))
    s1 = -_first_in(-t1, -middle, k -> unsettled(-k, above))
    return t0, t1, s0, s1
end
_is_settled(q, d, slot, C, c, k, limit, negligible) =
    abs(_fold_value(q, d, slot, C, c, k) - limit) <= negligible
# A density stays small where its law has no mass further out, on either side.
_is_settled(::_Density, d, slot, C, c, k, limit, negligible) =
    pdf(C, c) <= negligible &&
    1.0e3 * min(cdf(C, c), _mass_above(C, c)) <= negligible

# What the value read from `C` tends to as the count goes down and up.
_limits(::_Density, d, slot) = 0, 0
_limits(::_Below, d, slot) = 1, 0
_limits(::_Above, d, slot) = 0, 1
_limits(::_Below, ::Difference, ::Val{2}) = 0, 1
_limits(::_Above, ::Difference, ::Val{2}) = 1, 0

# The whole range the supports leave, where it is short enough to need no search
# for the terms that count.
const _FEW_TERMS = 32
const _SHORT_SUM = 256
function _few_terms(
        ::_Density, d::Union{Convolved, Difference, Product}, slot, C, z,
        bottom, top
    )
    ends = _fold_position(d, slot, z, Float64(primal(minimum(C)))),
        _fold_position(d, slot, z, Float64(primal(maximum(C))))
    return _short_range(max(bottom, minimum(ends)), min(top, maximum(ends)))
end
_few_terms(::_Below, d::Convolved, slot, C, z, bottom, top) = _short_range(
    bottom, min(top, _fold_position(d, slot, z, Float64(primal(minimum(C)))))
)
_few_terms(q, d, slot, C, z, bottom, top) = nothing
# One more at each end, as rounding can move an atom out.
function _short_range(lo, hi)
    isfinite(hi - lo) && hi - lo <= _FEW_TERMS || return nothing
    return floor(Int, lo), ceil(Int, hi)
end

# A duck-typed count need not define `ccdf`.
_count_above(D, k) = _mass_above(D, k)
_count_above(D::UnivariateDistribution, k) = ccdf_ad_safe(D, k)

# Where `_search_range` looks for the largest term, when the middle of `D` has
# none above `_FOLD_BULK`: the lattice points that put `C` at these levels.
const _FOLD_LEVELS = (_CONVOLVED_TAIL, 0.01, 0.5, 0.99, 1 - _CONVOLVED_TAIL)
function _far_positions(d, slot, z, C)
    _bounds_quantiles(C) || return map(_ -> NaN, _FOLD_LEVELS)
    return map(
        x -> _fold_position(d, slot, z, x),
        panel_points(_primal_law(C), _FOLD_LEVELS)
    )
end
const _FOLD_BULK = 1.0e-4

# The share of the largest term that what is left out may come to.
const _FOLD_CUT = 1.0e-11

# The largest term seen so far and its lattice point, the largest value of `C`,
# and the range of lattice points looked at.
struct _Seen
    largest::Float64
    at::Int
    height::Float64
    lo::Int
    hi::Int
end
function _look(seen::_Seen, q, d, slot, D, C, z, position, (bottom, top))
    isfinite(position) || return seen
    k = floor(Int, clamp(position, bottom, top))
    c = _fold_argument(d, slot, C, z, k)
    value = Float64(_fold_value(q, d, slot, C, c, k))
    isfinite(value) || return seen
    term = pdf(D, k) * value
    larger = term > seen.largest
    return _Seen(
        larger ? term : seen.largest, larger ? k : seen.at,
        max(seen.height, value), min(seen.lo, k), max(seen.hi, k)
    )
end

# The first point of `a:b` at which `done`, which stays true once true. `b` if
# there is none.
function _first_in(a::Int, b::Int, done::F) where {F}
    (a >= b || done(a)) && return a
    step = 1
    while a + step < b && !done(a + step)
        a += step
        step *= 2
    end
    b = min(a + step, b)
    while b - a > 1
        m = a + (b - a) ÷ 2
        done(m) ? (b = m) : (a = m)
    end
    return b
end

# The effective lattice window of `D`: its support, with an unbounded end
# clamped at its `_CONVOLVED_TAIL` quantile. `float` keeps the pair type-stable.
function _mixed_discrete_window(D)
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
function _mixed_pdf_outside(d, z::Real, C)
    d isa _DiscreteLaw && return !insupport(d, z)
    C isa DiscreteUnivariateDistribution && return false
    return z <= minimum(d) || z >= maximum(d)
end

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

function _fold(q::_Quantity, d, slot::Val, z, t0::Int, t1::Int)
    t1 < t0 && return zero(float(typeof(z)))
    D, C = _split_mixed(slot, _fold_pair(d))
    return _lattice_sum(t0, t1) do k
        pdf_ad_safe(D, k) *
            _fold_value(q, d, slot, C, _fold_argument(d, slot, C, z, k), k)
    end
end

_mixed_pdf(::Nothing, d, z::Real) = _numeric_pdf(d, z)
function _mixed_pdf(slot::Val, d, z::Real)
    isnan(z) && return convert(float(typeof(z)), NaN)
    _, C = _split_mixed(slot, _fold_pair(d))
    _mixed_pdf_outside(d, z, C) && return zero(float(typeof(z)))
    _, _, t0, t1 = _settled_range(_Density(), d, slot, z)
    t0, t1 = _restrict_to_support(
        k -> _within_support(C, _fold_argument(d, slot, C, z, k)), t0, t1
    )
    return _fold(_Density(), d, slot, z, t0, t1)
end

_mixed_cdf(::Nothing, d, z::Real) = _numeric_cdf(d, z)
function _mixed_cdf(slot::Val, d, z::Real)
    isnan(z) && return convert(float(typeof(z)), NaN)
    _, C = _split_mixed(slot, _fold_pair(d))
    z < minimum(d) && !(C isa DiscreteUnivariateDistribution) &&
        return zero(float(typeof(z)))
    z >= maximum(d) &&
        return _occ_as(float(typeof(z)), occurrence_probability(d))
    p = _settled_fold(_Below(), d, slot, z)
    return clamp(p, zero(p), one(p))
end

# The survival has a sum of its own, as `1 - cdf` loses a small one.
_mixed_ccdf(::Nothing, d, z::Real) = _numeric_ccdf(d, z)
function _mixed_ccdf(slot::Val, d, z::Real)
    isnan(z) && return convert(float(typeof(z)), NaN)
    z < minimum(d) && return one(float(typeof(z)))
    z >= maximum(d) && return zero(float(typeof(z)))
    p = _settled_fold(_Above(), d, slot, z)
    return clamp(p, zero(p), one(p))
end

_survives(::Val, d) = isone(occurrence_probability(d))

_survives(d::_DiscreteProduct) = _survives(Val(2), d)
_ccdf_route(d::_DiscreteProduct, z) = _mixed_ccdf(Val(2), d, z)

# ---------------------------------------------------------------------------
# A count plus a delay beside another law
# ---------------------------------------------------------------------------
#
# The density of a count plus a delay has an end of the delay at every value of
# the count. An integral over it is the average over the count of that over the
# delay moved by its value, which has no such ends.

# The count, or `nothing`, and what it is added to.
_count_and_delay(d) = nothing, d
_count_and_delay(d::Convolved) = _count_and_delay(_mixed_slot(d), d)
_count_and_delay(::Nothing, d) = nothing, d
_count_and_delay(slot::Val, d) = _split_mixed(slot, _fold_pair(d))
_adds_count(d) = first(_count_and_delay(d)) !== nothing

# `of_c` says whether the count and its delay are the integration component, and
# `other` is the law beside them. `points` are for the delay before it is moved.
function _count_integral(
        q, op, quad::F, of_c::Val, counts, delay, other, z, tlo, thi, points
    ) where {F}
    middle = round(Int, _window_quantile(counts, 0.5))
    term(k) = _moved_integral(
        q, op, quad, of_c, _moved(delay, k), other, z, tlo, thi,
        _moved_points(points, k, of_c)
    )
    value = term(middle)
    total, largest = pdf_ad_safe(counts, middle) * value, value
    # Out from the middle, each way until the counts left out cannot matter.
    for step in (1, -1)
        k = middle
        while !_is_rest_done(q, counts, k, step, total, largest)
            k += step
            value = term(k)
            total += pdf_ad_safe(counts, k) * value
            primal(value) > primal(largest) && (largest = value)
        end
    end
    return total
end
function _moved_integral(
        q, op, quad::F, ::Val{true}, moved, R, z, tlo, thi, points
    ) where {F}
    lo, hi = _max2(tlo, minimum(moved)), _min2(thi, maximum(moved))
    return _pair_integral(q, op, quad, moved, R, z, lo, hi, points)
end
_moved_integral(
    q, op, quad::F, ::Val{false}, moved, C, z, tlo, thi, points
) where {F} = _pair_integral(q, op, quad, C, moved, z, tlo, thi, points)
_moved(d, k) = Distributions.AffineDistribution(float(k), 1.0, d)
_moved_points(p::_SplitPoints, k, of_c) =
    _SplitPoints(map(x -> _moved_points(x, k, of_c), p.parts))
function _moved_points(p::_PairPoints{T}, k, ::Val{of_c}) where {T, of_c}
    c = of_c ? map(x -> x + T(k), p.c) : p.c
    r = of_c ? p.r : map(x -> x + T(k), p.r)
    return _PairPoints{T}(c, r, p.cpowers, p.rpowers, p.cpeaks, p.rpeaks)
end

# Whether the counts past `k` are over or can no longer change the sum. A
# probability is at most one, and a density is not taken to be far above the
# largest seen.
@noinline function _is_rest_done(q, counts, k, step, total, largest)
    law = _primal_law(counts)
    k == (step > 0 ? maximum(law) : minimum(law)) && return true
    beyond = step > 0 ? _count_above(law, k) : cdf(law, k - 1)
    bound = q isa _Density ? 1.0e3 * Float64(primal(largest)) : 1.0
    iszero(bound) && return iszero(beyond)
    return beyond * bound <= max(_FOLD_CUT * Float64(primal(total)), floatmin())
end
