# ============================================================================
# Finite-support discrete components: exact closed forms
# ============================================================================
#
# `DiscreteNonParametric` is a common discretised-delay type across the
# EpiAware stack, yet `support_kind` reads
# it as `Continuous`: its `eltype` is the float type of its support, so
# the integer-lattice folds cannot serve it, and a combination of two
# such components was routed to Gauss-Legendre quadrature, whose nodes
# never land on an atom -- a density identically zero, returned silently.
# The exact answer needs no grid at all. For two finite atom
# sets the combination is again a finite atom set, enumerated once by
# pairing every atom of one with every atom of the other; registering
# that as the pair's closed form (the `*_pair` methods below) makes the
# result an ordinary `DiscreteNonParametric`, so `pdf`/`cdf`/`quantile`
# come from Distributions.jl, `evaluation_path` reports `:analytic`,
# `is_exact` reports `true`, mismatched and irregular grids are handled
# identically, and `Convolved`'s n-ary collapse folds three or more such
# components pairwise for free.
#
# A finite atom set next to a CONTINUOUS component is exact in closed
# form too: `D + Y` is the finite mixture of the shifted laws `Y + s_i`
# with weights `p_i` (and `s_i - Y`, `Y - s_i`, `s_i * Y`, `Y / s_i` for
# the other members), which `_AtomMixture` below evaluates exactly. A finite
# atom set next to an INTEGER-LATTICE
# discrete component stays on the mixed fold (`_mixed_pdf` and
# its `Difference`/`Product` twins), which evaluates the atom set's pmf
# pointwise and is exact for it; a `MixtureModel` of discrete laws has
# no `quantile`, so a closed form there would take a route away.
#
# None of this changes a combination's value-support type parameter. `S`
# is derived from the component TYPES (`_components_support`), and a
# `DiscreteNonParametric` is `Continuous` there by design (a grid is a
# runtime value; see `support_kind`). A pair of atom sets is
# therefore a `Continuous`-typed combination whose every quantity is
# exact: `is_exact` is the predicate to consult, not `value_support`.

# ---------------------------------------------------------------------------
# Atoms and rounding
# ---------------------------------------------------------------------------
#
# Atoms are found by arithmetic, so `0.1 + 0.2` is not quite `0.3`, and
# `1.1 - 1` not quite `0.1`. Two points are the same atom when rounding can
# explain the difference, given the `largest` number that went into them.
function _rounding(largest)
    x = float(primal(largest))
    return isfinite(x) ? 64 * eps(x) : zero(x)
end

# The atom of `C` that `c` is up to rounding, or `c` if there is none.
_nearby_atom(C, c, largest) = c
_nearby_atom(C::Distributions.Truncated, c, largest) =
    _nearby_atom(C.untruncated, c, largest)
_nearby_atom(C::Dirac, c, largest) = _snap((C.value,), 1, c, largest)
function _nearby_atom(C::DiscreteNonParametric, c, largest)
    i = searchsortedfirst(support(C), c - _rounding(largest))
    return _snap(support(C), i, c, largest)
end
function _snap(atoms, i, c, largest)
    i > length(atoms) && return float(c)
    atom = oftype(float(primal(c)), primal(atoms[i]))
    near = abs(atom - primal(c)) <= _rounding(largest)
    return near ? oftype(float(c), atom) : float(c)
end

# Evaluate `f` at `z` for the closed-form `law` of `d`. Rounding can put `z`
# beside an atom of the law, so it is moved onto it first.
_evaluate(f::F, d, law, z) where {F} = f(law, z)
_evaluate(::typeof(quantile), d, law::DiscreteNonParametric, p::Real) =
    quantile(law, p)
# The smallest value that reaches the level, also where there is a gap between
# two parts of a mixture. `Distributions` gives some value in the gap.
_evaluate(::typeof(quantile), d, law::UnivariateMixture, p::Real) =
    _numeric_quantile(d, p)
# Weights that are rounded can add up to a little more than one.
function _evaluate(
        f::Union{typeof(cdf_ad_safe), typeof(ccdf_ad_safe)}, d,
        law::UnivariateMixture, z::Real
    )
    p = f(law, z)
    return primal(p) > 1 ? one(p) : p
end
# The parts are added up on the log scale only where the value underflows, as
# the logs of rounded weights lose digits.
for (log_f, f) in (
        (:logpdf_ad_safe, :pdf_ad_safe), (:logcdf_ad_safe, :cdf_ad_safe),
        (:logccdf_ad_safe, :ccdf_ad_safe),
    )
    @eval function _evaluate(
            ::typeof($log_f), d, law::UnivariateMixture, z::Real
        )
        p = _evaluate($f, d, law, z)
        return _underflows(p) ? $log_f(law, z) : log(p)
    end
