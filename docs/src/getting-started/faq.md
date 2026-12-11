# [Frequently asked questions](@id faq)

This page answers common questions about ConvolvedDistributions.jl.
If your question is not answered here, ask on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org).

## How do I build a convolved, difference, product, ratio, or compound distribution?

Each constructor takes distributions and returns a distribution:

```@example faq
using ConvolvedDistributions, Distributions

d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
z = difference(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
w = product(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
r = ratio(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))

cdf(d, 5.0), cdf(z, 0.0), cdf(w, 5.0), cdf(r, 5.0)
```

`convolved` accepts two or more components as varargs, a tuple, or a vector.
`product` requires both components to have non-negative support (sign-crossing supports are future work).
`ratio` requires only that the denominator carry no probability mass at zero; either component may otherwise be two-sided.
`compound` builds the random sum `X_1 + ... + X_N` from a count law on the non-negative integers and a non-negative summand law, and evaluates it exactly (the Panjer recursion for a lattice summand, a mixture of `convolve_power` closed forms for a `Gamma`/`Exponential` summand); a continuous summand outside those families is rejected rather than approximated.

```@example faq
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), pdf(c, 4)
```

## Can I nest combinations?

Yes.
The results are `UnivariateDistribution`s, so the combinations nest across sums, differences, and products: a `Convolved` can itself be a component of another `convolved` call, one side of a `difference`, or (with non-negative support) a factor in a `product`, and a nested convolution evaluates the same integral as its flat equivalent:

```@example faq
nested = convolved(d, Exponential(2.0))
flat = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4), Exponential(2.0))
gap = difference(d, Gamma(2.5, 1.0))

mean(nested) ≈ mean(flat), cdf(nested, 8.0) ≈ cdf(flat, 8.0), mean(gap)
```

A `Ratio` nests too, but only when both its numerator and its denominator are non-negative (this includes the `Gamma`/`Gamma` and `Chisq`/`Chisq` analytic pairs, and any non-negative numeric pair, but not the two-sided `Normal`/`Normal` pair): a ratio that can run negative on either side has Cauchy-like tails with no cheap effective-support bound, so nesting one throws rather than silently narrowing the outer window.

A `Compound` nests in two ways: a `Discrete`-typed one (lattice summand) is an ordinary lattice component of another combination's exact fold, and it can itself be the count or the summand of another `compound`; a `Continuous`-typed one nests in another combination's quadrature only when its count puts no mass at zero, because with `P(N = 0) > 0` it carries a point mass at zero that the outer quadrature would miss, so that case throws rather than silently dropping the atom.

The [Getting started](@ref getting-started) walkthrough and the [Convolving distributions](@ref convolving-distributions), [The difference of two delays](@ref difference-distributions), [The product of two delays](@ref product-distributions), and [Compound distributions](@ref compound-distributions) tutorials show nesting in more detail.

## Can I combine discretised delays, such as a `DiscreteNonParametric`?

Yes, and exactly.
A `DiscreteNonParametric` is a finite set of atoms on any grid, so two of them combine into another finite set of atoms, enumerated once at construction and returned as a `DiscreteNonParametric` closed form:

```@example faq
delay = DiscreteNonParametric([0.0, 1.0, 2.0], [0.2, 0.3, 0.5])
weekly = DiscreteNonParametric([0.0, 3.5, 7.0], [0.5, 0.3, 0.2])
both = convolved(delay, weekly)

ConvolvedDistributions.evaluation_path(both), pdf(both, 4.5)
```

The grids need not match or be regular, and three or more atom sets fold pairwise.
As on a `DiscreteNonParametric` itself, `pdf` is an exact lookup: evaluate it at values formed the same way as the atoms (`x + y` for atoms `x` and `y`), since a value that differs by one ulp reads as zero mass.
The same holds for `difference`, `product`, and `ratio` of two atom sets.
An atom set next to a continuous component is a finite mixture of shifted (or scaled) copies of that component, again a closed form; next to an integer-lattice count such as a `Poisson` it evaluates on the exact mixed fold.
Note that `Distributions.value_support` still reports such a combination as `Continuous`, because the value-support type parameter is derived from the component types and an atom set's grid is a runtime value; consult [`is_exact`](@ref ConvolvedDistributions.is_exact) instead.

A discrete component that no exact route can take, for example a shifted count such as `Poisson(3.0) + 0.5` next to a `Gamma`, or a `ratio` of two counts, is refused at construction: quadrature integrates densities and cannot see point masses, so the alternative would be a density of zero returned silently.

## Why is the package called ConvolvedDistributions when it also has `difference` and `product`?

Every member is a convolution in the generalised sense: the distribution of `X op Y` for independent variables is the classical convolution for sums, the reflected convolution for differences, the Mellin convolution for products, and the corresponding generalised convolution for other operations (maxima).
The family supertype is [`AbstractConvolvedDistribution`](@ref ConvolvedDistributions.AbstractConvolvedDistribution) to match.

