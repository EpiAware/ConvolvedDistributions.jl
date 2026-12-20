# [ChainRulesCore + Mooncake extension](@id extension-mooncake)

`ConvolvedDistributionsMooncakeExt` is loaded automatically when ChainRulesCore + Mooncake is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as zero-derivative for Mooncake.
These quantities only decide where to integrate, so Mooncake keeps them off its tape.
Load Mooncake alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsMooncakeExt)]
```
