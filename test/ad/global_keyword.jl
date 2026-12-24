# A script's globals are not `const`. A gradient scenario cannot hold one, as
# the type of its objective is then not known.
@testitem "Enzyme takes a plain global as a keyword" tags = [
    :ad, :enzyme, :enzyme_forward, :enzyme_reverse,
] begin
    using ConvolvedDistributions: top_share, top_fraction
    using Distributions
    using Enzyme: Enzyme, Forward, Reverse
    import ForwardDiff

    part = 0.3
    law(x) = NegativeBinomial(x[1], x[2])
    share(x) = top_share(law(x); top = part)
    fraction(x) = top_fraction(law(x); share = part)
    at = [0.5, 0.3]
    for f in (share, fraction), mode in (Forward, Reverse)
        gradient = only(Enzyme.gradient(mode, f, at))
        @test gradient ≈ ForwardDiff.gradient(f, at) rtol = 1.0e-10
    end
end
