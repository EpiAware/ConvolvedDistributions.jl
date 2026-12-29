module ConvolvedDistributionsChainRulesCoreExt

using ConvolvedDistributions: _window_quantile, _search_range,
    _check_count_law, _check_size_law, _is_tail_done,
    _size_of_top, _size_of_share, _is_lost,
    _settled_range, _is_rest_done, _holds_plain,
    _has_window_rule, _panel_edges, _log_panel_edges,
    _check_atoms_visible, _adaptive_breaks, _cf_nodes, _cf_tables,
    _check_parameter_support, _check_law_methods, _check_component,
    _last_size, _extinction_root, _slope,
    _quantile_search, _mesh_points, _end_powers, _pair_points,
    _pair_mesh, _kinks, _expectation_points, _decay_points, _family_points,
    _part_points,
    _primal_ratio, _primal_tail,
    _fixed
using ChainRulesCore: ChainRulesCore

# The quadrature-window endpoint is a non-differentiable hyperparameter
# (just *where* to integrate), so the window-quantile call carries no
# gradient. Marking it `@non_differentiable` keeps reverse-mode AD — and
# Mooncake, which lifts ChainRules rules — off `quantile`'s
# `gamma_inc_inv` path for a `Gamma` integration component. The tape-strip
# `primal` inside `_window_quantile` carries the matching mark in
# EpiAwareADTools' ChainRulesCore extension, alongside the gamma-CDF
# rrule/frule.
ChainRulesCore.@non_differentiable _window_quantile(::Any, ::Any)

# Where the sum over a law's counts ends.
ChainRulesCore.@non_differentiable _is_tail_done(
    ::Any, ::Any, ::Any, ::Any, ::Any
)
ChainRulesCore.@non_differentiable _is_lost(::Any, ::Any, ::Any)
# Searches for a size, on primal values.
ChainRulesCore.@non_differentiable _size_of_top(::Any, ::Any)
ChainRulesCore.@non_differentiable _size_of_share(::Any, ::Any)

# The range of a mixed fold is a pair of `Int`s, found the same way.
ChainRulesCore.@non_differentiable _search_range(::Any, ::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _settled_range(::Any, ::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _holds_plain(::Any)
ChainRulesCore.@non_differentiable _has_window_rule(::Any)
ChainRulesCore.@non_differentiable _panel_edges(::Any, ::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _log_panel_edges(::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _is_rest_done(
    ::Any, ::Any, ::Any, ::Any, ::Any, ::Any
)

# `_check_atoms_visible` is a construction-time guard that throws or
# returns `nothing`; no value flows out of it.
ChainRulesCore.@non_differentiable _check_atoms_visible(::Any)

# `_check_parameter_support` is a construction-time guard that throws or
# returns `nothing`.
ChainRulesCore.@non_differentiable _check_parameter_support(::Any, ::Any)
ChainRulesCore.@non_differentiable _check_law_methods(::Any, ::Any)
ChainRulesCore.@non_differentiable _check_count_law(::Any, ::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _check_size_law(::Any, ::Any)
ChainRulesCore.@non_differentiable _check_component(::Any, ::Any)

# The numeric quantile is found on primal values and carries no gradient.
ChainRulesCore.@non_differentiable _quantile_search(::Any, ::Any)
# Searches of a chain size.
ChainRulesCore.@non_differentiable _last_size(::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _last_size(::Any, ::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _extinction_root(::Any)
ChainRulesCore.@non_differentiable _slope(::Any, ::Any)

# The adaptive-quadrature segment edges are a quadrature hyperparameter
# found on primal values, so they carry no gradient.
ChainRulesCore.@non_differentiable _adaptive_breaks(::Any, ::Any, ::Any, ::Any)

# The leaf characteristic function's nodes and frequency tables are constants
# of the primal bounds.
ChainRulesCore.@non_differentiable _cf_nodes(::Any, ::Any)
ChainRulesCore.@non_differentiable _cf_tables(::Any, ::Any)

# The quadrature mesh of a pair is laid out on primal values.
ChainRulesCore.@non_differentiable _mesh_points(::Any, ::Any)
ChainRulesCore.@non_differentiable _end_powers(::Any, ::Any)
ChainRulesCore.@non_differentiable _pair_points(::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _part_points(::Any, ::Any)
ChainRulesCore.@non_differentiable _pair_mesh(
    ::Any, ::Any, ::Any, ::Any, ::Any, ::Any, ::Any, ::Any, ::Any, ::Any,
    ::Any, ::Any
)
ChainRulesCore.@non_differentiable _kinks(::Any)
ChainRulesCore.@non_differentiable _expectation_points(::Any, ::Any)
ChainRulesCore.@non_differentiable _decay_points(::Any, ::Any)
ChainRulesCore.@non_differentiable _family_points(::Any, ::Any)
ChainRulesCore.@non_differentiable _primal_tail(::Any, ::Any, ::Any)
ChainRulesCore.@non_differentiable _primal_ratio(
    ::Any, ::Any, ::Any, ::Any, ::Any
)
ChainRulesCore.@non_differentiable _fixed(::Any)
ChainRulesCore.@non_differentiable _fixed(::Any, ::Any)

end
