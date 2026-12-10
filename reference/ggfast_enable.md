# Use the fast layers for every large plot

`ggfast_enable()` switches plain ggplot2 layers on large data to their
fast versions for the rest of the session, so your code and the code of
packages you use get faster without edits. It covers lines, steps,
areas, ribbons and paths, points, histograms and other binned and count
layers, densities, boxplots, violins and summaries, and segments, rugs,
rects, tiles and columns. `ggfast_disable()` turns it off.

## Usage

``` r
ggfast_enable(
  lines = TRUE,
  points = TRUE,
  line_rows = 1e+05,
  point_rows = 1e+05,
  quiet = FALSE,
  steps = lines,
  areas = lines,
  paths = lines,
  bins = TRUE,
  bin_rows = 1e+05,
  density = TRUE,
  density_rows = 1e+05,
  summaries = TRUE,
  summary_rows = 1e+05,
  raster = getOption("ggfast.raster", raster_default()),
  marks = TRUE,
  mark_rows = 1e+05
)

ggfast_disable()

ggfast_enabled(
  layer = c("any", "lines", "points", "steps", "areas", "paths", "bins", "density",
    "summaries", "marks")
)
```

## Arguments

- lines, points:

  Switch
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  and
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
  layers.

- line_rows:

  Use the fast path only for line, step, area, ribbon and path layers
  with more rows than this.

- point_rows:

  Use the fast path only for point layers with more rows than this.

- quiet:

  If `FALSE` (the default), say what was switched.

- steps, areas, paths:

  Switch
  [`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
  [`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
  together with
  [`geom_ribbon()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
  and
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  layers. They follow `lines` unless given, so
  `ggfast_enable(lines = FALSE)` leaves the whole line family alone.

- bins:

  Switch
  [`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_freqpoly()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
  [`geom_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html),
  [`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
  [`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and
  [`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
  layers, and
  [`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
  layers drawn as lines, steps, areas or points.

- bin_rows:

  Use the fast path only for binned and count layers with more rows than
  this.

- density:

  Switch
  [`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html),
  [`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  and
  [`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
  layers, and other layers with their stats.

- density_rows:

  Use the fast path only for density layers with more rows than this.

- summaries:

  Switch
  [`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
  and
  [`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
  layers, and
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  layers with a summary computed in Rust.

- summary_rows:

  Use the fast path only for boxplot, violin and summary layers with
  more rows than this.

- raster:

  How switched lines, steps and paths are drawn, as in
  [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md).
  Defaults to the option `ggfast.raster`.

- marks:

  Switch
  [`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html),
  [`geom_spoke()`](https://ggplot2.tidyverse.org/reference/geom_spoke.html),
  [`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html),
  [`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
  [`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html),
  [`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
  and `geom_bar(stat = "identity")` layers.

- mark_rows:

  Use the fast path only for small-mark layers with more rows than this.

- layer:

  Which switch to report: `"any"`, `"lines"`, `"points"`, `"steps"`,
  `"areas"`, `"paths"`, `"bins"`, `"density"`, `"summaries"` or
  `"marks"`.

## Value

`ggfast_enable()` and `ggfast_disable()` return, invisibly, the names of
the layer functions switched on or off. `ggfast_enabled()` returns
`TRUE` or `FALSE`.

## Details

A layer is switched when it is added with `+` while the switch is on,
and only if it is plain: the ggplot2 geom with its usual stat and
position, and for lines continuous positions on a linear coord.
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
with your own function is left alone, and so is
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html)
when hexbin is not installed.

A switched layer uses the fast path only if it has more rows than its
threshold when the plot is built. Otherwise ggplot2 draws it as usual,
without a message. To check, compare `nrow(layer_data(p))` with the rows
of your data.

Each switched layer draws what its fast layer draws, so a plain
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
becomes a count image. Turn a family off with its argument, for example
`points = FALSE`.

Layers added before `ggfast_enable()` are not switched. No ggplot2
function is replaced. To have the switch on in every session, add
`ggfast::ggfast_enable(quiet = TRUE)` to your `.Rprofile`.

## Examples

``` r
library(ggplot2)
set.seed(1)
n <- 5e4
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))

# Lower thresholds than the defaults, to keep the example small
ggfast_enable(line_rows = 1e4, point_rows = 1e4, bin_rows = 1e4)
#> ggfast is on for: geom_line(), geom_step(), geom_area(), geom_ribbon(), geom_path() above 10,000 rows, geom_point() above 10,000 rows, geom_histogram(), geom_freqpoly(), geom_bin_2d(), geom_hex(), geom_bar(), geom_count() above 10,000 rows, geom_density(), geom_density_2d(), geom_density_2d_filled() above 100,000 rows, geom_boxplot(), geom_violin(), stat_summary() above 100,000 rows, geom_segment(), geom_spoke(), geom_rug(), geom_rect(), geom_tile(), geom_col() above 100,000 rows. Turn it off with ggfast_disable().
ggfast_enabled()
#> [1] TRUE

# Drawn by geom_line_fast()
ggplot(walk, aes(x, y)) +
  geom_line()


# Drawn by geom_point_fast(): counts per pixel
ggplot(walk, aes(x, y)) +
  geom_point()


# Drawn by geom_area_fast()
ggplot(walk, aes(x, abs(y))) +
  geom_area()


# Binned by geom_histogram_fast(): the same bars
ggplot(walk, aes(y)) +
  geom_histogram(bins = 40)


# Alpha set: drawn by geom_point_fast(), the points themselves
ggplot(walk, aes(x, y)) +
  geom_point(alpha = 0.1)


# Not plain (text shapes are not drawn by the fast layer): drawn by
# geom_point()
ggplot(walk[1:2000, ], aes(x, y)) +
  geom_point(shape = "a")


ggfast_disable()
```
