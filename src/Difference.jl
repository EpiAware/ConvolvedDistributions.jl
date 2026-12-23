@doc "

Distribution of a difference of two independent random variables.

`Difference` represents ``Z = X - Y`` where `X` and `Y` are independent
univariate distributions. It is the dual of [`Convolved`](@ref) (the sum
``X + Y``): a convolution of `X` with the reflection of `Y`. Where a
convolution gathers two delays into one longer gap, a difference is the
signed gap between two events, so it arises as a derived observation
(for example the offset between two independently timed measurements)
rather than as a delay leaf.

Because the subtraction reflects `Y`, the support of `Z` is in general
two-sided and can be negative: it runs from ``\\min(X) - \\max(Y)`` to
``\\max(X) - \\min(Y)``, taking the value ``\\pm\\infty`` where a component
is unbounded. `Z` is therefore not a non-negative delay distribution;
treat a `Difference` as an observation or derived quantity, not as a delay
leaf.

# Duck-typed components

A component may instead be duck-typed, implementing the
Distributions.jl univariate interface without subtyping
`UnivariateDistribution`. Construction does not check which methods a
component has: what it needs depends on where it sits and which
quantity is asked for, and a missing method fails on the call itself,
naming what to define. Verify a leaf up front with
`TestUtils.test_component_interface`. A duck-typed component has no
registered [`difference_pair`](@ref) closed form, so it routes through
numeric quadrature rather than an analytic fast path; a discrete leaf
must define `Base.eltype` as an `Integer` type to be typed `Discrete`
and reach the exact lattice fold. A discrete duck next to a continuous
`UnivariateDistribution` component is NOT routed through the mixed
fold (that requires both components to be real
`UnivariateDistribution`s) — it evaluates by quadrature, which
cannot see a comb of point masses, so the density is silently ~0
there; see [`is_exact`](@ref).

# Value support

Derived from the components, not hardcoded: a `Difference` of two
integer-lattice discrete distributions is itself `Discrete`, with a
two-sided integer support, and its density/CDF are computed by an exact
fold over the integer lattice instead of quadrature (see
[`is_exact`](@ref)). Otherwise it is `Continuous`, as before.

A `Difference` with exactly one integer-lattice discrete side (`x` or
`y`, not both) also evaluates exactly, folding the other side's
density/CDF over the discrete component's own lattice window;
the two argument orders reflect differently since subtraction is not
commutative (see the mixed fold in `src/Difference.jl`).

# Independence

The construction assumes `X` and `Y` are independent. The density, CDF,
mean and variance below all rely on this; they are not correct for
dependent components.

# Density and CDF computation

The density is the cross-correlation of the two component densities:

```math
f_Z(z) = \\int f_X(z + y)\\, f_Y(y)\\, \\mathrm{d}y
```

and the CDF integrates `X`'s CDF against `Y`'s density:

```math
F_Z(z) = \\int F_X(z + y)\\, f_Y(y)\\, \\mathrm{d}y .
```

For a `Normal`-`Normal` pair the closed form
``\\mathrm{Normal}(\\mu_X - \\mu_Y, \\sqrt{\\sigma_X^2 + \\sigma_Y^2})`` is
used directly unless a [`NumericSolver`](@ref) method is set. All other
`Continuous`-typed cases use AD-safe fixed-node Gauss-Legendre quadrature
(`gl_integrate`), the same construction [`Convolved`](@ref) uses: the
integral is mapped from the fixed reference domain ``(-1, 1)`` onto the
integration bounds inside the integrand and reduced as a bare weighted
dot product, so every AD backend specialises on the integrand's own type
and component `Dual`s and tangents propagate. A `Discrete`-typed
`Difference` never reaches quadrature at all — see \"Value support\"
above.

The `method` field selects the backend: an [`AnalyticalSolver`](@ref) (the
default) uses the analytic difference where one exists and falls back to
the numeric path otherwise, while a [`NumericSolver`](@ref) forces that
numeric path even for a `Normal`-`Normal` pair (useful for validation).
For a `Continuous`-typed `Difference` the numeric path is quadrature;
for a `Discrete`-typed one it is the exact integer-lattice fold, never
quadrature — `NumericSolver` means \"skip the closed form\", not \"run
Gauss-Legendre\".

# See also
- [`difference`](@ref): Constructor function
- [`Convolved`](@ref): The dual sum ``X + Y``
"
struct Difference{
        X, Y,
        M <: AbstractSolverMethod, S <: Distributions.ValueSupport,
    } <:
    AbstractConvolvedDistribution{Distributions.Univariate, S}
    "The minuend component (the `X` in `Z = X - Y`)."
    x::X
    "The subtrahend component (the `Y` in `Z = X - Y`)."
    y::Y
    "Solver method choosing the analytic vs numeric quadrature backend."
    method::M

    function Difference(
            x::X, y::Y;
            method::AbstractSolverMethod = AnalyticalSolver()
        ) where {X, Y}
        _check_component(x, "difference")
        _check_component(y, "difference")
        S = _components_support((x, y))
        return new{X, Y, typeof(method), S}(x, y, method)
    end
