# The density of any law seen through a uniform window. The tails, for families
# with a closed form, are in `window_tails.jl`.

const _WINDOW_GL = _GL(8)
# Mean of `f` over `[l, h]` by a fixed rule.
function _window_mean(f::F, l, h) where {F}
    mid, half = (l + h) / 2, (h - l) / 2
    return _gl_reduce(s -> f(mid + half * s), _WINDOW_GL) / 2
end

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
        f(t) = pdf_ad_safe(component, t)
        return (f(m - δ) + f(m + δ)) / 2
    end
    return max(held, zero(held)) / w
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

_density_at(f::F, component, window, x::Real) where {F} =
    f(component, x, window)
_density_at(f::F, component, window, xs) where {F} =
    _at_each(f, component, xs, window)
for (f, density) in (
        (:convolved_pdf, :_uniform_window_pdf),
        (:convolved_logpdf, :_uniform_window_logpdf),
    )
    @eval $f(
        ::Convolved, parts::_BesideWindow{<:UnivariateDistribution}, x::Real,
        ::AnalyticalSolver
    ) = $density(first(_law_and_window(parts)), x, last(_law_and_window(parts)))
    # Through the method for one point, which a law may have of its own.
    @eval $f(
        d::Convolved, parts::_BesideWindow{<:UnivariateDistribution},
        xs::AbstractVector{<:Real}, m::AnalyticalSolver
    ) = _at_each(_by_point_form, d, xs, $f, parts, m)
    for X in (:Real, :(AbstractVector{<:Real}))
        @eval $f(
            ::Convolved,
            parts::_BesideWindow{<:Union{_WindowedLaw, _MeanTailLaw}}, x::$X,
            ::AnalyticalSolver
        ) = _widened(_density_at, $density, _law_and_window(parts)..., x)
    end
end
