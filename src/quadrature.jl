# Quadrature over a pair of independent components.
#
# A density, CDF or survival of `R + C`, `R - C`, `R * C` or `R / C` is
#   ∫ K(r(t)) f_C(t) dt,
# with `C` the integration component, `r(t)` the value `R` must take for the
# combination to equal `z`, and `K` the density, CDF or survival of `R`.
# Every numeric route of the package comes through `_pair_integral`, so the
# four operations share one panel rule:
#
# - Panels are no wider than the quantile gaps of BOTH components, `R`'s
#   mapped through `r(t)`. Neither a component much narrower than the other
#   nor a point far in the tail falls between the nodes, and the answer does
#   not depend on the order of the components.
# - Next to an end where a density diverges (a `Gamma` or `Weibull` shape below
#   one), the integral runs over the log distance from that end, where a power
#   law is a smooth exponential.
# - The part of `C` cut off the window is added back as its mass times `K` at
#   the cut.
#
# The mesh is found on primal values and is constant on every AD backend. The
# window ends stay live, so gradients flow through moving supports.

# ---------------------------------------------------------------------------
# The operations and the quantities
# ---------------------------------------------------------------------------

abstract type _PairOp end
struct _Sum <: _PairOp end         # z = r + t
struct _Gap <: _PairOp end         # z = r - t
struct _Scaled <: _PairOp end      # z = r * t, t > 0
struct _Quotient <: _PairOp end    # z = r / t

# `r` from `t`, `t` from `r`, and `|dt/dr|`.
_partner(::_Sum, z, t) = z - t
_partner(::_Gap, z, t) = z + t
_partner(::_Scaled, z, t) = z / t
_partner(::_Quotient, z, t) = z * t
_inverse(::_Sum, z, r) = z - r
_inverse(::_Gap, z, r) = r - z
_inverse(::_Scaled, z, r) = z / r
_inverse(::_Quotient, z, r) = r / z
_inverse_slope(::Union{_Sum, _Gap}, z, r) = one(r)
_inverse_slope(::_Scaled, z, r) = z / r^2
_inverse_slope(::_Quotient, z, r) = inv(abs(z))
# Whether `r` increases with `t`.
_increasing(::_Sum, z) = false
_increasing(::_Gap, z) = true
_increasing(::_Scaled, z) = false
_increasing(::_Quotient, z) = z >= 0
# `|dr/dz|` at fixed `t`, the factor of the density integral.
_density_weight(::Union{_Sum, _Gap}, t) = one(t)
_density_weight(::_Scaled, t) = inv(t)
_density_weight(::_Quotient, t) = abs(t)

abstract type _Quantity end
struct _Density <: _Quantity end
struct _Below <: _Quantity end     # P(R <= r)
struct _Above <: _Quantity end     # P(r < R < Inf)

_kernel(::_Density, op, R, t, r) = pdf_ad_safe(R, r) * _density_weight(op, t)
_kernel(::_Below, op, R, t, r) = cdf_ad_safe(R, r)
_kernel(::_Above, op, R, t, r) = _mass_above(R, r)

# The kernel where `r` is past the upper (`above`) or lower end of `R`.
_saturated(::_Density, R, above::Bool) = 0.0
_saturated(::_Below, R, above::Bool) =
    above ? occurrence_probability(R) : 0.0
_saturated(::_Above, R, above::Bool) =
    above ? 0.0 : occurrence_probability(R)

# Mass of `d` above `t`: its survival, less the mass of a defective law that
# never occurs. A duck-typed law need not define `ccdf`.
function _mass_above(d, t)
    _has_survival(d) && return _survival(d, t)
    return occurrence_probability(d) - cdf_ad_safe(d, t)
end

# Whether the survival of `d` is its mass above the point, computed directly.
_has_survival(d) = false
_has_survival(d::ContinuousUnivariateDistribution) =
    isone(occurrence_probability(d))

# ---------------------------------------------------------------------------
# Component quantiles and divergent ends
# ---------------------------------------------------------------------------

# Levels whose quantiles set the panel widths. They step geometrically toward
# each tail, so no gap spans orders of magnitude of density.
const _MESH_LEVELS = (
    _CONVOLVED_TAIL, 1.0e-6, 1.0e-4, 0.01, 0.1, 0.25, 0.5, 0.75, 0.9, 0.99,
    1 - 1.0e-4, 1 - 1.0e-6, 1 - _CONVOLVED_TAIL,
)
const _QUARTILES = (6, 8)

