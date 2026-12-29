# ConvolvedDistributions <picture><source media="(prefers-color-scheme: dark)" srcset="docs/src/assets/logo-dark.svg"><img src="docs/src/assets/logo.svg" width="150" alt="ConvolvedDistributions logo" align="right"></picture>

<!-- badges:start -->
| **Documentation** | **Build Status** | **Code Quality** | **License & DOI** | **Downloads** |
|:-----------------:|:----------------:|:----------------:|:-----------------:|:-------------:|
| [![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://convolveddistributions.epiaware.org/stable/) [![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://convolveddistributions.epiaware.org/dev/) | [![Test](https://github.com/EpiAware/ConvolvedDistributions.jl/actions/workflows/test.yaml/badge.svg?branch=main)](https://github.com/EpiAware/ConvolvedDistributions.jl/actions/workflows/test.yaml) [![codecov](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg)](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl) [![AD](https://github.com/EpiAware/ConvolvedDistributions.jl/actions/workflows/ad.yaml/badge.svg?branch=main)](https://github.com/EpiAware/ConvolvedDistributions.jl/actions/workflows/ad.yaml) | [![code style: runic](https://img.shields.io/badge/code_style-%E1%9A%B1%E1%9A%A2%E1%9A%BE%E1%9B%81%E1%9A%B2-black)](https://github.com/fredrikekre/Runic.jl) [![Aqua QA](https://raw.githubusercontent.com/JuliaTesting/Aqua.jl/master/badge.svg)](https://github.com/JuliaTesting/Aqua.jl) [![JET](https://img.shields.io/badge/%E2%9C%88%EF%B8%8F%20tested%20with%20-%20JET.jl%20-%20red)](https://github.com/aviatesk/JET.jl) | [![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT) | [![Downloads](https://img.shields.io/badge/dynamic/json?url=http%3A%2F%2Fjuliapkgstats.com%2Fapi%2Fv1%2Ftotal_downloads%2FConvolvedDistributions&query=total_requests&label=Downloads)](https://juliapkgstats.com/pkg/ConvolvedDistributions) [![Downloads](https://img.shields.io/badge/dynamic/json?url=http%3A%2F%2Fjuliapkgstats.com%2Fapi%2Fv1%2Fmonthly_downloads%2FConvolvedDistributions&query=total_requests&suffix=%2Fmonth&label=Downloads)](https://juliapkgstats.com/pkg/ConvolvedDistributions) |

| ForwardDiff | ReverseDiff (tape) | ReverseDiff (compiled) | Enzyme forward | Enzyme reverse | Mooncake reverse | Mooncake forward |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| [![cov ForwardDiff](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-forwarddiff)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-forwarddiff) | [![cov ReverseDiff](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-reversediff)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-reversediff) | [![cov ReverseDiff compiled](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-reversediff-compiled)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-reversediff-compiled) | [![cov Enzyme forward](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-enzyme-forward)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-enzyme-forward) | [![cov Enzyme reverse](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-enzyme-reverse)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-enzyme-reverse) | [![cov Mooncake reverse](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-mooncake-reverse)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-mooncake-reverse) | [![cov Mooncake forward](https://codecov.io/gh/EpiAware/ConvolvedDistributions.jl/graph/badge.svg?flag=ad-mooncake-forward)](https://app.codecov.io/gh/EpiAware/ConvolvedDistributions.jl?flags%5B0%5D=ad-mooncake-forward) |
<!-- badges:end -->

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

An incubation period and a reporting delay are convolved, and the resulting distribution is evaluated.
The example below also uses Distributions.

```julia
using ConvolvedDistributions, Distributions

incubation = Gamma(2.0, 1.0)
reporting = LogNormal(1.0, 0.5)
d = convolved(incubation, reporting)

(cdf(d, 5.0), pdf(d, 5.0))
```

`difference` gives the gap between two independent events:

```julia
z = difference(Normal(5.0, 1.0), Normal(2.0, 1.0))

(mean(z), cdf(z, 0.0))
```

A `Convolved` distribution is a `UnivariateDistribution`, so it composes with `Distributions.truncated`.

```julia
d_trunc = truncated(d; upper = 10.0)

cdf(d_trunc, 5.0)
```

Quantiles, moments and samples work as for any other distribution:

```julia
(quantile(d, 0.5), mean(d), rand(d, 3))
```

A fixed delay of two days is added with `+`:

```julia
mean(d + 2.0)
```

The components and their sum can be compared in a plot.
The example below also uses CairoMakie, AlgebraOfGraphics and DataFramesMeta.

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

## Relationship to Distributions.jl

Distributions.jl ships a `convolve` function, but it only covers pairs with a closed-form result:

| Aspect | Distributions.jl `convolve` | ConvolvedDistributions.jl `convolved` |
|--------|-----------------------------|-----------------------------------------------------|
| **Coverage** | Closed-form, same-family pairs only (e.g. `Normal` + `Normal`, equal-scale `Gamma`); errors otherwise | Any pair of univariate distributions |
| **Method** | Returns the closed-form distribution | An exact formula where one exists, numerical integration otherwise |
| **Forms** | Two positional arguments | Any number of delays, listed one by one or in a vector or tuple |
| **Differences** | Not supported | `difference` gives `X - Y` |
| **Products** | Not supported | `product` gives `X * Y` |
| **Ratios** | Not supported | `ratio` gives `X / Y` |
| **Random sums** | Not supported | `compound` gives `X_1 + ... + X_N` for a random `N` |

For example, `Distributions.convolve(Gamma(2, 1), LogNormal(0, 1))` throws a `MethodError` and `Distributions.convolve(Gamma(2, 1), Gamma(3, 2))` throws an `ArgumentError` because the scales differ, whereas `convolved` handles both by numerical integration.
When a closed form does exist, `convolved` uses it.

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

For usage questions, ask on the [Julia Discourse](https://discourse.julialang.org) or the [epinowcast community forum](https://community.epinowcast.org),
our home for epidemiological modelling questions.
Please use [GitHub issues](https://github.com/EpiAware/ConvolvedDistributions.jl/issues)
for bug reports and feature requests only.

<!-- standard-sections:start -->
<!-- MANAGED by EpiAwarePackageTools.scaffold — do not edit between the
     markers. These standard sections are re-rendered on every update;
     edit the package-owned sections outside them, or CITATION.cff. -->

## Contributing

We welcome contributions and new contributors!
Please open an issue or pull request on [GitHub](https://github.com/EpiAware/ConvolvedDistributions.jl).
This package follows [ColPrac](https://github.com/SciML/ColPrac) and is formatted with [Runic](https://github.com/fredrikekre/Runic.jl).

## How to cite

If you use ConvolvedDistributions in your work, please cite it.
Citation metadata lives in `CITATION.cff` in the repository root, which GitHub renders as a "Cite this repository" button on the [repository page](https://github.com/EpiAware/ConvolvedDistributions.jl).

## Code of conduct

Please note that the ConvolvedDistributions project is released with a [Contributor Code of Conduct](https://github.com/EpiAware/.github/blob/main/CODE_OF_CONDUCT.md).
By contributing, you agree to abide by its terms.
<!-- standard-sections:end -->
