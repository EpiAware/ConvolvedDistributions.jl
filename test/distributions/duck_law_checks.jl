# Construction checks shared by every constructor that takes component laws:
# a value that is not a law is refused with a named error, and a duck-typed
# discrete component is refused where it would be integrated as a density.

@testitem "constructors refuse a value that is not a law" begin
    using ConvolvedDistributions, Distributions, Test

    g = Gamma(2.0, 1.0)
    struct BareStruct end

    for bad in ("a", (1, 2), BareStruct(), [1.0, 2.0])
        @test_throws ArgumentError convolved(bad, g)
        @test_throws ArgumentError convolved(g, bad)
        @test_throws ArgumentError convolved([g, bad])
        @test_throws ArgumentError convolved((g, bad))
        @test_throws ArgumentError ConvolvedDistributions.Convolved((g, bad))
        @test_throws ArgumentError difference(bad, g)
        @test_throws ArgumentError difference(g, bad)
        @test_throws ArgumentError product(bad, g)
        @test_throws ArgumentError product(g, bad)
        @test_throws ArgumentError ratio(bad, g)
        @test_throws ArgumentError ratio(g, bad)
        @test_throws ArgumentError compound(Poisson(2.0), bad)
        @test_throws ArgumentError compound(bad, g)
    end

    # The error names the constructor and the missing method.
    err = try
        convolved("a", g)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("convolved", err.msg)
    @test occursin("pdf", err.msg)
    @test occursin("String", err.msg)
    err = try
        ratio(g, BareStruct())
        nothing
    catch e
        e
    end
    @test occursin("ratio", err.msg)
    @test occursin("BareStruct", err.msg)
end

@testitem "a duck-typed component needs only a density" begin
    using ConvolvedDistributions, Distributions, Test

    struct LogpdfOnly end
    Distributions.logpdf(::LogpdfOnly, x::Real) = logpdf(Normal(), x)
    struct PdfOnly end
    Distributions.pdf(::PdfOnly, x::Real) = pdf(Normal(), x)

    g = Gamma(2.0, 1.0)
    @test convolved(LogpdfOnly(), g) isa ConvolvedDistributions.Convolved
    @test convolved(PdfOnly(), g) isa ConvolvedDistributions.Convolved
    @test difference(PdfOnly(), g) isa ConvolvedDistributions.Difference
end

@testitem "a duck-typed discrete component is refused beside a continuous one" begin
    using ConvolvedDistributions, Distributions, Test

    struct DuckPoisson
        d::Poisson{Float64}
    end
    Distributions.pdf(x::DuckPoisson, v::Real) = pdf(x.d, v)
    Distributions.cdf(x::DuckPoisson, v::Real) = cdf(x.d, v)
    Distributions.insupport(x::DuckPoisson, v::Real) = v >= 0
    Base.minimum(x::DuckPoisson) = 0
    Base.maximum(x::DuckPoisson) = Inf
    Base.eltype(::Type{DuckPoisson}) = Int

    dp = DuckPoisson(Poisson(3.0))
    g = Gamma(2.0, 1.0)
    for build in (convolved, difference, product, ratio)
        @test_throws ArgumentError build(dp, g)
        @test_throws ArgumentError build(g, dp)
    end
    # Two integer-lattice ducks still take the exact lattice fold.
    @test cdf(convolved(dp, dp), 4) ≈
        cdf(convolved(Poisson(3.0), Poisson(3.0)), 4) rtol = 1.0e-10
    # Beside a genuine count the two add up to one.
    @test pdf(convolved(dp, Poisson(3.0), g), 5.5) ≈
        pdf(convolved(Poisson(6.0), g), 5.5)
    @test_throws ArgumentError convolved(dp, g, LogNormal())
end