const _MeshPoints{T} = NTuple{length(_MESH_LEVELS), T}

# The mesh points of a component, on primal values. A component whose quantiles
# cannot be bounded gives points that constrain no panel.
@noinline function _mesh_points(comp, ::Type{T}) where {T}
    _bounds_quantiles(comp) || return map(_ -> T(NaN), _MESH_LEVELS)
    return map(p -> T(_window_quantile(comp, p)), _MESH_LEVELS)
end

_bounds_quantiles(comp) = _has_own_quantile(comp, 0.5) ||
    applicable(cdf, comp, 0.5)
_bounds_quantiles(::AbstractConvolvedDistribution) = true

# Whether a density diverges at the support end `s`, read from how fast the mass
# next to it grows: mass `u^a` within `u` of the end has density `u^(a - 1)`.
# A heavy lower tail, such as a wide `LogNormal`'s, also reads as `a < 1` and
# also belongs on the log scale. `Exponential` and `Uniform` have `a = 1`.
function _diverges_low(points, s)
    isfinite(s) || return false
    return _divergent_exponent(points[2] - s, points[3] - s)
end
function _diverges_high(points, s)
    isfinite(s) || return false
    n = length(points)
    return _divergent_exponent(s - points[n - 1], s - points[n - 2])
end
function _divergent_exponent(near, far)
    far > 0 || return false
    return log(far / max(near, zero(near))) > log(1.0e-4 / 1.0e-6) / 0.999
end

# ---------------------------------------------------------------------------
# The mesh
# ---------------------------------------------------------------------------

# One run of panels, over the coordinate `v`. `t` and `r` follow from `v` by
#   anchor 0:  t = v
#   anchor 1:  t = s + side * exp(v), `s` the support end of `C`
#   anchor 2:  r = s + side * exp(v), `s` the support end of `R`
# and the operation gives the other, so the distance from a divergent end is
# never the difference of two nearly equal numbers. `cut` marks a run that
# stops short of its divergent end. An unused run has no edges.
struct _Run{T}
    anchor::Int
    side::Int
    cut::Bool
    edges::Vector{T}
end
_Run{T}() where {T} = _Run{T}(0, 1, false, T[])

# The runs from the lower and from the upper end of the window `[low, high]`,
# which meet at `mid` when both are used. `cut_low` and `cut_high` mark an
# infinite window end cut to a finite one.
struct _Mesh{T}
    from_low::_Run{T}
    from_high::_Run{T}
    low::T
    high::T
    mid::T
    cut_low::Bool
    cut_high::Bool
end

# Quantile gaps one panel may cover.
const _GAPS_PER_PANEL = 2.0
# Panels in `v` are never wider than this on the log scale.
const _LOG_PANEL = 4.0
# The log scale stops this fraction of the smallest length of the integrand
# short of the divergent end; the mass beyond is added in closed form.
const _LOG_CUT = 1.0e-10

# The end of the longest panel from `p`, at most `q`, that the mesh points `x`
# allow. A panel may cover `_GAPS_PER_PANEL` of the narrowest gap between points
# that it overlaps, and more of it the further it is outside the points.
function _panel_end(x::NTuple{N, T}, p::T, q::T) where {N, T}
    k = T(_GAPS_PER_PANEL)
    first_x = last_x = first_gap = last_gap = T(NaN)
    @inbounds for i in 1:(N - 1)
        a, b = x[i], x[i + 1]
        (isfinite(a) && isfinite(b) && b > a) || continue
        if isnan(first_x)
            first_x, first_gap = a, b - a
        end
        last_x, last_gap = b, b - a
        # Stop where a narrower gap starts, if the panel can get that far.
        a < q && b > p && (q = min(q, max(p + k * (b - a), a)))
    end
    if q <= first_x
        # `q - p <= k * (first_gap + (first_x - q))`
        q = min(q, (p + k * (first_gap + first_x)) / (1 + k))
    elseif p >= last_x
        q = min(q, p + k * (last_gap + (p - last_x)))
    end
    return q
end

# Where one component's mesh points end before the other's begin. The integrand
# there is the far tail of both, and may peak anywhere between them.
function _between(x, y)
    x1, x2 = _finite_ends(x)
    y1, y2 = _finite_ends(y)
    return x2 < y1 ? (x2, y1) : y2 < x1 ? (y2, x1) : (oftype(x1, Inf), x1)
