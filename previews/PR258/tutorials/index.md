# Getting started

`ConvolvedDistributions` builds the distribution of a sum (`X + Y`, a convolution), a signed gap (`X - Y`), a product (`X * Y`), a ratio (`X / Y`), or a random sum (`X_1 + ... + X_N`). The variables are independent and can follow any `Distributions.jl` univariate distributions. An exact formula is used where one exists and numerical integration everywhere else. The result can be truncated, scored and differentiated, so it can be used in a model fit. This page walks through the main entry points; the [Public API](/lib/public#public-api) has the full interface.

See [Installation](/how-to/installation#installation) for how to install the package. The examples below also use Distributions.

## Convolving distributions

`convolved` returns the distribution of the sum of independent components. For pairs with a known closed form (`Normal` + `Normal`, equal-scale `Gamma`, equal-rate `Exponential`) it gives the exact result; any other pair is integrated numerically.

```julia
using ConvolvedDistributions, Distributions

# An incubation period plus a reporting delay, say.
d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))

cdf(d, 5.0)
```

```ansi
0.8051810049861264
```

Densities and moments work the same way, and the mean, variance, skewness and kurtosis are exact.

```julia
pdf(d, 5.0), mean(d), var(d), skewness(d), kurtosis(d)
```

```ansi
(0.13671207569377775, 3.7860384307500734, 2.553488101144678, 1.1137033416607076, 1.9935737641193416)
```

More than two components can be listed one by one, or given as a tuple or a vector.

```julia
d3 = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4),
    Exponential(2.0))
mean(d3)
```

```ansi
5.786038430750073
```

Add a fixed delay with `+`, or give it as a `Dirac` among the delays. A whole number after a single distribution means something else: that many independent copies of it, added up.

```julia
fixed = d + 2.0
twice = convolved(Gamma(2.0, 1.0), 2)
mean(d), mean(fixed), mean(twice)
```

```ansi
(3.7860384307500734, 5.786038430750073, 4.0)
```

## Composing convolutions

The result of `convolved` is itself a `UnivariateDistribution`, so it can be a component of another call. Here `d` (the incubation plus reporting delay from above) is convolved with a further processing delay, which gives the same distribution as `d3`.

```julia
total = convolved(d, Exponential(2.0))
mean(total), cdf(total, 8.0)
```

```ansi
(5.786038430750073, 0.8304533957116742)
```

Nesting is how a multi-stage delay built in one part of a model is reused in another without unpacking its components. The [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions) tutorial plots the delay before and after the extra stage.

Passing a vector of points to `cdf` or `pdf` gives the same values as one call for each point, and takes less time.

```julia
cdf(d, [1.0, 2.5, 5.0, 10.0])
```

```ansi
4-element Vector{Float64}:
 0.0018168681675718769
 0.21402716470867109
 0.8051810049861264
 0.996605831615515
```

## Differences

`difference` gives the distribution of `Z = X - Y` for independent `X` and `Y`, with support on both sides of zero. `Normal` - `Normal` uses the closed form; everything else is integrated numerically.

```julia
z = difference(Gamma(3.0, 1.0), LogNormal(0.5, 0.4))
cdf(z, 0.0)
```

```ansi
0.2683442002951468
```

Either side can itself be a `Convolved`, so the signed gap between a multi-stage delay and a single delay is one call. Here `cdf(gap, 0.0)` is the probability that the two-stage delay `d` is shorter than the single delay.

```julia
gap = difference(d, Gamma(2.5, 1.0))
mean(gap), cdf(gap, 0.0)
```

```ansi
(1.2860384307500734, 0.25861734454579627)
```

## Products

`product` gives the distribution of `Z = X * Y` for independent `X` and `Y`, as when a delay is stretched by an independent multiplicative factor. `LogNormal` * `LogNormal` uses the closed form (the log-parameters add); everything else is integrated numerically. Both components must have non-negative support.

```julia
w = product(Gamma(3.0, 1.0), LogNormal(0.0, 0.3))
mean(w), cdf(w, 3.0)
```

```ansi
(3.1380835797261506, 0.5754383334984648)
```

The mean and variance are the exact independent-product moments, and a `Convolved` (or another combination) can itself be a component, so a multi-stage delay scaled by a factor is one call.

```julia
scaled = product(d, LogNormal(0.0, 0.2))
mean(scaled), cdf(scaled, 5.0)
```

```ansi
(3.8625214804440207, 0.7812910907389468)
```

## Ratios

The function `ratio` gives the distribution of `Z = X / Y` for independent `X` and `Y`. Examples are a rate, a proportion, or a normalised measurement formed from two independent uncertain quantities. The pair `Normal(0, σx)` / `Normal(0, σy)` uses the closed form, a `Cauchy`. The pairs `Gamma` / `Gamma` and `Chisq` / `Chisq` also have closed forms. Everything else is integrated numerically. Unlike `product`, either component may reach below zero; the denominator only needs to have no probability mass at zero.

```julia
r = ratio(Gamma(3.0, 1.0), Gamma(2.0, 1.0))
mean(r), cdf(r, 2.0)
```

```ansi
(3.0, 0.5925925925925926)
```

`mean`, `var`, `skewness` and `kurtosis` throw unless an analytic pair applies: `E[X / Y] = E[X] E[1/Y]` needs an inverse moment of the denominator, which this package does not compute and which need not exist.

A `Ratio` can be a component of another combination when both its parts are non-negative (see [`Ratio`](/lib/public#ConvolvedDistributions.Ratio)).

## Random sums

The function `compound` gives the distribution of `Z = X_1 + ... + X_N`. It takes a count `N` on the non-negative integers and non-negative values `X_i`, all independent and from one distribution. One example is a Poisson number of clusters that each contribute a Poisson number of cases. Another is a random number of claims that each have a `Gamma` size. The result is exact, with no numerical integration. Values that are counts can come from any distribution. Continuous values need a formula for the sum of a fixed number of them, as `Gamma` and `Exponential` have.

```julia
c = compound(Poisson(3.0), Poisson(2.0))
mean(c), pdf(c, 4)
```

```ansi
(6.0, 0.09906118287572671)
```

The Bernoulli-thinning identities are the closed forms: a `Bernoulli(q)` summand thins a `Poisson(λ)` count to `Poisson(λ q)` (and `Binomial`, `NegativeBinomial`, `Geometric` counts to their own thinned forms).

```julia
ct = compound(Poisson(2.0), Bernoulli(0.3))
pdf(ct, 1)
```

```ansi
0.3292869816564159
```

A continuous summand under a count with mass at zero gives a mixed law with a point mass `P(N = 0)` at zero; the CDF carries it and, by convention, `pdf(d, 0)` returns it (see the [`Compound`](/lib/public#ConvolvedDistributions.Compound) docstring).

```julia
cg = compound(Poisson(3.0), Gamma(2.0, 1.0))
pdf(cg, 0.0)
```

```ansi
0.049787068367863944
```

The functions `mean` and `var` are exact by the laws of total expectation and variance. A compound can be a component of another combination, unless it has such a point mass at zero (see [`Compound`](/lib/public#ConvolvedDistributions.Compound)).

## Counts whose mean varies

The function `mixed` gives the distribution of a count, or of any other quantity, when one of its parameters varies. Here the number of contacts a case has is Poisson, with a mean that differs between cases.

```julia
contacts = mixed(Poisson, LogNormal(1.0, 0.8))
mean(contacts), var(contacts), pdf(contacts, 0)
```

```ansi
(3.7434213772608627, 16.305990469401213, 0.13302456887469086)
```

The variance is larger than the mean, as it is for overdispersed data.

## Outbreak sizes

The function `chain_size` gives the total number of cases that follow from one case, from the distribution of the number each case infects. Here each case infects 0.8 others on average, and most infect no one.

```julia
using ConvolvedDistributions: chain_size

outbreak = chain_size(NegativeBinomial(0.3, 0.3 / (0.3 + 0.8)))
mean(outbreak), pdf(outbreak, 1), ccdf(outbreak, 20)
```

```ansi
(5.000000000000001, 0.6772025283201377, 0.045281713219638475)
```

The three numbers are the mean size, the chance that the first case infects no one, and the chance of more than 20 cases. Set `seeds` to start from more than one case.

## Convolving a timeseries

This package combines distributions, not numeric series. For a numeric timeseries, see [How do I convolve a numeric timeseries?](/how-to/faq#faq-timeseries).

## Choosing the solver

Each constructor takes a `method` keyword. The default `AnalyticalSolver()` uses the closed form when one exists and falls back to quadrature; `NumericSolver()` always uses quadrature.

```julia
dn = convolved(Normal(0.0, 1.0), Normal(1.0, 2.0);
    method = NumericSolver())
cdf(dn, 2.0)
```

```ansi
0.6726395769897586
```

## Truncation and scoring

`Convolved`, `Difference`, `Product`, and `Ratio` compose with `Distributions.truncated`, so right-truncated (or doubly truncated) scoring works out of the box. This is the usual pattern for fitting delay data observed up to a cut-off.

```julia
td = truncated(d, 0.0, 8.0)
logpdf(td, 5.0)
```

```ansi
-1.9709174089116988
```

A truncated delay can be a part of a sum too, and the mean, variance, skewness and kurtosis work for both.

```julia
seen = convolved(Gamma(2.0, 1.0), truncated(LogNormal(0.5, 0.4); upper = 4.0))
mean(td), mean(seen), skewness(seen)
```

```ansi
(3.6830269978630814, 3.747389197223899, 1.107168995442105)
```

`Distributions.censored` composes the same way, clamping rather than renormalising: the kept region's density is unchanged and the trimmed tails become point masses at the bounds. This package adds no censoring machinery of its own — that stays [CensoredDistributions.jl](https://github.com/EpiAware/CensoredDistributions.jl)'s job — but the generic wrapper works out of the box because `Convolved`, `Difference`, `Product`, and `Ratio` implement the standard `UnivariateDistribution` interface.

```julia
cd = censored(d, 0.0, 8.0)
logpdf(cd, 5.0)
```

```ansi
-1.9898782019644297
```

## Quantiles and sampling truncated distributions

The `quantile` of a convolution needs no extra package, and sampling a `truncated` wrapper routes through it. See [How is `quantile` computed?](/how-to/faq#faq-quantile) for how it is found.

```julia
quantile(d, 0.5)     # median by inverse-CDF root-find
```

```ansi
3.5052758197024416
```

```julia
rand(truncated(d, 0.0, 8.0), 3)
```

```ansi
3-element Vector{Float64}:
 6.8316102629630695
 2.1605586288553793
 3.010833623153763
```

`rand` on a bare `Convolved`, `Difference`, `Product`, or `Ratio` samples the components directly.

## Gradients

The `cdf`, `pdf`, and `logpdf` paths differentiate on ForwardDiff, ReverseDiff, Enzyme, and Mooncake. See [Can I use this with automatic differentiation?](/how-to/faq#faq-ad) for the details.

## Learning more
- [Installation](/how-to/installation#installation) covers installing by URL and the optional extensions. For setting up Julia itself, see the [EpiAware site](https://epiaware.org/).

- Common questions (solver choice, timeseries convolutions, the extension, AD support) are answered in the [FAQ](/how-to/faq#faq).

- The full interface is in the [Public API](/lib/public#public-api).

- The [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions) tutorial shows how to choose a solver and a quadrature rule.

- The packages ConvolvedDistributions works alongside are listed under [Related packages](../index.md) on the home page.

- To contribute or add a new member of the combination family, start from the [developer documentation](/developer/index#developer), the [Contributing guide](/developer/contributing#developer-contributing), and [Adding a new combination](/developer/extending#extending).

- Report a bug in a [GitHub issue](https://github.com/EpiAware/ConvolvedDistributions.jl/issues).

- Ask a usage question on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org).