end
# Away from the atoms `Distributions` gives a zero that is not of the type of
# the other values.
function _evaluate(f::F, d, law::DiscreteNonParametric, z::Real) where {F}
    T = float(promote_type(typeof(z), eltype(support(law)), eltype(probs(law))))
    return convert(T, f(law, _nearby_atom(law, z, _largest_operand(d, z))))
end

# The largest number that can have gone into the value `z` of `d`.
_largest_operand(d, z) = abs(z)
_largest_operand(d::Difference, z) =
    abs(z) + min(_largest_value(d.x), _largest_value(d.y))
function _largest_operand(d::Convolved, z)
    # Non-negative terms are no larger than their sum.
    all(c -> minimum(c) >= 0, d.components) && return abs(z)
    return maximum(_largest_value, d.components; init = abs(z))
end
_largest_value(c) = max(abs(minimum(c)), abs(maximum(c)))

# Merge the values that are one atom up to rounding. `sizes` holds the largest
# number that went into each. The groups are found on primal values, and
# the first value of each is kept, so the support has the element type of the
# parts. Summing the weights by group mutates no array, which ReverseDiff cannot
# follow.
function _merge_atoms(
        values::AbstractVector, weights::AbstractVector,
        sizes::AbstractVector = map(abs, values)
    )
    pv = map(v -> float(primal(v)), values)
    groups = Vector{Vector{Int}}()
    for i in sortperm(pv)
        if !isempty(groups)
            j = first(last(groups))
            largest = max(primal(sizes[i]), primal(sizes[j]))
            if pv[i] - pv[j] <= _rounding(largest)
                push!(last(groups), i)
                continue
            end
        end
        push!(groups, [i])
    end
    xs = map(g -> values[first(g)], groups)
    ps = map(g -> sum(i -> weights[i], g), groups)
    return DiscreteNonParametric(xs, ps)
end

# Every atom of `a` combined with every atom of `b` under `op`, as one
# merged atom set. Comprehensions (not broadcasts) so a tracked
# probability vector yields a plain `Vector` of tracked reals rather
# than a `TrackedArray`.
function _atom_combination(
        op::F, a::DiscreteNonParametric, b::DiscreteNonParametric
    ) where {F}
    sa, pa = support(a), probs(a)
    sb, pb = support(b), probs(b)
    values = vec([op(x, y) for x in sa, y in sb])
    weights = vec([px * py for px in pa, py in pb])
    # Adding and subtracting lose digits relative to the parts.
    op === (+) || op === (-) || return _merge_atoms(values, weights)
    sizes = vec([max(abs(x), abs(y)) for x in sa, y in sb])
    return _merge_atoms(values, weights, sizes)
end

# ---------------------------------------------------------------------------
# A finite atom set combined with a continuous component
# ---------------------------------------------------------------------------
#
# `Z = mu_i + sigma_i * Y` with probability `p_i`: a mixture of copies of a
# continuous component `Y`, one for each atom. A sum shifts (`mu_i = s_i`,
# `sigma_i = 1`), a difference shifts and reflects (`sigma_i = -1`) or negates
# the shift, a product scales (`sigma_i = s_i`), and a ratio scales by the
# reciprocal.
_atom_mixture(mu, sigma, atoms, base) = Distributions.MixtureModel(
    [m + s * base for (m, s) in zip(mu, sigma)], probs(atoms)
)

# --- two finite atom sets ---------------------------------------------------

function convolve_pair(a::DiscreteNonParametric, b::DiscreteNonParametric)
    return _atom_combination(+, a, b)
end
# A mixture of values that need not be whole, as the table it is.
_as_table(c) = c
_as_table(c::UnivariateMixture{Discrete, <:Dirac}) =
    support_kind(typeof(c)) === Discrete ? c :
    _merge_atoms(map(part -> part.value, components(c)), probs(c))

convolve_pair(a::DiscreteNonParametric, b::Dirac) =
    convolve_pair(a, DiscreteNonParametric([b.value], [1.0]))
convolve_pair(a::Dirac, b::DiscreteNonParametric) = convolve_pair(b, a)

function difference_pair(x::DiscreteNonParametric, y::DiscreteNonParametric)
    return _atom_combination(-, x, y)
end

function product_pair(x::DiscreteNonParametric, y::DiscreteNonParametric)
    return _atom_combination(*, x, y)
