library(ggplot2)

# geom_point_fast(bins = "panel") count images on a linear coord: the cells
# are the device pixels the panel touches, found when the panel is drawn.
# Device sizes and fonts differ per platform, so the checks compare the
# image with the device pixels under it rather than with fixed sizes.

pp_data <- function(n, seed = 3) {
  set.seed(seed)
  data.frame(x = rnorm(n), y = rnorm(n), f = sample(c("p", "q"), n, TRUE),
             cl = sample(c("a", "b"), n, TRUE))
}

native_rgba <- function(v) {
  v <- as.double(v); v[v < 0] <- v[v < 0] + 2^32
  cbind(v %% 256, (v %/% 256) %% 256, (v %/% 65536) %% 256, v %/% 16777216)
}

# Every opaque cell of each panel's last image is exactly one device pixel
# of its colour in the rendered PNG. The image's outer ring is left out:
# the panel clips it at a fraction of a pixel.
expect_cells_are_pixels <- function(p, file) {
  img <- png::readPNG(file)
  st <- p@layers[[1]]$geom_params$ggfast_store
  expect_true(length(st$last_raster) > 0L)
  for (k in names(st$last_raster)) {
    nr <- st$last_raster[[k]]; box <- st$last_raster_box[[k]]
    h <- dim(nr)[1]; w <- dim(nr)[2]
    box <- unname(box)
    expect_identical(box, c(box[1], box[1] + h - 1, box[3], box[3] + w - 1))
    rgba <- native_rgba(unclass(nr))
    r <- rep(seq_len(h), each = w); cc <- rep(seq_len(w), h)
    inner <- r > 1 & r < h & cc > 1 & cc < w & rgba[, 4] == 255
    expect_gt(sum(inner), 100)
    at <- cbind(box[1] - 1 + r[inner], box[3] - 1 + cc[inner])
    dev <- sapply(1:3, function(ch) img[cbind(at, ch)]) * 255
    expect_lte(max(abs(dev - rgba[inner, 1:3])), 0.5, label = paste("panel", k))
  }
}

pp_plots <- function(d) {
  long <- data.frame(yint = c(-1, 1),
                     lab = c("a very long legend label for this test", "b"))
  list(
    short = ggplot(d, aes(x, y)) + geom_point_fast(),
    # a second legend with long labels (lines invisible: they would cover
    # image cells)
    long = ggplot(d, aes(x, y)) + geom_point_fast() +
      geom_hline(aes(yintercept = yint, linetype = lab), data = long, alpha = 0),
    facets = ggplot(d, aes(x, y)) + geom_point_fast() + facet_wrap(~f),
    # discrete colour; an alpha range of 1 keeps the cells opaque
    colour = ggplot(d, aes(x, y, colour = cl)) + geom_point_fast() +
      scale_alpha_continuous(range = c(1, 1))
  )
}

# plot margins that move the panel edges by fractions of a pixel
pp_margins <- list(margin(5.5, 5.5, 5.5, 5.5), margin(5.87, 6.13, 5.71, 5.95),
                   margin(6.31, 5.62, 6.05, 6.44))

render_with <- function(open, p) {
  f <- tempfile(fileext = ".png")
  open(f)
  tryCatch(print(p), finally = grDevices::dev.off())
  f
}

test_that("ragg: count cells are the device pixels, measured exactly at build time", {
  skip_on_cran()
  d <- pp_data(2e4)
  for (nm in names(pp_plots(d))) for (mg in pp_margins) {
    p <- pp_plots(d)[[nm]] + theme(plot.margin = mg)
    f <- render_with(function(f) ragg::agg_png(f, 700, 500, res = 72), p)
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1), label = nm)
    # the proxy (in-memory ragg) measured the drawn panel exactly
    expect_false(any(g$rebinned), label = nm)
    expect_cells_are_pixels(p, f)
  }
  # Another resolution. After renders at 72 dpi in the same session, ragg
  # (1.5.0) lays out text on agg_png() at 150 dpi slightly differently from
  # agg_capture() at 150 dpi (left panel edge 0.8 px apart), so the proxy
  # can miss and the panel is binned again when drawn: the cells are still
  # the device pixels.
  p <- pp_plots(d)$short
  f <- render_with(function(f) ragg::agg_png(f, 1000, 700, res = 150), p)
  g <- last_draw_geometry(p@layers[[1]])
  expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
  expect_cells_are_pixels(p, f)
})

