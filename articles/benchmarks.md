# Benchmarks

All times are for drawing a whole plot of 10 million rows to a 1600 x
1000 PNG with
[`ragg::agg_png()`](https://ragg.r-lib.org/reference/agg_png.html):
building the plot, printing it and closing the device. Making the data
is not included.

| layer | data | ggplot2 | ggfast | times faster |
|:---|:---|---:|---:|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | random walk, as an image | 12.0 s | 0.67 s | 18x |
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | random walk, `raster = FALSE` | 12.0 s | 0.19 s | 62x |
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md) | sine wave | 10.5 s | 0.20 s | 52x |
| [`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md) | random walk | 35.3 s | 1.08 s | 33x |
| [`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md) | band around a random walk | 14.3 s | 0.27 s | 53x |
| [`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md) | one area | 14.9 s | 0.25 s | 60x |
| [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md) | smooth spiral | 12.6 s | 0.17 s | 73x |
| [`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md) | 2D random walk | 12.0 s | 0.71 s | 17x |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | counts per pixel | 41.5 s | 0.36 s | 116x |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | numeric colour | 40.7 s | 0.37 s | 111x |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | `alpha = 0.1` | 38.6 s | 0.41 s | 94x |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md) | `size = 3, alpha = 0.2` | 59.9 s | 0.54 s | 112x |
| [`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md) | 100 bins | 1.62 s | 0.16 s | 10x |
| [`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md) | 3 groups | 1.81 s | 0.20 s | 8.9x |
| [`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md) | 100 x 100 bins | 2.74 s | 0.21 s | 13x |
| [`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md) | 60 bins | 2.28 s | 0.20 s | 11x |
| [`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md) | 5 levels | 2.04 s | 0.13 s | 16x |
| [`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md) |  | 2.23 s | 0.21 s | 11x |
| [`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md) | one curve | 1.68 s | 0.20 s | 8.2x |
| [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md) | 5 groups | 3.85 s | 0.92 s | 4.2x |
| [`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md) | 200 groups | 4.06 s | 1.19 s | 3.4x |
| [`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md) | 5 groups | 2.85 s | 0.73 s | 3.9x |
| [`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md) | [`mean_se()`](https://ggplot2.tidyverse.org/reference/mean_se.html), 50 x values | 3.37 s | 0.51 s | 6.6x |
| [`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md) | one colour | 25.0 s | 5.28 s | 4.7x |
| [`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md) |  | 33.6 s | 5.13 s | 6.5x |
| [`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md) | small random rects | 11.3 s | 2.95 s | 3.8x |
| [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md) | square grid | 16.2 s | 10.7 s | 1.5x |

10 million rows: ggplot2 layer against the fast layer. {.table
style="width:100%;"}

The fast layers on their own at 100 million rows. ggplot2 was not run at
this size.

| layer | seconds |
|:---|---:|
| [`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md), random walk as an image | 5.34 s |
| `geom_line_fast(raster = FALSE)` | 0.78 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), counts | 0.63 s |
| [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md), 3 colours | 1.09 s |

100 million rows. {.table}

Reading a Parquet file of 100 million rows through
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
kept the process under 0.9 GB, against 1.7 to 4.2 GB for `collect()`
followed by the fast layer. It was 1.5 to 4.6 times slower, so only use
it when the data doesn’t fit.

## Method

Measured on an Apple M1 Pro laptop (10 cores, 16 GB) with R 4.5.2,
ggplot2 4.0.5, ragg 1.5.0, in December 2026. The laptop was doing other
work at the same time, so each layer was run several times, alternating
ggplot2 and ggfast, and the table shows the fastest run. Background load
only ever adds time, so the fastest run is the fairest one. Medians and
slowest runs are below.

Every timed layer, 100,000 to 100 million rows

