@doc """
    ADFixtures

Shared AD gradient scenarios and backend metadata for ConvolvedDistributions.
Used by `test/ad/runtests.jl`. Covers the `Convolved`, `Difference`,
`Product`, `Ratio`, and `Compound` densities and moments on the analytic,
numeric (Gauss-Legendre quadrature), exact discrete lattice/divisor fold
, and exact compound recursion/mixture paths, plus custom
solver payloads (a non-default
`GaussLegendre` node count and an Integrals.jl-backed solver), across the
ForwardDiff / ReverseDiff / Enzyme / Mooncake backend matrix.

The reference gradient is computed with `ForwardDiff`. It propagates its
Dual numbers through the package's own densities and matches the reverse
backends (ReverseDiff, Mooncake reverse, Enzyme reverse) to ~1e-6.
"""
module ADFixtures

# `__precompile__(false)` skips the precompile cache so the Mooncake / Enzyme
# load chain does not break the package build on CI. Negligible cost — this
# module is only loaded by the AD test.
__precompile__(false)

using ConvolvedDistributions
using ConvolvedDistributions: pgf, GaussLegendre, NumericSolver,
    extinction_probability, top_share, top_fraction, chain_size,
    occurrence_probability,
    tilted_window_cdf, tilted_window_ccdf, tilted_window_pdf, logmass
using Distributions: Distributions, Bernoulli, Beta, Binomial,
    ContinuousUnivariateDistribution,
    DiscreteNonParametric, Exponential, Gamma, Geometric, LogLogistic,
    LogNormal, NegativeBinomial, Normal, Poisson,
    Uniform, Weibull, mean, var, mgf, pdf, logpdf, cdf, logcdf, ccdf, logccdf,
    quantile, truncated, censored, MixtureModel
using ADTypes: ADTypes, AutoForwardDiff, AutoReverseDiff, AutoMooncake,
    AutoMooncakeForward, AutoEnzyme
using DifferentiationInterface: DifferentiationInterface, Constant
import DifferentiationInterfaceTest as DIT
import ForwardDiff, ReverseDiff, Mooncake, Enzyme
using Integrals: QuadGKJL
using EpiAwareADTools: EpiAwareADTools, truncated_ad_safe

export scenarios, backends, broken_scenario_names,
    backend_broken_scenarios, backend_skip_scenarios

# Unbounded continuous duck-typed component (no `<: UnivariateDistribution`)
# used to verify that `_window_quantile` and numeric quadrature handle
# custom component types across every AD backend.
struct _DuckExponential{T <: Real}
    rate::T
end
Distributions.pdf(d::_DuckExponential, x::Real) =
    x < 0 ? zero(float(d.rate + x)) : d.rate * exp(-d.rate * x)
Distributions.logpdf(d::_DuckExponential, x::Real) =
    x < 0 ? -Inf : log(d.rate) - d.rate * x
Distributions.cdf(d::_DuckExponential, x::Real) =
    x <= 0 ? zero(float(d.rate + x)) : -expm1(-d.rate * x)
Distributions.ccdf(d::_DuckExponential, x::Real) =
    x <= 0 ? one(float(d.rate + x)) : exp(-d.rate * x)
Distributions.logcdf(d::_DuckExponential, x::Real) = log(cdf(d, x))
Distributions.logccdf(d::_DuckExponential, x::Real) =
    x <= 0 ? zero(float(d.rate + x)) : -d.rate * x
Distributions.quantile(d::_DuckExponential, p::Real) = -log1p(-p) / d.rate
Distributions.params(d::_DuckExponential) = (d.rate,)
Distributions.minimum(::_DuckExponential) = 0.0
Distributions.maximum(::_DuckExponential) = Inf
Distributions.mean(d::_DuckExponential) = 1 / d.rate
Distributions.var(d::_DuckExponential) = 1 / d.rate^2
Base.eltype(::Type{<:_DuckExponential}) = Float64

# A mixing law that is not a `Distribution` and has no `quantile`: it gives
# `mixed` the methods it calls and a `map_params`, which is what a duck-typed
# law needs under AD.
struct _DuckLaw{D}
    law::D
end
Distributions.pdf(d::_DuckLaw, x::Real) = pdf(d.law, x)
Distributions.cdf(d::_DuckLaw, x::Real) = cdf(d.law, x)
Distributions.minimum(d::_DuckLaw) = Distributions.minimum(d.law)
Distributions.maximum(d::_DuckLaw) = Distributions.maximum(d.law)
Distributions.mean(d::_DuckLaw) = mean(d.law)
Distributions.var(d::_DuckLaw) = var(d.law)
function EpiAwareADTools.map_params(g::G, d::_DuckLaw) where {G}
    return _DuckLaw(EpiAwareADTools.map_params(g, d.law))
end

# An `Exponential` delay that starts at `open` and can no longer happen after
# `close`, so its density jumps at both and the total mass is below one.
struct _GatedExponential{T <: Real} <: ContinuousUnivariateDistribution
    scale::T
    open::T
    close::T
end
Distributions.params(d::_GatedExponential) = (d.scale, d.open, d.close)
Distributions.minimum(::_GatedExponential) = 0.0
Distributions.maximum(::_GatedExponential) = Inf
Distributions.insupport(::_GatedExponential, x::Real) = x >= 0
function Distributions.pdf(d::_GatedExponential, x::Real)
    p = exp(-(x - d.open) / d.scale) / d.scale
    return d.open <= x < d.close ? p : zero(p)
end
Distributions.logpdf(d::_GatedExponential, x::Real) = log(pdf(d, x))
function Distributions.cdf(d::_GatedExponential, x::Real)
    p = -expm1(-(x - d.open) / d.scale)
    top = -expm1(-(d.close - d.open) / d.scale)
    return x < d.open ? zero(p) : x < d.close ? p : oftype(p, top)
end
Distributions.ccdf(d::_GatedExponential, x::Real) = 1 - cdf(d, x)
ConvolvedDistributions.occurrence_probability(d::_GatedExponential) =
    cdf(d, d.close)
ConvolvedDistributions.density_breaks(d::_GatedExponential) =
    (d.open, d.close)

# `contexts` is a tuple of `Constant`-wrapped data passed positionally to DI's
# `gradient` and to the differentiated function.
function _reference(f, θ, contexts)
    return DifferentiationInterface.gradient(
        f, AutoForwardDiff(), θ, contexts...
    )
end

@doc """
    backends()

AD backends tested, as `(; name, backend)` named tuples. The `name` is what
`test/ad/scenarios.jl` selects by tag.
"""
function backends()
    return [
        (name = "ForwardDiff", backend = AutoForwardDiff()),
        (
            name = "ReverseDiff (tape)",
            backend = AutoReverseDiff(compile = false),
        ),
        (
            name = "ReverseDiff (compiled)",
            backend = AutoReverseDiff(compile = true),
        ),
        (
            name = "Mooncake reverse",
            backend = AutoMooncake(config = nothing),
        ),
        (name = "Mooncake forward", backend = AutoMooncakeForward()),
        (
            name = "Enzyme reverse",
            backend = AutoEnzyme(
                mode = Enzyme.Reverse
            ),
        ),
        (
            name = "Enzyme forward",
            backend = AutoEnzyme(
                mode = Enzyme.Forward
            ),
        ),
    ]
end

"Scenario names broken on every backend."
broken_scenario_names() = String[]

# Name of the Integrals.jl-backed solver scenario. Every backend
# differentiates it: the adaptive QuadGK pass only locates segment edges on
# primal values, and the integral is a fixed-node sum on those segments.
const _QUADGKJL_SCENARIO = "Convolved Gamma+LogNormal QuadGKJL numerical"

