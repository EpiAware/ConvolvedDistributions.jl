# Public API — ConvolvedDistributions.jl

    ConvolvedDistributions

The distribution of a sum, difference, product or ratio of independent
quantities, such as the total of an incubation period and a reporting delay.

- [`convolved`](@ref): the sum of two or more independent quantities.
- [`difference`](@ref): `X - Y`, such as the gap between two events.
- [`product`](@ref) and [`ratio`](@ref): `X * Y` and `X / Y`.
- [`compound`](@ref): the sum of a random number of values.
- [`mixed`](@ref): a distribution with a random parameter.

Each takes any univariate distribution from Distributions.jl and returns one.
An exact formula is used where one exists, a sum over whole numbers for counts,
and numerical integration otherwise; see [`is_exact`](@ref).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Sum of two independent delays
d = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
cdf(d, 5.0)

# Signed gap between two events
z = difference(Normal(5.0, 1.0), Normal(2.0, 1.0))
mean(z)

# A delay scaled by an independent multiplicative factor
w = product(Gamma(3.0, 1.0), LogNormal(0.0, 0.3))
mean(w)

# A rate: an independent count over an independent exposure time
r = ratio(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
mean(r)

# A random sum: a Poisson number of clusters, each Poisson-sized
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), round(pdf(c, 4); digits = 4)

# output

(6.0, 0.0991)
```

## `AbstractConvolvedDistribution`



Supertype of the distributions of `X op Y` for independent components —
the generalised convolutions. [`Convolved`](@ref) is the classical sum,
[`Difference`](@ref) the reflected form (`Z = X - Y`), [`Product`](@ref)
the Mellin form (`Z = X * Y`), [`Ratio`](@ref) the Mellin-quotient form
(`Z = X / Y`), and [`Compound`](@ref) the random-length sum
(`Z = X_1 + ... + X_N`); further operations (order statistics) fit the
same family.

Parametric on variate form and value support (`Distribution{F, S}`), so
the univariate members stay `UnivariateDistribution`s and existing
dispatch is unchanged. `S` is DERIVED from a member's own components via
`ConvolvedDistributions._components_support`: `Discrete` when every
component is an integer-lattice discrete distribution (discrete with
`eltype <: Integer`), `Continuous` otherwise — never hardcoded. A member
typed `Discrete` MUST provide an exact route for its density and CDF,
because [`is_exact`](@ref) reports exactness from the `S` type parameter
alone; a `Discrete`-typed member with no exact route makes that report a
lie.

Required of a concrete subtype:

- `params(d)`;
- `logpdf(d, x)` finite on its support;
- `Base.show(io, d)`.

Verify a subtype with
`ConvolvedDistributions.TestUtils.test_convolved_interface`, and family
membership with `ConvolvedDistributions.TestUtils.test_abstract_membership`.

# See also
- [`Convolved`](@ref), [`Difference`](@ref), [`Product`](@ref),
  [`Ratio`](@ref), [`Compound`](@ref): the concrete members.
- `ConvolvedDistributions.TestUtils`: the interface verifiers for a new
  subtype.

## `AbstractSolverMethod`


Abstract type for solver methods used in CDF/PDF computation.

Subtypes determine whether analytical solutions are preferred or
numerical integration is forced.

# See also
- [`AnalyticalSolver`](@ref): prefer closed forms, fall back to
  quadrature.
- [`NumericSolver`](@ref): always use quadrature.

## `AnalyticalSolver`


Solver that attempts analytical solutions when available, falling back to
numerical integration.

Stores a numerical integration solver for use when no analytical solution
exists for a given distribution pair. When the numeric path is reached the
stored payload is honoured: the default `GaussLegendre(; n = 64)` keeps the
native quantile-panelled quadrature, which is within about `1e-6` in a CDF or
a density. A log density is off by up to a few `1e-4` far in a tail, where less
than `1e-9` of the mass lies beyond. A custom `GaussLegendre(n)` takes `n`
nodes in each panel instead, for more accuracy, and an Integrals.jl algorithm
(with the extension loaded) routes the integration window through
`IntegralProblem`/`solve`.

# See also
- [`NumericSolver`](@ref): force the quadrature path.
- [`GaussLegendre`](@ref): the default fallback quadrature solver.

## `ChainSize`

The distribution of the total number of cases in chains of transmission, made by
[`chain_size`](@ref).

# Arguments
- `law`: the distribution of the number of cases that each case causes.
- `seeds`: the number of starting cases.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

sizes = ConvolvedDistributions.chain_size(Bernoulli(0.5))
# Each case passes the infection on to one other with probability a half.
round(pdf(sizes, 3); digits = 3)

# output

0.125
```

See also: [`chain_size`](@ref)

## `Compound`



Distribution of a random sum of independent random variables (a compound
distribution).

`Compound` represents ``Z = X_1 + X_2 + \dots + X_N`` where `N` (the
count) is a discrete distribution on the non-negative integers and the
``X_i`` (the summands) are independent, identically distributed with
non-negative support, and independent of `N`; `Z = 0` when `N = 0`. It
is the random-length member of the family: where [`Convolved`](@ref)
sums a fixed number of delays, a compound sums a random number of them,
as when a cluster size, an aggregate claim, or a total of secondary
cases is formed from independently sized pieces.

`N` must be an integer-lattice discrete distribution with
`minimum(count) >= 0`, and the summand must have non-negative support:
the constructor throws an `ArgumentError` naming the offending family
otherwise. A continuous summand
must also belong to a family closed under convolution, one with a
registered [`convolve_power`](@ref) closed form (`Gamma` and
`Exponential` among the built-ins; `Normal` is already excluded by the
non-negativity rule) — see *Density and CDF computation* below.

# Value support

`S` is derived from the summand alone: `Discrete` when the summand is
an integer-lattice discrete distribution (a random sum of lattice
variables stays on the lattice), `Continuous` otherwise. The count is
not a summand and never enters this derivation; it is integer-lattice
discrete by construction.

# Independence

The construction assumes the ``X_i`` are i.i.d. and independent of
`N`. The density, CDF, mean and variance below all rely on this; they
are not correct for a count that depends on the summands.

# Density and CDF computation

Conditioning on `N = n` gives the mixture of `n`-fold convolutions

```math
f_Z(z) = \sum_{n \ge 0} \mathbb{P}(N = n)\, f_X^{*n}(z) ,
\qquad
F_Z(z) = \sum_{n \ge 0} \mathbb{P}(N = n)\, F_X^{*n}(z) ,
```

and every route in this member evaluates that mixture exactly. There is
no quadrature route: a summand that would need one is rejected at
construction.

For a `Discrete`-typed compound the masses ``g_0, \dots, g_z`` come from one
``O(z^2)`` pass over the lattice, which a batch of points shares. For a
`Poisson`, `NegativeBinomial` or `Geometric` count it is the Panjer recursion

```math
g_0 = \mathrm{pgf}_N(f_0) ,
\qquad
g_z = \frac{1}{1 - a f_0} \sum_{j = 1}^{z} \left(a + \frac{b j}{z}\right)
      f_j\, g_{z - j} ,
```

exact for any summand supported in ``\{0, 1, 2, \dots\}``. A `Binomial`
count of `n` trials raises the law of one trial to the power `n` by repeated
squaring, in ``O(z^2 \log n)``. Any other count (a
`DiscreteNonParametric` on integers, a nested `Compound`) sums the
mixture directly over `n`, with the `n`-fold pmfs built by iterated
discrete convolution; that sum is finite and exact when
`minimum(summand) >= 1` (only ``n \le z`` contribute), and is
otherwise truncated at the count's ``1 - 10^{-8}`` quantile, the same
tail clamp the quadrature windows apply and [`is_exact`](@ref) already
tolerates. Every route returns zero mass beyond the lattice point past
which the CDF is one to within that clamp, so an evaluation far out in
the tail stays cheap.

For a `Continuous`-typed compound each `n`-fold convolution is the
registered `convolve_power(summand, n)` closed form, so the density and
CDF are finite mixtures of closed forms, truncated at the count's
``1 - 10^{-8}`` quantile in the same way. This is why [`is_exact`](@ref)
reports `true` for every `Compound`, the `Continuous`-typed ones
included, where the other members' continuous route is Gauss-Legendre
quadrature. [`evaluation_path`](@ref) still reports `:numeric` for both
routes, as it does for the lattice folds, since neither is a single
closed-form object.

Four pairs have closed forms, the Bernoulli-thinning identities: a
`Bernoulli(q)` summand thins `Poisson(λ)` to `Poisson(λ q)`,
`Binomial(n, p)` to `Binomial(n, p q)`, and `NegativeBinomial(r, p)`
or `Geometric(p)` to the same family with success probability
`p / (1 - (1 - p)(1 - q))`. They are registered on
[`compound_pair`](@ref).

The `method` field selects the backend: an [`AnalyticalSolver`](@ref)
(the default) uses the closed form where one exists and the exact
recursion otherwise, while a [`NumericSolver`](@ref) forces the
recursion even for a thinning pair (useful for validation).

# The atom at zero

When ``\mathbb{P}(N = 0) > 0`` and the summand is continuous, `Z` is a
mixed law: a point mass ``\mathbb{P}(N = 0)`` at zero next to a
continuous density on ``(0, \infty)``. The atom is a genuine feature
of the law, so it is admitted rather than rejected. `cdf(d, 0)` equals
`pdf(count, 0)` and the CDF carries the atom from there; `pdf(d, z)`
for `z > 0` is the continuous density; and, by convention, `pdf(d, 0)`
returns the point mass ``\mathbb{P}(N = 0)`` (`logpdf(d, 0)` its log)
rather than a density value. For a `Discrete`-typed compound the atom
is just the ordinary pmf at zero.

# Nesting

A `Discrete`-typed compound nests freely in another combination's
exact lattice fold, and a `Continuous`-typed one whose count puts no
mass at zero nests in another combination's numeric quadrature (its
effective-support window is bounded through the `n`-fold
`convolve_power` forms). A `Continuous`-typed compound carrying the
atom cannot: the quadrature would miss the point mass, so nesting it
throws an `ArgumentError` naming the situation rather than silently
dropping the atom. Used as the outermost distribution, a `Compound` has
no such restriction.

# Duck-typed components

Either component may be duck-typed, implementing the Distributions.jl
univariate interface without subtyping `UnivariateDistribution`. A
duck-typed count must define `Base.eltype` as an `Integer` type or a
method of [`support_kind`](@ref), as it is otherwise taken as continuous
and rejected; a duck-typed discrete summand needs the
same to reach the lattice recursion, and a duck-typed continuous
summand needs a [`convolve_power`](@ref) method.

# See also
- [`compound`](@ref): Constructor function
- [`Convolved`](@ref): The fixed-length sum ``X + Y``
- [`Difference`](@ref): The signed gap ``X - Y``
- [`Product`](@ref): The product ``X Y``
- [`Ratio`](@ref): The quotient ``X / Y``
- [`compound_pair`](@ref): The closed-form registry
- [`pgf`](@ref): The generating-function composition