| section | layer | rows | runs | fastest | median | slowest |
|:---|:---|:---|---:|---:|---:|---:|
| lines and scatter plots | geom_line() | 100,000 | 20 | 0.21 s | 0.26 s | 0.28 s |
| lines and scatter plots | geom_line(stat = “m4”) | 100,000 | 20 | 0.10 s | 0.10 s | 0.11 s |
| lines and scatter plots | M4 in Rust, then geom_line() | 100,000 | 20 | 0.09 s | 0.09 s | 0.09 s |
| lines and scatter plots | M4 in base R, then geom_line() | 100,000 | 20 | 0.10 s | 0.10 s | 0.10 s |
| lines and scatter plots | M4 in data.table, then geom_line() | 100,000 | 20 | 0.09 s | 0.10 s | 0.10 s |
| lines and scatter plots | geom_line_fast() | 100,000 | 20 | 0.10 s | 0.10 s | 0.10 s |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 100,000 | 20 | 0.11 s | 0.11 s | 0.12 s |
| lines and scatter plots | geom_point() | 100,000 | 20 | 0.49 s | 0.50 s | 0.51 s |
| lines and scatter plots | geom_scattermore() | 100,000 | 20 | 0.51 s | 0.53 s | 0.60 s |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 100,000 | 20 | 0.40 s | 0.41 s | 0.48 s |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 100,000 | 10 | 3.25 s | 3.49 s | 3.75 s |
| lines and scatter plots | geom_point_raster() | 100,000 | 20 | 0.17 s | 0.18 s | 0.24 s |
| lines and scatter plots | counts in Rust, then annotation_raster() | 100,000 | 20 | 0.16 s | 0.16 s | 0.17 s |
| lines and scatter plots | geom_point_fast() | 100,000 | 20 | 0.30 s | 0.31 s | 0.36 s |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 100,000 | 20 | 0.13 s | 0.14 s | 0.15 s |
| lines and scatter plots | geom_point_fast(), colour | 100,000 | 20 | 0.40 s | 0.41 s | 0.47 s |
| lines and scatter plots | geom_line() | 1 million | 15 | 1.51 s | 1.60 s | 1.70 s |
| lines and scatter plots | geom_line(stat = “m4”) | 1 million | 20 | 0.21 s | 0.22 s | 0.30 s |
| lines and scatter plots | M4 in Rust, then geom_line() | 1 million | 20 | 0.10 s | 0.10 s | 0.11 s |
| lines and scatter plots | M4 in base R, then geom_line() | 1 million | 20 | 0.20 s | 0.21 s | 0.22 s |
| lines and scatter plots | M4 in data.table, then geom_line() | 1 million | 20 | 0.13 s | 0.14 s | 0.15 s |
| lines and scatter plots | geom_line_fast() | 1 million | 20 | 0.16 s | 0.17 s | 0.18 s |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 1 million | 20 | 0.13 s | 0.13 s | 0.14 s |
| lines and scatter plots | geom_point() | 1 million | 10 | 4.24 s | 4.31 s | 4.37 s |
| lines and scatter plots | geom_scattermore() | 1 million | 15 | 1.03 s | 1.14 s | 1.25 s |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 1 million | 20 | 0.67 s | 0.70 s | 0.78 s |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 1 million | 10 | 4.10 s | 5.03 s | 5.19 s |
| lines and scatter plots | geom_point_raster() | 1 million | 20 | 0.45 s | 0.53 s | 0.61 s |
| lines and scatter plots | counts in Rust, then annotation_raster() | 1 million | 20 | 0.20 s | 0.22 s | 0.26 s |
| lines and scatter plots | geom_point_fast() | 1 million | 20 | 0.26 s | 0.28 s | 0.47 s |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s |
| lines and scatter plots | geom_point_fast(), colour | 1 million | 20 | 0.40 s | 0.41 s | 0.47 s |
| lines and scatter plots | geom_line() | 10 million | 5 | 13.0 s | 13.0 s | 13.3 s |
| lines and scatter plots | geom_line(stat = “m4”) | 10 million | 15 | 1.36 s | 1.48 s | 1.70 s |
| lines and scatter plots | M4 in Rust, then geom_line() | 10 million | 20 | 0.12 s | 0.13 s | 0.14 s |
| lines and scatter plots | M4 in base R, then geom_line() | 10 million | 15 | 1.17 s | 1.23 s | 1.31 s |
| lines and scatter plots | M4 in data.table, then geom_line() | 10 million | 20 | 0.42 s | 0.44 s | 0.48 s |
| lines and scatter plots | geom_line_fast() | 10 million | 20 | 0.63 s | 0.67 s | 0.72 s |
| lines and scatter plots | geom_line_fast(raster = FALSE) | 10 million | 20 | 0.19 s | 0.19 s | 0.20 s |
| lines and scatter plots | geom_point() | 10 million | 5 | 41.5 s | 41.6 s | 42.2 s |
| lines and scatter plots | geom_scattermore() | 10 million | 10 | 4.96 s | 5.10 s | 5.22 s |
| lines and scatter plots | geom_bin_2d(), 400 x 250 | 10 million | 10 | 3.45 s | 3.65 s | 3.77 s |
| lines and scatter plots | geom_bin_2d(), 1445 x 880 | 10 million | 10 | 8.22 s | 8.45 s | 9.18 s |
| lines and scatter plots | geom_point_raster() | 10 million | 10 | 2.83 s | 2.91 s | 2.94 s |
| lines and scatter plots | counts in Rust, then annotation_raster() | 10 million | 20 | 0.33 s | 0.34 s | 0.35 s |
| lines and scatter plots | geom_point_fast() | 10 million | 20 | 0.36 s | 0.37 s | 0.40 s |
| lines and scatter plots | geom_point_fast(bins = “estimate”) | 10 million | 20 | 0.25 s | 0.26 s | 0.27 s |
| lines and scatter plots | geom_point_fast(), colour | 10 million | 20 | 0.49 s | 0.51 s | 0.54 s |
| noisy lines | random walk, ggplot2 | 1 million | 15 | 1.21 s | 1.23 s | 1.35 s |
| noisy lines | random walk, M4 rows | 1 million | 20 | 0.13 s | 0.14 s | 0.14 s |
| noisy lines | random walk, image | 1 million | 20 | 0.16 s | 0.17 s | 0.17 s |
| noisy lines | random walk, ggfast | 1 million | 20 | 0.16 s | 0.17 s | 0.20 s |
| noisy lines | sine wave, ggplot2 | 1 million | 15 | 1.01 s | 1.03 s | 1.05 s |
| noisy lines | sine wave, M4 rows | 1 million | 20 | 0.10 s | 0.11 s | 0.11 s |
| noisy lines | sine wave, image | 1 million | 20 | 0.12 s | 0.12 s | 0.15 s |
| noisy lines | sine wave, ggfast | 1 million | 20 | 0.10 s | 0.11 s | 0.11 s |
| noisy lines | random walk, shuffled, M4 rows | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s |
| noisy lines | random walk, shuffled, image | 1 million | 20 | 0.23 s | 0.24 s | 0.25 s |
| noisy lines | random walk, shuffled, ggfast | 1 million | 20 | 0.26 s | 0.27 s | 0.28 s |
| noisy lines | random walk, step, ggplot2 | 1 million | 10 | 3.06 s | 3.11 s | 3.38 s |
| noisy lines | random walk, step, M4 rows | 1 million | 20 | 0.16 s | 0.17 s | 0.18 s |
| noisy lines | random walk, step, image | 1 million | 20 | 0.21 s | 0.21 s | 0.23 s |
| noisy lines | random walk, step, ggfast | 1 million | 20 | 0.21 s | 0.22 s | 0.24 s |
| noisy lines | random walk, ggplot2 | 10 million | 5 | 12.0 s | 12.8 s | 13.0 s |
| noisy lines | random walk, M4 rows | 10 million | 20 | 0.19 s | 0.20 s | 0.28 s |
| noisy lines | random walk, image | 10 million | 20 | 0.61 s | 0.68 s | 0.78 s |
| noisy lines | random walk, ggfast | 10 million | 20 | 0.67 s | 0.70 s | 0.81 s |
| noisy lines | sine wave, ggplot2 | 10 million | 5 | 10.5 s | 10.6 s | 10.8 s |
| noisy lines | sine wave, M4 rows | 10 million | 20 | 0.16 s | 0.17 s | 0.19 s |
| noisy lines | sine wave, image | 10 million | 20 | 0.39 s | 0.41 s | 0.51 s |
| noisy lines | sine wave, ggfast | 10 million | 20 | 0.20 s | 0.20 s | 0.21 s |
| noisy lines | random walk, shuffled, M4 rows | 10 million | 20 | 0.73 s | 0.74 s | 0.83 s |
| noisy lines | random walk, shuffled, image | 10 million | 15 | 1.59 s | 1.64 s | 1.73 s |
| noisy lines | random walk, shuffled, ggfast | 10 million | 10 | 1.88 s | 1.91 s | 1.99 s |
| noisy lines | random walk, step, ggplot2 | 10 million | 5 | 34.7 s | 35.1 s | 35.2 s |
| noisy lines | random walk, step, M4 rows | 10 million | 20 | 0.22 s | 0.22 s | 0.27 s |
| noisy lines | random walk, step, image | 10 million | 15 | 1.00 s | 1.07 s | 1.17 s |
| noisy lines | random walk, step, ggfast | 10 million | 15 | 1.04 s | 1.10 s | 1.15 s |
| steps, ribbons, areas, paths | step, ggfast | 1 million | 20 | 0.20 s | 0.20 s | 0.21 s |
| steps, ribbons, areas, paths | step, ggplot2 | 1 million | 10 | 2.95 s | 3.03 s | 3.09 s |
| steps, ribbons, areas, paths | ribbon, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.16 s |
| steps, ribbons, areas, paths | ribbon, ggplot2 | 1 million | 15 | 1.44 s | 1.49 s | 1.54 s |
| steps, ribbons, areas, paths | area, ggfast | 1 million | 20 | 0.14 s | 0.14 s | 0.14 s |
| steps, ribbons, areas, paths | area, ggplot2 | 1 million | 15 | 1.52 s | 1.56 s | 1.62 s |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggfast | 1 million | 15 | 1.23 s | 1.33 s | 1.50 s |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggplot2 | 1 million | 5 | 51.6 s | 109.3 s | 134.9 s |
| steps, ribbons, areas, paths | path, spiral, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s |
| steps, ribbons, areas, paths | path, spiral, ggplot2 | 1 million | 15 | 1.30 s | 1.34 s | 1.44 s |
| steps, ribbons, areas, paths | path, 2D random walk, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.17 s |
| steps, ribbons, areas, paths | path, 2D random walk, ggplot2 | 1 million | 15 | 1.28 s | 1.35 s | 1.42 s |
| steps, ribbons, areas, paths | step, ggfast | 10 million | 15 | 1.08 s | 1.11 s | 1.23 s |
| steps, ribbons, areas, paths | step, ggplot2 | 10 million | 5 | 35.3 s | 36.0 s | 36.9 s |
| steps, ribbons, areas, paths | ribbon, ggfast | 10 million | 20 | 0.27 s | 0.27 s | 0.32 s |
| steps, ribbons, areas, paths | ribbon, ggplot2 | 10 million | 5 | 14.3 s | 14.6 s | 14.8 s |
| steps, ribbons, areas, paths | area, ggfast | 10 million | 20 | 0.25 s | 0.25 s | 0.28 s |
| steps, ribbons, areas, paths | area, ggplot2 | 10 million | 5 | 14.9 s | 15.1 s | 15.5 s |
| steps, ribbons, areas, paths | stacked area, 4 groups, ggfast | 10 million | 10 | 1.84 s | 1.85 s | 1.93 s |
| steps, ribbons, areas, paths | path, spiral, ggfast | 10 million | 20 | 0.17 s | 0.18 s | 0.21 s |
| steps, ribbons, areas, paths | path, spiral, ggplot2 | 10 million | 5 | 12.6 s | 12.8 s | 12.9 s |
| steps, ribbons, areas, paths | path, 2D random walk, ggfast | 10 million | 20 | 0.71 s | 0.75 s | 0.80 s |
| steps, ribbons, areas, paths | path, 2D random walk, ggplot2 | 10 million | 5 | 12.0 s | 12.4 s | 12.7 s |
| dense paths | 2D random walk, ggplot2 | 1 million | 15 | 1.21 s | 1.24 s | 1.29 s |
| dense paths | 2D random walk, ggfast | 1 million | 20 | 0.16 s | 0.16 s | 0.17 s |
| dense paths | 2D random walk, ggfast, rows only | 1 million | 15 | 1.07 s | 1.08 s | 1.12 s |
| dense paths | spiral, ggplot2 | 1 million | 15 | 1.17 s | 1.17 s | 1.25 s |
| dense paths | spiral, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s |
| dense paths | spiral, ggfast, rows only | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s |
| dense paths | 2D random walk, ggfast | 10 million | 20 | 0.71 s | 0.74 s | 0.75 s |
| dense paths | 2D random walk, ggfast, rows only | 10 million | 10 | 5.42 s | 5.46 s | 5.51 s |
| dense paths | spiral, ggfast | 10 million | 20 | 0.17 s | 0.17 s | 0.17 s |
| dense paths | spiral, ggfast, rows only | 10 million | 20 | 0.17 s | 0.17 s | 0.17 s |
| numeric colour, alpha, size | numeric colour, ggfast | 1 million | 20 | 0.21 s | 0.21 s | 0.23 s |
| numeric colour, alpha, size | numeric colour, ggplot2 | 1 million | 10 | 4.19 s | 4.21 s | 4.26 s |
| numeric colour, alpha, size | alpha = 0.1, ggfast | 1 million | 20 | 0.17 s | 0.17 s | 0.18 s |
| numeric colour, alpha, size | alpha = 0.1, ggplot2 | 1 million | 10 | 3.95 s | 3.96 s | 4.02 s |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggfast | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggplot2 | 1 million | 10 | 6.08 s | 6.11 s | 6.17 s |
| numeric colour, alpha, size | numeric colour, ggfast | 10 million | 20 | 0.37 s | 0.37 s | 0.39 s |
| numeric colour, alpha, size | numeric colour, ggplot2 | 10 million | 5 | 40.7 s | 40.8 s | 40.9 s |
| numeric colour, alpha, size | alpha = 0.1, ggfast | 10 million | 20 | 0.41 s | 0.46 s | 0.49 s |
| numeric colour, alpha, size | alpha = 0.1, ggplot2 | 10 million | 5 | 38.6 s | 38.8 s | 38.9 s |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggfast | 10 million | 20 | 0.54 s | 0.58 s | 0.60 s |
| numeric colour, alpha, size | size = 3, alpha = 0.2, ggplot2 | 10 million | 5 | 59.9 s | 60.0 s | 60.2 s |
| shapes and coords | counts, coord_flip(), ggfast | 1 million | 20 | 0.31 s | 0.31 s | 0.36 s |
| shapes and coords | counts, coord_flip(), ggplot2 | 1 million | 10 | 3.89 s | 3.91 s | 3.99 s |
| shapes and coords | counts, coord_polar(), ggfast | 1 million | 20 | 0.30 s | 0.30 s | 0.35 s |
| shapes and coords | counts, coord_polar(), ggplot2 | 1 million | 10 | 3.90 s | 3.91 s | 3.96 s |
| shapes and coords | counts, coord_transform(), ggfast | 1 million | 20 | 0.39 s | 0.40 s | 0.45 s |
| shapes and coords | counts, coord_transform(), ggplot2 | 1 million | 10 | 3.95 s | 3.98 s | 4.01 s |
| shapes and coords | shape 4, ggfast | 1 million | 20 | 0.40 s | 0.42 s | 0.46 s |
| shapes and coords | shape 4, ggplot2 | 1 million | 10 | 3.27 s | 3.32 s | 3.35 s |
| shapes and coords | shape 21, ggfast | 1 million | 20 | 0.47 s | 0.53 s | 0.57 s |
| shapes and coords | shape 21, ggplot2 | 1 million | 10 | 4.01 s | 4.04 s | 4.11 s |
| shapes and coords | shape 21, coord_polar(), ggfast | 1 million | 20 | 0.52 s | 0.56 s | 0.60 s |
| shapes and coords | shape 21, coord_polar(), ggplot2 | 1 million | 10 | 4.00 s | 4.00 s | 4.06 s |
| shapes and coords | mapped shape, ggfast | 1 million | 20 | 0.27 s | 0.28 s | 0.29 s |
| shapes and coords | mapped shape, ggplot2 | 1 million | 10 | 2.30 s | 2.35 s | 2.37 s |
| shapes and coords | mapped fill, ggfast | 1 million | 20 | 0.62 s | 0.68 s | 0.71 s |
| shapes and coords | mapped fill, ggplot2 | 1 million | 10 | 4.17 s | 4.20 s | 4.23 s |
| shapes and coords | mapped stroke, ggfast | 1 million | 20 | 0.67 s | 0.71 s | 0.81 s |
| shapes and coords | mapped stroke, ggplot2 | 1 million | 10 | 3.96 s | 4.13 s | 4.26 s |
| shapes and coords | counts, coord_flip(), ggfast | 10 million | 20 | 0.32 s | 0.33 s | 0.33 s |
| shapes and coords | counts, coord_polar(), ggfast | 10 million | 20 | 0.72 s | 0.73 s | 0.80 s |
| shapes and coords | counts, coord_transform(), ggfast | 10 million | 15 | 1.06 s | 1.07 s | 1.13 s |
| shapes and coords | shape 4, ggfast | 10 million | 10 | 1.91 s | 2.13 s | 2.26 s |
| shapes and coords | shape 21, ggfast | 10 million | 10 | 2.80 s | 3.03 s | 3.53 s |
| shapes and coords | shape 21, coord_polar(), ggfast | 10 million | 10 | 3.58 s | 4.03 s | 4.85 s |
| shapes and coords | mapped shape, ggfast | 10 million | 15 | 1.25 s | 1.36 s | 1.39 s |
| shapes and coords | mapped fill, ggfast | 10 million | 10 | 5.22 s | 5.43 s | 5.77 s |
| shapes and coords | mapped stroke, ggfast | 10 million | 10 | 5.08 s | 5.48 s | 5.78 s |
| bins and counts | histogram, ggfast | 1 million | 20 | 0.09 s | 0.09 s | 0.09 s |
| bins and counts | histogram, ggplot2 | 1 million | 20 | 0.22 s | 0.23 s | 0.28 s |
| bins and counts | histogram, 3 stacked groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.12 s |
| bins and counts | histogram, 3 stacked groups, ggplot2 | 1 million | 20 | 0.27 s | 0.27 s | 0.33 s |
| bins and counts | frequency polygon, 3 groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.12 s |
| bins and counts | frequency polygon, 3 groups, ggplot2 | 1 million | 20 | 0.27 s | 0.27 s | 0.33 s |
| bins and counts | 2D bins, ggfast | 1 million | 20 | 0.12 s | 0.12 s | 0.12 s |
| bins and counts | 2D bins, ggplot2 | 1 million | 20 | 0.37 s | 0.37 s | 0.43 s |
| bins and counts | hexagons, ggfast | 1 million | 20 | 0.12 s | 0.12 s | 0.13 s |
| bins and counts | hexagons, ggplot2 | 1 million | 20 | 0.31 s | 0.32 s | 0.37 s |
| bins and counts | bars, 5 levels, ggfast | 1 million | 20 | 0.09 s | 0.09 s | 0.10 s |
| bins and counts | bars, 5 levels, ggplot2 | 1 million | 20 | 0.25 s | 0.25 s | 0.25 s |
| bins and counts | bars, 5 levels dodged by 3 groups, ggfast | 1 million | 20 | 0.11 s | 0.12 s | 0.13 s |
| bins and counts | bars, 5 levels dodged by 3 groups, ggplot2 | 1 million | 20 | 0.33 s | 0.34 s | 0.35 s |
| bins and counts | bars, rounded numeric x, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.14 s |
| bins and counts | bars, rounded numeric x, ggplot2 | 1 million | 20 | 0.25 s | 0.25 s | 0.30 s |
| bins and counts | geom_count(), ggfast | 1 million | 20 | 0.17 s | 0.18 s | 0.18 s |
| bins and counts | geom_count(), ggplot2 | 1 million | 20 | 0.34 s | 0.35 s | 0.41 s |
| bins and counts | histogram, ggfast | 10 million | 20 | 0.16 s | 0.16 s | 0.17 s |
| bins and counts | histogram, ggplot2 | 10 million | 15 | 1.62 s | 1.65 s | 1.72 s |
| bins and counts | histogram, 3 stacked groups, ggfast | 10 million | 20 | 0.21 s | 0.22 s | 0.37 s |
| bins and counts | histogram, 3 stacked groups, ggplot2 | 10 million | 15 | 1.82 s | 1.88 s | 2.71 s |
| bins and counts | frequency polygon, 3 groups, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.26 s |
| bins and counts | frequency polygon, 3 groups, ggplot2 | 10 million | 15 | 1.81 s | 1.83 s | 2.16 s |
| bins and counts | 2D bins, ggfast | 10 million | 20 | 0.21 s | 0.21 s | 0.23 s |
| bins and counts | 2D bins, ggplot2 | 10 million | 10 | 2.74 s | 2.82 s | 3.11 s |
| bins and counts | hexagons, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.23 s |
| bins and counts | hexagons, ggplot2 | 10 million | 10 | 2.28 s | 2.30 s | 2.42 s |
| bins and counts | bars, 5 levels, ggfast | 10 million | 20 | 0.13 s | 0.14 s | 0.17 s |
| bins and counts | bars, 5 levels, ggplot2 | 10 million | 10 | 2.04 s | 2.06 s | 2.12 s |
| bins and counts | bars, 5 levels dodged by 3 groups, ggfast | 10 million | 20 | 0.19 s | 0.23 s | 0.28 s |
| bins and counts | bars, 5 levels dodged by 3 groups, ggplot2 | 10 million | 10 | 2.68 s | 2.93 s | 3.25 s |
| bins and counts | bars, rounded numeric x, ggfast | 10 million | 20 | 0.15 s | 0.15 s | 0.16 s |
| bins and counts | bars, rounded numeric x, ggplot2 | 10 million | 15 | 1.60 s | 1.63 s | 1.71 s |
| bins and counts | geom_count(), ggfast | 10 million | 20 | 0.21 s | 0.21 s | 0.22 s |
| bins and counts | geom_count(), ggplot2 | 10 million | 10 | 2.23 s | 2.28 s | 2.35 s |
| densities | density, ggfast | 1 million | 20 | 0.09 s | 0.10 s | 0.10 s |
| densities | density, ggplot2 | 1 million | 20 | 0.23 s | 0.23 s | 0.28 s |
| densities | density, 3 stacked groups, ggfast | 1 million | 20 | 0.15 s | 0.15 s | 0.20 s |
| densities | density, 3 stacked groups, ggplot2 | 1 million | 20 | 0.29 s | 0.30 s | 0.30 s |
| densities | 2D density contours, ggfast | 1 million | 20 | 0.36 s | 0.37 s | 0.38 s |
| densities | 2D density contours, ggplot2 | 1 million | 10 | 3.81 s | 3.84 s | 3.87 s |
| densities | 2D density bands, ggfast | 1 million | 20 | 0.39 s | 0.40 s | 0.42 s |
| densities | 2D density bands, ggplot2 | 1 million | 10 | 3.81 s | 3.85 s | 3.91 s |
| densities | density, ggfast | 10 million | 20 | 0.20 s | 0.21 s | 0.21 s |
| densities | density, ggplot2 | 10 million | 15 | 1.68 s | 1.69 s | 1.77 s |
| densities | density, 3 stacked groups, ggfast | 10 million | 20 | 0.31 s | 0.31 s | 0.31 s |
| densities | density, 3 stacked groups, ggplot2 | 10 million | 15 | 1.87 s | 1.88 s | 1.94 s |
| densities | 2D density contours, ggfast | 10 million | 15 | 1.47 s | 1.48 s | 1.72 s |
| densities | 2D density bands, ggfast | 10 million | 15 | 1.49 s | 1.51 s | 1.53 s |
| summaries | boxplot, 5 groups, ggfast | 1 million | 20 | 0.18 s | 0.18 s | 0.18 s |
| summaries | boxplot, 5 groups, ggplot2 | 1 million | 20 | 0.44 s | 0.44 s | 0.49 s |
| summaries | boxplot, 200 groups, ggfast | 1 million | 20 | 0.88 s | 0.90 s | 0.95 s |
| summaries | boxplot, 200 groups, ggplot2 | 1 million | 15 | 1.17 s | 1.18 s | 1.23 s |
| summaries | violin, 5 groups, ggfast | 1 million | 20 | 0.17 s | 0.17 s | 0.17 s |
| summaries | violin, 5 groups, ggplot2 | 1 million | 20 | 0.35 s | 0.35 s | 0.41 s |
| summaries | stat_summary(), 50 x values, ggfast | 1 million | 20 | 0.13 s | 0.13 s | 0.13 s |
| summaries | stat_summary(), 50 x values, ggplot2 | 1 million | 20 | 0.38 s | 0.39 s | 0.44 s |
| summaries | boxplot, 5 groups, ggfast | 10 million | 20 | 0.92 s | 0.93 s | 0.94 s |
| summaries | boxplot, 5 groups, ggplot2 | 10 million | 10 | 3.85 s | 3.87 s | 3.90 s |
| summaries | boxplot, 200 groups, ggfast | 10 million | 15 | 1.19 s | 1.20 s | 1.26 s |
| summaries | boxplot, 200 groups, ggplot2 | 10 million | 10 | 4.06 s | 4.13 s | 4.23 s |
| summaries | violin, 5 groups, ggfast | 10 million | 20 | 0.73 s | 0.75 s | 0.78 s |
| summaries | violin, 5 groups, ggplot2 | 10 million | 10 | 2.85 s | 2.87 s | 2.94 s |
| summaries | stat_summary(), 50 x values, ggfast | 10 million | 20 | 0.51 s | 0.52 s | 0.54 s |
| summaries | stat_summary(), 50 x values, ggplot2 | 10 million | 10 | 3.37 s | 3.44 s | 3.46 s |
| small marks | segments, ggfast | 1 million | 20 | 0.62 s | 0.67 s | 0.71 s |
| small marks | segments, ggplot2 | 1 million | 10 | 2.61 s | 2.65 s | 2.71 s |
| small marks | segments, 3 colours, alpha 0.5, ggfast | 1 million | 20 | 0.75 s | 0.81 s | 0.85 s |
| small marks | segments, 3 colours, alpha 0.5, ggplot2 | 1 million | 10 | 2.70 s | 2.74 s | 2.80 s |
| small marks | rug, ggfast | 1 million | 20 | 0.65 s | 0.69 s | 0.74 s |
| small marks | rug, ggplot2 | 1 million | 10 | 3.36 s | 3.43 s | 3.53 s |
| small marks | rects, ggfast | 1 million | 20 | 0.48 s | 0.51 s | 0.54 s |
| small marks | rects, ggplot2 | 1 million | 15 | 1.33 s | 1.35 s | 1.40 s |
| small marks | tiles, ggfast | 1 million | 15 | 1.24 s | 1.29 s | 1.38 s |
| small marks | tiles, ggplot2 | 1 million | 10 | 2.01 s | 2.05 s | 2.10 s |
| small marks | stacked bars, ggfast | 1 million | 15 | 1.05 s | 1.13 s | 1.31 s |
| small marks | stacked bars, ggplot2 | 1 million | 5 | 16.6 s | 16.7 s | 17.1 s |
| small marks | segments, ggfast | 10 million | 10 | 5.28 s | 5.38 s | 5.60 s |
| small marks | segments, ggplot2 | 10 million | 5 | 25.0 s | 25.1 s | 25.2 s |
| small marks | segments, 3 colours, alpha 0.5, ggfast | 10 million | 10 | 5.76 s | 5.87 s | 6.03 s |
| small marks | segments, 3 colours, alpha 0.5, ggplot2 | 10 million | 5 | 24.8 s | 25.0 s | 25.1 s |
| small marks | rug, ggfast | 10 million | 10 | 5.13 s | 5.16 s | 5.21 s |
| small marks | rug, ggplot2 | 10 million | 5 | 33.6 s | 33.8 s | 34.0 s |
| small marks | rects, ggfast | 10 million | 10 | 2.95 s | 3.04 s | 3.16 s |
| small marks | rects, ggplot2 | 10 million | 5 | 11.3 s | 11.4 s | 11.5 s |
| small marks | tiles, ggfast | 10 million | 5 | 10.7 s | 10.7 s | 11.1 s |
| small marks | tiles, ggplot2 | 10 million | 5 | 16.2 s | 16.3 s | 16.4 s |
| small marks | stacked bars, ggfast | 10 million | 5 | 10.3 s | 10.7 s | 10.8 s |
| 100 million rows | geom_line_fast(), random walk as an image | 100 million | 10 | 5.34 s | 5.80 s | 5.99 s |
| 100 million rows | geom_line_fast(raster = FALSE) | 100 million | 20 | 0.78 s | 0.79 s | 1.18 s |
| 100 million rows | geom_point_fast(), counts | 100 million | 20 | 0.63 s | 0.65 s | 0.71 s |
| 100 million rows | geom_point_fast(), 3 colours | 100 million | 15 | 1.09 s | 1.11 s | 1.12 s |
| DuckDB and Arrow | points, duckdb, collect(), ggplot2 | 10 million | 5 | 56.6 s | 56.8 s | 57.1 s |
| DuckDB and Arrow | histogram, duckdb, collect(), ggplot2 | 10 million | 10 | 2.69 s | 2.74 s | 2.77 s |
| DuckDB and Arrow | bars, duckdb, collect(), ggplot2 | 10 million | 10 | 2.70 s | 2.72 s | 2.77 s |
| DuckDB and Arrow | points, duckdb, collect(), ggfast | 10 million | 15 | 1.23 s | 1.25 s | 1.31 s |
| DuckDB and Arrow | points, arrow, collect(), ggfast | 10 million | 15 | 1.20 s | 1.23 s | 1.29 s |
| DuckDB and Arrow | histogram, duckdb, collect(), ggfast | 10 million | 15 | 1.10 s | 1.11 s | 1.18 s |
| DuckDB and Arrow | histogram, arrow, collect(), ggfast | 10 million | 15 | 1.05 s | 1.06 s | 1.10 s |
| DuckDB and Arrow | bars, duckdb, collect(), ggfast | 10 million | 20 | 0.99 s | 1.00 s | 1.06 s |
| DuckDB and Arrow | line, duckdb, collect(), ggfast | 10 million | 15 | 1.05 s | 1.05 s | 1.09 s |
| DuckDB and Arrow | points, duckdb, ggfast_source() | 10 million | 15 | 1.75 s | 1.76 s | 1.83 s |
| DuckDB and Arrow | points, arrow, ggfast_source() | 10 million | 15 | 1.79 s | 1.81 s | 1.88 s |
| DuckDB and Arrow | histogram, duckdb, ggfast_source() | 10 million | 15 | 1.22 s | 1.23 s | 1.28 s |
| DuckDB and Arrow | histogram, arrow, ggfast_source() | 10 million | 15 | 1.25 s | 1.26 s | 1.33 s |
| DuckDB and Arrow | bars, duckdb, ggfast_source() | 10 million | 15 | 1.04 s | 1.05 s | 1.11 s |
| DuckDB and Arrow | line, duckdb, ggfast_source() | 10 million | 15 | 1.83 s | 1.83 s | 1.92 s |
| DuckDB and Arrow | points, duckdb, collect(), ggfast | 100 million | 10 | 1.86 s | 1.88 s | 2.08 s |
| DuckDB and Arrow | points, arrow, collect(), ggfast | 100 million | 10 | 2.52 s | 2.67 s | 2.94 s |
| DuckDB and Arrow | histogram, duckdb, collect(), ggfast | 100 million | 10 | 2.06 s | 2.10 s | 2.13 s |
| DuckDB and Arrow | histogram, arrow, collect(), ggfast | 100 million | 10 | 2.06 s | 2.08 s | 2.17 s |
| DuckDB and Arrow | bars, duckdb, collect(), ggfast | 100 million | 15 | 1.35 s | 1.37 s | 1.45 s |
| DuckDB and Arrow | line, duckdb, collect(), ggfast | 100 million | 15 | 1.94 s | 1.97 s | 2.06 s |
| DuckDB and Arrow | points, duckdb, ggfast_source() | 100 million | 10 | 6.19 s | 6.22 s | 6.27 s |
| DuckDB and Arrow | points, arrow, ggfast_source() | 100 million | 10 | 7.28 s | 7.42 s | 7.63 s |
| DuckDB and Arrow | histogram, duckdb, ggfast_source() | 100 million | 10 | 3.30 s | 3.31 s | 3.37 s |
| DuckDB and Arrow | histogram, arrow, ggfast_source() | 100 million | 10 | 4.27 s | 4.29 s | 4.35 s |
| DuckDB and Arrow | bars, duckdb, ggfast_source() | 100 million | 10 | 2.00 s | 2.02 s | 2.09 s |
| DuckDB and Arrow | line, duckdb, ggfast_source() | 100 million | 10 | 8.84 s | 8.87 s | 8.95 s |

## Running them yourself

The scripts and raw results are in
[`bench/`](https://github.com/ian-flores/ggfast/tree/main/bench).
Install the package, then run these from the source directory, one at a
time:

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
