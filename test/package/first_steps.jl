@testitem "a first mistake gets an answer that helps" begin
    using Distributions

    delay, report = Gamma(2.0, 1.0), LogNormal(1.0, 0.5)
    # Arithmetic between two distributions, and `convolve` for a pair with no
    # formula.
    for (f, verb) in (
            (+, "convolved"), (Distributions.convolve, "convolved"),
            (-, "difference"), (*, "product"), (/, "ratio"),
        )
        @test_throws "Use `$verb(x, y)`" f(delay, report)
    end
    message(f) = try
        f()
    catch err
        sprint(showerror, err)
    end
    @test !occursin("Use `", message(() -> delay + "a day"))
    @test !occursin("Use `", message(() -> 1 + "a day"))

    # A number, a type or data in place of a distribution.
    @test_throws "`d + 2.0`" convolved(delay, 2.0)
    @test_throws "`d - 2.0`" difference(delay, 2.0)
    @test_throws "`d * 2.0`" product(delay, 2.0)
    @test_throws "`d / 2.0`" ratio(delay, 2.0)
    @test_throws "`convolved(d, n)`" compound(3, delay)
    @test_throws "`Gamma` is a type" convolved(Gamma, report)
    @test_throws "fit a distribution" convolved([1.0, 2.5], report)
    @test_throws "a value of type String" convolved(delay, "report")

    # The count after the values, and values with no formula for their sum.
    @test_throws "count first" compound(delay, Poisson(3.0))
    @test_throws "`Gamma` or an `Exponential`" compound(Poisson(3.0), report)
end

@testitem "a law prints as its parts" begin
    using ConvolvedDistributions: GaussLegendre
    using Distributions

    text(d) = sprint(show, MIME"text/plain"(), d)
    parts = Gamma(2.0, 1.0), LogNormal(1.0, 0.5)
    @test occursin("= AnalyticalSolver()", text(convolved(parts...)))
    fine = NumericSolver(GaussLegendre(; n = 128))
    @test occursin(
        "= NumericSolver(GaussLegendre(128))",
        text(difference(parts...; method = fine))
    )
end
