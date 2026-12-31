# Compound distributions

## Introduction

A [`Compound`](/lib/public#ConvolvedDistributions.Compound) is the random-length member of the family: it builds `Z = X_1 + ... + X_N` for a count `N` on the non-negative integers and i.i.d. non-negative summands `X_i` independent of it, with `Z = 0` when `N = 0`. A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) (see [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions)) sums a fixed number of delays. A compound sums a random number of them. One example is a Poisson number of clusters that each contribute a Poisson number of cases. Another is a random number of claims that each have a `Gamma` size. Nothing in a compound is quadrature: a lattice summand is evaluated by the exact Panjer recursion, and a `Gamma` or `Exponential` summand by an exact mixture of its n-fold closed forms.

### What are we going to do in this exercise
1. Overlay a count pmf, a summand pmf, and the pmf of their compound.

2. Find the distribution of the number of cases that are detected.

3. Add up a random number of continuous amounts, where the total can be zero.

### What might I need to know before starting

This tutorial builds on the [Getting started](/tutorials/index#getting-started) overview. The examples below also use Distributions, CairoMakie, AlgebraOfGraphics and DataFramesMeta. No fitting or MCMC is involved; every quantity is a direct evaluation.

## Packages used

```julia
using ConvolvedDistributions, Distributions
using CairoMakie, AlgebraOfGraphics, DataFramesMeta

CairoMakie.activate!(type = "png", px_per_unit = 2)
```

## A count, a summand, and their random sum

[`compound`](/lib/public#ConvolvedDistributions.compound) returns the distribution of `Z = X_1 + ... + X_N`. Here the count is the number of clusters and the summand the size of each, so the compound is the total number of cases. Both components are lattice-valued, so the compound is `Discrete`-typed and its `pdf` is a probability mass evaluated by the Panjer recursion.

```julia
clusters = Poisson(3.0)
cluster_size = Poisson(2.0)
total = compound(clusters, cluster_size)

k = 0:25
pmf_df = vcat(
    DataFrame(
        k = k, mass = pdf.(clusters, k),
        Distribution = "Clusters (Poisson)"
    ),
    DataFrame(
        k = k, mass = pdf.(cluster_size, k),
        Distribution = "Cluster size (Poisson)"
    ),
    DataFrame(
        k = k, mass = pdf.(total, k),
        Distribution = "Total cases (Compound)"
    )
)
draw(
    data(pmf_df) *
        mapping(:k, :mass, color = :Distribution, dodge = :Distribution) *
        visual(BarPlot);
    axis = (xlabel = "Count", ylabel = "Probability mass")
)
```

The compound's mean is the product of the component means (Wald's identity), and its variance follows the law of total variance, so the compound is both larger and more dispersed than either component.

```julia
mean(total), var(total)
```

```
(6.0, 18.0)
```

The chance of more than ten cases in total is

```julia
ccdf(total, 10)
```

```
0.14506098835753145
```

## Detecting some of the cases

A `Bernoulli(q)` summand keeps each counted event with probability `q`. Here each case is detected with probability 0.3, so the compound is the number of detected cases.

```julia
cases = Poisson(8.0)
detected = compound(cases, Bernoulli(0.3))

ks = 0:18
detected_df = vcat(
    DataFrame(k = ks, mass = pdf.(cases, ks), Distribution = "Cases"),
    DataFrame(
        k = ks, mass = pdf.(detected, ks), Distribution = "Detected cases"
    )
)
draw(
    data(detected_df) *
        mapping(:k, :mass, color = :Distribution, dodge = :Distribution) *
        visual(BarPlot);
    axis = (xlabel = "Count", ylabel = "Probability mass")
)
```

The detected count is again a Poisson, with mean `8 * 0.3`, and the package uses that closed form. `Binomial`, `NegativeBinomial` and `Geometric` counts have one too. The chance that no case is detected is

```julia
pdf(detected, 0)
```

```
0.09071795328941251
```

## The point mass at zero

With a `Gamma` summand the compound is `Continuous`-typed: each `N = n` contributes a `Gamma(n * shape, scale)` and the density is the exact mixture of those closed forms. When the count can be zero, `Z = 0` with probability `P(N = 0)`, so the law is mixed: a point mass at zero next to a continuous density on `(0, ∞)`. The CDF carries the atom as a jump at zero, and by convention `pdf(d, 0)` returns the point mass itself.

```julia
claims = Poisson(3.0)
claim_size = Gamma(2.0, 1.0)
aggregate = compound(claims, claim_size)

pdf(aggregate, 0.0)
```

```
0.049787068367863944
```

That is the chance of no claims at all, and it is where the curve for the total starts.

```julia
z = 0.0:0.05:25.0
draw(
    data(DataFrame(z = z, probability = cdf.(aggregate, z))) *
        mapping(:z, :probability) *
        visual(Lines, linewidth = 2);
    axis = (
        xlabel = "Total size", ylabel = "Cumulative probability",
        limits = (nothing, (0, 1)),
    )
)
```

## Summary
- `compound` builds the random sum `X_1 + ... + X_N`; its mean and variance are the exact laws of total expectation and variance.

- A lattice summand is evaluated by the exact Panjer recursion, and a `Gamma` or `Exponential` summand by an exact mixture of n-fold closed forms.

- A `Bernoulli` summand thins the count, for example to the cases that are detected.

- A continuous summand under a count with mass at zero gives a point mass at zero: the CDF carries it and `pdf(d, 0)` returns it.

See also: [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions), [The difference of two delays](/tutorials/difference-distributions#difference-distributions), [The product of two delays](/tutorials/product-distributions#product-distributions).
