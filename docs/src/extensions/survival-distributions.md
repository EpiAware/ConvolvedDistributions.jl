# [SurvivalDistributions extension](@id extension-survival-distributions)

`ConvolvedDistributionsSurvivalDistributionsExt` is loaded automatically when SurvivalDistributions is available alongside ConvolvedDistributions.

## Scope

Gives a `GeneralizedGamma` plus a `Uniform` window a closed form.
Computes a `LogLogistic` of SurvivalDistributions as the one of Distributions, which has closed forms here.
Nothing changes in how either law is built or used.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsSurvivalDistributionsExt)]
```
