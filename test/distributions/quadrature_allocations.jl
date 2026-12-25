@testitem "Scalar NumericSolver evaluation allocates only its mesh" begin
    using ConvolvedDistributions, Distributions, Test

    # The panel edges and the kinks they stop at are the only heap allocations
    # on a scalar numeric point. A closure capture or a `Union` of closure types
    # would allocate at every node.
    allocated(f, d, x) = @allocated f(d, x)
    ds = (
        convolved(Gamma(2.0, 1.5), Uniform(0.0, 1.0); method = NumericSolver()),
        convolved(
            LogNormal(1.0, 0.75), Gamma(3.0, 1.0); method = NumericSolver()
        ),
        difference(Gamma(3.0, 1.0), Gamma(2.0, 1.0); method = NumericSolver()),
        product(Gamma(3.0, 1.0), LogNormal(0.0, 0.5); method = NumericSolver()),
        ratio(Gamma(3.0, 1.0), Gamma(5.0, 1.0); method = NumericSolver()),
    )
    for d in ds, f in (cdf, pdf, logpdf)
        f(d, 3.0)
        @test allocated(f, d, 3.0) <= 832
    end
end
