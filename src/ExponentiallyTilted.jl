@doc raw"""
A law on `[a, b]` whose density grows at the rate `r`, or falls for a negative
one.

Infections in a window of an epidemic that grows at the rate `r` are spread like
this, as there are more of them towards its end.
With `r = 0` it is a `Uniform`.

For ``x \in [a, b]`` and ``r \ne 0`` the density is

```math
f(x) = \frac{r \exp(r (x - a))}{\exp(r (b - a)) - 1}.
```

[`convolved`](@ref) has a closed form or a series for its sum with an
`Exponential`, `Uniform`, `Normal`, `Gamma`, `Erlang`, `Chisq` or `LogNormal`,
which it uses where they lose no digits.

# Arguments
- `a`, `b`: the ends of the window.
- `r`: the growth rate of the density.

# Keyword Arguments
- `check_args`: whether to check that the arguments are finite and `a < b`
  (default `true`).

# Examples
```jldoctest
using ConvolvedDistributions, Distributions

infection = ExponentiallyTilted(0.0, 7.0, 0.2)
onset = convolved(infection, Gamma(4.0, 1.5))
round.((mean(infection), mean(onset), cdf(onset, 10.0)); digits = 4)

# output

(4.2912, 10.2912, 0.4959)
```
"""
struct ExponentiallyTilted{T <: Real} <: ContinuousUnivariateDistribution
    "The lower end of the window."
    a::T
    "The upper end of the window."
    b::T
    "The growth rate of the density."
    r::T

    function ExponentiallyTilted(
            a::Real, b::Real, r::Real; check_args::Bool = true
        )
        if check_args
            all(isfinite, (a, b, r)) || throw(
                ArgumentError("`a`, `b` and `r` must be finite")
            )
            a < b || throw(ArgumentError("`a` must be less than `b`"))
        end
        ps = promote(float(a), float(b), float(r))
        return new{eltype(ps)}(ps...)
    end
end

params(d::ExponentiallyTilted) = (d.a, d.b, d.r)
Distributions.partype(::ExponentiallyTilted{T}) where {T} = T
Base.eltype(::Type{<:ExponentiallyTilted{T}}) where {T} = T
minimum(d::ExponentiallyTilted) = d.a
maximum(d::ExponentiallyTilted) = d.b
insupport(d::ExponentiallyTilted, x::Real) = d.a <= x <= d.b
_asks_quantile(::ExponentiallyTilted) = true
_visits_fields(::Type{<:ExponentiallyTilted}) = true

# The law of `-X`.
_mirror(d::ExponentiallyTilted) =
    ExponentiallyTilted(-d.b, -d.a, -d.r; check_args = false)

# Each function below is smooth at `r = 0`, and does not overflow for a large
# `r`. Where a closed form cancels near zero, its Taylor series is used.

# `(exp(v) - 1) / v`
@inline function _exp_rel_expm1(v::Real)
    if abs(primal(v)) < 1.0e-5
        return 1 + v / 2 + v^2 / 6 + v^3 / 24 + v^4 / 120
    end
    return expm1(v) / v
end

# `log((exp(v) - 1) / v)`
function _log_exp_rel_expm1(v::Real)
    a = abs(v / 2)
    if primal(a) < 0.1
        s = a^2
        coefs = (1 / 6, -1 / 180, 1 / 2835, -1 / 37800)
        return v / 2 + oftype(s, s * evalpoly(s, coefs))
    end
    return v / 2 + a + log1p(-exp(-2a)) - log(2a)
end

# `log(1 + u) / u`
function _log1p_ratio(u::Real)
    abs(primal(u)) < 1.0e-2 || return log1p(u) / u
    coefs = (1.0, -1 / 2, 1 / 3, -1 / 4, 1 / 5, -1 / 6, 1 / 7, -1 / 8)
    return oftype(u, evalpoly(u, coefs))
end

# On `[0, 1]` with the rate `z`, the mean less a half and the variance.
function _unit_mean_shift(z::Real)
    if abs(primal(z)) < 0.2
        coefs = (1 / 12, -1 / 720, 1 / 30240, -1 / 1209600)
        return oftype(z, z * evalpoly(z^2, coefs))
    end
    return coth(z / 2) / 2 - 1 / z
