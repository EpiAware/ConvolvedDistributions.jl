# [Integrals extension](@id extension-integrals)

`ConvolvedDistributionsIntegralsExt` is loaded automatically when Integrals is available alongside ConvolvedDistributions.

## Scope

Adds an `integrate` method for any Integrals.jl algorithm, such as `QuadGKJL()` or `HCubatureJL()`.
Pass the algorithm as the solver and the integral is routed through an `IntegralProblem`.
Without it the package uses its own `GaussLegendre` solver.
Load Integrals alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsIntegralsExt)]
```
