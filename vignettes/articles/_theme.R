# Plot styling shared by the articles, to match the site's colours.
# Sourced with source("_theme.R") from an article's setup chunk (knitr runs
# in vignettes/articles). Files starting with "_" are not rendered by pkgdown.
# The main vignette (vignettes/ggfast.Rmd) has its own copy of this, because
# vignettes/articles is not part of the built package.

site_pal <- list(bg = "#fbf6ec", panel = "#f4ecdc", grid = "#e8dcc4",
                 ink = "#2b1f12", muted = "#6b5a45", clay = "#bf5a36",
                 sage = "#7c8a4e", ochre = "#d4a03c", dusk = "#3f5d72")

site_theme <- function(base_size = 12) {
    p <- site_pal
    ggplot2::theme_minimal(base_size = base_size) +
        ggplot2::theme(
            plot.background = ggplot2::element_rect(fill = p$bg, colour = NA),
            panel.background = ggplot2::element_rect(fill = p$panel, colour = NA),
            panel.grid.major = ggplot2::element_line(colour = p$grid),
            panel.grid.minor = ggplot2::element_blank(),
            text = ggplot2::element_text(colour = p$ink),
            axis.text = ggplot2::element_text(colour = p$muted),
            strip.text = ggplot2::element_text(colour = p$ink, face = "bold",
                                               hjust = 0),
            legend.background = ggplot2::element_rect(fill = p$bg, colour = NA),
            legend.key = ggplot2::element_rect(fill = p$panel, colour = NA),
            plot.title = ggplot2::element_text(face = "bold"))
}

site_style <- function() {
    p <- site_pal
    ggplot2::theme_set(site_theme())
    ggplot2::update_geom_defaults("line", list(colour = p$clay))
    ggplot2::update_geom_defaults("point", list(colour = p$clay))
    options(
        ggplot2.discrete.colour = c(p$clay, p$sage, p$dusk, p$ochre),
        ggplot2.discrete.fill = c(p$clay, p$sage, p$dusk, p$ochre),
        ggplot2.continuous.fill = function(...)
            ggplot2::scale_fill_gradientn(
                colours = c("#eadbbd", p$ochre, p$clay, "#5a2a1c"), ...),
        ggplot2.continuous.colour = function(...)
            ggplot2::scale_colour_gradientn(
                colours = c("#eadbbd", p$ochre, p$clay, "#5a2a1c"), ...))
    invisible()
}
