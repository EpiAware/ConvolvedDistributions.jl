module ConvolvedDistributionsMooncakeExt

using ConvolvedDistributions: _window_quantile, _search_range,
    _check_count_law, _check_size_law, _is_tail_done,
    _size_of_top, _size_of_share, _is_lost,
    _settled_range, _is_rest_done, _holds_plain,
    _has_window_rule, _panel_edges, _log_panel_edges,
    AbstractSolverMethod, _resolve_closed_form,
    _check_atoms_visible, AbstractConvolvedDistribution, _adaptive_breaks,
    _cf_nodes, _cf_tables, _check_parameter_support, _check_law_methods,
    _check_component, _last_size, _extinction_root, _slope,
    _quantile_search, _mesh_points, _end_powers,
    _pair_points, _part_points, _pair_mesh,
    _kinks, _fixed, _expectation_points, _decay_points, _family_points,
    _primal_ratio, _primal_tail, ConvolvedDistributions,
    PrecompileTools, _first_gradient
using Mooncake: Mooncake

# `_window_quantile(comp, p)` returns a quadrature-window endpoint: an
# extreme quantile of an integration component used only to clamp an
# infinite bound to a finite one. It is computed on AD-stripped (primal)
# parameters, so the window is a non-differentiated hyperparameter (just
# where to integrate), not a quantity carrying gradient. The
# `ChainRulesCore.@non_differentiable` mark in
# `ConvolvedDistributionsChainRulesCoreExt` covers reverse-mode AD
# generally, but Mooncake does not lift that mark automatically: without
# an explicit rule Mooncake traces `quantile` (e.g. `gamma_inc_inv` for a
# `Gamma` component) and returns a `NaN` shape derivative. Both modes need
# shielding, so `@zero_derivative` (no mode argument: covers both
# ForwardMode and ReverseMode) registers the primitive and generates a
# zero `frule!!` and a zero `rrule!!`, each returning the correct zero
# tangent/rdata for its argument types (a hand-written `NoRData` would be
# wrong for the distribution argument, whose rdata is a `NamedTuple` of
# its parameters). `@zero_adjoint` would cover reverse only, leaving a
# forward `Difference` whose subtrahend is the differentiated,
# unbounded-above integration component (its upper window bound is always
# a quantile of that component) returning a `NaN` on Mooncake forward.
# This also hardens the `Convolved` numeric path; the `Any` first
# slot lets duck-typed components (not
# subtyping `UnivariateDistribution`) are shielded too. The gamma-CDF
# `@from_chainrules` lift ships in EpiAwareADTools' Mooncake extension.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_window_quantile), Any, Real,
}

# Where the sum over a law's counts ends.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_is_tail_done), Any, Any, Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_is_lost), Any, Any, Any,
}
# Searches for a size, on primal values.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_size_of_top), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_size_of_share), Any, Any,
}

# The range of a mixed fold is a pair of `Int`s, found the same way.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_search_range), Any, Any, Any, Real,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_settled_range), Any, Any, Any, Real,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_is_rest_done), Any, Any, Any, Any, Any, Any,
}
# A question about types.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{typeof(_holds_plain), Any}
# Where the panels over a window end, found on primal values.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_has_window_rule), Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_panel_edges), Any, Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_log_panel_edges), Any, Any, Any,
}

# `_resolve_closed_form(components, method)` answers which quantities
# resolve to a closed form for `components`, when `evaluation_path` or
# `has_closed_form` asks. It probes method availability with `which()` (a
# pure dispatch-metadata lookup), and the resulting flags are constant w.r.t.
# the component parameters — but a query made inside a differentiated
# function would otherwise be traced through `which()`'s
# `invoke_default_compiler` foreigncall, which Mooncake cannot rrule.
# Mark it zero-derivative so the query stays off the tape.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_resolve_closed_form), Tuple, AbstractSolverMethod,
}

# `_check_atoms_visible(d)` is a construction-time guard that either
# throws or returns `nothing`; the residual scan behind it folds
# component pairs into tuples of varying type, which the reverse pass
# would otherwise have to reconcile across a type-unstable loop. No
# value flows out of it, so it carries no derivative.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_atoms_visible), AbstractConvolvedDistribution,
}

# `_check_parameter_support(family, law)` is a construction-time guard that
# throws or returns `nothing`; its try block would otherwise be traced.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_parameter_support), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_law_methods), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_count_law), Any, Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_size_law), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_check_component), Any, Any,
}

# The numeric quantile is found on primal values and carries no gradient, and
# its root-finding loop would otherwise be recorded call by call.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_quantile_search), Any, Any,
}
# Searches of a chain size.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_last_size), Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_last_size), Any, Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_extinction_root), Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_slope), Any, Any,
}

# `_adaptive_breaks` runs the adaptive QuadGK search on primal values only:
# the segment edges are a quadrature hyperparameter, so both modes treat it as
# a constant.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_adaptive_breaks), Any, Any, Any, Any,
}

# `_cf_nodes` and `_cf_tables` build the leaf characteristic function's
# quadrature nodes and frequency tables from primal bounds. They are constants
# of the differentiated parameters, and their loops (one step per node and
# frequency) are kept off the tape, which would otherwise hold hundreds of
# megabytes for one call.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_cf_nodes), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_cf_tables), Any, Any,
}

# The quadrature mesh of a pair is laid out on primal values.
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_mesh_points), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_end_powers), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_pair_points), Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_part_points), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_pair_mesh), Any, Any, Any, Any, Any, Any, Any, Any, Any, Any, Any,
    Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_kinks), Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_expectation_points), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_decay_points), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_family_points), Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_primal_ratio), Any, Any, Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{
    typeof(_primal_tail), Any, Any, Any,
}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{typeof(_fixed), Any}
Mooncake.@zero_derivative Mooncake.DefaultCtx Tuple{typeof(_fixed), Any, Any}

include("mooncake_forward_rule.jl")

if PrecompileTools.workload_enabled(ConvolvedDistributions)
    PrecompileTools.@compile_workload let x = [2.0, 3.0, 0.5]
        cache = Mooncake.prepare_gradient_cache(_first_gradient, x)
        Mooncake.value_and_gradient!!(cache, _first_gradient, x)
    end
end

end