## `Convolved`


Distribution of a sum of independent random variables (a convolution).

`Convolved` represents ``X = X_1 + X_2 + \dots + X_n`` where the
``X_i`` are independent univariate distributions. It is the keystone
primitive for multi-delay epidemiological models, where an observed
delay is the sum of several independent stages (e.g.
onset-to-death = onset-to-admission ``\oplus`` admission-to-death).

Components may have negative support (for example a `Normal` capturing
pre-symptomatic transmission timing); `minimum` and `maximum` are the
sums of the component supports, taking the value ``\pm\infty`` where a
component is unbounded.

# Value support

The value support is derived from the components, not hardcoded: when
every component is on the integer lattice (discrete
by [`support_kind`](@ref)), `Convolved` is itself `Discrete` and its
density/CDF are computed by an exact fold over the integer lattice
instead of quadrature (see [`is_exact`](@ref)). Otherwise it is
`Continuous`. The lattice fold costs `O(window)` lattice
points per evaluation (and multiplies across nested components), so
evaluating at a very large point is correspondingly expensive; no cap is
imposed.

A duck-typed component is taken as continuous unless its `Base.eltype` is
an `Integer` type or it has a method of [`support_kind`](@ref), so a discrete
one must define one of the two to reach the exact fold.
Without it the leaf is integrated by quadrature over a comb of point
masses and the answer is wrong with no error.

Counts beside other components are summed over: the density or CDF is
that of the sum of the other components, averaged over the values of the
sum of the counts. A duck-typed count beside a continuous component throws
an `ArgumentError`.

# CDF computation

The CDF is computed by integrating one component out against the CDF of
the others:

```math
F_X(x) = \int F_{R}(x - t)\, f_{C}(t)\, \mathrm{d}t
```

where ``C`` is the last component (the integration variable) and ``R``
is the convolution of the remaining components. For more than two
components the remaining convolution is folded recursively.

Where an analytical convolution is available (`Distributions.convolve`
applies, e.g. `Normal`+`Normal`, equal-scale `Gamma`, equal-rate
`Exponential`, `Poisson`+`Poisson`, equal-`p` `Binomial`/
`NegativeBinomial`) the two-component result is taken directly from the
convolved distribution unless a [`NumericSolver`](@ref) method is set. All
other `Continuous`-typed cases use AD-safe fixed-node Gauss-Legendre
quadrature: the integral is mapped from the fixed reference domain
``(-1, 1)`` onto the real bounds inside the integrand and reduced as a
bare weighted dot product (`gl_integrate`), which lets every AD backend
specialise on the integrand's own type so component `Dual`s and tangents
propagate. A `Discrete`-typed `Convolved` never reaches quadrature at
all — see "Value support" above.

The `method` field selects the CDF/PDF backend: an [`AnalyticalSolver`](@ref)
(the default) uses the analytic convolution when one exists and falls back to
the numeric path otherwise, while a [`NumericSolver`](@ref) forces that
numeric path even when an analytic convolution exists; the latter is useful
for validation and debugging. For a `Continuous`-typed `Convolved` the
numeric path is quadrature; for a `Discrete`-typed one it is the exact
integer-lattice fold, never quadrature — `NumericSolver` means "skip the
closed form", not "run Gauss-Legendre".

A closed form that needs two parameters to be equal has the right value and
gradient when they are separate and happen to agree, but not the right second
derivatives. A Laplace approximation meets this if the best fit has the two
exactly equal. Pass `method = NumericSolver()` and differentiate with
ForwardDiff there, or move one parameter by a small amount such as `1e-5`.

[`evaluation_path`](@ref)'s per-quantity answer is resolved when it is asked
for, from the component and method types, and cached per type
combination. Construction does no method-table lookup.

# See also
- [`convolved`](@ref): Constructor function

## `Difference`



Distribution of a difference of two independent random variables.

`Difference` represents ``Z = X - Y`` where `X` and `Y` are independent
univariate distributions. It is the dual of [`Convolved`](@ref) (the sum
``X + Y``): a convolution of `X` with the reflection of `Y`. Where a
convolution gathers two delays into one longer gap, a difference is the
signed gap between two events, so it arises as a derived observation
(for example the offset between two independently timed measurements)
rather than as a delay leaf.

Because the subtraction reflects `Y`, the support of `Z` is in general
two-sided and can be negative: it runs from ``\min(X) - \max(Y)`` to
``\max(X) - \min(Y)``, taking the value ``\pm\infty`` where a component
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
must define `Base.eltype` as an `Integer` type or a method of
[`support_kind`](@ref) to reach the exact lattice fold. Such a leaf
next to a continuous component throws an `ArgumentError`, as quadrature
cannot see its point masses.

# Value support

Derived from the components, not hardcoded: a `Difference` of two
integer-lattice discrete distributions is itself `Discrete`, with a
two-sided integer support, and its density/CDF are computed by an exact
fold over the integer lattice instead of quadrature (see
[`is_exact`](@ref)). Otherwise it is `Continuous`.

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
f_Z(z) = \int f_X(z + y)\, f_Y(y)\, \mathrm{d}y
```

and the CDF integrates `X`'s CDF against `Y`'s density:

```math
F_Z(z) = \int F_X(z + y)\, f_Y(y)\, \mathrm{d}y .
```

For a `Normal`-`Normal` pair the closed form
``\mathrm{Normal}(\mu_X - \mu_Y, \sqrt{\sigma_X^2 + \sigma_Y^2})`` is
used directly unless a [`NumericSolver`](@ref) method is set. All other
`Continuous`-typed cases use AD-safe fixed-node Gauss-Legendre quadrature
(`gl_integrate`), the same construction [`Convolved`](@ref) uses: the
integral is mapped from the fixed reference domain ``(-1, 1)`` onto the
integration bounds inside the integrand and reduced as a bare weighted
dot product, so every AD backend specialises on the integrand's own type
and component `Dual`s and tangents propagate. A `Discrete`-typed
`Difference` never reaches quadrature at all — see "Value support"
above.

The `method` field selects the backend: an [`AnalyticalSolver`](@ref) (the
default) uses the analytic difference where one exists and falls back to
the numeric path otherwise, while a [`NumericSolver`](@ref) forces that
numeric path even for a `Normal`-`Normal` pair (useful for validation).
For a `Continuous`-typed `Difference` the numeric path is quadrature;
for a `Discrete`-typed one it is the exact integer-lattice fold, never
quadrature — `NumericSolver` means "skip the closed form", not "run
Gauss-Legendre".

# See also
- [`difference`](@ref): Constructor function
- [`Convolved`](@ref): The dual sum ``X + Y``

## `ExponentiallyTilted`

A law on `[a, b]` whose density grows at the rate `r`, or falls for a negative
one.

Infections in a window of an epidemic that grows at the rate `r` are spread like
this, as there are more of them towards its end.
With `r = 0` it is a `Uniform`.

For ``x \in [a, b]`` and ``r \ne 0`` the density is

```math
f(x) = \frac{r \exp(r (x - a))}{\exp(r (b - a)) - 1}.
```

[`convolved`](@ref) has a closed form or a series for its sum with an
`Exponential`, `Uniform`, `Normal`, `Gamma`, `Erlang`, `Chisq` or `LogNormal`,
which it uses where they lose no digits.

# Arguments
- `a`, `b`: the ends of the window.
- `r`: the growth rate of the density.

# Keyword Arguments
- `check_args`: whether to check that the arguments are finite and `a < b`
  (default `true`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

infection = ExponentiallyTilted(0.0, 7.0, 0.2)
onset = convolved(infection, Gamma(4.0, 1.5))
round.((mean(infection), mean(onset), cdf(onset, 10.0)); digits = 4)

# output

(4.2912, 10.2912, 0.4959)
```

## `FourierSolver`


Solver that evaluates continuous additive trees (`Convolved` and `Difference`)
via a 1D characteristic-function Fourier cosine (COS) expansion.

Uses `n` cosine modes on a fixed primal support window, computing real and
imaginary characteristic-function components purely in real arithmetic so
automatic differentiation preserves parameter derivatives across backends.
[`AnalyticalSolver`](@ref) selects it for a continuous sum or difference tree of
three or more leaves with no closed form, where the densities are smooth and
the value is not far in a tail.

# See also
- [`AnalyticalSolver`](@ref): the default, preferring closed forms then
  multi-term Fourier inversion.
- [`NumericSolver`](@ref): always uses real-space quadrature.

## `GaussLegendre`



Fixed-node Gauss-Legendre quadrature solver (the package default).

Integrates with a Gauss-Legendre rule of `n` nodes, evaluated as a bare
weighted dot product (see [`gl_integrate`](@ref)). The constant control
flow and the accumulator type being seeded from the integrand make this
the AD-safe default: every supported AD backend can differentiate through
it, unlike adaptive schemes whose node count depends on integrand values.

The node count is part of the type, `GaussLegendre{n, D}`, and the reference
nodes and weights are a compile-time constant of it, not stored in the solver.
`D` marks the default payload an argument-free solver holds (see
[`is_default_payload`](@ref)).
A solver held inside a law that an AD backend differentiates is therefore
empty, and the differentiated hot path is a pure weighted sum with no shared
mutable state.

`n = 64` is the default and needs no heavy dependency; the
[`AnalyticalSolver`](@ref) docstring gives its accuracy. Load Integrals.jl and
pass an Integrals.jl algorithm
(e.g. `QuadGKJL()`) when adaptive accuracy matters more than
differentiability. AD support for an Integrals.jl-backed solver is
backend-dependent: ForwardDiff, ReverseDiff, and Mooncake's forward mode
differentiate through it correctly, but Mooncake's reverse mode and
Enzyme (both modes) cannot build a derivative rule through the adaptive
control flow and raise a clear error rather than returning a wrong
gradient.

# Examples
```jldoctest
using ConvolvedDistributions

# A 64-node rule; integrate x^2 over [0, 1] (exact value 1/3)
solver = ConvolvedDistributions.GaussLegendre(; n = 64)
approx = ConvolvedDistributions.integrate(solver, x -> x^2, 0.0, 1.0)

# output

0.3333333333333333
```

# See also
- [`gl_integrate`](@ref): The underlying quadrature reduction.
- [`integrate`](@ref): The pluggable entry point dispatching on a solver.

## `Mixed`

    Mixed{F, D, S}

A law ``X`` with ``X \mid p \sim \mathrm{family}(p)`` and the parameter ``p``
drawn once from the continuous law `law`: the marginal law of `X`.
`family` is any callable from a parameter to a distribution, so
`Poisson` gives the mixed Poisson laws (Poisson-lognormal, Poisson-Weibull,
the negative binomial for a Gamma rate), `p -> Binomial(n, p)` gives the
beta-binomial for a Beta `p`, and `p -> compound(summand, Bernoulli(p))`
gives a random-sum law whose count is thinned by a random probability.
`F` is the type of `family`, `D` the type of `law` and `S` the value support of
the laws `family` returns.

