# [Optimization + OptimizationOptimJL extension](@id extension-optimization)

`ConvolvedDistributionsOptimizationExt` is loaded automatically when Optimization + OptimizationOptimJL is available alongside ConvolvedDistributions.

## Scope

Adds `quantile_by_optimisation`, a Nelder-Mead inverse CDF for a distribution of your own.
The package's own laws do not need it, as they invert their `cdf` with [`ConvolvedDistributions.cdf_bracket_quantile`](@ref).
Load Optimization and OptimizationOptimJL alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsOptimizationExt)]
```