end
function _finite_ends(x::NTuple{N, T}) where {N, T}
    lo, hi = T(NaN), T(NaN)
    for v in x
        isfinite(v) || continue
        isnan(lo) && (lo = v)
        hi = v
    end
    return lo, hi
end

# Panels used between the two sets of mesh points. An integrand that spans the
# range of `Float64` there has a peak about a twentieth of the gap wide.
const _BETWEEN_PANELS = 16

# Panel edges over `[last(edges), hi]`, none wider than `cap`, appended to
# `edges`.
function _append_panels!(edges::Vector{T}, x, y, hi::T, cap::T) where {T}
    p = last(edges)
    g1, g2 = _between(x, y)
    while p < hi
        q = _panel_end(y, p, _panel_end(x, p, min(hi, p + cap)))
        if p < g1 < q
            q = g1
        elseif g1 <= p < g2
            q = min(q, p + (g2 - g1) / _BETWEEN_PANELS)
        end
        # Share a short remainder between two panels, and always move on.
        rest = hi - p
        q - p < rest < 2 * (q - p) && (q = p + rest / 2)
        q > p || (q = min(hi, nextfloat(p)))
        push!(edges, q)
        p = q
    end
    return edges
end

# Interior kinks of `R` and `C` are panel edges, so every panel is smooth.
function _edges(x, y, kinks, lo::T, hi::T, cap = T(Inf)) where {T}
    edges = T[lo]
    for k in kinks
        last(edges) < k < hi && _append_panels!(edges, x, y, T(k), cap)
    end
    return _append_panels!(edges, x, y, hi, cap)
end

# Mesh points on the log distance from `s`, those on its far side dropped.
function _log_points(x::NTuple{N, T}, s, side) where {N, T}
    return map(x) do v
        u = side * (v - T(s))
        u > 0 ? log(u) : T(NaN)
    end
end
_ordered(x::Tuple, increasing::Bool) = increasing ? x : reverse(x)

# Smallest positive distance of the points `x` and `others` from `s`.
function _nearest(s::T, side, x, others...) where {T}
    u = T(Inf)
    for v in x
        d = side * (v - s)
        d > 0 && (u = min(u, d))
    end
    for v in others
        d = side * (v - s)
        d > 0 && (u = min(u, d))
    end
    return u
end

# A run on the log scale from the end `s`, over distances `[near, far]`. `x`
# are the mesh points of the component that diverges there and `y` those of the
# other, both as values of the anchored variable.
function _log_run(
        anchor, s::T, side, near::T, far::T, x, y, y_end, kinks
    ) where {T}
    scale = min(far, _nearest(s, side, y, y_end))
    start = max(T(_LOG_CUT) * scale, 8 * eps(abs(s)), 2 * floatmin(T))
    start = min(max(near, start), far / 2)
    lx = _ordered(_log_points(x, s, side), side > 0)
    ly = _ordered(_log_points(y, s, side), side > 0)
    vs = sort!(T[log(side * (k - s)) for k in kinks if side * (k - s) > 0])
    edges = _edges(lx, ly, vs, log(start), log(far), T(_LOG_PANEL))
    return _Run{T}(anchor, side, near < start, edges)
end

