# ggfast

Rust-backed ggplot2 layers for plotting big data. Instead of drawing
every row, they reduce the data to what the screen can show *before*
ggplot2 does its own per-row work (scale training, position mapping,
drawing):

- [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  keeps, per x bucket (a few buckets per pixel), the first, last,
  minimum-y and maximum-y rows of each group (M4 decimation).
- [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  bins points into one count raster per panel, at one bin per device
  pixel, and gives a normal `count` legend (fill scale). A discrete
  `colour` mapping blends per-colour counts, with a colour legend and a
  `count` (alpha) legend.

Status: experimental (spike turned package). Not on CRAN.

## Installation

ggfast is not on CRAN. Install the development version from GitHub:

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

## Examples

``` r

library(ggplot2)
library(ggfast)

n <- 1e7
walk <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
ggplot(walk, aes(x, y)) + geom_line_fast()

pts <- data.frame(x = rnorm(n), y = rnorm(n), g = sample(c("a", "b"), n, TRUE))
ggplot(pts, aes(x, y)) + geom_point_fast() +
  scale_fill_viridis_c(transform = "log10")
ggplot(pts, aes(x, y, colour = g)) + geom_point_fast()
```

## Caveats

- **Not pixel-identical to
  [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).**
  Every group’s x and y range and every bucket’s extremes are kept
  exactly, but with ggplot2’s anti-aliased ~1 px strokes the decimated
  line is slightly thinner and lighter in dense, noisy stretches. Raise
  `multiplier` (default 4) to trade speed for fidelity; see
  [`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
  for measurements.
- **Uses ggplot2 internals.** The layers hook into ggplot2 4.0’s layer
  setup (a class ggplot2 documents as not intended for extension). All
  internal access is in one file, checked once per session and by canary
  tests. If ggplot2 changes, the layers fall back to slower but correct
  paths (`geom_line(stat = "m4")`, a draw-time raster) with one warning.

## Benchmark

Measured 2026-12-07 on an Apple M1 Pro (16 GB), ragg PNG 1600 x 1000,
median of 3 renders (seconds; build + gtable + draw). The machine was
not idle: a Docker VM and other background work (Spotlight indexing,
builds and tests from other projects) were running, swap was nearly
full, and the 1-minute load average was 7.5-7.8 during the run. Source:
`bench/results/bench_plots_20261207-132758.csv`.

| rows | [`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html) | [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html) | scattermore | [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) |
|---:|---:|---:|---:|---:|---:|
| 1e5 | 0.218 | 0.112 | 0.512 | 0.477 | 0.245 |
| 1e6 | 1.264 | 0.136 | 4.183 | 0.874 | 0.242 |
| 1e7 | 13.448 | 0.181 | 40.306 (1 run) | 5.200 | 0.328 |

Colour mode,
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
with a 3-level factor colour: 0.437 s at 1e7 rows. With a 5-level colour
column at 1e7 rows (5 renders each,
`bench/results/char_colour_20261207-141153.csv`), a character column
took 0.559 s and a factor 0.535 s (median).

At 1e8 rows (same machine and date, 3 separate runs, single render per
run, load 7.8-9.3 at start; `bench/results/bench_1e8_rep{1,2,3}.csv`),
median (min-max):
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
1.48 s (0.93-1.56),
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
1.12 s (0.94-3.53), with factor colour 2.30 s (1.70-4.40). The third run
overlapped a parallel compile from another project, which accounts for
the high maxima. Generating the data took longer than plotting.

To re-run (from the package root, after `R CMD INSTALL .`):

``` sh
Rscript bench/bench.R --sizes=1e5,1e6,1e7 --big= --split=1e6,1e7 --kernels=1e6,1e7 --out=bench/results
sh bench/run_1e8.sh 1e8   # 1e8 rows with a memory watchdog; needs ~4 GB free
```
