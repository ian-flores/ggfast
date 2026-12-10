# ggfast

**ggplot2 layers for large data: do the per-row work in Rust, then
plot.**

A plot 1,600 pixels wide cannot show 10 million rows, yet ggplot2 trains
scales, maps positions and draws a shape for every one of them. `ggfast`
does that per-row work first, in compiled Rust code: it counts,
summarises or reduces the rows, or draws them straight into an image,
and hands ggplot2 only what is left. Each layer states what you get back
compared with the ggplot2 layer it replaces, and what was measured.

![Four plots of 10 million rows each, drawn with ggfast: a line, a
scatter plot coloured by a third variable, a hexagon heatmap and a
stacked area.](reference/figures/README-hero.png)

Four plots of 10 million rows each, drawn with the fast layers.

## Try it

`ggfast` is not on CRAN. On Windows and macOS, install a built package
from R-universe, with no Rust needed:

``` r

install.packages("ggfast", repos = c("https://ian-flores.r-universe.dev", "https://cloud.r-project.org"))
```

To build it from source instead you need a Rust toolchain (`cargo` and
`rustc` \>= 1.80, from <https://rustup.rs>); on Windows also Rtools and
`rustup target add x86_64-pc-windows-gnu`.

``` r

# install.packages("pak")
pak::pak("ian-flores/ggfast")
```

Add `_fast` to the layer:

``` r

library(ggplot2)
library(ggfast)

walk <- data.frame(x = 1:1e7, y = cumsum(rnorm(1e7)))
ggplot(walk, aes(x, y)) + geom_line()        # about 12 seconds
ggplot(walk, aes(x, y)) + geom_line_fast()   # under a second
```

A line as noisy as this one is drawn by default as an exact image of all
its rows; `geom_line_fast(raster = FALSE)` draws its reduced rows
instead, in about a fifth of a second.

Or leave your code, and the code of packages you use, as it is:

``` r

ggfast_enable()    # large geom_line(), geom_point(), ... now use ggfast
ggfast_disable()   # back to plain ggplot2
```

## What you get back

Every fast layer takes the arguments of the ggplot2 layer of the same
name without `_fast`. What it hands back is one of three kinds:

- **The same layer data.** Bins, counts, densities, boxplots, violins
  and summaries. ggplot2 receives a few stand-in rows, Rust counts or
  summarises every row, and ggplot2’s own stat builds the result. Counts
  and quantiles are identical; densities and means agree to rounding.
- **The same pixels, drawn as an image.** Noisy lines, dense paths,
  points with a size or alpha, segments, rects, tiles and bars. ggplot2
  builds the plot; each panel is then drawn as one image, every mark as
  ragg draws it. On ragg the pixels are identical, or differ by a few
  levels of 255 where translucent marks pile up.
- **A different picture, stated.** Smooth lines, ribbons and areas are
  drawn from the rows that keep every pixel column’s extremes, so edges
  differ in anti-aliased pixels. A plain scatter plot shows the number
  of points per pixel, with a `count` legend, instead of overlapping
  discs, and a numeric colour alone shows its mean per pixel.

## The layers

**Lines and paths.** Noisy lines and dense paths as exact images; the
rest from the rows that keep each pixel column’s extremes.

| layer | draws |
|----|----|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md), [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md) | a noisy line as an image; a smooth one from up to 4 rows per quarter pixel |
| [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md) | a dense path as an image; others from a row per quarter pixel moved |
| [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md), [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md) | both edges’ extremes per quarter pixel; stacks if groups share x |

**Points.**
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
draws one image per panel, one cell per device pixel.

| you map or set | each pixel shows |
|----|----|
| x and y only | the number of points |
| a discrete `colour` | the mix of its points’ colours |
| a numeric `colour` | the mean of that variable (`colour_fun` for others) |
| `size`, `alpha`, `shape`, `stroke` or `fill` | the points themselves, as ragg draws them |

**Bins and counts.** The same layer data; every row is counted in Rust.

| layer | gives |
|----|----|
| [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md), [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md) | the same bars and lines |
| [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md), [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md) | the same tiles and hexagons, without hexbin |
| [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md), [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md) | the same bars and sized points |

**Densities.** The same layer data to rounding; the passes over every
row run in Rust.

| layer | gives |
|----|----|
| [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md) | the same curves |
| [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md) | the same contour lines |
| [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md) | the same contour bands |

**Summaries.** The same layer data; each group is summarised from every
row in Rust.

| layer | gives |
|----|----|
| [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md) | the same boxes, whiskers and outliers |
| [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md) | the same violins, to rounding |
| [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md) | the same [`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html), `median`, `min`, `max` and the like |

**Small marks and bars.** ggplot2 builds the layer as usual; each panel
is drawn as one image.

| layer | gives |
|----|----|
| [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md), [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md), [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md) | the same pixels for opaque fills |
| [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md), [`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md), [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md) | the same strokes, within a few levels where they overlap |

## How much faster

Seconds to draw 10 million rows to a 1600 x 1000 PNG on a laptop. Each
time is the fastest of 5 to 20 runs, with the ggplot2 and ggfast runs
interleaved so that both saw the same background load. The two line rows
are the same random walk drawn as an exact image (`raster = NA`) and
from its reduced rows (`raster = FALSE`):

|                           | ggplot2 | ggfast | times faster |
|---------------------------|--------:|-------:|-------------:|
| line, exact image         |  12.0 s | 0.67 s |          18x |
| line, reduced rows        |  12.0 s | 0.19 s |          62x |
| scatter, counts per pixel |  41.5 s | 0.36 s |         116x |
| scatter, `alpha = 0.1`    |  38.6 s | 0.41 s |          94x |
| histogram                 |  1.62 s | 0.16 s |          10x |
| density                   |  1.68 s | 0.20 s |         8.2x |
| boxplot, 5 groups         |  3.85 s | 0.92 s |         4.2x |
| segments                  |  25.0 s | 5.28 s |         4.7x |

The gain is smallest where ggplot2’s own build, not the rows, takes the
time:
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
gains about 1.5x. The
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
cover every layer, from 100,000 to 100 million rows, and say how they
were measured.

## Data that does not fit in memory

Data can stay in DuckDB, another database or an Arrow dataset:

``` r

ggplot(ggfast_source(tbl(con, "trips")), aes(x, y)) + geom_point_fast()
```

reads only the columns the plot uses. Count images, bins, counts and
reduced lines read the source in batches, so their memory does not grow
with the rows; the other layers read the columns they need into memory,
with a message. See
[`?ggfast_source`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md).

## When ggplot2 draws it instead

What a layer cannot draw its own way, such as a point shape drawn as a
letter, it hands to the ggplot2 layer, with a message: the picture is
right, but no faster. Each help page lists its cases, and
[Internals](https://ian-flores.github.io/ggfast/articles/internals.html#compatibility-and-fallbacks)
collects them in one place.

## Learn more

- [Get
  started](https://ian-flores.github.io/ggfast/articles/ggfast.html):
  the families on worked examples, the switch, data sources, and how to
  tell when a layer falls back
- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html):
  the four ideas behind the layers, with a figure each, and the limits
- [Internals](https://ian-flores.github.io/ggfast/articles/internals.html):
  the exact rules of every layer, what each guarantees, and the
  fallbacks
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html):
  timings for every layer, and the conditions they were measured in

License: MIT. The code that draws lines, paths, points and marks as
images is ported from Anti-Grain Geometry; see `LICENSE.note`.