The mass or density, the distribution function and the probability generating
function average the fixed-parameter quantity over the quantile panels of
`law`, and the mean and variance follow from the laws of total expectation and
total variance:
``E[X] = E_p[E[X \mid p]]`` and
``\mathrm{Var}[X] = E_p[\mathrm{Var}[X \mid p]] + \mathrm{Var}_p[E[X \mid p]]``.
A mixed Poisson law has them in closed form from the moments of `law`, and its
probability generating function is the mgf of `law` at ``s - 1``.
A draw takes `p` from `law`, then a draw from `family(p)`.

The support of `family(p)` must be the same for every `p`, so a family such as
`p -> Uniform(0, p)` is refused with an error.
Build one with [`mixed`](@ref).

# Fields
- `family`: A callable from a parameter to a distribution.
- `law`: The continuous law of the parameter.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, Gamma(2.0, 1.0))
# A Gamma mixture of Poissons is a negative binomial.
isapprox(pdf(d, 3), pdf(NegativeBinomial(2.0, 0.5), 3); atol = 1.0e-12)

# output

true
```

See also: [`mixed`](@ref)

## `NumericSolver`


Solver that always uses numerical integration.

Forces numerical computation even when analytical solutions are available,
useful for testing and validation.

The `solver` field contains the numerical integration solver to use, and it
is honoured by the numeric path: the default payload
`GaussLegendre(; n = 64)` keeps the native quantile-panelled quadrature, a
custom `GaussLegendre(n)` raises the nodal accuracy, and an Integrals.jl
algorithm (with the extension loaded) routes the integration window
through `IntegralProblem`/`solve`.

# See also
- [`AnalyticalSolver`](@ref): the default, preferring closed forms.
- [`GaussLegendre`](@ref): the default quadrature solver.

## `Product`



Distribution of a product of two independent random variables.

`Product` represents ``Z = X Y`` where `X` and `Y` are independent
univariate distributions with non-negative support. It is the
multiplicative member of the family: where [`Convolved`](@ref) gathers
two delays into one longer gap and [`Difference`](@ref) takes the signed
gap between two events, a product scales one variable by another, as
when a delay is stretched by an independent multiplicative factor.

Both components must satisfy `minimum(d) >= 0`; the constructor throws
an `ArgumentError` otherwise.
The support of `Z` runs from ``\min(X)\min(Y)`` to
``\max(X)\max(Y)``, taking the value ``\infty`` where a component is
unbounded.

# Duck-typed components

A component may instead be duck-typed, implementing the
Distributions.jl univariate interface without subtyping
`UnivariateDistribution`. Construction does not check which methods a
component has: what it needs depends on where it sits and which
quantity is asked for, and a missing method fails on the call itself,
naming what to define. Verify a leaf up front with
`TestUtils.test_component_interface`. A duck-typed component has no
registered [`product_pair`](@ref) closed form, so it routes through
numeric quadrature rather than an analytic fast path; a discrete duck-
typed component must define `Base.eltype` as an `Integer` type or a
method of [`support_kind`](@ref) to reach the exact divisor fold. Such a
component next to a continuous one throws an `ArgumentError`, as
quadrature cannot see its point masses.

# Value support

Derived from the components, not hardcoded: a `Product` of two
integer-lattice discrete distributions is itself `Discrete`, with its
density computed by exact divisor enumeration and its CDF by an exact
conditioning sum, both replacing quadrature (see [`is_exact`](@ref)).
Otherwise it is `Continuous`.

A `Product` with exactly one integer-lattice discrete side (`x` or `y`,
not both) also evaluates exactly, folding the other side's density/CDF
over the discrete component's own positive lattice window. A
discrete factor with mass at 0 puts an atom at 0 in `Z` mixed with a
continuous density elsewhere -- a measure no `pdf` can represent -- so
`product(...)` rejects that combination with an `ArgumentError` at
construction rather than silently dropping the atom.

# Independence

The construction assumes `X` and `Y` are independent. The density, CDF,
mean and variance below all rely on this; they are not correct for
dependent components.

# Density and CDF computation

This section describes the `Continuous`-typed path (see
"Value support" above for the `Discrete` case: an exact divisor
enumeration for the density, and an exact conditioning sum, `O(z)` mass
evaluations, for the CDF).

The density is the Mellin convolution of the two component densities:

```math
f_Z(z) = \int f_X(z / y)\, f_Y(y)\, \frac{\mathrm{d}y}{y}
```

and the CDF integrates `X`'s CDF against `Y`'s density:

```math
F_Z(z) = \int F_X(z / y)\, f_Y(y)\, \mathrm{d}y ,
```

evaluated over ``\log y``.

For a `LogNormal`-`LogNormal` pair the closed form
``\mathrm{LogNormal}(\mu_X + \mu_Y, \sqrt{\sigma_X^2 + \sigma_Y^2})``
is used directly unless a [`NumericSolver`](@ref) method is set. All
other `Continuous`-typed cases use AD-safe fixed-node Gauss-Legendre
quadrature (`gl_integrate`), the same construction [`Convolved`](@ref)
and [`Difference`](@ref) use: the integral is mapped from the fixed
reference domain ``(-1, 1)`` onto the integration bounds inside the
integrand and reduced as a bare weighted dot product, so every AD
backend specialises on the integrand's own type and component `Dual`s
and tangents propagate. A `Discrete`-typed `Product` never reaches
quadrature at all — see "Value support" above.

The `method` field selects the backend: an [`AnalyticalSolver`](@ref)
(the default) uses the analytic product where one exists and falls back
to the numeric path otherwise, while a [`NumericSolver`](@ref) forces
that numeric path even for a `LogNormal`-`LogNormal` pair (useful for
validation). For a `Continuous`-typed `Product` the numeric path is
quadrature; for a `Discrete`-typed one it is the exact divisor/
conditioning-sum fold, never quadrature — `NumericSolver` means "skip
the closed form", not "run Gauss-Legendre".

# See also
- [`product`](@ref): Constructor function
- [`Convolved`](@ref): The sum ``X + Y``
- [`Difference`](@ref): The signed gap ``X - Y``

## `Ratio`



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
interval straddling zero gives all of ``\mathbb{R}``).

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
f_Z(z) = \int |y|\, f_X(z y)\, f_Y(y)\, \mathrm{d}y ,
\qquad
F_Z(z) = \int_{y > 0} F_X(z y)\, f_Y(y)\, \mathrm{d}y +
         \int_{y < 0} \bar{F}_X(z y)\, f_Y(y)\, \mathrm{d}y .
```

The integral splits at zero, where `|y|` has a kink and the map
`y \mapsto z y` changes direction.

Three pairs have closed forms: `Normal(0, \sigma_X)` /
`Normal(0, \sigma_Y)` gives `Cauchy(0, \sigma_X / \sigma_Y)` (zero
means only — the general case has no elementary form); `Gamma` /
`Gamma` gives a scaled `BetaPrime`; `Chisq` / `Chisq` gives a scaled
`FDist`. All other cases use the same AD-safe fixed-node Gauss-Legendre
quadrature (`gl_integrate`) the rest of the package uses.

At means of exactly zero the gradient of a `Normal`/`Normal` pair is right
on every backend, and so are second derivatives with ForwardDiff. Enzyme and
Mooncake give zero for a second derivative in the means there. With Enzyme,
`method = NumericSolver()` gives the right one.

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

## `cdf_bracket_quantile`

    cdf_bracket_quantile(dist, p; tail = :lower, start = nothing)

The smallest `x` with `cdf(dist, x) >= p`, found by bracketing and bisecting.

Use it for a law that has a `cdf` but no `quantile`.
`minimum` and `maximum` bound the search where `dist` has them.
That holds where the `cdf` jumps, where it is flat and far into a tail, and a
law on the whole numbers, by [`support_kind`](@ref), gives an integer.
Where the `cdf` never reaches `p`, as for a law that may not occur, it is
`maximum(dist)`.

The `cdf` is evaluated on values stripped with `primal`, so the result is a
plain `Float64` that carries no gradient.

# Arguments
- `dist`: a distribution, or any object with `cdf(dist, x)`.
- `p`: target probability in `[0, 1]`, or its log in `[-Inf, 0]` with
  `tail = :logcdf`, or the log of the survival there with `tail = :logccdf`.

# Keyword arguments
- `tail`: `:lower` (the default) searches the `cdf` for `p`. `:upper` searches
  the `logccdf` for `log1p(-p)`, which is accurate where `1 - cdf` would round
  to zero; `dist` then needs a `logccdf` method. `:logcdf` and `:logccdf` take
  `p` as a log, for a probability or a survival too small for `p` to hold.
- `start`: a point to search from. A good one saves evaluations and does not
  change the answer.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

q = ConvolvedDistributions.cdf_bracket_quantile(Gamma(2.0, 1.5), 0.5)
q ≈ quantile(Gamma(2.0, 1.5), 0.5)

# output

true
```

```jldoctest
using ConvolvedDistributions, Distributions

# A quantile far in the upper tail, where `cdf` is within rounding of one.
p = 1 - 1.0e-12
q = ConvolvedDistributions.cdf_bracket_quantile(
    Exponential(1.0), p; tail = :upper
)
isapprox(q, -log1p(-p); rtol = 1.0e-10)

# output

true
```

```jldoctest
using ConvolvedDistributions, Distributions

# The same quantile from its log survival target, far beyond `1 - p` rounding.
q = ConvolvedDistributions.cdf_bracket_quantile(
    Exponential(1.0), -100.0; tail = :logccdf
)
isapprox(q, 100.0; rtol = 1.0e-10)

# output

true
```

## `chain_size`

    chain_size(law; seeds = 1)

The distribution of the total number of cases in the chains of transmission from
`seeds` starting cases, which it counts, where the number of cases that each
case causes is a draw from the count `law`.

With ``X_i`` independent draws of `law` and ``s`` the number of starting cases,

```math
P(N = n) = \frac{s}{n} P(X_1 + \dots + X_n = n - s), \qquad n \ge s.
```

Where each case causes more than one other on average, some chains never end.
The probabilities then add up to the probability that every chain ends, which is
[`occurrence_probability`](@ref), and not to one.
A chain that never ends counts as larger than any size, so it is in the `ccdf`,
and `rand` gives `missing` for it.
The `mean` and `var` are infinite where the mean of `law` is 1 or more.
Where it is close to 1, a `quantile` close to one, or a `cdf` or `ccdf` at a
very large size, can need too many sizes to add up, and is refused with an
error.

[`extinction_probability`](@ref) is the probability of ending by a given
generation.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `var`, a
  [`pgf`](@ref), a `pdf`, a `minimum`, a `maximum` and a
  [`support_kind`](@ref) of `Discrete`. One with a
  [`convolve_power`](@ref) is fast for large sizes.

# Keyword arguments
- `seeds`: the number of starting cases, 1 or more.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

sizes = ConvolvedDistributions.chain_size(Poisson(0.5); seeds = 2)
mean(sizes), round(pdf(sizes, 3); digits = 3)

# output

(4.0, 0.223)
```

