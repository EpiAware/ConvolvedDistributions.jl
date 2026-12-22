# # [The product of two delays](@id product-distributions)
#
# ## Introduction
#
# A [`Product`](@ref) is the multiplicative member of the family: it builds `Z = X * Y` for independent `X` and `Y`, as when a delay is stretched by an independent multiplicative factor.
# Where [`Convolved`](@ref ConvolvedDistributions.Convolved) (see [Convolving distributions](@ref convolving-distributions)) sums two delays and [`Difference`](@ref) (see [The difference of two delays](@ref difference-distributions)) takes their signed gap, a product scales one variable by another.
#
# ### What are we going to do in this exercise
#
# 1. Overlay two component densities with their product density.
# 2. Scale a Convolved two-stage delay by an independent factor.
#
# ### What might I need to know before starting
#
# This tutorial builds on the [Getting started](@ref getting-started) overview and uses AlgebraOfGraphics.jl and CairoMakie.jl for plotting.
# No fitting or MCMC is involved; every quantity is a direct evaluation.

# ## Packages used

using ConvolvedDistributions, Distributions
using CairoMakie, AlgebraOfGraphics, DataFramesMeta

CairoMakie.activate!(type = "png", px_per_unit = 2)

# ## Two components and their product
#
# [`product`](@ref) returns the distribution of `Z = X * Y`, so both components must have non-negative support.
# The multiplier here is a dimensionless multiplicative factor rather than a delay, so the shared x-axis below is labelled "Value" rather than "Delay (days)": it is only a delay for the incubation and product curves.

incubation = Gamma(2.0, 1.0)
factor = LogNormal(0.7, 0.3)
w = product(incubation, factor)

x = 0.0:0.05:15.0
components_df = vcat(
    DataFrame(
        x = x, density = pdf.(incubation, x),
        Distribution = "Incubation (Gamma)"
    ),
    DataFrame(
        x = x, density = pdf.(factor, x),
        Distribution = "Multiplicative factor (LogNormal)"
    ),
    DataFrame(
        x = x, density = pdf(w, collect(x)),
        Distribution = "Product"
    )
)
draw(
    data(components_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Value", ylabel = "Density")
)

# The product mean is the product of the component means, and the product density is wider and heavier-tailed than either component: multiplying by an independent factor stretches the spread as well as the centre.

mean(w), std(w)

# ## Scaling a Convolved delay
#
# A [`Convolved`](@ref ConvolvedDistributions.Convolved) distribution is itself a `UnivariateDistribution`, so it can be one side of a [`product`](@ref).
# Here the two-stage delay `incubation + reporting` is scaled by an independent multiplicative factor.

reporting = LogNormal(1.0, 0.5)
d = convolved(incubation, reporting)
scaled = product(d, LogNormal(0.1, 0.25))

xn = 0.0:0.25:25.0
scaling_df = vcat(
    DataFrame(
        x = xn, density = pdf(d, collect(xn)),
        Distribution = "Two-stage delay"
    ),
    DataFrame(
        x = xn, density = pdf(scaled, collect(xn)),
        Distribution = "Scaled by factor"
    )
)
draw(
    data(scaling_df) *
        mapping(:x, :density, color = :Distribution) *
        visual(Lines, linewidth = 2);
    axis = (xlabel = "Delay (days)", ylabel = "Density")
)

# The scaled density is wider than the unscaled one, because an uncertain factor adds its own variance.
# The chance that the scaled delay is longer than ten days is

ccdf(scaled, 10.0)

# ## Summary
#
# - Multiplying two delays scales both the mean and the spread of the resulting density; the batched `pdf` and `cdf` methods evaluate a grid in one quadrature solve.
# - A [`Convolved`](@ref ConvolvedDistributions.Convolved) can be one side of a [`product`](@ref), so a multi-stage delay scales by an independent factor in one call.
# - Two `LogNormal`s have a closed-form product, and other pairs use quadrature.
#
# See also: [Convolving distributions](@ref convolving-distributions), [The difference of two delays](@ref difference-distributions).
