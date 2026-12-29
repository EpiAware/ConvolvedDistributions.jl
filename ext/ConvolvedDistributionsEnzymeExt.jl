module ConvolvedDistributionsEnzymeExt

using ConvolvedDistributions: ConvolvedDistributions, _window_quantile,
    _search_range,
    _check_count_law, _check_size_law, _is_tail_done,
    _size_of_top, _size_of_share, _is_lost,
    _settled_range, _is_rest_done, _has_masses, _hides_masses, _holds_plain,
    _has_window_rule, _panel_edges, _log_panel_edges,
    _check_atoms_visible, _resolve_closed_form, _check_components,
    _components_support, _adaptive_breaks, _panel_breaks, _mesh_points,
    _end_powers, _pair_points, _pair_mesh, _kinks, _fixed,
    _expectation_points, _decay_points, _family_points, _part_points,
    _PairPoints, _SplitPoints,
    _primal_ratio, _primal_tail,
    _check_route, _check_strict, _cf_nodes, _cf_tables,
    _check_parameter_support, _check_law_methods, _check_component,
    _quantile_search, _last_size, _extinction_root, _slope,
    ConvolvedDistributions, PrecompileTools, _first_gradient
using Enzyme: Enzyme
using Enzyme.EnzymeRules: EnzymeRules
using ForwardDiff: Dual

ConvolvedDistributions._hidden_orders(::Dual) = Int(Enzyme.within_autodiff())
ConvolvedDistributions._may_be_nested(::AbstractFloat) =
    Enzyme.within_autodiff()

# `_window_quantile(comp, p)` returns a quadrature-window endpoint — the
# *location* at which to clamp an infinite integration limit. It is a
# non-differentiable hyperparameter of the quadrature (like the node count), so
# it is marked `EnzymeRules.inactive`: Enzyme runs the primal unchanged and
# treats the returned endpoint as a constant, contributing no tangent / no
# cotangent in either mode. Crucially this stops Enzyme tracing into the
# function at all, so it never reaches `quantile(::Gamma)` →
# `SpecialFunctions.gamma_inc_inv_qsmall`, which it cannot differentiate
# (`IllegalTypeAnalysisException`). `inactive` covers every activity /
# batch-width / mode permutation uniformly. Other backends get the same
# treatment via the ChainRules `@non_differentiable` mark on `_window_quantile`
# (this package) and on EpiAwareADTools' `primal`, plus the Mooncake
# `@zero_derivative` rule in the Mooncake extension. The gamma-CDF Enzyme rules
# ship in EpiAwareADTools' Enzyme extension.
EnzymeRules.inactive(::typeof(_window_quantile), args...) = nothing

# Where the sum over a law's counts ends.
EnzymeRules.inactive(::typeof(_is_tail_done), args...) = nothing
# Searches for a size, on primal values.
EnzymeRules.inactive(::typeof(_size_of_top), args...) = nothing
EnzymeRules.inactive(::typeof(_is_lost), args...) = nothing
EnzymeRules.inactive(::typeof(_size_of_share), args...) = nothing

# The range of a mixed fold is a pair of `Int`s, found the same way.
EnzymeRules.inactive(::typeof(_search_range), args...) = nothing
EnzymeRules.inactive(::typeof(_settled_range), args...) = nothing
EnzymeRules.inactive(::typeof(_is_rest_done), args...) = nothing
# A question about types.
EnzymeRules.inactive(::typeof(_holds_plain), args...) = nothing
# Where the panels over a window end, found on primal values.
EnzymeRules.inactive(::typeof(_has_window_rule), args...) = nothing
EnzymeRules.inactive(::typeof(_panel_edges), args...) = nothing
EnzymeRules.inactive(::typeof(_log_panel_edges), args...) = nothing

# `_check_atoms_visible` is a construction-time guard that throws or
# returns `nothing`; no value flows out of it.
EnzymeRules.inactive(::typeof(_check_atoms_visible), args...) = nothing

# These look at the kinds of the laws inside, and give `true` or `false`.
EnzymeRules.inactive(::typeof(_has_masses), args...) = nothing
EnzymeRules.inactive(::typeof(_hides_masses), args...) = nothing

