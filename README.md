# ggfast

<!-- badges: start -->
[![R-CMD-check](https://github.com/ian-flores/ggfast/actions/workflows/R-CMD-check.yaml/badge.svg)](https://github.com/ian-flores/ggfast/actions/workflows/R-CMD-check.yaml)
<!-- badges: end -->

**ggplot2 layers for big data: lines and scatter plots of 10 million rows in under half a second.**

<img src="man/figures/README-hero.png" alt="Four plots of 10 million rows each: a line, a scatter plot coloured by a third variable, a hexagon heatmap and a stacked area." width="100%" />

These four plots hold 10 million rows each. Together they took about three
seconds to draw on a laptop.

A plot 1,600 pixels wide cannot show more than a few thousand distinct x
positions, but `geom_line()` and `geom_point()` still train scales, map
positions and draw shapes for every row. `ggfast` reduces the data to what
the device can show first, in compiled Rust code, and hands ggplot2 only
what is left. Each layer is used like the one it replaces:

| ggplot2 | ggfast | what it keeps |
|---|---|---|
| `geom_line()` | `geom_line_fast()` | per x bucket: first, last, lowest and highest row |
| `geom_step()` | `geom_step_fast()` | the same rows, drawn as steps |
| `geom_ribbon()` | `geom_ribbon_fast()` | per x bucket: first, last and the extremes of `ymin` and `ymax` |
| `geom_area()` | `geom_area_fast()` | one area like a ribbon; stacks whose groups share their x values |
| `geom_path()` | `geom_path_fast()` | rows in data order; the drawn path stays within 0.35 px of the full one; a dense path (e.g. a random walk) is drawn as an image, as ragg draws it |
| `geom_point()` | `geom_point_fast()` | a count per pixel; with a numeric colour alone, the mean per pixel; with size or alpha set or mapped, the points themselves drawn per pixel, each in its own colour |
| `geom_histogram()` | `geom_histogram_fast()` | the same bars: bins as ggplot2 computes them, counted in Rust |
| `geom_freqpoly()` | `geom_freqpoly_fast()` | the same lines, binned as `geom_histogram_fast()` bins |
| `geom_bin_2d()` | `geom_bin_2d_fast()` | the same tiles, counted in Rust |
| `geom_hex()` | `geom_hex_fast()` | the same hexagons as with hexbin, counted in Rust (hexbin not needed) |

A line with at most 16 rows per pixel of device width is drawn as it is.

## Usage

`ggfast` is not on CRAN. Install the development version from GitHub:

```r
# install.packages("pak")
pak::pak("ian-flores/ggfast")

# or
# install.packages("remotes")
remotes::install_github("ian-flores/ggfast")
```

ggfast is compiled from source, so you need a Rust toolchain (`cargo` and
`rustc` >= 1.80) on the `PATH`; install it from <https://rustup.rs>. On
Windows you also need Rtools and the GNU target:
`rustup target add x86_64-pc-windows-gnu`. The Rust dependencies are
vendored in the package, so the build itself does not download crates.

```r
library(ggplot2)
library(ggfast)

n <- 1e7
walk <- data.frame(x = seq_len(n), y = cumsum(rnorm(n)))
ggplot(walk, aes(x, y)) + geom_line()        # before
ggplot(walk, aes(x, y)) + geom_line_fast()   # after

pts <- data.frame(x = rnorm(n), y = rnorm(n),
                  g = sample(c("a", "b", "c"), n, replace = TRUE))
ggplot(pts, aes(x, y)) + geom_point()        # before
ggplot(pts, aes(x, y)) + geom_point_fast()   # after
ggplot(pts, aes(x, y, colour = g)) + geom_point_fast()
ggplot(pts, aes(x, y)) + geom_point_fast(alpha = 0.05)   # the points themselves
```

To use the fast layers in existing code without editing it, turn on the
switch for the session:

```r
ggfast_enable()    # geom_line(), geom_point() and the rest above 100,000 rows now use the fast layers
ggplot(walk, aes(x, y)) + geom_line()
ggfast_disable()   # back to plain ggplot2
```

## How much faster

Seconds to draw 10 million rows to a 1600 x 1000 PNG on an Apple M1 Pro
laptop:

| | ggplot2 | ggfast | times faster |
|---|---:|---:|---:|
| line | 13.4 s | 0.18 s | 74x |
| scatter | 40.3 s | 0.33 s | 123x |
| scatter, coloured by a 3-level factor | | 0.44 s | |
| scatter, continuous colour (mean per pixel) | 43.8 s | 0.43 s | 102x |
| scatter, `alpha = 0.1` | 40.4 s | 0.48 s | 85x |
| scatter, `size = 3, alpha = 0.2` | 62.0 s | 0.55 s | 112x |

For comparison, the scattermore package's `geom_scattermore()` drew the
same scatter in 5.2 s. At 100 million rows `geom_line_fast()` took 1.5 s
and `geom_point_fast()` 1.1 s. The
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
give the method and more sizes.

## What changes in the picture

**Lines.** `geom_line_fast()` splits the x axis into a few buckets per
pixel and keeps four rows of each line in each bucket: the first, the
last, the lowest and the highest (M4 decimation). Every line keeps its
exact x and y range. The result is not pixel-identical to `geom_line()`:
in dense, noisy stretches the reduced line is slightly thinner and
lighter. Raise `multiplier` to keep more rows, or use `geom_line()` when
the picture must match exactly.

**Steps, ribbons, areas and paths.** `geom_step_fast()`,
`geom_ribbon_fast()` and `geom_area_fast()` keep, per bucket, the rows that
give every bucket the same vertical span as the full data, so they differ
from ggplot2 only in anti-aliased edge pixels (each help page gives the
measured difference). A stacked area is reduced only when every group has
the same x values; otherwise it is drawn in full, with a message.
`geom_path_fast()` drops rows that stay within a quarter pixel of the
last row it kept; when that would keep most rows, as on a random walk, it
draws the whole path into an image the way ragg draws it.

**Scatter plots.** `geom_point_fast()` draws one image per panel, and
what it shows depends on the call. By default it counts the points in
each pixel and draws the counts, with a `count` legend; map `colour` to a
discrete variable and each pixel gets the mix of its groups' colours,
with a colour legend and a `count` legend. Map `colour` to a numeric
variable and each pixel shows the mean of that variable over its points
(or the minimum, maximum or last row, with `colour_fun`), through the
plot's colour scale, with the same colourbar as `geom_point()`. This is a
different picture from `geom_point()`, which shows whichever point was
drawn last and covers several pixels per point. Set `size`, `alpha`,
`shape` (16, 19, 20 or `"."`) or `stroke`, or map `size` or `alpha`, and
the layer draws the points themselves the way ragg draws them, each in its
own colour, size and alpha, composited in data order, with
`geom_point()`'s legends: measured against `geom_point()`, no pixel inside
the panel differs by more than 14 of 255 levels (at most 10 at 1 million
rows). Mapped `shape`, `stroke` or `fill` and other shapes are drawn by
`geom_point()` itself, with a message.

**Histograms, 2D bins and hexagons.** `geom_histogram_fast()`,
`geom_freqpoly_fast()`, `geom_bin_2d_fast()` and `geom_hex_fast()` change
nothing in the picture: they give the same layer data as
`geom_histogram()`, `geom_freqpoly()`, `geom_bin_2d()` and `geom_hex()`, and count faster (9 to 14 times faster than ggplot2 at 10
million rows). Sums of non-integer weights can differ in the last digits.

The layers rely on ggplot2 4.0 internals. If a future ggplot2 changes
them, the layers fall back to slower paths that still draw the right
plot, with one warning.

## Learn more

* [Get started](https://ian-flores.github.io/ggfast/articles/ggfast.html): lines, scatter plots, colour, facets and legends on worked examples
* [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html): full timings from 100,000 to 100 million rows, and how they were measured
* [How it works](https://ian-flores.github.io/ggfast/articles/how-it-works.html): the reductions, the count image, and the limits

License: MIT.
