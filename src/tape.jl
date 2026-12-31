# `f(d, x, rest...)` of the law `d` at `x`, a point or a batch, so that a
# compiled ReverseDiff tape can replay it.
#
# A tape keeps the choices made when it was recorded, such as which counts a sum
# runs over. As one node, the call makes them again on every replay, with the
# law rebuilt by `map_params`. Inlined, as a call that is compiled for any `f`
# allocates.
@inline _replayed(f::F, d, x, rest...) where {F} =
    has_native_law(d) === nothing ? _on_tape(f, d, x, rest...) :
    _on_tape(_natively, d, x, f, rest...)
# Whether the law is valid is asked again on each replay too.
@inline _natively(d, x, f::F, rest...) where {F} =
    has_native_law(d) ? _on_tape(f, native_law(d), x, rest...) :
    f(d, x, rest...)
@inline function _on_tape(f::F, d, x, rest...) where {F}
    _in_numbers(typeof((d, rest...)), typeof(x)) &&
        return _on_numbers(f, (d, rest...), x)
    # A number on a tape is not held in plain bits.
    isbits(d) && isbitstype(eltype(x)) && all(isbits, rest) &&
        return f(d, x, rest...)
    _holds_plain(d) && _is_plain(eltype(x)) &&
        all(r -> _is_plain(typeof(r)), rest) &&
        return forward_differentiated(f, d, x, rest...)
    return forward_differentiated(_as_float, d, x, f, rest...)
end
_is_plain(::Type{T}) where {T} = T <: AbstractFloat || isbitstype(T)
# Marked as having no derivative, as the parts of a mixture can be of any type
# and are then asked one at a time.
_holds_plain(d) = _is_plain(safe_partype(d))
# A tape holds floats, and the quantile of a count is an integer.
_as_float(d, x, f::F, rest...) where {F} = float(f(d, x, rest...))

# `generic`, such as `convolved_cdf`, for the methods of a combination.
function _answer(generic::F, d, x) where {F}
    _has_own_rule(d, generic) && return _direct(d, x, generic)
    return _replayed(_direct, d, x, generic)
end
_has_own_rule(d, generic) = false
_direct(d, x, generic::F) where {F} = generic(d, _parts(d), x, d.method)

_parts(d::Convolved) = d.components
_parts(d::Union{Difference, Product, Ratio}) = (d.x, d.y)
_parts(d::Compound) = (d.count, d.summand)
