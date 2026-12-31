# [Installation](@id installation)

Install `ConvolvedDistributions` from the Julia General Registry:

```julia
using Pkg; Pkg.add("ConvolvedDistributions")
```

The example below also uses Distributions.

```julia
using ConvolvedDistributions, Distributions
```

Everything works from this one package: `cdf`, `pdf`, `logpdf`, `quantile`, moments, sampling and truncated scoring.
Optional extensions add integration backends and gradient rules, and load when their package is present.

The [Getting started](@ref getting-started) overview tours the constructors with worked examples.
