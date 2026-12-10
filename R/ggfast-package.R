#' @keywords internal
#' @author Ian Flores (maintainer; contact address in the DESCRIPTION file).
#'   Copyright of ported and vendored code is in the COPYRIGHTS file.
"_PACKAGE"

#' @importFrom data.table :=
NULL

utils::globalVariables(c("b", "i", ".N", "x", "y", "bx", "by"))
.datatable.aware <- TRUE
utils::globalVariables(c("count", ".ggfast_x", ".ggfast_y", ".ggfast_count",
                         ".ggfast_panel", ".ggfast_token", ".ggfast_colour",
                         ".ggfast_level", ".ggfast_total"))
# columns of the probe data in bins_probe() and compat_draw_probe()
utils::globalVariables(c("f", "g", "w", "z"))
# columns added by geom_path_fast()'s raster mode and its probe
utils::globalVariables(c(".probe_id", ".ggfast_gid"))
# columns of the probe data in summ_probe()
utils::globalVariables(c("k", "v"))
