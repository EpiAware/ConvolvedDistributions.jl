@doc "

Distribution of a ratio of two independent random variables.

`Ratio` represents ``Z = X / Y`` where `X` (the numerator) and `Y` (the
denominator) are independent univariate distributions. It is the
quotient member of the family: where [`Convolved`](@ref) sums two
delays, [`Difference`](@ref) takes their signed gap, and [`Product`](@ref)
scales one by the other, a ratio divides one by the other, as when a
rate, a proportion, or a normalised measurement is formed from two
independent uncertain quantities.

`Y` may not carry probability mass at zero: the constructor throws an
`ArgumentError` naming the denominator's family otherwise. Subject to
that, either component may have two-sided support — unlike
[`Product`](@ref), a `Ratio` accepts a sign-crossing numerator or
denominator directly, splitting the quadrature at zero rather than
rejecting it (see *Density and CDF computation* below). The support of
`Z` is the interval quotient of the component supports (division by an
interval straddling zero gives all of ``\\mathbb{R}``).

Value support is `Continuous` unconditionally, including when both
components are discrete: the ratio of two integer-valued variables is
supported on the rationals, which is not a lattice, so a `Discrete`
declaration could not honour the `pdf`-as-probability-mass contract.

# Independence

The construction assumes `X` and `Y` are independent. The density, CDF,
mean and variance below all rely on this; they are not correct for
dependent components.

# Density and CDF computation

Conditioning on `Y = y` and differentiating gives

```math
f_Z(z) = \\int |y|\\, f_X(z y)\\, f_Y(y)\\, \\mathrm{d}y ,
\\qquad
F_Z(z) = \\int_{y > 0} F_X(z y)\\, f_Y(y)\\, \\mathrm{d}y +
         \\int_{y < 0} \\bar{F}_X(z y)\\, f_Y(y)\\, \\mathrm{d}y .
```

Unlike [`Product`](@ref)'s Mellin form, there is no `1/y` factor: the
`|y|` weight suppresses mass near `y = 0` instead of amplifying it, so
the density stays bounded even when `Y`'s own density diverges there
(`Gamma`/`Weibull` shape below one). The `y`-integration splits at zero
because `|y|` has a kink there and the map `y \\mapsto z y` flips
orientation across it. The density window is intersected with the
*effective* (quantile-clamped) support of `X`, since the integrand's
mass sits near `y \\approx (\\text{mass of } X) / z` and shrinks like
`1/z` as `z` grows — a window tied only to `Y`'s own mass would miss it
in the tails. The CDF uses a saturated constant plus a transition
integral (as [`Convolved`](@ref) does), with a control variate anchored
at the window endpoint nearest zero; this is exact algebra, applied
unconditionally, and is what keeps the CDF accurate when `Y`'s density
diverges at zero and `F_X(0) > 0`.

Three pairs have closed forms: `Normal(0, \\sigma_X)` /
`Normal(0, \\sigma_Y)` gives `Cauchy(0, \\sigma_X / \\sigma_Y)` (zero
means only — the general case has no elementary form); `Gamma` /
`Gamma` gives a scaled `BetaPrime`; `Chisq` / `Chisq` gives a scaled
`FDist`. All other cases use the same AD-safe fixed-node Gauss-Legendre
quadrature (`gl_integrate`) the rest of the package uses.

Differentiating the `Normal`/`Normal` pair exactly at zero means omits
the `\\partial/\\partial\\mu` term (the true density does depend on
`\\mu` there; the branch only checks `iszero(\\mu)`), the same hazard the
package's equal-scale `Gamma`+`Gamma` convolution already has. Pass
`method = NumericSolver()` to differentiate through a mean at zero.

The `method` field selects the backend: an [`AnalyticalSolver`](@ref)
(the default) uses the analytic ratio where one exists and falls back
to quadrature otherwise, while a [`NumericSolver`](@ref) forces the
numeric path even for an analytic pair (useful for validation).

# Nesting

A `Ratio` can be a component of another combination's numeric
quadrature only when both the numerator and the denominator are
non-negative (this includes the `Gamma`/`Gamma` and `Chisq`/`Chisq`
analytic pairs and any non-negative numeric pair, but not the two-sided
`Normal`/`Normal` pair). Outside that regime the ratio's tails are
Cauchy-like, so no cheap effective-support bound is conservative and
nesting throws an `ArgumentError` naming the offending component,
rather than silently narrowing the outer window. Used as the outermost
distribution, a `Ratio` has no such restriction.

