module ConvolvedDistributionsMooncakeExt

using ConvolvedDistributions: ConvolvedDistributions, _NO_DERIVATIVE,
    _first_gradient, PrecompileTools
using Mooncake: Mooncake

# This marks both modes, where `@zero_adjoint` would only mark reverse.
for f in _NO_DERIVATIVE
    @eval Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
        typeof($f), Vararg,
    }
end

include("mooncake_forward_rule.jl")

if PrecompileTools.workload_enabled(ConvolvedDistributions)
    PrecompileTools.@compile_workload let x = [2.0, 3.0, 0.5]
        cache = Mooncake.prepare_gradient_cache(_first_gradient, x)
        Mooncake.value_and_gradient!!(cache, _first_gradient, x)
    end
end

end