"Per-backend broken scenario names (`Dict{String, Set{String}}`)."
backend_broken_scenarios() = Dict{String, Set{String}}()

"Per-backend scenario names too unstable to run at all."
backend_skip_scenarios() = Dict{String, Set{String}}()

@doc """
    scenarios(; with_reference::Bool = false, category::Symbol = :marginal)

The AD gradient scenarios. Each is a `DIT.Scenario{:gradient, :out}` whose
`res1` carries a ForwardDiff reference when `with_reference = true`. All
scenarios sit in one group, so `category` is accepted for the harness contract
but unused.
"""
function scenarios(; with_reference::Bool = false, category::Symbol = :marginal)
    obs = [0.5, 1.2, 2.5, 3.8, 5.1]

    out = DIT.Scenario{:gradient, :out}[]

    function _push!(name, f, θ₀, contexts)
        res1 = with_reference ? _reference(f, θ₀, contexts) : nothing
        prep_args = (; x = θ₀, contexts = contexts)
        return push!(
            out,
            res1 === nothing ?
                DIT.Scenario{:gradient, :out}(
                    f, θ₀, contexts...; prep_args = prep_args, name = name
                ) :
                DIT.Scenario{:gradient, :out}(
                    f, θ₀, contexts...;
                    res1 = res1, prep_args = prep_args, name = name
                )
        )
    end

    # Both densities are rough at zero, so the quadrature runs on the log
    # distance from each end of its window and closes it with component masses.
    _push!(
        "Convolved Gamma+Weibull rough ends numerical",
        (θ, x) -> begin
            d = convolved(
                Gamma(θ[1], θ[2]), Weibull(θ[3], θ[4]);
                method = NumericSolver()
            )
            cdf(d, x) + pdf(d, x) + logccdf(d, 40x)
        end,
        [0.4, 1.0, 0.7, 2.0], (Constant(1.5),)
    )

    # The survival of each operation, integrated directly in the upper tail.
    _push!(
        "Difference, Product and Ratio numerical logccdf",
        (θ, x) -> begin
            a, b = Gamma(θ[1], θ[2]), Gamma(θ[3], θ[4])
            m = NumericSolver()
            logccdf(difference(a, b; method = m), x) +
                logccdf(product(a, b; method = m), x) +
                logccdf(ratio(a, b; method = m), x)
        end,
        [0.6, 1.0, 1.4, 0.5], (Constant(20.0),)
    )

    # Convolved (sum of independent delays). The analytic Normal+Normal pair
    # differentiates through `Distributions.convolve`; the Gamma+LogNormal pair
    # has no analytic convolution and exercises the AD-safe numeric quadrature
    # path. Literal constructors keep Enzyme forward working.
    _push!(
        "Convolved Normal+Normal analytical",
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    Normal(θ[1], θ[2]), Normal(0.0, 1.0)
                ), x
            ), obs
        ),
        [1.0, 2.0], (Constant(obs),)
    )
    _push!(
        "Convolved Gamma+LogNormal numerical",
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), x
            ), obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )
    # The derivative of a narrow Gamma in its shape, which has a large value.
    _push!(
        "Convolved narrow Gamma+LogNormal cdf",
        (θ, xs) -> sum(
            x -> cdf(convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)), x), xs
        ),
        [400.0, 0.005], (Constant([2.5, 3.7, 6.0]),)
    )
    # A non-default GaussLegendre payload routes through the pluggable
    # `integrate(solver, …)` contract instead of the native quadrature's
    # fast path, but reduces through the same AD-safe weighted-sum
    # reduction, so every backend should differentiate it exactly like the
    # scenario above.
    _push!(
        "Convolved Gamma+LogNormal custom GaussLegendre payload numerical",
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4);
                    method = NumericSolver(GaussLegendre(; n = 128))
                ),
                x
            ),
            obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )
    # An Integrals.jl-backed solver routes the integration window through
    # adaptive QuadGK breakpoints and a fixed-node sum on each segment.
    _push!(
        _QUADGKJL_SCENARIO,
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4);
                    method = NumericSolver(QuadGKJL())
                ),
                x
            ),
            obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )
    # Gamma as the INTEGRATION (last) component. The numeric quadrature clamps
    # the infinite window with a quantile of the last component; a trailing
    # `Gamma` would route that quantile through `gamma_inc_inv`, which Enzyme
    # cannot differentiate. `_window_quantile` computes the endpoint on
    # AD-stripped params, so the bound is a non-differentiated constant and
    # every backend differentiates the logpdf. The differentiated parameters
    # are on the trailing Gamma so the gradient flows through the integration
    # component, not just `rest`.
    _push!(
        "Convolved LogNormal+Gamma numerical",
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    LogNormal(0.5, 0.4), Gamma(θ[1], θ[2])
                ), x
            ), obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )
    # Unbounded duck-typed component (not `<: UnivariateDistribution`) in
    # the integration slot: `_window_quantile` must shield Mooncake reverse
    # and forward from tracing its `try/catch` / primal rebuild.
    _push!(
        "Convolved Normal+DuckExponential unbounded duck numerical",
        (θ, obs) -> sum(
            x -> logpdf(
                convolved(
                    Normal(θ[1], 1.0), _DuckExponential(θ[2])
                ), x
            ), obs
        ),
        [0.5, 1.5], (Constant(obs),)
    )
    # Batched vector logpdf: one composite-quadrature
    # solve for the whole batch, differentiated through the VECTOR
    # method rather than a scalar sum. W.r.t. parameters the final
    # clamp/convert must promote with the quadrature result type;
    # w.r.t. the evaluation points the accumulator must not mutate
    # tracked storage.
    _push!(
        "Convolved Gamma+LogNormal batched logpdf wrt params",
        (θ, obs) -> sum(
            logpdf(
                convolved(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), obs
            )
        ),
        [2.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Convolved Gamma+LogNormal batched logpdf wrt points",
        (x, _obs) -> sum(
            logpdf(
                convolved(
                    Gamma(2.0, 1.0), LogNormal(0.5, 0.4)
                ), x
            )
        ),
        copy(obs), (Constant(obs),)
    )
    # The difference peaks inside its support, where the integral splits.
    _push!(
        "Convolved Gamma+Difference(LogNormal,LogNormal) heavy logcdf",
        (θ, x) -> begin
            # A small rule keeps the ReverseDiff tape small.
            method = NumericSolver(GaussLegendre(; n = 6))
            gap = difference(
                LogNormal(θ[2], θ[3]), LogNormal(1.0, 3.0); method
            )
            logcdf(convolved(Gamma(θ[1], 2.0), gap; method), x)
        end,
        [2.5, 1.0, 3.0], (Constant(3.0),)
    )
    # Convolved analytic moments: mean/var are the sums of the component
    # moments, so the gradient flows through each component's closed-form
    # `mean`/`var`. The `obs` context is unused but keeps the scenario shape
    # uniform.
    _push!(
        "Convolved Gamma+Normal mean+var moments",
        (θ, _obs) -> let d = convolved(
                Gamma(θ[1], θ[2]), Normal(θ[3], θ[4])
            )
            mean(d) + var(d)
        end,
        [2.0, 1.5, -0.5, 0.8], (Constant(obs),)
    )

    # Uniform-window closed form: `AnalyticalSolver` is the default,
    # so these exercise the `convolved_cdf`/`convolved_pdf`/
    # `convolved_logpdf` methods in src/uniform_window.jl (Gamma/
    # LogNormal/Weibull + Uniform for cdf; any delay + Uniform for
    # pdf/logpdf).
    cdf_obs = [0.5, 1.5, 3.0]
    # Several probabilities of one law for each of several days, from whichever
    # tail keeps its digits. What Enzyme stores for a day has to stay small.
    function log_mass(d, x)
        below = cdf(d, x)
        mass = below > 0.5 ? ccdf(d, x) - ccdf(d, x + 1) : cdf(d, x + 1) - below
        mass > 0 && return log(mass)
        below = logcdf(d, x)
        below > log(0.5) && return logccdf(d, x) - logccdf(d, x + 1)
        return logcdf(d, x + 1) - below
    end
    _push!(
        "Convolved Uniform+gated delay log masses of several days",
        (θ, xs) -> sum(xs) do x
            gated = _GatedExponential(θ[1], θ[2], θ[3])
            return log_mass(convolved(Uniform(0.0, 1.0), gated), x)
        end,
        [2.0, 1.0, 3.0], (Constant([1.5, 2.2]),)
    )
    # The times of the gate move the pieces the integral is taken over.
    _push!(
        "Convolved gated delay+Gamma pdf and cdf",
        (θ, xs) -> begin
            gated = _GatedExponential(θ[1], θ[2], θ[3])
            delay = Gamma(θ[4], 1.0)
            sum(xs) do x
                return logpdf(convolved(delay, gated), x) +
                    logcdf(convolved(gated, delay), x)
            end
        end,
        [2.0, 1.0, 3.0, 2.0], (Constant([1.7, 3.4, 6.0]),)
    )
    _push!(
        "Convolved Gamma+Uniform closed-form logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), x
            ),
            xs
        ),
        [2.0, 1.5], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved LogNormal+Uniform closed-form logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, 3.0)), x
            ),
            xs
        ),
        [1.5, 0.5], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved Weibull+Uniform closed-form logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(Weibull(θ[1], θ[2]), Uniform(0.0, 1.5)), x
            ),
            xs
        ),
        [1.5, 2.0], (Constant(cdf_obs),)
    )
    # Separate scales that are equal at the test point, where the two laws merge
    # into one.
    _push!(
        "Convolved Gamma+Gamma equal separate scales logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(Gamma(θ[1], θ[2]), Gamma(θ[3], θ[4])), x
            ),
            xs
        ),
        [0.8, 2.0, 1.5, 2.0], (Constant(cdf_obs),)
    )
    # Delays whose mean is far larger than the points, or overflows.
    _push!(
        "Convolved heavy tail+Uniform closed-form logccdf",
        (θ, xs) -> begin
            window = Uniform(0.0, 1.0)
            delays = (
                LogNormal(θ[1], θ[2]), LogNormal(θ[1], 5 * θ[2]),
                Weibull(θ[3], θ[1]), Distributions.Pareto(θ[4], θ[1]),
                Distributions.InverseGamma(θ[4], θ[1]),
            )
            sum(d -> sum(x -> logccdf(convolved(d, window), x), xs), delays)
        end,
        [1.5, 9.0, 0.05, 1.2], (Constant([3.0, 20.0, 1.0e4]),)
    )
    # The uniform-window mass of a `Convolved` delay that has no closed form,
    # at an observation of 0 and at positive ones. The delay's parameter type
    # comes from `partype`, which has to carry the `Dual` or tracked parameter.
    _push!(
        "Uniform-window cdf of a Convolved Gamma+LogNormal delay",
        (θ, xs) -> let c = convolved(Gamma(θ[1], 1.0), LogNormal(θ[2], 0.5))
            sum(
                x -> ConvolvedDistributions.uniform_window_cdf(
                    c, Uniform(0.0, 1.0), x,
                    t -> ConvolvedDistributions.gl_integrate(
                        u -> u * pdf(c, u), zero(t), t
                    )
                ),
                xs
            )
        end,
        [2.0, 0.3], (Constant([0.0, 0.5, 3.0]),)
    )
    # Points one window width apart share a CDF, with the window fitted too.
    _push!(
        "Convolved Gamma+Uniform batched cdf wrt delay and window",
        (θ, xs) -> begin
            window = Uniform(θ[3], θ[3] + θ[4])
            sum(abs2, cdf(convolved(Gamma(θ[1], θ[2]), window), xs))
        end,
        [2.0, 1.3, 0.0, 1.0], (Constant([0.4, 1.0, 2.0, 3.0, 5.0]),)
    )
    # Batched cdf through the same closed form (scalar and batched paths
    # are separate `cdf` methods -- see src/Convolved.jl -- so both need
    # a differentiated check).
    _push!(
        "Convolved Gamma+Uniform closed-form batched cdf",
        (θ, xs) -> sum(
            cdf(convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), xs)
        ),
        [2.0, 1.5], (Constant(cdf_obs),)
    )
    # Days of a delay cut off at bounds that are fitted too: inside them, across
    # them and beyond.
    _push!(
        "Convolved truncated and censored delay+Uniform logccdf",
        (θ, xs) -> begin
            law, window = LogNormal(θ[1], θ[2]), Uniform(0.0, 1.0)
            cut = convolved(truncated(law, θ[3], θ[4]), window)
            held = convolved(censored(law, θ[3], θ[4]), window)
            sum(logccdf(cut, xs)) + logcdf(cut, xs[2]) +
                sum(logccdf(held, xs)) + logcdf(held, xs[2])
        end,
        [1.0, 0.5, 0.7, 8.0], (Constant([0.4, 1.3, 3.0, 8.5]),)
    )
    # The last day is far enough out for the mass to underflow.
    _push!(
        "Convolved delay+Uniform log mass of days",
        (θ, days) -> begin
            window = Uniform(0.0, θ[4])
            sum((Gamma(θ[1], θ[2]), LogNormal(θ[3], θ[2]))) do delay
                d = convolved(delay, window)
                return sum(x -> logmass(d, x, x + 1), days)
            end
        end,
        [2.0, 0.4, 1.0, 1.0], (Constant([-0.5, 1.0, 2.0, 400.0]),)
    )
    # The generic uniform-window density: `convolved_pdf`/
    # `convolved_logpdf` dispatch on any delay + `Uniform`. Gamma+Uniform
    # exercises the cancellation-guarded density; Normal+Uniform exercises
    # the density alongside its closed-form CDF below.
    _push!(
        "Convolved Gamma+Uniform closed-form logpdf",
        (θ, xs) -> sum(
            x -> logpdf(
                convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0)), x
            ),
            xs
        ),
        [2.0, 1.5], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved Normal+Uniform closed-form pdf",
        (θ, xs) -> sum(
            x -> pdf(
                convolved(Normal(θ[1], θ[2]), Uniform(0.0, 2.0)), x
            ),
            xs
        ),
        [1.0, 0.5], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved Normal+Uniform closed-form logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(Normal(θ[1], θ[2]), Uniform(0.0, 2.0)), x
            ),
            xs
        ),
        [1.0, 0.5], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved Exponential+Uniform closed-form logcdf",
        (θ, xs) -> sum(
            x -> logcdf(
                convolved(Exponential(θ[1]), Uniform(0.0, 2.0)), x
            ),
            xs
        ),
        [2.0], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_cdf Gamma closed-form",
        (θ, xs) -> sum(
            x -> tilted_window_cdf(
                Gamma(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [2.0, 1.5, 0.25], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_cdf Gamma stationary r=0",
        (θ, xs) -> sum(
            x -> tilted_window_cdf(
                Gamma(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [2.0, 1.5, 0.0], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_pdf Gamma stationary r=0",
        (θ, xs) -> sum(
            x -> tilted_window_pdf(
                Gamma(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [2.0, 1.5, 0.0], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_cdf Weibull",
        (θ, xs) -> sum(
            x -> tilted_window_cdf(
                Weibull(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [1.5, 2.0, 0.25], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_ccdf Weibull",
        (θ, xs) -> sum(
            x -> tilted_window_ccdf(
                Weibull(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [1.5, 2.0, -0.3], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_cdf LogNormal",
        (θ, xs) -> sum(
            x -> tilted_window_cdf(
                LogNormal(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [0.5, 0.6, -0.3], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_pdf LogNormal",
        (θ, xs) -> sum(
            x -> tilted_window_pdf(
                LogNormal(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [0.5, 0.6, 0.25], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_ccdf LogLogistic",
        (θ, xs) -> sum(
            x -> tilted_window_ccdf(
                LogLogistic(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [2.0, 3.0, 0.25], (Constant(cdf_obs),)
    )
    _push!(
        "Convolved tilted_window_pdf LogLogistic",
        (θ, xs) -> sum(
            x -> tilted_window_pdf(
                LogLogistic(θ[1], θ[2]), 0.0, 2.0, θ[3], x
            ),
            xs
        ),
        [2.0, 3.0, -0.3], (Constant(cdf_obs),)
    )
    # Delays with point masses at the censoring points, which are fitted too.
    mass_obs = [0.9, 2.7, 4.4]
    _push!(
        "Convolved censored(Gamma)+Uniform logpdf",
        (θ, xs) -> sum(
            logpdf(
                convolved(
                    censored(Gamma(θ[1], θ[2]); lower = θ[3], upper = θ[4]),
                    Uniform(0.0, 1.0)
                ), xs
            )
        ),
        [2.0, 1.0, 0.5, 4.0], (Constant(mass_obs),)
    )
    _push!(
        "Convolved censored(LogNormal)+Gamma numeric cdf",
        (θ, xs) -> sum(
            cdf(
                convolved(
                    censored(LogNormal(θ[1], θ[2]); upper = θ[3]),
                    Gamma(θ[4], 1.5)
                ), xs
            )
        ),
        [0.1, 0.9, 3.0, 2.2], (Constant(mass_obs),)
    )
    _push!(
        "Difference Gamma-censored(LogNormal) numeric logpdf",
        (θ, xs) -> sum(
            x -> logpdf(
                difference(
                    Gamma(θ[4], 1.5),
                    censored(LogNormal(θ[1], θ[2]); lower = θ[3])
                ), x
            ), xs
        ),
        [0.1, 0.9, 0.6, 2.2], (Constant(mass_obs),)
    )
    _push!(
        "Convolved mixture of censored(LogNormal)+Gamma cdf",
        (θ, xs) -> sum(
            cdf(
                convolved(
                    MixtureModel(
                        [
                            censored(LogNormal(θ[1], 0.9); lower = θ[2]),
                            censored(LogNormal(θ[3], 0.5); lower = θ[2]),
                        ], [0.4, 0.6]
                    ), Gamma(2.0, 1.5)
                ), xs
            )
        ),
        [0.1, 0.6, 1.2], (Constant(mass_obs),)
    )
    # The first two points are inside the first window.
    for (name, make, θ0) in (
            ("Exponential", θ -> Exponential(θ[1]), [1.5, 1.0]),
            ("LogLogistic", θ -> LogLogistic(θ[1], θ[2]), [2.0, 3.0, 1.0]),
        )
        _push!(
            "Convolved $name+Uniform first window logpdf",
            (θ, xs) -> sum(
                logpdf(
                    convolved(make(θ), Uniform(0.0, θ[end])), xs
                )
            ),
            θ0, (Constant([0.3, 0.8, 1.7]),)
        )
    end
    # The window of the first point starts exactly at the shift of the delay.
    _push!(
        "Convolved shifted Gamma+Uniform ccdf at the shift",
        (θ, xs) -> sum(
            x -> ccdf(
                convolved(
                    θ[1] + Gamma(θ[2], 1.0), Uniform(θ[3], θ[3] + θ[4])
                ), x
            ),
            xs
        ),
        [0.5, 2.0, 0.5, 1.0], (Constant([2.0, 3.0]),)
    )
    # The second point is the end of the window exactly.
    _push!(
        "Convolved tilted_window_ccdf quadrature window end",
        (θ, xs) -> sum(
            x -> tilted_window_ccdf(
                Gamma(θ[1], θ[2]), 0.0, θ[4], θ[3], x;
                method = NumericSolver()
            ),
            xs
        ),
        [2.1, 1.3, -0.5, 2.0], (Constant([0.5, 2.0, 4.5]),)
    )
    si_obs = [1.5, 4.0, 7.5]
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier logpdf",
        (θ, xs) -> sum(
            x -> logpdf(
                convolved(
                    Gamma(θ[1], θ[2]),
                    difference(Gamma(θ[3], θ[4]), Gamma(θ[3], θ[4]))
                ),
                x
            ),
            xs
        ),
        [2.5, 2.0, 3.0, 1.5], (Constant(si_obs),)
    )
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier batched cdf",
        (θ, xs) -> sum(
            cdf(
                convolved(
                    Gamma(θ[1], θ[2]),
                    difference(Gamma(θ[3], θ[4]), Gamma(θ[3], θ[4]))
                ),
                xs
            )
        ),
        [2.5, 2.0, 3.0, 1.5], (Constant(si_obs),)
    )
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier wrt x",
        (x) -> logpdf(
            convolved(
                Gamma(2.5, 2.0),
                difference(Gamma(3.0, 1.5), Gamma(3.0, 1.5))
            ),
            x[1]
        ),
        [3.0], ()
    )
    _push!(
        "Convolved LogNormal+Difference(Gamma,Gamma) Fourier cdf",
        (θ, xs) -> sum(
            x -> cdf(
                convolved(
                    LogNormal(θ[1], θ[2]),
                    difference(Gamma(θ[3], θ[4]), Gamma(θ[3], θ[4]))
                ),
                x
            ),
            xs
        ),
        [1.2, 0.4, 2.5, 1.5], (Constant(si_obs),)
    )
    # Each observation re-evaluates the non-closed-form leaf grids, so a tape
    # that holds a table per call grows with the number of observations (several
    # gigabytes on Mooncake reverse before the tables were kept off the tape).
    many_obs = collect(range(-1.0, 8.0; length = 10))
    _push!(
        "Convolved LogNormal+Difference(LN,LN) Fourier logpdf, many obs",
        (θ, xs) -> begin
            shared_leaf = LogNormal(θ[3], θ[4])
            d = convolved(
                LogNormal(θ[1], θ[2]), difference(shared_leaf, shared_leaf)
            )
            return sum(x -> logpdf(d, x), xs)
        end,
        [0.5, 0.4, 0.3, 0.4], (Constant(many_obs),)
    )

    # Difference (Z = X - Y), the dual of Convolved. The analytic Normal-Normal
    # pair differentiates through the closed-form difference; the
    # Gamma-LogNormal pairs exercise the numeric cross-correlation quadrature.
    # Two pairs cover gradients through the minuend X and the subtrahend Y:
    # when Y is the unbounded-above integration factor the upper quadrature
    # window is a quantile of the differentiated component, so the window-clamp
    # must stay off the AD path (`_window_quantile` shields).
    _push!(
        "Difference Normal-Normal analytical",
        (θ, obs) -> sum(
            z -> logpdf(
                difference(
                    Normal(θ[1], θ[2]), Normal(0.0, 1.0)
                ), z
            ), obs
        ),
        [1.0, 2.0], (Constant(obs),)
    )
    _push!(
        "Difference Gamma-LogNormal numerical wrt X",
        (θ, obs) -> sum(
            z -> logpdf(
                difference(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Difference LogNormal-Gamma numerical wrt Y",
        (θ, obs) -> sum(
            z -> logpdf(
                difference(
                    LogNormal(0.5, 0.4), Gamma(θ[1], θ[2])
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Difference Gamma-Normal mean+var moments",
        (θ, _obs) -> let d = difference(
                Gamma(θ[1], θ[2]), Normal(θ[3], θ[4])
            )
            mean(d) + var(d)
        end,
        [3.0, 1.5, 2.0, 0.5], (Constant(obs),)
    )

    # Product (Z = X * Y), the Mellin-convolution member (non-negative
    # supports). The analytic LogNormal*LogNormal pair differentiates
    # through the closed-form product; the Gamma/LogNormal pairs exercise
    # the numeric Mellin quadrature. Two pairs cover gradients through
    # the multiplicand X and the multiplier Y: Y is the integration
    # component, whose zero lower support end and unbounded upper end are
    # both clamped to extreme quantiles of the differentiated component,
    # so the window clamp must stay off the AD path (`_window_quantile`
    # shields, as for Difference).
    _push!(
        "Product LogNormal*LogNormal analytical",
        (θ, obs) -> sum(
            z -> logpdf(
                product(
                    LogNormal(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), z
            ), obs
        ),
        [1.0, 0.3], (Constant(obs),)
    )
    _push!(
        "Product Gamma*LogNormal numerical wrt X",
        (θ, obs) -> sum(
            z -> logpdf(
                product(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Product LogNormal*Gamma numerical wrt Y",
        (θ, obs) -> sum(
            z -> logpdf(
                product(
                    LogNormal(0.5, 0.4), Gamma(θ[1], θ[2])
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Product Gamma*LogNormal mean+var moments",
        (θ, _obs) -> let d = product(
                Gamma(θ[1], θ[2]), LogNormal(θ[3], θ[4])
            )
            mean(d) + var(d)
        end,
        [3.0, 1.5, 0.5, 0.4], (Constant(obs),)
    )

    # Exact discrete lattice fold: integer observation points
    # select the lattice route rather than quadrature. Poisson+Geometric
    # has no registered analytic pair, so it exercises the lattice fold
    # with a gradient in the Poisson rate (the differentiated
    # parameter); Geometric stays fixed so the scenario has one free
    # parameter, matching the analytical scenario's shape.
    obs_discrete = [0.0, 1.0, 2.0, 3.0, 4.0]
    _push!(
        "Convolved Poisson+Geometric lattice",
        (θ, ks) -> sum(
            k -> logpdf(convolved(Poisson(θ[1]), Geometric(0.3)), k), ks
        ),
        [2.0], (Constant(obs_discrete),)
    )
    # NegativeBinomial+Poisson, both differentiated
    # (one parameter per component), on the lattice route.
    _push!(
        "Convolved NegativeBinomial+Poisson lattice (#85)",
        (θ, ks) -> sum(
            k -> logpdf(
                convolved(NegativeBinomial(5.0, θ[1]), Poisson(θ[2])), k
            ),
            ks
        ),
        [0.5, 2.0], (Constant(obs_discrete),)
    )
    # Poisson+Poisson is newly analytic: the closed-form Poisson
    # convolution differentiates through both rates.
    _push!(
        "Convolved Poisson+Poisson analytical (#89)",
        (θ, ks) -> sum(
            k -> logpdf(convolved(Poisson(θ[1]), Poisson(θ[2])), k), ks
        ),
        [2.0, 1.5], (Constant(obs_discrete),)
    )
    # A difference and a product of two counts, which have no closed form, are
    # exact sums over one of them.
    _push!(
        "Difference Poisson-Geometric lattice",
        (θ, ks) -> sum(
            k -> logpdf(difference(Poisson(θ[1]), Geometric(0.3)), k), ks
        ),
        [2.0], (Constant(obs_discrete),)
    )
    _push!(
        "Convolved truncated Poisson+NegativeBinomial lattice",
        (θ, ks) -> sum(ks) do k
            d = convolved(
                truncated(Poisson(2.0); lower = 1),
                NegativeBinomial(θ[1], θ[2])
            )
            logpdf(d, k + 1) + cdf(d, k + 1)
        end,
        [2.0, 0.4], (Constant(obs_discrete),)
    )
    _push!(
        "Convolved truncated_ad_safe Poisson+Geometric lattice",
        (θ, ks) -> sum(ks) do k
            d = convolved(
                truncated_ad_safe(Poisson(θ[1]); lower = 1), Geometric(θ[2])
            )
            logpdf(d, k + 1) + ccdf(d, k + 1)
        end,
        [2.0, 0.3], (Constant(obs_discrete),)
    )
    _push!(
        "Difference and Product Poisson lattice cdf",
        (θ, ks) -> sum(ks) do k
            a, b = Poisson(θ[1]), Poisson(θ[2])
            return cdf(difference(a, b), k) + cdf(product(a, b), k)
        end,
        [5.0, 4.0], (Constant([0, 2, 6]),)
    )
    _push!(
        "Product Poisson*Poisson lattice",
        (θ, ks) -> sum(
            k -> logpdf(product(Poisson(θ[1]), Poisson(θ[2])), k), ks
        ),
        [2.0, 1.5], (Constant(obs_discrete),)
    )

    # Mixed discrete/continuous fold: exactly one component
    # (Poisson) is integer-lattice discrete, the other (Normal)
    # genuinely continuous, so the combination is typed `Continuous`
    # (`_component_support`) but folds exactly by summing the Normal
    # density over the Poisson's own lattice rather than falling into
    # quadrature over a comb of point masses. Both the discrete rate and
    # a continuous parameter are differentiated: the rate flows through
    # the summed pmf weights, the mean through the pointwise Normal
    # density each weight multiplies.
    _push!(
        "Convolved Poisson+Normal mixed fold (#115)",
        (θ, xs) -> sum(
            x -> logpdf(convolved(Poisson(θ[1]), Normal(θ[2], 1.0)), x), xs
        ),
        [3.0, 0.0], (Constant(obs),)
    )

    # The mixed fold with a continuous side bounded below: lattice points
    # that would evaluate the Gamma density below zero are excluded from
    # the sum, since reverse-mode backends carry a `NaN` shape derivative
    # through such an evaluation even though its value is zero.
    _push!(
        "Convolved Poisson+Gamma+LogNormal mixed fold",
        (θ, xs) -> sum(xs) do x
            d = convolved(Poisson(θ[1]), Gamma(θ[2], 1.0), LogNormal(θ[3], 0.5))
            logpdf(d, x) + logccdf(d, x)
        end,
        [2.0, 1.5, 0.2], (Constant([1.3, 5.2]),)
    )
    # Most values of the count put the delay past its bulk.
    _push!(
        "Convolved Poisson+Gamma mixed fold with a large count",
        (θ, xs) -> sum(xs) do x
            d = convolved(Poisson(θ[1]), Gamma(θ[2], θ[3]))
            logpdf(d, x) + logcdf(d, x) + logccdf(d, x)
        end,
        [80.0, 2.5, 1.2], (Constant([70.3, 95.0]),)
    )
    _push!(
        "Difference and Product of a Poisson+Exponential numerical",
        (θ, xs) -> sum(xs) do x
            both = convolved(Poisson(θ[1]), Exponential(θ[2]))
            other = Gamma(θ[3], 0.4)
            logpdf(difference(both, other), x) + logcdf(product(both, other), x)
        end,
        [2.0, 1.0, 3.0], (Constant([1.6, 3.3]),)
    )
    _push!(
        "Convolved Poisson+Gamma mixed fold",
        (θ, xs) -> sum(
            x -> logpdf(convolved(Poisson(θ[1]), Gamma(θ[2], 1.0)), x), xs
        ),
        [3.0, 2.0], (Constant(obs),)
    )

    # A difference folds each argument order its own way: a discrete minuend
    # reads the other side's upper tail in the CDF.
    _push!(
        "Difference Poisson-Normal mixed fold",
        (θ, xs) -> sum(xs) do x
            d = difference(Poisson(θ[1]), Normal(θ[2], 1.0))
            logpdf(d, x) + logcdf(d, x)
        end,
        [3.0, 0.5], (Constant(obs),)
    )
    _push!(
        "Difference Gamma-Poisson mixed fold",
        (θ, xs) -> sum(xs) do x
            d = difference(Gamma(θ[1], 1.0), Poisson(θ[2]))
            logpdf(d, x) + logcdf(d, x)
        end,
        [2.0, 3.0], (Constant(obs),)
    )

    # In a far tail the terms that count are not where the lattice has its mass.
    _push!(
        "Mixed fold survival in a far tail",
        (θ, xs) -> sum(xs) do x
            logccdf(convolved(Poisson(θ[1]), LogNormal(θ[2], 0.6)), x)
        end,
        [3.0, 0.5], (Constant([4.5, 24.9, 48.3]),)
    )

    # The point mass of a discrete subtrahend counts at the point itself.
    _push!(
        "Difference Poisson-DiscreteNonParametric mixed fold",
        (θ, xs) -> sum(xs) do x
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[2], 1 - θ[2]])
            logcdf(difference(Poisson(θ[1]), atoms), x)
        end,
        [3.0, 0.4], (Constant([0.5, 1.5, 3.2]),)
    )

    # Points that rounding moves off the masses.
    _push!(
        "Poisson+DiscreteNonParametric mixed fold on rounded masses",
        (θ, xs) -> sum(xs) do x
            atoms = DiscreteNonParametric([0.1, 0.3], [θ[2], 1 - θ[2]])
            d = convolved(Poisson(θ[1]), atoms)
            logpdf(d, x) + logcdf(d, x)
        end,
        [3.0, 0.4], (Constant([1.1, 2.3, 4.1]),)
    )

    # The discrete factor of a product is truncated above zero, and its
    # parameters are fixed: Distributions.jl does not differentiate a
    # truncated Poisson.
    _push!(
        "Product Poisson*Gamma mixed fold",
        (θ, xs) -> sum(xs) do x
            d = product(
                truncated(Poisson(3.0), 1, 15), Gamma(θ[1], θ[2])
            )
            logpdf(d, x) + logcdf(d, x)
        end,
        [2.0, 1.0], (Constant(obs),)
    )

    # Finite-support discrete components (`DiscreteNonParametric`). Two
    # atom sets collapse to one by enumeration, with the grouping of
    # coincident atoms done on primal values and the weights summed
    # without mutating any array; an atom set next to a continuous
    # component is a finite mixture of shifted copies. The atom weights
    # are the differentiated parameters (normalised inside the function
    # so every backend sees a valid probability vector), plus the Gamma
    # shape for the mixture. The atoms sit off the observation grid so no
    # shifted Gamma is evaluated at its own support end, where the shape
    # derivative is `0 * log(0)`.
    _push!(
        "Convolved DiscreteNonParametric+DiscreteNonParametric collapse",
        (θ, obs) -> begin
            w = θ ./ sum(θ)
            a = DiscreteNonParametric([0.0, 1.0, 2.0], w)
            d = convolved(a, a)
            sum(x -> logpdf(d, x), (1.0, 2.0, 3.0))
        end,
        [0.2, 0.3, 0.5], (Constant(obs),)
    )
    _push!(
        "Convolved DiscreteNonParametric+Gamma shift mixture",
        (θ, obs) -> begin
            w = θ[1:3] ./ sum(θ[1:3])
            a = DiscreteNonParametric([0.0, 0.25, 0.75], w)
            sum(x -> logpdf(convolved(a, Gamma(θ[4], 1.0)), x), obs)
        end,
        [0.2, 0.3, 0.5, 2.0], (Constant(obs),)
    )

    # Ratio (Z = X / Y), the quotient member. The analytic zero-mean
    # Normal/Normal pair differentiates the two scales through the
    # closed-form Cauchy; the Gamma/LogNormal pairs exercise the numeric
    # branch-split quadrature. Two pairs cover gradients through the
    # numerator X and the denominator Y: Y is the integration component
    # (the `_panel_integrate` calls in src/Ratio.jl all integrate over
    # `d.y`), whose window narrowing against X's effective support and
    # own quantile-panel breaks must stay off the AD path
    # (`_window_quantile` shields, as for Difference/Product).
    _push!(
        "Ratio Normal/Normal analytical",
        (θ, obs) -> sum(
            z -> logpdf(
                ratio(
                    Normal(0.0, θ[1]), Normal(0.0, θ[2])
                ), z
            ), obs
        ),
        [2.0, 0.5], (Constant(obs),)
    )
    _push!(
        "Ratio Gamma/LogNormal numerical wrt X",
        (θ, obs) -> sum(
            z -> logpdf(
                ratio(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Ratio LogNormal/Gamma numerical wrt Y",
        (θ, obs) -> sum(
            z -> logpdf(
                ratio(
                    LogNormal(0.5, 0.4), Gamma(θ[1], θ[2])
                ), z
            ), obs
        ),
        [3.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Ratio Gamma/Gamma analytic moments",
        (θ, _obs) -> let d = ratio(
                Gamma(θ[1], θ[2]), Gamma(θ[3], θ[4])
            )
            mean(d) + var(d)
        end,
        [2.0, 1.5, 3.0, 0.5], (Constant(obs),)
    )

    # Compound (Z = X_1 + ... + X_N), the random-length member. Both of
    # its routes are exact recursions rather than quadrature, so the
    # gradient flows through the count masses and the summand masses
    # (Panjer lattice: the `(a, b)` of the count, the pgf seed `g_0`, and
    # every `f_j`), or through the count masses and the n-fold `Gamma`
    # closed forms (the power mixture). The only tail hyperparameters
    # (the count quantile `n_max` and the lattice cap) are computed on
    # AD-stripped params through `_window_quantile`, so they stay off
    # the tape as every quadrature window does. The lattice vectors are
    # plain `Vector`s filled by `setindex!` on freshly allocated storage,
    # never on tracked storage, so ReverseDiff's `TrackedArray` trap
    # cannot arise.
    _push!(
        "Compound Poisson∘Poisson Panjer lattice",
        (θ, ks) -> sum(
            k -> logpdf(compound(Poisson(θ[1]), Poisson(θ[2])), k), ks
        ),
        [3.0, 2.0], (Constant(obs_discrete),)
    )
    _push!(
        "Compound Poisson∘Gamma power mixture",
        (θ, zs) -> sum(
            z -> logpdf(compound(Poisson(θ[1]), Gamma(θ[2], θ[3])), z), zs
        ),
        [3.0, 2.0, 1.0], (Constant(obs),)
    )
    _push!(
        "Compound Poisson∘Gamma survival",
        (θ, zs) -> sum(
            z -> logccdf(compound(Poisson(θ[1]), Gamma(θ[2], θ[3])), z), zs
        ),
        [3.0, 2.0, 1.0], (Constant([5.0, 12.0]),)
    )
    _push!(
        "Point masses+Weibull survival in a far tail",
        (θ, zs) -> sum(zs) do z
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[1], 1 - θ[1]])
            logccdf(convolved(atoms, Weibull(θ[2], θ[3])), z)
        end,
        [0.4, 1.5, 2.0], (Constant([3.0, 40.0]),)
    )
    # A quantile found by a search, which has the derivative of its inverse.
    _push!(
        "Convolved Gamma+LogNormal numeric quantile",
        (θ, ps) -> sum(ps) do p
            quantile(convolved(Gamma(θ[1], θ[2]), LogNormal(θ[3], 0.5)), p)
        end,
        [2.0, 1.0, 0.5], (Constant([0.1, 0.5, 0.95]),)
    )
    _push!(
        "Point masses+Weibull numeric quantile",
        (θ, ps) -> sum(ps) do p
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[1], 1 - θ[1]])
            quantile(convolved(atoms, Weibull(θ[2], θ[3])), p)
        end,
        [0.4, 1.5, 2.0], (Constant([0.1, 0.5, 0.95]),)
    )
    _push!(
        "Mixed Normal mean numeric quantile",
        (θ, ps) -> sum(
            p -> quantile(mixed(m -> Normal(m, 1.0), Normal(θ[1], θ[2])), p), ps
        ),
        [0.5, 2.0], (Constant([0.1, 0.5, 0.95]),)
    )
    # The thinning closed form: the gradient flows through `Poisson(λ q)`.
    _push!(
        "Compound Poisson∘Bernoulli thinning analytical",
        (θ, ks) -> sum(
            k -> logpdf(compound(Poisson(θ[1]), Bernoulli(θ[2])), k), ks
        ),
        [2.0, 0.3], (Constant(obs_discrete),)
    )
    _push!(
        "Compound Poisson∘Gamma mean+var moments",
        (θ, _obs) -> let d = compound(
                Poisson(θ[1]), Gamma(θ[2], θ[3])
            )
            mean(d) + var(d)
        end,
        [3.0, 2.0, 1.5], (Constant(obs),)
    )
    # The thinning identities of the other `(a, b, 0)` counts: the
    # gradient flows through the thinned family's own parameters.
    _push!(
        "Compound Binomial/NegativeBinomial/Geometric∘Bernoulli thinning",
        (θ, ks) -> begin
            b = compound(Binomial(5, θ[1]), Bernoulli(θ[2]))
            nb = compound(NegativeBinomial(θ[3], θ[1]), Bernoulli(θ[2]))
            g = compound(Geometric(θ[1]), Bernoulli(θ[2]))
            sum(k -> logpdf(b, k) + logpdf(nb, k) + logpdf(g, k), ks)
        end,
        [0.4, 0.3, 2.5], (Constant(obs_discrete),)
    )
    # The CDF family on the exact lattice route, for each count with a
    # pass of its own and for any other (a nested compound, which takes
    # the direct mixture); each call passes
    # through the `AnalyticalSolver` arm first, finds no closed form, and
    # falls through to the recursion.
    _push!(
        "Compound Binomial/NegativeBinomial/Geometric/nested∘Poisson " *
            "cdf family",
        (θ, ks) -> begin
            b = compound(Binomial(5, θ[1]), Poisson(θ[2]))
            nb = compound(NegativeBinomial(θ[3], θ[1]), Poisson(θ[2]))
            g = compound(Geometric(θ[1]), Poisson(θ[2]))
            nested = compound(
                compound(Poisson(θ[2]), Poisson(1.0)), Poisson(θ[2])
            )
            sum(ks) do k
                cdf(b, k) + logcdf(nb, k) + ccdf(g, k) + logccdf(b, k) +
                    pdf(nb, k) + cdf(nested, k)
            end
        end,
        [0.4, 1.5, 2.5], (Constant(obs_discrete),)
    )

    # A batch of counts, with zeros, repeats and no order. Each count can be
    # zero, and the first summand of each pair has mass at zero.
    unsorted = [7, 0, 3, 7, 1]
    # One summand to a scenario, as the objective infers a concrete type only
    # with four law combinations or fewer.
    for (name, summand) in (
            ("Poisson", θ -> Poisson(θ[3])),
            ("Geometric", θ -> Geometric(θ[2])),
        )
        _push!(
            "Compound Poisson/NegativeBinomial/Geometric∘$name batch of counts",
            (θ, ks) -> begin
                total = zero(eltype(θ))
                for count in (
                        Poisson(θ[1]), NegativeBinomial(θ[1], θ[2]),
                        Geometric(θ[2]),
                    )
                    total += sum(logpdf(compound(count, summand(θ)), ks))
                end
                return total
            end,
            [2.5, 0.4, 1.5], (Constant(unsorted),)
        )
    end
    _push!(
        "Compound Binomial batch of counts",
        (θ, ks) -> begin
            d = compound(Binomial(9, θ[1]), Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(cdf(d, ks))
        end,
        [0.6, 1.5], (Constant(unsorted),)
    )
    _push!(
        "Compound DiscreteNonParametric batch of counts",
        (θ, ks) -> begin
            count = DiscreteNonParametric([0, 1, 4], [0.2, θ[1], 0.8 - θ[1]])
            d = compound(count, Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(cdf(d, ks))
        end,
        [0.6, 1.5], (Constant(unsorted),)
    )
    # `P(Z = 0)` underflows, so the recursion rescales on the way.
    _push!(
        "Compound Poisson∘Poisson large count",
        (θ, ks) -> begin
            d = compound(Poisson(θ[1]), Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(k -> logcdf(d, k), ks)
        end,
        [800.0, 4.0], (Constant([400, 150]),)
    )
    # Nearly every term is present, and then every term.
    _push!(
        "Compound near-certain Binomial cdf family",
        (θ, ks) -> begin
            term = DiscreteNonParametric([1, 2, 5], [θ[2], 0.8 - θ[2], 0.2])
            near = compound(Binomial(20, θ[1]), term)
            sure = compound(Binomial(16, 1.0), term)
            sum(ks) do k
                logpdf(near, k) + logcdf(near, k) + logccdf(near, k) +
                    logpdf(sure, k) + cdf(sure, k) + ccdf(sure, k)
            end
        end,
        [0.99, 0.5], (Constant([40, 34]),)
    )

    # A kinked remainder: `Uniform + Uniform` has a triangular density whose
    # apex sits inside the integration window, so the quadrature splits there.
    _push!(
        "Convolved Uniform+Uniform+Gamma numerical cdf",
        (θ, obs) -> sum(
            x -> cdf(
                convolved(
                    Uniform(0.0, 1.0), Uniform(0.0, 1.0), Gamma(θ[1], θ[2]);
                    method = NumericSolver()
                ), x
            ), obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )

    # A nested convolution under the default solver, regrouped as a window plus
    # two delays.
    # The compiler can take minutes over a sum across nested parts, once a
    # gradient of it is called for each of a tuple of cases, as the tests do.
    _push!(
        "Convolved (Gamma+LogNormal)+Uniform nested batched logpdf and moments",
        (θ, xs) -> begin
            inner = convolved(Gamma(θ[1], 1.0), LogNormal(0.5, θ[2]))
            d = convolved(inner, Uniform(0.0, θ[3]))
            return sum(logpdf(d, xs)) + mean(d) + var(d)
        end,
        [2.0, 0.4, 1.0], (Constant([1.5, 3.0, 6.0]),)
    )
    _push!(
        "Convolved Uniform+(Gamma+LogNormal) nested default cdf",
        (θ, obs) -> sum(
            x -> cdf(
                convolved(
                    Uniform(0.0, 1.0),
                    convolved(Gamma(2.0, 1.0), LogNormal(θ[1], 0.4))
                ), x
            ), obs
        ),
        [0.5], (Constant(obs),)
    )

    # A window plus two delays with diverging densities, from the lower tail to
    # the upper. The window ends move with a parameter.
    _push!(
        "Convolved Uniform+(Weibull+Gamma) rough logcdf, logccdf and logpdf",
        (θ, obs) -> begin
            delays = convolved(Weibull(θ[1], θ[2]), Gamma(θ[3], θ[2]))
            d = convolved(Uniform(θ[4], 1.5 + θ[4]), delays)
            sum(x -> logcdf(d, x) + logccdf(d, x) + logpdf(d, x), obs)
        end,
        [0.6, 2.0, 0.5, 0.1], (Constant([0.4, 3.0, 40.0]),)
    )

    # A heterogeneous component tuple, a plain family next to a `Difference`,
    # as a serial interval is built (generation time plus the difference of
    # two incubation periods). Three leaves with no analytic collapse, so the
    # default solver takes the Fourier route and its support bounds are
    # computed over the tuple.
    _push!(
        "Convolved Gamma+Difference heterogeneous default logpdf",
        (θ, obs, inc) -> sum(
            x -> logpdf(convolved(Gamma(θ[1], θ[2]), difference(inc, inc)), x),
            obs
        ),
        [2.5, 2.0], (Constant(obs), Constant(LogNormal(1.6, 0.5)))
    )

    # The mgf of a sum with a LogNormal component, integrated numerically.
    _push!(
        "Convolved Gamma+LogNormal mgf",
        (θ, obs) -> sum(
            t -> mgf(convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)), t),
            -obs ./ 10
        ),
        [2.0, 1.0], (Constant(obs),)
    )

    # A mixed Poisson law: the mass function integrates the rate law.
    _push!(
        "Mixed Poisson LogNormal law logpdf",
        (θ, ks) -> sum(
            k -> logpdf(mixed(Poisson, LogNormal(θ[1], θ[2])), k), ks
        ),
        [0.5, 0.6], (Constant(obs_discrete),)
    )

    # A mixing law that is not a `Distribution`: the Gamma parameters reach the
    # mass function through the law's own methods.
    _push!(
        "Mixed Poisson duck-typed Gamma law logpdf",
        (θ, ks) -> sum(
            k -> logpdf(mixed(Poisson, _DuckLaw(Gamma(θ[1], θ[2]))), k), ks
        ),
        [2.0, 1.0], (Constant(obs_discrete),)
    )

    # A law whose density is infinite at an end, for counts in the bulk and far
    # in the tail.
    _push!(
        "Mixed Poisson rough Gamma law logpdf and cdf",
        (θ, ks) -> begin
            d = mixed(Poisson, Gamma(θ[1], θ[2]))
            sum(k -> logpdf(d, k) + cdf(d, k), ks)
        end,
        [0.3, 5.0], (Constant([0, 2, 40]),)
    )
    # A duck-typed law gives only its density a derivative.
    _push!(
        "Mixed Poisson duck-typed rough Gamma law logpdf",
        (θ, ks) -> sum(
            k -> logpdf(mixed(Poisson, _DuckLaw(Gamma(θ[1], θ[2]))), k), ks
        ),
        [0.3, 5.0], (Constant([0, 2, 40]),)
    )
    _push!(
        "Mixed Poisson rough Weibull law logpdf",
        (θ, ks) -> sum(
            k -> logpdf(mixed(Poisson, Weibull(θ[1], θ[2])), k), ks
        ),
        [0.5, 5.0], (Constant([0, 2, 40]),)
    )
    # A law mixed over a callable: the Beta shapes of the success probability
    # reach the mass function through the callable.
    _push!(
        "Mixed Binomial Beta probability logpdf",
        (θ, ks) -> sum(
            k -> logpdf(mixed(p -> Binomial(6, p), Beta(θ[1], θ[2])), k), ks
        ),
        [2.0, 3.0], (Constant([0, 1, 2, 4, 6]),)
    )

    # A solver payload built outside the differentiated function and passed in
    # as a constant: the `GaussLegendre` rule it holds is stored in the law the
    # backends differentiate, so it must be plain `isbits` data.
    _push!(
        "Convolved Gamma+LogNormal solver payload held in the law",
        (θ, obs, method) -> sum(
            x -> logpdf(
                convolved(
                    Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4); method = method
                ),
                x
            ), obs
        ),
        [2.0, 1.0],
        (Constant(obs), Constant(NumericSolver(GaussLegendre(; n = 8))))
    )

    # Truncated components built with `truncated_ad_safe`: an exponential
    # truncated from zero and a lognormal with no upper bound. Distributions'
    # `truncated` gives `NaN` ForwardDiff gradients for both.
    _push!(
        "Convolved truncated_ad_safe Exponential+LogNormal cdf",
        (θ, obs) -> sum(
            x -> cdf(
                convolved(
                    truncated_ad_safe(
                        Exponential(θ[1]); lower = 0.0, upper = 6.0
                    ),
                    truncated_ad_safe(
                        LogNormal(θ[2], 0.4); lower = 0.5, upper = Inf
                    )
                ), x
            ), obs
        ),
        [1.5, 0.3], (Constant(obs),)
    )

    # A `strict = true` construction inside the differentiated function: the
    # construction check resolves the route and must not change the gradient.
    _push!(
        "Convolved strict Gamma+Uniform cdf",
        (θ, obs) -> sum(
            x -> cdf(
                convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0); strict = true),
                x
            ), obs
        ),
        [2.0, 1.0], (Constant(obs),)
    )

    # In log mean and log dispersion of the law of offspring.
    offspring(θ) = NegativeBinomial(exp(θ[2]), 1 / (1 + exp(θ[1] - θ[2])))
    _push!(
        "Extinction probability of a NegativeBinomial",
        (θ, ns) -> sum(ns) do n
            extinction_probability(offspring(θ); generations = n)
        end,
        log.([2.0, 0.5]), (Constant([1, 5, 50]),)
    )
    _push!(
        "Chain sizes of a NegativeBinomial",
        (θ, ns) -> sum(n -> logpdf(chain_size(offspring(θ)), n), ns) +
            logccdf(chain_size(offspring(θ); seeds = 3), 40),
        log.([0.7, 0.4]), (Constant([1, 1, 2, 5, 60]),)
    )
    _push!(
        "Chain sizes of growing outbreaks of an unnamed law",
        (θ, ns) -> begin
            d = chain_size(mixed(Poisson, LogNormal(θ[1], θ[2])); seeds = 2)
            sum(n -> logpdf(d, n), ns) + log(occurrence_probability(d)) +
                cdf(d, 6)
        end,
        [0.3, 0.6], (Constant([2, 4, 9]),)
    )
    _push!(
        "Top share and top fraction of a NegativeBinomial",
        (θ, xs) -> sum(xs) do x
            top_share(offspring(θ); top = x) +
                top_fraction(offspring(θ); share = x)
        end,
        log.([2.5, 0.16]), (Constant([0.2, 0.7]),)
    )
    # pgf primitive: the closed-form Poisson pgf differentiated
    # w.r.t. its rate parameter, exp(λ(s-1)), gradient (s-1)exp(λ(s-1)).
    # The `obs` context is unused but keeps the scenario shape uniform.
    _push!(
        "pgf Poisson closed form wrt rate",
        (θ, _obs) -> pgf(Poisson(θ[1]), 0.6),
        [2.0], (Constant(obs),)
    )

    return out
end

end # module ADFixtures
