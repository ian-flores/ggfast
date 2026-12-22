# ggfast

ggplot2 layers for data with millions of rows. Add `_fast` to a geom and
the work ggplot2 does for every row (counting, summarising, drawing) is
done in Rust before ggplot2 sees the data.

[![Watch the one-minute film: the same 10 million points drawn by
geom_point() in 41.5 seconds, as a solid blob, and by geom_point_fast()
in 0.36 seconds, as a spiral
galaxy](https://ian-flores.github.io/ggfast/ggfast-film.jpg)](https://ian-flores.github.io/ggfast/ggfast-film.mp4)

*One-minute film, with sound: what ggfast does while
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws one scatter plot.*

![Four plots of 10 million rows each, drawn with ggfast: a line, a
scatter plot coloured by a third variable, a hexagon heatmap and a
stacked area.](reference/figures/README-hero.png)

## Installation

ggfast isn’t on CRAN yet. Install it from
[R-universe](https://ian-flores.r-universe.dev/ggfast), which has
ready-built packages for Windows and macOS, so you don’t need Rust:

``` r

install.packages("ggfast", repos = c("https://ian-flores.r-universe.dev", "https://cloud.r-project.org"))
```

Building from source needs Rust (`rustc` \>= 1.80 from
<https://rustup.rs>; on Windows also Rtools and
`rustup target add x86_64-pc-windows-gnu`):

``` r

pak::pak("ian-flores/ggfast")
```

## Usage

``` r

library(ggplot2)
library(ggfast)

walk <- data.frame(x = 1:1e7, y = cumsum(rnorm(1e7)))
ggplot(walk, aes(x, y)) + geom_line()        # 12 seconds
ggplot(walk, aes(x, y)) + geom_line_fast()   # 0.7 seconds
```

The fast layers take the same arguments as the ggplot2 ones. To speed up
code you can’t or don’t want to edit, including code inside other
packages, call
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
and large ggplot2 layers switch to ggfast for the rest of the session.

Seconds to draw 10 million rows to a 1600 x 1000 PNG on an M1 Pro
laptop:

|  | ggplot2 | ggfast |
|----|---:|---:|
| [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html) | 12.0 | 0.67 |
| [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html) | 41.5 | 0.36 |
| `geom_point(alpha = 0.1)` | 38.6 | 0.41 |
| [`geom_histogram()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html) | 1.62 | 0.16 |
| [`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html), 5 groups | 3.85 | 0.92 |
| [`geom_segment()`](https://ggplot2.tidyverse.org/reference/geom_segment.html) | 25.0 | 5.28 |

A plain
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
colours each pixel by how many points land in it, which is a different
picture from overlapping dots. Set `size` or `alpha` and you get the
dots.

## Layers

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md),
  [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md),
  [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md),
  [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md),
  [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
- [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
  [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
  [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md),
  [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md),
  [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md),
  [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
- [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md),
  [`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md),
  [`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
- [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
  [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md),
  [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
- [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
  [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
  [`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)

[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
lets them read DuckDB, Arrow or Parquet data in batches without loading
it into R. If a layer gets something it can’t handle, it hands the plot
to the ggplot2 layer and tells you.

## More

- [Get
  started](https://ian-flores.github.io/ggfast/articles/ggfast.html)
- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html)
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
- [Internals](https://ian-flores.github.io/ggfast/articles/internals.html)

MIT licensed. The rasterizer is ported from Anti-Grain Geometry; see
`inst/COPYRIGHTS`.