## When should I use `convolved` rather than `Distributions.convolve`?

`Distributions.convolve` only handles pairs with a closed-form result (for example `Normal` + `Normal`, or two `Gamma`s with equal scale) and errors on anything else.
`convolved` works for any pair of univariate distributions: it delegates to the closed form when one exists and falls back to AD-safe numeric quadrature otherwise.
It also takes more than two components, keeps exact analytic moments, and stays differentiable with respect to the component parameters.
If you only ever combine an analytic pair and want the closed-form type back directly, `Distributions.convolve` is fine; for anything else use `convolved`.

## Why does `quantile` need the Optimization extension?

There is no closed-form inverse CDF for a generic convolution or difference, so the quantile is found by numerically inverting `cdf` with a Nelder-Mead solve.
That solver stack is a deliberate weak dependency: `cdf`, `pdf`, `logpdf`, moments, sampling, and `truncated` scoring never need it, so the core package stays dependency-light.
Load both trigger packages to activate it:

```julia
using Optimization, OptimizationOptimJL

quantile(d, 0.5)
```

Loading the extension also enables `rand` on `truncated` wrappers of `Convolved`, `Difference`, `Product`, `Ratio`, and a `Continuous`-typed `Compound`, which routes through the base `quantile`; a `Discrete`-typed `Compound` has an exact lattice `quantile` in core and needs no extension for it.
`rand` on a bare `Convolved`, `Difference`, `Product`, `Ratio`, or `Compound` samples the components directly and needs no extension.

## What is the difference between `AnalyticalSolver` and `NumericSolver`?

Both constructors take a `method` keyword.
The default `AnalyticalSolver()` uses the closed form when `Distributions.convolve` applies to every component pair (for `difference`, when both components are `Normal`; for `product`, when both are `LogNormal`; for `ratio`, when both are zero-mean `Normal`, both `Gamma`, or both `Chisq`; for `compound`, when the summand is `Bernoulli` and the count `Poisson`, `Binomial`, `NegativeBinomial`, or `Geometric`) and falls back to Gauss-Legendre quadrature otherwise (for `compound`, to its exact recursion).
`NumericSolver()` forces the quadrature path (or, for `compound`, the exact recursion) even when a closed form exists.
Results agree to quadrature accuracy, so forcing the numeric path is mainly useful for testing, debugging, and comparing the two:

```@example faq
da = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
dn = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
cdf(da, 2.0), cdf(dn, 2.0)
```