## `compound`



Create the distribution of a random sum of independent variables.

Returns a [`Compound`](@ref) representing ``Z = X_1 + \dots + X_N``,
the random-length member of the family: where [`convolved`](@ref) sums
a fixed number of delays, a compound sums a random number `N` of i.i.d.
copies of one summand, with `Z = 0` when `N = 0`. The count must be an
integer-lattice discrete distribution on the non-negative integers and
the summand must have non-negative support (`ArgumentError`, naming the
family, otherwise); a continuous summand must additionally have a
registered [`convolve_power`](@ref) closed form.

The summands are assumed i.i.d. and independent of `N`.

# Arguments
- `count`: The count distribution (the `N` in `Z = X_1 + ... + X_N`),
  an integer-lattice discrete distribution with `minimum(count) >= 0`.
- `summand`: The summand distribution (the law of each `X_i`), with
  non-negative support.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the
  default) or [`NumericSolver`](@ref). `NumericSolver` forces the exact
  recursion even for a registered thinning pair, mirroring `convolved`.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object without an exact route. Every
  `Compound` has one (see the [`Compound`](@ref) docstring), so this is
  accepted for symmetry with the other constructors. See
  [`evaluation_path`](@ref) to check the route after construction.

# Returns
- A [`Compound`](@ref) distribution of the random sum
  `Z = X_1 + ... + X_N`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Total secondary cases: a Poisson number of clusters, each Poisson-sized.
d = compound(Poisson(3.0), Poisson(2.0))
mean(d), round.(pdf(d, [4, 0]); digits = 4)

# output

(6.0, [0.0991, 0.0747])
```

# See also
- [`Compound`](@ref): The distribution type
- [`convolved`](@ref): The fixed-length sum ``X + Y``
- [`difference`](@ref): The signed gap ``X - Y``
- [`product`](@ref): The product ``X Y``
- [`ratio`](@ref): The quotient ``X / Y``
- [`evaluation_path`](@ref): Check the route without asserting it.

## `compound_ccdf`

    compound_ccdf(d, parts, x, method)

The complementary CDF of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_cdf`

    compound_cdf(d, parts, x, method)

The CDF of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_logccdf`

    compound_logccdf(d, parts, x, method)

The log complementary CDF of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_logcdf`

    compound_logcdf(d, parts, x, method)

The log CDF of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_logpdf`

    compound_logpdf(d, parts, x, method)

The log density of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_pair`



    compound_pair(count, summand)

The analytic distribution of the random sum `X_1 + ... + X_N` with
`N ~ count` and i.i.d. `X_i ~ summand`, or `nothing` when no closed
form is registered for the pair. This is the extension point a
downstream package adds a method to, to teach `compound` a closed form
for its own count or summand type: dispatch (not `try`/`catch`) keeps
the path differentiable under every AD backend, and returning
`nothing` (rather than throwing) is what tells the caller to fall back
to the exact recursion instead.

The built-in pairs are the Bernoulli-thinning identities, verified
through the generating-function composition
``\mathrm{pgf}_Z(s) = \mathrm{pgf}_N(\mathrm{pgf}_X(s))``: a
`Bernoulli(q)` summand thins `Poisson(λ)` to `Poisson(λ q)`,
`Binomial(n, p)` to `Binomial(n, p q)`, and `NegativeBinomial(r, p)`
or `Geometric(p)` to the same family with success probability
`p / (1 - (1 - p)(1 - q))`.

# Arguments
- `count`: The distribution of the number of terms `N`.
- `summand`: The distribution of each term `X_i`.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyCount <: DiscreteUnivariateDistribution end
function ConvolvedDistributions.compound_pair(::MyCount, ::Bernoulli)
    return Poisson(1.0)
end
```

See also: [`convolve_pair`](@ref), [`pgf`](@ref)

## `compound_pdf`

    compound_pdf(d, parts, x, method)

The density of the sum of `parts[1]` independent draws of `parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `compound_quantile`

    compound_quantile(d, parts, x, method)

The quantile of the sum of `parts[1]` independent draws of `parts[2]` at probability `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Compound`](@ref)

## `convolve_pair`



    convolve_pair(a, b)

The analytic sum distribution for `a + b`, or `nothing` when no closed
form is registered for the pair. This is the extension point a
downstream package adds a method to, to teach `convolved` a closed
form for its own distribution type: dispatch (not `try`/`catch`) keeps
the path differentiable under every AD backend, and returning
`nothing` (rather than throwing) is what tells the caller to fall back
to pairwise collapse or numeric quadrature instead.

For the built-in families, `Gamma` and `Exponential` additionally need
matching scales, and `Binomial` and `NegativeBinomial` matching success
probabilities.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyPairDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.convolve_pair(::MyPairDelay, ::MyPairDelay)
    return Exponential(2.0)
end
```

See also: [`convolve_power`](@ref)

## `convolve_power`



    convolve_power(d, k)

The analytic distribution of the sum of `k` iid copies of `d`, or
`nothing` when no closed form is registered for the family. This is
the extension point `convolved(d, k)` calls first, before falling back
to `k - 1` applications of [`convolve_pair`](@ref) or numeric
quadrature; a downstream package adds a method here to give its own
distribution type an `O(1)` repeat instead of the built `k`-component
fold.

For the built-in families this is registered directly rather than
routed through repeated `convolve_pair` collapse, since a family
closed under addition has a direct `k`-fold formula (e.g.
`Gamma(shape, scale)` becomes `Gamma(k * shape, scale)`). `Exponential`
is the one family whose repeat is not itself an `Exponential`: `k` iid
`Exponential(θ)` sum to `Gamma(k, θ)`.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyPowerDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.convolve_power(::MyPowerDelay, k::Integer)
    return Exponential(2.0 * k)
end
```

See also: [`convolve_pair`](@ref)

## `convolved`



Create the distribution of a sum of independent delays (a convolution).

Accepts either two or more positional component distributions, or a
single vector/tuple of components. Returns a [`Convolved`](@ref)
distribution.

# Arguments
- `components`: Two or more `UnivariateDistribution`s, or a vector/tuple
  of them. A component may instead be duck-typed, implementing the
  Distributions.jl univariate interface without subtyping
  `UnivariateDistribution`. Construction does not check which methods a
  component has: what it needs depends on where it sits and which
  quantity is asked for, and a missing method fails on the call itself,
  naming what to define. Verify a leaf up front with
  `TestUtils.test_component_interface`.

  A duck-typed component may sit in any position, including the
  quadrature's integration slot, and supports the CDF quantities as
  well as the densities. It never has a registered
  [`convolve_pair`](@ref) closed form, so it always routes through
  numeric quadrature rather than an analytic fast path. A discrete
  duck-typed component must define `Base.eltype` as an `Integer` type
  or a method of [`support_kind`](@ref) to reach the exact lattice route.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the default)
  or [`NumericSolver`](@ref). `NumericSolver` forces numeric quadrature
  even when an analytic convolution is available.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Convolved`](@ref) distribution of the sum of the components.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Sum of two delays
d = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
cdf_at_5 = cdf(d, 5.0)

# Sum of three delays from a vector
d3 = convolved([Gamma(2.0, 1.0), Gamma(1.0, 1.0), Normal(0.0, 1.0)])
mean_sample = rand(d3)

# Force numeric quadrature even for an analytic pair
dn = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
round(cdf(dn, 2.0); digits = 10)

# output

0.672639577
```

# See also
- [`Convolved`](@ref): The distribution type
- [`evaluation_path`](@ref): Check the route without asserting it.


    convolved(d::UnivariateDistribution, k::Integer)
    convolved(d::UnivariateDistribution, k::Val)

Create the distribution of the sum of `k` independent copies of `d`.

Returns `d` itself for `k == 1`. For a family closed under addition
(`Normal`, `Gamma`, `Poisson`, `Binomial`, `NegativeBinomial`, and
`Exponential`, which sums to a `Gamma`) the closed form is returned
directly, in `O(1)` time regardless of `k` -- no `k`-length tuple is
built. Otherwise a [`Convolved`](@ref) of `k` copies of `d` is built and
returned, equivalent to `convolved(d, d, ..., d)` (`k` times).

# Inference

The `Convolved` component-tuple type carries the component count, so
the returned type depends on the VALUE of `k`, not just its type: with
a runtime `k::Integer`, `convolved(d, k)` is not type-inferable for a
family with no closed form (it is for a closed-form family, since the
result type there depends only on `d`'s type). Pass a literal `k` or
`convolved(d, Val(k))` for an inferable result on any family.

# Arguments
- `d`: The component distribution repeated `k` times.
- `k`: The repeat count, a positive `Integer` or `Val`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Closed form: exact, O(1).
convolved(Gamma(2.0, 1.5), 5)  # == Gamma(10.0, 1.5)

# No closed form: builds the 4-component `Convolved`.
convolved(LogNormal(0.0, 0.5), 4)

# Inference-stable path for a runtime k on any family.
convolved(LogNormal(0.0, 0.5), Val(4))

# output

Convolved distribution
Parameters:
  components = (LogNormal(0.0, 0.5), LogNormal(0.0, 0.5), LogNormal(0.0, 0.5), LogNormal(0.0, 0.5))
  method     = AnalyticalSolver()
```

# See also
- [`Convolved`](@ref): The distribution type
- [`convolved`](@ref): The explicit n-ary constructor

## `convolved_ccdf`

    convolved_ccdf(d, parts, x, method)

The complementary CDF of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Convolved`](@ref)

## `convolved_cdf`

    convolved_cdf(d, parts, x, method)

The CDF of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.
Set [`has_point_method`](@ref) as well for a vector of points to use that
method at each point.

See also: [`Convolved`](@ref)

## `convolved_logccdf`

    convolved_logccdf(d, parts, x, method)

The log complementary CDF of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Convolved`](@ref)

## `convolved_logcdf`

    convolved_logcdf(d, parts, x, method)

The log CDF of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Convolved`](@ref)

## `convolved_logpdf`

    convolved_logpdf(d, parts, x, method)

The log density of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.
Set [`has_point_method`](@ref) as well for a vector of points to use that
method at each point.

See also: [`Convolved`](@ref)

## `convolved_pdf`

    convolved_pdf(d, parts, x, method)

The density of the sum of `parts` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.
Set [`has_point_method`](@ref) as well for a vector of points to use that
method at each point.

See also: [`Convolved`](@ref)

## `convolved_quantile`

    convolved_quantile(d, parts, x, method)

The quantile of the sum of `parts` at probability `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Convolved`](@ref)

## `density_breaks`

    density_breaks(d)

The points inside the support of `d` where its density jumps or has a corner.

A sum, difference, product or ratio ends a panel of its quadrature at each of
them, as a panel that crosses a jump loses accuracy.
A package whose distribution has such points, such as a delay with a hazard that
changes at given times, adds a method that returns them as a tuple or a vector.
The fallback returns none.
The ends of the support are known already and need not be listed.

