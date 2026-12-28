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

_mixture(parts::Tuple{_Mixture, Any}) = parts
_mixture(parts) = reverse(parts)
_weights(d::UnivariateMixture) = probs(d)
_weights(d) = _weights(d.ρ)
_laws(d::UnivariateMixture) = components(d)
_laws(d) = _laws(d.ρ)
# How the mixture is shifted and scaled, and a part `c` moved in that way.
_move(::UnivariateMixture) = nothing
_move(d) = d.μ, d.σ
_moved_part(::Nothing, c) = c
_moved_part((shift, scale), c) = shift + scale * c

# The law of one part beside the window. This and the function that uses it are
# called for each part, as the parts can be of any type. A part must not be
# stored beside its weight: Enzyme then gives a wrong gradient if the part is
# fixed.
_of_part(c, move, window, method) =
    Convolved((_moved_part(move, c), window), method)
_part_value(f::F, c, move, window, method, x::Vararg{Any, N}) where {F, N} =
    f(_of_part(c, move, window, method), x...)

# `f`, such as `cdf`, of the mixture, from that of each part. The type of the sum
# is that of its terms, as asking parts of any type for theirs is slow.
function _sum_parts(f::F, d, x::Vararg{Any, N}) where {F, N}
    mix, window = _mixture(d.components)
    ps, cs, move = _weights(mix), _laws(mix), _move(mix)
    total = _weighted(f, ps[1], cs[1], move, window, d.method, x...)
    for i in 2:length(ps)
        term = _weighted(f, ps[i], cs[i], move, window, d.method, x...)
        total += term
    end
    return total
end
_weighted(f::F, p, c, rest::Vararg{Any, N}) where {F, N} = p * _part_value(f, c, rest...)
# The same sum on the log scale, for one too small to add up.
function _log_sum_parts(f::F, d, x::Vararg{Any, N}) where {F, N}
    mix, window = _mixture(d.components)
    ps, cs, move = _weights(mix), _laws(mix), _move(mix)
    total = _log_weighted(f, ps[1], cs[1], move, window, d.method, x...)
    for i in 2:length(ps)
        term = _log_weighted(f, ps[i], cs[i], move, window, d.method, x...)
        primal(term) == -Inf && continue
        total = primal(total) == -Inf ? term : logaddexp(total, term)
    end
    return total
end
_log_weighted(
    f::F, p, c, move, window, method, x::Vararg{Any, N}
) where {F, N} =
    log(p) + _part_value(_log_of, c, move, window, method, f, x...)
# A part that cannot give `x` has a log density with no derivative.
_log_of(d, f::F, x::Vararg{Any, N}) where {F, N} =
    f === logpdf && !insupport(d, first(x)) ? oftype(float(first(x)), -Inf) :
    f(d, x...)

_log_mixture(f::F, d, p, x::Vararg{Any, N}) where {F, N} =
    _underflows(p) ? _log_sum_parts(f, d, x...) : log(p)

for W in (:Uniform, :ExponentiallyTilted)
    for (f, direct) in (
            (:convolved_cdf, :cdf), (:convolved_ccdf, :ccdf),
            (:convolved_pdf, :pdf),
        )
        @eval $f(
            d::Convolved, ::_MixtureBeside{$W}, x::Real, ::AnalyticalSolver
        ) = _sum_parts($direct, d, x)
    end
    for (logf, direct, f, other) in (
            (:convolved_logcdf, :logcdf, :cdf, :ccdf),
            (:convolved_logccdf, :logccdf, :ccdf, :cdf),
        )
        @eval function $logf(
                d::Convolved, ::_MixtureBeside{$W}, x::Real, ::AnalyticalSolver
            )
            p = _sum_parts($f, d, x)
            primal(p) > _NEAR_ONE && return log1p(-_sum_parts($other, d, x))
            return _log_mixture($direct, d, p, x)
        end
    end
    @eval convolved_logpdf(
        d::Convolved, ::_MixtureBeside{$W}, x::Real, ::AnalyticalSolver
    ) = _log_mixture(logpdf, d, _sum_parts(pdf, d, x), x)
end

# A batch shares its work beside a uniform window, and gains nothing from it
# beside a tilted one.
for (f, direct) in ((:convolved_cdf, :cdf), (:convolved_pdf, :pdf))
    @eval $f(
        d::Convolved, ::_MixtureBeside{Uniform}, xs::AbstractVector{<:Real},
        ::AnalyticalSolver
    ) = _sum_parts($direct, d, xs)
end
convolved_logpdf(
    d::Convolved, ::_MixtureBeside{Uniform}, xs::AbstractVector{<:Real},
    ::AnalyticalSolver
) = _logs!(_sum_parts(pdf, d, xs), d, xs)
function _logs!(ps, d, xs)
    for i in eachindex(ps, xs)
        ps[i] = _log_mixture(logpdf, d, ps[i], xs[i])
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
_mixture_mass(d, from, to) = _sum_parts(mass, d, from, to)
logmass(d::_WindowedMixture, from::Real, to::Real) =
    _replayed(_mixture_logmass, d, from, to)
_mixture_logmass(d, from, to) =
    _log_mixture(logmass, d, _mixture_mass(d, from, to), from, to)

# Every part has to have the closed form that the sum is said to have.
function _resolve_closed_form(
        parts::Union{
            _MixtureBeside{Uniform}, _MixtureBeside{ExponentiallyTilted},
        }, m::AnalyticalSolver
    )
    mix, window = _mixture(parts)
    return mapreduce((a, b) -> map(&, a, b), _laws(mix)) do c
        d = _computed(_of_part(c, _move(mix), window, m))
        _resolve_closed_form(d.components, m)
    end
end