# The mesh over the window `[lo, hi]` of `t`, on primal values. `cpts` and
# `rpts` are the mesh points of `C` and `R`, `cends` and `rends` their support
# ends, `ckinks` and `rkinks` their interior kinks.
@noinline function _pair_mesh(
        op::_PairOp, z::T, lo::T, hi::T, cpts, rpts,
        cends::NTuple{2, T}, rends::NTuple{2, T}, ckinks, rkinks
    ) where {T}
    up = _increasing(op, z)
    to_t(r) = _inverse(op, z, r)
    to_r(t) = _partner(op, z, t)
    # `R`'s points and ends as values of `t`, in increasing order.
    rt = _ordered(map(to_t, rpts), up)
    rlow, rhigh = _ordered(map(to_t, rends), up)
    kinks = sort!(T[T.(ckinks); T[to_t(k) for k in rkinks]])

    # An infinite end is cut past the bulk of `C`, and past the point where the
    # kernel of `R` stops growing.
    cut_low, cut_high = !isfinite(lo), !isfinite(hi)
    q1, q3 = minmax(to_t(rpts[_QUARTILES[1]]), to_t(rpts[_QUARTILES[2]]))
    a = cut_low ? _finite_min(first(cpts), q1) : lo
    b = cut_high ? _finite_max(last(cpts), q3) : hi
    none = _Run{T}()
    b > a || return _Mesh{T}(none, none, a, a, a, cut_low, cut_high)

    # The divergent end, if any, by each end of the window. It may lie outside
    # the window, but matters while it is closer than the window is wide.
    near_low(s) = 0 <= a - s < b - a
    near_high(s) = 0 <= s - b < b - a
    r_low, r_high = _ordered(
        (_diverges_low(rpts, rends[1]), _diverges_high(rpts, rends[2])), up
    )
    c_low = _diverges_low(cpts, cends[1]) || op isa _Scaled
    c_high = _diverges_high(cpts, cends[2])
    nearest(c, r, gap_c, gap_r) =
        c && (gap_c <= gap_r || !r) ? 1 : r ? 2 : 0
    low = nearest(
        c_low && near_low(cends[1]), r_low && near_low(rlow),
        a - cends[1], a - rlow
    )
    high = nearest(
        c_high && near_high(cends[2]), r_high && near_high(rhigh),
        cends[2] - b, rhigh - b
    )

    if low == high == 0
        run = _Run{T}(0, 1, false, _edges(cpts, rt, kinks, a, b))
        return _Mesh{T}(run, none, a, b, b, cut_low, cut_high)
    end
    mid = low == 0 ? a : high == 0 ? b : a + (b - a) / 2
    function log_run(anchor, from, to, at_low)
        anchor == 0 && return none
        if anchor == 1
            s, y_end = at_low ? (cends[1], rlow) : (cends[2], rhigh)
            side = at_low ? 1 : -1
            return _log_run(
                1, s, side, side * (from - s), side * (to - s),
                cpts, rt, y_end, kinks
            )
        end
        # `r` moves with `t` or against it.
        side = at_low == up ? 1 : -1
        s = side > 0 ? rends[1] : rends[2]
        ct = _ordered(map(to_r, cpts), up)
        rk = sort!(T[T.(rkinks); T[to_r(k) for k in ckinks]])
        return _log_run(
            2, s, side, side * (to_r(from) - s), side * (to_r(to) - s),
            rpts, ct, to_r(at_low ? cends[1] : cends[2]), rk
        )
    end
    return _Mesh{T}(
        log_run(low, a, mid, true), log_run(high, b, mid, false),
        a, b, mid, cut_low, cut_high
    )
end

_finite_min(a, b) = isfinite(b) ? min(a, b) : a
_finite_max(a, b) = isfinite(b) ? max(a, b) : a

# ---------------------------------------------------------------------------
# Evaluation
# ---------------------------------------------------------------------------

# The mesh points of a pair, found once and shared by a batch of points.
struct _PairPoints{T}
    c::_MeshPoints{T}
    r::_MeshPoints{T}
end
function _pair_points(C, R, ::Type{T}) where {T}
    return _PairPoints{T}(_mesh_points(C, T), _mesh_points(R, T))
end

# ∫ K(r(t)) f_C(t) dt over `t` in the branch `[tlo, thi]` of `C`'s support, for
# the quantity `q` at `z`; see the top of this file. `quad(g, a, b)` integrates
# one panel.
function _pair_integral(
        q::Q, op::O, quad::F, C, R, z, tlo, thi, points::_PairPoints{P}
    ) where {Q <: _Quantity, O <: _PairOp, F, P}
    r1, r2 = minimum(R), maximum(R)
    T = float(
        promote_type(typeof(z), typeof(tlo), typeof(thi), typeof(r1), typeof(r2), P)
    )
    a, b = T(tlo), T(thi)
    up = _increasing(op, primal(z))
    t1, t2 = _ordered((T(_inverse(op, z, r1)), T(_inverse(op, z, r2))), up)
    lo, hi = _max2(a, t1), _min2(b, t2)
    # Where `R` is past its support the kernel is constant, so that part of the
    # branch contributes its mass.
    result = zero(T)
    k_low, k_high = _saturated(q, R, !up), _saturated(q, R, up)
    if primal(t1) > primal(a) && !iszero(k_low)
        result += k_low * (_mass_below(C, _min2(b, t1)) - _mass_below(C, a))
    end
    if primal(t2) < primal(b) && !iszero(k_high)
        result += k_high * (_mass_above(C, _max2(a, t2)) - _mass_above(C, b))
    end
    primal(hi) > primal(lo) || return result

    mesh = _pair_mesh(
        op, P(primal(z)), P(primal(lo)), P(primal(hi)), points.c, points.r,
        (P(primal(minimum(C))), P(primal(maximum(C)))),
        (P(primal(r1)), P(primal(r2))), _kinks(C), _kinks(R)
    )
    mesh.high > mesh.low || return result
    mesh.cut_low && (lo = T(mesh.low))
    mesh.cut_high && (hi = T(mesh.high))
    for (at_low, run) in ((true, mesh.from_low), (false, mesh.from_high))
        isempty(run.edges) && continue
        two = !isempty(mesh.from_low.edges) && !isempty(mesh.from_high.edges)
        from, to = at_low ? (lo, hi) : (hi, lo)
        result += _run_integral(
            q, op, quad, C, R, z, run, from, two ? T(mesh.mid) : to
        )
    end
    mesh.cut_low && (result += _at(q, op, R, z, lo) * _mass_below(C, lo))
    mesh.cut_high && (result += _at(q, op, R, z, hi) * _mass_above(C, hi))
    return result