A law that holds a mixture says so with
[`ConvolvedDistributions.mixture_parts`](@ref) instead.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.density_breaks(Gamma(2.0, 1.5))

# output

()
```

## `density_scale`

    density_scale(law)

The width over which the density of `law` changes, or `0.0` when it is not
known.

A package that scores many dates with one set of points uses it to tell whether
those points are close enough together.
It is known for a `Gamma`, `Exponential`, `Weibull`, `LogNormal`, `Normal` and
`Uniform`, for one of these that is truncated, shifted or scaled, and for a
mixture of any of them.

Add a method for a law of your own whose density is smooth between its ends and
its [`density_breaks`](@ref), and is not infinite except at zero.
Its standard deviation will do for a law with one peak and no sharp start.

# Arguments
- `law`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.density_scale(Normal(5.0, 2.0)),
ConvolvedDistributions.density_scale(Beta(2.0, 3.0))

# output

(2.0, 0.0)
```

## `difference`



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

## `difference_ccdf`

    difference_ccdf(d, parts, x, method)

The complementary CDF of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_cdf`

    difference_cdf(d, parts, x, method)

The CDF of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_logccdf`

    difference_logccdf(d, parts, x, method)

The log complementary CDF of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_logcdf`

    difference_logcdf(d, parts, x, method)

The log CDF of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_logpdf`

    difference_logpdf(d, parts, x, method)

The log density of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_pair`



    difference_pair(x, y)

The analytic distribution for `x - y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `difference` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyDiffDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.difference_pair(::MyDiffDelay, ::MyDiffDelay)
    return Normal(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)

## `difference_pdf`

    difference_pdf(d, parts, x, method)

The density of `parts[1] - parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `difference_quantile`

    difference_quantile(d, parts, x, method)

The quantile of `parts[1] - parts[2]` at probability `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Difference`](@ref)

## `evaluation_path`



Report which route `d` will take for `quantities`, without evaluating
any of them: `:analytic` when every quantity in `quantities` has an
exact closed form, `:numeric` otherwise. `quantities` is a single
Distributions.jl generic (e.g. `cdf`) or a tuple of them, defaulting to
`(pdf, cdf)` — density and CDF both exact, the route `strict = true`
demands.

`:numeric` covers two different underlying routes: Gauss-Legendre
quadrature for a continuous combination, and the exact discrete fold
(`src/lattice.jl`, or the `Product` divisor fold) for an all-discrete
integer-lattice combination. `evaluation_path` does not distinguish
them — widening its two-valued contract would break downstream code
that branches on it — so use [`is_exact`](@ref) when the
distinction matters (whether evaluating `d` carries any quadrature
error at all).

Recurses through nesting: a combination with any non-analytic component
(including a nested
[`Convolved`](@ref)/[`Difference`](@ref)/[`Product`](@ref)/[`Ratio`](@ref)/
[`Compound`](@ref) using [`NumericSolver`](@ref), or one with no
matching closed form) reports `:numeric`, since evaluating it falls back
to quadrature (or an exact recursion) somewhere in the recursion.

# Arguments
- `d`: The combination to report the route for.
- `quantities`: A quantity (e.g. `cdf`) or tuple of them; default
  `(pdf, cdf)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Normal + Normal has an analytic convolution
d = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
ConvolvedDistributions.evaluation_path(d)

# Gamma + Uniform has an exact cdf and pdf but no analytic convolution
dg = convolved(Gamma(2.0, 1.0), Uniform(0.0, 2.0))
ConvolvedDistributions.evaluation_path(dg, cdf)

# Gamma + LogNormal has no closed form for either quantity
dn = convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5))
ConvolvedDistributions.evaluation_path(dn)

# output

:numeric
```

# See also
- [`has_closed_form`](@ref): the boolean convenience form.
- [`is_exact`](@ref): whether evaluation carries any quadrature error.

## `extinction_probability`

    extinction_probability(law; generations)

The probability that a branching process has died out by generation
`generations`, starting from one unit, where the number of offspring of each
unit is a draw from the count `law`.

With ``G`` the probability generating function of `law`,

```math
q_g = G(q_{g - 1}), \qquad q_0 = 0.
```

As `generations` grows this tends to the probability that the process ever
dies out, which is 1 where the mean of `law` is below 1.

# Arguments
- `law`: a distribution of non-negative counts with a [`pgf`](@ref), a
  `minimum` and a [`support_kind`](@ref) of `Discrete`.

# Keyword arguments
- `generations`: the number of generations, 0 or more.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.5, 0.2)
q = ConvolvedDistributions.extinction_probability(law; generations = 50)
round(q; digits = 3)

# output

0.64
```

## `get_dist`

    get_dist(d)

The distribution that `d` immediately wraps.

The fallback returns `d` itself (`===`) when nothing is wrapped, so an
unwrapped distribution is its own wrapped distribution.
Methods for the `Distributions` wrappers live here: a `Truncated` returns its
`untruncated` distribution, a `Censored` its `uncensored` distribution, and a
`Product` or vector-valued `product_distribution` of univariate distributions the
vector of its component distributions.
Wrapper packages add a method for their own types only.
The combination types of this package unwrap to their components, so
`get_dist_recursive` of a `Convolved` is the vector of its innermost components.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = truncated(Gamma(2.0, 1.5); upper = 4.0)
ConvolvedDistributions.get_dist(d) == Gamma(2.0, 1.5)

# output

true
```

## `get_dist_recursive`

    get_dist_recursive(d)

The innermost base distribution beneath every wrapper of `d`.

This is the fixed point of [`get_dist`](@ref): it unwraps one layer at a time
until `get_dist` returns its argument.
When a layer unwraps to a vector of distributions, as a `Product` does, the
recursion is applied to each element and a vector is returned.
Wrapper packages only add a [`get_dist`](@ref) method for their own types.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = truncated(truncated(Gamma(2.0, 1.5); upper = 8.0); upper = 4.0)
ConvolvedDistributions.get_dist_recursive(d) == Gamma(2.0, 1.5)

# output

true
```

## `gl_integrate`



Integrate a scalar function `f` over `[lo, hi]` by fixed-node
Gauss-Legendre quadrature.

The reference domain `[-1, 1]` is mapped onto `[lo, hi]` inside the
integrand and the result reduced as a weighted dot product, so the
accumulator's element type is taken from the integrand and AD `Dual`s and
tangents propagate. Returns a typed zero when `hi <= lo`.

# Arguments
- `f`: The scalar integrand.
- `lo`: Lower integration bound.
- `hi`: Upper integration bound.
- `rule`: Gauss-Legendre rule to use (default: the 192-node convolution
  rule).

# Returns
- The quadrature approximation of the integral, typed by the integrand
  (a typed zero when `hi <= lo`).

# Examples
```jldoctest
using ConvolvedDistributions

# Integrate x^2 over [0, 1] (exact value 1/3)
approx = ConvolvedDistributions.gl_integrate(x -> x^2, 0.0, 1.0)

# output

0.3333333333333334
```

# See also
- [`GaussLegendre`](@ref): The default solver wrapping this rule.
- [`integrate`](@ref): The pluggable entry point.

## `has_closed_form`



Whether `d` has an exact closed form for `quantities` —
`evaluation_path(d, quantities) === :analytic`. `quantities` defaults
to `(pdf, cdf)`, as for [`evaluation_path`](@ref).

# Arguments
- `d`: The combination to report the route for.
- `quantities`: A quantity (e.g. `cdf`) or tuple of them; default
  `(pdf, cdf)`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
ConvolvedDistributions.has_closed_form(d)

# output

true
```

# See also
- [`evaluation_path`](@ref): the full `:analytic`/`:numeric` predicate.
- [`is_exact`](@ref): true for a closed form OR an exact discrete fold.

## `has_native_law`

    has_native_law(d)

Whether [`native_law`](@ref) can be asked for `d`, or `nothing` for a law that
has no other form.

It is `nothing` unless a package adds a method.
A method returns `true`, or `false` for parameters that have no native law, such
as those that are not valid.
The law, and any combination that holds it, is then computed as it stands, and
`native_law` never has to answer for them.
For one type it must always return `nothing` or always a `Bool`, so that the
compiler can drop the question for laws with no other form.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.has_native_law(Gamma(2.0, 1.5)) === nothing

# output

true
```

## `has_point_method`

    has_point_method(quantity, components)

Whether `quantity`, such as [`convolved_cdf`](@ref), has a method for one point
of these `components` that a vector of points should use at each point.

Set it to `true` for a pair of your own that you give such a method.
Leave it for a pair that also has a method for a vector.

# Arguments
- `quantity`: the function with the method.
- `components`: the tuple of laws that are added.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: Convolved, convolved_cdf, has_point_method

const WindowedRayleigh = Tuple{Uniform, Rayleigh}
ConvolvedDistributions.convolved_cdf(
    d::Convolved, (u, r)::WindowedRayleigh, x::Real, ::AnalyticalSolver
) = cdf(convolved(r, u), x)
ConvolvedDistributions.has_point_method(
    ::typeof(convolved_cdf), ::WindowedRayleigh
) = true

d = convolved(Uniform(0.0, 1.0), Rayleigh(2.0))
cdf(d, [1.0, 3.0]) == [cdf(d, 1.0), cdf(d, 3.0)]

# output

true
```

## `has_weight`

    has_weight(d)

Whether the `logpdf` of `d` carries a weight that its other methods leave out.

The weight belongs to an observation of `d` and not to its law, so it has no
meaning inside a sum, difference, product, ratio or compound, and these refuse a
part that has one.
The fallback asks the distribution that `d` wraps, through [`get_dist`](@ref),
and is `false` when nothing is wrapped.
A package with a weighted type adds a method that returns `true`.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.has_weight(truncated(Gamma(2.0, 1.5); upper = 4.0))

# output

false
```

## `integrate`



Integrate a scalar function `f` over `[lower, upper]` using `solver`.

This is the pluggable integration entry point: every integral in the
package calls `integrate`, dispatching on the solver type. The default
[`GaussLegendre`](@ref) solver routes to [`gl_integrate`](@ref). Loading
the optional Integrals.jl extension adds a method for Integrals.jl
algorithms (e.g. `QuadGKJL()`), which builds an `IntegralProblem` and
calls `solve`.

# Arguments
- `solver`: The integration backend. `GaussLegendre` by default; any
  Integrals.jl algorithm when that extension is loaded.
- `f`: The scalar integrand.
- `lower`: Lower integration bound.
- `upper`: Upper integration bound.

# Returns
- The integral approximation computed by the chosen backend, typed by
  the integrand.

# Examples
```jldoctest
using ConvolvedDistributions

solver = ConvolvedDistributions.GaussLegendre(; n = 64)
approx = ConvolvedDistributions.integrate(solver, x -> x^2, 0.0, 1.0)

# output

0.3333333333333333
```

