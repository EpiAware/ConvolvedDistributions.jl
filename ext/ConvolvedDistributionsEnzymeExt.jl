module ConvolvedDistributionsEnzymeExt

using ConvolvedDistributions: ConvolvedDistributions, _NO_DERIVATIVE,
    _PairPoints, _SplitPoints, _check_components, _check_route, _check_strict,
    _components_support, _first_gradient, _has_masses, _hides_masses,
    _panel_breaks, PrecompileTools
using Enzyme: Enzyme
using Enzyme.EnzymeRules: EnzymeRules
using ForwardDiff: Dual

ConvolvedDistributions._hidden_orders(::Dual) = Int(Enzyme.within_autodiff())
ConvolvedDistributions._may_be_nested(::AbstractFloat) =
    Enzyme.within_autodiff()

for f in _NO_DERIVATIVE
    @eval EnzymeRules.inactive(::typeof($f), args...) = nothing
end
# Enzyme alone needs these as well: more checks and questions about the types of
# the laws, which it would compile on every call that builds one, and the panel
# breaks of a Fourier sum.
for f in (
        _check_components, _check_route, _check_strict, _components_support,
        _has_masses, _hides_masses, _panel_breaks,
    )
    @eval EnzymeRules.inactive(::typeof($f), args...) = nothing
end
# These hold a mesh. A vector of them would otherwise need runtime activity.
EnzymeRules.inactive_type(::Type{<:Union{_PairPoints, _SplitPoints}}) = true

include("enzyme_forward_rule.jl")

# Enzyme crashes when a session calls a gradient that was saved here, so this is
# of a function no session can name. The rest of what it compiles is safe.
if PrecompileTools.workload_enabled(ConvolvedDistributions)
    PrecompileTools.@compile_workload let hidden = t -> _first_gradient(t)
        Enzyme.gradient(Enzyme.Reverse, hidden, [2.0, 3.0, 0.5])
    end
end

end
