# ggfast

**ggplot2 layers for large data: reduce to what the device can show,
then plot.**

A plot 1,600 pixels wide cannot show 10 million rows, yet ggplot2 trains
scales, maps positions and draws a shape for every one of them. `ggfast`
reduces the data first, in compiled Rust code, to what the device can
show, and hands ggplot2 only what is left. You get the same picture, or
a difference that is stated and measured on each layer’s help page.

![Four plots of 10 million rows each, drawn with ggfast: a line, a
scatter plot coloured by a third variable, a hexagon heatmap and a
stacked area.](reference/figures/README-hero.png)

Four plots of 10 million rows each, drawn with the fast layers.

## Try it

`ggfast` is not on CRAN. It is compiled from source, so you need a Rust
toolchain (`cargo` and `rustc` \>= 1.80, from <https://rustup.rs>); on
Windows also Rtools and `rustup target add x86_64-pc-windows-gnu`.

``` r

# install.packages("pak")
pak::pak("ian-flores/ggfast")
```

Add `_fast` to the layer:

``` r

library(ggplot2)
library(ggfast)

walk <- data.frame(x = 1:1e7, y = cumsum(rnorm(1e7)))
ggplot(walk, aes(x, y)) + geom_line()        # 13 seconds
ggplot(walk, aes(x, y)) + geom_line_fast()   # under a fifth of a second
```

Or leave your code, and the code of packages you use, as it is:

``` r

ggfast_enable()    # large geom_line(), geom_point(), ... now use ggfast
ggfast_disable()   # back to plain ggplot2
```

## The layers

Each layer takes the arguments of the ggplot2 layer of the same name
without `_fast`, and a few of its own.

**Lines.** Per group and per bucket of a quarter pixel, the rows that
keep the line’s extremes.

| layer | keeps |
|----|----|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md), [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md) | the first, last, lowest and highest row; a noisy line is drawn as an image |
| [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md), [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md) | the same for both edges; stacks whose groups share their x values |
| [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md) | a row each time the path moves a quarter pixel; a dense path is drawn as an image |

**Points.**
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
draws one image per panel, one cell per device pixel.

| you map or set | each pixel shows |
|----|----|
| x and y, or a discrete `colour` | the number of points, or the mix of their colours |
| a numeric `colour` | the mean of that variable (`colour_fun` for others) |
| `size` or `alpha`, set or mapped | the points themselves, drawn as ragg draws them |

**Bins.** The same layer data as ggplot2; every row is counted in Rust.

| layer | gives |
|----|----|
| [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md), [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md) | the same bars and lines |
| [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md), [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md) | the same tiles and hexagons, without hexbin |
| [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md), [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md) | the same boxes, outliers and violins |
| [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md) | the same summaries for [`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html), `median`, `min`, `max` and the like; means to about 1e-12 |

**Densities.** The same layer data as ggplot2, up to rounding; the
passes over every row run in Rust.

| layer | gives |
|----|----|
| [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md) | the same curves (within 1e-9 of the largest value) |
| [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md), [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md) | the same contours, from [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html)’s exact sums |

## How much faster

Seconds to draw 10 million rows to a 1600 x 1000 PNG on a laptop:

|                        | ggplot2 | ggfast | times faster |
|------------------------|--------:|-------:|-------------:|
| line                   |  13.4 s | 0.18 s |          74x |
| scatter                |  40.3 s | 0.33 s |         123x |
| scatter, `alpha = 0.1` |  40.4 s | 0.48 s |          85x |
| histogram              |  1.83 s | 0.16 s |          11x |

The
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
cover every layer from 100,000 to 100 million rows, and how they were
measured.

## What changes in the picture

- **Lines, steps, ribbons, areas.** Every pixel column keeps its exact
  extremes. A line or step that is dense and noisy, where the reduced
  one would come out thinner and lighter, is drawn as an image of the
  full line instead, which on ragg is within one level of
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  for a line of one opaque colour. Ribbon and area edges differ in
  anti-aliased pixels.
- **Paths.** The reduced path stays within 0.35 px of the full one. A
  dense path is drawn as an image instead, which on ragg is within one
  level of
  [`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
  for a path of one opaque colour.
- **Scatter plots.** With nothing set you see counts per pixel, with a
  `count` legend, instead of overlapping discs. A numeric colour alone
  shows the mean per pixel, a different picture from
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html),
  which shows whichever point was drawn last. With `size` or `alpha`,
  dense translucent regions differ slightly from ragg, which rounds to 8
  bits after every point.
- **Histograms, 2D bins, hexagons, bars, counts.** Nothing changes; only
  sums of non-integer weights can differ in the last digits.
- **Densities.** Nothing visible changes; the values differ from
  ggplot2’s by rounding only (about 1e-14 of the largest value).

What a layer cannot draw this way, such as a point shape drawn as text,
it leaves to ggplot2, with a message. [How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.html)
lists every such case.

## Learn more

- [Get
  started](https://ian-flores.github.io/ggfast/articles/ggfast.html):
  every layer on a worked example, the switch, and how to tell when a
  layer falls back
- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html):
  the reductions, what each one guarantees, and the limits
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html):
  timings for every layer, and the conditions they were measured in

License: MIT. The code that draws dense paths as images is ported from
Anti-Grain Geometry; see `LICENSE.note`.
