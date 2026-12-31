# The skewness and kurtosis of a combination, exact and with no integration.
# Cumulants of independent parts add, so every law here gives its first four,
# and the skewness and kurtosis are read from them.

@doc raw"""
    cumulants(d)

The first four cumulants of `d`: its mean, its variance, its third central
moment, and its fourth central moment less three times the variance squared.

The cumulants of independent quantities add up, which their skewness and
kurtosis do not. With ``\kappa`` for the cumulants, the skewness is
``\kappa_3 / \kappa_2^{3/2}`` and the kurtosis ``\kappa_4 / \kappa_2^2``.

They come from the `mean`, `var`, `skewness` and `kurtosis` of `d`, where it has
them. A combination, a mixture, a truncated law, a shifted or scaled law, a
`Dirac`, a `BetaPrime` and an [`ExponentiallyTilted`](@ref) have a rule here.
Any other law gives an `ArgumentError` that names what is missing, as a censored
delay does. One that a law has but that does not exist is `NaN` or infinite.

Add a method for a law of your own that lacks one of the four functions.

# Arguments
- `d`: a distribution.

# Examples
```jldoctest
using ConvolvedDistributions, Distributions
using ConvolvedDistributions: cumulants

delays = MixtureModel([Gamma(2.0, 1.0), Gamma(6.0, 1.0)], [0.5, 0.5])
cumulants(delays)

# output

(4.0, 8.0, 20.0, 36.0)
```

# See also
- [`skewness`](@ref) and [`kurtosis`](@ref) of a combination.
"""
function cumulants(d)
    v = _moment(var, d)
    return _moment(mean, d), v, _moment(skewness, d) * v * sqrt(v),
        _moment(kurtosis, d) * v^2
end

# `f`, such as `mean`, of one part. `Distributions` has no `mean` of many
# truncated laws, for one, and says so with an error on iterating them. That it
# always fails is known from the types, so asking costs nothing.
function _moment(f::F, part) where {F}
    _check_moment(f, part)
    return f(part)
end
function _check_moment(f::F, part) where {F}
    Base.promote_op(f, typeof(part)) === Union{} && _no_moment(f, part)
    return nothing
end
# These say what is missing themselves.
_check_moment(f::F, ::AbstractConvolvedDistribution) where {F} = nothing
# Asked of the laws inside these, so that an error names the one without it.
# `Distributions` cannot differentiate the variance of a mixture either.
_moment(::typeof(mean), d::UnivariateMixture) =
    sum(w * _moment(mean, c) for (w, c) in zip(probs(d), components(d)))
function _moment(::typeof(var), d::UnivariateMixture)
    middle = _moment(mean, d)
    return sum(zip(probs(d), components(d))) do (w, c)
        w * (_moment(var, c) + (_moment(mean, c) - middle)^2)
    end
end
_moment(::typeof(mean), d::Distributions.AffineDistribution) =
    d.μ + d.σ * _moment(mean, d.ρ)
_moment(::typeof(var), d::Distributions.AffineDistribution) =
    d.σ^2 * _moment(var, d.ρ)
@noinline _no_moment(f, part) = throw(
    ArgumentError(
        "there is no `$(nameof(f))` for a $(_law_name(part)), and the " *
            "moments of a combination need that of each part"
    )
)
_law_name(d) = string(nameof(typeof(d)))
_law_name(d::Truncated) = "truncated " * _law_name(d.untruncated)
_law_name(d::Distributions.Censored) = "censored " * _law_name(d.uncensored)

const _Combination = Union{Convolved, Difference, Product, Ratio, Compound}
# The truncated form of one has no moments in `Distributions`.
const _AnyCombination = Union{_Combination, Truncated{<:_Combination}}

@doc raw"""
The skewness of a sum, difference, product, ratio or random sum, from that of
its parts.

It is exact, with no integration, and gives an `ArgumentError` where a part has
none.

See also: [`kurtosis`](@ref), [`cumulants`](@ref)
"""
function skewness(d::_AnyCombination)
    _, v, third, _ = cumulants(d)
    return third / (v * sqrt(v))
end

@doc raw"""
The excess kurtosis of a sum, difference, product, ratio or random sum, which is
zero for a `Normal`, from that of its parts.

It is exact, with no integration, and gives an `ArgumentError` where a part has
none.

See also: [`skewness`](@ref), [`cumulants`](@ref)
"""
function kurtosis(d::_AnyCombination)
    _, v, _, fourth = cumulants(d)
    return fourth / v^2
end
cumulants(d::Ratio) = cumulants(_ratio_moment_source(d))

cumulants(d::Convolved) = _over_parts(.+, cumulants, d.components)
function cumulants(d::Difference)
    x, y = cumulants(d.x), cumulants(d.y)
    return x[1] - y[1], x[2] + y[2], x[3] - y[3], x[4] + y[4]
end

# The cumulant function of a random sum is that of the count at that of a value.
function cumulants(d::Compound)
    n1, n2, n3, n4 = cumulants(d.count)
    x1, x2, x3, x4 = cumulants(d.summand)
    return (
        n1 * x1,
        n1 * x2 + n2 * x1^2,
        n1 * x3 + 3 * n2 * x1 * x2 + n3 * x1^3,
        n1 * x4 + n2 * (4 * x1 * x3 + 3 * x2^2) + 6 * n3 * x1^2 * x2 +
            n4 * x1^4,
    )
end

