# Internal Documentation

Documentation for `ConvolvedDistributions`'s internal interface.

## Contents
- [Internal Documentation](internals#Internal-Documentation)
    - [Contents](internals#contents)
    - [Index](internals#index)
    - [Internal API](internals#Internal-API)

## Index
- [`ConvolvedDistributions._collapse_analytic_pair`](#ConvolvedDistributions._collapse_analytic_pair)
- [`ConvolvedDistributions._compound_analytic_arm`](#ConvolvedDistributions._compound_analytic_arm)
- [`ConvolvedDistributions._convolved_analytic_arm`](#ConvolvedDistributions._convolved_analytic_arm)
- [`ConvolvedDistributions._difference_analytic_arm`](#ConvolvedDistributions._difference_analytic_arm)
- [`ConvolvedDistributions._product_analytic_arm`](#ConvolvedDistributions._product_analytic_arm)
- [`ConvolvedDistributions._ratio_analytic_arm`](#ConvolvedDistributions._ratio_analytic_arm)
- [`ConvolvedDistributions._repeat_combination`](#ConvolvedDistributions._repeat_combination)
- [`ConvolvedDistributions._validate_repeat_count`](#ConvolvedDistributions._validate_repeat_count)
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{Compound,%20Real})
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{Difference,%20Real})
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{Ratio,%20Real})
- [`Distributions.ccdf`](#Distributions.ccdf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{Ratio,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{Difference,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{Compound,%20Real})
- [`Distributions.cdf`](#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20AbstractVector{<:Real}})
- [`Distributions.components`](#Distributions.components-Tuple{ConvolvedDistributions.Convolved})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{Compound,%20Real})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{Ratio,%20Real})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.logcdf`](#Distributions.logcdf-Tuple{Difference,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{Difference,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20AbstractVector{<:Real}})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{Compound,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{Ratio,%20Real})
- [`Distributions.logpdf`](#Distributions.logpdf-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{Difference,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.mgf`](#Distributions.mgf-Tuple{Compound,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{Ratio,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{Compound,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{Difference,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20AbstractVector{<:Real}})
- [`Distributions.pdf`](#Distributions.pdf-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Statistics.mean`](#Statistics.mean-Tuple{Ratio})
- [`Statistics.mean`](#Statistics.mean-Tuple{Difference})
- [`Statistics.mean`](#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})
- [`Statistics.mean`](#Statistics.mean-Tuple{ConvolvedDistributions.Product})
- [`Statistics.mean`](#Statistics.mean-Tuple{Compound})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{ConvolvedDistributions.Product{<:Any,%20<:Any,%20<:ConvolvedDistributions.AbstractSolverMethod,%20Distributions.Discrete},%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{Difference{<:Any,%20<:Any,%20<:ConvolvedDistributions.AbstractSolverMethod,%20Distributions.Discrete},%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{ConvolvedDistributions.Convolved,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{ConvolvedDistributions.Product,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{Ratio,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{Compound,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{Difference,%20Real})
- [`Statistics.quantile`](#Statistics.quantile-Tuple{Compound{<:Any,%20<:Any,%20<:ConvolvedDistributions.AbstractSolverMethod,%20Distributions.Discrete},%20Real})
- [`Statistics.std`](#Statistics.std-Tuple{ConvolvedDistributions.Convolved})
- [`Statistics.std`](#Statistics.std-Tuple{Compound})
- [`Statistics.std`](#Statistics.std-Tuple{ConvolvedDistributions.Product})
- [`Statistics.std`](#Statistics.std-Tuple{Ratio})
- [`Statistics.std`](#Statistics.std-Tuple{Difference})
- [`Statistics.var`](#Statistics.var-Tuple{ConvolvedDistributions.Product})
- [`Statistics.var`](#Statistics.var-Tuple{Difference})
- [`Statistics.var`](#Statistics.var-Tuple{Compound})
- [`Statistics.var`](#Statistics.var-Tuple{ConvolvedDistributions.Convolved})
- [`Statistics.var`](#Statistics.var-Tuple{Ratio})

## Internal API

ConvolvedDistributions._collapse_analytic_pair

```julia
_collapse_analytic_pair(_::Tuple{})

```

```julia
_collapse_analytic_pair(components::Tuple)
```

Scan every component pair (not just adjacent ones, so a non-analytic component sitting between two collapsible ones does not block them) for one where [`convolve_pair`](/lib/public#ConvolvedDistributions.convolve_pair) succeeds; replace that pair with the resulting distribution and return the reduced tuple, or `nothing` when no pair collapses. Written as head/tail `Tuple` recursion (dispatching on the empty- and single-element base cases below), rather than building the result through a mutable `Vector`, so it stays `@inferred`-stable for the common small-`n` case instead of widening to `Any`.

ConvolvedDistributions._compound_analytic_arm

```julia
_compound_analytic_arm(
    generic,
    direct,
    d::Compound,
    components::Tuple,
    x,
    method::AnalyticalSolver
) -> Any

```

Shared `AnalyticalSolver` arm for a `compound_*` quantity generic: when `(count, summand)` resolves via [`compound_pair`](/lib/public#ConvolvedDistributions.compound_pair), evaluate `direct` on the result; otherwise fall through to `generic`'s `NumericSolver` arm.

ConvolvedDistributions._convolved_analytic_arm

```julia
_convolved_analytic_arm(
    generic,
    direct,
    d::ConvolvedDistributions.Convolved,
    components::Tuple,
    x,
    method::AnalyticalSolver
) -> Any

```

Shared `AnalyticalSolver` arm for a `convolved_*` quantity generic: a single remaining component evaluates directly (`direct`); otherwise collapse one analytic pair ([`_collapse_analytic_pair`](/lib/internals#ConvolvedDistributions._collapse_analytic_pair)) and recurse `generic` on the reduced `Convolved`, or – when no pair collapses – fall through to `generic`'s `NumericSolver` arm. No step is restricted to exactly two components: this same arm handles a two-component pair (collapsing it in one step) and a three-or-more fold (collapsing repeatedly, taking whichever pair resolves first) uniformly.

ConvolvedDistributions._difference_analytic_arm

```julia
_difference_analytic_arm(
    generic,
    direct,
    d::Difference,
    components::Tuple,
    x,
    method::AnalyticalSolver
) -> Any

```

Shared `AnalyticalSolver` arm for a `difference_*` quantity generic: when `(x, y)` resolves via [`difference_pair`](/lib/public#ConvolvedDistributions.difference_pair), evaluate `direct` on the result; otherwise fall through to `generic`'s `NumericSolver` arm.

ConvolvedDistributions._product_analytic_arm

```julia
_product_analytic_arm(
    generic,
    direct,
    d::ConvolvedDistributions.Product,
    components::Tuple,
    x,
    method::AnalyticalSolver
) -> Any

```

Shared `AnalyticalSolver` arm for a `product_*` quantity generic: when `(x, y)` resolves via [`product_pair`](/lib/public#ConvolvedDistributions.product_pair), evaluate `direct` on the result; otherwise fall through to `generic`'s `NumericSolver` arm.

ConvolvedDistributions._ratio_analytic_arm

```julia
_ratio_analytic_arm(
    generic,
    direct,
    d::Ratio,
    components::Tuple,
    x,
    method::AnalyticalSolver
) -> Any

```

Shared `AnalyticalSolver` arm for a `ratio_*` quantity generic: when `(x, y)` resolves via [`ratio_pair`](/lib/public#ConvolvedDistributions.ratio_pair), evaluate `direct` on the result; otherwise fall through to `generic`'s `NumericSolver` arm.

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

```julia
ccdf(d::ConvolvedDistributions.Convolved, x::Real) -> Any

```

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never occurs as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero; the survival conditional on occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability).

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.ccdf

```julia
ccdf(d::Difference, z::Real) -> Any

```

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never occurs as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero; the survival conditional on occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability).

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.ccdf

```julia
ccdf(d::ConvolvedDistributions.Product, z::Real) -> Any

```

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never occurs as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero; the survival conditional on occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability).

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.ccdf

```julia
ccdf(d::Ratio, z::Real) -> Any

```

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never occurs as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero; the survival conditional on occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability).

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.ccdf

```julia
ccdf(d::Compound, z::Real) -> Any

```

Compute the complementary cumulative distribution function.

It is `1 - cdf(d, x)`. For a defective law that counts the mass that never occurs as the event `X = Inf`, so `ccdf(d, Inf)` is `1 - occurrence_probability(d)` and not zero; the survival conditional on occurrence is `1 - cdf(d, x) / occurrence_probability(d)`. See [`occurrence_probability`](/lib/public#ConvolvedDistributions.occurrence_probability).

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(d::ConvolvedDistributions.Convolved, x::Real) -> Any

```

Compute the cumulative distribution function.

Routes through [`convolved_cdf`](/lib/public#ConvolvedDistributions.convolved_cdf) analytical fast path where a component pair collapses (`d1 + d2` names a distribution) or a component-specific method exists, otherwise AD-safe numeric quadrature. Any number of components is handled uniformly – there is no separate two-component-only path.

See also: [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(
    d::ConvolvedDistributions.Convolved,
    x::AbstractVector{<:Real}
) -> Any

```

Compute the CDF for a vector of evaluation points, analytically where [`convolved_cdf`](/lib/public#ConvolvedDistributions.convolved_cdf) has an exact route, otherwise in one batched composite-quadrature pass.

Each numeric point is integrated over the same window the scalar path picks, on a shared panel grid whose nodes and integration-component density are evaluated once and reused across points, plus small per-point end-correction integrals. Batched and scalar numeric results therefore agree to well within ~1e-8 (typically near machine precision) for batches spanning up to ~40x point ranges; extreme spans (100x and beyond) stay within ~1e-6. See the FAQ.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(d::Difference, z::Real) -> Any

```

Compute the cumulative distribution function.

Uses the analytic `Normal`-`Normal` difference where it applies, otherwise AD-safe numeric quadrature of $\int F_X(z + y) f_Y(y)\,\mathrm{d}y$.

See also: [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(d::ConvolvedDistributions.Product, z::Real) -> Any

```

Compute the cumulative distribution function.

Uses the analytic `LogNormal`-`LogNormal` product where it applies, otherwise AD-safe numeric quadrature of $\int F_X(z / y) f_Y(y)\,\mathrm{d}y$ in its survival form $F_Y(u) - \int \bar{F}_X(z / y) f_Y(y)\,\mathrm{d}y$, which stays accurate when `Y`'s density diverges at zero (shape below one).

See also: [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(d::Ratio, z::Real) -> Any

```

Compute the cumulative distribution function.

Uses the analytic ratio where one applies, otherwise AD-safe numeric quadrature split into the `Y > 0` / `Y < 0` branches (see the `Ratio` docstring's _Density and CDF computation_ section).

See also: [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.cdf

```julia
cdf(d::Compound, z::Real) -> Any

```

Compute the cumulative distribution function.

Uses the analytic thinning closed form where one applies, otherwise the exact lattice recursion (`Discrete`-typed) or the exact mixture of `n`-fold closed forms (`Continuous`-typed); see the `Compound` docstring's _Density and CDF computation_ section. Carries the atom at zero: `cdf(d, 0) == pdf(count, 0)`.

See also: [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.components

```julia
components(d::ConvolvedDistributions.Convolved) -> Tuple

```

```julia
components(d::Convolved)
```

The independent delay distributions whose sum `d` represents, returned as the component tuple. The public accessor for peeling a `Convolved` apart without reaching into its fields — a downstream `lower` bridge, for one, folds them into a series phase-type chain. Extends `Distributions.components` (the standard composite-distribution accessor), so it composes with `using Distributions` rather than clashing with it.

Distributions.logcdf

```julia
logcdf(d::ConvolvedDistributions.Convolved, x::Real) -> Any

```

Compute the log cumulative distribution function.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logcdf

```julia
logcdf(d::Difference, z::Real) -> Any

```

Compute the log cumulative distribution function.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logcdf

```julia
logcdf(d::ConvolvedDistributions.Product, z::Real) -> Any

```

Compute the log cumulative distribution function.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logcdf

```julia
logcdf(d::Ratio, z::Real) -> Any

```

Compute the log cumulative distribution function.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logcdf

```julia
logcdf(d::Compound, z::Real) -> Any

```

Compute the log cumulative distribution function.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(d::ConvolvedDistributions.Convolved, x::Real) -> Any

```

Compute the log probability density function.

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(
    d::ConvolvedDistributions.Convolved,
    x::AbstractVector{<:Real}
) -> Any

```

Compute log densities for a vector of points, analytically where [`convolved_logpdf`](/lib/public#ConvolvedDistributions.convolved_logpdf) has an exact route, otherwise as the log of the batched PDF solve.

Each numeric point is integrated over the same window the scalar path picks (shared composite panels plus per-point end corrections), so batched and scalar numeric log densities agree to well within ~1e-8 even for wide batches (typically near machine precision; extreme 100x-plus point spans stay within ~1e-6).

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(d::Difference, z::Real) -> Any

```

Compute the log probability density function.

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(d::ConvolvedDistributions.Product, z::Real) -> Any

```

Compute the log probability density function.

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(d::Ratio, z::Real) -> Any

```

Compute the log probability density function.

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.logpdf

```julia
logpdf(d::Compound, z::Real) -> Any

```

Compute the log probability density (or mass) function.

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real}), [`logcdf`](/lib/internals#Distributions.logcdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.mean

```julia
mean(d::ConvolvedDistributions.Convolved) -> Any

```

Mean of the convolution: the exact sum of the component means.

A [`Convolved`](/lib/public#ConvolvedDistributions.Convolved) is a sum of independent components, so the mean is $\sum_i \mathbb{E}[X_i]$. Each component must provide an analytic `mean`; a component without one errors (there is no numeric fallback).

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Difference) -> Any

```

Mean of the difference: the difference of the component means, $\mathbb{E}[X] - \mathbb{E}[Y]$.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::ConvolvedDistributions.Product) -> Any

```

Mean of the product: the product of the component means, $\mathbb{E}[X]\,\mathbb{E}[Y]$ (exact under independence).

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Ratio) -> Any

```

Mean of the ratio, delegating to the analytic ratio distribution's own mean (`NaN` for the zero-mean `Normal`/`Normal` pair, since its ratio is `Cauchy`). Throws an `ArgumentError` naming the component families when no analytic ratio exists: `E[X / Y] = E[X] E[1/Y]` needs an inverse moment of the denominator, which is not generally available.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.mean

```julia
mean(d::Compound) -> Any

```

Mean of the random sum, `mean(count) * mean(summand)` by the law of total expectation (Wald's identity). Exact; no quadrature.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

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

```julia
pdf(d::ConvolvedDistributions.Convolved, x::Real) -> Any

```

Compute the probability density function.

Routes through [`convolved_pdf`](/lib/public#ConvolvedDistributions.convolved_pdf) analytical fast path where one applies, otherwise the AD-safe numeric density convolution $f_X(x) = \int f_R(x - t) f_C(t) \, dt$. Any number of components is handled uniformly.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.pdf

```julia
pdf(
    d::ConvolvedDistributions.Convolved,
    x::AbstractVector{<:Real}
) -> Any

```

Compute densities for a vector of points (see the batched [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real}) method for the analytic-vs-numeric routing).

See also: [`pdf`](/lib/internals#Distributions.pdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.pdf

```julia
pdf(d::Difference, z::Real) -> Any

```

Compute the probability density function.

Uses the exact analytic `Normal`-`Normal` density where it applies, otherwise the AD-safe numeric cross-correlation $f_Z(z) = \int f_X(z + y) f_Y(y)\,\mathrm{d}y$.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.pdf

```julia
pdf(d::ConvolvedDistributions.Product, z::Real) -> Any

```

Compute the probability density function.

Uses the exact analytic `LogNormal`-`LogNormal` density where it applies, otherwise the AD-safe numeric Mellin convolution $f_Z(z) = \int f_X(z / y) f_Y(y) \frac{\mathrm{d}y}{y}$.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.pdf

```julia
pdf(d::Ratio, z::Real) -> Any

```

Compute the probability density function.

Uses the exact analytic ratio density where one applies, otherwise the AD-safe numeric quadrature $f_Z(z) = \int |y| f_X(z y) f_Y(y) \,\mathrm{d}y$.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Distributions.pdf

```julia
pdf(d::Compound, z::Real) -> Any

```

Compute the probability density (or mass) function.

Uses the analytic thinning closed form where one applies, otherwise the exact lattice recursion (`Discrete`-typed, a probability mass) or the exact mixture $f_Z(z) = \sum_n \mathbb{P}(N = n) f_X^{*n}(z)$ of `n`-fold closed forms (`Continuous`-typed, a density for `z > 0`). By convention `pdf(d, 0)` of a `Continuous`-typed compound is the point mass $\mathbb{P}(N = 0)$; see the `Compound` docstring's _The atom at zero_ section.

See also: [`logpdf`](/lib/internals#Distributions.logpdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(
    d::ConvolvedDistributions.Convolved,
    p::Real
) -> Any

```

Compute the quantile (inverse CDF) of the convolution.

Routes through [`convolved_quantile`](/lib/public#ConvolvedDistributions.convolved_quantile) exact where the components collapse to a named distribution (e.g. `Normal`+`Normal`, equal-scale `Gamma`, equal-rate `Exponential`). A fold that gets stuck falls back to the numeric quantile in `src/quantile.jl`, for any number of components. A `Discrete`-typed convolution instead returns an exact lattice point from an upward summation scan.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(d::Difference, p::Real) -> Any

```

Compute the quantile (inverse CDF) of the difference.

Routes through [`difference_quantile`](/lib/public#ConvolvedDistributions.difference_quantile), so a registered analytic pair (currently `Normal`-`Normal`) is answered exactly. Any other pair falls through to the `NumericSolver` arm, which inverts the `cdf` in core.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(
    d::Difference{<:Any, <:Any, <:ConvolvedDistributions.AbstractSolverMethod, Distributions.Discrete},
    p::Real
) -> Any

```

Compute the quantile (inverse CDF) of the difference.

For a `Discrete`-typed difference, returns an exact integer lattice point, with `p == 0`/`p == 1` always returning the bounds exactly. Any other case falls through to the method above.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(d::ConvolvedDistributions.Product, p::Real) -> Any

```

Compute the quantile (inverse CDF) of the product.

Routes through [`product_quantile`](/lib/public#ConvolvedDistributions.product_quantile), so a registered analytic pair (currently `LogNormal`*`LogNormal`) is answered exactly. Any other pair falls through to the `NumericSolver` arm, which inverts the `cdf` in core.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(
    d::ConvolvedDistributions.Product{<:Any, <:Any, <:ConvolvedDistributions.AbstractSolverMethod, Distributions.Discrete},
    p::Real
) -> Any

```

Compute the quantile (inverse CDF) of the product.

For a `Discrete`-typed product, returns an exact integer lattice point, with `p == 0`/`p == 1` always returning the bounds exactly. Any other case falls through to the method above.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(d::Ratio, p::Real) -> Any

```

Compute the quantile (inverse CDF) of the ratio.

Routes through [`ratio_quantile`](/lib/public#ConvolvedDistributions.ratio_quantile), so a registered analytic pair (currently `Normal`/`Normal` with both means zero, `Gamma`/`Gamma` and `Chisq`/`Chisq`) is answered exactly. Any other pair falls through to the `NumericSolver` arm, which inverts the `cdf` in core.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(d::Compound, p::Real) -> Any

```

Compute the quantile (inverse CDF) of the random sum.

Routes through [`compound_quantile`](/lib/public#ConvolvedDistributions.compound_quantile), so a registered analytic pair (the Bernoulli-thinning identities) is answered exactly. A `Continuous`-typed compound with no closed form falls through to the `NumericSolver` arm, which inverts the `cdf` in core and returns exactly `0` for `p <= pdf(count, 0)`, the atom's share of the mass.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.quantile

```julia
quantile(
    d::Compound{<:Any, <:Any, <:ConvolvedDistributions.AbstractSolverMethod, Distributions.Discrete},
    p::Real
) -> Any

```

Compute the quantile (inverse CDF) of the random sum.

For a `Discrete`-typed compound, returns an exact integer lattice point, with `p == 0`/`p == 1` always returning the bounds exactly. Any other case falls through to the method above.

See also: [`cdf`](/lib/internals#Distributions.cdf-Tuple{ConvolvedDistributions.Convolved,%20Real})

Statistics.std

```julia
std(d::ConvolvedDistributions.Convolved) -> Any

```

Standard deviation of the convolution, $\sqrt{\mathrm{Var}[X]}$.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.std

```julia
std(d::Difference) -> Any

```

Standard deviation of the difference, $\sqrt{\mathrm{Var}[Z]}$.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.std

```julia
std(d::ConvolvedDistributions.Product) -> Any

```

Standard deviation of the product, $\sqrt{\mathrm{Var}[Z]}$.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.std

```julia
std(d::Ratio) -> Any

```

Standard deviation of the ratio, delegating to the analytic ratio distribution's own standard deviation. See [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}) for when this throws.

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.std

```julia
std(d::Compound) -> Any

```

Standard deviation of the random sum, the square root of [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}).

See also: [`var`](/lib/internals#Statistics.var-Tuple{ConvolvedDistributions.Convolved}), [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::ConvolvedDistributions.Convolved) -> Any

```

Variance of the convolution: the exact sum of the component variances.

Independence makes the variance additive, $\sum_i \mathrm{Var}[X_i]$. As for [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), each component must provide an analytic `var` or the call errors.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Difference) -> Any

```

Variance of the difference: the sum of the component variances, $\mathrm{Var}[X] + \mathrm{Var}[Y]$ (independence makes the variance additive even though the means subtract).

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::ConvolvedDistributions.Product) -> Any

```

Variance of the product: $\mathbb{E}[X^2]\mathbb{E}[Y^2] - (\mathbb{E}[X]\mathbb{E}[Y])^2$ with $\mathbb{E}[W^2] = \mathrm{Var}[W] + \mathbb{E}[W]^2$, exact under independence.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Ratio) -> Any

```

Variance of the ratio, delegating to the analytic ratio distribution's own variance. See [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}) for when this throws.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})

Statistics.var

```julia
var(d::Compound) -> Any

```

Variance of the random sum, `mean(count) * var(summand) + var(count) * mean(summand)^2` by the law of total variance. Exact; no quadrature.

See also: [`mean`](/lib/internals#Statistics.mean-Tuple{ConvolvedDistributions.Convolved}), [`std`](/lib/internals#Statistics.std-Tuple{ConvolvedDistributions.Convolved})
