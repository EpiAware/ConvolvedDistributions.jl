# A long sum by quadrature is an integral over two shorter ones, each an
# integral over two shorter still. A sum two levels down is evaluated at every
# pair of nodes above it, so it is stored: its log density, log CDF and log
# survival are Chebyshev series on panels over the log of the distance from its
# lower end, where a rough end is a straight line.

const _STORED_NODES = 16
# Panels a stored sum may have; one that needs more is evaluated directly.
const _STORED_PANELS = 63
# Error allowed in a log density, times the width of its panel.
const _STORED_ERROR = 1.0e-10
const _StoredEdges = NTuple{_STORED_PANELS + 1, Float64}

const _CHEBYSHEV_NODES = ntuple(
    l -> cospi((2 * l - 1) / (2 * _STORED_NODES)), Val(_STORED_NODES)
)
# Values at the nodes to coefficients.
const _CHEBYSHEV_WEIGHTS = ntuple(
    i -> begin
        l, k = divrem(i - 1, _STORED_NODES)
        (k == 0 ? 1 : 2) / _STORED_NODES *
            cospi(k * (2 * l + 1) / (2 * _STORED_NODES))
    end, Val(_STORED_NODES^2)
)

# The series of `count` panels, a panel after another in each vector. Beyond the
# panels `law` answers.
struct _StoredSum{D, L, V} <: ContinuousUnivariateDistribution
    law::D
    low::L
    edges::_StoredEdges
    count::Int
    logpdfs::Vector{V}
    logcdfs::Vector{V}
    logccdfs::Vector{V}
end

function _StoredSum(law, top)
    low = minimum(law)
    edges, count = _stored_edges(law, top)
    logpdfs = _series(_law_logpdf, law, low, edges, count)
    logcdfs = _series(_law_logcdf, law, low, edges, count)
    logccdfs = _series(_law_logccdf, law, low, edges, count)
    return _StoredSum(law, low, edges, count, logpdfs, logcdfs, logccdfs)
end
_law_logpdf(law, t) = log(max(pdf(law, t), floatmin(Float64)))
_law_logcdf(law, t) = log(max(cdf(law, t), floatmin(Float64)))
_law_logccdf(law, t) = log(max(_survival(law, t), floatmin(Float64)))

# Panel edges in the log distance, up to the distance `top`. By a rough end two
# wide panels go deep into the power law, which is a straight line there. Panels
# that reach the smallest floats are left out.
@noinline function _stored_edges(law, top)::Tuple{_StoredEdges, Int}
    empty = ntuple(_ -> Inf, Val(_STORED_PANELS + 1))
    plain = primal_distribution(law)
    low = Float64(minimum(plain))
    top > 0 && isfinite(low) && maximum(plain) == Inf || return empty, 0
    points = _mesh_points(plain, Float64)
    all(isfinite, points) || return empty, 0
    x = _log_points(points, low, 1)
    all(isfinite, x) || return empty, 0
    stop = Float64(log(top))
    rough = first(_end_powers(plain, points)) < _SMOOTH_POWER
    start = min(stop, x[1]) - (rough ? _LOG_PANEL : 2 * (x[2] - x[1]))
    kinks = sort!([log(k - low) for k in _kinks(plain) if k > low])
    none = map(_ -> NaN, points)
    edges = _edges(x, none, kinks, start, stop, _LOG_PANEL)
    rough && prepend!(edges, (start - 60, start - 8))
    counts(v) = pdf(plain, low + exp(v)) > 1.0e-280
    while length(edges) > 1 && !counts(first(edges))
        popfirst!(edges)
    end
    while length(edges) > 1 && !counts(last(edges))
        pop!(edges)
    end
    refined = _refined(plain, low, edges)
    n = length(refined)
    1 < n <= length(empty) || return empty, 0
    return ntuple(i -> i <= n ? refined[i] : Inf, Val(length(empty))), n - 1
end

# The quantiles of a sum do not show a narrow part next to a wide one, nor a
# kink that is not a corner. A panel whose last coefficients are not negligible
# splits in two. Edges past the allowed number mean that the sum is not stored.
function _refined(plain, low, edges)
    out = [first(edges)]
    left = reverse(edges[2:end])
    while !isempty(left) && length(out) + length(left) <= _STORED_PANELS + 1
        a, b = last(out), last(left)
        series = _series(_law_logpdf, plain, low, (a, b), 1)
        err = abs(series[end]) + abs(series[end - 1])
        if err * min(b - a, 1) < _STORED_ERROR
            push!(out, pop!(left))
        else
            push!(left, (a + b) / 2)
        end
    end
    return append!(out, reverse!(left))
end