test_that("png via cairo: count cells are the device pixels", {
  skip_on_cran()
  skip_if_not(cairo_works())
  d <- pp_data(2e4)
  for (nm in names(pp_plots(d))) for (mg in pp_margins[1:2]) {
    p <- pp_plots(d)[[nm]] + theme(plot.margin = mg)
    f <- render_with(function(f) png(f, 700, 500, res = 96, type = "cairo"), p)
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1), label = nm)
    expect_cells_are_pixels(p, f)
  }
})

test_that("pdf and svg: one cell per device pixel, measured on the same kind of device", {
  skip_on_cran()
  d <- pp_data(2e4)
  same_kind <- c(pdf = TRUE, svg = cairo_works())
  opens <- list(pdf = function(f) pdf(f, 700 / 72, 500 / 72),
                svg = function(f) svg(f, 700 / 72, 500 / 72))
  for (dn in names(opens)) {
    if (dn == "svg" && !cairo_works()) next
    for (nm in names(pp_plots(d))) {
      p <- pp_plots(d)[[nm]] + theme(plot.margin = pp_margins[[2]])
      render_with(opens[[dn]], p)
      g <- last_draw_geometry(p@layers[[1]])
      expect_true(all(c(g$ratio_w, g$ratio_h) == 1), label = paste(dn, nm))
      if (same_kind[[dn]]) expect_false(any(g$rebinned), label = paste(dn, nm))
    }
  }
})

test_that("a plot built for one size and drawn at another is binned again", {
  skip_on_cran()
  d <- pp_data(2e4)
  p <- ggplot(d, aes(x, y)) + geom_point_fast()
  ragg::agg_png(tempfile(fileext = ".png"), 900, 700, res = 72)
  gt <- ggplotGrob(p)
  dev.off()
  st <- p@layers[[1]]$geom_params$ggfast_store
  rb <- st$builds[[length(st$builds)]]$rebin
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, 500, 400, res = 72)
  grid::grid.newpage(); grid::grid.draw(gt)
  dev.off()
  g <- last_draw_geometry(p@layers[[1]])
  expect_true(g$rebinned)
  expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
  expect_cells_are_pixels(p, f)
  # fewer, larger pixels hold more points than the legend's maximum: those
  # cells get the maximum's colour; every cell has a colour of the legend
  sc <- rb$scales$get_scales("fill")  # the build's trained scale
  allowed <- ggfast:::colours_to_native(sc$map(sc$transform(seq_len(rb$count_range[2]))))
  v <- unclass(st$last_raster[[1]])
  expect_true(all(v[v != 0L] %in% allowed))
  expect_true(ggfast:::colours_to_native(sc$map(sc$transform(rb$count_range[2]))) %in% v)
})

# The device pixels each point falls in, as geom_point(shape = ".") draws
# them at 72 dpi (ragg's 1 px square snapped to the pixel holding the
# position), against the image's opaque cells. Positions within rounding of
# a pixel edge can land in the neighbouring pixel, so a tiny share may
# differ.
expect_same_pixels_as_dots <- function(p, stock, label) {
  f <- render_with(function(f) ragg::agg_png(f, 700, 500, res = 72), p)
  fs <- render_with(function(f) ragg::agg_png(f, 700, 500, res = 72), stock)
  img <- png::readPNG(fs)
  st <- p@layers[[1]]$geom_params$ggfast_store
  for (k in names(st$last_raster)) {
    nr <- st$last_raster[[k]]; box <- unname(st$last_raster_box[[k]])
    h <- dim(nr)[1]; w <- dim(nr)[2]
    cells <- matrix(native_rgba(unclass(nr))[, 4] > 0, h, w, byrow = TRUE)
    rows <- box[1]:box[2]; cols <- box[3]:box[4]
    dots <- img[rows, cols, 1] == 0 & img[rows, cols, 2] == 0 & img[rows, cols, 3] == 0
    inner <- list(2:(h - 1), 2:(w - 1))
    a <- cells[inner[[1]], inner[[2]]]; b <- dots[inner[[1]], inner[[2]]]
    expect_gt(sum(a), 1000, label = label)
    expect_gt(mean(a == b), 0.9999, label = label)
  }
  f
}

