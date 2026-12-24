const _WINDOW_GL = _GL(8)
# Mean of `f` over `[l, h]` by a fixed rule.
function _window_mean(f::F, l, h) where {F}
    mid, half = (l + h) / 2, (h - l) / 2
    return _gl_reduce(s -> f(mid + half * s), _WINDOW_GL) / 2
end

# `(h F(h) - M(h)) / w` for a window clipped at the support edge, where `M`
# is the partial expectation: the mass the window puts below `h`.
# f_S(x) = (F(x-a) - F(x-b)) / w, exact for any `component`. A mass at the noise
# floor is found on the log scale instead. Some families' AD-safe log
# probabilities are `-Inf` that deep in a tail (traded away for shape
# differentiability), and a two-point average of the density is used there,
# where nothing cancels.
function _uniform_window_pdf(component, x::Real, window::Uniform)
    a, b = minimum(window), maximum(window)
    w = b - a
    hi, lo = x - a, x - b
    held = mass(component, lo, hi)
    if lo > minimum(component) && held < sqrt(eps(typeof(held)))
        lg = logmass(component, lo, hi)
        isfinite(lg) && return exp(lg) / w
        m = x - (a + b) / 2
        δ = w / (2 * sqrt(oftype(w, 3)))
        return (pdf_ad_safe(component, m - δ) + pdf_ad_safe(component, m + δ)) /
            2
    end
    return max(held, zero(held)) / w
end

function convolved_pdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_pdf(component, x, window)
end

# Mirrored component order. `component` ranges over every
# `UnivariateDistribution`, including `Uniform` itself, so the mirror
# collides with the method above at `(Uniform, Uniform)`; the tie-break
# below resolves it (Aqua-clean, and the window is symmetric anyway).
function convolved_pdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::Real, m::AnalyticalSolver
    )
    return convolved_pdf(d, reverse(components), x, m)
end

function convolved_pdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_pdf(component, x, window)
end

# Vector-`x` forms, mirrored and tie-broken as the scalar methods
# above -- see `convolved_cdf`'s vector form for the batching rationale.
function convolved_pdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return _at_each(_uniform_window_pdf, component, x, window)
end

function convolved_pdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_pdf(d, reverse(components), x, m)
end

function convolved_pdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return _at_each(_uniform_window_pdf, component, x, window)
end

# Where the log mass is `-Inf` deep in a tail the density itself has the
# fallback.
function _uniform_window_logpdf(component, x::Real, window::Uniform)
    a, b = minimum(window), maximum(window)
    hi, lo = x - a, x - b
    S = _quad_eltype(component, float(hi))
    minimum(component) < hi && lo < maximum(component) ||
        return convert(S, isnan(x) ? NaN : -Inf)
    result = logmass(component, lo, hi) - log(b - a)
    isfinite(result) && return result
    p = _uniform_window_pdf(component, x, window)
    return p <= 0 ? oftype(float(p), -Inf) : log(p)
end

function convolved_logpdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_logpdf(component, x, window)
end

# Mirrored component order, with the same `(Uniform, Uniform)`
# tie-break as `convolved_pdf` above.
function convolved_logpdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::Real, m::AnalyticalSolver
    )
    return convolved_logpdf(d, reverse(components), x, m)
end

function convolved_logpdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::Real, ::AnalyticalSolver
    )
    component, window = components
    return _uniform_window_logpdf(component, x, window)
end

# Vector-`x` forms, mirrored and tie-broken as the scalar methods
# above.
function convolved_logpdf(
        d::Convolved,
        components::Tuple{UnivariateDistribution, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return _at_each(_uniform_window_logpdf, component, x, window)
end

function convolved_logpdf(
        d::Convolved,
        components::Tuple{Uniform, UnivariateDistribution},
        x::AbstractVector{<:Real}, m::AnalyticalSolver
    )
    return convolved_logpdf(d, reverse(components), x, m)
end

function convolved_logpdf(
        d::Convolved, components::Tuple{Uniform, Uniform},
        x::AbstractVector{<:Real}, ::AnalyticalSolver
    )
    component, window = components
    return _at_each(_uniform_window_logpdf, component, x, window)
end
