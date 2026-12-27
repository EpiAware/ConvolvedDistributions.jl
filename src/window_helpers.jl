# The parts of a window by name, and the window of a law with a partial mean of
# its own.

const _KnownWindowLaw = Union{_WindowedLaw, _MeanTailLaw}

@doc raw"

    uniform_window_cdf(component, window, x,
        partial_expectation = partial_expectation(component))

The CDF of `component + window` at `x`, a point or a vector of points, for a
`Uniform` `window`.

A delay of your own needs only its `cdf`, `minimum` and partial expectation:
with ``H(t) = t F(t) - \int_{-\infty}^t u f(u) \, \mathrm{d}u``, the CDF over a
window ``[a, b]`` is ``(H(x - a) - H(x - b)) / (b - a)``.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`: A function of `t` as
  [`partial_expectation`](@ref)`(component)` gives. It is not used for a law
  that this package has its own form for.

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
uniform_window_cdf(
    component::_KnownWindowLaw, window::Uniform, x, ::F = nothing
) where {F} =
    _answer(convolved_cdf, convolved(component, window), x)
uniform_window_cdf(
    component::UnivariateDistribution, window::Uniform, x,
    below::F = partial_expectation(component)
) where {F} = _by_parts(component, window, x, below, nothing)

@doc raw"

    uniform_window_ccdf(component, window, x,
        partial_expectation = partial_expectation(component),
        upper_partial_expectation = upper_partial_expectation(component))

The survival of `component + window` at `x`, a point or a vector of points, for
a `Uniform` `window`.

A delay of your own needs its `cdf`, `ccdf`, `minimum` and both partial
expectations, which keep the digits of a small survival.

# Arguments
- `component`: The distribution beside the window.
- `window`: The `Uniform` window distribution.
- `x`: A point, or a vector of them.
- `partial_expectation`, `upper_partial_expectation`: Functions of `t` as
  [`partial_expectation`](@ref)`(component)` and
  [`upper_partial_expectation`](@ref)`(component)` give. They are not used for a
  law that this package has its own form for.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

ConvolvedDistributions.uniform_window_ccdf(
    Gamma(2.0, 1.5), Uniform(0.0, 2.0), 30.0) ≈ 8.719061624331e-8

# output

true
```
"
uniform_window_ccdf(
    component::_KnownWindowLaw, window::Uniform, x, ::F = nothing, ::G = nothing
) where {F, G} =
    _answer(convolved_ccdf, convolved(component, window), x)
uniform_window_ccdf(
    component::UnivariateDistribution, window::Uniform, x,
    below::F = partial_expectation(component),
    above::G = upper_partial_expectation(component)
) where {F, G} = _by_parts(component, window, x, below, above)

# The window of a law from its partial means below and above a point, or for the
# CDF `nothing` for the one above.
function _by_parts(d, window, x::Real, below::F, above::G) where {F, G}
    T, h = _parts_type(d, window, x), x - minimum(window)
    _is_inside(d, h) || return _outside(T, d, h, above)
    top = _to_point(d, _lifted(d, h, window), below)
    p = _window_by_parts(d, window, h, top, nothing, below, above)
    return convert(T, p)
end
function _by_parts(
        d, window, xs::AbstractVector, below::F, above::G
    ) where {F, G}
    T, a = _parts_type(d, window, xs), minimum(window)
    out = T[_outside(T, d, x - a, above) for x in xs]
    # The first point inside the support gives `seen` its type.
    i = firstindex(xs)
    while i <= lastindex(xs) && !_is_inside(d, xs[i] - a)
        i += 1
    end
    i > lastindex(xs) && return out
    seen = _to_point(d, _held(_lifted(d, xs[i] - a, window)), below)
    for j in i:lastindex(xs)
        h = xs[j] - a
        _is_inside(d, h) || continue
        top = _to_point(d, _lifted(d, h, window), below, seen)
        out[j] = _window_by_parts(d, window, h, top, seen, below, above)
        seen = top
    end
    return out
end

# A tape keeps the branch it was recorded with, but takes `max` again on each
# replay. So where an end of the window is on one, no branch asks which side of
# the start of the support it is on. An end before the start is lifted to just
# inside, where a partial mean has a slope.
_is_taped(d, t) = !_is_plain(typeof(t - minimum(d)))
_is_inside(d, t) = t < Inf && (_is_taped(d, t) || minimum(d) < t)
function _lifted(d, t, window)
    start = minimum(d)
    _is_taped(d, t) && isfinite(primal(start)) || return t
    width = primal(maximum(window) - minimum(window))
    return max(t, start + 1.0e-12 * (width + abs(primal(start))))
