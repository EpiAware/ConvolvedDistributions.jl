# A uniform window plus two delays, `X + Y + U`.
#
# This is the sum a day-censored record needs when the event between two delays
# was not recorded. With `s_1 = z - b` and `s_2 = z - a` for a window `[a, b]`
# of width `w`,
#   P(X + Y + U <= z) = (E[(s_2 - X - Y)^+] - E[(s_1 - X - Y)^+]) / w
#   P(X + Y + U > z)  = (E[(X + Y - s_1)^+] - E[(X + Y - s_2)^+]) / w.
# Each expectation is one integral over `Y`, on the panels a sum of the two
# delays has, because `E[(r - X)^+]` and `E[(X - r)^+]` have closed forms.

# The laws with a closed form for the mean of a part of them.
const _LawWithMean = Union{_TailLaw, _WINDOW_FAMILIES}
const _WindowedSum = Convolved{
    <:Tuple{_LawWithMean, ContinuousUnivariateDistribution, Uniform},
    <:NumericSolver,
}

struct _Shortfall <: _Quantity end     # E[(r - R)^+], for `r` in the support
struct _Excess <: _Quantity end        # E[(R - r)^+], for `r` in the support

_partial(::_Below) = _Shortfall()
_partial(::_Above) = _Excess()

function _kernel(::_Shortfall, op, R, t, r)
    return r * cdf_ad_safe(R, r) - partial_expectation(R)(r)
end
function _kernel(::_Excess, op, R, t, r)
    return upper_partial_expectation(R)(r) - r * ccdf_ad_safe(R, r)
end
# Past the support these are lines in `r`, which `_windowed_mass` adds.
_saturated(::Union{_Shortfall, _Excess}, R, above::Bool) = 0.0

# Stands for a component whose support `r` is past, of which only the mean is
# left in the kernel.
struct _PastSupport{T <: Real}
    mean::T
end
Base.minimum(::_PastSupport) = -Inf
Base.maximum(::_PastSupport) = Inf
_past_support(p::_PairPoints{T}) where {T} = _PairPoints{T}(
    p.c, map(_ -> T(NaN), p.r), p.cpowers, (T(Inf), T(Inf)),
    p.cpeaks, (T(Inf), T(Inf))
)
# One evaluation gives both terms.
_kernel(::_Shortfall, op, R::_TailLaw, t, r) =
    _forward_rule(_Partial{false, _family(R)}(), r, _numbers(R)...)
_kernel(::_Excess, op, R::_TailLaw, t, r) =
    _forward_rule(_Partial{true, _family(R)}(), r, _numbers(R)...)
struct _Partial{Upper, L} <: Function end
function (::_Partial{Upper, L})(r, p::Vararg{Real, N}) where {Upper, L, N}
    shared = _setup(L, p...)
    primal(r) > 0 || return Upper ? first(shared) - r : zero(first(shared) - r)
    _, F, M = _tails(L, (Upper, Upper), r, p, shared)
    return Upper ? M - r * F : r * F - M
end
_kernel(::_Shortfall, op, R::_PastSupport, t, r) = r - R.mean
_kernel(::_Excess, op, R::_PastSupport, t, r) = R.mean - r

_pair(d::_WindowedSum) = (_Sum(), d.components[2], d.components[1])

function _law_side(d::_WindowedSum, z, points)
    window = d.components[3]
    s1, s2 = z - primal(maximum(window)), z - primal(minimum(window))
    _side(_Sum(), s2, points.c, points.r) == -1 && return -1
    return _side(_Sum(), s1, points.c, points.r) == 1 ? 1 : 0
end

# The difference of two expectations loses the digits by which the larger
# exceeds the difference. Past this many times another form is used.
const _WINDOW_LOSS = 100.0

