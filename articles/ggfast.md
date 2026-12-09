# Getting started with ggfast

This guide starts from a plot that is slow in ggplot2 and makes it fast.
It then walks through the layers family by family, one example each, and
ends with the switch that makes existing code fast, the choice for noisy
lines, data that stays in a database, and how to tell when a layer could
not do its work. The examples use a million rows so that the guide
builds quickly; the
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
go up to 100 million.

``` r

library(ggplot2)
library(ggfast)
```

## From slow to fast

A random walk with a million steps:

``` r

set.seed(1)
n <- 1e6
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
```

`ggplot(walk, aes(x, y)) + geom_line()` draws it in a little over a
second; at 10 million rows it takes about 12. Most of that time goes
into work for each row: training the scales, mapping positions and
drawing segments, although the plot is only about a thousand pixels
wide. Add `_fast` to the layer:

``` r

ggplot(walk, aes(x, y)) +
  geom_line_fast()
```

![A random walk of a million steps drawn with
geom_line_fast().](ggfast_files/figure-html/line-1.png)

On ragg the picture is the one
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
draws. ggplot2 did not process the million rows: the layer kept them
aside, gave ggplot2 a few rows to train the scales, and drew the line in
Rust when the panel was drawn.

## Three kinds of layer

Every fast layer takes the arguments of the ggplot2 layer of the same
name without `_fast`. What it gives back is one of three kinds:

- **The same layer data.** Binned, count, density and summary layers
  hand ggplot2 a few stand-in rows, count or summarise every row in
  Rust, and let ggplot2’s own stat build the result.
  [`layer_data()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html)
  is the same as for the ggplot2 layer (densities and means to
  rounding).
- **The same pixels, drawn as an image.** Noisy lines, dense paths,
  points with a size or alpha, and small marks such as segments and
  rects are drawn as one image per panel, every row the way ragg draws
  it.
- **A different picture, stated.** Smooth lines, ribbons and areas are
  drawn from the rows that keep each pixel column’s extremes. A scatter
  plot with nothing set shows counts per pixel.

## Lines, steps, ribbons and areas

The walk above is noisy: within one pixel column it goes up and down
hundreds of times. A smooth line is drawn from far fewer rows. The layer
splits the x axis into buckets, four per pixel, and keeps four rows of
the line in each: the first, the last, the lowest and the highest (M4).
That keeps every peak and the line’s full range:

``` r

smooth <- data.frame(x = seq_len(n), y = sin(seq_len(n) / 4e4))
p <- ggplot(smooth, aes(x, y)) + geom_line_fast()
nrow(layer_data(p))
#> [1] 16136
```

Lines are grouped as ggplot2 groups them, so a discrete `colour` gives
one line per level, each reduced or drawn on its own:

``` r

walks <- data.frame(
  x = rep(seq_len(n), 3),
  y = c(cumsum(rnorm(n)), cumsum(rnorm(n)), cumsum(rnorm(n))),
  series = rep(c("a", "b", "c"), each = n)
)
ggplot(walks, aes(x, y, colour = series)) +
  geom_line_fast()
```

![Three random walks of a million steps each, one colour per
series.](ggfast_files/figure-html/lines-1.png)

[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
works as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
does; the M4 rows are exactly the rows a step needs to cover the same
values in every bucket.
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps the extremes of both edges, so the band spans the same range in
every bucket:

``` r

walk$lo <- walk$y - 20 - abs(cumsum(rnorm(n, sd = 0.3)))
walk$hi <- walk$y + 20
ggplot(walk, aes(x, ymin = lo, ymax = hi)) +
  geom_ribbon_fast(alpha = 0.5) +
  geom_line_fast(aes(y = y))
```

![A translucent band around the random walk, with the walk drawn as a
line inside it.](ggfast_files/figure-html/ribbon-1.png)

[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
reduces one area as a ribbon from 0, and a stacked area when every group
has the same x values, as in a table of several series over one time
axis. When the groups have different x values, ggplot2 interpolates them
before stacking, so reducing each group first would change the stack;
the layer then draws the full data, as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
does, and says so in a message.

## Paths

[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
connects rows in data order, so x buckets do not apply. It keeps a row
each time the path has moved a quarter of a pixel from the last row it
kept, which keeps the drawn path within 0.35 pixels of the full one. A
finely sampled path shrinks a lot:

``` r

s <- seq(0, 6 * pi, length.out = n)
spiral <- data.frame(x = sin(s) * (1 + s / 20),
                     y = cos(1.5 * s) * (1 + s / 30))
p <- ggplot(spiral, aes(x, y)) +
  geom_path_fast()
p
```

![A smooth spiral of a million rows drawn with
geom_path_fast().](ggfast_files/figure-html/path-1.png)

``` r

nrow(layer_data(p))
#> [1] 45569
```

A path whose rows are a pixel or more apart, like a random walk in two
dimensions, would keep nearly every row. The layer draws such a path as
one image per panel instead, stroked the way ragg strokes a line.

## Scatter plots

A million points in three overlapping clusters:

``` r

k <- sample(3, n, replace = TRUE)
pts <- data.frame(
  x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
  y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
  cluster = factor(c("a", "b", "c")[k])
)
```

With
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
the points pile on top of each other: you see where the data is, but not
where most of it is.
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
draws one image per panel with one cell per device pixel. What a cell
shows depends on what you map and set.

### Counts per pixel

With only x and y, each pixel is coloured by the number of points in it.
The counts are an ordinary `fill` scale, with a `count` legend; a log
scale helps when a few pixels hold most of the points:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast() +
  scale_fill_gradientn(
    colours = c("#eadbbd", "#d4a03c", "#bf5a36", "#5a2a1c"),
    transform = "log10"
  )
```

![The million points with geom_point_fast(). Each pixel is coloured by
how many points fall in it on a log scale, so the three clusters, their
dense centres and their sparse outskirts are
visible.](ggfast_files/figure-html/fast-1.png)

Map `colour` to a discrete variable and each pixel takes the mix of its
groups’ colours, weighted by how many points of each it holds. The
colour legend works as usual, and a second legend, `count`, shows how
the pixel’s opacity follows its number of points:

``` r

ggplot(pts, aes(x, y, colour = cluster)) +
  geom_point_fast()
```

![The three clusters in three colours, mixed where they overlap, with a
colour legend and a count
legend.](ggfast_files/figure-html/colour-1.png)

### A numeric colour

Map `colour` to a numeric variable and each pixel shows the mean of that
variable over its points, through your colour scale, with the colourbar
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
would draw. That is not
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
picture: there the point drawn last covers the others in its pixel, so
the colour depends on the order of the rows. `colour_fun` chooses
another summary: `"min"`, `"max"`, or `"last"`, which is the
overplotting picture.

``` r

pts$xy <- (pts$x - 1) * pts$y
ggplot(pts, aes(x, y, colour = xy)) +
  geom_point_fast()
```

![The million points coloured by the product of x and y. Each pixel
shows the mean of that product over its points, with a
colourbar.](ggfast_files/figure-html/colour-continuous-1.png)

### The points themselves

Set or map `size`, `alpha`, `shape`, `stroke` or `fill`, and the layer
draws the points themselves, as ragg would draw them, in one pass in
Rust, with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s
legends. Points are composited in the order of the rows, so groups
overlap as they do with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(size = 0.5, alpha = 0.05)
```

![The million points drawn as small translucent dots. Dense centres
become dark, single points stay faint, as with geom_point(alpha =
0.05).](ggfast_files/figure-html/size-alpha-1.png)

Every shape from 0 to 25 works, and so do mapped shapes, fills and
strokes; mapped fills and strokes are the slowest of the point modes.

### Facets and the pixel grid

Every mode works per panel, with fixed or free scales, and on flipped
and non-linear coords such as
[`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html).
To give each panel one cell per pixel, the layer measures the panel at
the size it will be drawn, legends and strips included. You can set the
grid yourself with `bins = c(w, h)`; a coarse grid shows the cells:

``` r

ggplot(pts, aes(x, y)) +
  geom_point_fast(bins = c(40, 30)) +
  facet_wrap(~cluster)
```

![The count image split into three panels, one per cluster, on a coarse
grid of 40 by 30 cells.](ggfast_files/figure-html/bins-1.png)

## Bins and counts

[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md),
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
and
[`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
do not change the picture at all. They compute the bins with ggplot2’s
own arithmetic, count every row in Rust, and give the same layer data as
the ggplot2 layers:

``` r

ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram_fast(binwidth = 0.1, boundary = 0)
```

![A histogram of the x values of the million points, stacked by cluster
in three colours.](ggfast_files/figure-html/hist-1.png)

``` r

p <- ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram(binwidth = 0.1, boundary = 0)
q <- ggplot(pts, aes(x, fill = cluster)) +
  geom_histogram_fast(binwidth = 0.1, boundary = 0)
identical(layer_data(p), layer_data(q))
#> [1] TRUE
```

[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
gives the hexagons the hexbin package would compute for
[`geom_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html),
without needing hexbin:

``` r

ggplot(pts, aes(x, y)) +
  geom_hex_fast(bins = 60)
```

![The million points binned into hexagons, coloured by count: three
dense centres on a light
background.](ggfast_files/figure-html/hex-1.png)

Weights, groups, positions, facets, transformed scales and date axes
work as in ggplot2. Sums of non-integer weights can differ in the last
digits, because they are added in a different order.

## Densities

[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md),
[`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
and
[`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
draw the same curves and contours as the ggplot2 layers. They run the
steps of [`stats::density()`](https://rdrr.io/r/stats/density.html) and
[`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html) with the
passes over every row in Rust, so the layer data agrees to rounding
(within 1e-9 of each column’s largest value; the differences measured
are about 1e-14):

``` r

ggplot(pts, aes(x, colour = cluster)) +
  geom_density_fast()
```

![Density curves of the x values of the million points, one per
cluster.](ggfast_files/figure-html/density-1.png)

``` r

p <- ggplot(pts, aes(x, colour = cluster)) + geom_density()
q <- ggplot(pts, aes(x, colour = cluster)) + geom_density_fast()
all.equal(layer_data(p), layer_data(q), tolerance = 1e-9)
#> [1] TRUE
```

## Boxplots, violins and summaries

[`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
[`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
and
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
also leave the picture as it is. They compute each group’s quantiles,
outliers, density or summary from every row in Rust, and ggplot2’s own
stat code builds the rest:

``` r

ggplot(pts, aes(cluster, y)) +
  geom_boxplot_fast()
```

![Boxplots of the y values of the million points for the three clusters,
with their outliers.](ggfast_files/figure-html/box-1.png)

The boxes are identical to
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)’s.
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
computes
[`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html) (the
default),
[`mean_sdl()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`mean_cl_normal()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
[`median_hilow()`](https://ggplot2.tidyverse.org/reference/hmisc.html)
and `fun = mean`, `median`, `min`, `max`, `sum` or `length`; means agree
with ggplot2’s to about 1e-12, the rest exactly. Weighted boxplots and
violins, and summaries with your own functions, are computed by
ggplot2’s own code.

## Segments, rugs, rects, tiles and bars

[`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
and
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
leave the build to ggplot2 and change only the drawing: each panel is
one image, with every mark drawn as ragg draws it, instead of one call
into the device per row. On ragg, opaque rects, tiles and bars give the
same PNG as the ggplot2 layers; where strokes overlap they differ by a
few levels.
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
also stacks the bars without one R call per x position.

``` r

field <- expand.grid(x = seq(0, 10, length.out = 100),
                     y = seq(0, 6, length.out = 60))
field$angle <- sin(field$x) + cos(1.5 * field$y)
ggplot(field, aes(x, y, angle = angle, colour = angle)) +
  geom_spoke_fast(radius = 0.08)
```

![A field of short strokes on a grid, each turned and coloured by an
angle that varies smoothly across the panel, forming
swirls.](ggfast_files/figure-html/marks-1.png)

The gain is largest where the drawing is most of the time, as for
segments and rugs.
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
gains least, since ggplot2’s own build of the tiles takes most of their
time;
[`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
is already one image and has no fast layer.

## Everywhere at once: `ggfast_enable()`

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
switches plain ggplot2 layers on more than 100,000 rows to the fast
layers, for the rest of the session. Code that calls them, yours or a
package’s, needs no changes:

``` r

ggfast_enable()
ggplot(pts, aes(x, y, colour = cluster)) + geom_point()   # geom_point_fast()
```

![The three clusters drawn with geom_point() while ggfast_enable() is
on: the count image of
geom_point_fast().](ggfast_files/figure-html/enable-1.png)

``` r

ggfast_disable()
```

Every family above is switched: lines, steps, areas and ribbons, paths,
points, binned and count layers, densities, boxplots, violins and
summaries, and small marks.
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
prints which layers it switches. Only plain layers are switched: the
geom with its usual stat and position, and for lines continuous
positions on a linear coord. Everything else is drawn by ggplot2 as
usual.

Each family can be left out with its argument (`lines`, `steps`,
`areas`, `paths`, `points`, `bins`, `density`, `summaries`, `marks`), as
in `ggfast_enable(points = FALSE)`, and the thresholds changed with
`line_rows`, `point_rows`, `bin_rows`, `density_rows`, `summary_rows`
and `mark_rows`. To have the switch on in every session, add
`ggfast::ggfast_enable(quiet = TRUE)` to your `.Rprofile`.
[`?ggfast_enable`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
gives the full rules.

## Noisy lines: exact image or reduced rows

For a noisy line, step or path, `raster` chooses between two pictures.
The image strokes every row as ragg would and is the line
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
draws; the reduced rows are faster but come out thinner and lighter
where the line is dense. On a random walk drawn to a 1600 x 1000 PNG
(numbers from the
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html#noisy-lines-image-or-m4-rows)):

| rows | [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html) | image (`raster = NA`) | reduced rows (`raster = FALSE`) |
|----|---:|---:|---:|
| 1 million | 1.21 s | 0.16 s | 0.13 s |
| 10 million | 12.0 s | 0.67 s | 0.19 s |

The image differed from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
in at most 0.002 percent of the pixels, by one level of 255; the reduced
rows in 0.5 to 1.6 percent, by up to 249 levels. A smooth line is drawn
from its reduced rows either way, which differ from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
in 0.16 percent of the pixels, by at most 2 levels.

The default, `raster = NA`, draws a noisy line as an image. To choose
per layer, set the argument; for a session, set the option, which the
layers and
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
read:

``` r

geom_line_fast(raster = FALSE)       # this layer: always the reduced rows
options(ggfast.raster = FALSE)       # every layer from now on
ggfast_enable(raster = FALSE)        # layers switched by ggfast_enable()
```

`raster = TRUE` always draws the image when it can. Ribbons and areas
are always drawn from reduced rows.

## Data in DuckDB, a database or Arrow

Data too large to hold comfortably in R can stay where it is.
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
wraps a lazy table from dbplyr (DuckDB or another DBI backend), an Arrow
Table, Dataset or query, or the path of a Parquet or CSV file, and the
fast layers read it in batches:

``` r

con <- DBI::dbConnect(duckdb::duckdb())
trips <- ggfast_source(dplyr::tbl(con, "trips"))
ggplot(trips, aes(distance, fare)) + geom_point_fast()
ggplot(trips, aes(fare)) + geom_histogram_fast(binwidth = 1)
```

Only the columns the aesthetics and facets use are read. Count images,
the binned and count layers and `geom_line_fast(raster = FALSE)` keep
only per-batch results, so their memory use does not grow with the
number of rows, and the plot is the one you would get from the collected
data. Every other layer reads the columns it needs into memory and says
so. Reading in batches saves memory, not time: the source is read two or
more times per plot, where `collect()` reads it once. A plain
`ggplot(tbl(con, "trips"))`, without
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md),
is ggplot2’s own behaviour and collects the whole table first.

## When it falls back, and how you know

A fast layer that cannot draw a plot its own way draws it as the ggplot2
layer would, with a message that says why.
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
for example, draws shapes 0 to 25 and `"."` itself, and leaves shapes
that R draws as text to
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html):

``` r

ggplot(pts[1:5000, ], aes(x, y)) +
  geom_point_fast(shape = "a")
#> `geom_point_fast()` drew this layer with `geom_point()`.
#> ℹ It does not draw this shape (shapes 0 to 25 and "." only).
#> ℹ See `?geom_point_fast` for what it draws itself.
```

![Five thousand points drawn as the letter a by
geom_point().](ggfast_files/figure-html/fallback-1.png)

The picture is then right but not faster. Each help page lists its
cases; the
[internals](https://ian-flores.github.io/ggfast/articles/internals.html#compatibility-and-fallbacks)
collect them.

Layers switched by
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
fall back silently. To see whether a layer was reduced, count the rows
ggplot2 received:

``` r

ggfast_enable()
p <- ggplot(walk, aes(x, y)) + geom_line()
nrow(layer_data(p))
#> [1] 3
ggfast_disable()
```

Two more fallbacks are rare. Small data, up to 16 rows per pixel for the
line family, is drawn as it is. And the fast layers rely on parts of
ggplot2 4.0 that are not a public interface; if a future ggplot2 changes
them, the layers draw through slower paths that still give the right
picture, with one warning per session.

## Threads

The counting and drawing code runs on several threads, all cores by
default.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
reports or sets how many; you can also set the option `ggfast.threads`
in your `.Rprofile`.

``` r

ggfast_threads()    # current number
ggfast_threads(4)   # use 4 threads
ggfast_threads(0)   # use all cores
```

## Read more

- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html):
  the four ideas behind the layers, with a figure each, and the limits.
- [Internals](https://ian-flores.github.io/ggfast/articles/internals.html):
  the exact rules of every layer, what each guarantees, and the
  fallbacks.
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html):
  timings for every layer from 100,000 to 100 million rows.
- The help page of each layer
  ([`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
  [`?geom_point_fast`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md),
  …) lists every argument and edge case, and what was measured against
  the ggplot2 layer it replaces.
