# The parts of a window by name.

@doc raw"

    uniform_window_cdf(component, window, x, partial_expectation)

The CDF of `component + window` at `x`, a point or a vector of points, for a
`Uniform` `window`.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`: Not needed, and not used.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.uniform_window_cdf(
    Gamma(2.0, 1.5), Uniform(0.0, 1.0), 3.0) ≈
    cdf(convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0)), 3.0)

# output

true
```
"
uniform_window_cdf(component, window::Uniform, x, _...) =
    _through_window(convolved_cdf, component, window, x)

@doc raw"

    uniform_window_ccdf(component, window, x, partial_expectation,
        upper_partial_expectation)

The survival of `component + window` at `x`, a point or a vector of points, for
a `Uniform` `window`.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`, `upper_partial_expectation`: Not needed, and not used.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.uniform_window_ccdf(
    Gamma(2.0, 1.5), Uniform(0.0, 2.0), 30.0) ≈ 8.719061624331e-8

# output

true
```
"
uniform_window_ccdf(component, window::Uniform, x, _...) =
    _through_window(convolved_ccdf, component, window, x)

# A family of one's own may call these from its own method, so it is integrated.
function _through_window(f::F, component, window, x) where {F}
    known = component isa Union{_WindowedLaw, _MeanTailLaw}
    method = known ? AnalyticalSolver() : NumericSolver()
    d = convolved(component, window; method)
    return f(d, d.components, x, d.method)
end

@doc raw"

    partial_expectation(component)

The partial first moment ``t \mapsto \int_{-\infty}^t u f(u) \, \mathrm{d}u``
of `component`.

# Arguments
- `component`: The distribution whose partial first moment is wanted.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.partial_expectation(Exponential(2.0))(1.0) ≈
    2 - 3 * exp(-0.5)

# output

true
```
"
partial_expectation(component) = _partial_mean(component, false)

@doc raw"

    upper_partial_expectation(component)

The upper partial first moment ``t \mapsto \int_t^\infty u f(u) \, \mathrm{d}u``
of `component`.

# Arguments
- `component`: The distribution whose upper partial first moment is wanted.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.upper_partial_expectation(Exponential(2.0))(1.0) ≈
    3 * exp(-0.5)

# output

true
```
"
upper_partial_expectation(component) = _partial_mean(component, true)

function _partial_mean(d::Union{_TailLaw, _MeanTailLaw}, upper)
    isfinite(primal(mean(d))) ||
        throw(DomainError(d, "a partial mean needs a finite mean"))
    L, p, o = _family(d), _numbers(d), _origin(d)
    shared = _setup(L, p...)
    return function (t)
        _, F, M = _tails_at(L, (upper, upper), float(t - o), p, shared)
        return M + o * F
    end
end
