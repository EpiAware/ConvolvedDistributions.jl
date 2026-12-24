# [ReverseDiff extension](@id extension-reverse-diff)

`ConvolvedDistributionsReverseDiffExt` is loaded automatically when ReverseDiff is available alongside ConvolvedDistributions.

## Scope

Gives ReverseDiff the gradient rule for a `Gamma` or `LogNormal` delay seen through a uniform window.
A compiled tape works the window out again at each replay, so it holds at parameters far from those it was recorded at.
Load ReverseDiff alongside ConvolvedDistributions to get it.

A compiled tape does not repeat an `if` in your own code, such as one that picks a tail from the value of a `cdf`.
For the probability of an interval, call [`ConvolvedDistributions.mass`](@ref) or [`ConvolvedDistributions.logmass`](@ref), which make that choice again at each replay.

## Public API

The extension's docstrings render here.

```@autodocs
Modules = [Base.get_extension(ConvolvedDistributions, :ConvolvedDistributionsReverseDiffExt)]
```