Both constructors also accept a custom solver payload that the numeric path honours: a `NumericSolver(GaussLegendre(; n = 256))` (or `AnalyticalSolver(…)`) raises the nodal accuracy of the quadrature, and — once [`Integrals.jl`](https://github.com/SciML/Integrals.jl) is loaded — an Integrals.jl algorithm such as `NumericSolver(Integrals.QuadGKJL())` routes the integration window through `IntegralProblem`/`solve`. The same holds for [`difference`](@ref), [`product`](@ref), and [`ratio`](@ref), each of which accepts the same `method` payload.

## Do batched and scalar log densities agree?

Yes, to machine precision.
Evaluating `cdf`, `pdf`, or `logpdf` over a vector integrates every point over the same window the scalar path picks, on a composite quadrature grid whose panel nodes and integration-component density are shared across the batch (plus small per-point end corrections), which is what makes the batched path cheap.
Since the quantile-panelled quadrature landed ([issue #49](https://github.com/EpiAware/ConvolvedDistributions.jl/issues/49)) the widest measured batched-vs-scalar `logpdf` gap is below `4e-15`, for batches spanning 16-fold up to a thousand-fold point ranges and including heavy-tailed integration components.
Earlier versions shared one quadrature window across the whole batch and could drift from the scalar path by around `2e-3` in the tails of wide batches; the per-point-window construction ([issue #29](https://github.com/EpiAware/ConvolvedDistributions.jl/issues/29)) cut that to below `1e-8` (around `2e-5` at extreme spans), and the quantile panels removed the remaining span dependence.

## How does the timeseries form differ from the distribution form?

They do different jobs and have separate names.
The distribution form, `convolved(dists...)`, combines distributions into a single `Convolved` distribution (the sum of independent delays).
The timeseries form, `convolve_series(delay, series)` with `series` a numeric vector, convolves the series with a delay PMF on the unit lag grid.
With `series` the expected events at times `0, 1, ..., t` (say infections), the result is the expected downstream counts at the same times, the renewal-style observation layer.
The separate verb reflects the different return type: `convolved` always returns a distribution, `convolve_series` always returns a numeric series.

For a discrete delay the lag-`k` mass is just `pdf(delay, k)`, so the distribution is read straight off its own PMF:

```@example faq
t = 0:30
infections = 100 .* exp.(-((t .- 10.0) .^ 2) ./ 40.0)
convolve_series(Poisson(2.0), infections)
```

A `Convolved`/`Difference`/`Product` of integer-lattice discrete components is itself discrete (its value support is derived from its components, not hardcoded) and convolves directly the same way, reading its exact masses off the lattice fold:

```@example faq
discrete_total = convolved(NegativeBinomial(5, 0.5), Poisson(2.0))
convolve_series(discrete_total, infections)
```

A continuous delay has no mass on the integer grid until it is discretised, so it matches no `convolve_series` method here — a `MethodError`, not a design gate.
For a continuous delay, use [CensoredDistributions.jl](https://github.com/EpiAware/CensoredDistributions.jl) to build the PMF (it owns primary and interval censoring), then convolve the resulting PMF with `convolve_series`.
`convolve_series(pmf, series)` takes any already-discretised PMF vector and only convolves, with the masses used exactly as given:

```@example faq
maxlag = length(infections) - 1
masses = pdf.(NegativeBinomial(5, 0.5), 0:maxlag)
convolve_series(masses, infections)
```

```@example faq
sum(masses)
```

A plain vector always reads as the unit grid; a `DiscreteNonParametric` carries its own, coarser one.

## Can the delay change over the series?

Yes: pass one delay per time point — a vector of delays, a matrix of masses with lags down columns, or a ragged vector of mass vectors — or, when the delay changes less often than the series, `delay => run length` pairs.
Name which time the delay belongs to with `indexed_by`, `:primary` (the default) or `:secondary`.
[`convolve_series`](@ref) documents both readings.

```@example faq
delays = [Poisson(λ) for λ in range(3.0, 1.0; length = length(infections))]
convolve_series(delays, infections)
```

The elements can be of any, and of mixed, types: each delay's masses come from its own single-delay method, via [`ConvolvedDistributions.delay_masses`](@ref).

## Can I use this with automatic differentiation?

Yes.
The `cdf`, `pdf`, and `logpdf` paths are AD-safe by construction: the quadrature uses fixed nodes, the integration window is shielded from the tape, and the gamma CDF carries analytic derivative rules (supplied by [EpiAwareADTools.jl](https://github.com/EpiAware/EpiAwareADTools.jl), which also hosts the `cdf_ad_safe` hook family wrapper packages extend).
Gradients with respect to the component parameters are tested on ForwardDiff, ReverseDiff, Enzyme (forward and reverse), and Mooncake (forward and reverse) on every CI run.
The per-backend badges in the [README](https://github.com/EpiAware/ConvolvedDistributions.jl#readme) track their status.
Note that `quantile` (via the Optimization extension) is a numeric root-find and is not intended to sit on an AD path.

## How does this relate to CensoredDistributions.jl and ComposedDistributions.jl?

ConvolvedDistributions.jl is the raw-distribution convolution layer of the EpiAware distribution-operations stack, ported from the corresponding machinery in [CensoredDistributions.jl](https://github.com/EpiAware/CensoredDistributions.jl).
It operates on plain `Distributions.jl` univariate distributions and knows nothing about censoring; CensoredDistributions.jl owns primary and interval censoring.
[ComposedDistributions.jl](https://github.com/EpiAware/ComposedDistributions.jl) composes these operations into chains and re-exports this package's public surface, so in a composed model you usually reach the convolution through it rather than directly.

## How can I run the tutorial notebooks?

The tutorials (for example `docs/src/getting-started/tutorials/convolving-distributions.md`) are built from Literate.jl scripts.
You have two options:

**Option 1: Copy and paste (easiest)**
- Copy code blocks from the online tutorials
- Paste into your Julia REPL or script

**Option 2: Run the tutorial scripts directly**
1. Clone the repository: `git clone https://github.com/EpiAware/ConvolvedDistributions.jl.git`
2. Start Julia in the docs environment: `julia --project=docs`
3. `include` the tutorial's `.jl` source from `docs/src/getting-started/tutorials/`

The tutorial `.jl` files are plain Julia scripts that can be run top-to-bottom in the REPL.

## I get "Package not found" errors

Make sure you are in the right environment; the registered release installs with `Pkg.add("ConvolvedDistributions")`, and the development version by URL:

```julia
using Pkg
Pkg.activate(".")           # Activate current directory
Pkg.instantiate()           # Install dependencies
Pkg.add(url = "https://github.com/EpiAware/ConvolvedDistributions.jl")
```

## How do I cite ConvolvedDistributions?

See the citation section of the [README](https://github.com/EpiAware/ConvolvedDistributions.jl#supporting-and-citing).

## I want to contribute to development

See the [Contributing guide](@ref contributing) and [Developer FAQ](@ref developer-faq) for development-specific questions and guidelines.

## Getting help

Still have questions?

- **Usage questions**: the [Julia Discourse](https://discourse.julialang.org/)
  (the SciML or usage categories) or the
  [epinowcast community forum](https://community.epinowcast.org), our home
  for epidemiological modelling questions
- **Bug reports and feature requests**: [GitHub Issues](https://github.com/EpiAware/ConvolvedDistributions.jl/issues)
