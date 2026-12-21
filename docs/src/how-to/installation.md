# [Installation](@id installation)

`ConvolvedDistributions` is registered in the Julia General Registry; install it with:

```julia
using Pkg; Pkg.add("ConvolvedDistributions")
```

For the development version, install from GitHub:

```julia
using Pkg
Pkg.add(url = "https://github.com/EpiAware/ConvolvedDistributions.jl")
```

Load it alongside Distributions.jl:

```julia
using ConvolvedDistributions, Distributions
```

Everything works from this one package: `cdf`, `pdf`, `logpdf`, `quantile`, moments, sampling and truncated scoring.
Optional extensions add integration backends and a Nelder-Mead quantile solver, and load when their package is present.

The [Getting started](@ref getting-started) overview tours the constructors with worked examples.
