# Frequently asked questions

This page answers common questions about ConvolvedDistributions.jl. If your question is not answered here, ask on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org).

## How do I build a convolved, difference, product, ratio, or compound distribution?

Each constructor takes distributions and returns a distribution. The examples below also use Distributions.

```julia
using ConvolvedDistributions, Distributions

d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
z = difference(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
w = product(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
r = ratio(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))

cdf(d, 5.0), cdf(z, 0.0), cdf(w, 5.0), cdf(r, 5.0)
```

```ansi
(0.8051810049861264, 0.2683442002951468, 0.5794401950615002, 0.9564615342619462)
```

The function `convolved` accepts two or more components as varargs, a tuple, or a vector. The function `product` requires both components to have non-negative support. The function `ratio` requires only that the denominator carry no probability mass at zero, and either component may otherwise be two-sided. The function `compound` builds the random sum `X_1 + ... + X_N` from a count law on the non-negative integers and a non-negative summand law. It evaluates the sum exactly, with the Panjer recursion for a lattice summand and a mixture of `convolve_power` closed forms for a `Gamma` or `Exponential` summand. A continuous summand outside those families is rejected rather than approximated.

```julia
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), pdf(c, 4)
```

```ansi
(6.0, 0.09906118287572671)
```

## Can I nest combinations?

Yes. The results are `UnivariateDistribution`s, so the combinations nest across sums, differences, and products. A `Convolved` can itself be a component of another `convolved` call, one side of a `difference`, or a factor in a `product` when it has non-negative support. A nested convolution is the same distribution as passing every component to one call:

```julia
nested = convolved(d, Exponential(2.0))
gap = difference(d, Gamma(2.5, 1.0))

cdf(nested, 8.0), cdf(gap, 0.0)
```

```ansi
(0.8304533957116742, 0.25861734454579627)
```