# See also
- [`GaussLegendre`](@ref): The default solver.
- [`gl_integrate`](@ref): The default quadrature reduction.

## `is_default_payload`



    is_default_payload(solver)

Whether `solver` is the quadrature payload held by an argument-free
[`AnalyticalSolver`](@ref)`()` or [`NumericSolver`](@ref)`()`, rather than one
the caller chose. An explicit `GaussLegendre(; n = 64)` has the same rule and
numerics as the default but is not the default payload, so a package that
substitutes its own default quadrature can leave a caller's explicit choice
alone.

# Arguments
- `solver`: A solver payload, such as a [`GaussLegendre`](@ref).

# Returns
- `true` for the default payload, `false` for any other payload.

# Examples
```jldoctest
using ConvolvedDistributions

default = AnalyticalSolver().solver
explicit = ConvolvedDistributions.GaussLegendre(; n = 64)

(ConvolvedDistributions.is_default_payload(default),
    ConvolvedDistributions.is_default_payload(explicit),
    default == explicit)

# output

(true, false, true)
```

## `is_exact`



Whether evaluating `d`'s density and CDF carries no quadrature error.

`evaluation_path` and `is_exact` answer orthogonal questions — which
route, and whether that route is exact — so together they form a 2x2:

| | exact | inexact |
|---|---|---|
| `:analytic` | closed form | — |
| `:numeric` | discrete fold | Gauss-Legendre |

`is_exact(d) = has_closed_form(d) || ` [exact discrete route], where the
exact-discrete-route predicate is the SAME one the `Convolved`/
`Difference`/`Product` route functions dispatch on (`d`'s value-support
type parameter is `Discrete`), so the reported exactness cannot drift
from what evaluation actually does — the same no-drift discipline
[`evaluation_path`](@ref) keeps.

Tail clamping does not count as inexact. When a component is unbounded
(e.g. a `Difference` of two count distributions, unbounded below), the
discrete fold's window is clamped at the `_CONVOLVED_TAIL` quantile,
trimming roughly `1e-8` of mass — identical to the clamp the continuous
quadrature paths already apply. `is_exact` means "no quadrature error",
not "no approximation whatsoever"; window clamping is a separate,
documented approximation that applies equally on both routes, so it does
not flip `is_exact` to `false`.

A finite-support discrete component (`DiscreteNonParametric`) is typed
`Continuous` by the value-support derivation above, since its grid is a
runtime value, yet two of them collapse to one atom set in closed form,
and one next to a continuous component is a finite mixture of shifted
copies (see `src/discrete_nonparametric.jl`); both report `:analytic`
and `true` here. A discrete component no exact route can take is
refused at construction rather than integrated over.

Same-family collapse (`convolve_pair`, e.g. `Gamma`+`Gamma` or
`Exponential`+`Exponential`) is a third documented approximation this
predicate also treats as exact. The match test is `≈`, not `==`
(`scale(a) ≈ scale(b)`, `succprob(a) ≈ succprob(b)`), at `≈`'s default
relative tolerance (about `1.5e-8`), so a near-but-not-exactly-matching
pair still collapses and the answer differs from a true quadrature
evaluation by about that same order, not amplified. Collapsing skips
quadrature entirely, which is why the tolerance is wanted rather than
tightened to `==`. The collapse is also not quite commutative right at
the tolerance boundary: the result keeps the FIRST component's
parameter exactly, so swapping the argument order can shift the answer
by around the tolerance itself when the two parameters are close but
not equal.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: is_exact

# Closed form: exact.
is_exact(convolved(Normal(0.0, 1.0), Normal(1.0, 2.0)))

# No closed form, but both components are integer-lattice discrete: the
# exact lattice fold replaces quadrature, so this is exact too.
is_exact(convolved(Poisson(1.0), Geometric(0.3)))

# No closed form and a continuous component: Gauss-Legendre, inexact.
is_exact(convolved(Gamma(2.0, 1.0), LogNormal(1.5, 0.5)))

# Same-family collapse within tolerance: exact, and order-dependent —
# the result keeps the first argument's scale.
is_exact(convolved(Gamma(2, 1.0), Gamma(3, 1.00000001)))

# output

true
```

# See also
- [`evaluation_path`](@ref): which route (`:analytic`/`:numeric`).
- [`has_closed_form`](@ref): the closed-form-only predicate.

## `logmass`


    logmass(d, from, to)

The log of [`mass`](@ref), which stays finite where the mass itself underflows.

# Arguments
- `d`: The distribution.
- `from`, `to`: The ends of the interval.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: logmass

d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
isfinite(logmass(d, 2000.0, 2001.0))

# output

true
```

# See also
- [`mass`](@ref): the mass itself

## `map_parts`


    map_parts(f, parts)

The `parts` that [`mixture_parts`](@ref) gives, with `f` applied to the law of
each and the weights as they were.

Use it for a law of your own that changes the law it holds.
A list of new pairs would lose derivatives in Enzyme where the parts are of
different types.

# Arguments
- `f`: a function of one distribution that gives another.
- `parts`: the pairs of a weight and a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: map_parts, mixture_parts

d = MixtureModel([Gamma(2.0, 1.0), Normal(4.5, 0.5)], [0.7, 0.3])
parts = map_parts(part -> 2.0 * part, mixture_parts(d))
[(weight, mean(part)) for (weight, part) in parts]

# output

2-element Vector{Tuple{Float64, Float64}}:
 (0.7, 4.0)
 (0.3, 9.0)
```

## `mass`


    mass(d, from, to)

The probability that `d` puts after `from`, up to and including `to`.

For a count or a law with point masses, mass at `from` is left out and mass at
`to` is counted, so neighbouring intervals share nothing and miss nothing.
Either end can be infinite. The value is read from whichever tail is smaller,
so it stays right where the `cdf` rounds to one.

It works for any law with a `cdf`, `ccdf`, `minimum` and `maximum`. A law that
may never occur gives the probability of the interval itself, not divided by
that of occurring. A sum of a delay and a uniform window has a faster form.

# Arguments
- `d`: The distribution.
- `from`, `to`: The ends of the interval.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: mass

d = convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0))
mass(d, 2.0, 3.0) ≈ cdf(d, 3.0) - cdf(d, 2.0)

# output

true
```

# See also
- [`logmass`](@ref): its log

## `mixed`

    mixed(family, law)

The law of `family(p)` with the parameter `p` drawn from `law`; see
[`Mixed`](@ref).

# Arguments
- `family`: A callable from a parameter to a distribution, such as `Poisson`
  or `p -> Binomial(10, p)`. The support of what it returns must not depend on
  the parameter.
  If it is a function that captures a value, such as `σ` in
  `m -> Normal(m, σ)`, a compiled ReverseDiff tape gives an error when it is
  replayed. A callable struct that holds the value in a field does not, if the
  field can hold any type of number.
- `law`: A continuous law of the parameter, with support inside the
  parameters `family` accepts. It need not subtype `Distribution`: it needs
  `pdf`, `cdf`, `minimum` and `maximum`, plus `mean` and `var` for the
  moments and `rand` for sampling. Under AD it also needs a differentiable
  `pdf` and an `EpiAwareADTools.map_params` method, which rebuilds the law
  with a function applied to each parameter.
  A duck-typed law must be continuous; a discrete one gives a mass function
  that is zero everywhere.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = mixed(Poisson, LogNormal(0.5, 1.0))
(mean(d) ≈ mean(LogNormal(0.5, 1.0)), var(d) > mean(d))

# output

(true, true)
```

```jldoctest
using ConvolvedDistributions, Distributions

# A Beta probability of success gives the beta-binomial.
d = mixed(p -> Binomial(5, p), Beta(2.0, 3.0))
isapprox(pdf(d, 2), pdf(BetaBinomial(5, 2.0, 3.0), 2); atol = 1.0e-12)

# output

true
```

## `mixture_parts`

    mixture_parts(d)

The laws whose weighted sum is `d`, as `(weight, law)` pairs to iterate over.

A law that is not a mixture gives itself, with a weight of one.
A `MixtureModel` gives its components, also inside a law that is truncated,
censored, or shifted and scaled, and each part is then truncated, censored or
moved in the same way.
A part that a truncation removes is left out, and a part that is a mixture gives
its own parts.

Read the pairs in a loop, as in the example, and keep no list of them: a stored
pair can get a wrong derivative from Enzyme where the parts are of different
types.
[`ConvolvedDistributions.map_parts`](@ref) changes the law of each part.

An integral over a mixture is taken a part at a time, as a part much narrower
than the rest can otherwise be missed.
A package whose distribution wraps another adds a method, so that a mixture
inside it is seen.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: mixture_parts

d = MixtureModel([Gamma(2.0, 1.0), Normal(4.5, 0.01)], [0.7, 0.3])
for (weight, part) in mixture_parts(2.0 * d)
    println(weight, " of mean ", mean(part))
end

# output

0.7 of mean 4.0
0.3 of mean 9.0
```

A law of your own that is a mixture gives the parts of it:

```jldoctest
using ConvolvedDistributions, Distributions

struct MostlyGamma <: ContinuousUnivariateDistribution end
law(::MostlyGamma) =
    MixtureModel([Normal(4.5, 0.003), Gamma(3.0, 1.0)], [0.3, 0.7])
Base.minimum(::MostlyGamma) = -Inf
Base.maximum(::MostlyGamma) = Inf
for f in (:pdf, :logpdf, :cdf, :quantile)
    @eval Distributions.$f(d::MostlyGamma, x::Real) = $f(law(d), x)
end
ConvolvedDistributions.mixture_parts(d::MostlyGamma) =
    ConvolvedDistributions.mixture_parts(law(d))

d = MostlyGamma()
delay = Gamma(2.0, 1.5)
logpdf(convolved(d, delay), 8.0) ≈ logpdf(convolved(law(d), delay), 8.0)

# output

true
```

One that changes the law it holds changes each part in the same way, with
[`ConvolvedDistributions.map_parts`](@ref):

```julia
ConvolvedDistributions.mixture_parts(d::Delayed) =
    ConvolvedDistributions.map_parts(
        part -> Delayed(part, d.by),
        ConvolvedDistributions.mixture_parts(d.delay)
    )
```

## `native_law`

    native_law(d)

The law that `d` is computed as, which is `d` itself unless it has another form.

Closed forms are found from the type of a law.
A package whose distribution holds a family by other parameters, such as a
`Gamma` by its mean, gives the family here.
The densities, probabilities and quantiles of a combination then use the closed
forms of that family; its generating functions do not.
The combination still stores `d`, so its parameters do not change.

It is asked once for each call, or once for a batch, and only where
[`has_native_law`](@ref) is `true` for each part that has another form.
A truncated, censored, shifted or scaled law, a mixture, a combination, a
[`mixed`](@ref) law and a [`chain_size`](@ref) ask the laws they hold.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: ConvolvedDistributions as CD

struct GammaByMean{T} <: ContinuousUnivariateDistribution
    mean::T
