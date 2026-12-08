# Draws the figure at the top of the README: four fast layers, 10 million
# rows each. Run from the package root: Rscript bench/hero.R
library(ggplot2)
library(ggfast)
source("vignettes/articles/_theme.R")
site_style()
p <- site_pal
n <- 1e7
set.seed(42)

t0 <- function(expr) { force(expr) }
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
cloud <- data.frame(x = rnorm(n), y = rnorm(n))
cloud$y <- cloud$y + 0.6 * sin(2 * cloud$x)
cloud$z <- cloud$x * cos(cloud$y) + rnorm(n, sd = 0.3)
m <- n / 4
stack <- data.frame(x = rep(seq_len(m), 4), g = rep(c("a", "b", "c", "d"), each = m),
                    y = abs(as.vector(apply(matrix(rnorm(n), m), 2, cumsum))) + 200)

small <- theme(legend.position = "none", axis.title = element_blank(),
               plot.title = element_text(size = 12, family = "mono", face = "plain"),
               plot.margin = margin(8, 10, 8, 10))
lab <- function(x) format(x, big.mark = ",", scientific = FALSE)
plots <- list(
  ggplot(walk, aes(x, y)) + geom_line_fast(linewidth = 0.3) +
    scale_x_continuous(labels = lab) + ggtitle("geom_line_fast()") + small,
  ggplot(cloud, aes(x, y, colour = z)) + geom_point_fast() +
    ggtitle("geom_point_fast(aes(colour = z))") + small,
  ggplot(cloud, aes(x, y)) + geom_hex_fast(bins = 45) +
    ggtitle("geom_hex_fast()") + small,
  ggplot(stack, aes(x, y, fill = g)) + geom_area_fast() +
    scale_x_continuous(labels = lab) + ggtitle("geom_area_fast()") + small)

out <- "man/figures/README-hero.png"
st <- system.time({
  ragg::agg_png(out, width = 2000, height = 1150, res = 170, background = p$bg)
  grid::grid.newpage()
  grid::pushViewport(grid::viewport(layout = grid::grid.layout(2, 2)))
  for (i in 1:4) {
    print(plots[[i]], vp = grid::viewport(layout.pos.row = (i - 1) %/% 2 + 1,
                                          layout.pos.col = (i - 1) %% 2 + 1))
  }
  dev.off()
})
cat(sprintf("drew four plots of %s rows in %.2f s -> %s (%.0f KB)\n",
            lab(n), st[["elapsed"]], out, file.size(out) / 1024))
