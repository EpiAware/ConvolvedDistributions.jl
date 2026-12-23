# [Enzyme extension](@id extension-enzyme)

`ConvolvedDistributionsEnzymeExt` is loaded automatically when Enzyme is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as inactive for Enzyme.
These quantities only decide where to integrate, so Enzyme does not differentiate through them.
It also gives Enzyme the gradient rule for a `Gamma` or `LogNormal` delay seen through a uniform window.
Load Enzyme alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsEnzymeExt)]
```