# `_check_parameter_support` is a construction-time guard that throws or
# returns `nothing`.
EnzymeRules.inactive(::typeof(_check_parameter_support), args...) = nothing
EnzymeRules.inactive(::typeof(_check_law_methods), args...) = nothing
EnzymeRules.inactive(::typeof(_check_count_law), args...) = nothing
EnzymeRules.inactive(::typeof(_check_size_law), args...) = nothing
EnzymeRules.inactive(::typeof(_check_component), args...) = nothing

# The numeric quantile is found on primal values and carries no gradient.
EnzymeRules.inactive(::typeof(_quantile_search), args...) = nothing
# Searches of a chain size.
EnzymeRules.inactive(::typeof(_last_size), args...) = nothing
EnzymeRules.inactive(::typeof(_extinction_root), args...) = nothing
EnzymeRules.inactive(::typeof(_slope), args...) = nothing

# Bookkeeping around `Convolved(...)`, built on every call inside a model, and
# the `evaluation_path` query. None of these returns a differentiable value:
# `_resolve_closed_form` gives `Bool` flags fixed by the component types (a
# cache lookup under a lock), `_check_components` throws or returns
# `nothing`, and `_components_support` reads only the component TYPES and
# returns a `ValueSupport` type used for dispatch. Marking them inactive stops
# Enzyme tracing the lock and `Dict` machinery on every gradient evaluation.
EnzymeRules.inactive(::typeof(_resolve_closed_form), args...) = nothing
EnzymeRules.inactive(::typeof(_check_components), args...) = nothing
EnzymeRules.inactive(::typeof(_components_support), args...) = nothing

# `_adaptive_breaks` finds the adaptive-quadrature segment edges on primal
# values (`ext/ConvolvedDistributionsIntegralsExt.jl`). The edges are a
# quadrature hyperparameter, so Enzyme must not trace the adaptive QuadGK
# control flow.
EnzymeRules.inactive(::typeof(_adaptive_breaks), args...) = nothing

# The leaf characteristic function's nodes and frequency tables are constants
# of the primal bounds.
EnzymeRules.inactive(::typeof(_cf_nodes), args...) = nothing
EnzymeRules.inactive(::typeof(_cf_tables), args...) = nothing

# `_panel_breaks` returns the quadrature's panel break locations: primal
# `Float64` quantiles of the integration component, fixed hyperparameters of the
# rule (like `_window_quantile`), with no tangent or cotangent.
EnzymeRules.inactive(::typeof(_panel_breaks), args...) = nothing

# The quadrature mesh of a pair is laid out on primal values: fixed
# hyperparameters of the rule, with no tangent or cotangent. The types that hold
# it are marked as well, or a vector of them would need runtime activity.
EnzymeRules.inactive(::typeof(_mesh_points), args...) = nothing
EnzymeRules.inactive(::typeof(_end_powers), args...) = nothing
EnzymeRules.inactive(::typeof(_pair_points), args...) = nothing
EnzymeRules.inactive(::typeof(_part_points), args...) = nothing
EnzymeRules.inactive_type(::Type{<:Union{_PairPoints, _SplitPoints}}) = true
EnzymeRules.inactive(::typeof(_pair_mesh), args...) = nothing
EnzymeRules.inactive(::typeof(_kinks), args...) = nothing
EnzymeRules.inactive(::typeof(_expectation_points), args...) = nothing
EnzymeRules.inactive(::typeof(_decay_points), args...) = nothing
EnzymeRules.inactive(::typeof(_family_points), args...) = nothing
EnzymeRules.inactive(::typeof(_primal_ratio), args...) = nothing
EnzymeRules.inactive(::typeof(_primal_tail), args...) = nothing
EnzymeRules.inactive(::typeof(_fixed), args...) = nothing

# `_check_route` and `_check_strict` are the construction-time checks behind
# the `convolved`, `difference`, `product`, `ratio` and `compound` verbs. They
# only throw or return `nothing`; the verb returns the law itself. Marked
# inactive so Enzyme does not compile the route resolution behind them.
EnzymeRules.inactive(::typeof(_check_route), args...) = nothing
EnzymeRules.inactive(::typeof(_check_strict), args...) = nothing

include("enzyme_forward_rule.jl")

# Enzyme crashes when a session calls a gradient that was saved here, so this is
# of a function no session can name. The rest of what it compiles is safe.
if PrecompileTools.workload_enabled(ConvolvedDistributions)
    PrecompileTools.@compile_workload let hidden = t -> _first_gradient(t)
        Enzyme.gradient(Enzyme.Reverse, hidden, [2.0, 3.0, 0.5])
    end
end

end