end
function _unit_var(z::Real)
    if abs(primal(z)) < 0.2
        coefs = (1 / 12, -1 / 240, 1 / 6048, -1 / 172800, 1 / 5322240)
        return oftype(z, evalpoly(z^2, coefs))
    end
    # `exp(-|z|) / (1 - exp(-|z|))^2` is `1 / (2 sinh(z / 2))^2`.
    b = abs(z)
    return 1 / b^2 - exp(-b) / expm1(-b)^2
end

# Both are measured from the end where the density is larger.
function _tilt_pdf(d, x)
    w = d.b - d.a
    grows = primal(d.r) > 0
    from = grows ? x - d.b : x - d.a
    p = exp(d.r * from) / (w * _exp_rel_expm1(grows ? -d.r * w : d.r * w))
    return insupport(d, x) ? p : zero(p)
end
function _tilt_cdf(d, x)
    w, u = d.b - d.a, x - d.a
    F = if primal(d.r) > 0
        exp(d.r * (x - d.b)) * u * _exp_rel_expm1(-d.r * u) /
            (w * _exp_rel_expm1(-d.r * w))
    else
        u * _exp_rel_expm1(d.r * u) / (w * _exp_rel_expm1(d.r * w))
    end
    x <= d.a && return zero(F)
    return x >= d.b ? one(F) : _min2(one(F), F)
end

function _tilt_logpdf(d, x)
    w = d.b - d.a
    lp = d.r * (x - d.a) - log(w) - _log_exp_rel_expm1(d.r * w)
    return insupport(d, x) ? lp : oftype(lp, -Inf)
end
function _tilt_logcdf(d, x)
    w, u = d.b - d.a, x - d.a
    T = typeof(u / w * d.r)
    x <= d.a && return convert(T, -Inf)
    x >= d.b && return zero(T)
    lF = log(u / w) + _log_exp_rel_expm1(d.r * u) -
        _log_exp_rel_expm1(d.r * w)
    return _min2(zero(lF), lF)
end
_tilt_ccdf(d, x) = _tilt_cdf(_mirror(d), -x)
_tilt_logccdf(d, x) = _tilt_logcdf(_mirror(d), -x)

function _tilt_quantile(d, p)
    w = d.b - d.a
    z = d.r * w
    x = if primal(z) > 30
        # `exp(z)` can overflow, so it is taken out of the logarithm.
        d.b + log(p + (1 - p) * exp(-z)) / d.r
    else
        d.a + w * p * _exp_rel_expm1(z) * _log1p_ratio(p * expm1(z))
    end
    return p == 1 ? oftype(x, d.b) : clamp(x, d.a, d.b)
end

function _tilt_mean(d)
    w = d.b - d.a
    return (d.a + d.b) / 2 + w * _unit_mean_shift(d.r * w)
end
function _tilt_var(d)
    w = d.b - d.a
    return w^2 * _unit_var(d.r * w)
end
# One call on a ReverseDiff tape, which would otherwise keep the choice between
# a series and a closed form.
function _one_node(f::F, d, x...) where {F}
    isbits((d, x...)) && return f(d, x...)
    return forward_differentiated(f, d, x...)
end
for (f, value) in (
        (:pdf, :_tilt_pdf), (:logpdf, :_tilt_logpdf), (:cdf, :_tilt_cdf),
        (:logcdf, :_tilt_logcdf), (:ccdf, :_tilt_ccdf),
        (:logccdf, :_tilt_logccdf),
    )
    @eval $f(d::ExponentiallyTilted, x::Real) = _one_node($value, d, x)
end
function quantile(d::ExponentiallyTilted, p::Real)
    0 <= p <= 1 || throw(ArgumentError("`p` must be in [0, 1], got $p"))
    return _one_node(_tilt_quantile, d, p)
end
mean(d::ExponentiallyTilted) = _one_node(_tilt_mean, d)
var(d::ExponentiallyTilted) = _one_node(_tilt_var, d)

Base.rand(rng::AbstractRNG, d::ExponentiallyTilted{T}) where {T} =
    quantile(d, rand(rng, float(typeof(primal(zero(T))))))