# Duck-typed components

A component may instead be duck-typed, implementing the
Distributions.jl univariate interface without subtyping
`UnivariateDistribution`. Construction does not check which methods a
component has: what it needs depends on where it sits and which
quantity is asked for, and a missing method fails on the call itself,
naming what to define. Verify a leaf up front with
`TestUtils.test_component_interface`. A duck-typed component has no
registered [`ratio_pair`](@ref) closed form, so it routes through
numeric quadrature rather than an analytic fast path.

# See also
- [`ratio`](@ref): Constructor function
- [`Convolved`](@ref): The sum ``X + Y``
- [`Difference`](@ref): The signed gap ``X - Y``
- [`Product`](@ref): The product ``X Y``
"
struct Ratio{
        X, Y,
        M <: AbstractSolverMethod,
    } <:
    AbstractConvolvedDistribution{Distributions.Univariate, Continuous}
    "The numerator component (the `X` in `Z = X / Y`)."
    x::X
    "The denominator component (the `Y` in `Z = X / Y`)."
    y::Y
    "Solver method choosing the analytic vs numeric quadrature backend."
    method::M

    function Ratio(
            x::X, y::Y;
            method::AbstractSolverMethod = AnalyticalSolver()
        ) where {X, Y}
        _check_component(x, "ratio")
        _check_component(y, "ratio")
        _check_denominator(y)
        return new{X, Y, typeof(method)}(x, y, method)
    end
end

# Reject a denominator with probability mass at zero: an atom of a
# discrete distribution, or a degenerate point mass at zero (any
# distribution with minimum == maximum == 0). Z = X / Y is undefined on
# that event, so this is checked at construction (called from the inner
# constructor, so `Ratio(...)` cannot bypass it), matching `Product`'s
# construction-time rejection of sign-crossing supports.
function _check_denominator(y)
    atom = _has_atom_at_zero(y)
    degenerate = iszero(minimum(y)) && iszero(maximum(y))
    (atom || degenerate) && throw(
        ArgumentError(
            "ratio requires a denominator with no probability mass at " *
                "zero, but $(nameof(typeof(y))) puts mass there; Z = X / Y " *
                "is undefined on that event"
        )
    )
    return nothing
end

# A denominator with an actual discrete atom at zero: a genuine
# `DiscreteUnivariateDistribution`, or a duck-typed leaf whose `eltype`
# is an `Integer` (the package's definition of discrete, see
# `_component_support` in `src/interface.jl`). A continuous density at
# zero is NOT an atom (`pdf(y, 0) > 0` alone means nothing; e.g.
# `Gamma(1, 1)` has `pdf(0) = 1` but zero mass there), so the check is
# gated on discreteness. The `isa DiscreteUnivariateDistribution` branch
# also catches a fractional-grid discrete leaf that `_component_support`
# reads as continuous (only integer lattices count as `Discrete`), so a
# stable existing behaviour is preserved, while a duck-typed leaf with
# no `Base.eltype` is taken as continuous and not gated -- matching how
# the package treats such a leaf elsewhere.
#
# `hasmethod(insupport)` guards the duck-typed branch: a discrete
# duck (e.g. `LatticeDuckPoisson` in the tests) may not define
# `Distributions.insupport` at all (it is only defined for
# `UnivariateDistribution` subtypes in Distributions.jl), and a raw
# `MethodError` at construction would be a worse failure than the
# atom-at-zero guard it is serving. A leaf that DOES define it gets the
# full check; a genuine `DiscreteUnivariateDistribution` always defines
# it, so the guard never short-circuits the real path.
function _has_atom_at_zero(y)
    is_discrete = y isa DiscreteUnivariateDistribution ||
        _component_support(typeof(y)) === Discrete
    is_discrete || return false
    hasmethod(insupport, Tuple{typeof(y), Real}) || return false
    return insupport(y, 0) && pdf(y, 0) > 0
end

@doc "

Create the distribution of a ratio of two independent variables.

