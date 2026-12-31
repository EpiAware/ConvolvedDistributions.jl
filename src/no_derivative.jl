# The functions whose answer has no derivative, or none that counts. Each
# extension for a backend marks every one, so that the backend runs it and does
# not trace it. A new one is added here.
#
# Untraced, `_window_quantile` stays off `gamma_inc_inv`, which gives `NaN` or
# an error under some backends, and the loops of the searches and tables are not
# recorded, which can take hundreds of megabytes for one call.

const _NO_DERIVATIVE = (
    # Checks when a law is built, which throw or give `nothing`.
    _check_atoms_visible, _check_parameter_support, _check_law_methods,
    _check_count_law, _check_size_law, _check_component, _check_moment,
    # Questions about the types of the laws.
    _holds_plain, _is_short_window, _resolve_closed_form,
    # Where an integral is cut and its panels end, on primal values. The ends
    # that move with a parameter are not found by these.
    _window_quantile, _mesh_points, _end_powers, _pair_points, _part_points,
    _pair_mesh, _kinks, _expectation_points, _decay_points, _family_points,
    _primal_ratio, _primal_tail, _panel_edges, _log_panel_edges,
    _adaptive_breaks, _fixed,
    # The nodes and frequencies of a Fourier sum.
    _cf_nodes, _cf_tables,
    # Which counts a sum runs over.
    _is_tail_done, _search_range, _settled_range, _is_rest_done,
    # Where a moment stops at an infinite end.
    _settled_end,
    # Searches on primal values. The derivative of what they find, if it has
    # one, is added after.
    _is_lost, _is_lower_half, _quantile_search, _size_of_top, _size_of_share,
    _last_size, _extinction_root, _slope,
)
