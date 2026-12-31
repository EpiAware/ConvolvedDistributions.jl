@doc """
    ADFixtures

The laws whose gradients are tested, and the backends they are tested on.
Used by `test/ad/runtests.jl`.

The reference gradient is that of `ForwardDiff`, which the tests of the package
compare with finite differences.
"""
module ADFixtures

# A precompile cache breaks the load of Mooncake and Enzyme together. Only the
# gradient tests load this module.
__precompile__(false)

using ConvolvedDistributions
using ConvolvedDistributions: pgf, cumulants, GaussLegendre, NumericSolver,
    extinction_probability, top_share, top_fraction, chain_size,
    occurrence_probability,
    mass, logmass, root_with_derivatives,
    partial_expectation, upper_partial_expectation, uniform_window_cdf,
    uniform_window_ccdf
using Distributions: Distributions, Bernoulli, Beta, Binomial,
    ContinuousUnivariateDistribution, Dirac,
    DiscreteNonParametric, Exponential, Gamma, Geometric, InverseGaussian,
    LogLogistic, LogNormal, NegativeBinomial, Normal, Poisson, TDist,
    Uniform, Weibull, mean, var, mgf, pdf, logpdf, cdf, logcdf, ccdf, logccdf,
    loglikelihood, quantile, truncated, censored, MixtureModel, skewness,
    kurtosis
using ADTypes: ADTypes, AutoForwardDiff, AutoReverseDiff, AutoMooncake,
    AutoMooncakeForward, AutoEnzyme
using DifferentiationInterface: DifferentiationInterface, Constant
import DifferentiationInterfaceTest as DIT
import ForwardDiff, ReverseDiff, Mooncake, Enzyme
using Integrals: QuadGKJL
using SurvivalDistributions: GeneralizedGamma
using EpiAwareADTools: EpiAwareADTools, nondifferentiable, truncated_ad_safe

export scenarios, backends, broken_scenario_names,
    backend_broken_scenarios, backend_skip_scenarios

# A delay that is not a `Distribution`.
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

# The law of the draws of `count` that are kept, each at the rate `p`.
struct _Thinned{D}
    count::D
end
(f::_Thinned)(p) = compound(f.count, Bernoulli(p))

# An event that happens by `last`, or with the chance `1 - happens` never does.
struct _Ending{T <: Real} <: ContinuousUnivariateDistribution
    last::T
    happens::T
end
Distributions.params(d::_Ending) = (d.last, d.happens)
Distributions.minimum(::_Ending) = 0.0
Distributions.maximum(d::_Ending) = d.last
Distributions.cdf(d::_Ending, x::Real) =
    d.happens * clamp(x / d.last, zero(d.last), one(d.last))^2
Distributions.ccdf(d::_Ending, x::Real) = 1 - cdf(d, x)
ConvolvedDistributions.occurrence_probability(d::_Ending) = d.happens

# An event with a hazard that is constant over each day, and after the last.
struct _DailyHazard{T <: Real} <: ContinuousUnivariateDistribution
    rates::Vector{T}
    before::Vector{T}       # the hazard summed up to the start of each day
end
function _DailyHazard(rates)
    rates = collect(rates)
    return _DailyHazard(rates, collect(cumsum(rates) .- rates))
end
Distributions.params(d::_DailyHazard) = (d.rates,)
Distributions.partype(::_DailyHazard{T}) where {T} = T
Distributions.minimum(::_DailyHazard) = 0.0
Distributions.maximum(::_DailyHazard) = Inf
function _summed_hazard(d::_DailyHazard, x)
    day = clamp(floor(Int, x), 0, length(d.rates) - 1)
    return d.before[day + 1] + d.rates[day + 1] * max(x - day, zero(x))
end
Distributions.cdf(d::_DailyHazard, x::Real) = -expm1(-_summed_hazard(d, x))
Distributions.ccdf(d::_DailyHazard, x::Real) = exp(-_summed_hazard(d, x))
Distributions.logccdf(d::_DailyHazard, x::Real) = -_summed_hazard(d, x)

# An exponential delay as a user would write it, with no `pdf` or `quantile`, so
# that only its partial means can answer.
struct _OwnWaiting{T <: Real} <: ContinuousUnivariateDistribution
    scale::T
end
Distributions.params(d::_OwnWaiting) = (d.scale,)
Distributions.partype(::_OwnWaiting{T}) where {T} = T
Distributions.minimum(::_OwnWaiting) = 0.0
Distributions.maximum(::_OwnWaiting) = Inf
Distributions.cdf(d::_OwnWaiting, t::Real) = -expm1(-t / d.scale)
Distributions.ccdf(d::_OwnWaiting, t::Real) = exp(-t / d.scale)
ConvolvedDistributions.partial_expectation(d::_OwnWaiting) =
    t -> d.scale - (t + d.scale) * exp(-t / d.scale)
ConvolvedDistributions.upper_partial_expectation(d::_OwnWaiting) =
    t -> (t + d.scale) * exp(-t / d.scale)

# The same delay as a type that is not a `Distribution`.
struct _PlainWaiting{T <: Real}
    scale::T
end
Base.minimum(::_PlainWaiting) = 0.0
Base.maximum(::_PlainWaiting) = Inf
Distributions.cdf(d::_PlainWaiting, t::Real) = cdf(_OwnWaiting(d.scale), t)
Distributions.ccdf(d::_PlainWaiting, t::Real) = ccdf(_OwnWaiting(d.scale), t)
ConvolvedDistributions.partial_expectation(d::_PlainWaiting) =
    partial_expectation(_OwnWaiting(d.scale))
ConvolvedDistributions.upper_partial_expectation(d::_PlainWaiting) =
    upper_partial_expectation(_OwnWaiting(d.scale))

# A `Gamma` by its mean, computed as the `Gamma` it is.
struct _GammaByMean{T <: Real} <: ContinuousUnivariateDistribution
    mean::T
    shape::T
end
Distributions.params(d::_GammaByMean) = (d.mean, d.shape)
Distributions.partype(::_GammaByMean{T}) where {T} = T
Distributions.minimum(::_GammaByMean) = 0.0
Distributions.maximum(::_GammaByMean) = Inf
ConvolvedDistributions.map_params(g::G, d::_GammaByMean) where {G} =
    _GammaByMean(g(d.mean), g(d.shape))
ConvolvedDistributions.has_native_law(d::_GammaByMean) = d.mean > 0
ConvolvedDistributions.native_law(d::_GammaByMean) =
    Gamma(d.shape, d.mean / d.shape)
for f in (:pdf, :logpdf, :cdf, :logcdf, :ccdf, :logccdf)
    @eval Distributions.$f(d::_GammaByMean, x::Real) =
        EpiAwareADTools.$(Symbol(f, :_ad_safe))(
        ConvolvedDistributions.native_law(d), x
    )
end

# A delay with no survival of its own, so its log tail is lost where the CDF
# rounds to one, far before its density underflows.
struct _RoundedTail{T <: Real} <: ContinuousUnivariateDistribution
    scale::T
end
Distributions.params(d::_RoundedTail) = (d.scale,)
Distributions.partype(::_RoundedTail{T}) where {T} = T
Distributions.minimum(::_RoundedTail) = 0.0
Distributions.maximum(::_RoundedTail) = Inf
Distributions.cdf(d::_RoundedTail, t::Real) = -expm1(-(t / d.scale)^2)
Distributions.logpdf(d::_RoundedTail, t::Real) =
    log(2 * t / d.scale^2) - (t / d.scale)^2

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

# `f` summed over points of a law built from the parameters, one at a time and
# as one batch.
summed(f::F, law::L) where {F, L} = (θ, xs) -> sum(x -> f(law(θ), x), xs)
batched(f::F, law::L) where {F, L} = (θ, xs) -> sum(f(law(θ), xs))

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

"Per-backend broken scenario names (`Dict{String, Set{String}}`)."
backend_broken_scenarios() = Dict{String, Set{String}}()

