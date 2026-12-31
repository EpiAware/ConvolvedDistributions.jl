# The ratio of two delays

## Introduction

A [`Ratio`](/lib/public#ConvolvedDistributions.Ratio) is the quotient member of the family: it builds `Z = X / Y` for independent `X` and `Y`, as when a rate, a proportion, or a normalised measurement is formed from two independent uncertain quantities. Where [`Convolved`](/benchmarks/over-time#Convolved) sums two delays (see [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions)), [`Difference`](/lib/public#ConvolvedDistributions.Difference) takes their signed gap (see [The difference of two delays](/tutorials/difference-distributions#difference-distributions)), and [`Product`](/benchmarks/over-time#Product) scales one by the other, a ratio divides one by the other.

### What are we going to do in this exercise
1. Overlay two component densities with their ratio density.

2. Read off the chance that one delay is longer than the other.

3. See which pairs have a closed form.

### What might I need to know before starting

This tutorial builds on the [Getting started](/tutorials/index#getting-started) overview. The examples below also use Distributions, CairoMakie, AlgebraOfGraphics and DataFramesMeta. No fitting or MCMC is involved; every quantity is a direct evaluation. Unlike [`product`](/lib/public#ConvolvedDistributions.product), a [`ratio`](/lib/public#ConvolvedDistributions.ratio) denominator may not carry probability mass at zero, and either component may otherwise have two-sided support.

## Packages used

```julia
using ConvolvedDistributions, Distributions
using CairoMakie, AlgebraOfGraphics, DataFramesMeta

CairoMakie.activate!(type = "png", px_per_unit = 2)
```

## Two components and their ratio

[`ratio`](/lib/public#ConvolvedDistributions.ratio) returns the distribution of `Z = X / Y`, here an incubation period divided by a reporting delay. The denominator must not carry probability mass at zero (`Gamma` does not), so the construction is valid. The shared x-axis below is labelled "Value" rather than "Delay (days)": only the numerator and denominator curves are delays, while the ratio itself sits on a rate-like scale.

```julia
incubation = Gamma(2.0, 1.0)
reporting = Gamma(1.5, 1.0)
z_dist = ratio(incubation, reporting)

x = 0.0:0.05:12.0
components_df = vcat(
    DataFrame(
        x = x, density = pdf.(incubation, x),
        Distribution = "Incubation (Gamma)"
    ),
    DataFrame(
        x = x, density = pdf.(reporting, x),
        Distribution = "Reporting (Gamma)"
    ),
    DataFrame(
        x = x, density = pdf(z_dist, collect(x)),
        Distribution = "Ratio"
    )
)
draw(
    data(components_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Value", ylabel = "Density")
)
```

Dividing one positive delay by another puts the ratio density on a positive axis with a different shape than either component. The mass concentrates around the typical multiple of the numerator per denominator unit. The ratio is heavier-tailed than the components it came from.

The mass above one is the chance that the incubation period is longer than the reporting delay.

```julia
ccdf(z_dist, 1.0)
```

```
0.6187184335382292
```

## Pairs with a closed form

The ratio of two Gammas, `Gamma(αₓ, θₓ) / Gamma(αᵧ, θᵧ)`, is `(θₓ / θᵧ) * BetaPrime(αₓ, αᵧ)`, and the package uses that form. Two `Chisq` distributions, and two `Normal`s with mean zero, have closed forms too. Every other pair is computed by quadrature. The mean of a ratio is only available for a pair with a closed form.

```julia
mean(z_dist)
```

```
4.0
```

## Summary
- [`ratio`](/lib/public#ConvolvedDistributions.ratio) divides one delay by another, and the result sits on a one-sided, rate-like scale with a different shape than either component.

- The mass above one is the chance that the numerator is larger than the denominator.

- Two `Gamma`s, two `Chisq`s and two zero-mean `Normal`s have closed forms, and other pairs use quadrature.

See also: [Convolving distributions](/tutorials/convolving-distributions#convolving-distributions), [The difference of two delays](/tutorials/difference-distributions#difference-distributions), [The product of two delays](/tutorials/product-distributions#product-distributions).
