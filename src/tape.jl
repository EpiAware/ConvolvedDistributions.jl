# `f(d, x, rest...)` of the law `d` at `x`, a point or a batch, so that a
# compiled ReverseDiff tape can replay it.
#
# A tape keeps the choices made when it was recorded, such as which counts a sum
# runs over. As one node, the call makes them again on every replay, with the
# law rebuilt by `map_params`.
function _replayed(f::F, d, x, rest...) where {F}
    # A number on a tape is not held in plain bits.
    isbits(d) && isbitstype(eltype(x)) && return f(d, x, rest...)
    return forward_differentiated(f, d, x, rest...)
end

# `generic`, such as `convolved_cdf`, for the methods of a combination.
_answer(generic::F, d, x) where {F} = _replayed(_direct, d, x, generic)
_direct(d, x, generic::F) where {F} = generic(d, _parts(d), x, d.method)

_parts(d::Convolved) = d.components
_parts(d::Union{Difference, Product, Ratio}) = (d.x, d.y)
_parts(d::Compound) = (d.count, d.summand)