end
_parts_type(d, window, x) =
    promote_type(float(eltype(x)), safe_partype(d), safe_partype(window))
_outside(::Type{T}, d, h, above) where {T} =
    (h <= minimum(d)) == (above === nothing) ? zero(T) : one(T)

# A point with the CDF and the partial mean below it. Two windows of a batch
# share it where they meet, and `seen` is the last one, or `nothing` for a
# single `x`. A density term in the point cancels between the two, so a batch
# takes both at a held point, and sharing loses no first derivative. A point
# that carries its derivative in its type is neither held nor shared.
_to_point(d, t, below::F) where {F} = (primal(t), cdf_ad_safe(d, t), below(t))
_to_point(d, t, below::F, ::Nothing) where {F} = _to_point(d, t, below)
_to_point(d, t, below::F, seen) where {F} =
    t isa AbstractFloat && t == first(seen) ? seen :
    _to_point(d, _held(t), below)
_held(t) = t
_held(t::AbstractFloat) = _fixed(t)

function _window_by_parts(
        d, window, h, top, seen, below::A, above::B
    ) where {A, B}
    w = maximum(window) - minimum(window)
    l = h - w
    t, s = _lifted(d, h, window), _lifted(d, l, window)
    _, F, M = top
    # A window over the edge of the support has no lower term.
    cut = primal(s) <= primal(minimum(d))
    # The terms are far larger than what is left of them in a narrow window.
    if !cut && primal(h) > 1.0e6 * primal(w)
        tail = above === nothing ? cdf_ad_safe : ccdf_ad_safe
        return _within(_window_mean(u -> tail(d, u), l, h))
    end
    if cut || above === nothing || F < oftype(F, 0.5)
        H = t * F - M
        if !cut
            _, F_s, M_s = _to_point(d, s, below, seen)
            H -= s * F_s - M_s
        end
        p = _within(H / w)
        return above === nothing ? p : 1 - p
    end
    _, F_s, M_s = _to_point(d, s, below, seen)
    # What was lifted has a survival of one.
    lifted = (s - l) - (t - h)
    t_, s_ = seen === nothing ? (t, s) : (_held(t), _held(s))
    N, N_s = _held_finite(above(t_)), _held_finite(above(s_))
    # The part of the mean in the window, from whichever side has the smaller
    # terms. Those above are about the size of the mean for a heavy tail, and
    # those below lose the far tail of a light one.
    from_below = M^2 + (t * F)^2
    from_above = N_s^2 + (s * (1 - F_s))^2
    weight = from_above / (from_below + from_above)
    part = weight * (M - M_s) + (1 - weight) * (N_s - N)
    S, S_s = ccdf_ad_safe(d, t_), ccdf_ad_safe(d, s_)
    return _within((t * S - s * S_s + part + lifted) / w)
end
_within(p) = clamp(p, zero(p), one(p))
# A mean that overflows is held at a finite size, so that its weight is finite.
_held_finite(x) = min(x, floatmax(typeof(primal(x)))^(1 // 4))

@doc raw"

    partial_expectation(component)

The partial first moment ``t \mapsto \int_{-\infty}^t u f(u) \, \mathrm{d}u``
of `component`.
A method for a delay of your own gives it a closed form in
[`uniform_window_cdf`](@ref).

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
partial_expectation(component::Union{_TailLaw, _MeanTailLaw}) =
    _partial_mean(component, false)

@doc raw"

    upper_partial_expectation(component)

The upper partial first moment ``t \mapsto \int_t^\infty u f(u) \, \mathrm{d}u``
of `component`.
[`uniform_window_ccdf`](@ref) needs a method of it for a delay of your own.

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
upper_partial_expectation(component::Union{_TailLaw, _MeanTailLaw}) =
    _partial_mean(component, true)

function _partial_mean(d, upper)
    # An unknown parameter gives `NaN`, as it does in a CDF.
    known = !any(isnan ∘ primal, params(d))
    has_mean = d isa _MeanTailLaw ? _has_mean(d) : isfinite(primal(mean(d)))
    known && !has_mean &&
        throw(DomainError(d, "a partial mean needs a finite mean"))
    return t -> _partial_mean(d, upper, t)
end
function _partial_mean(d, upper, t)
    L, p, o = _family(d), _numbers(d), _origin(d)
    _, F, M = _tails_at(L, (upper, upper), float(t - o), p, _setup(L, p...))
    return M + o * F
end
