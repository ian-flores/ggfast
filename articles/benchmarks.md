# Benchmarks

Every time on this page is for drawing a whole plot: building the ggplot
object, opening a 1600 x 1000 pixel PNG device
([`ragg::agg_png()`](https://ragg.r-lib.org/reference/agg_png.html)),
printing the plot and closing the device. Generating the data is not
included.

The laptop was shared with other software while these ran (a virtual
machine and file indexing used several cores), so each time is the
**minimum of several interleaved runs**. Every layer in a comparison is
run once untimed to warm up, then ggplot2 and ggfast are run in turn
(ggplot2, ggfast, ggplot2, ggfast, …) so that both see the same load,
with garbage collection before each run. Background load can only add
time to a run, never take it away, so the fastest run is the estimate
least affected by it. Each layer got 20 runs if one run took under a
second, 15 under 2 s, 10 under 10 s, 5 under two minutes, and 3 beyond
that. The medians are under [Spread](#spread), and the machine, versions
and load under [Conditions](#conditions). The sections follow the layer
families of the
[reference](https://ian-flores.github.io/ggfast/reference/index.md).

The line data is a random walk, one row per x value. The scatter data is
three overlapping normal clusters, with a 3-level factor for the
coloured version. Other data is described in each section.

## Lines

| rows       | geom_line() | geom_line_fast() | times faster |
|:-----------|------------:|-----------------:|-------------:|
| 100,000    |      0.21 s |           0.10 s |         2.2x |
| 1 million  |      1.51 s |           0.16 s |         9.4x |
| 10 million |      13.0 s |           0.63 s |          21x |

A random walk; geom_line_fast() with its defaults, which draw this line
as an image (the next table has both ways). {.table}

### Noisy lines: image or M4 rows

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
draw a noisy line, such as a random walk with hundreds of rows per pixel
column, as an image of every row, and a smooth line (a sine wave here)
from its M4 rows. “M4 rows” is `raster = FALSE`; “ggfast” is
`raster = NA`, with what it drew in brackets. The differences are the
largest difference from the ggplot2 PNG at 72 dpi (0 to 255, over all
pixels and channels); 144 dpi and a shifted panel gave the same picture
in `line_dense_*.csv`. The shuffled walk has its rows in random order,
which both layers sort.

| data | rows | ggplot2 | M4 rows | ggfast | times faster | M4 differs | ggfast differs |
|:---|:---|---:|---:|---:|---:|---:|---:|
| random walk | 1 million | 1.21 s | 0.13 s | 0.16 s (image) | 7.4x | 235 | 1 |
| random walk | 10 million | 12.0 s | 0.19 s | 0.67 s (image) | 18x | 237 | 1 |
| sine wave | 1 million | 1.01 s | 0.10 s | 0.10 s (M4) | 9.6x | 2 | 2 |
| sine wave | 10 million | 10.5 s | 0.16 s | 0.20 s (M4) | 52x | 2 | 2 |
| random walk, shuffled | 1 million |  | 0.17 s | 0.26 s (image) |  |  |  |
| random walk, shuffled | 10 million |  | 0.73 s | 1.88 s (image) |  |  |  |
| random walk, step | 1 million | 3.06 s | 0.16 s | 0.21 s (image) | 14x | 240 | 1 |
| random walk, step | 10 million | 34.7 s | 0.22 s | 1.04 s (image) | 33x | 252 | 1 |

Noisy and smooth lines: time, and the largest difference from the
ggplot2 PNG. {.table style="width:100%;"}

The image strokes every row, so a noisy line costs more than its M4 rows
but is drawn as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
draws it; deciding that a line is smooth costs one pass over its rows.

## Steps, ribbons, areas and paths

The step is the random walk, the ribbon a band around it, the area its
absolute value, the stack four such series sharing their x values, and
the spiral a smooth path with a little noise on every row. “Rows drawn”
is how many rows the fast layer passed to ggplot2. With its defaults the
step of this random walk is drawn as an image, which passes ggplot2
three stand-in rows.

| layer                  | rows       | ggplot2 | ggfast | times faster | rows drawn |
|:-----------------------|:-----------|--------:|-------:|-------------:|-----------:|
| step                   | 1 million  |  2.95 s | 0.20 s |          15x |          3 |
| step                   | 10 million |  35.3 s | 1.08 s |          33x |          3 |
| ribbon                 | 1 million  |  1.44 s | 0.16 s |         9.1x |     34,161 |
| ribbon                 | 10 million |  14.3 s | 0.27 s |          53x |     35,883 |
| area                   | 1 million  |  1.52 s | 0.14 s |          11x |     24,394 |
| area                   | 10 million |  14.9 s | 0.25 s |          60x |     25,256 |
| stacked area, 4 groups | 1 million  |  51.6 s | 1.23 s |          42x |    168,460 |
| stacked area, 4 groups | 10 million | not run | 1.84 s |              |    210,188 |
| path, spiral           | 1 million  |  1.30 s | 0.13 s |          10x |     38,729 |
| path, spiral           | 10 million |  12.6 s | 0.17 s |          73x |     45,117 |

The other line-family layers against their ggplot2 layers. {.table}

“Not run”: ggplot2 stacks an area one x position at a time, after
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has multiplied the positions, which at this size would take far longer
than the other cells.
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
replaces that step with a vectorised equivalent after reducing the
stack. At 1 million rows the ggplot2 stack varied more than any other
timing on this page: its fastest run took 51.6 s, its median 109.3 s.

### Dense paths

A random walk in two dimensions is where reducing rows gains little: to
stay within 0.35 px of the full path, the reduction keeps 85 percent of
the rows at 1 million rows and 45 percent at 10 million.
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
draws such a path as an image instead; the smooth spiral stays with the
reduced rows. “Rows only” is `raster = FALSE`. “Differs by” is the
largest difference from the
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
PNG over all pixels and channels (0 to 255), where
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
was run in this benchmark.

| path | rows | ggplot2 | rows only | ggfast | times faster | differs by |
|:---|:---|---:|---:|---:|---:|---:|
| 2D random walk | 1 million | 1.21 s | 1.07 s | 0.16 s (image) | 7.6x | 1 |
| 2D random walk | 10 million | 12.0 s † | 5.42 s | 0.71 s (image) | 17x |  |
| spiral | 1 million | 1.17 s | 0.13 s | 0.13 s (rows) | 9.2x | 252 |
| spiral | 10 million | 12.6 s † | 0.17 s | 0.17 s (rows) | 73x |  |

Dense and smooth paths: time, and the largest difference from the
ggplot2 PNG. {.table}

† From the line-family run above, on the same data. The image’s
differences are pixels covered exactly half by black ink, which differ
by one level in red (see [How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.html#noisy-lines-and-dense-paths)).

## Scatter plots

[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
against
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counting per pixel, alone and with `colour` mapped to the 3-level
factor. `geom_scattermore()`, from the
[scattermore](https://CRAN.R-project.org/package=scattermore) package,
also rasterizes points, here at the device’s pixel size.

| rows       | geom_point() | geom_scattermore() | geom_point_fast() | with colour |
|:-----------|-------------:|-------------------:|------------------:|------------:|
| 100,000    |       0.49 s |             0.51 s |            0.30 s |      0.40 s |
| 1 million  |       4.24 s |             1.03 s |            0.26 s |      0.40 s |
| 10 million |       41.5 s |             4.96 s |            0.36 s |      0.49 s |

Counts per pixel against drawing every point. {.table
style="width:100%;"}

The lines and scatter plots above, on log scales:

![Log-log chart of seconds against rows for five layers. geom_line() and
geom_point() grow roughly in proportion to the rows; geom_scattermore()
grows more slowly; geom_line_fast() and geom_point_fast() stay nearly
flat.](benchmarks_files/figure-html/scaling-1.png)

### Numeric colour, alpha and size

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with a numeric colour (the mean per pixel), with `alpha = 0.1`, and with
`size = 3, alpha = 0.2`, against the same
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
calls, on normal x and y with colour `x * y` plus noise. The last three
columns compare the two images over the panel: the largest difference of
any colour channel (0 to 255), the mean, and the share of pixels within
3 levels. With a numeric colour the two layers draw different pictures,
so only the colourbars are compared; they were identical.

| layer | rows | ggplot2 | ggfast | times faster | largest | mean | within 3 |
|:---|:---|---:|---:|---:|---:|---:|---:|
| numeric colour | 1 million | 4.19 s | 0.21 s | 20x |  |  |  |
| numeric colour | 10 million | 40.7 s | 0.37 s | 111x |  |  |  |
| alpha = 0.1 | 1 million | 3.95 s | 0.17 s | 23x | 6 | 0.60 | 92.1% |
| alpha = 0.1 | 10 million | 38.6 s | 0.41 s | 94x | 6 | 0.99 | 81.6% |
| size = 3, alpha = 0.2 | 1 million | 6.08 s | 0.17 s | 35x | 4 | 0.50 | 99.9% |
| size = 3, alpha = 0.2 | 10 million | 59.9 s | 0.54 s | 112x | 5 | 0.68 | 99.9% |

Points drawn by the layer: time, and the difference from the ggplot2
PNG. {.table}

### Shapes and coords

Shapes other than the default disc are drawn primitive by primitive, and
non-linear coords send every point through the coord first. Count images
on flipped and non-linear coords, and points of shape 4 (a cross), 21 (a
filled circle with a border), a mapped shape, fill or stroke, against
the same
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
calls.
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
was run at 1 million rows only. The differences compare the two PNGs as
above, where both draw points.

| layer | rows | ggplot2 | ggfast | times faster | largest | within 3 |
|:---|:---|---:|---:|---:|---:|---:|
| counts, coord_flip() | 1 million | 3.89 s | 0.31 s | 13x |  |  |
| counts, coord_flip() | 10 million |  | 0.32 s |  |  |  |
| counts, coord_polar() | 1 million | 3.90 s | 0.30 s | 13x |  |  |
| counts, coord_polar() | 10 million |  | 0.72 s |  |  |  |
| counts, coord_transform() | 1 million | 3.95 s | 0.39 s | 10x |  |  |
| counts, coord_transform() | 10 million |  | 1.06 s |  |  |  |
| shape 4 | 1 million | 3.27 s | 0.40 s | 8.2x | 7 | 93.9% |
| shape 4 | 10 million |  | 1.91 s |  |  |  |
| shape 21 | 1 million | 4.01 s | 0.47 s | 8.5x | 5 | 99.9% |
| shape 21 | 10 million |  | 2.80 s |  |  |  |
| shape 21, coord_polar() | 1 million | 4.00 s | 0.52 s | 7.7x | 4 | 99.9% |
| shape 21, coord_polar() | 10 million |  | 3.58 s |  |  |  |
| mapped shape | 1 million | 2.30 s | 0.27 s | 8.4x | 4 | 100.0% |
| mapped shape | 10 million |  | 1.25 s |  |  |  |
| mapped fill | 1 million | 4.17 s | 0.62 s | 6.7x | 5 | 99.9% |
| mapped fill | 10 million |  | 5.22 s |  |  |  |
| mapped stroke | 1 million | 3.96 s | 0.67 s | 5.9x | 6 | 90.4% |
| mapped stroke | 10 million |  | 5.08 s |  |  |  |

Point shapes and coords: mapped fills and strokes are the slowest case.
{.table}

### Character or factor colour

[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with `colour` mapped to a 5-level column, 10 million rows, as a
character and as a factor column. Both are turned into level numbers in
one pass in Rust.

| column    | median | fastest | slowest |
|:----------|-------:|--------:|--------:|
| character | 0.56 s |  0.55 s |  0.82 s |
| factor    | 0.54 s |  0.53 s |  0.58 s |

A discrete colour from a character or a factor column, five renders.
{.table}

## Bins and counts

`geom_histogram(bins = 100)` with one group and with three stacked
groups, `geom_freqpoly(bins = 100)` with three groups,
`geom_bin_2d(bins = 100)` and `geom_hex(bins = 60)`, on the scatter
data. The count layers:
[`geom_bar()`](https://ggplot2.tidyverse.org/reference/geom_bar.html) of
a character x with 5 levels, alone and dodged by a fill with 3 levels,
and of x rounded to 3 decimals (about 8,000 distinct values), and
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
of x and y rounded to 1 decimal. The layer data was checked to be
identical before each timing. “Rows to ggplot2” is how many rows the
fast layer passed on; every row is counted.

| layer | rows | ggplot2 | ggfast | times faster | rows to ggplot2 |
|:---|:---|---:|---:|---:|---:|
| histogram | 1 million | 0.22 s | 0.09 s | 2.6x | 3 |
| histogram | 10 million | 1.62 s | 0.16 s | 10x | 3 |
| histogram, 3 stacked groups | 1 million | 0.27 s | 0.11 s | 2.3x | 9 |
| histogram, 3 stacked groups | 10 million | 1.82 s | 0.21 s | 8.6x | 9 |
| frequency polygon, 3 groups | 1 million | 0.27 s | 0.11 s | 2.4x | 9 |
| frequency polygon, 3 groups | 10 million | 1.81 s | 0.20 s | 8.9x | 9 |
| 2D bins | 1 million | 0.37 s | 0.12 s | 3.2x | 5 |
| 2D bins | 10 million | 2.74 s | 0.21 s | 13x | 5 |
| hexagons | 1 million | 0.31 s | 0.12 s | 2.6x | 5 |
| hexagons | 10 million | 2.28 s | 0.20 s | 11x | 5 |
| bars, 5 levels | 1 million | 0.25 s | 0.09 s | 2.9x | 5 |
| bars, 5 levels | 10 million | 2.04 s | 0.13 s | 16x | 5 |
| bars, 5 levels dodged by 3 groups | 1 million | 0.33 s | 0.11 s | 2.9x | 15 |
| bars, 5 levels dodged by 3 groups | 10 million | 2.68 s | 0.19 s | 14x | 15 |
| bars, rounded numeric x | 1 million | 0.25 s | 0.13 s | 1.9x | 7,211 |
| bars, rounded numeric x | 10 million | 1.60 s | 0.15 s | 11x | 8,408 |
| geom_count() | 1 million | 0.34 s | 0.17 s | 2.0x | 5,480 |
| geom_count() | 10 million | 2.23 s | 0.21 s | 11x | 7,216 |

Binned and count layers: the same layer data, every row counted in Rust.
{.table}

The gain grows with the data: the fast layers’ time is mostly ggplot2
building and drawing a plot of 100 bars or a few thousand tiles, which
does not depend on the number of rows, while ggplot2’s own time is
mostly per-row work before its stat runs.
[`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
and
[`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
are already vectorised, so for the count layers the gain comes almost
entirely from handing ggplot2 one row per bar or location.

## Densities

[`geom_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
with one group and with three stacked groups, and
[`geom_density_2d()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
and
[`geom_density_2d_filled()`](https://ggplot2.tidyverse.org/reference/geom_density_2d.html)
with their defaults (a 100 x 100 grid), on the scatter data. “Largest
difference” compares the layer data of the two, per numeric column,
relative to the column’s largest value. The stock 2D layers were run at
1 million rows only:
[`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html) holds two
matrices of 100 values per row, 16 GB at 10 million rows.

| layer | rows | ggplot2 | ggfast | times faster | largest difference |
|:---|:---|---:|---:|---:|---:|
| density | 1 million | 0.23 s | 0.09 s | 2.4x | 3e-15 |
| density | 10 million | 1.68 s | 0.20 s | 8.2x | 9e-15 |
| density, 3 stacked groups | 1 million | 0.29 s | 0.15 s | 1.9x | 2e-15 |
| density, 3 stacked groups | 10 million | 1.87 s | 0.31 s | 6.1x | 9e-15 |
| 2D density contours | 1 million | 3.81 s | 0.36 s | 11x | 3e-14 |
| 2D density contours | 10 million |  | 1.47 s |  |  |
| 2D density bands | 1 million | 3.81 s | 0.39 s | 9.8x | 1e-14 |
| 2D density bands | 10 million |  | 1.49 s |  |  |

Density layers: the same layer data to rounding. {.table}

For one density curve, most of ggplot2’s time is per-row work before the
stat and the bandwidth’s quartiles; the fast layer’s is the passes over
the stored values. The 2D layers evaluate the Gaussian kernel of every
row at the grid points near it, in parallel, without the matrices.

## Boxplots, violins and summaries

[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
of a value by a character column with 5 and with 200 levels,
[`geom_violin()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)
with 5 levels, and
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
(the default
[`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html)) at
50 integer x values. The values are normal plus exponential, so every
box has outliers; at 10 million rows about 200,000 of them, which both
layers draw. “Largest difference” is the largest difference in any
numeric column of the layer data, relative to that column’s largest
value (0: identical).

| layer | rows | ggplot2 | ggfast | times faster | largest difference |
|:---|:---|---:|---:|---:|---:|
| boxplot, 5 groups | 1 million | 0.44 s | 0.18 s | 2.4x | 0 |
| boxplot, 5 groups | 10 million | 3.85 s | 0.92 s | 4.2x | 0 |
| boxplot, 200 groups | 1 million | 1.17 s | 0.88 s | 1.3x | 0 |
| boxplot, 200 groups | 10 million | 4.06 s | 1.19 s | 3.4x | 0 |
| violin, 5 groups | 1 million | 0.35 s | 0.17 s | 2.1x | 2.1e-15 |
| violin, 5 groups | 10 million | 2.85 s | 0.73 s | 3.9x | 7.3e-15 |
| stat_summary(), 50 x values | 1 million | 0.38 s | 0.13 s | 3.0x | 2.2e-16 |
| stat_summary(), 50 x values | 10 million | 3.37 s | 0.51 s | 6.6x | 2.2e-16 |

Summary layers: the same layer data, each group summarised in Rust.
{.table}

At 1 million rows the gain is small, and smallest with 200 boxes: there
ggplot2’s drawing of the boxes and outliers, which the fast layers do
not change, takes most of the time.

## Segments, rugs, rects, tiles and bars

[`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html)
(one colour; three mapped colours with `alpha = 0.5`),
[`geom_rug()`](https://ggplot2.tidyverse.org/reference/geom_rug.html),
[`geom_rect()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
(small random rects, three fills),
[`geom_tile()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
(a square grid, continuous fill) and stacked
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
(four groups). The data are uniform points with short random segments;
the grid has as many cells as rows. “Largest difference” compares the
two PNGs: the largest difference of any channel (0 to 255), and the
share of pixels that differ at all.
[`geom_col()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
was run at 1 million rows only: it stacks with one R call per x
position, and one render at 10 million rows was stopped after 9 minutes.

| layer | rows | ggplot2 | ggfast | times faster | largest difference |
|:---|:---|---:|---:|---:|---:|
| segments | 1 million | 2.61 s | 0.62 s | 4.2x | 2 levels, 0.60% of pixels |
| segments | 10 million | 25.0 s | 5.28 s | 4.7x | 2 levels, 0.26% of pixels |
| segments, 3 colours, alpha 0.5 | 1 million | 2.70 s | 0.75 s | 3.6x | 7 levels, 66.75% of pixels |
| segments, 3 colours, alpha 0.5 | 10 million | 24.8 s | 5.76 s | 4.3x | 8 levels, 67.91% of pixels |
| rug | 1 million | 3.36 s | 0.65 s | 5.2x | 16 levels, 0.09% of pixels |
| rug | 10 million | 33.6 s | 5.13 s | 6.5x | 21 levels, 0.09% of pixels |
| rects | 1 million | 1.33 s | 0.48 s | 2.8x | none |
| rects | 10 million | 11.3 s | 2.95 s | 3.8x | none |
| tiles | 1 million | 2.01 s | 1.24 s | 1.6x | none |
| tiles | 10 million | 16.2 s | 10.7 s | 1.5x | none |
| stacked bars | 1 million | 16.6 s | 1.05 s | 16x | none |
| stacked bars | 10 million |  | 10.3 s |  |  |

Small marks: ggplot2’s build, drawn as one image per panel. {.table
style="width:100%;"}

These layers keep ggplot2’s build and replace the drawing: one image per
panel instead of one call into the device per row. Where the drawing was
most of the time (segments, rugs) that is the gain; for tiles ggplot2’s
own build is most of the time, so the gain is small. Stacked bars gain
mostly from the vectorised stack. Opaque rects, tiles and bars give the
same PNG; strokes differ where they overlap, as ragg composites each one
in 8 bits and the image in floating point (see
[`?geom_segment_fast`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md)).

## Data in DuckDB and Arrow

Plots of a Parquet file of 10 and 100 million rows, read three ways:
`collect()` of the needed columns and then the ggplot2 layer,
`collect()` and then the fast layer, and the fast layer reading
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
in batches of a million rows. Each cell ran in a fresh R process; the
time is from opening the file to the closed PNG (1000 x 600), and the
memory is the peak resident memory of that process (`/usr/bin/time -l`,
the largest over its runs), which includes R, ggplot2 and the reader
(DuckDB or arrow) themselves. ggplot2’s own layers were run at 10
million rows only;
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
of 100 million rows needs more memory than the 16 GB laptop has, and
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
of this noisy line of 10 million rows was stopped after 19 minutes
without finishing.

| rows | engine | layer | `collect()`, ggplot2 | `collect()`, ggfast | [`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md) |
|:---|:---|:---|---:|---:|---:|
| 10 million | duckdb | points | 56.6 s, 3.1 GB | 1.23 s, 616 MB | 1.75 s, 495 MB |
| 10 million | duckdb | histogram, 100 bins | 2.69 s, 1.4 GB | 1.10 s, 520 MB | 1.22 s, 383 MB |
| 10 million | duckdb | bars | 2.70 s, 1.4 GB | 0.99 s, 397 MB | 1.04 s, 338 MB |
| 10 million | duckdb | line (`raster = FALSE`) |  | 1.05 s, 648 MB | 1.83 s, 578 MB |
| 10 million | arrow | points |  | 1.20 s, 865 MB | 1.79 s, 823 MB |
| 10 million | arrow | histogram, 100 bins |  | 1.05 s, 631 MB | 1.25 s, 438 MB |
| 100 million | duckdb | points |  | 1.86 s, 3.2 GB | 6.19 s, 540 MB |
| 100 million | duckdb | histogram, 100 bins |  | 2.06 s, 2.1 GB | 3.30 s, 429 MB |
| 100 million | duckdb | bars |  | 1.35 s, 1.7 GB | 2.00 s, 366 MB |
| 100 million | duckdb | line (`raster = FALSE`) |  | 1.94 s, 3.2 GB | 8.84 s, 638 MB |
| 100 million | arrow | points |  | 2.52 s, 4.2 GB | 7.28 s, 902 MB |
| 100 million | arrow | histogram, 100 bins |  | 2.06 s, 3.3 GB | 4.27 s, 477 MB |

Seconds and peak memory, reading a Parquet file three ways. {.table}

Reading in batches kept the peak memory between 0.3 and 0.9 GB from 10
to 100 million rows, where `collect()` and the fast layer needed 1.7 to
4.2 GB at 100 million. It costs time: at 100 million rows it took 1.5 to
4.6 times as long, because the source is read two to four times per plot
(ranges and groups first, then the counts; the scatter plot again after
measuring the panel), where `collect()` reads it once. With the data
already in memory, `collect()` and the fast layer is the faster choice.

## 100 million rows

The fast layers at 100 million rows, in one R session: the line with its
defaults (an image of this random walk) and from its M4 rows
(`raster = FALSE`), and the scatter plot alone and coloured. The two
layers on the same data were run in turn, as everywhere on this page.

| layer | fastest | median | slowest | runs |
|:---|---:|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 5.34 s | 5.80 s | 5.99 s | 10 |
| `geom_line_fast(raster = FALSE)` | 0.78 s | 0.79 s | 1.18 s | 20 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 0.63 s | 0.65 s | 0.71 s | 20 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 1.09 s | 1.11 s | 1.12 s | 15 |

100 million rows: the fastest, median and slowest of the interleaved
runs. {.table}

## Where the time goes

At 10 million rows, each render split into
[`ggplot_build()`](https://ggplot2.tidyverse.org/reference/ggplot_build.html),
[`ggplot_gtable()`](https://ggplot2.tidyverse.org/reference/ggplot_gtable.html)
and drawing, in seconds. “Rows left” is what ggplot2 processed after the
reduction; for scatter plots it is the small table the scales train on,
and the counts are drawn as one image per panel. Each row is the run
with the smallest total.

| layer | build | gtable | draw | total | rows left |
|:---|---:|---:|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | 0.19 | 0.02 | 0.47 | 0.68 | 3 |
| `geom_line_fast(raster = FALSE)` | 0.09 | 0.03 | 0.10 | 0.22 | 31,511 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | 0.16 | 0.04 | 0.20 | 0.40 | 226 |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), colour | 0.29 | 0.06 | 0.19 | 0.54 | 226 |

Seconds per stage of a render, 10 million rows. {.table}

## Lower-level layers

`geom_line(stat = "m4")` reduces each line after ggplot2 has trained its
scales on every row, and
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
bins the points only when the plot is drawn. Both pass all the rows
through ggplot2, so they are slower than the fast layers.

| rows       | stat m4 | geom_line_fast() | geom_point_raster() | geom_point_fast() |
|:-----------|--------:|-----------------:|--------------------:|------------------:|
| 100,000    |  0.10 s |           0.10 s |              0.17 s |            0.30 s |
| 1 million  |  0.21 s |           0.16 s |              0.45 s |            0.26 s |
| 10 million |  1.36 s |           0.63 s |              2.83 s |            0.36 s |

The fallbacks against the fast layers. {.table}

## The kernels alone

The reduction step without ggplot2: the M4 kernel and the 2D counting
kernel on a 1600 x 1000 grid, against the same computation written with
data.table and in base R. All eight were run in turn, 20 times each; the
times are the minima.

| kernel | 1 million | 10 million |
|:---|---:|---:|
| M4, Rust | 4.2 ms | 32.3 ms |
| M4, data.table | 35.6 ms | 320 ms |
| M4, base R | 111 ms | 1036 ms |
| counting, Rust, 1 thread | 2.4 ms | 20.8 ms |
| counting, Rust, all threads | 4.5 ms | 10.0 ms |
| counting, data.table | 101 ms | 851 ms |
| counting, base R [`tabulate()`](https://rdrr.io/r/base/tabulate.html) | 25.9 ms | 255 ms |
| counting, base R [`findInterval()`](https://rdrr.io/r/base/findInterval.html) | 121 ms | 1179 ms |

The reduction kernels without ggplot2. {.table}

At 10 million rows the Rust M4 kernel is 9.9x faster than data.table.
Counting with all threads against one thread: 0.5x at 1 million rows,
2.1x at 10 million. Where this is below 1x, starting the threads costs
more than they save.

## Spread

The minimum of each set of runs, next to its median and its slowest run,
for every timing above. Where the median is close to the minimum, the
load hardly mattered; where the slowest run is far above it, the load
did.

Over all 270 sets of runs, the median of a set was 2 percent above its
minimum in the typical case, and more than 10 percent above it in 11.
The largest gap was stacked area, 4 groups, ggplot2 at 1 million rows:
fastest 51.6 s, median 109.3 s, slowest 134.9 s.

Every timed layer

| section | layer | rows | runs | fastest | median | slowest | median / fastest |
|:---|:---|:---|---:|---:|---:|---:|---:|
| lines and scatter plots | geom_line() | 100,000 | 20 | 0.21 s | 0.26 s | 0.28 s | 1.22 |
| lines and scatter plots | geom_line(stat = “m4”) | 100,000 | 20 | 0.10 s | 0.10 s | 0.11 s | 1.04 |
| lines and scatter plots | M4 in Rust, then geom_line() | 100,000 | 20 | 0.09 s | 0.09 s | 0.09 s | 1.02 |
| lines and scatter plots | M4 in base R, then geom_line() | 100,000 | 20 | 0.10 s | 0.10 s | 0.10 s | 1.02 |
| lines and scatter plots | M4 in data.table, then geom_line() | 100,000 | 20 | 0.09 s | 0.10 s | 0.10 s | 1.04 |
| lines and scatter plots | geom_line_fast() | 100,000 | 20 | 0.10 s | 0.10 s | 0.10 s | 1.03 |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 100,000 | 20 | 0.11 s | 0.11 s | 0.12 s | 1.03 |
| lines and scatter plots | geom_point() | 100,000 | 20 | 0.49 s | 0.50 s | 0.51 s | 1.02 |
| lines and scatter plots | geom_scattermore() | 100,000 | 20 | 0.51 s | 0.53 s | 0.60 s | 1.02 |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 100,000 | 20 | 0.40 s | 0.41 s | 0.48 s | 1.02 |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 100,000 | 10 | 3.25 s | 3.49 s | 3.75 s | 1.07 |
| lines and scatter plots | geom_point_raster() | 100,000 | 20 | 0.17 s | 0.18 s | 0.24 s | 1.04 |
| lines and scatter plots | counts in Rust, then annotation_raster() | 100,000 | 20 | 0.16 s | 0.16 s | 0.17 s | 1.03 |
| lines and scatter plots | geom_point_fast() | 100,000 | 20 | 0.30 s | 0.31 s | 0.36 s | 1.03 |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 100,000 | 20 | 0.13 s | 0.14 s | 0.15 s | 1.03 |
| lines and scatter plots | geom_point_fast(), colour | 100,000 | 20 | 0.40 s | 0.41 s | 0.47 s | 1.03 |
| lines and scatter plots | geom_line() | 1 million | 15 | 1.51 s | 1.60 s | 1.70 s | 1.06 |
| lines and scatter plots | geom_line(stat = “m4”) | 1 million | 20 | 0.21 s | 0.22 s | 0.30 s | 1.05 |
| lines and scatter plots | M4 in Rust, then geom_line() | 1 million | 20 | 0.10 s | 0.10 s | 0.11 s | 1.05 |
| lines and scatter plots | M4 in base R, then geom_line() | 1 million | 20 | 0.20 s | 0.21 s | 0.22 s | 1.04 |
| lines and scatter plots | M4 in data.table, then geom_line() | 1 million | 20 | 0.13 s | 0.14 s | 0.15 s | 1.06 |
| lines and scatter plots | geom_line_fast() | 1 million | 20 | 0.16 s | 0.17 s | 0.18 s | 1.03 |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 1 million | 20 | 0.13 s | 0.13 s | 0.14 s | 1.05 |
| lines and scatter plots | geom_point() | 1 million | 10 | 4.24 s | 4.31 s | 4.37 s | 1.02 |
| lines and scatter plots | geom_scattermore() | 1 million | 15 | 1.03 s | 1.14 s | 1.25 s | 1.10 |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 1 million | 20 | 0.67 s | 0.70 s | 0.78 s | 1.05 |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 1 million | 10 | 4.10 s | 5.03 s | 5.19 s | 1.23 |
| lines and scatter plots | geom_point_raster() | 1 million | 20 | 0.45 s | 0.53 s | 0.61 s | 1.18 |
| lines and scatter plots | counts in Rust, then annotation_raster() | 1 million | 20 | 0.20 s | 0.22 s | 0.26 s | 1.08 |
| lines and scatter plots | geom_point_fast() | 1 million | 20 | 0.26 s | 0.28 s | 0.47 s | 1.06 |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s | 1.06 |
| lines and scatter plots | geom_point_fast(), colour | 1 million | 20 | 0.40 s | 0.41 s | 0.47 s | 1.03 |
| lines and scatter plots | geom_line() | 10 million | 5 | 13.0 s | 13.0 s | 13.3 s | 1.01 |
| lines and scatter plots | geom_line(stat = “m4”) | 10 million | 15 | 1.36 s | 1.48 s | 1.70 s | 1.08 |
| lines and scatter plots | M4 in Rust, then geom_line() | 10 million | 20 | 0.12 s | 0.13 s | 0.14 s | 1.02 |
| lines and scatter plots | M4 in base R, then geom_line() | 10 million | 15 | 1.17 s | 1.23 s | 1.31 s | 1.05 |
| lines and scatter plots | M4 in data.table, then geom_line() | 10 million | 20 | 0.42 s | 0.44 s | 0.48 s | 1.04 |
| lines and scatter plots | geom_line_fast() | 10 million | 20 | 0.63 s | 0.67 s | 0.72 s | 1.06 |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 10 million | 20 | 0.19 s | 0.19 s | 0.20 s | 1.03 |
| lines and scatter plots | geom_point() | 10 million | 5 | 41.5 s | 41.6 s | 42.2 s | 1.00 |
| lines and scatter plots | geom_scattermore() | 10 million | 10 | 4.96 s | 5.10 s | 5.22 s | 1.03 |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 10 million | 10 | 3.45 s | 3.65 s | 3.77 s | 1.06 |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 10 million | 10 | 8.22 s | 8.45 s | 9.18 s | 1.03 |
| lines and scatter plots | geom_point_raster() | 10 million | 10 | 2.83 s | 2.91 s | 2.94 s | 1.03 |
| lines and scatter plots | counts in Rust, then annotation_raster() | 10 million | 20 | 0.33 s | 0.34 s | 0.35 s | 1.02 |
| lines and scatter plots | geom_point_fast() | 10 million | 20 | 0.36 s | 0.37 s | 0.40 s | 1.03 |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 10 million | 20 | 0.25 s | 0.26 s | 0.27 s | 1.03 |
| lines and scatter plots | geom_point_fast(), colour | 10 million | 20 | 0.49 s | 0.51 s | 0.54 s | 1.03 |
| noisy lines | random walk, ggplot2 | 1 million | 15 | 1.21 s | 1.23 s | 1.35 s | 1.01 |
| noisy lines | random walk, M4 rows | 1 million | 20 | 0.13 s | 0.14 s | 0.14 s | 1.03 |
| noisy lines | random walk, image | 1 million | 20 | 0.16 s | 0.17 s | 0.17 s | 1.05 |
| noisy lines | random walk, ggfast | 1 million | 20 | 0.16 s | 0.17 s | 0.20 s | 1.04 |
| noisy lines | sine wave, ggplot2 | 1 million | 15 | 1.01 s | 1.03 s | 1.05 s | 1.02 |
| noisy lines | sine wave, M4 rows | 1 million | 20 | 0.10 s | 0.11 s | 0.11 s | 1.04 |
| noisy lines | sine wave, image | 1 million | 20 | 0.12 s | 0.12 s | 0.15 s | 1.04 |
| noisy lines | sine wave, ggfast | 1 million | 20 | 0.10 s | 0.11 s | 0.11 s | 1.04 |
| noisy lines | random walk, shuffled, M4 rows | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s | 1.05 |
| noisy lines | random walk, shuffled, image | 1 million | 20 | 0.23 s | 0.24 s | 0.25 s | 1.05 |
| noisy lines | random walk, shuffled, ggfast | 1 million | 20 | 0.26 s | 0.27 s | 0.28 s | 1.03 |
| noisy lines | random walk, step, ggplot2 | 1 million | 10 | 3.06 s | 3.11 s | 3.38 s | 1.01 |
| noisy lines | random walk, step, M4 rows | 1 million | 20 | 0.16 s | 0.17 s | 0.18 s | 1.03 |
| noisy lines | random walk, step, image | 1 million | 20 | 0.21 s | 0.21 s | 0.23 s | 1.03 |
| noisy lines | random walk, step, ggfast | 1 million | 20 | 0.21 s | 0.22 s | 0.24 s | 1.02 |
| noisy lines | random walk, ggplot2 | 10 million | 5 | 12.0 s | 12.8 s | 13.0 s | 1.07 |
| noisy lines | random walk, M4 rows | 10 million | 20 | 0.19 s | 0.20 s | 0.28 s | 1.02 |
| noisy lines | random walk, image | 10 million | 20 | 0.61 s | 0.68 s | 0.78 s | 1.11 |
| noisy lines | random walk, ggfast | 10 million | 20 | 0.67 s | 0.70 s | 0.81 s | 1.06 |
| noisy lines | sine wave, ggplot2 | 10 million | 5 | 10.5 s | 10.6 s | 10.8 s | 1.02 |
| noisy lines | sine wave, M4 rows | 10 million | 20 | 0.16 s | 0.17 s | 0.19 s | 1.02 |
| noisy lines | sine wave, image | 10 million | 20 | 0.39 s | 0.41 s | 0.51 s | 1.05 |
| noisy lines | sine wave, ggfast | 10 million | 20 | 0.20 s | 0.20 s | 0.21 s | 1.02 |
| noisy lines | random walk, shuffled, M4 rows | 10 million | 20 | 0.73 s | 0.74 s | 0.83 s | 1.02 |
| noisy lines | random walk, shuffled, image | 10 million | 15 | 1.59 s | 1.64 s | 1.73 s | 1.03 |
| noisy lines | random walk, shuffled, ggfast | 10 million | 10 | 1.88 s | 1.91 s | 1.99 s | 1.01 |
| noisy lines | random walk, step, ggplot2 | 10 million | 5 | 34.7 s | 35.1 s | 35.2 s | 1.01 |
| noisy lines | random walk, step, M4 rows | 10 million | 20 | 0.22 s | 0.22 s | 0.27 s | 1.03 |
| noisy lines | random walk, step, image | 10 million | 15 | 1.00 s | 1.07 s | 1.17 s | 1.07 |
| noisy lines | random walk, step, ggfast | 10 million | 15 | 1.04 s | 1.10 s | 1.15 s | 1.06 |
| steps, ribbons, areas, paths | step, ggfast | 1 million | 20 | 0.20 s | 0.20 s | 0.21 s | 1.03 |
| steps, ribbons, areas, paths | step, ggplot2 | 1 million | 10 | 2.95 s | 3.03 s | 3.09 s | 1.03 |
| steps, ribbons, areas, paths | ribbon, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.16 s | 1.01 |
| steps, ribbons, areas, paths | ribbon, ggplot2 | 1 million | 15 | 1.44 s | 1.49 s | 1.54 s | 1.04 |
| steps, ribbons, areas, paths | area, ggfast | 1 million | 20 | 0.14 s | 0.14 s | 0.14 s | 1.01 |
| steps, ribbons, areas, paths | area, ggplot2 | 1 million | 15 | 1.52 s | 1.56 s | 1.62 s | 1.02 |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggfast | 1 million | 15 | 1.23 s | 1.33 s | 1.50 s | 1.08 |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggplot2 | 1 million | 5 | 51.6 s | 109.3 s | 134.9 s | 2.12 |
| steps, ribbons, areas, paths | path, spiral, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s | 1.02 |
| steps, ribbons, areas, paths | path, spiral, ggplot2 | 1 million | 15 | 1.30 s | 1.34 s | 1.44 s | 1.03 |
| steps, ribbons, areas, paths | path, 2D random walk, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.17 s | 1.02 |
| steps, ribbons, areas, paths | path, 2D random walk, ggplot2 | 1 million | 15 | 1.28 s | 1.35 s | 1.42 s | 1.05 |
| steps, ribbons, areas, paths | step, ggfast | 10 million | 15 | 1.08 s | 1.11 s | 1.23 s | 1.02 |
| steps, ribbons, areas, paths | step, ggplot2 | 10 million | 5 | 35.3 s | 36.0 s | 36.9 s | 1.02 |
| steps, ribbons, areas, paths | ribbon, ggfast | 10 million | 20 | 0.27 s | 0.27 s | 0.32 s | 1.01 |
| steps, ribbons, areas, paths | ribbon, ggplot2 | 10 million | 5 | 14.3 s | 14.6 s | 14.8 s | 1.02 |
| steps, ribbons, areas, paths | area, ggfast | 10 million | 20 | 0.25 s | 0.25 s | 0.28 s | 1.01 |
| steps, ribbons, areas, paths | area, ggplot2 | 10 million | 5 | 14.9 s | 15.1 s | 15.5 s | 1.01 |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggfast | 10 million | 10 | 1.84 s | 1.85 s | 1.93 s | 1.00 |
| steps, ribbons, areas, paths | path, spiral, ggfast | 10 million | 20 | 0.17 s | 0.18 s | 0.21 s | 1.02 |
| steps, ribbons, areas, paths | path, spiral, ggplot2 | 10 million | 5 | 12.6 s | 12.8 s | 12.9 s | 1.02 |
| steps, ribbons, areas, paths | path, 2D random walk, ggfast | 10 million | 20 | 0.71 s | 0.75 s | 0.80 s | 1.06 |
| steps, ribbons, areas, paths | path, 2D random walk, ggplot2 | 10 million | 5 | 12.0 s | 12.4 s | 12.7 s | 1.04 |
| dense paths | 2D random walk, ggplot2 | 1 million | 15 | 1.21 s | 1.24 s | 1.29 s | 1.03 |
| dense paths | 2D random walk, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.17 s | 1.02 |
| dense paths | 2D random walk, ggfast, rows only | 1 million | 15 | 1.07 s | 1.08 s | 1.12 s | 1.01 |
| dense paths | spiral, ggplot2 | 1 million | 15 | 1.17 s | 1.17 s | 1.25 s | 1.00 |
| dense paths | spiral, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s | 1.02 |
| dense paths | spiral, ggfast, rows only | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s | 1.01 |
| dense paths | 2D random walk, ggfast | 10 million | 20 | 0.71 s | 0.74 s | 0.75 s | 1.04 |
| dense paths | 2D random walk, ggfast, rows only | 10 million | 10 | 5.42 s | 5.46 s | 5.51 s | 1.01 |
| dense paths | spiral, ggfast | 10 million | 20 | 0.17 s | 0.17 s | 0.17 s | 1.00 |
| dense paths | spiral, ggfast, rows only | 10 million | 20 | 0.17 s | 0.17 s | 0.17 s | 1.00 |
| numeric colour, alpha, size | numeric colour, ggfast | 1 million | 20 | 0.21 s | 0.21 s | 0.23 s | 1.01 |
| numeric colour, alpha, size | numeric colour, ggplot2 | 1 million | 10 | 4.19 s | 4.21 s | 4.26 s | 1.01 |
| numeric colour, alpha, size | alpha = 0.1, ggfast | 1 million | 20 | 0.17 s | 0.17 s | 0.18 s | 1.01 |
| numeric colour, alpha, size | alpha = 0.1, ggplot2 | 1 million | 10 | 3.95 s | 3.96 s | 4.02 s | 1.00 |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggfast | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s | 1.03 |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggplot2 | 1 million | 10 | 6.08 s | 6.11 s | 6.17 s | 1.00 |
| numeric colour, alpha, size | numeric colour, ggfast | 10 million | 20 | 0.37 s | 0.37 s | 0.39 s | 1.01 |
| numeric colour, alpha, size | numeric colour, ggplot2 | 10 million | 5 | 40.7 s | 40.8 s | 40.9 s | 1.00 |
| numeric colour, alpha, size | alpha = 0.1, ggfast | 10 million | 20 | 0.41 s | 0.46 s | 0.49 s | 1.11 |
| numeric colour, alpha, size | alpha = 0.1, ggplot2 | 10 million | 5 | 38.6 s | 38.8 s | 38.9 s | 1.00 |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggfast | 10 million | 20 | 0.54 s | 0.58 s | 0.60 s | 1.08 |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggplot2 | 10 million | 5 | 59.9 s | 60.0 s | 60.2 s | 1.00 |
| shapes and coords | counts, coord_flip(), ggfast | 1 million | 20 | 0.31 s | 0.31 s | 0.36 s | 1.01 |
| shapes and coords | counts, coord_flip(), ggplot2 | 1 million | 10 | 3.89 s | 3.91 s | 3.99 s | 1.01 |
| shapes and coords | counts, coord_polar(), ggfast | 1 million | 20 | 0.30 s | 0.30 s | 0.35 s | 1.01 |
| shapes and coords | counts, coord_polar(), ggplot2 | 1 million | 10 | 3.90 s | 3.91 s | 3.96 s | 1.00 |
| shapes and coords | counts, coord_transform(), ggfast | 1 million | 20 | 0.39 s | 0.40 s | 0.45 s | 1.02 |
| shapes and coords | counts, coord_transform(), ggplot2 | 1 million | 10 | 3.95 s | 3.98 s | 4.01 s | 1.01 |
| shapes and coords | shape 4, ggfast | 1 million | 20 | 0.40 s | 0.42 s | 0.46 s | 1.04 |
| shapes and coords | shape 4, ggplot2 | 1 million | 10 | 3.27 s | 3.32 s | 3.35 s | 1.01 |
| shapes and coords | shape 21, ggfast | 1 million | 20 | 0.47 s | 0.53 s | 0.57 s | 1.13 |
| shapes and coords | shape 21, ggplot2 | 1 million | 10 | 4.01 s | 4.04 s | 4.11 s | 1.01 |
| shapes and coords | shape 21, coord_polar(), ggfast | 1 million | 20 | 0.52 s | 0.56 s | 0.60 s | 1.08 |
| shapes and coords | shape 21, coord_polar(), ggplot2 | 1 million | 10 | 4.00 s | 4.00 s | 4.06 s | 1.00 |
| shapes and coords | mapped shape, ggfast | 1 million | 20 | 0.27 s | 0.28 s | 0.29 s | 1.04 |
| shapes and coords | mapped shape, ggplot2 | 1 million | 10 | 2.30 s | 2.35 s | 2.37 s | 1.02 |
| shapes and coords | mapped fill, ggfast | 1 million | 20 | 0.62 s | 0.68 s | 0.71 s | 1.09 |
| shapes and coords | mapped fill, ggplot2 | 1 million | 10 | 4.17 s | 4.20 s | 4.23 s | 1.01 |
| shapes and coords | mapped stroke, ggfast | 1 million | 20 | 0.67 s | 0.71 s | 0.81 s | 1.06 |
| shapes and coords | mapped stroke, ggplot2 | 1 million | 10 | 3.96 s | 4.13 s | 4.26 s | 1.04 |
| shapes and coords | counts, coord_flip(), ggfast | 10 million | 20 | 0.32 s | 0.33 s | 0.33 s | 1.02 |
| shapes and coords | counts, coord_polar(), ggfast | 10 million | 20 | 0.72 s | 0.73 s | 0.80 s | 1.01 |
| shapes and coords | counts, coord_transform(), ggfast | 10 million | 15 | 1.06 s | 1.07 s | 1.13 s | 1.01 |
| shapes and coords | shape 4, ggfast | 10 million | 10 | 1.91 s | 2.13 s | 2.26 s | 1.12 |
| shapes and coords | shape 21, ggfast | 10 million | 10 | 2.80 s | 3.03 s | 3.53 s | 1.08 |
| shapes and coords | shape 21, coord_polar(), ggfast | 10 million | 10 | 3.58 s | 4.03 s | 4.85 s | 1.13 |
| shapes and coords | mapped shape, ggfast | 10 million | 15 | 1.25 s | 1.36 s | 1.39 s | 1.08 |
| shapes and coords | mapped fill, ggfast | 10 million | 10 | 5.22 s | 5.43 s | 5.77 s | 1.04 |
| shapes and coords | mapped stroke, ggfast | 10 million | 10 | 5.08 s | 5.48 s | 5.78 s | 1.08 |
| bins and counts | histogram, ggfast | 1 million | 20 | 0.09 s | 0.09 s | 0.09 s | 1.02 |
| bins and counts | histogram, ggplot2 | 1 million | 20 | 0.22 s | 0.23 s | 0.28 s | 1.02 |
| bins and counts | histogram, 3 stacked groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.12 s | 1.02 |
| bins and counts | histogram, 3 stacked groups, ggplot2 | 1 million | 20 | 0.27 s | 0.27 s | 0.33 s | 1.02 |
| bins and counts | frequency polygon, 3 groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.12 s | 1.03 |
| bins and counts | frequency polygon, 3 groups, ggplot2 | 1 million | 20 | 0.27 s | 0.27 s | 0.33 s | 1.01 |
| bins and counts | 2D bins, ggfast | 1 million | 20 | 0.12 s | 0.12 s | 0.12 s | 1.03 |
| bins and counts | 2D bins, ggplot2 | 1 million | 20 | 0.37 s | 0.37 s | 0.43 s | 1.01 |
| bins and counts | hexagons, ggfast | 1 million | 20 | 0.12 s | 0.12 s | 0.13 s | 1.02 |
| bins and counts | hexagons, ggplot2 | 1 million | 20 | 0.31 s | 0.32 s | 0.37 s | 1.02 |
| bins and counts | bars, 5 levels, ggfast | 1 million | 20 | 0.09 s | 0.09 s | 0.10 s | 1.01 |
| bins and counts | bars, 5 levels, ggplot2 | 1 million | 20 | 0.25 s | 0.25 s | 0.25 s | 1.01 |
| bins and counts | bars, 5 levels dodged by 3 groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.13 s | 1.03 |
| bins and counts | bars, 5 levels dodged by 3 groups, ggplot2 | 1 million | 20 | 0.33 s | 0.34 s | 0.35 s | 1.01 |
| bins and counts | bars, rounded numeric x, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.14 s | 1.03 |
| bins and counts | bars, rounded numeric x, ggplot2 | 1 million | 20 | 0.25 s | 0.25 s | 0.30 s | 1.02 |
| bins and counts | geom_count(), ggfast | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s | 1.01 |
| bins and counts | geom_count(), ggplot2 | 1 million | 20 | 0.34 s | 0.35 s | 0.41 s | 1.02 |
| bins and counts | histogram, ggfast | 10 million | 20 | 0.16 s | 0.16 s | 0.17 s | 1.02 |
| bins and counts | histogram, ggplot2 | 10 million | 15 | 1.62 s | 1.65 s | 1.72 s | 1.01 |
| bins and counts | histogram, 3 stacked groups, ggfast | 10 million | 20 | 0.21 s | 0.22 s | 0.37 s | 1.03 |
| bins and counts | histogram, 3 stacked groups, ggplot2 | 10 million | 15 | 1.82 s | 1.88 s | 2.71 s | 1.03 |
| bins and counts | frequency polygon, 3 groups, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.26 s | 1.02 |
| bins and counts | frequency polygon, 3 groups, ggplot2 | 10 million | 15 | 1.81 s | 1.83 s | 2.16 s | 1.01 |
| bins and counts | 2D bins, ggfast | 10 million | 20 | 0.21 s | 0.21 s | 0.23 s | 1.03 |
| bins and counts | 2D bins, ggplot2 | 10 million | 10 | 2.74 s | 2.82 s | 3.11 s | 1.03 |
| bins and counts | hexagons, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.23 s | 1.01 |
| bins and counts | hexagons, ggplot2 | 10 million | 10 | 2.28 s | 2.30 s | 2.42 s | 1.01 |
| bins and counts | bars, 5 levels, ggfast | 10 million | 20 | 0.13 s | 0.14 s | 0.17 s | 1.13 |
| bins and counts | bars, 5 levels, ggplot2 | 10 million | 10 | 2.04 s | 2.06 s | 2.12 s | 1.01 |
| bins and counts | bars, 5 levels dodged by 3 groups, ggfast | 10 million | 20 | 0.19 s | 0.23 s | 0.28 s | 1.20 |
| bins and counts | bars, 5 levels dodged by 3 groups, ggplot2 | 10 million | 10 | 2.68 s | 2.93 s | 3.25 s | 1.09 |
| bins and counts | bars, rounded numeric x, ggfast | 10 million | 20 | 0.15 s | 0.15 s | 0.16 s | 1.03 |
| bins and counts | bars, rounded numeric x, ggplot2 | 10 million | 15 | 1.60 s | 1.63 s | 1.71 s | 1.02 |
| bins and counts | geom_count(), ggfast | 10 million | 20 | 0.21 s | 0.21 s | 0.22 s | 1.03 |
| bins and counts | geom_count(), ggplot2 | 10 million | 10 | 2.23 s | 2.28 s | 2.35 s | 1.02 |
| densities | density, ggfast | 1 million | 20 | 0.09 s | 0.10 s | 0.10 s | 1.01 |
| densities | density, ggplot2 | 1 million | 20 | 0.23 s | 0.23 s | 0.28 s | 1.01 |
| densities | density, 3 stacked groups, ggfast | 1 million | 20 | 0.15 s | 0.15 s | 0.20 s | 1.02 |
| densities | density, 3 stacked groups, ggplot2 | 1 million | 20 | 0.29 s | 0.30 s | 0.30 s | 1.01 |
| densities | 2D density contours, ggfast | 1 million | 20 | 0.36 s | 0.37 s | 0.38 s | 1.04 |
| densities | 2D density contours, ggplot2 | 1 million | 10 | 3.81 s | 3.84 s | 3.87 s | 1.01 |
| densities | 2D density bands, ggfast | 1 million | 20 | 0.39 s | 0.40 s | 0.42 s | 1.02 |
| densities | 2D density bands, ggplot2 | 1 million | 10 | 3.81 s | 3.85 s | 3.91 s | 1.01 |
| densities | density, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.21 s | 1.01 |
| densities | density, ggplot2 | 10 million | 15 | 1.68 s | 1.69 s | 1.77 s | 1.00 |
| densities | density, 3 stacked groups, ggfast | 10 million | 20 | 0.31 s | 0.31 s | 0.31 s | 1.01 |
| densities | density, 3 stacked groups, ggplot2 | 10 million | 15 | 1.87 s | 1.88 s | 1.94 s | 1.00 |
| densities | 2D density contours, ggfast | 10 million | 15 | 1.47 s | 1.48 s | 1.72 s | 1.01 |
| densities | 2D density bands, ggfast | 10 million | 15 | 1.49 s | 1.51 s | 1.53 s | 1.01 |
| summaries | boxplot, 5 groups, ggfast | 1 million | 20 | 0.18 s | 0.18 s | 0.18 s | 1.01 |
| summaries | boxplot, 5 groups, ggplot2 | 1 million | 20 | 0.44 s | 0.44 s | 0.49 s | 1.01 |
| summaries | boxplot, 200 groups, ggfast | 1 million | 20 | 0.88 s | 0.90 s | 0.95 s | 1.02 |
| summaries | boxplot, 200 groups, ggplot2 | 1 million | 15 | 1.17 s | 1.18 s | 1.23 s | 1.01 |
| summaries | violin, 5 groups, ggfast | 1 million | 20 | 0.17 s | 0.17 s | 0.17 s | 1.01 |
| summaries | violin, 5 groups, ggplot2 | 1 million | 20 | 0.35 s | 0.35 s | 0.41 s | 1.01 |
| summaries | stat_summary(), 50 x values, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s | 1.01 |
| summaries | stat_summary(), 50 x values, ggplot2 | 1 million | 20 | 0.38 s | 0.39 s | 0.44 s | 1.01 |
| summaries | boxplot, 5 groups, ggfast | 10 million | 20 | 0.92 s | 0.93 s | 0.94 s | 1.02 |
| summaries | boxplot, 5 groups, ggplot2 | 10 million | 10 | 3.85 s | 3.87 s | 3.90 s | 1.01 |
| summaries | boxplot, 200 groups, ggfast | 10 million | 15 | 1.19 s | 1.20 s | 1.26 s | 1.01 |
| summaries | boxplot, 200 groups, ggplot2 | 10 million | 10 | 4.06 s | 4.13 s | 4.23 s | 1.02 |
| summaries | violin, 5 groups, ggfast | 10 million | 20 | 0.73 s | 0.75 s | 0.78 s | 1.03 |
| summaries | violin, 5 groups, ggplot2 | 10 million | 10 | 2.85 s | 2.87 s | 2.94 s | 1.00 |
| summaries | stat_summary(), 50 x values, ggfast | 10 million | 20 | 0.51 s | 0.52 s | 0.54 s | 1.03 |
| summaries | stat_summary(), 50 x values, ggplot2 | 10 million | 10 | 3.37 s | 3.44 s | 3.46 s | 1.02 |
| small marks | segments, ggfast | 1 million | 20 | 0.62 s | 0.67 s | 0.71 s | 1.08 |
| small marks | segments, ggplot2 | 1 million | 10 | 2.61 s | 2.65 s | 2.71 s | 1.02 |
| small marks | segments, 3 colours, alpha 0.5, ggfast | 1 million | 20 | 0.75 s | 0.81 s | 0.85 s | 1.07 |
| small marks | segments, 3 colours, alpha 0.5, ggplot2 | 1 million | 10 | 2.70 s | 2.74 s | 2.80 s | 1.02 |
| small marks | rug, ggfast | 1 million | 20 | 0.65 s | 0.69 s | 0.74 s | 1.07 |
| small marks | rug, ggplot2 | 1 million | 10 | 3.36 s | 3.43 s | 3.53 s | 1.02 |
| small marks | rects, ggfast | 1 million | 20 | 0.48 s | 0.51 s | 0.54 s | 1.05 |
| small marks | rects, ggplot2 | 1 million | 15 | 1.33 s | 1.35 s | 1.40 s | 1.01 |
| small marks | tiles, ggfast | 1 million | 15 | 1.24 s | 1.29 s | 1.38 s | 1.04 |
| small marks | tiles, ggplot2 | 1 million | 10 | 2.01 s | 2.05 s | 2.10 s | 1.02 |
| small marks | stacked bars, ggfast | 1 million | 15 | 1.05 s | 1.13 s | 1.31 s | 1.07 |
| small marks | stacked bars, ggplot2 | 1 million | 5 | 16.6 s | 16.7 s | 17.1 s | 1.01 |
| small marks | segments, ggfast | 10 million | 10 | 5.28 s | 5.38 s | 5.60 s | 1.02 |
| small marks | segments, ggplot2 | 10 million | 5 | 25.0 s | 25.1 s | 25.2 s | 1.00 |
| small marks | segments, 3 colours, alpha 0.5, ggfast | 10 million | 10 | 5.76 s | 5.87 s | 6.03 s | 1.02 |
| small marks | segments, 3 colours, alpha 0.5, ggplot2 | 10 million | 5 | 24.8 s | 25.0 s | 25.1 s | 1.01 |
| small marks | rug, ggfast | 10 million | 10 | 5.13 s | 5.16 s | 5.21 s | 1.01 |
| small marks | rug, ggplot2 | 10 million | 5 | 33.6 s | 33.8 s | 34.0 s | 1.01 |
| small marks | rects, ggfast | 10 million | 10 | 2.95 s | 3.04 s | 3.16 s | 1.03 |
| small marks | rects, ggplot2 | 10 million | 5 | 11.3 s | 11.4 s | 11.5 s | 1.00 |
| small marks | tiles, ggfast | 10 million | 5 | 10.7 s | 10.7 s | 11.1 s | 1.00 |
| small marks | tiles, ggplot2 | 10 million | 5 | 16.2 s | 16.3 s | 16.4 s | 1.01 |
| small marks | stacked bars, ggfast | 10 million | 5 | 10.3 s | 10.7 s | 10.8 s | 1.04 |
| 100 million rows | geom_line_fast() | 100 million | 10 | 5.34 s | 5.80 s | 5.99 s | 1.09 |
| 100 million rows | geom_line_fast(raster = FALSE) | 100 million | 20 | 0.78 s | 0.79 s | 1.18 s | 1.01 |
| 100 million rows | geom_point_fast() | 100 million | 20 | 0.63 s | 0.65 s | 0.71 s | 1.03 |
| 100 million rows | geom_point_fast(), colour | 100 million | 15 | 1.09 s | 1.11 s | 1.12 s | 1.01 |
| DuckDB and Arrow | points, duckdb, stock | 10 million | 5 | 56.6 s | 56.8 s | 57.1 s | 1.00 |
| DuckDB and Arrow | histogram, duckdb, stock | 10 million | 10 | 2.69 s | 2.74 s | 2.77 s | 1.02 |
| DuckDB and Arrow | bars, duckdb, stock | 10 million | 10 | 2.70 s | 2.72 s | 2.77 s | 1.01 |
| DuckDB and Arrow | points, duckdb, collect | 10 million | 15 | 1.23 s | 1.25 s | 1.31 s | 1.01 |
| DuckDB and Arrow | points, arrow, collect | 10 million | 15 | 1.20 s | 1.23 s | 1.29 s | 1.03 |
| DuckDB and Arrow | histogram, duckdb, collect | 10 million | 15 | 1.10 s | 1.11 s | 1.18 s | 1.00 |
| DuckDB and Arrow | histogram, arrow, collect | 10 million | 15 | 1.05 s | 1.06 s | 1.10 s | 1.01 |
| DuckDB and Arrow | bars, duckdb, collect | 10 million | 20 | 0.99 s | 1.00 s | 1.06 s | 1.01 |
| DuckDB and Arrow | line, duckdb, collect | 10 million | 15 | 1.05 s | 1.05 s | 1.09 s | 1.01 |
| DuckDB and Arrow | points, duckdb, stream | 10 million | 15 | 1.75 s | 1.76 s | 1.83 s | 1.00 |
| DuckDB and Arrow | points, arrow, stream | 10 million | 15 | 1.79 s | 1.81 s | 1.88 s | 1.01 |
| DuckDB and Arrow | histogram, duckdb, stream | 10 million | 15 | 1.22 s | 1.23 s | 1.28 s | 1.01 |
| DuckDB and Arrow | histogram, arrow, stream | 10 million | 15 | 1.25 s | 1.26 s | 1.33 s | 1.00 |
| DuckDB and Arrow | bars, duckdb, stream | 10 million | 15 | 1.04 s | 1.05 s | 1.11 s | 1.01 |
| DuckDB and Arrow | line, duckdb, stream | 10 million | 15 | 1.83 s | 1.83 s | 1.92 s | 1.00 |
| DuckDB and Arrow | points, duckdb, collect | 100 million | 10 | 1.86 s | 1.88 s | 2.08 s | 1.01 |
| DuckDB and Arrow | points, arrow, collect | 100 million | 10 | 2.52 s | 2.67 s | 2.94 s | 1.06 |
| DuckDB and Arrow | histogram, duckdb, collect | 100 million | 10 | 2.06 s | 2.10 s | 2.13 s | 1.02 |
| DuckDB and Arrow | histogram, arrow, collect | 100 million | 10 | 2.06 s | 2.08 s | 2.17 s | 1.01 |
| DuckDB and Arrow | bars, duckdb, collect | 100 million | 15 | 1.35 s | 1.37 s | 1.45 s | 1.01 |
| DuckDB and Arrow | line, duckdb, collect | 100 million | 15 | 1.94 s | 1.97 s | 2.06 s | 1.01 |
| DuckDB and Arrow | points, duckdb, stream | 100 million | 10 | 6.19 s | 6.22 s | 6.27 s | 1.01 |
| DuckDB and Arrow | points, arrow, stream | 100 million | 10 | 7.28 s | 7.42 s | 7.63 s | 1.02 |
| DuckDB and Arrow | histogram, duckdb, stream | 100 million | 10 | 3.30 s | 3.31 s | 3.37 s | 1.00 |
| DuckDB and Arrow | histogram, arrow, stream | 100 million | 10 | 4.27 s | 4.29 s | 4.35 s | 1.00 |
| DuckDB and Arrow | bars, duckdb, stream | 100 million | 10 | 2.00 s | 2.02 s | 2.09 s | 1.01 |
| DuckDB and Arrow | line, duckdb, stream | 100 million | 10 | 8.84 s | 8.87 s | 8.95 s | 1.00 |

Every timed layer: runs, fastest (the number used above), median and
slowest. {.table}

## Conditions

Measured on an Apple M1 Pro laptop (10 cores, 16 GB) with R 4.5.2,
ggplot2 4.0.5, ragg 1.5.0, drawing to a 1600 x 1000 PNG at 72 dpi unless
a section says otherwise. The laptop was not idle: a virtual machine,
file indexing and other work ran alongside, and the one-minute load
average recorded at the start and end of each script ranged from 1.8 to
11.0 (10 would be every core busy). Taking the minimum of interleaved
runs removes most of that noise, as the [spread](#spread) shows, but
absolute times on an idle machine may be somewhat lower. The character
and factor colour timings are from an earlier run (2026-12-07, load 7.7
to 9.1) and are five renders in a row, not interleaved.

| results | date | load at start | load at end |
|:---|:---|---:|---:|
| lines, scatter plots, where the time goes, lower-level layers, kernels | 2026-12-08 | 3.0 | 9.9 |
| noisy lines | 2026-12-08 | 9.9 | 2.9 |
| steps, ribbons, areas and paths | 2026-12-08 | 2.8 | 4.2 |
| dense paths | 2026-12-08 | 4.2 | 2.8 |
| numeric colour, alpha and size | 2026-12-08 | 2.8 | 3.2 |
| shapes and coords | 2026-12-08 | 3.2 | 11.0 |
| bins and counts | 2026-12-08 | 3.9 | 6.3 |
| densities | 2026-12-08 | 11.0 | 8.6 |
| boxplots, violins and summaries | 2026-12-08 | 8.6 | 3.2 |
| segments, rugs, rects, tiles and bars | 2026-12-08 | 3.3 | 2.6 |
| DuckDB and Arrow | 2026-12-08 | 1.8 to 2.2 | 1.8 to 1.9 |
| 100 million rows | 2026-12-08 | 1.9 | 4.1 |

When each set of results was measured, and the one-minute load average
at its start and end. {.table}

The scripts and raw results are in
[`bench/`](https://github.com/ian-flores/ggfast/tree/main/bench). To run
them yourself, from the package source after installing it (one at a
time; the shared timing code is in `bench/timing.R`):

``` sh
Rscript bench/bench.R --sizes=1e5,1e6,1e7 --big= --split=1e6,1e7 \
  --kernels=1e6,1e7
sh bench/run_1e8.sh 1e8   # needs about 10 GB of free memory
Rscript bench/line_dense.R --sizes=1e6,1e7
Rscript bench/line_family.R --sizes=1e6,1e7
Rscript bench/path_dense.R --sizes=1e6,1e7
Rscript bench/scatter_features.R --sizes=1e6,1e7 --stock_max=1e7 \
  --cells=colour_continuous,alpha,size_alpha
Rscript bench/scatter_features.R --sizes=1e6,1e7 \
  --cells=count_flip,count_polar,count_transform,shape_4,shape_21,\
shape_21_polar,shape_mapped,fill_mapped,stroke_mapped
Rscript bench/bins.R --sizes=1e6,1e7
Rscript bench/density.R --sizes=1e6,1e7
Rscript bench/summaries.R --sizes=1e6,1e7
Rscript bench/marks.R --sizes=1e6,1e7
Rscript bench/sources.R make /tmp/ggfast-bench   # 2.6 GB of Parquet files
Rscript bench/sources.R run /tmp/ggfast-bench
```
