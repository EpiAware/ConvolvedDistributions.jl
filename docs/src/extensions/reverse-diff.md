# [ReverseDiff extension](@id extension-reverse-diff)

`ConvolvedDistributionsReverseDiffExt` is loaded automatically when ReverseDiff is available alongside ConvolvedDistributions.

## Scope

Gives ReverseDiff the gradient rule for a `Gamma` or `LogNormal` delay seen through a uniform window.
A compiled tape works the window out again at each replay, so it holds at parameters far from those it was recorded at.
Load ReverseDiff alongside ConvolvedDistributions to get it.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsReverseDiffExt)]
```
