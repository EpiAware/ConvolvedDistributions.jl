# Internal Documentation

Documentation for `ConvolvedDistributions`'s internal interface.

## Contents
- [Internal Documentation](internals#Internal-Documentation)
    - [Contents](internals#contents)
    - [Index](internals#index)
    - [Internal API](internals#Internal-API)

## Index
- [`ConvolvedDistributions._collapse_analytic_pair`](#ConvolvedDistributions._collapse_analytic_pair)
- [`ConvolvedDistributions._repeat_combination`](#ConvolvedDistributions._repeat_combination)
- [`ConvolvedDistributions._validate_repeat_count`](#ConvolvedDistributions._validate_repeat_count)
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Distributions.components`](#Distributions.components-Tuple{ConvolvedDistributions.Convolved})
- [`Distributions.logccdf`](#Distributions.logccdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{Compound,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{Difference,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Statistics.mean`](#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})
- [`Statistics.mean`](#Statistics.mean-Tuple{Ratio})
- [`Statistics.mean`](#Statistics.mean-Tuple{Difference})
- [`Statistics.mean`](#Statistics.mean-Tuple{ConvolvedDistributions.Product})
- [`Statistics.mean`](#Statistics.mean-Tuple{Compound})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{ConvolvedDistributions.Mixed,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})
- [`Statistics.var`](#Statistics.var-Tuple{ConvolvedDistributions.Convolved})
- [`Statistics.var`](#Statistics.var-Tuple{Compound})
- [`Statistics.var`](#Statistics.var-Tuple{Difference})
- [`Statistics.var`](#Statistics.var-Tuple{ConvolvedDistributions.Product})
- [`Statistics.var`](#Statistics.var-Tuple{Ratio})
- [`StatsBase.kurtosis`](#StatsBase.kurtosis-Tuple{Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio,%20Distributions.Truncated{var"#s88",%20S,%20T,%20TL,%20TU}%20where%20{var"#s88"<:Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio},%20S<:Distributions.ValueSupport,%20T<:Real,%20TL<:Union{Nothing,%20T},%20TU<:Union{Nothing,%20T}}}})
- [`StatsBase.skewness`](#StatsBase.skewness-Tuple{Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio,%20Distributions.Truncated{var"#s88",%20S,%20T}%20where%20{var"#s88"<:Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio},%20S<:Distributions.ValueSupport,%20T<:Real}}})

## Internal API

ConvolvedDistributions._collapse_analytic_pair

```julia
_collapse_analytic_pair(_::Tuple{})

```

```julia
_collapse_analytic_pair(components::Tuple)
```

Scan every component pair (not just adjacent ones, so a non-analytic component sitting between two collapsible ones does not block them) for one where [`convolve_pair`](/lib/public#ConvolvedDistributions.convolve_pair) succeeds; replace that pair with the resulting distribution and return the reduced tuple, or `nothing` when no pair collapses. Written as head/tail `Tuple` recursion (dispatching on the empty- and single-element base cases below), rather than building the result through a mutable `Vector`, so it stays `@inferred`-stable for the common small-`n` case instead of widening to `Any`.

ConvolvedDistributions._repeat_combination

```julia
_repeat_combination(
    analytic,
    build,
    d::Distributions.UnivariateDistribution,
    k
) -> Any

```

Shared mechanism behind `convolved(d, k)` and `product(d, k)`: validate `k`, return `d` unchanged for `k == 1`, try the closed form for `k` iid copies of `d` via `analytic(d, k)`, and only when that returns `nothing` build the k-fold combination via `build(d, k)`. `k` is either a plain `Integer` or a `Val{K}`; `build` receives it unchanged so it can offer an inference-stable path for the `Val` case.

ConvolvedDistributions._validate_repeat_count

```julia
_validate_repeat_count(k::Integer)

```

Validate a repeat count for `convolved(d, k)` / `product(d, k)`: must be a positive integer, else throw an `ArgumentError`.

Distributions.ccdf

The probability that a sum, difference, product, ratio or random sum is above `x`, which is `1 - cdf(d, x)` without the loss of digits.

A law that may never occur counts that as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero. The survival of what does occur is `1 - cdf(d, x) / occurrence_probability(d)`.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), [`logccdf`](/lib/internals#Distributions.logccdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability)

Distributions.cdf

The probability that a sum, difference, product, ratio or random sum is at most `x`, a number or a vector of numbers.

A closed form is used where the laws have one, and otherwise an exact sum over counts or numerical integration; [`evaluation_path`](/lib/public#ConvolvedDistributions.evaluation_path) says which. A sum, and a random sum of counts, shares work between the points of a vector, so one call is quicker than one for each point.

See also: [`ccdf`](/lib/internals#Distributions.ccdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), [`quantile`](/lib/internals#Statistics.quantile-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})

Distributions.components

```julia
components(d::ConvolvedDistributions.Convolved) -> Tuple

```

```julia
components(d::Convolved)
```

The independent delay distributions whose sum `d` represents, returned as the component tuple. The public accessor for peeling a `Convolved` apart without reaching into its fields — a downstream `lower` bridge, for one, folds them into a series phase-type chain. Extends `Distributions.components` (the standard composite-distribution accessor), so it composes with `using Distributions` rather than clashing with it.

StatsBase.kurtosis

```julia
kurtosis(
    d::Union{Compound, ConvolvedDistributions.Convolved, Difference, ConvolvedDistributions.Product, Ratio, Distributions.Truncated{var"#s88", S, T} where {var"#s88"<:Union{Compound, ConvolvedDistributions.Convolved, Difference, ConvolvedDistributions.Product, Ratio}, S<:Distributions.ValueSupport, T<:Real}}
) -> Any

```

The excess kurtosis of a sum, difference, product, ratio or random sum, which is zero for a `Normal`, from that of its parts.

It is exact, with no integration, and gives an `ArgumentError` where a part has none.

See also: [`skewness`](/lib/internals#StatsBase.skewness-Tuple{Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio,%20Distributions.Truncated{var"#s88",%20S,%20T}%20where%20{var"#s88"<:Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio},%20S<:Distributions.ValueSupport,%20T<:Real}}}), [`cumulants`](/lib/public#ConvolvedDistributions.cumulants)

Distributions.logccdf

The log of the [`ccdf`](/lib/internals#Distributions.ccdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), which stays finite where the `ccdf` underflows.

Distributions.logcdf

The log of the [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), which stays finite where the `cdf` underflows.

Distributions.logpdf

The log of the [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}), which stays finite where the `pdf` underflows.

Statistics.mean

```julia
mean(d::ConvolvedDistributions.Convolved) -> Any

```

Mean of the convolution: the exact sum of the component means.

A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) is a sum of independent components, so the mean is $\sum_i \mathbb{E}[X_i]$. A component without a `mean` of its own gives an `ArgumentError`, as there is no numeric fallback.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Difference) -> Any

```

Mean of the difference: the difference of the component means, $\mathbb{E}[X] - \mathbb{E}[Y]$.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::ConvolvedDistributions.Product) -> Any

```

Mean of the product: the product of the component means, $\mathbb{E}[X]\,\mathbb{E}[Y]$ (exact under independence).

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Ratio) -> Any

```

Mean of the ratio, delegating to the analytic ratio distribution's own mean (`NaN` for the zero-mean `Normal`/`Normal` pair, since its ratio is `Cauchy`). Throws an `ArgumentError` naming the component families when no analytic ratio exists: `E[X / Y] = E[X] E[1/Y]` needs an inverse moment of the denominator, which is not generally available.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Compound) -> Any

```

Mean of the random sum, `mean(count) * mean(summand)` by the law of total expectation (Wald's identity). Exact; no quadrature.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved})

Distributions.mgf

```julia
mgf(d::ConvolvedDistributions.Convolved, t::Real) -> Any

```

```julia
mgf(d::Convolved, t)
```

Moment generating function $E[e^{tX}]$ of a sum of independent components: the product of the component mgfs. A component without an mgf in Distributions.jl is integrated numerically, where that integral converges: `t <= 0` for a law bounded below and `t >= 0` for one bounded above, otherwise an `ArgumentError` is raised.

**Arguments**
- `d`: The sum.

- `t`: The argument of the mgf.

**Examples**

```julia
using ConvolvedDistributions, Distributions

d = convolved(Gamma(2.0, 1.0), Gamma(3.0, 1.0))
mgf(d, -0.1) ≈ mgf(Gamma(5.0, 1.0), -0.1)

# output

true
```

Distributions.mgf

```julia
mgf(d::Difference, t::Real) -> Any

```

```julia
mgf(d::Difference, t)
```

Moment generating function of $X - Y$: $M_X(t) M_Y(-t)$. The two mgfs follow the rules of `mgf(::Convolved, t)`.

**Arguments**
- `d`: The difference.

- `t`: The argument of the mgf.

**Examples**

```julia
using ConvolvedDistributions, Distributions

d = difference(Normal(1.0, 1.0), Normal(0.0, 2.0))
mgf(d, 0.3) ≈ mgf(Normal(1.0, sqrt(5.0)), 0.3)

# output

true
```

Distributions.mgf

```julia
mgf(d::Compound, t::Real) -> Any

```

```julia
mgf(d::Compound, t)
```

Moment generating function of a compound sum: the count's probability generating function evaluated at the summand's mgf, $\mathrm{pgf}_N(M_X(t))$.

**Arguments**
- `d`: The compound sum.

- `t`: The argument of the mgf.

**Examples**

```julia
using ConvolvedDistributions, Distributions

d = compound(Poisson(2.0), Exponential(1.0))
mgf(d, -0.5) ≈ exp(2.0 * (mgf(Exponential(1.0), -0.5) - 1))

# output

true
```

Distributions.pdf

The density of a sum, difference, product, ratio or random sum at `x`, a number or a vector of numbers, or its probability at `x` if it is a count.

It is found in the same way as the [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}). A random sum of continuous values has a point mass at zero, where no event happens, and `pdf(d, 0)` is that mass.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real})

Statistics.quantile

The smallest value whose [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.AbstractConvolvedDistribution,%20Real}) reaches `p`, for a sum, difference, product, ratio or random sum.

It is exact where the laws have a closed form. Otherwise the `cdf` is inverted with [`cdf_bracket_quantile`](/lib/public#ConvolvedDistributions.cdf_bracket_quantile). It is an integer for a count.

Statistics.quantile

```julia
quantile(d::ConvolvedDistributions.Mixed, p::Real) -> Any

```

The quantile of a mixed law, found by a search on its `cdf`.

It is an integer where the laws of the family are counts.

See also: [`Mixed`](/lib/public#ConvolvedDistributions.Mixed), [`cdf_bracket_quantile`](/lib/public#ConvolvedDistributions.cdf_bracket_quantile)

StatsBase.skewness

```julia
skewness(
    d::Union{Compound, ConvolvedDistributions.Convolved, Difference, ConvolvedDistributions.Product, Ratio, Distributions.Truncated{var"#s88", S, T} where {var"#s88"<:Union{Compound, ConvolvedDistributions.Convolved, Difference, ConvolvedDistributions.Product, Ratio}, S<:Distributions.ValueSupport, T<:Real}}
) -> Any

```

The skewness of a sum, difference, product, ratio or random sum, from that of its parts.

It is exact, with no integration, and gives an `ArgumentError` where a part has none.

See also: [`kurtosis`](/lib/internals#StatsBase.kurtosis-Tuple{Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio,%20Distributions.Truncated{var"#s88",%20S,%20T,%20TL,%20TU}%20where%20{var"#s88"<:Union{Compound,%20ConvolvedDistributions.Convolved,%20Difference,%20ConvolvedDistributions.Product,%20Ratio},%20S<:Distributions.ValueSupport,%20T<:Real,%20TL<:Union{Nothing,%20T},%20TU<:Union{Nothing,%20T}}}}), [`cumulants`](/lib/public#ConvolvedDistributions.cumulants)

Statistics.var

```julia
var(d::ConvolvedDistributions.Convolved) -> Any

```

Variance of the convolution: the exact sum of the component variances.

Independence makes the variance additive, $\sum_i \mathrm{Var}[X_i]$. As for [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), a component without a `var` gives an `ArgumentError`.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Difference) -> Any

```

Variance of the difference: the sum of the component variances, $\mathrm{Var}[X] + \mathrm{Var}[Y]$ (independence makes the variance additive even though the means subtract).

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::ConvolvedDistributions.Product) -> Any

```

Variance of the product: $\mathbb{E}[X]^2 \mathrm{Var}[Y] + \mathbb{E}[Y]^2 \mathrm{Var}[X] + \mathrm{Var}[X] \mathrm{Var}[Y]$, exact under independence.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Ratio) -> Any

```

Variance of the ratio, delegating to the analytic ratio distribution's own variance. See [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}) for when this throws.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Compound) -> Any

```

Variance of the random sum, `mean(count) * var(summand) + var(count) * mean(summand)^2` by the law of total variance. Exact; no quadrature.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})
