# Public API declarations for Julia 1.11+ (public but not exported). These form
# the surface ComposedDistributions re-exports downstream, so keep it clean.

# Convolution / difference / product / ratio distribution types, and the
# multi-base algebraic-combination family supertype they subtype. `Product`
# is public, not exported, so it never clashes with Distributions' deprecated
# exported `Product`; construct via the exported `product` verb. `Ratio` is
# exported directly (`Distributions` exports no `Ratio`), so it needs no
# `public` declaration here; `Compound` is exported for the same reason.
public Convolved, Product, AbstractConvolvedDistribution, Mixed

# Interface-contract verifiers (`TestUtils.test_convolved_interface`,
# `TestUtils.test_abstract_membership`) for downstream family members.
public TestUtils

# Solver-method supertype. `AnalyticalSolver` and `NumericSolver` are exported
# in the main module.
public AbstractSolverMethod

# Queryable evaluation path: reports which route (`:analytic` or
# `:numeric`) a Convolved/Difference/Product/Ratio will take for its density
# and CDF, without evaluating either, and the boolean convenience form.
# `is_exact` is the orthogonal predicate for whether that route
# carries any quadrature error at all: true for a closed form OR the exact
# discrete lattice/divisor fold (which reports `:numeric` route-wise).
public evaluation_path, has_closed_form, is_exact

# Pluggable integration: the default solver, the entry point, and the
# quadrature helper. `GaussLegendre` stays unexported to avoid clashing with
# `Integrals.GaussLegendre` when both are loaded; the Integrals.jl extension
# adds an `integrate` method.
public GaussLegendre, integrate, gl_integrate, is_default_payload

# The probability of an interval, for any law.
public mass, logmass

# Solver-method dispatch: the per-quantity multiple-dispatch
# extension points a downstream package (or this one) adds an analytic
# pair method to (on a tuple-typed `components` argument), plus the shared
# uniform-window CDF arithmetic a new
# distribution family plugs its `partial_expectation` into.
public convolved_cdf, convolved_logcdf, convolved_ccdf, convolved_logccdf,
    convolved_pdf, convolved_logpdf, convolved_quantile, has_point_method,
    uniform_window_cdf, uniform_window_ccdf,
    partial_expectation, upper_partial_expectation

# The same per-quantity dispatch extension points as above, for
# `Difference`: a downstream package adds its own analytic X/Y pair by
# defining a method on a two-element tuple TYPE more specific than
# `(Difference, Tuple, Real, AnalyticalSolver)`.
public difference_cdf, difference_logcdf, difference_ccdf,
    difference_logccdf, difference_pdf, difference_logpdf,
    difference_quantile

# The same per-quantity dispatch extension points as above, for
# `Product`: a downstream package adds its own analytic X/Y pair by
# defining a method on a two-element tuple TYPE more specific than
# `(Product, Tuple, Real, AnalyticalSolver)`.
public product_cdf, product_logcdf, product_ccdf, product_logccdf,
    product_pdf, product_logpdf, product_quantile

# The same per-quantity dispatch extension points as above, for `Ratio`:
# a downstream package adds its own analytic X/Y pair by defining a
# method on a two-element tuple TYPE more specific than
# `(Ratio, Tuple, Real, AnalyticalSolver)`.
public ratio_cdf, ratio_logcdf, ratio_ccdf, ratio_logccdf, ratio_pdf,
    ratio_logpdf, ratio_quantile

# The same per-quantity dispatch extension points as above, for
# `Compound`: a downstream package adds its own analytic count/summand
# pair by defining a method on a two-element tuple TYPE more specific
# than `(Compound, Tuple, Real, AnalyticalSolver)`.
public compound_cdf, compound_logcdf, compound_ccdf, compound_logccdf,
    compound_pdf, compound_logpdf, compound_quantile
# The analytic-closed-form registries each verb consults before falling
# back to pairwise collapse, the exact recursion, or numeric quadrature:
# one `*_pair` hook per operation for a two-component combination, and
# `convolve_power` / `product_power` for a k-fold repeat of one
# distribution. A downstream package adds a method to one of these for
# its own distribution type to register a closed form, rather than
# overloading a private internal.
public convolve_pair, difference_pair, product_pair, ratio_pair,
    compound_pair, convolve_power, product_power

# The probability generating function primitive, mirroring
# Distributions.jl's mgf/cf: E[s^X] for a discrete distribution, with
# closed forms, a truncated-series fallback, the structural Convolved
# product, and the structural Compound composition. Not exported so it
# never shadows a downstream `pgf` (there is no such name in
# Distributions.jl itself).
public pgf

# Of a law of offspring or of the sizes of units: the chance that a branching
# process dies out, the law of its total size, and how unequally a total is
# shared out.
public extinction_probability, chain_size, ChainSize, top_share, top_fraction

# Quantile of any law with a `cdf`, by bracketing and bisecting it, and the
# derivatives of a root found by such a search.
public cdf_bracket_quantile, root_with_derivatives

# Shared vocabulary: whether a law takes only whole numbers (`support_kind`),
# unwrap a wrapper distribution (`get_dist`, `get_dist_recursive`), the quantity
# observed of it (`observed_distribution`), the probability its event ever
# occurs (`occurrence_probability`), whether its log density carries a weight
# (`has_weight`), where its density has a corner (`density_breaks`) and how fast
# it changes (`density_scale`), what it is a mixture of (`mixture_parts`), and
# the law to compute it with (`native_law`, `has_native_law`).
# Wrapper packages add methods for their own types.
public support_kind, get_dist, get_dist_recursive, observed_distribution,
    occurrence_probability, has_weight, density_breaks, density_scale,
    mixture_parts, native_law, has_native_law

# The AD-safe CDF/PDF-family hooks live in EpiAwareADTools.jl, under the
# names (`cdf_ad_safe`, `logcdf_ad_safe`, `ccdf_ad_safe`,
# `logccdf_ad_safe`, `pdf_ad_safe`, plus the tape-strip pair `primal` /
# `primal_distribution`). Wrapper packages extend those names by depending
# on EpiAwareADTools directly; they are deliberately not re-exported here.

# The Nelder-Mead inversion and its starting point. The method is in the
# Optimization extension.
public quantile_by_optimisation, quantile_initial_guess