end

# Discrete-typed alias: matches only when both `x` and `y` are
# integer-lattice discrete distributions (see `_components_support` in
# `src/interface.jl`). Used to dispatch to the exact lattice fold.
const _DiscreteDifference = Difference{
    <:Any, <:Any, <:AbstractSolverMethod, Discrete,
}

@doc "

Create the distribution of a difference of two independent variables.

Returns a [`Difference`](@ref) representing ``Z = X - Y``. This is the dual
of [`convolved`](@ref): a convolution forms the sum of two
delays, a difference the signed gap between two events. The support of `Z`
can be negative, so `Z` is an observation or derived quantity rather than a
non-negative delay leaf (see [`Difference`](@ref)).

`X` and `Y` are assumed independent.

# Arguments
- `x`: The minuend distribution (the `X` in `Z = X - Y`), a
  `UnivariateDistribution` or a duck-typed component.
- `y`: The subtrahend distribution (the `Y` in `Z = X - Y`), a
  `UnivariateDistribution` or a duck-typed component.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the default)
  or [`NumericSolver`](@ref). `NumericSolver` forces numeric quadrature
  even for a `Normal`-`Normal` pair, mirroring `convolved`.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Difference`](@ref) distribution of the signed gap `Z = X - Y`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Difference of two delays; mean is the difference of the means (≈ 3)
d = difference(Normal(5.0, 1.0), Normal(2.0, 1.0))
mean(d)

# output

3.0
```

# See also
- [`Difference`](@ref): The distribution type
- [`convolved`](@ref): The dual sum ``X + Y``
- [`evaluation_path`](@ref): Check the route without asserting it.
"
function difference(
        x, y;
        method::AbstractSolverMethod = AnalyticalSolver(), strict::Bool = false
    )
    d = Difference(x, y; method = method)
    _check_route(d, strict)
    return d
end

# The component-family names for a `strict = true` construction error
# (see `_check_strict` in interface.jl).
_family_names(d::Difference) = (nameof(typeof(d.x)), nameof(typeof(d.y)))

# ---------------------------------------------------------------------------
# Interface: params / support / sampling
# ---------------------------------------------------------------------------

params(d::Difference) = (params(d.x), params(d.y))

# The element type of the DIFFERENCE, not a bare `promote_type` of the
# components: for `Bernoulli`-`Bernoulli` (`eltype == Bool` each),
# `promote_type(Bool, Bool) == Bool`, too narrow for a difference that
# reaches -1 and throws `InexactError` from `rand`. `Base.promote_op(-,
# ...)` infers the type `-` actually produces (`Int64` for two `Bool`s).
function Base.eltype(::Type{<:Difference{X, Y}}) where {X, Y}
    return Base.promote_op(-, eltype(X), eltype(Y))
end

# Reflecting Y is what gives the two-sided support: the largest difference
# pairs the largest X with the smallest Y, the smallest the reverse.
minimum(d::Difference) = minimum(d.x) - maximum(d.y)
maximum(d::Difference) = maximum(d.x) - minimum(d.y)

function insupport(d::Difference, z::Real)
    return _on_lattice(d, z) && minimum(d) <= z <= maximum(d)
end

function Base.rand(rng::AbstractRNG, d::Difference)
    return rand(rng, d.x) - rand(rng, d.y)
end

sampler(d::Difference) = d

# ---------------------------------------------------------------------------
# Moments: exact for independent components
# ---------------------------------------------------------------------------
#
# Z = X - Y with X ⟂ Y, so the mean is the difference of the means and the
# variance the sum of the variances (subtraction flips the sign of the mean
# contribution but not of the variance). Both flow through the component
# parameters via the components' own analytic `mean`/`var`, so the path is
# AD-safe; a component without an analytic moment errors from its own call.

@doc "

Mean of the difference: the difference of the component means,
``\\mathbb{E}[X] - \\mathbb{E}[Y]``.

See also: [`var`](@ref), [`std`](@ref)
"
mean(d::Difference) = mean(d.x) - mean(d.y)

@doc "

Variance of the difference: the sum of the component variances,
``\\mathrm{Var}[X] + \\mathrm{Var}[Y]`` (independence makes the variance
additive even though the means subtract).

See also: [`mean`](@ref), [`std`](@ref)
"
var(d::Difference) = var(d.x) + var(d.y)

@doc "

Standard deviation of the difference, ``\\sqrt{\\mathrm{Var}[Z]}``.

See also: [`var`](@ref), [`mean`](@ref)
"
std(d::Difference) = sqrt(var(d))

