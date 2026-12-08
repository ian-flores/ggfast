# ggfast

**ggplot2 layers for big data: lines and scatter plots of 10 million
rows in under half a second.**

A plot 1,600 pixels wide cannot show more than a few thousand distinct x
positions, but
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
still train scales, map positions and draw shapes for every row.
`ggfast` reduces the data to what the device can show first, in compiled
Rust code, and hands ggplot2 only what is left. Each layer is used like
the one it replaces:

| ggplot2 | ggfast |
|----|----|
| [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html) | [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) |
| [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html) | [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) |

A line with at most 16 rows per pixel of device width is drawn as it is.

## Usage

`ggfast` is not on CRAN. Install the development version from GitHub:

``` r

# install.packages("pak")
pak::pak("ian-flores/ggfast")

# or
# install.packages("remotes")
remotes::install_github("ian-flores/ggfast")
```

ggfast is compiled from source, so you need a Rust toolchain (`cargo`
and `rustc` \>= 1.80) on the `PATH`; install it from
<https://rustup.rs>. On Windows you also need Rtools and the GNU target:
`rustup target add x86_64-pc-windows-gnu`. The Rust dependencies are
vendored in the package, so the build itself does not download crates.

``` r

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
```

To use the fast layers in existing code without editing it, turn on the
switch for the session:

``` r

ggfast_enable()    # geom_line() and geom_point() above 100,000 rows now use the fast layers
ggplot(walk, aes(x, y)) + geom_line()
ggfast_disable()   # back to plain ggplot2
```

## How much faster

Seconds to draw 10 million rows to a 1600 x 1000 PNG on an Apple M1 Pro
laptop:

|                                       | ggplot2 | ggfast | times faster |
|---------------------------------------|--------:|-------:|-------------:|
| line                                  |  13.4 s | 0.18 s |          74x |
| scatter                               |  40.3 s | 0.33 s |         123x |
| scatter, coloured by a 3-level factor |         | 0.44 s |              |

For comparison, the scattermore package’s `geom_scattermore()` drew the
same scatter in 5.2 s. At 100 million rows
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
took 1.5 s and
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
1.1 s. The
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html)
give the method and more sizes.

## What changes in the picture

**Lines.**
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into a few buckets per pixel and keeps four rows of
each line in each bucket: the first, the last, the lowest and the
highest (M4 decimation). Every line keeps its exact x and y range. The
result is not pixel-identical to
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html):
in dense, noisy stretches the reduced line is slightly thinner and
lighter. Raise `multiplier` to keep more rows, or use
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
when the picture must match exactly.

**Scatter plots.**
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counts the points in each pixel and draws the counts as one image per
panel, with a `count` legend. Map `colour` to a discrete variable and
each pixel gets the mix of its groups’ colours, with a colour legend and
a `count` legend. Because each point becomes a count, `size`, `shape`,
`alpha` and continuous `colour` mappings are not supported.

Both layers rely on ggplot2 4.0 internals. If a future ggplot2 changes
them, the layers fall back to slower paths that still draw the right
plot, with one warning.

## Learn more

- [Get
  started](https://ian-flores.github.io/ggfast/articles/ggfast.html):
  lines, scatter plots, colour, facets and legends on worked examples
- [Benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html):
  full timings from 100,000 to 100 million rows, and how they were
  measured
- [How it
  works](https://ian-flores.github.io/ggfast/articles/how-it-works.html):
  the reduction, the count image, and the limits

License: MIT.
