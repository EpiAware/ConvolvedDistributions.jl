# How a ReverseDiff tape holds what a law's methods answer.

# `f(d, x, rest...)` of the law `d` at `x`, a point or a batch.
#
# A compiled tape keeps the choices made when it was recorded: which counts a
# sum runs over, which side of a jump a point is on, what a search found. On a
# tape the call is therefore one node, which makes those choices again on every
# replay. It rebuilds the law with `map_params`, and refuses one it cannot
# rebuild with an error that names that method.
#
# A number on a tape points to it, so nothing held in plain bits is on one. What
# is not, such as a mixture, `forward_differentiated` looks through.
function _replayed(f::F, d, x, rest...) where {F}
    isbits(d) && isbitstype(eltype(x)) && return f(d, x, rest...)
    return forward_differentiated(f, d, x, rest...)
end

# `generic`, such as `convolved_cdf`, for the methods of a combination.
_answer(generic::F, d, x) where {F} = _replayed(_direct, d, x, generic)
_direct(d, x, generic::F) where {F} = generic(d, _parts(d), x, d.method)

_parts(d::Convolved) = d.components
_parts(d::Union{Difference, Product, Ratio}) = (d.x, d.y)
_parts(d::Compound) = (d.count, d.summand)