pp_coords <- list(flip = coord_flip(), transform = coord_transform(y = "pseudo_log"),
                  polar = coord_polar(),
                  radial = coord_radial(inner.radius = 0.1, start = 0.2, end = 5.8))

test_that("coord_flip() and non-linear coords: count cells are the device pixels (ragg)", {
  skip_on_cran()
  d <- pp_data(2e4)
  for (nm in names(pp_coords)) for (mg in pp_margins) {
    cs <- pp_coords[[nm]]
    th <- theme(plot.margin = mg)
    for (col in c(FALSE, TRUE)) {
      p <- if (col) {
        ggplot(d, aes(x, y, colour = cl)) + geom_point_fast() +
          scale_alpha_continuous(range = c(1, 1)) + cs + th
      } else {
        ggplot(d, aes(x, y)) + geom_point_fast() + cs + th
      }
      lab <- paste(nm, if (col) "colour", mg[[1]])
      expect_no_message(f <- render_with(function(f) ragg::agg_png(f, 700, 500, res = 72), p),
                        message = "drew")
      g <- last_draw_geometry(p@layers[[1]])
      expect_true(all(c(g$ratio_w, g$ratio_h) == 1), label = lab)
      # the proxy measured the drawn panel (with two legends the count
      # legend's range can leave no consistent size; the draw then bins
      # again, see ?geom_point_fast)
      if (!col) expect_false(any(g$rebinned), label = lab)
      expect_cells_are_pixels(p, f)
    }
    # the cells holding points are the pixels geom_point(shape = ".") fills
    # (without the count legend, so the panels are the same)
    expect_same_pixels_as_dots(ggplot(d, aes(x, y)) + geom_point_fast(show.legend = FALSE) +
                                 cs + th,
                               ggplot(d, aes(x, y)) + geom_point(shape = ".") + cs + th,
                               paste(nm, mg[[1]]))
  }
  # facets, and a plot built without a device: binned when drawn
  p <- ggplot(d, aes(x, y)) + geom_point_fast() + facet_wrap(~f) + coord_polar()
  f <- render_with(function(f) ragg::agg_png(f, 700, 500, res = 72), p)
  expect_cells_are_pixels(p, f)
  p <- ggplot(d, aes(x, y)) + geom_point_fast() + coord_polar()
  gt <- ggplotGrob(p)  # no device open: binned in data space at build time
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, 700, 500, res = 72)
  grid::grid.draw(gt)
  dev.off()
  g <- last_draw_geometry(p@layers[[1]])
  expect_true(g$rebinned)
  expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
  expect_cells_are_pixels(p, f)
})

test_that("coord_flip() and non-linear coords: count cells are the device pixels (cairo)", {
  skip_on_cran()
  skip_if_not(cairo_works())
  d <- pp_data(2e4)
  for (nm in names(pp_coords)) for (mg in pp_margins[1:2]) {
    p <- ggplot(d, aes(x, y)) + geom_point_fast() + pp_coords[[nm]] + theme(plot.margin = mg)
    f <- render_with(function(f) png(f, 700, 500, res = 96, type = "cairo"), p)
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1), label = nm)
    expect_cells_are_pixels(p, f)
  }
})

test_that("no point in the visible window: an empty panel, as geom_point() draws it", {
  set.seed(1)
  d <- data.frame(x = runif(1000, 0, 10), y = runif(1000), k = sample(c("a", "b"), 1000, TRUE))
  cases <- list(zoom = coord_cartesian(xlim = c(20, 30)), flip = coord_flip(xlim = c(20, 30)),
                limits = scale_x_continuous(limits = c(20, 30)))
  img <- function(p) png::readPNG(render_with(function(f) ragg::agg_png(f, 400, 300), p))
  th <- theme(legend.position = "none")
  for (nm in names(cases)) for (m in list(aes(x, y), aes(x, y, colour = k))) {
    A <- suppressWarnings(img(ggplot(d, m) + geom_point(shape = ".") + cases[[nm]] + th))
    B <- suppressWarnings(img(ggplot(d, m) + geom_point_fast() + cases[[nm]] + th))
    expect_identical(A, B, label = nm)
  }
})