# The harness's own points put a truncation outside these laws, or a probability
# at exactly 1, where Distributions gives no gradient.
"Points at which a compiled tape is replayed, by scenario name."
replay_points() = Dict(
    "Convolved truncated LogNormal+Weibull batch numerical" => [
        [0.3, 0.4, 0.1, 6.0, 1.2, 1.5], [0.9, 0.9, 0.8, 14.0, 2.5, 3.0],
        [1.2, 0.5, 1.5, 7.0, 0.8, 4.0],
    ],
    "Convolved truncated and censored delay+Uniform logccdf" => [
        [1.4, 0.8, 0.3, 6.5], [0.6, 0.4, 1.1, 12.0], [1.8, 1.0, 0.5, 9.0],
    ],
    "Compound count∘Bernoulli closed-form cdf family" => [
        [0.4, 0.8, 0.95], [6.0, 0.1, 0.2], [2.5, 0.6, 0.05],
    ],
    "Compound Binomial batch of counts" => [
        [0.05, 0.3], [0.95, 4.0], [0.3, 9.0],
    ],
    "Extinction probability of a count thinned at a random rate" => [
        [0.2, 0.02, 0.6, 5.0], [3.0, 0.7, 6.0, 0.8], [1.0, 0.3, 9.0, 9.0],
    ],
)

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

    function _push!(name, f, θ₀, data...)
        contexts = map(Constant, data)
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
        [0.4, 1.0, 0.7, 2.0], 1.5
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
        [0.6, 1.0, 1.4, 0.5], 20.0
    )

    # A sum: a closed form, then quadrature.
    _push!(
        "Convolved Normal+Normal analytical",
        summed(logpdf, θ -> convolved(Normal(θ[1], θ[2]), Normal(0.0, 1.0))),
        [1.0, 2.0], obs
    )
    _push!(
        "Convolved Gamma+LogNormal numerical",
        summed(logpdf, θ -> convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [2.0, 1.0], obs
    )
    # The ends of a truncation are fitted too, and one point has no mass below.
    _push!(
        "Convolved truncated LogNormal+Weibull batch numerical",
        (θ, xs) -> begin
            cut = truncated(LogNormal(θ[1], θ[2]), θ[3], θ[4])
            d = convolved(cut, Weibull(θ[5], θ[6]))
            sum(cdf(d, xs)) + logpdf(d, xs[end]) + quantile(d, 0.4)
        end,
        [0.5, 0.6, 0.3, 9.0, 1.5, 2.0], [0.2, 1.2, 2.5, 5.1]
    )
    # Points on an atom, on the end of a support and between counts that sit on
    # the bounds of a truncation. None of those numbers is fitted.
    _push!(
        "Points on an atom and on the end of a support",
        (θ, edge) -> begin
            g = Gamma(θ[1], θ[2])
            thinned = compound(Poisson(θ[3]), g)
            delay = Distributions.Pareto(θ[1], edge)
            shifted = convolved(delay, Uniform(edge, 3.0))
            scaled = product(truncated(Poisson(3.0), edge, 15.0), g)
            return logpdf(thinned, 0.0) - 2 * cdf(thinned, 0.0) +
                ccdf(shifted, 3.0 + edge) - 2 * cdf(shifted, 3.0 + edge) +
                logpdf(scaled, edge) + pdf(ratio(Exponential(θ[2]), g), 0.0)
        end,
        [2.5, 1.5, 3.0], 1.0
    )
    # A density of zero has no slope, though its log is infinite.
    _push!(
        "Closed-form log densities at the ends of the support",
        (θ, x) -> begin
            at_ends(d) = logpdf(d, x) + exp(logpdf(d, Inf)) +
                exp(logpdf(d, -Inf))
            g, n = Gamma(θ[1], θ[2]), Normal(θ[1], θ[2])
            thinned = compound(Poisson(θ[1]), Bernoulli(θ[3]))
            return at_ends(convolved(g, Gamma(3.0, θ[2]))) +
                at_ends(difference(n, Normal(1.0, 2.0))) +
                at_ends(product(LogNormal(θ[3], θ[2]), LogNormal(0.2, 0.5))) +
                at_ends(ratio(g, Gamma(3.0, 1.0))) + at_ends(thinned)
        end,
        [2.0, 1.5, 0.4], 1.0
    )
    # The derivative of a narrow Gamma in its shape, which has a large value.
    _push!(
        "Convolved narrow Gamma+LogNormal cdf",
        summed(cdf, θ -> convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [400.0, 0.005], [2.5, 3.7, 6.0]
    )
    # Adaptive breakpoints, then fixed nodes in each segment.
    _push!(
        "Convolved Gamma+LogNormal QuadGKJL numerical",
        summed(
            logpdf,
            θ -> convolved(
                Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4);
                method = NumericSolver(QuadGKJL())
            )
        ),
        [2.0, 1.0], obs
    )
    # The last part is integrated over, and its quantile ends the window.
    _push!(
        "Convolved LogNormal+Gamma numerical",
        summed(logpdf, θ -> convolved(LogNormal(0.5, 0.4), Gamma(θ[1], θ[2]))),
        [2.0, 1.0], obs
    )
    # A part that is not a `Distribution`.
    _push!(
        "Convolved Normal+DuckExponential unbounded duck numerical",
        summed(
            logpdf,
            θ -> convolved(Normal(θ[1], 1.0), _DuckExponential(θ[2]))
        ),
        [0.5, 1.5], obs
    )
    # One set of nodes for the whole batch, in the parameters and in the points.
    _push!(
        "Convolved Gamma+LogNormal batched logpdf wrt params",
        batched(logpdf, θ -> convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [2.0, 1.0], obs
    )
    _push!(
        "Convolved Gamma+LogNormal batched wrt points",
        x -> begin
            d = convolved(Gamma(2.0, 1.0), LogNormal(0.5, 0.4))
            return sum(logpdf(d, x)) + sum(pdf(d, x)) + sum(cdf(d, x))
        end,
        copy(obs)
    )
    # The difference peaks inside its support, where the integral splits.
    _push!(
        "Convolved Gamma+Difference(LogNormal,LogNormal) heavy logcdf",
        (θ, x) -> begin
            # A small rule keeps the ReverseDiff tape small.
            method = NumericSolver(GaussLegendre(; n = 8))
            gap = difference(
                LogNormal(θ[2], θ[3]), LogNormal(1.0, 3.0); method
            )
            logcdf(convolved(Gamma(θ[1], 2.0), gap; method), x)
        end,
        [2.5, 1.0, 3.0], 3.0
    )
    _push!(
        "Moments of each operation",
        θ -> begin
            x, y = Gamma(θ[1], θ[2]), LogNormal(θ[3], θ[4])
            z = Gamma(θ[2] + 2, θ[4])
            both(d) = mean(d) + var(d)
            return both(convolved(x, y)) + both(difference(x, y)) +
                both(product(x, y)) + both(ratio(x, z)) +
                both(compound(Poisson(θ[2]), x))
        end,
        [2.0, 1.5, -0.5, 0.8]
    )

    # A delay in a uniform window, by closed form.
    cdf_obs = [0.5, 1.5, 3.0]
    _push!(
        "Convolved Uniform+gated delay log masses of several days",
        (θ, xs) -> sum(xs) do x
            gated = _GatedExponential(θ[1], θ[2], θ[3])
            d = convolved(Uniform(0.0, 1.0), gated)
            return logmass(d, x, x + 1) + logmass(d, x, Inf)
        end,
        [2.0, 1.0, 3.0], [1.5, 2.2]
    )
    # The gated law gives no `partype`, as the interface does not ask for one.
    _push!(
        "Masses and log masses of a gated delay over several days",
        (θ, xs) -> sum(xs) do x
            gated = _GatedExponential(θ[1], θ[2], θ[3])
            return mass(gated, x, x + θ[4]) + logmass(gated, x, x + θ[4])
        end,
        [2.0, 1.0, 3.0, 0.7], [0.8, 1.5, 2.6]
    )
    _push!(
        "Masses and log masses of days under a daily hazard",
        (θ, xs) -> begin
            law = _DailyHazard(θ)
            sum(x -> mass(law, x, x + 1) + logmass(law, x, x + 1), xs)
        end,
        0.05 .+ 0.02 .* sin.(1:12), collect(0.0:14.0)
    )
    # Intervals to before and past the fitted end of a law that may not happen.
    _push!(
        "Masses and log masses up to the fitted end of a law",
        (θ, xs) -> sum(xs) do x
            law = _Ending(θ[1], θ[2])
            return mass(law, x, 2.0) + logmass(law, x, 2.0) +
                mass(law, x, 4.0) + logmass(law, x, 4.0)
        end,
        [3.0, 0.7], [-1.0, 0.5, 1.5]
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
        [2.0, 1.0, 3.0, 2.0], [1.7, 3.4, 6.0]
    )
    _push!(
        "Convolved Gamma+Uniform closed-form logcdf",
        summed(logcdf, θ -> convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0))),
        [2.0, 1.5], cdf_obs
    )
    _push!(
        "Convolved LogNormal+Uniform closed-form logcdf",
        summed(
            logcdf,
            θ -> convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, 3.0))
        ),
        [1.5, 0.5], cdf_obs
    )
    _push!(
        "Convolved Weibull+Uniform closed-form logcdf",
        summed(logcdf, θ -> convolved(Weibull(θ[1], θ[2]), Uniform(0.0, 1.5))),
        [1.5, 2.0], cdf_obs
    )
    # Separate scales that are equal at the test point, where the two laws merge
    # into one.
    _push!(
        "Convolved Gamma+Gamma equal separate scales logcdf",
        summed(logcdf, θ -> convolved(Gamma(θ[1], θ[2]), Gamma(θ[3], θ[4]))),
        [0.8, 2.0, 1.5, 2.0], cdf_obs
    )
    _push!(
        "Convolved Exponential and count pairs, equal separate parameters",
        θ -> begin
            waits = convolved(Exponential(θ[1]), Exponential(θ[2]))
            counts = convolved(
                NegativeBinomial(2.0, θ[3]), NegativeBinomial(3.0, θ[4])
            )
            trials = convolved(Binomial(5, θ[3]), Binomial(4, θ[4]))
            logpdf(waits, 2.0) + logcdf(waits, 3.0) + logpdf(counts, 3) +
                logcdf(counts, 4) + logpdf(trials, 3) + logcdf(trials, 4)
        end,
        [1.5, 1.5, 0.3, 0.3]
    )
    # A ratio at means of zero, where it has a closed form.
    _push!(
        "Ratio Normal/Normal at means of zero",
        (θ, zs) -> sum(
            z -> logpdf(ratio(Normal(θ[1], θ[3]), Normal(θ[2], 1.5)), z), zs
        ),
        [0.0, 0.0, 1.2], [0.7, -2.0]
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
        [1.5, 9.0, 0.05, 1.2], [3.0, 20.0, 1.0e4]
    )
    # A delay of one's own, whose partial means give its closed form.
    _push!(
        "User delay+Uniform closed-form cdf and ccdf",
        (θ, xs) -> begin
            delay = _OwnWaiting(θ[1])
            window = Uniform(0.0, θ[2])
            below = partial_expectation(delay)
            above = upper_partial_expectation(delay)
            sum(uniform_window_cdf(delay, window, xs, below)) +
                sum(x -> uniform_window_cdf(delay, window, x, below), xs) +
                sum(abs2, uniform_window_ccdf(delay, window, xs, below, above))
        end,
        [1.5, 1.0], [0.5, 1.5, 2.5, 8.0, 30.0]
    )
    _push!(
        "User delay far in its tail+Uniform logpdf",
        θ -> logpdf(convolved(_RoundedTail(θ[1]), Uniform(0.0, θ[2])), 20.0),
        [2.0, 1.0]
    )
    # An infinite end of a scaled law is its scale times infinity.
    _push!(
        "Convolved scaled TDist+LogNormal logpdf and cdf",
        θ -> begin
            d = convolved(θ[1] + θ[2] * TDist(θ[3]), LogNormal(θ[4], 0.5))
            logpdf(d, 3.0) + cdf(d, 2.0)
        end,
        [2.0, 1.2, 5.0, 0.3]
    )
    _push!(
        "Product scaled Gamma*LogNormal logpdf",
        θ -> logpdf(
            product(θ[1] * Gamma(θ[2], 1.0), LogNormal(θ[3], 0.5)), 3.0
        ),
        [1.2, 2.0, 0.3]
    )
    # A law that the rule for common laws does not take.
    moved(θ) = θ[1] + θ[2] * InverseGaussian(θ[3], θ[4])
    _push!(
        "Convolved scaled InverseGaussian logpdf and logmass",
        θ -> begin
            d = convolved(moved(θ), LogNormal(1.0, 0.5))
            cut = truncated(moved(θ); upper = 20.0)
            logpdf(d, 4.0) +
                logmass(convolved(cut, Uniform(0.0, 1.0)), 2.0, 5.0)
        end,
        [0.5, 1.1, 6.0, 2.0]
    )
    _push!(
        "Product and ratios of a scaled InverseGaussian logpdf",
        θ -> begin
            d, other = moved(θ), LogNormal(1.0, 0.5)
            logpdf(product(d, other), 4.0) + logpdf(ratio(d, other), 4.0) +
                logpdf(ratio(other, d), 4.0)
        end,
        [0.5, 1.1, 6.0, 2.0]
    )
    # A step of fixed length, fitted.
    _push!(
        "Convolved with a fitted Dirac logpdf and cdf",
        θ -> begin
            delay, fixed = Gamma(θ[1], θ[2]), Dirac(θ[3])
            pair = convolved(delay, fixed, LogNormal(θ[4], 0.5))
            counted = convolved(Poisson(θ[2]), delay, fixed)
            logpdf(convolved(delay, fixed), 5.0) + logpdf(pair, 7.0) +
                cdf(pair, 6.0) + logpdf(counted, 7.0)
        end,
        [2.0, 1.3, 2.5, 0.4]
    )
    _push!(
        "Convolved DiscreteNonParametric with a fitted Dirac beside a delay",
        θ -> begin
            steps = DiscreteNonParametric([0.5, 2.0], [θ[1], 1 - θ[1]])
            nested = convolved(steps, Dirac(θ[2]))
            logpdf(convolved(nested, Gamma(θ[3], 1.0)), 6.0)
        end,
        [0.4, 1.5, 2.0]
    )
    _push!(
        "Convolved with a mixture of fitted Dirac values",
        θ -> begin
            waits = MixtureModel([Dirac(θ[1]), Dirac(θ[2])], [θ[3], 1 - θ[3]])
            logpdf(convolved(Gamma(θ[4], 1.3), waits), 6.0) +
                cdf(convolved(Uniform(0.0, 1.0), waits), 3.2)
        end,
        [2.5, 3.6, 0.3, 2.0]
    )
    _push!(
        "User type that is no Distribution+Uniform cdf and ccdf",
        (θ, xs) -> begin
            delay, window = _PlainWaiting(θ[1]), Uniform(0.0, θ[2])
            sum(uniform_window_cdf(delay, window, xs)) +
                sum(abs2, uniform_window_ccdf(delay, window, xs))
        end,
        [1.5, 1.0], [0.5, 1.5, 2.5, 8.0, 30.0]
    )
    # The mass of a delay with no closed form in a window, at zero and beyond.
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
        [2.0, 0.3], [0.0, 0.5, 3.0]
    )
    # Points one window width apart share a CDF, with the window fitted too.
    _push!(
        "Convolved Gamma+Uniform batched cdf wrt delay and window",
        (θ, xs) -> begin
            window = Uniform(θ[3], θ[3] + θ[4])
            sum(abs2, cdf(convolved(Gamma(θ[1], θ[2]), window), xs))
        end,
        [2.0, 1.3, 0.0, 1.0], [0.4, 1.0, 2.0, 3.0, 5.0]
    )
    _push!(
        "Convolved Gamma+Uniform logccdf at a shape below one",
        summed(logccdf, θ -> convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 1.0))),
        [0.7, 3.0], [1.5, 4.6, 40.0]
    )
    _push!(
        "Convolved Gamma+Uniform batched cdf at a view and a range",
        (θ, xs) -> begin
            d = convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 1.0))
            sum(abs2, cdf(d, view(xs, 2:4))) + sum(abs2, cdf(d, 1.0:3.0))
        end,
        [2.0, 1.3], [0.4, 1.0, 2.0, 3.0, 5.0]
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
        [1.0, 0.5, 0.7, 8.0], [0.4, 1.3, 3.0, 8.5]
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
        [2.0, 0.4, 1.0, 1.0], [-0.5, 1.0, 2.0, 400.0]
    )
    # A density in a window is a difference of two of the delay's masses.
    _push!(
        "Convolved Gamma+Uniform closed-form logpdf",
        summed(logpdf, θ -> convolved(Gamma(θ[1], θ[2]), Uniform(0.0, 2.0))),
        [2.0, 1.5], cdf_obs
    )
    _push!(
        "Convolved Normal+Uniform closed-form pdf",
        summed(pdf, θ -> convolved(Normal(θ[1], θ[2]), Uniform(0.0, 2.0))),
        [1.0, 0.5], cdf_obs
    )
    _push!(
        "Convolved Normal+Uniform closed-form logcdf",
        summed(logcdf, θ -> convolved(Normal(θ[1], θ[2]), Uniform(0.0, 2.0))),
        [1.0, 0.5], cdf_obs
    )
    # Far above a law of mean zero, and further than its survival can be held.
    _push!(
        "Convolved Normal+Uniform logccdf in its far tail",
        summed(logccdf, θ -> convolved(Normal(θ[1], θ[2]), Uniform(0.0, 1.0))),
        [0.0, 1.0], [2.0, 15.0, 45.0]
    )
    _push!(
        "Convolved Exponential+Uniform closed-form logcdf",
        summed(logcdf, θ -> convolved(Exponential(θ[1]), Uniform(0.0, 2.0))),
        [2.0], cdf_obs
    )
    # A window whose density grows or falls at a rate, which can be zero.
    gamma(θ) = Gamma(θ[1], θ[2])
    weibull(θ) = Weibull(θ[1], θ[2])
    normal(θ) = LogNormal(θ[1], θ[2])
    fisk(θ) = LogLogistic(θ[1], θ[2])
    for (name, f, law, θ₀) in (
            ("cdf Gamma", cdf, gamma, [2.0, 1.5, 0.25]),
            ("cdf Gamma r=0", cdf, gamma, [2.0, 1.5, 0.0]),
            ("pdf Gamma r=0", pdf, gamma, [2.0, 1.5, 0.0]),
            ("cdf Weibull", cdf, weibull, [1.5, 2.0, 0.25]),
            ("ccdf Weibull", ccdf, weibull, [1.5, 2.0, -0.3]),
            ("cdf LogNormal", cdf, normal, [0.5, 0.6, -0.3]),
            ("pdf LogNormal", pdf, normal, [0.5, 0.6, 0.25]),
            ("ccdf LogLogistic", ccdf, fisk, [2.0, 3.0, 0.25]),
            ("pdf LogLogistic", pdf, fisk, [2.0, 3.0, -0.3]),
        )
        _push!(
            "Tilted window $name",
            summed(
                f, θ -> convolved(law(θ), ExponentiallyTilted(0.0, 2.0, θ[3]))
            ),
            θ₀, cdf_obs
        )
    end
    _push!(
        "Tilted window batch of Gamma scores",
        batched(
            logpdf, θ -> convolved(
                ExponentiallyTilted(0.0, 1.0, θ[3]), Gamma(θ[1], θ[2])
            )
        ),
        [2.1, 1.6, 0.1], [1.0, 4.0, 12.0]
    )
    # Where the density itself underflows.
    for (name, make) in (("Normal", Normal), ("Weibull", Weibull))
        _push!(
            "Tilted window beside a $name far in its tail",
            (θ, xs) -> begin
                d = convolved(
                    make(θ[1], θ[2]), ExponentiallyTilted(0.0, 1.0, θ[3])
                )
                sum(x -> logpdf(d, x) + logccdf(d, x), xs)
            end,
            [2.0, 1.5, 0.4], [70.0, 90.0]
        )
    end
    # The ends of the window are fitted too, beside a law of the user's own.
    _push!(
        "Tilted window beside a delay of another type",
        (θ, xs) -> begin
            window = ExponentiallyTilted(θ[2], θ[3], θ[4])
            d = convolved(_OwnWaiting(θ[1]), window)
            sum(x -> cdf(d, x), xs) + logccdf(d, xs[end])
        end,
        [1.4, 0.1, 1.2, 0.3], [0.9, 2.7, 4.4]
    )
    tilted_quantities(θ, xs) = begin
        d = ExponentiallyTilted(θ[1], θ[2], θ[3])
        sum(xs) do x
            pdf(d, x) + logpdf(d, x) + cdf(d, x) + logcdf(d, x) + ccdf(d, x) +
                logccdf(d, x) + quantile(d, x / 3)
        end + mean(d) + var(d)
    end
    for (name, r) in (("no", 0.0), ("a positive", 1.3), ("a steep", -40.0))
        _push!(
            "ExponentiallyTilted with $name tilt", tilted_quantities,
            [0.1, 2.0, r], [0.4, 1.1, 1.8]
        )
    end
    # Delays with point masses at the censoring points, which are fitted too.
    mass_obs = [0.9, 2.7, 4.4]
    _push!(
        "Convolved censored(Gamma)+Uniform logpdf",
        batched(
            logpdf,
            θ -> convolved(
                censored(Gamma(θ[1], θ[2]); lower = θ[3], upper = θ[4]),
                Uniform(0.0, 1.0)
            )
        ),
        [2.0, 1.0, 0.5, 4.0], mass_obs
    )
    _push!(
        "Convolved censored(LogNormal)+Gamma numeric cdf",
        batched(
            cdf,
            θ -> convolved(
                censored(LogNormal(θ[1], θ[2]); upper = θ[3]),
                Gamma(θ[4], 1.5)
            )
        ),
        [0.1, 0.9, 3.0, 2.2], mass_obs
    )
    _push!(
        "Difference Gamma-censored(LogNormal) numeric logpdf",
        summed(
            logpdf,
            θ -> difference(
                Gamma(θ[4], 1.5), censored(LogNormal(θ[1], θ[2]); lower = θ[3])
            )
        ),
        [0.1, 0.9, 0.6, 2.2], mass_obs
    )
    # The first part is narrow, and its weight is fitted.
    _push!(
        "Convolved mixture with a narrow part+Gamma logpdf",
        θ -> begin
            parts = [LogNormal(θ[1], 0.02), LogNormal(θ[2], 0.6)]
            mixture = MixtureModel(parts, [θ[3], 1 - θ[3]])
            return sum(logpdf(convolved(mixture, Gamma(2.0, 1.5)), [5.0, 8.0]))
        end,
        [1.5, 1.0, 0.3]
    )
    # A truncation that cuts the narrow part.
    _push!(
        "Convolved truncated mixture+Gamma logpdf",
        θ -> begin
            parts = [LogNormal(θ[1], 0.02), LogNormal(θ[2], 0.6)]
            mixture = MixtureModel(parts, [θ[3], 1 - θ[3]])
            held = truncated_ad_safe(mixture; upper = 4.6)
            return sum(logpdf(convolved(held, Gamma(2.0, 1.5)), [5.0, 8.0]))
        end,
        [1.5, 1.0, 0.3]
    )
    # A truncation that leaves nothing of the first part.
    _push!(
        "Convolved truncated mixture with an empty part+Gamma logpdf",
        θ -> begin
            parts = [LogNormal(20.0, 0.02), LogNormal(θ[1], 0.6)]
            mixture = MixtureModel(parts, [θ[2], 1 - θ[2]])
            held = truncated_ad_safe(mixture; upper = θ[3])
            return sum(logpdf(convolved(held, Gamma(2.0, 1.5)), [5.0, 8.0]))
        end,
        [1.0, 0.3, 4.6]
    )
    # Batches at given points, for a law that holds an array.
    _push!(
        "Mixture combinations logcdf and logccdf batches",
        (θ, x) -> begin
            parts = [LogNormal(θ[1], 0.02), LogNormal(θ[2], 0.6)]
            mixture = MixtureModel(parts, [θ[3], 1 - θ[3]])
            delay = Gamma(2.0, 1.5)
            return sum(logcdf(convolved(mixture, delay), x)) +
                sum(logccdf(difference(delay, mixture), x))
        end,
        [1.5, 1.0, 0.3], [2.0, 5.0]
    )
    _push!(
        "Convolved mixture of censored(LogNormal)+Gamma cdf",
        batched(
            cdf,
            θ -> begin
                parts = [
                    censored(LogNormal(θ[1], 0.9); lower = θ[2]),
                    censored(LogNormal(θ[3], 0.5); lower = θ[2]),
                ]
                convolved(MixtureModel(parts, [0.4, 0.6]), Gamma(2.0, 1.5))
            end
        ),
        [0.1, 0.6, 1.2], mass_obs
    )
    # A window beside a mixture, and beside a mixture that holds one. The
    # weights are fitted. The type of the value is not known from that of the
    # mixture, and Enzyme forward needs it to be.
    typed(f) = (θ, xs) -> oftype(sum(θ), f(θ, xs))
    for (name, window) in (
            ("Uniform", θ -> Uniform(0.0, θ[end])),
            ("tilted window", θ -> ExponentiallyTilted(0.0, θ[end], 0.4)),
        )
        two = θ -> MixtureModel(
            [Gamma(θ[1], θ[2]), LogNormal(θ[3], 0.5)], [θ[4], 1 - θ[4]]
        )
        nested = θ -> MixtureModel(
            [two(θ), Gamma(9.0, 0.5)], [θ[5], 1 - θ[5]]
        )
        start = [2.1, 1.6, 1.1, 0.3, 0.5, 1.0]
        points = [0.4, 4.0, 12.0]
        _push!(
            "Convolved mixture+$name cdf and logccdf",
            typed() do θ, xs
                d = convolved(two(θ), window(θ))
                sum(x -> cdf(d, x) + logccdf(d, x), xs)
            end,
            start, points
        )
        _push!(
            "Convolved mixture+$name batch logpdf",
            typed(batched(logpdf, θ -> convolved(nested(θ), window(θ)))),
            start, points
        )
        _push!(
            "Convolved mixture+$name logmass",
            typed() do θ, xs
                logmass(convolved(nested(θ), window(θ)), xs[1], xs[2])
            end,
            start, points
        )
        _push!(
            "Convolved mixture+$name of one family, batch cdf",
            batched(
                cdf, θ -> convolved(
                    window(θ), MixtureModel(
                        [Gamma(θ[1], θ[2]), Gamma(θ[3], 0.5)], [θ[4], 1 - θ[4]]
                    )
                )
            ),
            [2.0, 1.5, 1.2, 0.3, 1.0], collect(1.0:21.0)
        )
        # One part is fixed whole, first or last.
        _push!(
            "Convolved mixture+$name with a fixed part",
            typed() do θ, xs
                fitted, fixed = Gamma(θ[1], 1.3), LogNormal(1.0, 0.5)
                first_fixed = MixtureModel([fixed, fitted], [1 - θ[2], θ[2]])
                last_fixed = MixtureModel([fitted, fixed], [θ[2], 1 - θ[2]])
                rest = window([1.0])
                sum(logpdf(convolved(first_fixed, rest), xs)) +
                    sum(cdf(convolved(last_fixed, rest), xs)) +
                    logccdf(convolved(last_fixed, rest), xs[1]) +
                    logpdf(convolved(0.5 + 1.5 * last_fixed, rest), xs[2])
            end,
            [2.1, 0.3], points
        )
    end
    _push!(
        "Convolved law by its mean+Uniform logpdf and logmass",
        (θ, xs) -> begin
            d = convolved(_GammaByMean(θ[1], θ[2]), Uniform(0.0, θ[3]))
            cut = truncated_ad_safe(_GammaByMean(θ[1], θ[2]); upper = 20.0)
            sum(logpdf(d, xs)) + logmass(d, xs[1], xs[2]) +
                cdf(convolved(cut, Uniform(0.0, θ[3])), xs[2])
        end,
        [6.1, 2.1, 1.0], [2.0, 5.0, 9.0]
    )
    for (name, combine) in (
            ("Convolved", (d, y) -> convolved(1 + d, y)), ("Product", product),
        )
        _push!(
            "$name scaled law by its mean+LogNormal logpdf",
            θ -> logpdf(
                combine(θ[3] * _GammaByMean(θ[1], θ[2]), LogNormal(1.0, 0.5)),
                6.0
            ),
            [6.0, 2.0, 1.0]
        )
    end
    _push!(
        "Convolved GeneralizedGamma+Uniform cdf, logccdf and logmass",
        (θ, xs) -> begin
            d = convolved(
                GeneralizedGamma(θ[1], θ[2], θ[3]), Uniform(0.0, θ[4])
            )
            sum(cdf(d, xs)) + logccdf(d, xs[2]) + logmass(d, xs[1], xs[2])
        end,
        [3.0, 2.6, 1.3, 1.0], [0.7, 2.0, 5.0]
    )
    # The first two points are inside the first window.
    for (name, make, θ0) in (
            ("Exponential", θ -> Exponential(θ[1]), [1.5, 1.0]),
            ("LogLogistic", θ -> LogLogistic(θ[1], θ[2]), [2.0, 3.0, 1.0]),
        )
        _push!(
            "Convolved $name+Uniform first window logpdf",
            batched(logpdf, θ -> convolved(make(θ), Uniform(0.0, θ[end]))),
            θ0, [0.3, 0.8, 1.7]
        )
    end
    # The window of the first point starts exactly at the shift of the delay.
    _push!(
        "Convolved shifted Gamma+Uniform ccdf at the shift",
        summed(
            ccdf,
            θ -> convolved(θ[1] + Gamma(θ[2], 1.0), Uniform(θ[3], θ[3] + θ[4]))
        ),
        [0.5, 2.0, 0.5, 1.0], [2.0, 3.0]
    )
    # The second point is the end of the window exactly.
    _push!(
        "Tilted window ccdf by quadrature at its end",
        (θ, xs) -> sum(
            x -> ccdf(
                convolved(
                    Gamma(θ[1], θ[2]), ExponentiallyTilted(0.0, θ[4], θ[3]);
                    method = NumericSolver()
                ), x
            ),
            xs
        ),
        [2.1, 1.3, -0.5, 2.0], [0.5, 2.0, 4.5]
    )
    si_obs = [1.5, 4.0, 7.5]
    gamma_gap(θ) = difference(Gamma(θ[3], θ[4]), Gamma(θ[3], θ[4]))
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier logpdf",
        summed(logpdf, θ -> convolved(Gamma(θ[1], θ[2]), gamma_gap(θ))),
        [2.5, 2.0, 3.0, 1.5], si_obs
    )
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier batched cdf",
        batched(cdf, θ -> convolved(Gamma(θ[1], θ[2]), gamma_gap(θ))),
        [2.5, 2.0, 3.0, 1.5], si_obs
    )
    _push!(
        "Convolved Gamma+Difference(Gamma,Gamma) Fourier wrt x",
        x -> logpdf(
            convolved(Gamma(2.5, 2.0), gamma_gap([2.5, 2.0, 3.0, 1.5])), x[1]
        ),
        [3.0]
    )
    _push!(
        "Convolved LogNormal+Difference(Gamma,Gamma) Fourier batched cdf",
        batched(cdf, θ -> convolved(LogNormal(θ[1], θ[2]), gamma_gap(θ))),
        [1.2, 0.4, 2.5, 1.5], si_obs
    )
    many_obs = collect(range(-1.0, 8.0; length = 10))
    _push!(
        "Convolved LogNormal+Difference(LN,LN) Fourier logpdf, many obs",
        (θ, xs) -> begin
            shared_leaf = LogNormal(θ[3], θ[4])
            d = convolved(
                LogNormal(θ[1], θ[2]), difference(shared_leaf, shared_leaf)
            )
            return sum(logpdf(d, xs))
        end,
        [0.5, 0.4, 0.3, 0.4], many_obs
    )
    _push!(
        "Convolved and Difference by FourierSolver, batched logs",
        (θ, xs) -> begin
            x, y = LogNormal(θ[1], θ[2]), Gamma(θ[3], θ[4])
            method = FourierSolver()
            return sum(logcdf(convolved(x, y; method), xs)) +
                sum(logccdf(difference(x, y; method), xs))
        end,
        [0.5, 0.4, 2.0, 1.5], [1.5, 2.5, 4.0]
    )
    # One point at a time, which quadrature takes.
    _push!(
        "Convolved LogNormal+LogNormal+Weibull logpdf and cdf",
        (θ, xs) -> begin
            d = convolved(
                LogNormal(θ[1], θ[2]), LogNormal(0.3, 0.4), Weibull(θ[3], θ[4])
            )
            return sum(x -> logpdf(d, x) + cdf(d, x), xs)
        end,
        [0.5, 0.4, 2.0, 1.5], [2.5, 4.0]
    )

    # A difference: a closed form, then quadrature in either part.
    _push!(
        "Difference Normal-Normal analytical",
        summed(logpdf, θ -> difference(Normal(θ[1], θ[2]), Normal(0.0, 1.0))),
        [1.0, 2.0], obs
    )
    _push!(
        "Difference Gamma-LogNormal numerical wrt X",
        summed(logpdf, θ -> difference(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [3.0, 1.0], obs
    )
    _push!(
        "Difference LogNormal-Gamma numerical wrt Y",
        summed(logpdf, θ -> difference(LogNormal(0.5, 0.4), Gamma(θ[1], θ[2]))),
        [3.0, 1.0], obs
    )

    # A product: a closed form, then quadrature in either part.
    _push!(
        "Product LogNormal*LogNormal analytical",
        summed(
            logpdf,
            θ -> product(LogNormal(θ[1], θ[2]), LogNormal(0.5, 0.4))
        ),
        [1.0, 0.3], obs
    )
    _push!(
        "Product Gamma*LogNormal numerical wrt X",
        summed(logpdf, θ -> product(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [3.0, 1.0], obs
    )
    _push!(
        "Product LogNormal*Gamma numerical wrt Y",
        summed(logpdf, θ -> product(LogNormal(0.5, 0.4), Gamma(θ[1], θ[2]))),
        [3.0, 1.0], obs
    )

    obs_discrete = [0.0, 1.0, 2.0, 3.0, 4.0]
    # Sums over the values of a count.
    _push!(
        "Convolved NegativeBinomial+Poisson lattice",
        summed(
            logpdf,
            θ -> convolved(NegativeBinomial(5.0, θ[1]), Poisson(θ[2]))
        ),
        [0.5, 2.0], obs_discrete
    )
    # The same with a closed form.
    _push!(
        "Convolved Poisson+Poisson analytical",
        summed(logpdf, θ -> convolved(Poisson(θ[1]), Poisson(θ[2]))),
        [2.0, 1.5], obs_discrete
    )
    _push!(
        "Difference Poisson-Geometric lattice",
        summed(logpdf, θ -> difference(Poisson(θ[1]), Geometric(0.3))),
        [2.0], obs_discrete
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
        [2.0, 0.4], obs_discrete
    )
    _push!(
        "Convolved truncated_ad_safe Poisson+Geometric lattice",
        (θ, ks) -> sum(ks) do k
            d = convolved(
                truncated_ad_safe(Poisson(θ[1]); lower = 1), Geometric(θ[2])
            )
            logpdf(d, k + 1) + ccdf(d, k + 1)
        end,
        [2.0, 0.3], obs_discrete
    )
    _push!(
        "Difference and Product Poisson lattice cdf",
        (θ, ks) -> sum(ks) do k
            a, b = Poisson(θ[1]), Poisson(θ[2])
            return cdf(difference(a, b), k) + cdf(product(a, b), k)
        end,
        [5.0, 4.0], [0, 2, 6]
    )
    _push!(
        "Product Poisson*Poisson lattice",
        summed(logpdf, θ -> product(Poisson(θ[1]), Poisson(θ[2]))),
        [2.0, 1.5], obs_discrete
    )

    # A count beside a delay: a sum over the values of the count.
    _push!(
        "Convolved Poisson+Normal mixed fold",
        summed(logpdf, θ -> convolved(Poisson(θ[1]), Normal(θ[2], 1.0))),
        [3.0, 0.0], obs
    )

    # Values of the count that put the delay below zero are left out.
    _push!(
        "Convolved Poisson+Gamma+LogNormal mixed fold",
        (θ, xs) -> sum(xs) do x
            d = convolved(Poisson(θ[1]), Gamma(θ[2], 1.0), LogNormal(θ[3], 0.5))
            logpdf(d, x) + logccdf(d, x)
        end,
        [2.0, 1.5, 0.2], [1.3, 5.2]
    )
    # Most values of the count put the delay past its bulk.
    _push!(
        "Convolved Poisson+Gamma mixed fold with a large count",
        (θ, xs) -> sum(xs) do x
            d = convolved(Poisson(θ[1]), Gamma(θ[2], θ[3]))
            logpdf(d, x) + logcdf(d, x) + logccdf(d, x)
        end,
        [80.0, 2.5, 1.2], [70.3, 95.0]
    )
    # A law that is a count only while its shift and scale are whole numbers.
    _push!(
        "Shifted and scaled counts beside a delay",
        θ -> begin
            delay = Gamma(θ[2], 1.0)
            shifted = convolved(3 + Poisson(θ[1]), delay)
            scaled = convolved(2 * Poisson(θ[1]), delay)
            return logpdf(shifted, 5.0) + cdf(scaled, 5.0) +
                logccdf(convolved(3 + Binomial(6, θ[1] / 5), delay), 5.0)
        end,
        [2.0, 1.5]
    )
    _push!(
        "Difference and Product of a Poisson+Exponential numerical",
        (θ, xs) -> sum(xs) do x
            both = convolved(Poisson(θ[1]), Exponential(θ[2]))
            other = Gamma(θ[3], 0.4)
            logpdf(difference(both, other), x) + logcdf(product(both, other), x)
        end,
        [2.0, 1.0, 3.0], [1.6, 3.3]
    )

    # The CDF reads the upper tail of a delay taken from a count.
    _push!(
        "Difference Poisson-Normal mixed fold",
        (θ, xs) -> sum(xs) do x
            d = difference(Poisson(θ[1]), Normal(θ[2], 1.0))
            logpdf(d, x) + logcdf(d, x)
        end,
        [3.0, 0.5], obs
    )
    _push!(
        "Difference Gamma-Poisson mixed fold",
        (θ, xs) -> sum(xs) do x
            d = difference(Gamma(θ[1], 1.0), Poisson(θ[2]))
            logpdf(d, x) + logcdf(d, x)
        end,
        [2.0, 3.0], obs
    )

    # The parameter has fitted ends, so the points of the integral move.
    _push!(
        "Mixed Poisson Uniform rate cdf",
        (θ, ks) -> sum(k -> cdf(mixed(Poisson, Uniform(θ[1], θ[2])), k), ks),
        [1.0, 3.0], [0, 2, 5]
    )
    # In a far tail the terms that count are not where the lattice has its mass.
    _push!(
        "Mixed fold survival in a far tail",
        (θ, xs) -> sum(xs) do x
            logccdf(convolved(Poisson(θ[1]), LogNormal(θ[2], 0.6)), x)
        end,
        [3.0, 0.5], [4.5, 24.9, 48.3]
    )

    # The point mass of a discrete subtrahend counts at the point itself.
    _push!(
        "Difference Poisson-DiscreteNonParametric mixed fold",
        (θ, xs) -> sum(xs) do x
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[2], 1 - θ[2]])
            logcdf(difference(Poisson(θ[1]), atoms), x)
        end,
        [3.0, 0.4], [0.5, 1.5, 3.2]
    )

    # Points that rounding moves off the masses.
    _push!(
        "Poisson+DiscreteNonParametric mixed fold on rounded masses",
        (θ, xs) -> sum(xs) do x
            atoms = DiscreteNonParametric([0.1, 0.3], [θ[2], 1 - θ[2]])
            d = convolved(Poisson(θ[1]), atoms)
            logpdf(d, x) + logcdf(d, x)
        end,
        [3.0, 0.4], [1.1, 2.3, 4.1]
    )

    # Distributions.jl does not differentiate a truncated Poisson.
    _push!(
        "Product Poisson*Gamma mixed fold",
        (θ, xs) -> sum(xs) do x
            d = product(truncated(Poisson(3.0), 1, 15), Gamma(θ[1], θ[2]))
            logpdf(d, x) + logcdf(d, x)
        end,
        [2.0, 1.0], obs
    )

    # Point masses merge into one set, and shift a delay beside them. The points
    # are off the ends of the support, where a shape has no derivative.
    _push!(
        "Convolved DiscreteNonParametric+DiscreteNonParametric collapse",
        (θ, xs) -> begin
            a = DiscreteNonParametric([0.0, 1.0, 2.0], θ ./ sum(θ))
            return sum(x -> logpdf(convolved(a, a), x), xs)
        end,
        [0.2, 0.3, 0.5], [1.0, 2.0, 3.0]
    )
    # In the values of the table, by which an infinite end is scaled.
    four(d, x) = cdf(d, x) + ccdf(d, x)^2 + pdf(d, x) + logpdf(d, x)
    _push!(
        "Products and ratios of a table and an unbounded law",
        θ -> begin
            table = DiscreteNonParametric([θ[1], θ[2], 4.0], [0.2, 0.3, 0.5])
            return four(product(table, Gamma(θ[3], 1.0)), 2.5) +
                four(product(table, θ[3] * Gamma(2.0, 1.0)), 2.5) +
                four(product(table, LogNormal(θ[3], 1.0)), 2.5) +
                four(ratio(Normal(θ[3], 1.0), table), 0.5)
        end,
        [1.1, 1.3, 1.7]
    )
    # The first point is below the support, where the log is `-Inf` and its
    # `exp` is zero.
    _push!(
        "Batches of points of a table and a delay",
        (θ, obs) -> begin
            weights = [θ[3], 0.5 - θ[3], 0.5]
            table = DiscreteNonParametric([θ[1], θ[2], 4.0], weights)
            d = convolved(table, Gamma(2.0, θ[2]))
            return sum(exp, logpdf(d, obs)) + sum(cdf(d, obs))
        end,
        [1.1, 1.3, 0.15], obs
    )
    _push!(
        "Batches of points of a closed form",
        (θ, obs) -> begin
            total = convolved(Normal(θ[1], θ[2]), Normal(1.0, θ[3]))
            waits = convolved(Gamma(θ[2], θ[3]), Gamma(2.0, θ[3]))
            return sum(logpdf(total, obs)) + sum(cdf(waits, obs))
        end,
        [1.1, 1.3, 0.7], obs
    )
    # Past the end `exp` keeps the value finite, and a `NaN` slope stays one.
    _push!(
        "Logs of a table and a delay past the end and far out",
        θ -> begin
            table = DiscreteNonParametric([0.5, θ[1]], [0.4, 0.6])
            delay = Gamma(θ[2], 1.0)
            total, gap = convolved(table, delay), difference(table, delay)
            past_end = exp(logccdf(gap, 3.1)) + exp(logcdf(total, 0.2)) +
                exp(logpdf(total, 0.2))
            far_out = logpdf(total, 900.0) + logccdf(total, 900.0) +
                logcdf(gap, -900.0)
            return past_end + far_out + logpdf(total, 2.5)
        end,
        [1.3, 2.0]
    )
    _push!(
        "Convolved DiscreteNonParametric+Gamma shift mixture",
        (θ, obs) -> begin
            w = θ[1:3] ./ sum(θ[1:3])
            a = DiscreteNonParametric([0.0, 0.25, 0.75], w)
            sum(x -> logpdf(convolved(a, Gamma(θ[4], 1.0)), x), obs)
        end,
        [0.2, 0.3, 0.5, 2.0], obs
    )

    # A ratio: a closed form, then quadrature in either part.
    _push!(
        "Ratio Normal/Normal analytical",
        summed(logpdf, θ -> ratio(Normal(0.0, θ[1]), Normal(0.0, θ[2]))),
        [2.0, 0.5], obs
    )
    _push!(
        "Ratio Gamma/LogNormal numerical wrt X",
        summed(logpdf, θ -> ratio(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4))),
        [3.0, 1.0], obs
    )
    _push!(
        "Ratio LogNormal/Gamma numerical wrt Y",
        summed(logpdf, θ -> ratio(LogNormal(0.5, 0.4), Gamma(θ[1], θ[2]))),
        [3.0, 1.0], obs
    )

    # A random sum: a recursion over the counts, a mixture of sums of each
    # length, and closed forms.
    _push!(
        "Compound Poisson∘Poisson Panjer lattice",
        summed(logpdf, θ -> compound(Poisson(θ[1]), Poisson(θ[2]))),
        [3.0, 2.0], obs_discrete
    )
    _push!(
        "Compound Poisson∘Gamma power mixture",
        (θ, zs) -> begin
            d = compound(Poisson(θ[1]), Gamma(θ[2], θ[3]))
            return sum(logpdf(d, zs)) + sum(z -> logccdf(d, z), zs)
        end,
        [3.0, 2.0, 1.0], [0.5, 5.0, 12.0]
    )
    _push!(
        "Point masses+Weibull survival in a far tail",
        (θ, zs) -> sum(zs) do z
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[1], 1 - θ[1]])
            logccdf(convolved(atoms, Weibull(θ[2], θ[3])), z)
        end,
        [0.4, 1.5, 2.0], [3.0, 40.0]
    )
    # A quantile found by a search, which has the derivative of its inverse.
    _push!(
        "Convolved Gamma+LogNormal numeric quantile",
        (θ, ps) -> sum(ps) do p
            quantile(convolved(Gamma(θ[1], θ[2]), LogNormal(θ[3], 0.5)), p)
        end,
        [2.0, 1.0, 0.5], [0.1, 0.5, 0.95]
    )
    _push!(
        "Point masses+Weibull numeric quantile",
        (θ, ps) -> sum(ps) do p
            atoms = DiscreteNonParametric([0.5, 1.5], [θ[1], 1 - θ[1]])
            quantile(convolved(atoms, Weibull(θ[2], θ[3])), p)
        end,
        [0.4, 1.5, 2.0], [0.1, 0.5, 0.95]
    )
    _push!(
        "Mixed Normal mean numeric quantile",
        summed(quantile, θ -> mixed(m -> Normal(m, 1.0), Normal(θ[1], θ[2]))),
        [0.5, 2.0], [0.1, 0.5, 0.95]
    )
    _push!(
        "Compound Poisson∘Bernoulli thinning analytical",
        summed(logpdf, θ -> compound(Poisson(θ[1]), Bernoulli(θ[2]))),
        [2.0, 0.3], obs_discrete
    )
    _push!(
        "Compound Binomial/NegativeBinomial/Geometric∘Bernoulli thinning",
        (θ, ks) -> begin
            b = compound(Binomial(5, θ[1]), Bernoulli(θ[2]))
            nb = compound(NegativeBinomial(θ[3], θ[1]), Bernoulli(θ[2]))
            g = compound(Geometric(θ[1]), Bernoulli(θ[2]))
            sum(k -> logpdf(b, k) + logpdf(nb, k) + logpdf(g, k), ks)
        end,
        [0.4, 0.3, 2.5], obs_discrete
    )
    # Each count with a pass of its own, and a nested one that has none.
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
        [0.4, 1.5, 2.5], obs_discrete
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
            [2.5, 0.4, 1.5], unsorted
        )
    end
    _push!(
        "Compound Binomial batch of counts",
        (θ, ks) -> begin
            d = compound(Binomial(9, θ[1]), Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(cdf(d, ks))
        end,
        [0.6, 1.5], unsorted
    )
    _push!(
        "Compound DiscreteNonParametric batch of counts",
        (θ, ks) -> begin
            count = DiscreteNonParametric([0, 1, 4], [0.2, θ[1], 0.8 - θ[1]])
            d = compound(count, Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(cdf(d, ks))
        end,
        [0.6, 1.5], unsorted
    )
    # `P(Z = 0)` underflows, so the recursion rescales on the way.
    _push!(
        "Compound Poisson∘Poisson large count",
        (θ, ks) -> begin
            d = compound(Poisson(θ[1]), Poisson(θ[2]))
            return sum(logpdf(d, ks)) + sum(k -> logcdf(d, k), ks)
        end,
        [800.0, 4.0], [400, 150]
    )
    # Thinned counts, which stay in their family.
    _push!(
        "Compound count∘Bernoulli closed-form cdf family",
        (θ, ks) -> begin
            counts = (
                NegativeBinomial(θ[1], θ[2]), Binomial(5, θ[2]), Poisson(θ[1]),
            )
            sum(counts) do count
                d = compound(count, Bernoulli(θ[3]))
                sum(ks) do k
                    logpdf(d, k) + cdf(d, k) + ccdf(d, k) + logcdf(d, k) +
                        logccdf(d, k)
                end
            end
        end,
        [1.5, 0.3, 0.6], [0, 2]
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
        [0.99, 0.5], [40, 34]
    )

    # The density of the two windows has a kink inside the integral.
    _push!(
        "Convolved Uniform+Uniform+Gamma numerical cdf",
        summed(
            cdf,
            θ -> convolved(
                Uniform(0.0, 1.0), Uniform(0.0, 1.0), Gamma(θ[1], θ[2]);
                method = NumericSolver()
            )
        ),
        [2.0, 1.0], obs
    )

    # Regrouped as a window plus two delays. The compiler can take minutes over
    # a sum across nested parts, once a gradient of it is called for each of a
    # tuple of cases, as the tests do.
    _push!(
        "Convolved (Gamma+LogNormal)+Uniform nested batched logpdf and moments",
        (θ, xs) -> begin
            inner = convolved(Gamma(θ[1], 1.0), LogNormal(0.5, θ[2]))
            d = convolved(inner, Uniform(0.0, θ[3]))
            return sum(logpdf(d, xs)) + mean(d) + var(d)
        end,
        [2.0, 0.4, 1.0], [1.5, 3.0, 6.0]
    )
    _push!(
        "Convolved Uniform+(Gamma+LogNormal) nested default cdf",
        summed(
            cdf,
            θ -> convolved(
                Uniform(0.0, 1.0),
                convolved(Gamma(2.0, 1.0), LogNormal(θ[1], 0.4))
            )
        ),
        [0.5], obs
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
        [0.6, 2.0, 0.5, 0.1], [0.4, 3.0, 40.0]
    )

    # The law of an incubation period is a constant of its own.
    _push!(
        "Convolved Gamma+Difference heterogeneous default logpdf",
        (θ, obs, inc) -> sum(
            x -> logpdf(convolved(Gamma(θ[1], θ[2]), difference(inc, inc)), x),
            obs
        ),
        [2.5, 2.0], obs, LogNormal(1.6, 0.5)
    )

    _push!(
        "Convolved Gamma+LogNormal mgf",
        (θ, obs) -> sum(
            t -> mgf(convolved(Gamma(θ[1], θ[2]), LogNormal(0.5, 0.4)), t),
            -obs ./ 10
        ),
        [2.0, 1.0], obs
    )

    # The law of a parameter, integrated over.
    _push!(
        "Mixed Poisson LogNormal law logpdf",
        summed(logpdf, θ -> mixed(Poisson, LogNormal(θ[1], θ[2]))),
        [0.5, 0.6], obs_discrete
    )

    # A law whose density is infinite at an end, for counts in the bulk and far
    # in the tail.
    _push!(
        "Mixed Poisson rough Gamma law logpdf and cdf",
        (θ, ks) -> begin
            d = mixed(Poisson, Gamma(θ[1], θ[2]))
            sum(k -> logpdf(d, k) + cdf(d, k), ks)
        end,
        [0.3, 5.0], [0, 2, 40]
    )
    # A duck-typed law gives only its density a derivative.
    _push!(
        "Mixed Poisson duck-typed rough Gamma law logpdf",
        summed(logpdf, θ -> mixed(Poisson, _DuckLaw(Gamma(θ[1], θ[2])))),
        [0.3, 5.0], [0, 2, 40]
    )
    _push!(
        "Mixed Poisson rough Weibull law logpdf",
        summed(logpdf, θ -> mixed(Poisson, Weibull(θ[1], θ[2]))),
        [0.5, 5.0], [0, 2, 40]
    )
    # A family given as a function.
    _push!(
        "Mixed Binomial Beta probability logpdf",
        summed(logpdf, θ -> mixed(p -> Binomial(6, p), Beta(θ[1], θ[2]))),
        [2.0, 3.0], [0, 1, 2, 4, 6]
    )

    # The family holds a law with parameters of its own.
    _push!(
        "Extinction probability of a count thinned at a random rate",
        (θ, gs) -> sum(gs) do generations
            thinned = _Thinned(NegativeBinomial(θ[1], θ[2]))
            return extinction_probability(
                mixed(thinned, Beta(θ[3], θ[4])); generations
            )
        end,
        [0.5, 0.1, 2.0, 3.0], [1, 4]
    )

    # Every function of such a law, with the count, the rate or both fitted.
    _push!(
        "All functions of a count thinned at a random rate",
        (θ, ns) -> begin
            count, rate = NegativeBinomial(θ[1], θ[2]), Beta(θ[3], θ[4])
            laws = (
                mixed(_Thinned(count), rate),
                mixed(_Thinned(count), Beta(2.0, 3.0)),
                mixed(_Thinned(NegativeBinomial(0.5, 0.1)), rate),
            )
            sum(laws) do d
                mean(d) + var(d) + sum(ns) do n
                    pdf(d, n) + logpdf(d, n) + cdf(d, n) + ccdf(d, n) +
                        logcdf(d, n) + logccdf(d, n) + mass(d, n, n + 2) +
                        logmass(d, n, n + 2) + pgf(d, n / 5)
                end
            end
        end,
        [0.5, 0.1, 2.0, 3.0], [1, 3]
    )

    # A rule built outside the function that is differentiated.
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
        [2.0, 1.0], obs, NumericSolver(GaussLegendre(; n = 8))
    )

    # Truncated at zero, and with no upper bound.
    _push!(
        "Convolved truncated_ad_safe Exponential+LogNormal cdf",
        summed(
            cdf,
            θ -> convolved(
                truncated_ad_safe(Exponential(θ[1]); lower = 0.0, upper = 6.0),
                truncated_ad_safe(
                    LogNormal(θ[2], 0.4); lower = 0.5, upper = Inf
                )
            )
        ),
        [1.5, 0.3], obs
    )

    # `strict = true` resolves the route while the law is built.
    _push!(
        "Convolved strict Gamma+Uniform cdf",
        summed(
            cdf, θ -> convolved(
                Gamma(θ[1], θ[2]), Uniform(0.0, 2.0); strict = true
            )
        ),
        [2.0, 1.0], obs
    )
    # The upper bound is a parameter too.
    _push!(
        "Convolved truncated Normal+Uniform cdf wrt the bound",
        summed(
            cdf, θ -> convolved(
                truncated(Normal(θ[1], θ[2]), 0.0, θ[3]), Uniform(0.0, 1.0)
            )
        ),
        [1.5, 1.0, 2.5], cdf_obs
    )

    # A quantile found by another package, which asks only for the derivatives.
    _push!(
        "Derivatives of a root found elsewhere",
        (θ, ps) -> sum(ps) do p
            search(scale, level) =
                (-scale * log1p(-level), (1 - level) / scale)
            q, density = nondifferentiable(search)(θ[1], p * θ[2])
            miss(q, scale, level) = level + expm1(-q / scale)
            return root_with_derivatives(miss, q, density, θ[1], p * θ[2])
        end,
        [1.6, 0.8], [0.2, 0.9]
    )

    # In log mean and log dispersion of the law of offspring.
    offspring(θ) = NegativeBinomial(exp(θ[2]), 1 / (1 + exp(θ[1] - θ[2])))
    _push!(
        "Extinction probability of a NegativeBinomial",
        (θ, ns) -> sum(ns) do n
            extinction_probability(offspring(θ); generations = n)
        end,
        log.([2.0, 0.5]), [1, 5, 50]
    )
    _push!(
        "Chain sizes of a NegativeBinomial",
        (θ, ns) -> sum(n -> logpdf(chain_size(offspring(θ)), n), ns) +
            logccdf(chain_size(offspring(θ); seeds = 3), 40),
        log.([0.7, 0.4]), [1, 1, 2, 5, 60]
    )
    _push!(
        "Chain sizes of growing outbreaks of an unnamed law",
        (θ, ns) -> begin
            d = chain_size(mixed(Poisson, LogNormal(θ[1], θ[2])); seeds = 2)
            sum(n -> logpdf(d, n), ns) + log(occurrence_probability(d)) +
                cdf(d, 6)
        end,
        [0.3, 0.6], [2, 4, 9]
    )
    _push!(
        "Chain sizes with each case seen by chance",
        (θ, ks) -> loglikelihood(
            compound(chain_size(offspring(θ)), Bernoulli(θ[3])), ks
        ),
        [log(0.6), log(0.5), 0.7], [0, 2, 5, 2]
    )
    _push!(
        "Top share and top fraction of a NegativeBinomial",
        (θ, xs) -> sum(xs) do x
            top_share(offspring(θ); top = x) +
                top_fraction(offspring(θ); share = x)
        end,
        log.([2.5, 0.16]), [0.2, 0.7]
    )
    _push!(
        "Top share and top fraction of continuous laws",
        (θ, xs) -> sum(xs) do x
            law = Gamma(θ[2], θ[1])
            heavy = LogNormal(θ[1], θ[2])
            top_share(law; top = x) + top_fraction(law; share = x) +
                top_share(heavy; top = x) + top_fraction(heavy; share = x)
        end,
        [1.3, 0.4], [0.2, 0.7]
    )
    _push!("pgf of a Poisson", θ -> pgf(Poisson(θ[1]), 0.6), [2.0])

    # The skewness and kurtosis, which every law reads from its cumulants.
    shape_of(d) = mean(d) + var(d) + skewness(d) + kurtosis(d)
    _push!(
        "Skewness and kurtosis of a sum and of a difference",
        θ -> begin
            x, y = Gamma(θ[1], θ[2]), LogNormal(θ[3], θ[4])
            shape_of(convolved(x, y, Dirac(θ[1]))) + shape_of(difference(x, y))
        end,
        [2.0, 1.5, 0.5, 0.4]
    )
    _push!(
        "Skewness and kurtosis of a product",
        θ -> shape_of(product(Gamma(θ[1], θ[2]), LogNormal(θ[3], θ[4]) + θ[1])),
        [2.0, 1.5, 0.5, 0.4]
    )
    _push!(
        "Skewness and kurtosis of ratios of Gammas and of point masses",
        θ -> begin
            share = DiscreteNonParametric([0.5, θ[3]], [θ[4], 1 - θ[4]])
            shape_of(ratio(Gamma(θ[1], 1.0), Gamma(θ[2], θ[3]))) +
                shape_of(ratio(Gamma(θ[1], θ[2]), share))
        end,
        [2.0, 9.0, 1.5, 0.3]
    )
    _push!(
        "Skewness and kurtosis of random sums",
        θ -> shape_of(compound(Poisson(θ[1]), Gamma(θ[2], θ[3]))) +
            shape_of(compound(NegativeBinomial(θ[1], θ[4]), Poisson(θ[2]))) +
            shape_of(compound(Binomial(6, θ[4]), Bernoulli(θ[4]))),
        [2.0, 1.5, 0.8, 0.4]
    )
    _push!(
        "Skewness and kurtosis of a sum with a mixture",
        θ -> begin
            mix = MixtureModel(
                [Gamma(θ[1], 1.0), Gamma(θ[2], 1.5)], [θ[3], 1 - θ[3]]
            )
            shape_of(convolved(mix, LogNormal(0.5, θ[3]))) +
                sum(cumulants(mix))
        end,
        [2.0, 5.0, 0.4]
    )
    # By the series near zero and by the closed form away from it.
    _push!(
        "Skewness and kurtosis of a sum with a tilted window",
        (θ, tilts) -> sum(tilts) do tilt
            window = ExponentiallyTilted(θ[1], θ[2], tilt * θ[3])
            shape_of(convolved(window, Exponential(θ[2])))
        end,
        [0.1, 1.2, 0.8], [0.0, 0.1, 2.0, -5.0]
    )
    # In the bounds as well as the parameters. `Distributions` cannot build a
    # truncated `Poisson` from a rate that is differentiated.
    sum_cut(d, lower, upper) =
        sum(cumulants(truncated_ad_safe(d, lower, upper)))
    _push!(
        "Cumulants of delays truncated above",
        θ -> sum_cut(Gamma(θ[1], θ[2]), nothing, θ[3]) +
            sum_cut(Weibull(θ[4], θ[2]), nothing, θ[3]),
        [2.3, 1.5, 6.0, 0.6]
    )
    _push!(
        "Cumulants of a LogNormal truncated on both sides",
        θ -> sum_cut(LogNormal(θ[1], θ[2]), θ[3], θ[4]),
        [1.0, 0.5, 1.5, 7.0]
    )
    _push!(
        "Cumulants of a LogNormal and a Normal with an open end",
        θ -> sum_cut(LogNormal(θ[1], θ[2]), θ[3], nothing) +
            sum_cut(Normal(θ[1], θ[2]), nothing, θ[3]),
        [0.5, 0.4, 1.2]
    )
    _push!(
        "Cumulants of truncated counts",
        θ -> sum_cut(Poisson(θ[1]), 1, nothing) +
            sum_cut(NegativeBinomial(θ[1], θ[2]), 1, 9),
        [2.0, 0.4]
    )
    _push!(
        "Cumulants of truncated mixtures and moved counts",
        θ -> begin
            mix = MixtureModel([Gamma(θ[1], 1.0), Gamma(3.0, θ[2])], [0.4, 0.6])
            return sum_cut(mix, θ[3], nothing) +
                sum_cut(convolved(mix, LogNormal(0.0, 0.5)), θ[3], nothing) +
                sum_cut(θ[2] * Poisson(θ[1]) + 0.5, nothing, 6.0)
        end,
        [2.0, 0.8, 1.2]
    )
    _push!(
        "Skewness and kurtosis of a sum with a truncated part",
        θ -> shape_of(
            convolved(
                Gamma(θ[1], θ[2]),
                truncated_ad_safe(LogNormal(θ[3], θ[4]); upper = θ[5])
            )
        ),
        [2.0, 1.5, 1.0, 0.5, 8.0]
    )
    _push!(
        "Skewness and kurtosis of a truncated sum",
        θ -> shape_of(
            truncated_ad_safe(
                convolved(Gamma(θ[1], 1.0), LogNormal(θ[2], 0.4));
                upper = θ[3]
            )
        ),
        [2.0, 0.5, 6.0]
    )

    return out
end

end # module ADFixtures
