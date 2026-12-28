# A mixture beside a window is the mixture of its parts beside the window. One
# at a time the parts keep their closed forms.

const _Mixture = Union{
    UnivariateMixture{Continuous},
    Distributions.AffineDistribution{
        <:Real, Continuous, <:UnivariateMixture{Continuous},
    },
}
const _MixtureBeside{W} = Union{Tuple{_Mixture, W}, Tuple{W, _Mixture}}
const _WindowedMixture = Convolved{
    <:Union{_MixtureBeside{Uniform}, _MixtureBeside{ExponentiallyTilted}},
    <:AnalyticalSolver,
}

_mixture(parts::Tuple{_Mixture, Any}) = parts[1]
_mixture(parts) = parts[2]
_weighted(d::UnivariateMixture) = zip(probs(d), components(d))
_weighted(d) = _weighted(d.ρ)
_with_part(c, parts::Tuple{_Mixture, Any}) =
    (_in_mixture(parts[1], c), parts[2])
_with_part(c, parts) = (parts[1], _in_mixture(parts[2], c))
_in_mixture(::UnivariateMixture, c) = c
_in_mixture(d, c) = d.μ + d.σ * c

# `f(d, parts, x..., method)`, such as `convolved_cdf`, with the part `c` of the
# mixture in its place. A function of its own, as the parts can be of any type.
# A part must not be stored beside its weight: Enzyme then gives a wrong
# gradient if the part is fixed.
function _of_part(f::F, c, parts, method, x...) where {F}
    pair = _with_part(c, parts)
    return f(Convolved(pair, method), pair, x..., method)
end

function _sum_parts(f::F, d, parts, x::Real...) where {F}
    T = _quad_eltype(d, first(promote(x...)))
    total = zero(T)
    for (p, c) in _weighted(_mixture(parts))
        total += convert(T, p * _of_part(f, c, parts, d.method, x...))::T
    end
    return total
end
function _sum_parts(f::F, d, parts, xs::AbstractVector) where {F}
    T = _quad_eltype(d, zero(eltype(xs)))
    totals = zeros(T, length(xs))
    for (p, c) in _weighted(_mixture(parts))
        _add!(totals, p, _of_part(f, c, parts, d.method, xs))
    end
    return totals
end
function _add!(totals, p, values)
    for i in eachindex(totals, values)
        totals[i] += p * values[i]
    end
    return
end
# The same sum on the log scale, for one too small to add up.
function _log_sum_parts(f::F, d, parts, x::Real...) where {F}
    T = _quad_eltype(d, first(promote(x...)))
    total = T(-Inf)
    for (p, c) in _weighted(_mixture(parts))
        value = _of_part(_log_of, c, parts, d.method, f, x...)
        term = convert(T, log(p) + value)::T
        primal(term) == -Inf && continue
        total = primal(total) == -Inf ? term : logaddexp(total, term)
    end
    return total
end
# A part that cannot give `x` has a log density with no derivative.
function _log_of(d, parts, f::F, x, rest...) where {F}
    f === convolved_logpdf && !insupport(d, x) &&
        return oftype(float(x), -Inf)
    return f(d, parts, x, rest...)
end

_log_mixture(f::F, d, parts, x, p) where {F} =
    _underflows(p) ? _log_sum_parts(f, d, parts, x) : log(p)

for W in (:Uniform, :ExponentiallyTilted)
    for f in (:convolved_cdf, :convolved_ccdf, :convolved_pdf)
        @eval $f(
            d::Convolved, parts::_MixtureBeside{$W}, x::Real,
            ::AnalyticalSolver
        ) = _sum_parts($f, d, parts, x)
    end
    for (logf, f, other) in (
            (:convolved_logcdf, :convolved_cdf, :convolved_ccdf),
            (:convolved_logccdf, :convolved_ccdf, :convolved_cdf),
        )
        @eval function $logf(
                d::Convolved, parts::_MixtureBeside{$W}, x::Real,
                m::AnalyticalSolver
            )
            p = $f(d, parts, x, m)
            primal(p) > _NEAR_ONE && return log1p(-$other(d, parts, x, m))
            return _log_mixture($logf, d, parts, x, p)
        end
    end
    @eval convolved_logpdf(
        d::Convolved, parts::_MixtureBeside{$W}, x::Real, m::AnalyticalSolver
    ) = _log_mixture(
        convolved_logpdf, d, parts, x, convolved_pdf(d, parts, x, m)
    )
end

# A batch shares its work beside a uniform window, and gains nothing from it
# beside a tilted one.
for f in (:convolved_cdf, :convolved_pdf)
    @eval $f(
        d::Convolved, parts::_MixtureBeside{Uniform},
        xs::AbstractVector{<:Real}, ::AnalyticalSolver
    ) = _sum_parts($f, d, parts, xs)
end
convolved_logpdf(
    d::Convolved, parts::_MixtureBeside{Uniform}, xs::AbstractVector{<:Real},
    m::AnalyticalSolver
) = _logs!(convolved_pdf(d, parts, xs, m), d, parts, xs)
function _logs!(ps, d, parts, xs)
    for i in eachindex(ps, xs)
        ps[i] = _log_mixture(convolved_logpdf, d, parts, xs[i], ps[i])
    end
    return ps
end
has_point_method(
    ::Union{
        typeof(convolved_cdf), typeof(convolved_pdf), typeof(convolved_logpdf),
    },
    ::_MixtureBeside{ExponentiallyTilted}
) = true

mass(d::_WindowedMixture, from::Real, to::Real) =
    _replayed(_mixture_mass, d, from, to)
_mixture_mass(d, from, to) =
    _sum_parts(_mass_of, d, d.components, from, to)
_mass_of(d, parts, from, to, method) = mass(d, from, to)
logmass(d::_WindowedMixture, from::Real, to::Real) =
    _replayed(_mixture_logmass, d, from, to)
function _mixture_logmass(d, from, to)
    p = _mixture_mass(d, from, to)
    _underflows(p) || return log(p)
    return _log_sum_parts(_logmass_of, d, d.components, from, to)
end
_logmass_of(d, parts, from, to, method) = logmass(d, from, to)

# Every part has to have the closed form that the sum is said to have.
_resolve_closed_form(
    parts::Union{_MixtureBeside{Uniform}, _MixtureBeside{ExponentiallyTilted}},
    m::AnalyticalSolver
) = mapreduce((a, b) -> map(&, a, b), _weighted(_mixture(parts))) do (_, c)
    _resolve_closed_form(_with_part(c, parts), m)
end
