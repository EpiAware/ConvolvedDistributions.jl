# [ChainRulesCore + Mooncake extension](@id extension-mooncake)

`ConvolvedDistributionsMooncakeExt` is loaded automatically when ChainRulesCore + Mooncake is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as zero-derivative for Mooncake.
These quantities only decide where to integrate, so Mooncake keeps them off its tape.
It also gives Mooncake one gradient rule for two cases: a `Gamma` or `LogNormal` delay seen through a uniform window, and a combination of common laws with up to 12 `Float64` parameters.
Load Mooncake alongside ConvolvedDistributions to get it.

A gradient is compiled when the extension is installed, so the first one in a session is quicker.
[The FAQ](@ref faq-precompile) says how to turn that off.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsMooncakeExt)]
```