# ---------------------------------------------------------------------------
# Analytical fast path for Normal - Normal
# ---------------------------------------------------------------------------

# `difference_pair` (solver_dispatch.jl) is the analytic-pair hook: only
# Normal - Normal is enabled, since the difference of two independent
# normals is normal with the means subtracted and the variances summed.

# The analytic difference to use for `d`, or `nothing` when none exists or
# when `d.method` is a `NumericSolver` requesting the numeric path.
function _maybe_analytic(d::Difference)
    d.method isa NumericSolver && return nothing
    return difference_pair(d.x, d.y)
end

# ---------------------------------------------------------------------------
# Numeric cross-correlation (AD-safe Gauss-Legendre dot product)
# ---------------------------------------------------------------------------

# Composite window quantile for a `Difference` component (see
# the `Convolved` method in `src/Convolved.jl`). The minuend
# quantile at `p` minus the subtrahend quantile at the opposing tail
# bounds the difference quantile on either side by a union bound,
# trimming at most `2 * _CONVOLVED_TAIL` of mass. Mirrors the starting
# guess of the Nelder-Mead inversion (`quantile_initial_guess`).
@noinline function _window_quantile(d::Difference, p::Real)
    return _window_quantile(d.x, p) - _window_quantile(d.y, 1 - p)
end

# Default `quantile_initial_guess`: a Normal-approximation guess from
# `d`'s own total mean/variance, `mean(d) + std(d) * quantile(Normal(),
# p)`. This tracks the root well for a heavy-tailed or very
# differently-shaped/scaled pair, unlike a guess built from the
# components' own quantiles at opposing tails, which can land far enough
# off that Nelder-Mead's simplex barely moves from it -- most visibly
# for a discrete `Difference` unbounded on both sides (so it falls
# through the exact lattice quantile's boundary condition, see
# `quantile(::_DiscreteDifference, p)`, to this guess-driven solve for
# every interior `p`). A downstream package overrides this per type.
function quantile_initial_guess(d::Difference, p::Real)
    _validate_quantile_p(p)
    return [_discrete_guess(d, mean(d) + std(d) * quantile(Normal(), p))]
end

_pdf_route(d::Difference, z::Real) = _mixed_pdf(_mixed_slot(d), d, z)
_cdf_route(d::Difference, z::Real) = _mixed_cdf(_mixed_slot(d), d, z)

# ---------------------------------------------------------------------------
# CDF / logcdf / pdf / logpdf
# ---------------------------------------------------------------------------

@doc "

Compute the cumulative distribution function.

Uses the analytic `Normal`-`Normal` difference where it applies, otherwise
AD-safe numeric quadrature of ``\\int F_X(z + y) f_Y(y)\\,\\mathrm{d}y``.

See also: [`logcdf`](@ref)
"
function cdf(d::Difference, z::Real)
    return difference_cdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the log cumulative distribution function.

See also: [`cdf`](@ref)
"
function logcdf(d::Difference, z::Real)
    return difference_logcdf(d, (d.x, d.y), z, d.method)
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
function ccdf(d::Difference, z::Real)
    return difference_ccdf(d, (d.x, d.y), z, d.method)
end

function logccdf(d::Difference, z::Real)
    return difference_logccdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the probability density function.

Uses the exact analytic `Normal`-`Normal` density where it applies,
otherwise the AD-safe numeric cross-correlation
``f_Z(z) = \\int f_X(z + y) f_Y(y)\\,\\mathrm{d}y``.

See also: [`logpdf`](@ref)
"
function pdf(d::Difference, z::Real)
    return difference_pdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the log probability density function.

See also: [`pdf`](@ref), [`logcdf`](@ref)
"
function logpdf(d::Difference, z::Real)
    return difference_logpdf(d, (d.x, d.y), z, d.method)
end

@doc "

Compute the quantile (inverse CDF) of the difference.

Routes through [`difference_quantile`](@ref), so a registered analytic
pair (currently `Normal`-`Normal`) is answered exactly. Any other pair
falls through to the `NumericSolver` arm, which inverts the `cdf` in
core.

See also: [`cdf`](@ref)
"
function quantile(d::Difference, p::Real)
    _validate_quantile_p(p)
    return difference_quantile(d, (d.x, d.y), p, d.method)
end

@doc "

Compute the quantile (inverse CDF) of the difference.

For a `Discrete`-typed difference, returns an exact integer lattice
point, with `p == 0`/`p == 1` always returning the bounds exactly.
Any other case falls through to the method above.

See also: [`cdf`](@ref)
"
function quantile(d::_DiscreteDifference, p::Real)
    boundary = p == 0 || p == 1
    (boundary || isfinite(minimum(d))) && return _lattice_quantile(d, p)
    return invoke(quantile, Tuple{Difference, Real}, d, p)
end