A [`Ratio`](/lib/public#ConvolvedDistributions.Ratio) nests only when both its parts are non-negative. A [`Compound`](/lib/public#ConvolvedDistributions.Compound) of continuous values nests only when its count cannot be zero. Otherwise nesting gives an error, and the docstrings say why.

The [Getting started](/tutorials/index#getting-started) walkthrough and the [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions), [The difference of two delays](/tutorials/difference-distributions#difference-distributions), [The product of two delays](/tutorials/product-distributions#product-distributions), and [Compound distributions](/tutorials/compound-distributions#compound-distributions) tutorials show nesting in more detail.

## Can I combine discretised delays, such as a `DiscreteNonParametric`?

Yes, and exactly. A `DiscreteNonParametric` is a finite set of atoms on any grid, so two of them combine into another finite set of atoms, enumerated once at construction and returned as a `DiscreteNonParametric` closed form:

```julia
delay = DiscreteNonParametric([0.0, 1.0, 2.0], [0.2, 0.3, 0.5])
weekly = DiscreteNonParametric([0.0, 3.5, 7.0], [0.5, 0.3, 0.2])
both = convolved(delay, weekly)

ConvolvedDistributions.evaluation_path(both), pdf(both, 4.5)
```

```ansi
(:analytic, 0.09)
```

The grids need not match or be regular, and three or more atom sets fold pairwise. Rounding is allowed for, so `pdf` finds the mass at `0.3` of an atom that was added up as `0.1 + 0.2`. The same holds for `difference`, `product`, and `ratio` of two atom sets. An atom set next to a continuous component is a finite mixture of shifted (or scaled) copies of that component, again a closed form; next to an integer-lattice count such as a `Poisson` it evaluates on the exact mixed fold. `Distributions.value_support` calls such a combination `Continuous`, so ask [`is_exact`](/lib/public#ConvolvedDistributions.is_exact) instead.

A discrete component that no exact route can take is refused at construction. Examples are a shifted count such as `Poisson(3.0) + 0.5` next to a `Gamma`, or a `ratio` of two counts. Quadrature integrates densities and cannot see point masses, so the alternative would be a density of zero returned silently.

A delay clamped with `Distributions.censored` has point masses too, at its bounds, and so has a mixture with such a part. Each of these is added as a term of its own beside the integral. A sum of two such delays works on its own and with more delays added, but is refused inside a `difference`, `product` or `ratio`.

## Why is the package called ConvolvedDistributions when it also has `difference` and `product`?

Every member is a convolution in the generalised sense. The distribution of `X op Y` for independent variables is the classical convolution for sums and the reflected convolution for differences. It is the Mellin convolution for products, and the corresponding generalised convolution for other operations such as maxima. The family supertype is [`AbstractConvolvedDistribution`](/lib/public#ConvolvedDistributions.AbstractConvolvedDistribution) to match.

## When should I use `convolved` rather than `Distributions.convolve`?

The function `Distributions.convolve` only handles pairs with a closed-form result, for example `Normal` + `Normal`, or two `Gamma`s with equal scale. It errors on anything else. The function `convolved` works for any pair of univariate distributions. It delegates to the closed form when one exists and falls back to AD-safe numeric quadrature otherwise. It also takes more than two components, keeps exact analytic moments, and stays differentiable with respect to the component parameters. If you only ever combine an analytic pair and want the closed-form type back directly, `Distributions.convolve` is fine; for anything else use `convolved`.

## How is `quantile` computed?

There is no closed-form inverse CDF for a generic convolution or difference, so `quantile` brackets the `cdf` and solves for the level. It needs no extra package, and `rand` on a `truncated` wrapper routes through it. A `Discrete`-typed combination has an integer `quantile`. Calling `rand` on a bare `Convolved`, `Difference`, `Product`, `Ratio`, or `Compound` samples the components directly. To invert the `cdf` of your own distribution the same way, call [`ConvolvedDistributions.cdf_bracket_quantile`](/lib/public#ConvolvedDistributions.cdf_bracket_quantile).

## What is the difference between `AnalyticalSolver` and `NumericSolver`?

Each constructor takes a `method` keyword. The default, [`AnalyticalSolver`](/lib/public#ConvolvedDistributions.AnalyticalSolver), uses a closed form where there is one:
- for a sum, where `Distributions.convolve` has one for a pair of the parts, for many delays beside a `Uniform` window, and beside a `DiscreteNonParametric`

- for a `difference` of two `Normal`s, and for a `product` of two `LogNormal`s

- for a `ratio` of two `Normal`s with mean zero, two `Gamma`s or two `Chisq`s

- for a `compound` of `Bernoulli` values, where the count is `Poisson`, `Binomial`, `NegativeBinomial` or `Geometric`

Anything else is integrated by Gauss-Legendre quadrature, or found by an exact sum where a part is a count. A smooth sum of three or more delays may use [`FourierSolver`](/lib/public#ConvolvedDistributions.FourierSolver) instead, where that is faster.

[`NumericSolver`](/lib/public#ConvolvedDistributions.NumericSolver) skips the closed forms. The default quadrature is within about `1e-6` in a CDF or a density, so this is mainly useful for testing and for comparing the two. [`ConvolvedDistributions.evaluation_path`](/lib/public#ConvolvedDistributions.evaluation_path) says which way a distribution is computed.

A solver also takes a quadrature rule. `NumericSolver(ConvolvedDistributions.GaussLegendre(; n = 256))`, or the same in an `AnalyticalSolver`, uses more nodes. Once [`Integrals.jl`](https://github.com/SciML/Integrals.jl) is loaded, an Integrals.jl algorithm such as `NumericSolver(Integrals.QuadGKJL())` routes the integration window through `IntegralProblem`/`solve`. For `QuadGKJL` on a finite window the adaptive pass only chooses the segment edges, and a fixed-node rule integrates each segment, so every AD backend differentiates it.

## Do batched and scalar log densities agree?

Yes, to machine precision. Evaluating `cdf`, `pdf`, or `logpdf` over a vector integrates each point as the scalar method does. The batch is cheaper because the components' quantiles, which place the quadrature panels, are found once.

## How do I convolve a numeric timeseries?

`ConvolvedDistributions.jl` combines random variables into distributions (`convolved`, `difference`, `product`, `ratio`), rather than convolving numeric vectors. For timeseries convolution and time-varying delays, use [`ComposableRecurrences.jl`](https://github.com/EpiAware/ComposableRecurrences.jl) (`Convolution` and `Recurrence`) together with [`CensoredDistributions.jl`](https://github.com/EpiAware/CensoredDistributions.jl) (`interval_censored` and `double_interval_censored`) when discretising continuous delay distributions onto a discrete lag grid.

## Can I use this with automatic differentiation?

Yes. The `cdf`, `pdf`, `logpdf` and `quantile` paths are AD-safe by construction. The quadrature uses fixed nodes, the integration window is shielded from the tape, and the gamma CDF carries analytic derivative rules. Those rules come from [EpiAwareADTools.jl](https://github.com/EpiAware/EpiAwareADTools.jl), which also hosts the `cdf_ad_safe` hook family that wrapper packages extend. Gradients with respect to the component parameters are tested on ForwardDiff, ReverseDiff, Enzyme (forward and reverse), and Mooncake (forward and reverse) on every CI run. The per-backend badges in the [README](https://github.com/EpiAware/ConvolvedDistributions.jl#readme) track their status. A `quantile` with no closed form is found by a search, and its gradient comes from the `cdf` and density at the answer. The quantile of a sum of counts is an integer, so its gradient is zero.

## Can I shorten precompilation?

Yes. Precompilation runs a few densities, and a gradient if Enzyme or Mooncake is installed, so that the first ones in each session are quicker. Continuous integration, which installs the package afresh and may use little of it, can do without. Put this in a `LocalPreferences.toml` file beside the `Project.toml` of your environment:

```toml
[ConvolvedDistributions]
precompile_workload = false
```

## How does this relate to CensoredDistributions.jl and ComposedDistributions.jl?

This package combines plain `Distributions.jl` distributions and knows nothing about censoring. [CensoredDistributions.jl](https://github.com/EpiAware/CensoredDistributions.jl) uses it for event times that are only known to the day or to a range. [ComposedDistributions.jl](https://github.com/EpiAware/ComposedDistributions.jl) uses it to add up the delays along a chain of events. Load this package too if you call `convolved` yourself.

## How can I run the tutorial notebooks?

The tutorials (for example `docs/src/tutorials/convolving-distributions.md`) are built from Literate.jl scripts. You have two options:

**Option 1: Copy and paste (easiest)**
- Copy code blocks from the online tutorials

- Paste into your Julia REPL or script

**Option 2: Run the tutorial scripts directly**
1. Install the packages named at the top of the tutorial

2. Download its `.jl` script from the [tutorials folder](https://github.com/EpiAware/ConvolvedDistributions.jl/tree/main/docs/src/tutorials)

3. `include` the script

The tutorial `.jl` files are plain Julia scripts that can be run top-to-bottom in the REPL.

## I get "Package not found" errors

Make sure you are in the right environment, then follow the [Installation](/how-to/installation#installation) page. For a development checkout, see the [Developer FAQ](/developer/faq#developer-faq).

## How do I cite ConvolvedDistributions?

See the citation section of the [README](https://github.com/EpiAware/ConvolvedDistributions.jl#how-to-cite).

## I want to contribute to development

See the [Contributing guide](/developer/contributing#developer-contributing) and [Developer FAQ](/developer/faq#developer-faq) for development-specific questions and guidelines.

## Getting help

Still have questions?
- **Usage questions**: the [Julia Discourse](https://discourse.julialang.org/) (the SciML or usage categories) or the [epinowcast community forum](https://community.epinowcast.org), our home for epidemiological modelling questions

- **Bug reports and feature requests**: [GitHub Issues](https://github.com/EpiAware/ConvolvedDistributions.jl/issues)