end

# `Ratio` rejects a denominator with mass at zero at construction; the
# guard here only keeps a direct call on such a pair from dividing by
# zero.
function ratio_pair(x::DiscreteNonParametric, y::DiscreteNonParametric)
    any(iszero, support(y)) && return nothing
    return _atom_combination(/, x, y)
end

# --- a finite atom set and a continuous component ---------------------------

function convolve_pair(
        a::DiscreteNonParametric, b::ContinuousUnivariateDistribution
    )
    s = support(a)
    return _atom_mixture(s, map(one, s), a, b)
end
function convolve_pair(
        a::ContinuousUnivariateDistribution, b::DiscreteNonParametric
    )
    return convolve_pair(b, a)
end

# `s - Y` is the reflection `-Y` shifted by `s`: an affine copy with a
# negative scale. `X - s` is `X` shifted by `-s`.
function difference_pair(
        x::DiscreteNonParametric, y::ContinuousUnivariateDistribution
    )
    s = support(x)
    return _atom_mixture(s, map(v -> -one(v), s), x, y)
end
function difference_pair(
        x::ContinuousUnivariateDistribution, y::DiscreteNonParametric
    )
    s = support(y)
    return _atom_mixture(map(-, s), map(one, s), y, x)
end

# `Product` requires non-negative supports, so every atom is `>= 0`. An
# atom AT zero would put a point mass at zero next to a continuous
# density -- a mixed measure no `pdf` can represent -- so, exactly as
# `_check_mixed_atom_at_zero` rejects a lattice-discrete factor with
# mass at zero, no closed form is offered and construction fails on the
# atoms-under-quadrature guard instead.
function product_pair(
        x::DiscreteNonParametric, y::ContinuousUnivariateDistribution
    )
    s = support(x)
    any(iszero, s) && return nothing
    return _atom_mixture(map(zero, s), s, x, y)
end
function product_pair(
        x::ContinuousUnivariateDistribution, y::DiscreteNonParametric
    )
    return product_pair(y, x)
end

# `X / s_i` is `X` scaled by `1 / s_i`; the denominator's atoms are
# non-zero by construction (`_check_denominator`). `D / Y` has no such
# form: `s_i / Y` needs the law of a reciprocal, which this package does
# not compute.
function ratio_pair(
        x::ContinuousUnivariateDistribution, y::DiscreteNonParametric
    )
    s = support(y)
    any(iszero, s) && return nothing
    return _atom_mixture(map(zero, s), map(v -> one(v) / v, s), y, x)
end

# --- a finite atom set and a nested combination ----------------------------
#
# A `Continuous`-typed family member next to an atom set resolves through
# its own closed form first: an inner pair of atom sets has collapsed to
# one, so the outer pair collapses too, and an inner continuous closed
# form takes the mixture above. An inner combination with no closed form
# offers none here either, so `evaluation_path` keeps recursing honestly
# through nesting (a flat `convolved(x, y, atoms)` call folds the atoms
# into whichever continuous component they can, and integrates the
# rest). More specific than the `ContinuousUnivariateDistribution`
# methods above, which a `Continuous`-typed member also matches.
const _ContinuousMember = AbstractConvolvedDistribution{
    Distributions.Univariate, Continuous,
}

function _resolve_then(
        pair::F, atoms::DiscreteNonParametric, d::_ContinuousMember
    ) where {F}
    inner = _maybe_analytic(d)
    inner === nothing && return nothing
    return pair(atoms, inner)
end

function convolve_pair(a::DiscreteNonParametric, b::_ContinuousMember)
    return _resolve_then(convolve_pair, a, b)
end
convolve_pair(a::_ContinuousMember, b::DiscreteNonParametric) =
    convolve_pair(b, a)

function difference_pair(x::DiscreteNonParametric, y::_ContinuousMember)
    return _resolve_then(difference_pair, x, y)
end
function difference_pair(x::_ContinuousMember, y::DiscreteNonParametric)
    inner = _maybe_analytic(x)
    inner === nothing && return nothing
    return difference_pair(inner, y)
end

function product_pair(x::DiscreteNonParametric, y::_ContinuousMember)
    return _resolve_then(product_pair, x, y)
end
product_pair(x::_ContinuousMember, y::DiscreteNonParametric) =
    product_pair(y, x)

function ratio_pair(x::_ContinuousMember, y::DiscreteNonParametric)
    inner = _maybe_analytic(x)
    inner === nothing && return nothing
    return ratio_pair(inner, y)
end