function _law_integral(q::_Quantity, d::_WindowedSum, z, points)
    X, Y, U = d.components
    s1, s2 = z - maximum(U), z - minimum(U)
    w = maximum(U) - minimum(U)
    quad = _panel_rule(d.method.solver)
    delays(quantity, s) = _pair_integral(
        quantity, _Sum(), quad, Y, X, s, minimum(Y), maximum(Y), points
    )
    larger, mass = _windowed_mass(q, delays, quad, X, Y, s1, s2, w, points)
    primal(larger) <= _WINDOW_LOSS * primal(mass) && return mass / w
    # A delay with a huge mean loses the survival at any point, but not the CDF.
    if q isa _Above
        larger, mass = _windowed_mass(
            _Below(), delays, quad, X, Y, s1, s2, w, points
        )
        survival = 1 - mass / w
        primal(larger) <= _WINDOW_LOSS * primal(mass) &&
            primal(survival) > 0.01 && return survival
    end
    # The window is narrow beside the delays, so its mean needs few nodes.
    return _window_mean(s -> delays(q, s), s1, s2)
end

# `w` times the density, CDF or survival of the sum, and the larger of the two
# terms whose difference it is.
function _windowed_mass(
        ::_Density, delays::F, quad, X, Y, s1, s2, w, points
    ) where {F}
    below = delays(_Below(), s2)
    primal(below) > 0.5 || return below, below - delays(_Below(), s1)
    above = delays(_Above(), s1)
    return above, above - delays(_Above(), s2)
end
function _windowed_mass(
        q::Union{_Below, _Above}, delays::F, quad, X, Y, s1, s2, w, points
    ) where {F}
    lower = q isa _Below
    larger = delays(_partial(q), lower ? s2 : s1)
    mass = larger - delays(_partial(q), lower ? s1 : s2)
    x_end = lower ? maximum(X) : minimum(X)
    isfinite(primal(x_end)) || return larger, mass
    # Where `X` is past its support for the whole window the integrand is `w`,
    # and where it is for part of the window, linear.
    t1, t2 = s1 - x_end, s2 - x_end
    mass += w * (lower ? cdf_ad_safe(Y, t1) : _mass_above(Y, t2))
    D, past, s = _between_masses(Y), _PastSupport(mean(X)), lower ? s2 : s1
    line = _pair_integral(
        _partial(q), _Sum(), quad, D, past, s,
        _max2(t1, minimum(D)), _min2(t2, maximum(D)), _past_support(points)
    )
    # A mass at `t1` is in the terms above.
    for (t, m) in _masses(Y)
        primal(t1) < primal(t) <= primal(t2) || continue
        line += m * _kernel(_partial(q), _Sum(), past, t, s - t)
    end
    return larger + line, mass + line
end

# ---------------------------------------------------------------------------
# Regrouping a sum
# ---------------------------------------------------------------------------

# The terms of a sum, reading through nested sums that choose their method the
# same way.
_sum_terms() = ()
_sum_terms(c, rest...) = (c, _sum_terms(rest...)...)
function _sum_terms(c::Convolved{<:Tuple, <:AnalyticalSolver}, rest...)
    return (_sum_terms(c.components...)..., _sum_terms(rest...)...)
end

# The sum as a `_WindowedSum`, or `nothing` where it is not one.
_windowed_sum(components::Tuple, method) = nothing
function _windowed_sum((a, b, c)::Tuple{Any, Any, Any}, method)
    a isa Uniform && return _with_window(b, c, a, method)
    b isa Uniform && return _with_window(a, c, b, method)
    c isa Uniform && return _with_window(a, b, c, method)
    return nothing
end

function _with_window(x, y, window, method)
    _component_support(typeof(x)) === Continuous &&
        _component_support(typeof(y)) === Continuous || return nothing
    (_mixes_masses(x) || _mixes_masses(y)) && return nothing
    components = x isa _LawWithMean ? (x, y, window) :
        y isa _LawWithMean ? (y, x, window) : return nothing
    components[2] isa ContinuousUnivariateDistribution || return nothing
    return Convolved(components, NumericSolver(method.solver))
end