Returns a [`Ratio`](@ref) representing ``Z = X / Y``, the quotient
member of the family: where [`convolved`](@ref) sums two delays,
[`difference`](@ref) takes their signed gap, and [`product`](@ref)
scales one by the other, a ratio divides one by the other. `Y` must not
carry probability mass at zero (`ArgumentError`, naming the family,
otherwise); either component may otherwise have two-sided support.

`X` and `Y` are assumed independent.

# Arguments
- `x`: The numerator distribution (the `X` in `Z = X / Y`), a
  `UnivariateDistribution` or a duck-typed component.
- `y`: The denominator distribution (the `Y` in `Z = X / Y`), a
  `UnivariateDistribution` or a duck-typed component, with no
  probability mass at zero. A discrete duck-typed denominator must
  define `Distributions.insupport` (in addition to the interface
  `TestUtils.test_component_interface` checks) for the atom-at-zero
  check to apply; without it the leaf is admitted and the check is
  skipped.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the
  default) or [`NumericSolver`](@ref). `NumericSolver` forces numeric
  quadrature even for an analytic pair, mirroring `convolved`.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Ratio`](@ref) distribution of the quotient `Z = X / Y`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# A rate: an independent count divided by an independent exposure time.
d = ratio(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
mean(d)

# output

3.0
```

