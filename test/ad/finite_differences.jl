# Enzyme gradients through `Convolved(...)` construction, checked against
# central finite differences rather than the ForwardDiff reference the
# marginal scenarios use. The Enzyme extension marks the construction-time
# bookkeeping (`_resolve_closed_form`, `_check_components`,
# `_components_support`) inactive, so these cases pin that nothing
# parameter-dependent is lost: the Uniform window width and a truncation bound
# both enter the convolution as differentiated parameters.

@testsnippet EnzymeFiniteDifferences begin
    using ADTypes: AutoEnzyme
    using ConvolvedDistributions: NumericSolver, convolved, difference
    using DifferentiationInterface: gradient
    using Distributions: Gamma, LogNormal, Normal, Uniform, cdf, logcdf, logpdf,
        truncated
    using Enzyme: Enzyme
    using FiniteDifferences: central_fdm, grad
    using Test: @test

    # A plain global, not a `const`: with a `const` array folded into the
    # compiled kernel Enzyme reverse crashes LLVM's ADCE pass on Julia 1.13
    # (EpiAwarePackageTools#640) for the truncated case below.
    FD_XS = [0.5, 1.5, 3.0]

    # Each case has its own tolerance: the derivative in a Gamma's shape is
    # itself a difference in a window's closed form.
    function fd_cases()
        return (
            (
                "Uniform window width, closed-form logcdf",
                θ -> sum(
                    x -> logcdf(
                        convolved(Gamma(θ[1], θ[2]), Uniform(0.0, θ[3])), x
                    ), FD_XS
                ),
                [2.0, 1.5, 2.0], 1.0e-4,
            ),
            (
                "Uniform window width, closed-form logpdf",
                θ -> sum(
                    x -> logpdf(
                        convolved(LogNormal(θ[1], θ[2]), Uniform(0.0, θ[3])), x
                    ), FD_XS
                ),
                [1.0, 0.5, 2.0], 1.0e-6,
            ),
            (
                "numeric Gamma + Gamma cdf",
                θ -> sum(
                    x -> cdf(
                        convolved(
                            Gamma(θ[1], 1.5), Gamma(3.0, θ[2]);
                            method = NumericSolver()
                        ), x
                    ), FD_XS
                ),
                [2.0, 1.0], 1.0e-6,
            ),
            (
                "numeric Difference cdf",
                θ -> sum(
                    x -> cdf(
                        difference(
                            Gamma(θ[1], 1.0), Gamma(2.0, θ[2]);
                            method = NumericSolver()
                        ), x - 2.0
                    ), FD_XS
                ),
                [3.0, 1.5], 1.0e-6,
            ),
            (
                "truncated component with a parameter bound",
                θ -> sum(
                    x -> cdf(
                        convolved(
                            truncated(Normal(θ[1], θ[2]), 0.0, θ[3]),
                            Uniform(0.0, 1.0)
                        ), x
                    ), FD_XS
                ),
                [1.5, 1.0, 2.5], 1.0e-6,
            ),
        )
    end

    function check_against_finite_differences(mode)
        backend = AutoEnzyme(mode = Enzyme.set_runtime_activity(mode))
        for (name, f, θ, rtol) in fd_cases()
            reference = grad(central_fdm(5, 1), f, θ)[1]
            @test gradient(f, backend, θ) ≈
                reference rtol = rtol atol = 1.0e-9
        end
        return nothing
    end
end

@testitem "Enzyme reverse matches finite differences" tags = [
    :ad, :enzyme, :enzyme_reverse,
] setup = [EnzymeFiniteDifferences] begin
    check_against_finite_differences(Enzyme.Reverse)
end

@testitem "Enzyme forward matches finite differences" tags = [
    :ad, :enzyme, :enzyme_forward,
] setup = [EnzymeFiniteDifferences] begin
    check_against_finite_differences(Enzyme.Forward)
end
