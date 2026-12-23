# How a ReverseDiff tape holds what a law's methods answer.

# `f(d, x, rest...)` of the law `d` at `x`, a point or a batch.
#
# A compiled tape keeps the choices made when it was recorded: which counts a
# sum runs over, which side of a jump a point is on, what a search found. On a
# tape the call is therefore one node, which makes those choices again on every
# replay.
function _replayed(f::F, d, x, rest...) where {F}
    _is_off_tape(safe_partype(d)) && _is_off_tape(eltype(x)) &&
        return f(d, x, rest...)
    _rebuilds(d) || return f(d, x, rest...)
    return forward_differentiated(f, d, x, rest...)
end
# A number on a tape points to it, where a `Dual` is held in plain bits.
_is_off_tape(::Type{T}) where {T} =
    T <: Union{AbstractFloat, Integer} || isbitstype(T)
# `generic`, such as `convolved_cdf`, for the methods of a combination.
_answer(generic::F, d, x) where {F} = _replayed(_direct, d, x, generic)
_direct(d, x, generic::F) where {F} = generic(d, _parts(d), x, d.method)

_parts(d::Convolved) = d.components
_parts(d::Union{Difference, Product, Ratio}) = (d.x, d.y)
_parts(d::Compound) = (d.count, d.summand)

# Whether the tape can rebuild `d` from new parameters. A law of another package
# needs a `map_params` method for that; without one its calls are recorded step
# by step.
_rebuilds(d::_Combination) = all(_rebuilds, _parts(d))
# Nothing reaches a parameter that the family of a mixed law has captured.
_rebuilds(d::Mixed{F}) where {F} =
    (F <: Type || Base.issingletontype(F)) && _rebuilds(d.law)
_rebuilds(d::Distributions.Truncated) = _rebuilds(d.untruncated)
_rebuilds(d::Distributions.Censored) = _rebuilds(d.uncensored)
_rebuilds(d::Distributions.AffineDistribution) = _rebuilds(d.ρ)
_rebuilds(d::UnivariateMixture) =
    all(_rebuilds, Distributions.components(d))
function _rebuilds(d)
    parentmodule(typeof(d)) === Distributions && return true
    method = which(map_params, Tuple{typeof(primal), typeof(d)})
    return parentmodule(method) !== EpiAwareADTools
end
