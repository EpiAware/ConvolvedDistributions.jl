# [Installation](@id installation)

`ConvolvedDistributions` is registered in the Julia General Registry; install it with:

```julia
using Pkg; Pkg.add("ConvolvedDistributions")
```

For the development version on Julia 1.13 and later, install from GitHub:

```julia
using Pkg
Pkg.add(url = "https://github.com/EpiAware/ConvolvedDistributions.jl")
```

On Julia 1.12, adding the package by URL does not follow the `[sources]` pins in its `Project.toml`.
The `EpiAwareADTools` version it needs is not in the General registry, so the install fails.
Clone the repository and instantiate it instead, which does follow the pins:

```bash
git clone https://github.com/EpiAware/ConvolvedDistributions.jl
cd ConvolvedDistributions.jl
julia --project -e 'using Pkg; Pkg.instantiate()'
```

Load it alongside Distributions.jl:

```julia
using ConvolvedDistributions, Distributions
```

Everything works from this one package: `cdf`, `pdf`, `logpdf`, `quantile`, moments, sampling and truncated scoring.
Optional extensions add integration backends and a Nelder-Mead quantile solver, and load when their package is present.

The [Getting started](@ref getting-started) overview tours the constructors with worked examples.
