# Getting started

`ConvolvedDistributions` builds the distribution of a sum (`X + Y`, a convolution), a signed gap (`X - Y`), a product (`X * Y`), a ratio (`X / Y`), or a random sum (`X_1 + ... + X_N`). The variables are independent and can follow any `Distributions.jl` univariate distributions. Closed forms are used where they exist and an AD-safe Gauss-Legendre quadrature everywhere else, so the results can be scored, truncated, and differentiated inside a fitting loop. This page walks through the main entry points; the [Public API](/lib/public#public-api) has the full interface.

See [Installation](/how-to/installation#installation) for how to install the package.

## Convolving distributions

`convolved` returns the distribution of the sum of independent components. For pairs with a known closed form (`Normal` + `Normal`, equal-scale `Gamma`, equal-rate `Exponential`) it delegates to the analytic result; any other pair uses the numeric quadrature fallback.

```julia
using ConvolvedDistributions, Distributions

# An incubation period plus a reporting delay, say.
d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))

cdf(d, 5.0)
```

```ansi
0.8051810060082844
```

Densities and moments work the same way; the mean and variance are exact component sums, not quadrature results.

```julia
pdf(d, 5.0), mean(d), var(d)
```

```ansi
(0.13671207573887373, 3.7860384307500734, 2.553488101144678)
```

More than two components can be passed as varargs, a tuple, or a vector.

```julia
d3 = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4),
    Exponential(2.0))
mean(d3)
```

```ansi
5.786038430750073
```

## Composing convolutions

The result of `convolved` is itself a `UnivariateDistribution`, so it can be a component of another call. Here `d` (the incubation plus reporting delay from above) is convolved with a further processing delay, and the nested distribution matches the flat three-component one.

```julia
total = convolved(d, Exponential(2.0))
mean(total), mean(d3), cdf(total, 8.0), cdf(d3, 8.0)
```

```ansi
(5.786038430750073, 5.786038430750073, 0.8304533965911672, 0.8304533965911672)
```

Nesting is how a multi-stage delay built in one part of a model is reused in another without unpacking its components. The [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions) tutorial plots a nested convolution against its flat equivalent.

Evaluating `cdf` or `pdf` over a vector of points shares one quadrature window solve across the batch, which is much cheaper than mapping the scalar call.

```julia
cdf(d, [1.0, 2.5, 5.0, 10.0])
```

```ansi
4-element Vector{Float64}:
 0.001816868167571861
 0.21402716540748604
 0.8051810060082844
 0.9966058316148315
```

## Differences

`difference` is the dual of the sum: the distribution of `Z = X - Y` for independent `X` and `Y`, with support on both sides of zero. `Normal` - `Normal` uses the closed form; everything else uses the numeric cross-correlation path.

```julia
z = difference(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
cdf(z, 0.0)
```

```ansi
0.2683441902952708
```

A symmetric difference is centred on zero:

```julia
zs = difference(Normal(1.0, 1.0), Normal(1.0, 1.0))
mean(zs), cdf(zs, 0.0)
```

```ansi
(0.0, 0.5)
```

Either side can itself be a `Convolved`, so the signed gap between a multi-stage delay and a single delay is one call. Here `cdf(gap, 0.0)` is the probability that the two-stage delay `d` is shorter than the single delay.

```julia
gap = difference(d, Gamma(2.5, 1.0))
mean(gap), cdf(gap, 0.0)
```

```ansi
(1.2860384307500734, 0.2586173450531951)
```

## Products

`product` builds the multiplicative member: the distribution of `Z = X * Y` for independent `X` and `Y`, as when a delay is stretched by an independent multiplicative factor. `LogNormal` * `LogNormal` uses the closed form (the log-parameters add); everything else uses the numeric Mellin quadrature. Both components must have non-negative support; sign-crossing supports throw an error and are future work.

```julia
w = product(Gamma(3.0, 1.0), LogNormal(0.0, 0.3))
mean(w), cdf(w, 3.0)
```

```ansi
(3.1380835797261506, 0.5754383333307876)
```

The mean and variance are the exact independent-product moments, and a `Convolved` (or another combination) can itself be a component, so a multi-stage delay scaled by a factor is one call.

```julia
scaled = product(d, LogNormal(0.0, 0.2))
mean(scaled), mean(d)
```

```ansi
(3.8625214804440207, 3.7860384307500734)
```

## Ratios

The function `ratio` builds the quotient member, the distribution of `Z = X / Y` for independent `X` and `Y`. Examples are a rate, a proportion, or a normalised measurement formed from two independent uncertain quantities. The pair `Normal(0, σx)` / `Normal(0, σy)` uses the closed form, a `Cauchy`. The pairs `Gamma` / `Gamma` and `Chisq` / `Chisq` also have closed forms. Everything else uses the numeric branch-split quadrature. Unlike `product`, either component may have two-sided support — the denominator only needs to avoid probability mass at zero.

```julia
r = ratio(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
mean(r), cdf(r, 2.0)
```

```ansi
(3.0, 0.5925925925925926)
```

The sign-crossing headline pair — a `Ratio` of two zero-mean `Normal`s — matches its `Cauchy` closed form exactly, including when the numerator or denominator itself straddles zero.

```julia
rc = ratio(Normal(0.0, 2.0), Normal(0.0, 0.5))
cdf(rc, 0.0), cdf(Cauchy(0.0, 4.0), 0.0)
```

```ansi
(0.5, 0.5)
```

`mean`/`var`/`std` throw unless an analytic pair applies: `E[X / Y] = E[X] E[1/Y]` needs an inverse moment of the denominator, which this package does not compute and which need not exist.

A `Ratio` can itself be a component of another combination only when both its numerator and its denominator are non-negative. Outside that regime the ratio's tails are Cauchy-like, so nesting it throws rather than silently narrowing the outer window (see the [FAQ](/how-to/faq#faq)).

## Random sums

The function `compound` builds the random-length member, the distribution of `Z = X_1 + ... + X_N`. It takes a count `N` on the non-negative integers and i.i.d. non-negative summands `X_i` independent of it. One example is a Poisson number of clusters that each contribute a Poisson number of cases. Another is a random number of claims that each have a `Gamma` size. Nothing here is quadrature. A lattice summand is evaluated by the exact Panjer recursion, or a direct mixture for a count outside the `(a, b, 0)` class. A continuous summand must belong to a family with a `convolve_power` closed form (`Gamma`, `Exponential`), whose n-fold sums are mixed exactly.

```julia
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), pdf(c, 4), ConvolvedDistributions.is_exact(c)
```

```ansi
(6.0, 0.09906118287572671, true)
```

The Bernoulli-thinning identities are the closed forms: a `Bernoulli(q)` summand thins a `Poisson(λ)` count to `Poisson(λ q)` (and `Binomial`, `NegativeBinomial`, `Geometric` counts to their own thinned forms).

```julia
ct = compound(Poisson(2.0), Bernoulli(0.3))
ConvolvedDistributions.evaluation_path(ct), pdf(ct, 1) == pdf(Poisson(0.6), 1)
```

```ansi
(:analytic, true)
```

A continuous summand under a count with mass at zero gives a mixed law with a point mass `P(N = 0)` at zero; the CDF carries it and, by convention, `pdf(d, 0)` returns it (see the [`Compound`](/lib/public#ConvolvedDistributions.Compound) docstring).

```julia
cg = compound(Poisson(3.0), Gamma(2.0, 1.0))
cdf(cg, 0.0), pdf(cg, 0.0), pdf(Poisson(3.0), 0)
```

```ansi
(0.049787068367863944, 0.049787068367863944, 0.049787068367863944)
```

The functions `mean` and `var` are exact by the laws of total expectation and variance. A `Discrete`-typed compound nests in another combination's exact lattice fold. A continuous one carrying the atom cannot be a component of another combination's quadrature (see the [FAQ](/how-to/faq#faq)).

## Convolving a timeseries

`ConvolvedDistributions.jl` operates on probability distributions (`convolved`, `difference`, `product`, `ratio`) rather than numeric series. To convolve a numeric timeseries with a discrete delay kernel or time-varying delays, use [`ComposableRecurrences.jl`](https://github.com/EpiAware/ComposableRecurrences.jl) (`Convolution` / `Recurrence`) together with [`CensoredDistributions.jl`](https://github.com/EpiAware/CensoredDistributions.jl) for discretising continuous delays (`interval_censored` / `double_interval_censored`).

## Choosing the solver

Both constructors take a `method` keyword. The default `AnalyticalSolver()` uses the closed form when one exists and falls back to quadrature; `NumericSolver()` forces the quadrature path, which is mainly useful for testing and for comparing the two.

```julia
da = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0))
dn = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
cdf(da, 2.0), cdf(dn, 2.0)
```

```ansi
(0.6726395769907114, 0.6726395669907115)
```

## Truncation and scoring

`Convolved`, `Difference`, `Product`, and `Ratio` compose with `Distributions.truncated`, so right-truncated (or doubly truncated) scoring works out of the box. This is the usual pattern for fitting delay data observed up to a cut-off.

```julia
td = truncated(d, 0.0, 8.0)
logpdf(td, 5.0)
```

```ansi
-1.970917408577644
```

`Distributions.censored` composes the same way, clamping rather than renormalising: the kept region's density is unchanged and the trimmed tails become point masses at the bounds. This package adds no censoring machinery of its own — that stays [CensoredDistributions.jl](https://github.com/EpiAware/CensoredDistributions.jl)'s job — but the generic wrapper works out of the box because `Convolved`, `Difference`, `Product`, and `Ratio` implement the standard `UnivariateDistribution` interface.

```julia
cd = censored(d, 0.0, 8.0)
logpdf(cd, 5.0)
```

```ansi
-1.9898782016345686
```

## Quantiles and sampling truncated distributions

There is no closed-form inverse CDF for a generic convolution, so `quantile` lives in an extension that is loaded when both Optimization.jl and OptimizationOptimJL.jl are present. It finds the quantile by a Nelder-Mead inversion of `cdf`. Loading it also enables `rand` on `truncated` wrappers, which routes through the base `quantile`.

```julia
using Optimization, OptimizationOptimJL

quantile(d, 0.5)     # median by inverse-CDF root-find
```

```ansi
3.5052758163850393
```

```julia
length(rand(truncated(d, 0.0, 8.0), 100))
```

```ansi
100
```

Nothing else on this page needs the extension. `rand` on a bare `Convolved`, `Difference`, `Product`, or `Ratio` samples the components directly.

## Gradients

The `cdf`, `pdf`, and `logpdf` paths are AD-safe by construction. The quadrature uses fixed nodes, the window clamp is shielded from the tape, and the gamma CDF carries analytic derivative rules (supplied by [EpiAwareADTools.jl](https://github.com/EpiAware/EpiAwareADTools.jl)). Gradients with respect to the component parameters are tested on ForwardDiff, ReverseDiff, Enzyme (forward and reverse), and Mooncake (forward and reverse) on every CI run; the per-backend badges in the [README](https://github.com/EpiAware/ConvolvedDistributions.jl#readme) track their status.

## Learning more
- [Installation](/how-to/installation#installation) covers installing by URL and the optional quantile extension. For setting up Julia itself, see the [EpiAware site](https://epiaware.org/).

- Common questions (solver choice, timeseries convolutions, the extension, AD support) are answered in the [FAQ](/how-to/faq#faq).

- The full interface is in the [Public API](/lib/public#public-api).

- The internal quadrature (`integrate`, `gl_integrate`, `GaussLegendre`) is documented in the [Internal API](../lib/internals.md). An Integrals.jl backend is available as an extension.

- The packages ConvolvedDistributions works alongside are listed under [Related packages](../index.md) on the home page.

- To contribute or add a new member of the combination family, start from the [developer documentation](/developer/index#developer), the [Contributing guide](/developer/contributing#developer-contributing), and [Adding a new combination](/developer/extending#extending).

- Report a bug in a [GitHub issue](https://github.com/EpiAware/ConvolvedDistributions.jl/issues).

- Ask a usage question on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org).
