# How it works

[![Watch the one-minute film: the four ways ggfast does the work for
each row in Rust, and what is left for
ggplot2](https://ian-flores.github.io/ggfast/how-it-works-film.jpg)](https://ian-flores.github.io/ggfast/how-it-works-film.mp4)

*One-minute film, with sound: the four ways, one after the other.*

ggplot2 does some work for every row of a layer: it trains the scales on
every value, maps every value to a position, and makes a graphical
object for each row for the device to draw. At 10 million rows that
takes seconds for a line and most of a minute for a scatter plot, though
a 1600 x 1000 image only has 1.6 million pixels. ggfast does the per-row
work in Rust and gives ggplot2 only what the picture needs. It has four
ways of doing that. Two of them give you exactly what ggplot2 would;
reducing rows and counting points per pixel give a slightly or plainly
different picture, and the help pages say which.

## Keeping the rows that matter

A line 1,600 pixels wide can only show what happens in each of its 1,600
pixel columns.
[`geom_line_fast()`](https://ian-flores.github.io/ggfast/reference/geom_line_fast.md)
splits the x axis into a few buckets per pixel column and keeps four
rows in each: the first, the last, the lowest and the highest. This is
M4 (Jugel and others, 2014). Here each column is one bucket:

![Five pixel columns of a noisy series, 200 rows each, drawn as small
light dots joined by a thin light line. In each column four rows are
marked with large clay-coloured dots: the first, the last, the lowest
and the highest. A dark line through only those rows follows the same
top and bottom in every column as the full series. In the third column
the four kept rows are labelled first, highest, lowest and
last.](how-it-works_files/figure-html/m4-1.png)

Of 1,000 rows, M4 kept 19, and the line through them has the same top
and bottom in every column. ggplot2 then draws the line from those rows
alone. It isn’t pixel for pixel the same, because some of the
anti-aliased ink at the edges came from rows that were dropped. On a
smooth line you can’t see it. On a noisy one you can, so noisy lines are
drawn as an image instead (see below).

Steps, ribbons and areas use the same buckets. Paths can double back, so
[`geom_path_fast()`](https://ian-flores.github.io/ggfast/reference/geom_path_fast.md)
keeps a row each time the path has moved a fraction of a pixel instead.

## Counting in Rust, finishing in ggplot2

Histograms, bars, densities, boxplots, violins and summaries change
nothing about the picture. ggplot2 gets a handful of rows per group, so
its scales come out the same, and when its stat runs, the pass over all
the rows happens in Rust. ggplot2’s own stat code builds the result:

``` r

set.seed(3)
d <- data.frame(value = c(rnorm(1e5), rnorm(1e5, 2.5, 0.6)),
                group = rep(c("a", "b"), each = 1e5),
                site  = sample(c("north", "south"), 2e5, replace = TRUE))
p <- ggplot(d, aes(value, fill = group)) + facet_wrap(~site)

identical(layer_data(p + geom_histogram(bins = 50)),
          layer_data(p + geom_histogram_fast(bins = 50)))
#> [1] TRUE

p + geom_histogram_fast(bins = 50)
```

![Two histograms side by side, one per facet panel, north and south.
Each stacks two groups, a and b, in clay and sage, with a legend for
group. The plot is drawn with geom_histogram_fast and looks as
geom_histogram would draw
it.](how-it-works_files/figure-html/hist-1.png)

Stacking, dodging, legends and facets then work as usual. Counts and
quantiles are identical; densities and means can differ in the last
digits because the sums are added in a different order.

## Drawing every row into one image

Some pictures need every row: a noisy line, or points with `alpha`,
where each one adds a little ink. For these ggplot2 builds the layer as
usual and only the drawing changes. Each panel becomes a single image,
drawn in Rust, instead of one object per row. The drawing code is a port
of Anti-Grain Geometry, the library ragg draws with, so on ragg you get
the same pixels:

![Three square panels. The first shows 30,000 translucent clay points
drawn by geom_point(), the second the same points drawn by
geom_point_fast(); the two look the same. The third panel shades each
pixel by how much the two images differ, from cream for no difference to
dark blue for the largest, 10 of 255 levels; the differences lie in the
dense parts of the cloud, where many translucent points
overlap.](how-it-works_files/figure-html/image-1.png)

The only differences come from adding up translucent marks where they
pile up, here at most 10 of 255 levels. On other devices the image is
close to what the device would draw, and on pdf or svg you get an image
where you’d have had vector shapes.

## Counts per pixel

A scatter plot of a million points mostly shows its own outline. With
only x and y mapped,
[`geom_point_fast()`](https://ian-flores.github.io/ggfast/reference/geom_point_fast.md)
counts the points that land in each device pixel and colours the pixel
by its count, through the fill scale, with a `count` legend:

![Two panels of the same 500,000 points. Left, drawn by geom_point(): a
solid clay disc in which no inner structure is visible. Right, drawn by
geom_point_fast() as counts per pixel on a log scale, with a count
legend: a broad core, a small tight cluster to its upper right and a
thin ring around both are
visible.](how-it-works_files/figure-html/counts-1.png)

With a discrete `colour` each pixel mixes its points’ colours, and with
a numeric one it shows their mean. Set `size` or `alpha` and you’re back
to drawing the points themselves.

## What stays ggplot2’s

Scales, legends, facets, themes and coord limits are all ggplot2’s own,
and the images are drawn through the scales ggplot2 trained. Anything
you add with `scale_*()` or
[`theme()`](https://ggplot2.tidyverse.org/reference/theme.html) works as
it would on the ggplot2 layer.

The
[internals](https://ian-flores.github.io/ggfast/articles/internals.md)
article has the exact rules for each layer.
