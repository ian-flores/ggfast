# Internals

These notes are for contributors and for readers who want the exact
rules each layer follows; for the ideas behind the package, read [How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.md)
first.

The layers do their per-row work in Rust in one of three ways, and leave
the rest to ggplot2:

- **Reduce the rows** to those that decide the picture, and hand ggplot2
  only those (lines, steps, ribbons, areas, paths).
- **Count or summarise every row** in Rust and let ggplot2’s own stat
  finish from the counts (bins, counts, densities, boxplots, violins,
  summaries).
- **Draw every row into one image per panel**, as ragg would draw it
  (noisy lines, dense paths, points, segments, rects, tiles and bars).

[How it
works](https://ian-flores.github.io/ggfast/articles/how-it-works.md)
splits the third in two: drawing marks into an image, and counting
points per pixel for scatter plots.

The sections below take each mechanism in that order, with what it
guarantees and where it stops. Then come data read in batches, how
scales and legends stay ggplot2’s, the checks and fallbacks, threads,
and every limit in one list.

## Before ggplot2 sees the data

All three mechanisms start in the same place. The fast layers hook into
ggplot2’s layer setup, which runs before any scale is trained. There
they evaluate the position, group and facet variables on the raw data,
in Rust, and replace the layer’s data with a small data frame.
Everything after that is ordinary ggplot2: scales, guides, themes and
facets work on the small data as they would on the full data.

What ggplot2 receives depends on the layer:

| layer | ggplot2 receives |
|----|----|
| line, step | first, last, lowest and highest row per bucket |
| ribbon, area | first, last and the extremes of both edges per bucket |
| stacked area | the same x positions for every group, from the extremes of every band boundary |
| path | a row each time the path has moved a quarter pixel |
| bins, bars, counts, densities | a few stand-in rows per group and panel; every row is counted in Rust |
| boxplot, violin, summary | a few stand-in rows per group and panel; each group is summarised from every row in Rust |
| scatter, noisy line, dense path | a few rows for the scales and legends; the picture is drawn as an image |
| segments, rects, tiles, bars | every row, as usual; only the drawing changes |

## Reducing rows

### Lines: M4

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into equal buckets and keeps four rows of each line in
each bucket: the first, the last, the one with the lowest y and the one
with the highest y. This is M4 decimation (Jugel et al., *M4: A
Visualization-Oriented Time Series Data Aggregation*, VLDB 2014).

A layer that reduces before ggplot2 needs to know the size of a pixel.
The line family takes it from the device size: by default 4 buckets per
pixel of device width (`multiplier = 4`), or 2,000 pixels when no device
is open. Data with at most 4 rows per bucket, 16 per pixel, is drawn as
it is.

Below, 2,000 noisy points split into 25 buckets.
[`m4_indices()`](https://ian-flores.github.io/ggfast/reference/m4_indices.md)
runs the kernel directly and returns the rows to keep. The light line is
all the data; the dots are the rows M4 keeps, and the dark line is drawn
through them only.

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

The first and last rows join each bucket to the next, and the lowest and
highest rows keep its vertical extent. **Guarantee:** every line keeps
its exact x and y range, and every bucket its exact extremes. Lines are
split into groups the way ggplot2 splits them (every discrete aesthetic,
plus `group`, within each facet panel), and each group is reduced on its
own. Buckets are equal in the scale’s transformed space, so a log scale
gets buckets of equal width on screen.

**What is not guaranteed** is the rendered image. M4 is exact for lines
one pixel wide without anti-aliasing. ggplot2 draws anti-aliased lines,
and in a dense, noisy stretch the ink in a pixel also comes from the
many segments M4 drops. There the reduced line is slightly thinner and
lighter. On a million-row random walk with the default `multiplier = 4`,
61 percent of pixel columns had their top and bottom ink within one
pixel of the full drawing; with `multiplier = 64` it was 94 percent, at
400,000 rows instead of 30,000.
[`?geom_line_fast`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
has the full table.

So a noisy line is drawn by default not from its M4 rows but as an image
of the full line ([below](#noisy-lines-and-dense-paths)). The test: a
line is noisy when its rows travel up and down more than its M4 rows do,
by more than 0.05 device pixels per pixel column. A smooth line has no
such excess and keeps its M4 rows, which differ from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
in 0.16 percent of the pixels, by at most 2 levels.

### Steps

A step holds each value until the next row, then jumps. In one pixel
column it covers a single unbroken vertical span: from the lowest to the
highest value it takes there, including the value it brings in from the
left and the one it carries out to the right. With the default
`direction = "hv"` the value brought in is the last row of the bucket
before; with `"vh"` the value carried out is the first row of the next
bucket; with `"mid"` the jumps sit halfway between rows. M4 keeps every
bucket’s first, last, lowest and highest row, so it keeps all of these.

[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
therefore keeps the M4 rows and draws them with
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html),
or, for a noisy step, draws the full step as an image as
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
does. **Guarantee:** every bucket spans exactly the same values and
joins its neighbours at the same place. Only inside a bucket, a quarter
of a pixel wide by default, does the reduced step hold its values over
different stretches. The tests check this bucket by bucket for all three
directions.

![A noisy step function of 2,000 rows drawn light, with the step through
the rows M4 keeps from 25 buckets drawn dark on top. Within every bucket
the dark step reaches the same lowest and highest values as the light
one and joins the next bucket at the same
height.](internals_files/figure-html/step-1.png)

### Ribbons and areas

The filled part of a ribbon in one pixel column is also one unbroken
span, from the lowest `ymin` to the highest `ymax` in that column. So
[`geom_ribbon_fast()`](https://ian-flores.github.io/ggfast/reference/geom_ribbon_fast.md)
keeps, per bucket, the first and last row and the rows with the lowest
and highest `ymin` and the lowest and highest `ymax`: up to six rows.
**Guarantee:** the fill spans the same range in every bucket, and each
edge, drawn as an outline, keeps what a line keeps. An area is a ribbon
from 0, so a single
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
keeps the first, last, lowest and highest row. Ribbons and areas are
always drawn from these rows, never as an image.

Stacked areas need more care.
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
first aligns the groups with
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html),
which interpolates every group at every other group’s x values, and then
adds them up at each x with
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html).
The boundary between two bands is a running sum over the groups.
Reducing each group on its own and stacking afterwards would add values
from different x positions, and the stack would come out wrong.

So the layer reduces a stack only when every group in a panel has the
same x values, each once, all y values are finite and they have one
sign: a long table of several series over one time axis. It then
computes every running sum, in the order
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
stacks the groups, and keeps for every group the same x positions: per
bucket the first and the last, and the positions where any running sum
is lowest or highest. Every band boundary keeps its extremes as a line
does, and
[`stat_align()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
has nothing to interpolate. Any other stack, and
[`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
is drawn in full, as
[`geom_area()`](https://ggplot2.tidyverse.org/reference/geom_ribbon.html)
draws it, with a message that says why.

ggplot2 stacks one x position at a time, which is slow when there are
tens of thousands of them, as there are even after the reduction. After
a reduced stack,
[`geom_area_fast()`](https://ian-flores.github.io/ggfast/reference/geom_area_fast.md)
therefore also replaces
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
with a vectorised version that computes the same numbers. It is compared
with
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html)
on a small stack once per session and not used if the two disagree.

### Paths

[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
connects rows in data order, and x can go back and forth, so buckets
along x do not describe a path.
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
walks each group in order with a small square, a quarter of a pixel
across each way by default, centred on the last row it kept. Rows inside
the square are dropped; the first row outside it is kept and becomes the
new centre. The last row before a break and at the end of the path is
always kept.

Every dropped stretch stays within the square of the row before it, and
the segment that replaces it starts at that row and ends at the first
row outside. **Guarantee:** every point of the reduced path is within
the square’s diagonal of the full path, and the other way round: 0.35
pixels by default.

The number of rows kept depends on the length of the path, about four
per pixel it travels. A finely sampled path shrinks a lot. A path whose
rows are a pixel or more apart, such as a random walk in two dimensions,
keeps nearly all of them; those paths are drawn as images, described
[below](#noisy-lines-and-dense-paths).

## Counting in Rust, finishing in ggplot2

The binned, count, density and summary layers do not change what is
drawn: they give the same layer data as the ggplot2 layers. What they
save is ggplot2’s per-row work before its stat runs: evaluating the
aesthetics, transforming and mapping every value, and splitting the data
by group. At 10 million rows that is most of the time such a plot takes;
ggplot2’s own counting is a smaller part. Each layer works in two steps.

**Before ggplot2 sees the data**, the layer evaluates the positions,
applies the scale’s transformation and splits the rows into cells: one
per combination of group, discrete aesthetics and facet panel. The
positions of all rows are kept on the side. ggplot2 gets a few stand-in
rows per cell: the rows with the cell’s lowest and highest positions, so
every scale is trained on the same range and the same levels; every row
with a missing or infinite position, so ggplot2 removes and reports the
same rows; and, with weights, the first row whose weight differs from
the cell’s first, so ggplot2 warns about a dropped weight exactly when
it would.

**When the stat runs**, the scales are trained. The stat is ggplot2’s
own, with only its compute step replaced: the step that touches every
row runs in Rust on the stored positions, in parallel, and ggplot2’s own
code builds the output columns from the result.

### Histograms, 2D bins and hexagons

[`geom_histogram_fast()`](https://ian-flores.github.io/ggfast/reference/geom_histogram_fast.md),
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md),
[`geom_bin_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bin_2d_fast.md)
and
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
use
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html),
[`stat_bin_2d()`](https://ggplot2.tidyverse.org/reference/geom_bin_2d.html)
or
[`stat_bin_hex()`](https://ggplot2.tidyverse.org/reference/geom_hex.html).
The stat computes the breaks with the same arithmetic as ggplot2,
including the small fuzz ggplot2 adds to every break, counts the stored
positions in Rust, and builds the same columns from the counts with the
same R expressions as ggplot2 (`count`, `density`, `ncount`, `ndensity`,
`width`, …). A frequency polygon is the histogram’s stat drawn as a
line, so
[`geom_freqpoly_fast()`](https://ian-flores.github.io/ggfast/reference/geom_freqpoly_fast.md)
uses the same stat. From there on it is ordinary ggplot2: stacking,
dodging, scales, legends and the stock geoms.

Hexagons come from the hexbin package in ggplot2.
[`geom_hex_fast()`](https://ian-flores.github.io/ggfast/reference/geom_hex_fast.md)
computes hexbin’s lattice in R and assigns rows to hexagons in Rust with
the same arithmetic as hexbin’s Fortran code, including its
single-precision constants. Which of two hexagons gets a point on their
common edge depends on whether the compiler fuses a multiply and an add;
the layer does what the compilers usually do on each platform (fused on
arm64, not on x86).

**Guarantee:** the same layer data as ggplot2, with one exception: sums
of non-integer weights are added in a different order (and ggplot2 adds
in extended precision on x86), so they can differ in the last digits.
Counts and integer weights are exact. How this is checked is under
[Compatibility and fallbacks](#compatibility-and-fallbacks).

### Bars and counts

[`geom_bar_fast()`](https://ian-flores.github.io/ggfast/reference/geom_bar_fast.md)
and
[`geom_count_fast()`](https://ian-flores.github.io/ggfast/reference/geom_count_fast.md)
use the same two steps without bins. Before ggplot2 sees the data, the
layer counts the rows (or sums their weights) in Rust per cell and
distinct position (x for bars, x and y for
[`geom_count()`](https://ggplot2.tidyverse.org/reference/geom_count.html)),
and ggplot2 gets one stand-in row for each, plus the rows with missing
or infinite positions and, with weights, the first row per position
whose weight differs. Those rows hold every distinct value, so the
scales and the bar width
([`resolution()`](https://ggplot2.tidyverse.org/reference/resolution.html))
come out the same. The stat is ggplot2’s
[`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
or
[`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html),
run on the stand-in rows with their weights replaced by the counts they
stand for.
[`stat_count()`](https://ggplot2.tidyverse.org/reference/geom_bar.html)
and
[`stat_sum()`](https://ggplot2.tidyverse.org/reference/geom_count.html)
are already vectorised, so the gain comes almost entirely from handing
ggplot2 one row per bar or location. The guarantee is the same as for
the binned layers.

### Densities

[`geom_density_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_fast.md)
makes its stand-in rows as the binned layers do, so the scales train on
the same range. Its stat then runs the steps of
[`stats::density()`](https://rdrr.io/r/stats/density.html) that
[`stat_density()`](https://ggplot2.tidyverse.org/reference/geom_density.html)
calls: the bandwidth rule (the variance and quartiles for `"nrd0"` and
`"nrd"` are computed in Rust; the other rules are R’s own functions on a
copy of the values), the weights, the linear binning of every row onto
the 2n grid (R’s BinDist, in Rust), and then, in R, the same FFT
convolution with the kernel, interpolation to the `n` output points and
reflection at `bounds`.
[`geom_density_2d_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
and
[`geom_density_2d_filled_fast()`](https://ian-flores.github.io/ggfast/reference/geom_density_2d_fast.md)
compute [`MASS::kde2d()`](https://rdrr.io/pkg/MASS/man/kde2d.html)’s
sums, the Gaussian kernel of every row at every grid point, in Rust,
skipping grid points where R’s
[`dnorm()`](https://rdrr.io/r/stats/Normal.html) is exactly zero and
without kde2d’s two matrices of grid points by rows, and hand the grid
to ggplot2’s contour code.

**Guarantee:** the layer data equals ggplot2’s up to rounding: within
1e-9 of each numeric column’s largest value, checked by the tests and by
the probe at the start of each session. The terms are the same; they are
added in a different order, which changes the last bits (about 1e-14 of
the largest value, measured at up to 10 million rows).

### Boxplots, violins and summaries

[`geom_boxplot_fast()`](https://ian-flores.github.io/ggfast/reference/geom_boxplot_fast.md),
[`geom_violin_fast()`](https://ian-flores.github.io/ggfast/reference/geom_violin_fast.md)
and
[`stat_summary_fast()`](https://ian-flores.github.io/ggfast/reference/stat_summary_fast.md)
split the rows into cells (group, discrete aesthetics and positions,
facet panel), and ggplot2 gets per cell the first row and the rows with
the lowest and highest values of each continuous position (boxplots,
violins), or one row per distinct x (summaries), plus every row with a
missing or infinite value. These keep the scales, the groups, ggplot2’s
choice of orientation and the box widths as they are for the full data.

When the stat runs, the layer computes every group in one pass in Rust,
in parallel across groups. For a boxplot: the quantiles that
`quantile(type = 7)` gives, by selecting the order statistics and
combining them with the same arithmetic, the outliers in data order, the
whisker ends and the count. For a violin: the group’s values, whose
density is computed by
[`stat_ydensity()`](https://ggplot2.tidyverse.org/reference/geom_violin.html)‘s
steps with the density layers’ code (BinDist in Rust). For
[`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html):
counts, minima, maxima, order statistics for medians and quantiles, and
sums for means and variances, added with compensated summation.
ggplot2’s own stat code then builds the output from these, so the
columns are the same.

**Guarantee:** boxplots, medians, quantiles, minima, maxima and counts
are identical to ggplot2’s. Means, sums and variances are sums of
doubles, added in another way than R adds them (R uses extended
precision on x86), and agree to about 1e-12 relative. Violins have the
density layers’ guarantee (within 1e-9 of each column’s largest value).
Weights, `quantile.type` other than 7, and summaries with your own
functions are left to ggplot2.

Boxplots still draw every outlier, as
[`geom_boxplot()`](https://ggplot2.tidyverse.org/reference/geom_boxplot.html)
does. With many groups and heavy tails that drawing, which the fast
layer does not change, is most of the time: 200 boxes of a million rows
gained 1.3x in the benchmarks.

## Drawing every row into one image

Where the picture needs every row, the layers keep the rows on the layer
and, when ggplot2 draws the panel, draw them into one image the size of
the panel, in Rust. The drawing code is a port to Rust of parts of
Anti-Grain Geometry (AGG) 2.4 by Maxim Shemanarev, the graphics library
ragg draws with, credited in `DESCRIPTION` and `LICENSE.note`: the
outline of a stroke with its joins and caps, and the coverage arithmetic
that fills it. So an image has the pixels ragg would give, up to how
overlapping marks are composited: ragg rounds every pixel to 8 bits
after each mark, the image composites in floating point. Other devices
draw with their own anti-aliasing, so there an image is close to their
drawing, not the same; on vector devices (pdf, svg) it is an image.

### Noisy lines and dense paths

A path that keeps nearly all of its rows gains little from the
reduction. When the reduction would keep more than one row per 16 device
pixels and more than one row in 16,
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
keeps every row on the layer instead and, when the panel is drawn,
strokes the path into an image as ragg strokes a polyline: the same
outline, round joins and caps, coverage and clipping to the panel.

[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
and
[`geom_step_fast()`](https://ian-flores.github.io/ggfast/reference/geom_step_fast.md)
draw a noisy line the same way, with the rows of each group sorted along
the line as
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
sort them; a step’s stair corners are made while the image is drawn, as
`stairstep()` makes them.

**Measured:** on ragg, for a path of one opaque colour, the image is
[`geom_path()`](https://ggplot2.tidyverse.org/reference/geom_path.html)’s
pixel for pixel, except that a pixel covered exactly half by pure black
is stored with red 1, as R cannot store black at alpha 128 in an image
(on a million-row random walk, 0.005 percent of pixels, one level each).
On a random walk of 1e6 and 1e7 rows the line image differed from
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
and
[`geom_step()`](https://ggplot2.tidyverse.org/reference/geom_path.html)
in at most 0.003 percent of the pixels, by one level, against 0.5 to 1.7
percent, by up to 255 levels, for the M4 rows. Where pieces or groups
overlap with `alpha` below 1 or in different colours, the layer
composites in floating point rather than 8 bits per piece, within 3
levels of 255.

The image strokes every row, so it is slower than the M4 rows (0.67 s
against 0.19 s for a line of 10 million rows) but still about 18 times
faster than
[`geom_line()`](https://ggplot2.tidyverse.org/reference/geom_path.html).
`raster` chooses: `NA` draws a noisy line or a dense path as an image,
`TRUE` always when it can, `FALSE` never. Its default comes from the
option `ggfast.raster`, which
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
also reads.

The image needs a solid line, round joins, no arrow, the identity
position and a colour, alpha and line width that are constant within
each group. Otherwise the reduced rows are drawn, with a message.

### Scatter plots

A scatter plot has no axis to bucket along, and a million discs drawn on
top of each other show little but their outline.
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
therefore does not hand points to ggplot2 at all. It gives ggplot2 a
short table: the rows holding the x and y extremes, so the axes cover
the data, and whatever rows the legends need. Each panel is then drawn
as one image with one cell per device pixel. What a cell holds depends
on the call.

**Counts per pixel.** With only x and y mapped, the layer counts the
points in each cell. The short table gets one row for each distinct
count, so that the `fill` scale learns the range of counts and builds a
`count` legend. The grid of counts is kept on the layer and drawn
through the fill scale.

With a discrete `colour` mapping, each cell keeps one count per level
(up to 64 levels). The cell’s colour is the count-weighted mix of the
level colours, mixed in linear light so that two colours do not average
to a muddy dark (`blend = "srgb"` mixes the stored values instead). The
cell’s total count sets its opacity through an `alpha` scale, which
gives the second, `count`, legend.

**A numeric colour: a summary per pixel.** With `colour` mapped to a
numeric variable there is nothing to count: the picture should show the
variable. The layer gives ggplot2 the rows holding the x and y extremes
and the smallest and largest colour value, so the colour scale trains on
the same range as with
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
and draws the same colourbar. When the panel is drawn, the layer takes
per pixel the mean of the colour values of its points, in Rust, and maps
the means through the plot’s trained colour scale.

The mean is a different picture from
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)’s.
There many points share a pixel and the one drawn last covers the rest,
so the colour depends on the order of the rows. The mean uses every
point and does not change when the rows are shuffled. `colour_fun`
chooses the minimum, the maximum, or `"last"`, the value of the last
row, which is what overplotting shows.

Two more choices decide the picture. The summary is taken in the scale’s
transformed space, where ggplot2 does its own computing: on a log10
scale the mean colour is that of the geometric mean. Missing values, and
values the scale’s `oob` censors, do not enter the summary; a pixel
holding only missing values gets `na.value`. And a point counts in one
pixel only, while
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
draws a disc a few pixels across, so the image is that of
`geom_point(shape = ".")`, which `colour_fun = "last"` reproduces pixel
for pixel at 72 dpi.

**The points themselves.** With `size`, `alpha`, `shape` or `stroke`
set, or `size`, `alpha`, `shape`, `stroke` or `fill` mapped, the layer
draws the points themselves into the image, the way ragg draws them.
ragg draws a circle as a polygon, with 4 to 64 vertices depending on the
radius, fills it, then strokes its outline with round joins, compositing
fill and stroke separately; the stroke is why translucent points have a
slightly darker rim. The layer computes the exact area of the filled
polygon and of the stroke inside each pixel, for 32 by 32 positions of
the centre within a pixel (16 by 16 for points over 24 px in radius),
and stamps those tables for every point. Shapes 16, 19 (the default), 20
and `"."` are drawn this way.

Every other shape from 0 to 25, and every point when `shape`, `stroke`
or `fill` is mapped, is drawn the way R’s graphics engine hands a symbol
to ragg: as the rectangles, circles, polygons and lines it is made of,
each filled and then stroked, each pass composited on its own. The
passes go through the same AGG port as the line images, so their
coverage is ragg’s, and inside the panel a point differs from
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
by at most 2 of 255 levels, from the compositing. This costs about 2
microseconds per point on one thread, several times the tables’ cost;
mapped fills and strokes are the slowest point case.

A numeric colour, a mapped `size` and a mapped `alpha` are mapped
through the plot’s trained scales, once per row, and every point is
drawn in its own colour, size and alpha. A panel with at most 16
distinct sizes gets one table per size; with more, each point is
rasterised on its own at its exact centre and radius.

Points are composited in data order with source-over, in floating point.
For one colour that is the closed form `1 - prod(1 - alpha * coverage)`.
For several colours the order is kept too, by drawing horizontal bands
of the image in parallel, each band going through its points in data
order. ragg instead rounds every pixel to 8 bits after each point, which
makes dense translucent regions stop short of their exact value: 200
points with `alpha = 0.01` reach 213 of 255 levels of ink in ragg, 231
here, 231.1 in theory. **Measured** against
[`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html)
drawn by ragg at 72, 150 and 300 dpi: no pixel inside the panel differed
by more than 14 of 255 levels, and the total ink of isolated points by
at most 0.11 percent. Pixels on the panel’s edge can differ more,
because ragg clips each point there separately and the image is clipped
once.

**Measuring the panel.** For one cell per pixel the layer has to know
where each panel will fall on the device, after the axes, legends,
titles and facet strips take their share. For counts (`bins = "panel"`,
the default) this has to be known when the plot is built, because the
count legend depends on the counts. The layer lays out a tiny copy of
the plot off-screen, on a device of the same kind and size: an in-memory
ragg device for ragg, the same cairo device writing to no file for png,
svg and cairo_pdf on cairo, an off-screen Quartz device for Quartz, and
`pdf(NULL)` for anything else. The copy has the same theme, scales,
facets and legend, with large layers replaced by a sample of their rows.
This costs about 50 milliseconds per layout, plus about 35 for each
extra panel. The count legend’s width depends on the labels of its
range, so when the counts at the measured size change the labels, the
copy is laid out again, at most three times.

When the panel is drawn, the layer reads its pixels again. If they are
not the ones measured, because the plot is drawn at another size or the
device laid out text differently than the copy, it bins the panel’s rows
again for the drawn pixels. The legend stays the one from the build;
cells with more points than its maximum get the maximum’s colour.
`bins = "estimate"` skips the measurement and uses about 90 percent of
the device size divided by the facet layout; `bins = c(w, h)` sets the
grid yourself. The other modes, a numeric colour and drawn points, read
the panel’s pixels only when it is drawn, so they need no copy.

With
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
the counts are binned with the data’s y across and x up, on the same
pixel grid. On a non-linear coord, such as
[`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html),
[`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
or
[`coord_radial()`](https://ggplot2.tidyverse.org/reference/coord_radial.html),
each point is first sent through the coord’s
[`transform()`](https://rdrr.io/r/base/transform.html), with the panel’s
parameters taken from the measurement, and counted in the device pixel
it lands in; the drawn modes do the same when the panel is drawn. The
counts are binned again if the panel’s parameters at drawing differ from
the measured ones.

### Segments, rugs, rects, tiles and bars

For these marks the cost at millions of rows is drawing: ggplot2 hands
the device one segment or rect per row.
[`geom_segment_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_spoke_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rug_fast()`](https://ian-flores.github.io/ggfast/reference/geom_segment_fast.md),
[`geom_rect_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md),
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
and
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
keep ggplot2’s whole build (stat, position, scales, legend) and replace
only the geom’s drawing: the panel gets one image, drawn in Rust when
the panel’s place on the device is known.

A rect without a border is what ragg rounds to whole pixels before
filling it (its `snap_rect` option, on by default), so each rect covers
whole pixels except where the panel edge cuts it; the image does the
same rounding and clipping, with AGG’s rounding of the partly covered
edge pixels. A segment or rug stroke is stroked like the line images
above (the same outline code), one stroke at a time, composited in data
order. A rug of one colour groups the strokes that have the same outline
in AGG’s subpixel grid and composites each outline as often as it
occurs.

**Measured** (2026-12-08, ragg, 1e6 and 1e7 rows): tiles, stacked bars
and opaque random rects gave identical PNGs. Strokes differ where they
overlap, because ragg composites each stroke in 8 bits and the image in
floating point: segments of one colour at most 2 levels of 255, three
colours with `alpha = 0.5` at most 8 levels; a dense rug up to 21 levels
in 0.09 percent of the pixels, where many partly covered strokes pile up
(ragg’s 8-bit compositing stops short of the full colour there).
[`geom_col_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
stacks with a vectorised copy of
[`position_stack()`](https://ggplot2.tidyverse.org/reference/position_stack.html),
checked against it once per session (C18 in `R/compat-ggplot2.R`); the
grobs the stock geoms make are checked against what the images draw in
the same way (C19).

Where ggplot2’s own build, not the drawing, is most of the time, the
gain is small:
[`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
gained about 1.5x in the benchmarks.
[`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
has no fast layer: it is already one image, and most of its time is
ggplot2’s build.

Not drawn as images, with a message: arrows, dashed lines, rect borders,
pattern fills, `outside = TRUE` rugs, non-linear coords and
`clip = "off"`.

## Reading DuckDB and Arrow data in batches

A
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
reaches the layer’s setup instead of a data frame. The layer reads only
the columns its aesthetics and facets refer to, in batches of a million
rows by default, and evaluates the aesthetics on each batch in R. That
is only correct when an aesthetic’s value for a row depends on that row
alone, so the batch-wise path is taken only for column names, constants
and elementwise functions; `aes(x - mean(x))` reads all rows first.
Groups and facet panels found in different batches get one numbering
through a dictionary of the key values seen so far.

The mechanisms above are merged across batches as follows:

- Counts per pixel
  ([`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)):
  a first pass finds each panel’s range and the rows holding its
  extremes; each count grid is then binned batch by batch and the counts
  added. Measuring the panel and binning again at draw time each read
  the source once more.
- Histograms, 2D bins and hexagons: a first pass makes the stand-in rows
  per batch, and the stand-in rows of their union are those of the whole
  data, so ggplot2 trains the same scales. The stat then asks for the
  counts of every group; one more pass computes them all, adding counts
  and weight sums across batches.
- Bars and counts: one pass; each batch’s stand-in rows carry the sum of
  their key’s weights, and the sums add.
- Lines and steps with `raster = FALSE`: the M4 rows of the data are the
  M4 rows of the union of each batch’s M4 rows, once every batch uses
  the same bucket edges (from a first pass) and sees every row with a
  missing or infinite value (which ends a run in its bucket).

Counts are identical to those of the collected data, and weighted sums
equal to rounding. The noisy-line test of `raster = NA`, the other line
family layers, densities, summaries and the point modes that draw every
point need all rows, so they read the needed columns into a data frame,
with a message. A plain `ggplot(tbl(con, "table"))` without
[`ggfast_source()`](https://ian-flores.github.io/ggfast/reference/ggfast_source.md)
is ggplot2’s own behaviour: it collects the table first.

Reading in batches bounds the memory, not the time: the source is read
two or more times per plot, where `collect()` reads it once, so with the
data already in memory `collect()` and the fast layer is faster (see the
[benchmarks](https://ian-flores.github.io/ggfast/articles/benchmarks.html#data-in-duckdb-and-arrow)).

## Legends and scales stay ggplot2’s

The scales and legends are ggplot2’s own. The only scale a layer adds is
the `alpha` scale behind the `count` legend of a discrete colour, and
only when you have not added one yourself. Whatever the layers hand
ggplot2 is chosen so that the scales train on the values they would
train on with the full data: the rows with each group’s extremes for the
line family, stand-in rows with each cell’s extremes for the counting
layers, and for scatter plots the extremes of each position and colour
plus one row per distinct count. The images are then drawn through the
scales ggplot2 trained, using each scale’s own `map()`, so limits,
`oob`, transformations, binned scales, `na.value` and anything you add
with `scale_*()` act as they do on the ggplot2 layers. Facets, free
scales,
[`coord_cartesian()`](https://ggplot2.tidyverse.org/reference/coord_cartesian.html)
limits,
[`coord_flip()`](https://ggplot2.tidyverse.org/reference/coord_flip.html)
and, for scatter plots, non-linear coords work the same way.

## Compatibility and fallbacks

Reducing data before scale training uses parts of ggplot2 4.0 that it
documents as not meant for extension. All such access is in one file,
checked once per session and by tests that fail if ggplot2 changes. If
the check fails,
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
falls back to `geom_line(stat = "m4")`,
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
to
[`geom_point_raster()`](https://ian-flores.github.io/ggfast/reference/geom_point_raster.md)
and the other layers to their ggplot2 layer. These give the right
picture more slowly (and without the count legend), with one warning per
session.

The binned layers check themselves at every build. The stat asks
ggplot2’s own
[`stat_bin()`](https://ggplot2.tidyverse.org/reference/geom_histogram.html)
for the bins of the two ends of the scale range and compares every bin
centre and width with its own; if one differs, ggplot2’s code bins that
group, with a message. It also checks that every stand-in row reaches it
with the value the reduction computed for it, and stops with an error if
not. Once per session, the layer data of a few small plots is compared
with ggplot2’s; if they differ, the fast layers are the ggplot2 layers.

Below are the cases each layer does not handle its own way. In all of
them the layer draws the full data, so the picture is right but no
faster, and except where noted it says so in a message.

- **Non-linear coords.** With
  [`coord_polar()`](https://ggplot2.tidyverse.org/reference/coord_radial.html)
  or
  [`coord_transform()`](https://ggplot2.tidyverse.org/reference/coord_transform.html)
  the line family draws the full data, and segments, rugs, rects, tiles
  and bars are drawn by their ggplot2 layer.
  [`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
  counts there only with `bins = "panel"`; other `bins` are drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
- **Stacked areas** whose groups do not share their x values, have
  missing values or both signs, and
  [`position_fill()`](https://ggplot2.tidyverse.org/reference/position_stack.html).
- **Lines, steps and paths drawn as images** need what is listed above;
  otherwise the reduced rows are drawn.
- **Scatter aesthetics.** Shapes drawn as text (`shape = "a"`, set, from
  a shape scale or from the theme), a mapped `stroke` that is not
  numeric, sizes, alphas, fills or colours that are neither numeric nor
  discrete (such as dates), and more than 64 levels of a colour with
  size or alpha set, or of a mapped shape or fill, are drawn by
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
- **Binned layers** with scale limits
  ([`xlim()`](https://ggplot2.tidyverse.org/reference/lims.html)),
  function-valued `bins`, `binwidth` or `breaks`, a continuous `fill`
  and a few other cases are not reduced before the stat, but still
  counted in Rust. Groups with infinite (or, for 2D bins and hexagons,
  missing) weights are binned by ggplot2’s own code, with a message.
- **Boxplots and violins** with weights, boxplots with `quantile.type`
  other than 7, and either with position scale limits, a scale
  `na.value`, a binned position scale and a few other cases are computed
  by ggplot2’s code, with a message.
- **Summaries** with your own function, a formula or other `fun.args`
  are computed by
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  without a message;
  [`mean_sdl()`](https://ggplot2.tidyverse.org/reference/hmisc.html),
  [`mean_cl_normal()`](https://ggplot2.tidyverse.org/reference/hmisc.html)
  and
  [`median_hilow()`](https://ggplot2.tidyverse.org/reference/hmisc.html)
  need the Hmisc package, as in ggplot2, and without it are left to
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  too. A weight, a continuous aesthetic other than x and y, or position
  scale limits leave the layer to
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  with a message.
- **Segments, rugs, rects, tiles and bars** with arrows, dashed lines,
  rect borders, pattern fills, `outside = TRUE` rugs or `clip = "off"`
  are drawn by their ggplot2 layer.

[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md)
registers a method of ggplot2’s
[`update_ggplot()`](https://ggplot2.tidyverse.org/reference/update_ggplot.html),
the function `+` calls to add a layer to a plot; no ggplot2 function is
replaced. It wraps only plain layers, and a wrapped layer that is at or
below its row threshold, or turns out not to be reducible, is drawn by
ggplot2 without a message. Lines, steps and paths it switches are drawn
as images under the same conditions as the fast layers, with the
`raster` given to
[`ggfast_enable()`](https://ian-flores.github.io/ggfast/reference/ggfast_enable.md).

## Threads

The counting kernels, the point and mark drawing and the sort used for
unsorted lines run on a pool of threads.
[`ggfast_threads()`](https://ian-flores.github.io/ggfast/reference/ggfast_threads.md)
reports and sets its size. The default is the option `ggfast.threads` if
set, else the environment variable `OMP_THREAD_LIMIT`, else 2 under
CRAN-style checks, else all cores.

## Limits

Each of these is described above; they are collected here.

- **Not pixel-identical.** Ribbons, areas, reduced paths and smooth
  lines and steps drawn from their M4 rows differ from the ggplot2
  layers in anti-aliased pixels. Noisy lines and steps, where the M4
  rows would differ most, are drawn as images, which costs time: 0.67 s
  against 0.19 s for the M4 rows of a 10-million-row random walk.
  Ribbons and areas are never drawn as images. Each layer’s help page
  gives what was measured.
- **Stacked areas** are reduced only when the groups share their x
  values and have one sign.
- **A plain scatter plot** shows counts per pixel, not discs.
- **A numeric colour alone** shows the mean per pixel (`colour_fun`),
  which differs from
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
- **Dense translucent points** come out slightly different from ragg’s
  8-bit compositing, and so do overlapping strokes of segments and rugs
  (up to 21 levels of 255 in the densest rug measured).
- **Images are ragg’s pixels.** Line and path images match ragg pixel
  for pixel for one opaque colour, rect images for opaque fills. Other
  devices get an image close to their own drawing, and vector devices
  (pdf, svg) get an image.
- **Point shapes drawn as text** fall back to
  [`geom_point()`](https://ggplot2.tidyverse.org/reference/geom_point.html).
  Mapped fills and strokes are the slowest point case.
- **Weights.** Sums of non-integer weights in the binned and count
  layers can differ from ggplot2’s in the last digits. Weighted boxplots
  and violins are computed by ggplot2’s code.
- **Summaries with your own functions** are computed by
  [`stat_summary()`](https://ggplot2.tidyverse.org/reference/stat_summary.html);
  [`stat_summary_bin()`](https://ggplot2.tidyverse.org/reference/stat_summary.html)
  has no fast layer.
- **Small gains.**
  [`geom_tile_fast()`](https://ian-flores.github.io/ggfast/reference/geom_rect_fast.md)
  gains about 1.5x, as ggplot2’s build is most of its time;
  [`geom_raster()`](https://ggplot2.tidyverse.org/reference/geom_tile.html)
  has no fast layer. Boxplots with many groups and outliers gain little
  at a million rows (1.3x for 200 groups).
- **Data sources** are read in batches only for count images, bins,
  counts and lines with `raster = FALSE`; everything else reads the
  needed columns into memory. Reading in batches saves memory but takes
  longer than `collect()`.
- **ggplot2 internals.** A future ggplot2 can turn the fast layers into
  their slower fallbacks, with a warning.