end
CD.has_native_law(d::GammaByMean) = d.mean > 0
CD.native_law(d::GammaByMean) = Gamma(2.0, d.mean / 2)

d = convolved(GammaByMean(6.0), Uniform(0.0, 1.0))
cdf(d, 4.0) == cdf(convolved(Gamma(2.0, 3.0), Uniform(0.0, 1.0)), 4.0)

# output

true
```

## `observed_distribution`

    observed_distribution(d)

The univariate distribution of the quantity observed of `d`.

A distribution is its own observed quantity, so the fallback returns `d` itself.
A package that composes delays adds a method for a type that holds several and is
observed as one, such as a chain of delays observed as its total.
Code that needs a total delay can then ask for it without depending on that
package.
A type with no single observed quantity should throw an `ArgumentError`.

# Arguments
- `d`: a distribution, or a type composed of several.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

mean(ConvolvedDistributions.observed_distribution(Gamma(2.0, 1.5)))

# output

3.0
```

## `occurrence_probability`

    occurrence_probability(d)

Total probability that the event described by `d` ever occurs.

A proper distribution always produces an outcome, so the fallback returns `1.0`.
The result lies in ``[0, 1]``, and it is the limit of the `cdf` as the argument
grows: a defective law's `cdf` is its proper `cdf` scaled by the occurrence
probability `p`, so `cdf(d, Inf) == p`.
Its `ccdf` is `1 - cdf`, so it counts the mass that never occurs as the event
`X = Inf`: `ccdf(d, Inf) == 1 - p`, not zero.
The survival conditional on occurrence is `1 - cdf(d, x) / p`.
Wrapper packages add methods for types that can fail to occur, for example a
censored or competing-risk distribution whose total mass is below one.

A combination of independent events occurs exactly when every part occurs, so
a [`Convolved`](@ref) has the product of its components' occurrence
probabilities, and a `Difference`, `Product` or `Ratio` the product of its pair.

# Arguments
- `d`: a distribution, or a wrapper around one.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.occurrence_probability(Gamma(2.0, 1.5))

# output

1.0
```

## `panel_points`


    panel_points(d, levels)

The points where the CDF of `d` passes each of `levels`, to place the panels of
an integral over `d`.

A sum, difference, product or ratio with `d` asks for them before it integrates.
By default they are the quantiles of `d`, one at a time.
Add a method for a law of your own whose `cdf` is itself an integral, where one
pass over its density gives all of them.

The points only place the panels, so they need not be exact.
One that is off by 1% of its distance from the nearer end of the support, or
from the median where that end is infinite, changes a CDF by less than `1e-7`.
Two of them should be equal only where `d` has a point mass or no density
between them, as equal points are read as a jump.

# Arguments
- `d`: a distribution whose parameters are plain numbers, even inside a
  gradient. The points carry no derivative, and a method needs no rule for it.
- `levels`: a tuple of increasing probabilities. For a law that may never occur
  they are shares of the probability that it does.

# Returns
- A tuple of as many points, in increasing order.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.panel_points(Exponential(1.0), (0.1, 0.5, 0.9)) ==
    quantile.(Exponential(1.0), (0.1, 0.5, 0.9))

# output

true
```

## `partial_expectation`



    partial_expectation(component)

The partial first moment ``t \mapsto \int_{-\infty}^t u f(u) \, \mathrm{d}u``
of `component`.
A method for a delay of your own gives it a closed form in
[`uniform_window_cdf`](@ref).

# Arguments
- `component`: The distribution whose partial first moment is wanted.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.partial_expectation(Exponential(2.0))(1.0) ≈
    2 - 3 * exp(-0.5)

# output

true
```

## `pgf`



Probability generating function, ``\mathrm{pgf}(d, s) = \mathbb{E}[s^X]``,
for a discrete univariate distribution `d`.

Mirrors the `Distributions.mgf`/`Distributions.cf` calling convention
(`pgf(d::UnivariateDistribution, s)`). Closed forms are registered for
the standard count families (`Poisson`, `Bernoulli`, `Binomial`,
`Geometric`, `NegativeBinomial`); any other `DiscreteUnivariateDistribution`
falls back to a truncated series. There is no method for a continuous
distribution, and no fallback silently truncates a series it cannot
bound — both raise rather than return an approximate or wrong answer.

# Arguments
- `d`: A discrete univariate distribution.
- `s`: The generating-function argument. `|s| <= 1` is always accepted;
  a specific method may accept a wider domain where its series converges
  (see `Geometric`/`NegativeBinomial` below).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.pgf(Poisson(2.0), 0.5)
ConvolvedDistributions.pgf(Binomial(5, 0.3), -1.0)

# output

0.010239999999999996
```



Closed-form pgf of a `Poisson`: ``\exp(\lambda (s - 1))``. Entire in `s`
(the series converges for every `s`), so there is no domain guard.



Closed-form pgf of a `Bernoulli`: ``1 - p + p s``, the `n = 1` case of
`Binomial`'s pgf.



Closed-form pgf of a `Binomial`: ``(1 - p + p s)^n``. A polynomial in
`s`, so there is no domain guard.



Closed-form pgf of a `Geometric`: ``p / (1 - (1-p) s)`` for
``|s| < 1/(1-p)`` (the `r = 1` case of `NegativeBinomial`'s pgf). Raises
a `DomainError` outside that domain — the series diverges there.



Closed-form pgf of a `NegativeBinomial`: ``(p / (1 - (1-p) s))^r`` for
``|s| < 1/(1-p)``. Raises a `DomainError` outside that domain — the
series diverges there.



Probability generating function for a discrete distribution with no
registered closed form: the series
``\sum_{k \ge \mathrm{minimum}(d)} s^k \, \mathrm{pdf}(d, k)``.

A finite support sums exactly. An infinite support truncates once the
accumulated probability mass is within `1 - 
` of 1,
which (since `|s| <= 1` is required here) bounds the dropped tail's
contribution to the returned value by the same amount. Raises an
`ArgumentError` for a distribution unbounded below (the sum has no
starting point), a `DomainError` for `|s| > 1` with unbounded support
(the tail cannot be bounded without a closed form), and an
`ErrorException` if the mass tolerance is not reached within
`
` terms — never a silent partial sum.



Probability generating function of a [`Convolved`](@ref) whose
components are all discrete: independence makes it the product of the
component transforms, ``\mathrm{pgf}_X(s) = \prod_i \mathrm{pgf}_{X_i}(s)``.

Checking each component with `applicable` (rather than an explicit
`DiscreteUnivariateDistribution` test) makes nesting recurse for free —
a nested `Convolved` component is itself checked the same way, so an
all-discrete combination at any depth works. A continuous component, or
one with no `pgf` method at all (`Difference`/`Product` do not define
one; a random-length sum composes through [`Compound`](@ref)'s own
method below instead), raises a descriptive `ArgumentError` naming the
offending component type(s).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = convolved(Poisson(2.0), Poisson(3.0))
ConvolvedDistributions.pgf(d, 0.5) ≈
    ConvolvedDistributions.pgf(Poisson(5.0), 0.5)

# output

true
```



Probability generating function of a [`Compound`](@ref) whose summand
is discrete: conditioning on the count and using independence gives
the composition ``\mathrm{pgf}_Z(s) = \mathrm{pgf}_N(\mathrm{pgf}_X(s))``.

The summand is checked with `applicable` (as the `Convolved` method
does for its components), so a nested discrete `Compound` or
`Convolved` summand composes for free. A continuous summand, which has
no `pgf` method, raises a descriptive `ArgumentError` naming it. The
count always has one: it is integer-lattice discrete by construction,
and the truncated-series fallback covers any count family without a
closed form.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

d = compound(Poisson(2.0), Bernoulli(0.3))
ConvolvedDistributions.pgf(d, 0.5) ≈
    ConvolvedDistributions.pgf(Poisson(0.6), 0.5)

# output

true
```

## `product`



Create the distribution of a product of two independent variables.

Returns a [`Product`](@ref) representing ``Z = X Y``, the multiplicative
member of the family (the Mellin convolution): where
[`convolved`](@ref) sums two delays and [`difference`](@ref) takes their
signed gap, a product scales one variable by an independent
multiplicative factor. Both components must have non-negative support
(`minimum(d) >= 0`), or an `ArgumentError` is thrown.

`X` and `Y` are assumed independent.

# Arguments
- `x`: The multiplicand distribution (the `X` in `Z = X * Y`), a
  `UnivariateDistribution` or a duck-typed component, with
  non-negative support.
- `y`: The multiplier distribution (the `Y` in `Z = X * Y`), a
  `UnivariateDistribution` or a duck-typed component with
  non-negative support.

# Keyword Arguments
- `method`: The solver method, an [`AnalyticalSolver`](@ref) (the default)
  or [`NumericSolver`](@ref). `NumericSolver` forces numeric quadrature
  even for a `LogNormal`-`LogNormal` pair, mirroring `convolved`.
- `strict`: When `true`, error (naming the component families) rather
  than silently return an object whose density/CDF would fall back to
  quadrature. `false` by default. See [`evaluation_path`](@ref) to check
  the route after construction instead of asserting it up front.

# Returns
- A [`Product`](@ref) distribution of the product `Z = X * Y`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# A delay stretched by an independent multiplicative factor;
# the mean is the product of the means (≈ 3.3).
d = product(Gamma(3.0, 1.0), LogNormal(0.0, 0.3))
mean(d)

# output

3.1380835797261506
```

# See also
- [`Product`](@ref): The distribution type
- [`convolved`](@ref): The sum ``X + Y``
- [`difference`](@ref): The signed gap ``X - Y``
- [`evaluation_path`](@ref): Check the route without asserting it.


    product(d::UnivariateDistribution, k::Integer)
    product(d::UnivariateDistribution, k::Val)

Create the distribution of the product of `k` independent copies of `d`.

Returns `d` itself for `k == 1`. For a family closed under
multiplication (`LogNormal`) the closed form is returned directly, in
`O(1)` time regardless of `k`. Otherwise a [`Product`](@ref) nesting is
built and returned, equivalent to folding [`product`](@ref) over `k`
copies of `d` left to right.

# Inference

`Product` always holds exactly two components, so a `k`-fold product
with no closed form nests `k - 1` `Product` levels, and the nesting
depth is part of the returned type: with a runtime `k::Integer`,
`product(d, k)` is not type-inferable for such a family (it is for a
closed-form family, since the result type there depends only on `d`'s
type). Pass a literal `k` or `product(d, Val(k))` for an inferable
result on any family; the `Val` path compiles a distinct method per
`k`, so reserve it for small, compile-time-known counts.

# Arguments
- `d`: The component distribution repeated `k` times.
- `k`: The repeat count, a positive `Integer` or `Val`.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

# Closed form: exact, O(1).
product(LogNormal(0.0, 0.3), 4)

# No closed form: nests three `Product` levels.
product(Gamma(2.0, 1.0), 4)

# output

Product distribution
Parameters:
  x      = Product(Product(Gamma(2.0, 1.0), Gamma(2.0, 1.0), AnalyticalSolver()), Gamma(2.0, 1.0), AnalyticalSolver())
  y      = Gamma(2.0, 1.0)
  method = AnalyticalSolver()
```

# See also
- [`Product`](@ref): The distribution type
- [`convolved`](@ref): The repeated sum, `convolved(d, k)`

## `product_ccdf`

    product_ccdf(d, parts, x, method)

The complementary CDF of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_cdf`

    product_cdf(d, parts, x, method)

The CDF of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_logccdf`

    product_logccdf(d, parts, x, method)

The log complementary CDF of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_logcdf`

    product_logcdf(d, parts, x, method)

The log CDF of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_logpdf`

    product_logpdf(d, parts, x, method)

The log density of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_pair`



    product_pair(x, y)

The analytic distribution for `x * y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `product` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyProdDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.product_pair(::MyProdDelay, ::MyProdDelay)
    return LogNormal(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)

## `product_pdf`

    product_pdf(d, parts, x, method)

The density of `parts[1] * parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `product_power`



    product_power(d, k)

The analytic distribution of the product of `k` iid copies of `d`, or
`nothing` when no closed form is registered for the family. This is
the extension point `product(d, k)` calls first, before falling back
to the `k - 1`-level `Product` nesting; a downstream package adds a
method here to give its own distribution type an `O(1)` repeat.

For the built-in `LogNormal` family, on the log scale a `LogNormal(μ,
σ)` product is a sum of normals, so `k` copies give `LogNormal(k * μ,
sqrt(k) * σ)`.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyFactor <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.product_power(::MyFactor, k::Integer)
    return LogNormal(0.0, sqrt(k))
end
```

## `product_quantile`

    product_quantile(d, parts, x, method)

The quantile of `parts[1] * parts[2]` at probability `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Product`](@ref)

