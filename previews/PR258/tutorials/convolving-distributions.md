# Convolving distributions

## Introduction

This tutorial shows what [`convolved`](/lib/public#ConvolvedDistributions.convolved) does by plotting it. A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) distribution is the sum of independent delays, so its density sits to the right of, and is wider than, either component.

### What are we going to do in this exercise
1. Overlay two component densities with their convolved density.

2. Add a third delay to the first two.

3. Compare a right-truncated convolution with the untruncated density.

4. Change how the convolution is computed.

### What might I need to know before starting

This tutorial builds on the [Getting started](/tutorials/index#getting-started) overview and uses AlgebraOfGraphics.jl and CairoMakie.jl for plotting. No fitting or MCMC is involved; every quantity is a direct evaluation.

## Packages used

```julia
using ConvolvedDistributions, Distributions
using CairoMakie, AlgebraOfGraphics, DataFramesMeta

CairoMakie.activate!(type = "png", px_per_unit = 2)
```

## Two components and their sum

We use a Gamma incubation period and a LogNormal reporting delay. This pair has no closed-form convolution, so the density comes from the quadrature path. The function [`convolved`](/lib/public#ConvolvedDistributions.convolved) returns the distribution of the sum. Its `pdf` takes a vector, which is faster than one call for each point.

```julia
incubation = Gamma(2.0, 1.0)
reporting = LogNormal(1.0, 0.5)
d = convolved(incubation, reporting)

x = 0.0:0.05:15.0
components_df = vcat(
    DataFrame(
        x = x, density = pdf.(incubation, x),
        Distribution = "Incubation (Gamma)"
    ),
    DataFrame(
        x = x, density = pdf.(reporting, x),
        Distribution = "Reporting (LogNormal)"
    ),
    DataFrame(
        x = x, density = pdf(d, collect(x)),
        Distribution = "Convolved sum"
    )
)
draw(
    data(components_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Delay (days)", ylabel = "Density")
)
```

The convolved density peaks later than either component and is flatter, because summing independent delays adds both their means and their variances.

The chance that a case is reported within a week of infection is

```julia
cdf(d, 7.0)
```

```
0.8327609792427572
```

## Adding another delay

A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) distribution is itself a `UnivariateDistribution`, so it can be a component of another [`convolved`](/lib/public#ConvolvedDistributions.convolved) call. Here the two-stage delay `d` gains an Exponential processing stage. Passing all three delays to one call, `convolved(incubation, reporting, processing)`, gives the same distribution.

```julia
processing = Exponential(2.0)
total = convolved(d, processing)

xn = 0.0:0.25:20.0
stages_df = vcat(
    DataFrame(
        x = xn, density = pdf(d, collect(xn)),
        Distribution = "Two stages"
    ),
    DataFrame(
        x = xn, density = pdf(total, collect(xn)),
        Distribution = "Three stages"
    )
)
draw(
    data(stages_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Delay (days)", ylabel = "Density")
)
```

The third stage moves the density to the right and widens it. The chance of being processed within a week is lower than the chance of being reported.

```julia
cdf(total, 7.0)
```

```
0.5579383421114059
```

## Truncation composes

A `Convolved` distribution is a `UnivariateDistribution`, so `Distributions.truncated` applies directly. Right truncation renormalises the density over the kept region, which is the correction needed when scoring against data observed only up to a cutoff.

```julia
d_trunc = truncated(d; upper = 10.0)
truncation_df = vcat(
    DataFrame(
        x = x, density = pdf(d, collect(x)),
        Distribution = "Convolved"
    ),
    DataFrame(
        x = x, density = pdf.(d_trunc, x),
        Distribution = "Truncated at 10"
    )
)
draw(
    data(truncation_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Delay (days)", ylabel = "Density")
)
```

The truncated density is zero beyond the cutoff and sits above the untruncated density below it, since the removed tail mass is redistributed over the kept region.

## Changing how it is computed

The default [`AnalyticalSolver`](/lib/public#ConvolvedDistributions.AnalyticalSolver) uses a closed form where one exists, as for two Gammas with the same scale, and Gauss-Legendre quadrature otherwise. [`NumericSolver`](/lib/public#ConvolvedDistributions.NumericSolver) always uses quadrature. Either one takes a quadrature rule, such as a [`GaussLegendre`](/lib/public#ConvolvedDistributions.GaussLegendre) rule with more nodes.

```julia
using ConvolvedDistributions: GaussLegendre

fine = convolved(
    incubation, reporting; method = NumericSolver(GaussLegendre(; n = 256))
);
```

With [`Integrals.jl`](https://github.com/SciML/Integrals.jl) loaded, its algorithms work in the same place, for example `NumericSolver(Integrals.QuadGKJL())`.

## Summary
- Convolving delays moves the density to the right and widens it.

- A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) can be a component of another convolution.

- `truncated` works on a [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) distribution, for scoring under right truncation.

- The `method` keyword changes how the convolution is computed.

See also: [The difference of two delays](/tutorials/difference-distributions#difference-distributions), [The product of two delays](/tutorials/product-distributions#product-distributions).