# With `X = a + x` and `Y = b + y`, a product less its mean is
# `a y + b x + x y`. Its central moments are sums of products of those of `x`
# and `y`. Moments about zero would lose digits for parts that vary little.
function cumulants(d::Product)
    a, x2, x3, x4 = _central(cumulants(d.x))
    b, y2, y3, y4 = _central(cumulants(d.y))
    second = a^2 * y2 + b^2 * x2 + x2 * y2
    third = a^3 * y3 + b^3 * x3 + x3 * y3 + 3 * a * x2 * y3 +
        3 * b * x3 * y2 + 6 * a * b * x2 * y2
    fourth = a^4 * y4 + b^4 * x4 + x4 * y4 + 4 * a * x3 * y4 +
        4 * b * x4 * y3 + 6 * a^2 * b^2 * x2 * y2 + 6 * a^2 * x2 * y4 +
        6 * b^2 * x4 * y2 + 12 * a^2 * b * x2 * y3 + 12 * a * b^2 * x3 * y2 +
        12 * a * b * x3 * y3
    return a * b, second, third, fourth - 3 * second^2
end
_central((mean, second, third, fourth)) =
    mean, second, third, fourth + 3 * second^2

cumulants(d::UnivariateMixture) =
    _mixture_cumulants(map(cumulants, components(d)), probs(d))
cumulants(d::DiscreteNonParametric) =
    _mixture_cumulants(map(_point_cumulants, support(d)), probs(d))
function _mixture_cumulants(parts, weights)
    middle = sum(w * first(part) for (w, part) in zip(weights, parts))
    moments = map(part -> _moments_about(middle, _central(part)), parts)
    second, third, fourth =
        ntuple(k -> sum(w * m[k] for (w, m) in zip(weights, moments)), Val(3))
    return middle, second, third, fourth - 3 * second^2
end
function _moments_about(middle, (mean, second, third, fourth))
    gap = mean - middle
    return second + gap^2, third + 3 * gap * second + gap^3,
        fourth + 4 * gap * third + 6 * gap^2 * second + gap^4
end

cumulants(d::Distributions.AffineDistribution) =
    _moved_cumulants(cumulants(d.ρ), d.μ, d.σ)
_moved_cumulants((k1, k2, k3, k4), μ, σ) =
    μ + σ * k1, σ^2 * k2, σ^3 * k3, σ^4 * k4

cumulants(d::Dirac) = _point_cumulants(d.value)
_point_cumulants(x) = float(x), zero(float(x)), zero(float(x)), zero(float(x))

# The skewness of these is infinite where they take one value only, which their
# cumulants are not.
cumulants(d::Poisson) = (λ = float(mean(d)); (λ, λ, λ, λ))
cumulants(d::Bernoulli) = _binomial_cumulants(1, succprob(d))
cumulants(d::Binomial) = _binomial_cumulants(ntrials(d), succprob(d))
function _binomial_cumulants(n, p)
    v = n * p * (1 - p)
    return n * p, v, v * (1 - 2 * p), v * (1 - 6 * p * (1 - p))
end

# `Distributions` has no kurtosis for this law, which a ratio of two `Gamma`s
# has. A moment is infinite from the order of the second parameter.
function cumulants(d::BetaPrime)
    a, b = params(d)
    m1 = _beta_prime_moment(a, b, 1)
    m2 = _beta_prime_moment(a, b, 2)
    m3 = _beta_prime_moment(a, b, 3)
    m4 = _beta_prime_moment(a, b, 4)
    second = m2 - m1^2
    third = m3 - 3 * m1 * m2 + 2 * m1^3
    fourth = m4 - 4 * m1 * m3 + 6 * m1^2 * m2 - 3 * m1^4
    return m1, second, third, fourth - 3 * second^2
end
function _beta_prime_moment(a, b, k)
    primal(b) > k || return oftype(a / b, Inf)
    return prod(i -> (a + i - 1) / (b - i), 1:k)
end

# The cumulants past the first two are the derivatives, by the rate `z` on
# `[0, 1]`, of `log((exp(z) - 1) / z)`.
cumulants(d::ExponentiallyTilted) =
    mean(d), var(d), _one_node(_tilt_third, d), _one_node(_tilt_fourth, d)
_tilt_third(d) = (w = d.b - d.a; w^3 * _unit_third(d.r * w))
_tilt_fourth(d) = (w = d.b - d.a; w^4 * _unit_fourth(d.r * w))
function _unit_third(z::Real)
    if abs(primal(z)) < 0.5
        coefs = (
            -1 / 120, 1 / 1512, -1 / 28800, 1 / 665280, -691 / 11887948800,
            1 / 479001600,
        )
        return oftype(z, z * evalpoly(z^2, coefs))
    end
    # `exp(-|z|) / (1 - exp(-|z|))^2` is `1 / (2 sinh(z / 2))^2`.
    b = abs(z)
    return sign(z) * (exp(-b) / expm1(-b)^2 * coth(b / 2) - 2 / b^3)
end
function _unit_fourth(z::Real)
    if abs(primal(z)) < 0.5
        coefs = (
            -1 / 120, 1 / 504, -1 / 5760, 1 / 95040, -691 / 1320883200,
            1 / 43545600,
        )
        return oftype(z, evalpoly(z^2, coefs))
    end
    b = abs(z)
    s = exp(-b) / expm1(-b)^2
    return 6 / b^4 - s * coth(b / 2)^2 - 2 * s^2
end