end

_at(q, op, R, z, t) = _kernel(q, op, R, t, _partner(op, z, t))
_mass_below(d, t) = cdf_ad_safe(d, t)

# The integrand of a run in its own coordinate `v`.
struct _RunIntegrand{Q, O, DC, DR, Z, T}
    q::Q
    op::O
    C::DC
    R::DR
    z::Z
    s::T
    anchor::Int
    side::Int
end
@inline function (f::_RunIntegrand{Q, O, DC, DR, Z, T})(v) where {Q, O, DC, DR, Z, T}
    t, r, slope = _locate(f.op, f.z, f.s, f.anchor, f.side, T(v))
    return _kernel(f.q, f.op, f.R, t, r) * pdf_ad_safe(f.C, t) * slope
end

# One run of panels, from the window end `from` to `to`.
function _run_integral(
        q, op, quad::F, C, R, z, run::_Run, from::T, to::T
    ) where {F, T}
    anchor, side, edges = run.anchor, run.side, run.edges
    s = anchor == 0 ? zero(T) : T(_run_end(anchor == 1 ? C : R, side))
    integrand = _RunIntegrand(q, op, C, R, z, s, anchor, side)
    v0 = run.cut ? T(first(edges)) : _locate_edge(op, z, s, anchor, side, from)
    v1 = _locate_edge(op, z, s, anchor, side, to)
    n = length(edges)
    acc = quad(integrand, v0, n == 2 ? v1 : T(edges[2]))
    for i in 2:(n - 1)
        acc += quad(integrand, T(edges[i]), i == n - 1 ? v1 : T(edges[i + 1]))
    end
    run.cut || return acc
    # The mass between the divergent end and the cut.
    t, r, slope = _locate(op, z, s, anchor, side, v0)
    if anchor == 1
        mass = side > 0 ? _mass_below(C, t) - _mass_below(C, from) :
            _mass_above(C, t) - _mass_above(C, from)
        return acc + _kernel(q, op, R, t, r) * mass
    end
    q isa _Density || return acc
    r0 = _partner(op, z, from)
    mass = side > 0 ? _mass_below(R, r) - _mass_below(R, r0) :
        _mass_above(R, r) - _mass_above(R, r0)
    return acc + mass * pdf_ad_safe(C, t) * _density_weight(op, t) *
        _inverse_slope(op, z, r)
end

_run_end(d, side) = side > 0 ? minimum(d) : maximum(d)

# `(t, r, dt/dv)` at the coordinate `v` of a run, and the coordinate of a `t`.
@inline function _locate(op, z, s::T, anchor, side, v::T) where {T}
    anchor == 0 && return v, T(_partner(op, z, v)), one(T)
    u = exp(v)
    w = s + side * u
    anchor == 1 && return w, T(_partner(op, z, w)), u
    return T(_inverse(op, z, w)), w, T(u * _inverse_slope(op, z, w))
end
@inline function _locate_edge(op, z, s::T, anchor, side, t::T) where {T}
    anchor == 0 && return t
    return log(side * ((anchor == 1 ? t : T(_partner(op, z, t))) - s))
end

# The panel rule of a law's solver payload.
_panel_rule(d) = _panel_rule(d.method.solver, _native_quadrature(d))
function _panel_rule(solver, native::Bool)
    return (g, a, b) -> native ? gl_integrate(g, a, b, _PANEL_GL) :
        integrate(solver, g, a, b)
end
