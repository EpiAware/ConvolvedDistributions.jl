# [ChainRulesCore extension](@id extension-chain-rules-core)

`ConvolvedDistributionsChainRulesCoreExt` is loaded automatically when ChainRulesCore is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as non-differentiable.
These quantities only decide where to integrate, so reverse-mode AD that reads ChainRules rules, Mooncake included, does not trace them.
Load ChainRulesCore alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsChainRulesCoreExt)]
```
