# ConvolvedDistributions

Get the distribution of a sum, difference, product or ratio of independent quantities, such as the total of an incubation period and a reporting delay.

## Why ConvolvedDistributions?
- Add up any two or more delays from Distributions.jl, not only the pairs that have a known formula.

- Use an exact formula where one exists and numerical integration otherwise, without choosing between them.

- Take the gap between two events, or a product or ratio of two quantities, in the same way.

- Add up a random number of values, such as the cases from a random number of clusters.

- Get the distribution of an outbreak size, or of a count whose mean varies between people.

## Getting started

Install the package from the Julia General Registry:

```julia
using Pkg
Pkg.add("ConvolvedDistributions")
```

See the [Getting started documentation](https://convolveddistributions.epiaware.org/stable/tutorials/) for a walkthrough.

An incubation period and a reporting delay are convolved, and the resulting distribution is evaluated. The example below also uses Distributions.

```julia
using ConvolvedDistributions, Distributions

incubation = Gamma(2.0, 1.0)
reporting = LogNormal(1.0, 0.5)
d = convolved(incubation, reporting)

(cdf(d, 5.0), pdf(d, 5.0))
```

```ansi
(0.5555707852410469, 0.18877150750805602)
```

`difference` gives the gap between two independent events:

```julia
z = difference(Normal(5.0, 1.0), Normal(2.0, 1.0))

(mean(z), cdf(z, 0.0))
```

```ansi
(3.0, 0.016947426762344637)
```

A `Convolved` distribution is a `UnivariateDistribution`, so it composes with `Distributions.truncated`.

```julia
d_trunc = truncated(d; upper = 10.0)

cdf(d_trunc, 5.0)
```

```ansi
0.5725523771726604
```

Quantiles, moments and samples work as for any other distribution:

```julia
(quantile(d, 0.5), mean(d), rand(d, 3))
```

```ansi
(4.714680219156295, 5.080216848918031, [1.684548011236863, 1.8117446317291988, 1.4876133889434886])
```

A fixed delay of two days is added with `+`:

```julia
mean(d + 2.0)
```

```ansi
7.080216848918031
```

The components and their sum can be compared in a plot. The example below also uses CairoMakie, AlgebraOfGraphics and DataFramesMeta.

```julia
using CairoMakie, AlgebraOfGraphics, DataFramesMeta

CairoMakie.activate!(type = "png", px_per_unit = 2)

x = 0.0:0.1:15.0
df = vcat(
    DataFrame(x = x, density = pdf.(incubation, x),
        Distribution = "Incubation (Gamma)"),
    DataFrame(x = x, density = pdf.(reporting, x),
        Distribution = "Reporting (LogNormal)"),
    DataFrame(x = x, density = pdf.(d, x),
        Distribution = "Convolved sum")
)
draw(
    data(df) *
    mapping(:x, :density, color = :Distribution) *
    visual(Lines, linewidth = 2)
)
```

![](kxmhhdd.png){width=600px height=450px}

## Relationship to Distributions.jl

Distributions.jl ships a `convolve` function, but it only covers pairs with a closed-form result:

|          Aspect |                                                                           Distributions.jl `convolve` |                              ConvolvedDistributions.jl `convolved` |
| ---------------:| -----------------------------------------------------------------------------------------------------:| ------------------------------------------------------------------:|
|    **Coverage** | Closed-form, same-family pairs only (e.g. `Normal` + `Normal`, equal-scale `Gamma`); errors otherwise |                               Any pair of univariate distributions |
|      **Method** |                                                                  Returns the closed-form distribution | An exact formula where one exists, numerical integration otherwise |
|       **Forms** |                                                                              Two positional arguments |    Any number of delays, listed one by one or in a vector or tuple |
| **Differences** |                                                                                         Not supported |                                         `difference` gives `X - Y` |
|    **Products** |                                                                                         Not supported |                                            `product` gives `X * Y` |
|      **Ratios** |                                                                                         Not supported |                                              `ratio` gives `X / Y` |
| **Random sums** |                                                                                         Not supported |                `compound` gives `X_1 + ... + X_N` for a random `N` |

For example, `Distributions.convolve(Gamma(2, 1), LogNormal(0, 1))` throws a `MethodError` and `Distributions.convolve(Gamma(2, 1), Gamma(3, 2))` throws an `ArgumentError` because the scales differ, whereas `convolved` handles both by numerical integration. When a closed form does exist, `convolved` uses it.

## Related packages
- [ComposedDistributions.jl](https://composeddistributions.epiaware.org/dev/): when you want to join the delays between events, such as symptom onset, admission and death, into one model.

- [CensoredDistributions.jl](https://censoreddistributions.epiaware.org/stable/): when event times are only known to the day or to a range.

- [ModifiedDistributions.jl](https://modifieddistributions.epiaware.org/dev/): when you want to rescale, shift or weight a delay, or change its hazard.

- [LoweredDistributions.jl](https://lowereddistributions.epiaware.org/stable/): when you want to turn a delay into compartments for an ODE model.

- [ComposableRecurrences.jl](https://composablerecurrences.epiaware.org/dev/): when you want to turn infections over time into expected admissions or deaths over time.

- [DistributionsInference.jl](https://distributionsinference.epiaware.org/stable/): when you want to estimate the parameters of a model from data.

## Where to learn more
- To start running code, see the [Getting started documentation](https://convolveddistributions.epiaware.org/stable/tutorials/).

- To understand the API, see the [API reference](https://convolveddistributions.epiaware.org/stable/lib/public).

- To contribute to `ConvolvedDistributions`, check the [open issues](https://github.com/EpiAware/ConvolvedDistributions.jl/issues) and the Contributing section below.

- The code is in the [GitHub repository](https://github.com/EpiAware/ConvolvedDistributions.jl).

## Getting help

For usage questions, ask on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org), our home for epidemiological modelling questions. Please use [GitHub issues](https://github.com/EpiAware/ConvolvedDistributions.jl/issues) for bug reports and feature requests only.

## Contributing

We welcome contributions and new contributors! Please open an issue or pull request on [GitHub](https://github.com/EpiAware/ConvolvedDistributions.jl). This package follows [ColPrac](https://github.com/SciML/ColPrac) and is formatted with [Runic](https://github.com/fredrikekre/Runic.jl).

## How to cite

If you use ConvolvedDistributions in your work, please cite it. Citation metadata lives in `CITATION.cff` in the repository root, which GitHub renders as a "Cite this repository" button on the [repository page](https://github.com/EpiAware/ConvolvedDistributions.jl).

## Code of conduct

Please note that the ConvolvedDistributions project is released with a [Contributor Code of Conduct](https://github.com/EpiAware/.github/blob/main/CODE_OF_CONDUCT.md). By contributing, you agree to abide by its terms.
