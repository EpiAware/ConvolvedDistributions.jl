# [Enzyme extension](@id extension-enzyme)

`ConvolvedDistributionsEnzymeExt` is loaded automatically when Enzyme is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as inactive for Enzyme.
These quantities only decide where to integrate, so Enzyme does not differentiate through them.
It also gives Enzyme one gradient rule for two cases: a `Gamma` or `LogNormal` delay seen through a uniform window, and a combination of common laws with up to 12 `Float64` parameters.
Load Enzyme alongside ConvolvedDistributions to get it.

A gradient is compiled when the extension is installed, so the first one in a session is quicker.
[The FAQ](@ref faq-precompile) says how to turn that off.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsEnzymeExt)]
```
