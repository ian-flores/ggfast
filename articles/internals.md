# Internals

Notes for contributors: what each layer does, what it needs, when it
gives up, and how far its output is from ggplot2’s. Every use of ggplot2
internals is in `R/compat-ggplot2.R`, which numbers them C1 to C20; the
canary tests are in `tests/testthat/test-compat.R`.

## Where the layers hook in

Each fast layer subclasses the layer instance from
[`ggplot2::layer()`](https://ggplot2.tidyverse.org/reference/layer.html)
and overrides `setup_layer()`, which
[`ggplot_build()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html)
calls with the raw data before scales are trained (C1). The layer
evaluates positions, groups and facets, keeps what it needs aside and
returns a small data frame. The rest is ordinary ggplot2.

| layer | ggplot2 receives |
|----|----|
| line, step | first, last, lowest and highest row per bucket |
| ribbon, area | first, last and the extremes of both edges per bucket |
| stacked area | the same x positions for every group |
| path | a row each time the path has moved a quarter pixel |
| bins, bars, counts, densities | a few rows per group and panel; every row is counted in Rust |
| boxplot, violin, summary | a few rows per group and panel; each group is summarised in Rust |
| scatter, noisy line, dense path | a few rows for the scales and legends; the picture is an image |
| segments, rects, tiles, columns | every row; only the drawing changes |

## Reducing rows

### Lines and steps

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into equal buckets and keeps, per group and bucket,
the first, last, lowest and highest row (M4: Jugel et al., *M4: A
Visualization-Oriented Time Series Data Aggregation*, VLDB 2014). There
are `multiplier = 4` buckets per pixel of device width, or 2,000 pixels’
worth when no device is open. Data with at most 16 rows per pixel is
left alone. Groups are ggplot2’s (every discrete aesthetic plus `group`,
within each panel), and buckets are equal in the scale’s transformed
space.

``` r

set.seed(4)
x <- seq_len(2000)
y <- cumsum(rnorm(2000)) + 6 * sin(x / 150)
keep <- m4_indices(as.numeric(x), y, 25L)
length(keep)
#> [1] 93
```

![A noisy series of 2,000 points drawn as a light line, with the rows M4
keeps from 25 buckets marked as dots and joined by a dark line. The dark
line follows the light line's upper and lower envelope in every
bucket.](internals_files/figure-html/m4-1.png)

Every line keeps its exact range and every bucket its exact extremes.
The rendered pixels are not guaranteed, because anti-aliased edges get
some ink from dropped rows.

In a bucket a step covers one vertical span, including the values it
brings in and carries out. For every `direction` those are among the M4
rows, so
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
keeps the same rows and each bucket spans the same values and joins its
neighbours at the same height.

A line is noisy, and drawn as an image by default, when its rows travel
up and down more than its M4 rows do by over 0.05 device pixels per
pixel column.

### Ribbons and areas

[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps per bucket the first and last row and the rows with the lowest and
highest `ymin` and `ymax`, up to six rows, so the fill spans the same
range in every bucket and each edge keeps what a line keeps. A single
area is a ribbon from 0. Ribbons and areas are never drawn as images.

A stack is reduced only when every group in a panel has the same x
values, each once, all y finite and of one sign. The layer then computes
every running sum in
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)’s
order and keeps, for every group, the same x positions: first and last
per bucket, and wherever any running sum is lowest or highest.
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has nothing to interpolate. After a reduced stack, a vectorised
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
replaces ggplot2’s per-x loop; it is compared with ggplot2’s on a small
stack once per session (C9). Other stacks and
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
are drawn in full, with a message.

### Paths

[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
walks each group in data order with a square a quarter of a pixel
across, centred on the last kept row. Rows inside are dropped; the first
row outside is kept and becomes the centre. The last row before a break
and at the end is always kept. Every point of the reduced path is within
the square’s diagonal of the full one, 0.35 pixels by default.

When this would keep more than one row per 16 device pixels and more
than one row in 16, the path is drawn as an image instead.

### Line and path images

Noisy lines and steps, and dense paths, keep every row on the layer and
stroke them into an image when the panel is drawn, sorted and (for
steps) cornered as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and `stairstep()` would (C16). `raster = NA` does this for noisy lines
and dense paths, `TRUE` whenever possible, `FALSE` never; the default
comes from `getOption("ggfast.raster")`.

An image needs a solid line, round joins, no arrow, the identity
position and a colour, alpha and line width constant within each group.
Otherwise the reduced rows are drawn, with a message.

## Counting in Rust, finishing in ggplot2

In `setup_layer()` these layers transform the positions and split the
rows into cells (group, discrete aesthetics, panel), keeping the
positions aside. ggplot2 gets per cell the rows with the lowest and
highest positions (same scale training), every row with a missing or
infinite position (same removal warnings), and with weights the first
row whose weight differs (same dropped-weight warning). The stat is
ggplot2’s with its compute step replaced: Rust passes over the stored
positions and ggplot2’s code builds the columns (C11).

### Bins

[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
compute breaks with ggplot2 4.0’s arithmetic, including its fuzz, and
count in Rust (C10). Hexagons follow hexbin 1.28’s Fortran arithmetic,
single-precision constants included, without needing hexbin. A point on
a shared edge depends on whether the compiler fuses a multiply and an
add; the layer fuses on arm64 and not on x86, as compilers usually do.

At every build the stat compares its bins at both ends of the range with
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)’s
and hands a mismatched group to ggplot2, with a message.

### Bars and counts

[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
and
[`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
count rows (or sum weights) in Rust per cell and distinct position.
ggplot2 gets one row for each, which holds every distinct value, so
scales and
[`resolution()`](https://ggplot2.tidyverse.org/reference/resolution.html)
come out the same.
[`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
or
[`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
then runs on those rows with their weights replaced by the counts (C14).

### Densities

[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md)
runs [`stats::density()`](https://rdrr.io/r/stats/density.html)’s steps.
The bandwidth statistics for `"nrd0"` and `"nrd"`, weights and BinDist
run in Rust; FFT, interpolation and `bounds` reflection stay in R (C15).
[`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
and
[`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
compute [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html)’s
kernel sums in Rust, skipping grid points where
[`dnorm()`](https://rdrr.io/r/stats/Normal.html) is exactly zero and
without kde2d’s n x 100 matrices, and leave the contours to ggplot2.

### Boxplots, violins and summaries

ggplot2 gets per cell the first row and the extremes of each continuous
position (one row per distinct x for summaries) plus rows with missing
values, which keeps groups, orientation and widths. In the stat, Rust
does every group in one parallel pass: type-7 quantiles by selection,
outliers, whiskers and counts for boxplots; values for violins (density
as above); extremes, order statistics and compensated sums for summaries
(C17). Supported summaries are
[`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html),
[`mean_sdl()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`mean_cl_normal()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`median_hilow()`](https://ggplot2.tidyverse.org/reference/hmisc.html)
(the last three need Hmisc, as in ggplot2) and `fun =` `mean`, `median`,
`min`, `max`, `sum` or `length`.

## Drawing into one image

The drawing code is a Rust port of parts of Anti-Grain Geometry 2.4 by
Maxim Shemanarev, the library ragg draws with: stroke outlines with
joins and caps, and the coverage arithmetic (see `inst/COPYRIGHTS`).
Images composite in floating point, where ragg rounds to 8 bits after
each mark; that is where the differences in the table below come from.

### Points

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
gives ggplot2 only the rows holding the x and y extremes and what the
legends need. Each panel is one image with a cell per device pixel, in
one of four modes.

With only x and y, each cell holds a count. ggplot2 also gets one row
per distinct count, so the `fill` scale learns the range and draws the
`count` legend.

With a discrete `colour` (up to 64 levels), each cell holds a count per
level and its colour is the count-weighted mix, in linear light
(`blend = "srgb"` mixes stored values). The total count sets opacity
through an `alpha` scale, which is the second legend. This is the only
scale a layer adds, and only if you haven’t.

With a numeric `colour`, each cell shows the mean (or `colour_fun`) of
its points in the scale’s transformed space, so log10 gives the
geometric mean. Missing and `oob`-censored values are skipped; an empty
cell gets `na.value`. Each point lands in one pixel, so
`colour_fun = "last"` reproduces `geom_point(shape = ".")` at 72 dpi.

With `size`, `alpha`, `shape` or `stroke` set, or any of those or `fill`
mapped, the points are drawn. Shapes 16, 19, 20 and `"."` stamp exact
coverage tables of ragg’s circle and stroke for 32 x 32 subpixel centres
(one table per size up to 16 sizes, else per point). Other shapes, and
all points with `shape`, `stroke` or `fill` mapped, go primitive by
primitive through the AGG port. Points composite in data order, in
parallel horizontal bands.

### Measuring the panel

Counts with `bins = "panel"` need the panel’s pixel size at build time,
because the legend depends on the counts. The layer lays out a sampled
copy of the plot off-screen on a device of the same kind, about 50 ms
plus 35 per extra panel, and again (up to three times) if the legend
labels change the layout. If the drawn panel’s pixels differ from the
measured ones, the rows are binned again; the legend stays and cells
above its maximum get its top colour. `bins = "estimate"` uses 90
percent of the device divided by the facet layout. The drawn modes only
need the pixels at draw time.

On
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
counts use the same pixel grid with x and y swapped. On
[`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
[`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
and
[`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
each point goes through the coord’s
[`transform()`](https://rdrr.io/r/base/transform.html) first, with the
measured panel parameters, and is binned again if those change at draw
time.

### Segments, rugs, rects, tiles and columns

These keep ggplot2’s whole build and replace only the geom’s drawing.
Borderless rects snap to whole pixels as ragg’s `snap_rect` does.
Segment and rug strokes use the line outline code, one at a time, in
data order; a one-colour rug composites each distinct outline once per
occurrence.
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
also stacks with a vectorised
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
/
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
(C18). The grobs ggplot2 would make are compared with what the images
draw once per session (C19).

## Data sources in batches

A
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
reaches `setup_layer()` unchanged (C20). The layer reads the columns its
aesthetics and facets use, a million rows at a time. Aesthetics are
evaluated per batch only for column names, constants and elementwise
functions; `aes(x - mean(x))` reads everything first. Groups and panels
are numbered across batches through a dictionary of keys seen so far.

- Counts per pixel: one pass for ranges and extremes, then grids binned
  per batch and added. Measuring the panel and binning again at draw
  time each read the source again.
- Bins: one pass for the per-cell rows (those of the union are those of
  the whole data), one more for the counts.
- Bars and counts: one pass; per-batch sums add.
- Lines and steps with `raster = FALSE`: with bucket edges fixed by a
  first pass, the M4 rows of the data are the M4 rows of the union of
  each batch’s M4 rows.

Everything else reads the needed columns into memory, with a message.

## Measured differences

Against the ggplot2 layer on ragg, largest difference per colour channel
out of 255 unless noted.

| case | difference |
|----|----|
| smooth line, M4 rows | 2 levels, in 0.16% of pixels |
| noisy line, M4 rows | up to 255 levels, in 0.5 to 1.7% of pixels |
| noisy line, M4 rows: pixel columns with top and bottom ink within 1 px | 61% at `multiplier = 4`, 94% at 64 |
| line or step image | 1 level, in at most 0.003% of pixels |
| path image, one opaque colour | identical, except half-covered black pixels: 1 level |
| line images with overlapping translucent or coloured groups | 3 levels |
| drawn points, circles, at 72, 150 and 300 dpi | 14 levels inside the panel; isolated points’ ink within 0.11% |
| drawn points, other shapes | 2 levels inside the panel |
| opaque rects, tiles, stacked columns | identical |
| segments, one colour / three colours at `alpha = 0.5` | 2 / 8 levels |
| dense rug | 21 levels, in 0.09% of pixels |
| bins, bars, counts | identical layer data; non-integer weight sums in the last digits |
| densities, violins | within 1e-9 of each column’s largest value (about 1e-14 measured) |
| boxplots, medians, quantiles, minima, maxima, counts | identical |
| means, sums, variances | about 1e-12 relative |

## Checks and fallbacks

The internals are checked once per session. If a check fails,
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
becomes `geom_line(stat = "m4")`,
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
becomes
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md),
and the rest become their ggplot2 layer, with one warning. The binned,
count, density and summary layers also compare
[`layer_data()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html)
with ggplot2’s on small plots once per session and become the ggplot2
layer if they differ.

Cases each layer leaves to ggplot2’s code, with a message unless noted:

- Non-linear coords: the line family draws the full data; segments,
  rugs, rects, tiles and columns use the stock geom;
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  counts only with `bins = "panel"`.
- Stacks whose groups don’t share x values, have missing values or both
  signs, and
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
  areas.
- Scatter plots with text shapes, a non-numeric mapped `stroke`,
  aesthetics that are neither numeric nor discrete (dates), or more than
  64 levels of a colour with size or alpha set, or of a mapped shape or
  fill.
- Binned layers with scale limits, function-valued `bins`, `binwidth` or
  `breaks`, or a continuous `fill` are not reduced before the stat but
  still counted in Rust. Groups with infinite (or for 2D bins and
  hexagons missing) weights go to ggplot2.
- Boxplots and violins with weights, boxplots with `quantile.type` other
  than 7, and either with position scale limits, a scale `na.value` or a
  binned position scale.
- Summaries with your own function, a formula or other `fun.args` (no
  message), or without Hmisc for the summaries that need it; a weight, a
  continuous aesthetic other than x and y, or position scale limits
  (with a message).
- Segments, rugs, rects, tiles and columns with arrows, dashed lines,
  rect borders, pattern fills, `outside = TRUE` rugs or `clip = "off"`.

[`stat_summary_bin()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
and
[`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
have no fast layer.

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
registers a method for
[`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html),
which `+` calls (C8). It wraps only plain layers (usual stat and
position; for lines, continuous positions on a linear coord). A wrapped
layer under its row threshold, or one that can’t be reduced, goes to
ggplot2 silently.

## Threads

The Rust code runs on a thread pool.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
sets its size; the default is `getOption("ggfast.threads")`, else
`OMP_THREAD_LIMIT`, else 2 under CRAN-style checks, else all cores.
