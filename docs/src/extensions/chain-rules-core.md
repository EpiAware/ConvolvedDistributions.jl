# [ChainRulesCore extension](@id extension-chain-rules-core)

`ConvolvedDistributionsChainRulesCoreExt` is loaded automatically when ChainRulesCore is available alongside ConvolvedDistributions.

## Scope

Marks the quadrature windows, Fourier grids and quantile brackets as non-differentiable.
These quantities only decide where to integrate, so a backend that reads ChainRules rules, such as Zygote, does not trace them.
The backends this package tests have marks of their own and do not need this extension.
Load ChainRulesCore alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsChainRulesCoreExt)]
```
