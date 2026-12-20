# [Optimization + OptimizationOptimJL extension](@id extension-optimization)

`ConvolvedDistributionsOptimizationExt` is loaded automatically when Optimization + OptimizationOptimJL is available alongside ConvolvedDistributions.

## Scope

Adds `quantile_by_optimisation`, a Nelder-Mead inverse CDF for a distribution the core package cannot invert.
Core inverts continuous combinations with a bracketed solve on the `cdf`, and this extension covers integer-lattice folds and user distributions.
Load Optimization and OptimizationOptimJL alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsOptimizationExt)]
```
