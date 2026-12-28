# A shifted and scaled law `μ + σ * X` beside a window is `X` beside the window
# with its ends divided by `σ`, then shifted and scaled in the same way. So it
# has the closed form of `X`. A negative `σ` turns the line round, which swaps
# the ends of the window and the two tails.

const _MovedLaw = Distributions.AffineDistribution{<:Real, Continuous}
const _MovedBeside{W} = Union{Tuple{_MovedLaw, W}, Tuple{W, _MovedLaw}}
const _MovedWindow = Union{
    _MovedBeside{Uniform}, _MovedBeside{ExponentiallyTilted},
}

# The sum before it is shifted and scaled, and by how much it is.
function _unmoved(parts, method)
    law, window = parts[1] isa _MovedLaw ? parts : reverse(parts)
    μ, σ = law.μ, law.σ
    return Convolved((law.ρ, _divided(window, σ)), method), μ, σ
end
_divided(w::Uniform, σ) = Uniform(_ends_over(w, σ)...; check_args = false)
_divided(w::ExponentiallyTilted, σ) =
    ExponentiallyTilted(_ends_over(w, σ)..., w.r * σ; check_args = false)
function _ends_over(window, σ)
    a, b = minimum(window) / σ, maximum(window) / σ
    return primal(σ) < 0 ? (b, a) : (a, b)
end
# An infinite end is never divided, as a reverse pass would then find infinity
# times zero.
function _unmoved_at(x::Real, μ, σ)
    isinf(primal(x)) || return (x - μ) / σ
    return oftype((zero(x) - μ) / σ, primal(σ) < 0 ? -x : x)
end
_unmoved_at(xs, μ, σ) = map(x -> _unmoved_at(x, μ, σ), xs)

for (f, direct, other) in (
            (:convolved_cdf, :cdf, :ccdf), (:convolved_ccdf, :ccdf, :cdf),
            (:convolved_logcdf, :logcdf, :logccdf),
            (:convolved_logccdf, :logccdf, :logcdf),
        ), X in (:Real, :(AbstractVector{<:Real})),
        W in (:Uniform, :ExponentiallyTilted)

    @eval function $f(
            ::Convolved, parts::_MovedBeside{$W}, x::$X, m::AnalyticalSolver
        )
        d, μ, σ = _unmoved(parts, m)
        y = _unmoved_at(x, μ, σ)
        return primal(σ) < 0 ? $other(d, y) : $direct(d, y)
    end
end
for (f, direct, rescaled) in (
            (:convolved_pdf, :pdf, :(p ./ abs(σ))),
            (:convolved_logpdf, :logpdf, :(p .- log(abs(σ)))),
        ), X in (:Real, :(AbstractVector{<:Real})),
        W in (:Uniform, :ExponentiallyTilted)

    @eval function $f(
            ::Convolved, parts::_MovedBeside{$W}, x::$X, m::AnalyticalSolver
        )
        d, μ, σ = _unmoved(parts, m)
        p = $direct(d, _unmoved_at(x, μ, σ))
        return $rescaled
    end
end
for f in (:mass, :logmass)
    moved = Symbol(:_moved_, f)
    @eval function $moved(moved, from, to)
        d, μ, σ = _unmoved(moved.components, moved.method)
        y, z = _unmoved_at(from, μ, σ), _unmoved_at(to, μ, σ)
        return primal(σ) < 0 ? $f(d, z, y) : $f(d, y, z)
    end
    @eval $f(
        d::Convolved{<:_MovedWindow, <:AnalyticalSolver}, from::Real, to::Real
    ) = _replayed($moved, d, from, to)
end
_resolve_closed_form(
    parts::Union{_MovedBeside{Uniform}, _MovedBeside{ExponentiallyTilted}},
    m::AnalyticalSolver
) = _resolve_closed_form(first(_unmoved(parts, m)).components, m)
