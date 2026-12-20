# [Enzyme extension](@id extension-enzyme)

`ConvolvedDistributionsEnzymeExt` is loaded automatically when Enzyme is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as inactive for Enzyme.
These quantities only decide where to integrate, so Enzyme does not differentiate through them.
Load Enzyme alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsEnzymeExt)]
```
