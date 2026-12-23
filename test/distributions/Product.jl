@testitem "Product rejects sign-crossing supports" begin
    using Distributions

    # v1 scope: both components must have non-negative support.
    @test_throws ArgumentError product(Normal(0.0, 1.0), Gamma(2.0, 1.0))
    @test_throws ArgumentError product(Gamma(2.0, 1.0), Normal(0.0, 1.0))
    @test_throws ArgumentError product(
        Uniform(-1.0, 1.0), LogNormal(0.5, 0.4)
    )
    err = try
        product(Normal(0.0, 1.0), Normal(0.0, 1.0))
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("non-negative", err.msg)
end

# The AD-safety of Product (gradients flowing through both components'
# parameters, on the numeric Mellin quadrature path) is covered by the
# multi-backend AD suite in `test/ADFixtures`, which has the AD backends
# as dependencies; the main test env does not.

@testitem "a duck-typed product: exact divisor fold, mixed stays numeric" begin
    using Distributions, Test
    const CD = ConvolvedDistributions

    # A discrete duck leaf types the combination `Discrete` and takes
    # the exact divisor fold, matching a real `Poisson`-`Poisson`
    # product.
    struct LatticeDuckPoisson end
    Distributions.logpdf(::LatticeDuckPoisson, x::Real) =
        logpdf(Poisson(3.0), x)
    Distributions.pdf(::LatticeDuckPoisson, x::Real) = pdf(Poisson(3.0), x)
    Distributions.minimum(::LatticeDuckPoisson) = 0
    Distributions.maximum(::LatticeDuckPoisson) = Inf
    Base.eltype(::Type{LatticeDuckPoisson}) = Int

    dp = product(LatticeDuckPoisson(), Poisson(2.0))
    @test Distributions.value_support(typeof(dp)) === Discrete
    @test CD.is_exact(dp)
    refp = product(Poisson(3.0), Poisson(2.0))
    for k in 0:15
        @test pdf(dp, k) ≈ pdf(refp, k) rtol = 1.0e-10
    end

    # A discrete duck pairs with a continuous leaf only through quadrature,
    # which cannot see an integer lattice of point masses, so the pair is
    # refused at construction instead of returning a density of zero.
    # A discrete duck WITH mass at zero is rejected at construction by
    # `_check_mixed_atom_at_zero`, exactly as a real discrete factor
    # would be.
    struct MassAtZeroDuckPoisson end
    Distributions.logpdf(::MassAtZeroDuckPoisson, x::Real) =
        logpdf(Poisson(3.0), x)
    Distributions.pdf(::MassAtZeroDuckPoisson, x::Real) =
        pdf(Poisson(3.0), x)
    Distributions.minimum(::MassAtZeroDuckPoisson) = 0
    Distributions.maximum(::MassAtZeroDuckPoisson) = Inf
    Base.eltype(::Type{MassAtZeroDuckPoisson}) = Int
    @test_throws ArgumentError product(
        MassAtZeroDuckPoisson(), Gamma(2.0, 1.0)
    )

    struct ZeroFreeDuckPoisson end
    Distributions.logpdf(::ZeroFreeDuckPoisson, x::Real) =
        x >= 1 ? logpdf(Poisson(3.0), x) : -Inf
    Distributions.pdf(::ZeroFreeDuckPoisson, x::Real) =
        x >= 1 ? pdf(Poisson(3.0), x) : 0.0
    Distributions.minimum(::ZeroFreeDuckPoisson) = 1
    Distributions.maximum(::ZeroFreeDuckPoisson) = Inf
    Base.eltype(::Type{ZeroFreeDuckPoisson}) = Int

    @test_throws ArgumentError product(
        ZeroFreeDuckPoisson(), Gamma(2.0, 1.0)
    )
end
