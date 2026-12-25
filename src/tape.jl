# `f(d, x, rest...)` of the law `d` at `x`, a point or a batch, so that a
# compiled ReverseDiff tape can replay it.
#
# A tape keeps the choices made when it was recorded, such as which counts a sum
# runs over. As one node, the call makes them again on every replay, with the
# law rebuilt by `map_params`.
function _replayed(f::F, d, x, rest...) where {F}
    _in_numbers(typeof((d, rest...)), typeof(x)) &&
        return _on_numbers(f, (d, rest...), x)
    # A number on a tape is not held in plain bits.
    isbits(d) && isbitstype(eltype(x)) && all(isbits, rest) &&
        return f(d, x, rest...)
    _is_plain(safe_partype(d)) && _is_plain(eltype(x)) &&
        all(r -> _is_plain(typeof(r)), rest) &&
        return forward_differentiated(f, d, x, rest...)
    return forward_differentiated(_as_float, d, x, f, rest...)
end
_is_plain(::Type{T}) where {T} = T <: AbstractFloat || isbitstype(T)
# A tape holds floats, and the quantile of a count is an integer.
_as_float(d, x, f::F, rest...) where {F} = float(f(d, x, rest...))

# `generic`, such as `convolved_cdf`, for the methods of a combination.
function _answer(generic::F, d, x) where {F}
    _has_own_rule(d, generic) && return _direct(d, x, generic)
    _is_plain(eltype(x)) && return _replayed(_direct, d, x, generic)
    return _replayed(_direct_apart, d, x, generic)
end
_has_own_rule(d, generic) = false
_direct(d, x, generic::F) where {F} = generic(d, _parts(d), x, d.method)
# The pass over a tape carries a derivative for every point on it, which one
# table for them all would have to carry too. A `Vector{Real}` has no table.
_direct_apart(d, x::Real, generic::F) where {F} = _direct(d, x, generic)
_direct_apart(d, x, generic::F) where {F} =
    _direct(d, convert(Vector{Real}, x), generic)

_parts(d::Convolved) = d.components
_parts(d::Union{Difference, Product, Ratio}) = (d.x, d.y)
_parts(d::Compound) = (d.count, d.summand)