function _series(f::F, law, low, edges, count) where {F}
    T = float(promote_type(typeof(low), safe_partype(law)))
    out = zeros(T, count * _STORED_NODES)
    for panel in 1:count
        a, b = edges[panel], edges[panel + 1]
        first_index = (panel - 1) * _STORED_NODES
        for l in 1:_STORED_NODES
            v = (a + b) / 2 + (b - a) / 2 * _CHEBYSHEV_NODES[l]
            value = f(law, low + exp(v))
            for k in 1:_STORED_NODES
                weight = _CHEBYSHEV_WEIGHTS[(l - 1) * _STORED_NODES + k]
                out[first_index + k] += weight * value
            end
        end
    end
    return out
end

# The series at `t`, or `nothing` where the panels do not reach.
@inline function _stored_value(d::_StoredSum, series, t)
    v = log(t - d.low)
    panel = _panel_of(d.edges, d.count, primal(v))
    a, b = d.edges[panel], d.edges[panel + 1]
    s = 2 * (v - a) / (b - a) - 1
    i = (panel - 1) * _STORED_NODES
    b1 = b2 = zero(s * series[i + 1])
    for k in _STORED_NODES:-1:2
        b1, b2 = 2 * s * b1 - b2 + series[i + k], b1
    end
    return s * b1 - b2 + series[i + 1]
end
@inline function _panel_of(edges, count, v)
    panel = 1
    while panel < count && v >= edges[panel + 1]
        panel += 1
    end
    return panel
end
@inline function _reaches(d::_StoredSum, t)
    u = primal(t) - primal(d.low)
    return d.count > 0 && u > 0 &&
        first(d.edges) <= log(u) <= d.edges[d.count + 1]
end

for (f, series) in (
        (:pdf, :logpdfs), (:cdf, :logcdfs), (:ccdf, :logccdfs),
    )
    logf = Symbol(:log, f)
    @eval function Distributions.$logf(d::_StoredSum, t::Real)
        return _reaches(d, t) ? _stored_value(d, d.$series, t) : $logf(d.law, t)
    end
    @eval function Distributions.$f(d::_StoredSum, t::Real)
        return _reaches(d, t) ? exp(_stored_value(d, d.$series, t)) :
            $f(d.law, t)
    end
end
Base.minimum(d::_StoredSum) = d.low
Base.maximum(d::_StoredSum) = maximum(d.law)
Distributions.insupport(d::_StoredSum, t::Real) = insupport(d.law, t)
EpiAwareADTools.safe_partype(d::_StoredSum) = safe_partype(d.law)
function EpiAwareADTools.primal_distribution(d::_StoredSum)
    return _StoredSum(
        primal_distribution(d.law), primal(d.low), d.edges, d.count,
        map(primal, d.logpdfs), map(primal, d.logcdfs), map(primal, d.logccdfs)
    )
end
_mesh_points(d::_StoredSum, ::Type{T}) where {T} = _mesh_points(d.law, T)
_window_quantile(d::_StoredSum, p::Real) = _window_quantile(d.law, p)
_end_powers(d::_StoredSum, points) = _end_powers(d.law, points)
_kinks(d::_StoredSum) = _kinks(d.law)
_edge_points(d::_StoredSum) = _edge_points(d.law)
_has_shape(d::_StoredSum) = _has_shape(d.law)
_has_peak(d::_StoredSum) = _has_peak(d.law)
_peaks(d::_StoredSum) = _peaks(d.law)
_peak_powers(d::_StoredSum, points) = _peak_powers(d.law, points)
occurrence_probability(d::_StoredSum) = occurrence_probability(d.law)

# A long sum as nested sums of two, with the inner ones stored for points up to
# `z`. For one point those are the sums two levels down, which are evaluated at
# every pair of nodes, and for a batch also those one level down.
_store_inner(d, z) = d
function _store_inner(d::Convolved, z)
    length(d.components) > 4 || return d
    a, b = _halves(d.components)
    top = primal(z) - primal(minimum(d))
    parts = (_store_halves(a, d.method, top), _store_halves(b, d.method, top))
    return Convolved(parts, d.method)
end
function _store_inner(d::Convolved, zs::AbstractVector)
    length(d.components) > 2 && length(zs) > 3 || return d
    last_z = maximum(z -> isfinite(z) ? primal(z) : -Inf, zs)
    return _store_halves(d.components, d.method, last_z - primal(minimum(d)))
end
_store_halves(c::Tuple{Any}, method, top) = c[1]
function _store_halves(c::Tuple, method, top)
    a, b = _halves(c)
    return Convolved((_stored(a, method, top), _stored(b, method, top)), method)
end
_stored(c::Tuple{Any}, method, top) = c[1]
_stored(c::Tuple, method, top) =
    _StoredSum(_store_halves(c, method, top), top)