# See also
- [`Ratio`](@ref): The distribution type
- [`convolved`](@ref): The sum ``X + Y``
- [`difference`](@ref): The signed gap ``X - Y``
- [`product`](@ref): The product ``X Y``
- [`evaluation_path`](@ref): Check the route without asserting it.
"
function ratio(
        x, y;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    d = Ratio(x, y; method = method)
    _check_route(d, strict)
    return d
end

# The component-family names for a `strict = true` construction error
# (see `_check_strict` in interface.jl).
_family_names(d::Ratio) = (nameof(typeof(d.x)), nameof(typeof(d.y)))

# A `Ratio` has no lattice or mixed fold: a residual pair with a
# discrete leaf always means quadrature over its point masses (see
# `_check_atoms_visible`, interface.jl).
_exact_fold_route(::Ratio, ::Tuple) = false

# ---------------------------------------------------------------------------
# Interface: params / support / sampling
# ---------------------------------------------------------------------------

params(d::Ratio) = (params(d.x), params(d.y))

# Wraps `float` (unlike `Product`'s `eltype`): the value support is
# Continuous even for two integer-valued components, and an `Int` eltype
# would make `rand(rng, d, n)` allocate a container that cannot hold the
# quotient.
function Base.eltype(::Type{<:Ratio{X, Y}}) where {X, Y}
    return float(promote_type(eltype(X), eltype(Y)))
end

# Guard the indeterminate 0 * Inf = NaN, exactly as `maximum(d::Product)`
# does: a zero endpoint paired with an unbounded one gives 0, not NaN.
_ratio_bound(u, v) = (iszero(u) || iszero(v)) ? zero(u) * zero(v) : u * v

# The reciprocal interval 1/Y, by cases on where the denominator's
# support sits relative to zero (`_check_denominator` has already ruled
# out a denominator confined to {0}). An end straddling zero maps to an
# infinite reciprocal end.
function _ratio_reciprocal_interval(ymin, ymax)
    if ymin > 0 || ymax < 0
        return 1 / ymax, 1 / ymin
    elseif iszero(ymin) && ymax > 0
        return 1 / ymax, oftype(1 / ymax, Inf)
    elseif iszero(ymax) && ymin < 0
        return oftype(1 / ymin, -Inf), 1 / ymin
    else
        return oftype(1 / ymin, -Inf), oftype(1 / ymax, Inf)
    end
end

# The support of Z = X / Y is the min/max of the four corner products of
# X's support with the reciprocal interval of Y's support (interval
# division, reciprocal first): monotone in each factor once the
# reciprocal interval is known, so the extremes of Z occur at some
# combination of the extremes of X and of 1/Y.
function _ratio_corners(d::Ratio)
    xmin, xmax = minimum(d.x), maximum(d.x)
    rlo, rhi = _ratio_reciprocal_interval(minimum(d.y), maximum(d.y))
    return _ratio_bound(xmin, rlo), _ratio_bound(xmin, rhi),
        _ratio_bound(xmax, rlo), _ratio_bound(xmax, rhi)
end

function minimum(d::Ratio)
    c1, c2, c3, c4 = _ratio_corners(d)
    return _min2(_min2(c1, c2), _min2(c3, c4))
end

function maximum(d::Ratio)
    c1, c2, c3, c4 = _ratio_corners(d)
    return _max2(_max2(c1, c2), _max2(c3, c4))
end

function insupport(d::Ratio, z::Real)
    return minimum(d) <= z <= maximum(d)
end

function Base.rand(rng::AbstractRNG, d::Ratio)
    return rand(rng, d.x) / rand(rng, d.y)
end

sampler(d::Ratio) = d

# ---------------------------------------------------------------------------
# Moments: no honest exact algebra in general
# ---------------------------------------------------------------------------
#
# E[X / Y] = E[X] E[1/Y] under independence, but the inverse moment of the
# denominator is not generally available and need not exist (it diverges
# whenever f_Y(0) > 0), so there is nothing to copy from Product's exact
# independent-moment algebra. Delegation is keyed on `ratio_pair(d.x, d.y)`,
# not `_maybe_analytic(d)`: NumericSolver selects the density/CDF route and
# says nothing about whether a moment exists.

# The analytic ratio distribution to delegate `mean`/`var`/`std` to, or an
# error naming the component families when none exists.
function _ratio_moment_source(d::Ratio)
    analytic = ratio_pair(d.x, d.y)
    analytic === nothing && throw(
        ArgumentError(
            "mean(Ratio) has no closed form for components " *
                "$(_family_names(d)): E[X / Y] = E[X] E[1/Y] needs an " *
                "inverse moment of the denominator, which this package does " *
                "not compute and which need not exist; the analytic pairs " *
                "(zero-mean Normal/Normal, Gamma/Gamma, Chisq/Chisq) " *
                "delegate to their closed form instead"
        )
    )
    return analytic
end

@doc "

Mean of the ratio, delegating to the analytic ratio distribution's own
mean (`NaN` for the zero-mean `Normal`/`Normal` pair, since its ratio is
`Cauchy`). Throws an `ArgumentError` naming the component families when
no analytic ratio exists: `E[X / Y] = E[X] E[1/Y]` needs an inverse
moment of the denominator, which is not generally available.

See also: [`var`](@ref), [`std`](@ref)
"
mean(d::Ratio) = mean(_ratio_moment_source(d))

@doc "

Variance of the ratio, delegating to the analytic ratio distribution's
own variance. See [`mean`](@ref) for when this throws.

See also: [`mean`](@ref), [`std`](@ref)
"
var(d::Ratio) = var(_ratio_moment_source(d))

@doc "

Standard deviation of the ratio, delegating to the analytic ratio
distribution's own standard deviation. See [`mean`](@ref) for when this
throws.

See also: [`var`](@ref), [`mean`](@ref)
"
std(d::Ratio) = std(_ratio_moment_source(d))

# ---------------------------------------------------------------------------
# Analytical fast paths
# ---------------------------------------------------------------------------

# `ratio_pair` (solver_dispatch.jl) is the analytic-pair hook: the
# zero-mean Normal/Normal pair (Cauchy), Gamma/Gamma (scaled BetaPrime),
# and Chisq/Chisq (scaled FDist).

# The analytic ratio to use for `d`, or `nothing` when none exists or
# when `d.method` is a `NumericSolver` requesting the numeric path.
function _maybe_analytic(d::Ratio)
    d.method isa NumericSolver && return nothing
    return ratio_pair(d.x, d.y)
end

# A `Ratio` has quadrature as its only numeric route.
_pdf_route(d::Ratio, z::Real) = _numeric_pdf(d, z)
_cdf_route(d::Ratio, z::Real) = _numeric_cdf(d, z)

# ---------------------------------------------------------------------------
# Nesting: composite window quantile
# ---------------------------------------------------------------------------

# `Ratio` with a numerator confined to `[0, Inf)` and a denominator
# confined to `[0, Inf)` is monotone (increasing in X, decreasing in Y),
# so pairing `p` in the numerator with `1 - p` in the denominator bounds
# the ratio quantile by a union bound, trimming at most
# `2 * _CONVOLVED_TAIL` — the multiplicative analogue of
# `_window_quantile(::Difference, p)` (subtraction pairs opposing tails;
# division does the same). The denominator's infimum may be exactly
# zero (e.g. `Gamma`, `Chisq`): `_check_denominator` already forbids any
# probability mass sitting at zero, so `_window_quantile(d.y, 1 - p)`
# for `p` bounded away from `1` is finite and strictly positive, and the
# union bound still holds (it is only wider than the strictly-positive
# case, never wrong). Outside `minimum(d.x) >= 0 && minimum(d.y) >= 0`
# the tails are Cauchy-like and no cheap quantile bound is conservative,
# so this throws rather than silently corrupting an outer combination's
# window (only relevant when `d` is nested as a component of another
# combination's numeric quadrature; used as the outermost distribution
# it is unaffected).
@noinline function _window_quantile(d::Ratio, p::Real)
    (minimum(d.x) >= 0 && minimum(d.y) >= 0) || _throw_ratio_window(d)
    return _window_quantile(d.x, p) / _window_quantile(d.y, 1 - p)
end

function _throw_ratio_window(d::Ratio)
    throw(
        ArgumentError(
            "a Ratio with numerator $(nameof(typeof(d.x))) reaching below " *
                "zero, or denominator $(nameof(typeof(d.y))) reaching below " *
                "zero, has no cheap effective-support bound, so it cannot be " *
                "a component of another combination's numeric quadrature; " *
                "use a non-negative numerator with a non-negative " *
                "denominator, or place the ratio outermost"
        )
    )
end

# Default `quantile_initial_guess`: numerator quantile at `p` over
# denominator quantile at `1 - p` (opposing tails, as the Difference
# guess does for subtraction), falling back to the median ratio when
# that is not finite (sign-crossing denominator), and to zero as a
# last resort (symmetric numerator and denominator both about zero). A
# downstream package overrides this per type.
function quantile_initial_guess(d::Ratio, p::Real)
    _validate_quantile_p(p)
    g = float(quantile(d.x, p)) / float(quantile(d.y, 1 - p))
    isfinite(g) && return [g]
    m = float(quantile(d.x, 0.5)) / float(quantile(d.y, 0.5))
    return [isfinite(m) ? m : zero(m)]
end

# ---------------------------------------------------------------------------
# CDF / logcdf / pdf / logpdf
# ---------------------------------------------------------------------------

@doc "

Compute the cumulative distribution function.

Uses the analytic ratio where one applies, otherwise AD-safe numeric
quadrature split into the `Y > 0` / `Y < 0` branches (see the `Ratio`
docstring's *Density and CDF computation* section).

See also: [`logcdf`](@ref)
"
function cdf(d::Ratio, z::Real)
    return ratio_cdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the log cumulative distribution function.

See also: [`cdf`](@ref)
"
function logcdf(d::Ratio, z::Real)
    return ratio_logcdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never
occurs as the event `X = Inf`, so `ccdf(d, Inf)` is
`1 - occurrence_probability(d)` and not zero; the survival conditional on
occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See
[`occurrence_probability`](@ref).

See also: [`cdf`](@ref)
"
function ccdf(d::Ratio, z::Real)
    return ratio_ccdf(d, (d.x, d.y), z, d.method)
end

function logccdf(d::Ratio, z::Real)
    return ratio_logccdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the probability density function.

Uses the exact analytic ratio density where one applies, otherwise the
AD-safe numeric quadrature ``f_Z(z) = \\int |y| f_X(z y) f_Y(y)
\\,\\mathrm{d}y``.

See also: [`logpdf`](@ref)
"
function pdf(d::Ratio, z::Real)
    return ratio_pdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the log probability density function.

See also: [`pdf`](@ref), [`logcdf`](@ref)
"
function logpdf(d::Ratio, z::Real)
    return ratio_logpdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the quantile (inverse CDF) of the ratio.

Routes through [`ratio_quantile`](@ref), so a registered analytic pair
(currently `Normal`/`Normal` with both means zero, `Gamma`/`Gamma` and
`Chisq`/`Chisq`) is answered exactly. Any other pair falls through to
the `NumericSolver` arm, which inverts the `cdf` in core.

See also: [`cdf`](@ref)
"
function quantile(d::Ratio, p::Real)
    _validate_quantile_p(p)
    return ratio_quantile(d, (d.x, d.y), p, d.method)
end