## `ratio`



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

## `ratio_ccdf`

    ratio_ccdf(d, parts, x, method)

The complementary CDF of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_cdf`

    ratio_cdf(d, parts, x, method)

The CDF of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_logccdf`

    ratio_logccdf(d, parts, x, method)

The log complementary CDF of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_logcdf`

    ratio_logcdf(d, parts, x, method)

The log CDF of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_logpdf`

    ratio_logpdf(d, parts, x, method)

The log density of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_pair`



    ratio_pair(x, y)

The analytic distribution for `x / y`, or `nothing` when no closed form
is registered for the pair. This is the extension point a downstream
package adds a method to, to teach `ratio` a closed form for its own
distribution type: dispatch (not `try`/`catch`) keeps the path
differentiable under every AD backend, and returning `nothing` (rather
than throwing) is what tells the caller to fall back to numeric
quadrature instead.

# Examples
```julia
using ConvolvedDistributions, Distributions

struct MyRatioDelay <: ContinuousUnivariateDistribution end
function ConvolvedDistributions.ratio_pair(::MyRatioDelay, ::MyRatioDelay)
    return Cauchy(0.0, 1.0)
end
```

See also: [`convolve_pair`](@ref)

## `ratio_pdf`

    ratio_pdf(d, parts, x, method)

The density of `parts[1] / parts[2]` at `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `ratio_quantile`

    ratio_quantile(d, parts, x, method)

The quantile of `parts[1] / parts[2]` at probability `x`, by the solver `method`.
`d` is the law that `parts` came from.
A package adds a closed form for its own laws with a method for a more
specific tuple of `parts` and an `AnalyticalSolver`.

See also: [`Ratio`](@ref)

## `root_with_derivatives`


    root_with_derivatives(miss, q, slope, args...)

The root `q` of `miss(q, args...)` with the derivatives that `args` give it.

A root found by a search, such as a quantile found from its `cdf`, has the right
value and no derivative.
This returns the same value, and derivatives of any order with ForwardDiff
nested in itself, or once in Enzyme or Mooncake.

# Arguments
- `miss`: a function that is zero at the root and falls as `q` grows, such as
  `(q, d, p) -> p - cdf(d, q)`. It must not capture a number that is fitted;
  pass that in `args`.
- `q`: the root, found on plain numbers.
- `slope`: how fast `miss` falls there, also a plain number. For a quantile it
  is the density at `q`.
- `args`: what the root depends on.

Find `q` and `slope` in one function wrapped in
`EpiAwareADTools.nondifferentiable`.
No backend then differentiates the search, and a compiled ReverseDiff tape runs
it again at new values.

# Examples
```jldoctest
using ConvolvedDistributions, ForwardDiff
using ConvolvedDistributions: root_with_derivatives

# The square root of `x`, from a root found by hand.
root(x) = root_with_derivatives((q, x) -> x - q^2, 3.0, 6.0, x)
slope(x) = ForwardDiff.derivative(root, x)

(root(9.0), slope(9.0), ForwardDiff.derivative(slope, 9.0)) .≈
    (3, 1 / 6, -1 / 108)

# output

(true, true, true)
```

See also: [`cdf_bracket_quantile`](@ref)

## `support_kind`


    support_kind(::Type{D})

`Discrete` where a law of type `D` takes only whole numbers, and `Continuous`
otherwise.

A combination of laws on the whole numbers, such as [`convolved`](@ref) of two
of them, is a sum over those numbers and not an integral.
It differs from `Distributions.value_support`, which is `Discrete` for point
masses at any values.

By default a `Distribution` takes only whole numbers if it is discrete and its
`eltype` is an `Integer` type, and any other type of law if its `eltype` is one.
Add a method for a law of your own that takes only whole numbers but draws them
as floats.

# Arguments
- `D`: The type of the law.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: support_kind

# A delay in whole days, drawn as a `Float64`.
struct WholeDays <: DiscreteUnivariateDistribution
    mean::Float64
end
Base.eltype(::Type{WholeDays}) = Float64
Distributions.minimum(::WholeDays) = 0
Distributions.maximum(::WholeDays) = Inf
Distributions.pdf(d::WholeDays, x::Real) = pdf(Poisson(d.mean), x)
ConvolvedDistributions.support_kind(::Type{WholeDays}) = Discrete

pdf(convolved(WholeDays(2.0), WholeDays(1.0)), 3) ≈ pdf(Poisson(3.0), 3)

# output

true
```

## `top_fraction`

    top_fraction(law; share)

The smallest fraction of units that holds `share` of the total, where the size
of each unit is a draw from `law`.

This is the inverse of [`top_share`](@ref), so
`top_share(law; top = top_fraction(law; share = s))` is `s`.
For the number of people each case infects, or the reproduction number of each
case, this is the fraction of cases behind a given share of transmission.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and a [`support_kind`](@ref) of `Discrete`, or a
  continuous distribution of non-negative sizes with a `mean`, a `pdf`, a
  `ccdf`, a `logccdf`, a `minimum`, a `maximum` and an
  [`upper_partial_expectation`](@ref).

# Keyword arguments
- `share`: the share of the total, above 0 and at most 1.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.16, 0.16 / (0.16 + 2.5))
round(ConvolvedDistributions.top_fraction(law; share = 0.8); digits = 3)

# output

0.135
```

## `top_share`

    top_share(law; top)

The share of the total held by the largest `top` fraction of units, where the
size of each unit is a draw from `law`.

With mean ``m`` and ``z`` the `1 - top` quantile of the law, it is

```math
\frac{1}{m}\left(
    E[X; X > z] + z \left(\mathrm{top} - P(X > z)\right)
\right),
```

so units of size ``z`` are split where the fraction ends among them.

For an outbreak the answer depends on what `law` describes:

- The number of people each case infects, a law of counts, gives the share of
  transmission from the cases that infected the most people.
- The reproduction number of each case, a continuous law, gives the share
  expected from the most infectious cases. It is smaller, as it leaves out the
  chance in how many people each one infects.

[`top_fraction`](@ref) is the inverse.

# Arguments
- `law`: a distribution of non-negative counts with a `mean`, a `pdf`, a
  `minimum`, a `maximum` and a [`support_kind`](@ref) of `Discrete`, or a
  continuous distribution of non-negative sizes with a `mean`, a `pdf`, a
  `ccdf`, a `logccdf`, a `minimum`, a `maximum` and an
  [`upper_partial_expectation`](@ref).

# Keyword arguments
- `top`: the fraction of units, above 0 and at most 1.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

law = NegativeBinomial(0.16, 0.16 / (0.16 + 2.5))
round(ConvolvedDistributions.top_share(law; top = 0.2); digits = 3)

# output

0.903
```

```jldoctest
using ConvolvedDistributions, Distributions

# The reproduction number of each case, whose counts follow the law above.
rate = Gamma(0.16, 2.5 / 0.16)
round(ConvolvedDistributions.top_share(rate; top = 0.2); digits = 3)

# output

0.883
```

## `uniform_window_ccdf`



    uniform_window_ccdf(component, window, x,
        partial_expectation = partial_expectation(component),
        upper_partial_expectation = upper_partial_expectation(component))

The survival of `component + window` at `x`, a point or a vector of points, for
a `Uniform` `window`.

A delay of your own, which need not be a `Distribution`, needs its `cdf`,
`ccdf`, `minimum`, `maximum` and both partial expectations, which keep the
digits of a small survival.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`, `upper_partial_expectation`: Functions of `t` as
  [`partial_expectation`](@ref)`(component)` and
  [`upper_partial_expectation`](@ref)`(component)` give. They are not used for a
  law that this package has its own form for.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.uniform_window_ccdf(
    Gamma(2.0, 1.5), Uniform(0.0, 2.0), 30.0) ≈ 8.719061624331e-8

# output

true
```

## `uniform_window_cdf`



    uniform_window_cdf(component, window, x,
        partial_expectation = partial_expectation(component))

The CDF of `component + window` at `x`, a point or a vector of points, for a
`Uniform` `window`.

A delay of your own, which need not be a `Distribution`, needs only its `cdf`,
`minimum`, `maximum` and partial expectation.
With ``H(t) = t F(t) - \int_{-\infty}^t u f(u) \, \mathrm{d}u``, the CDF over a
window ``[a, b]`` is ``(H(x - a) - H(x - b)) / (b - a)``.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`: A function of `t` as
  [`partial_expectation`](@ref)`(component)` gives. It is not used for a law
  that this package has its own form for.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.uniform_window_cdf(
    Gamma(2.0, 1.5), Uniform(0.0, 1.0), 3.0) ≈
    cdf(convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0)), 3.0)

# output

true
```

## `upper_partial_expectation`



    upper_partial_expectation(component)

The upper partial first moment ``t \mapsto \int_t^\infty u f(u) \, \mathrm{d}u``
of `component`.
[`uniform_window_ccdf`](@ref) needs a method of it for a delay of your own, and
[`top_share`](@ref) and [`top_fraction`](@ref) for a continuous law of your own.

# Arguments
- `component`: The distribution whose upper partial first moment is wanted.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.upper_partial_expectation(Exponential(2.0))(1.0) ≈
    3 * exp(-0.5)

# output

true
```
