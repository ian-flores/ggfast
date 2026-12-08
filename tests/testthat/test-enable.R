library(ggplot2)

# Every test leaves the switch off. Thresholds are lowered so the data can
# stay small.
local_enabled <- function(..., env = parent.frame()) {
  ggfast_enable(quiet = TRUE, ...)
  withr::defer(ggfast_disable(), envir = env)
}

walk_data <- function(n = 3e4, groups = 1L) {
  set.seed(1)
  data.frame(x = rep(seq_len(n / groups), groups), y = cumsum(rnorm(n)),
             g = rep(letters[seq_len(groups)], each = n / groups),
             f = rep(c("p", "q"), length.out = n))
}
cloud_data <- function(n = 3e4) {
  set.seed(2)
  data.frame(x = rnorm(n), y = rnorm(n), z = runif(n),
             k = factor(sample(c("a", "b", "c"), n, TRUE)),
             f = sample(c("p", "q"), n, TRUE))
}

# TRUE if the plot's first layer was drawn through the fast path in its last
# build; FALSE if it was not; NA if the layer was not wrapped at all.
swapped <- function(p, i = 1L) {
  invisible(ggplot_build(p))
  s <- p@layers[[i]]$ggfast_swapped
  if (is.null(s)) NA else s
}

png_bytes <- function(p, width = 800, height = 500) {
  f <- tempfile(fileext = ".png")
  on.exit(unlink(f))
  ragg::agg_png(f, width = width, height = height, res = 72)
  print(p)
  grDevices::dev.off()
  readBin(f, "raw", file.size(f))
}

# Everything of ggplot2 the switch could touch.
ggplot2_state <- function() {
  tbl <- S7::prop(ggplot2::update_ggplot, "methods")
  flat <- function(e) {
    out <- list()
    for (k in sort(ls(e, all.names = TRUE))) {
      v <- get(k, envir = e)
      out[[k]] <- if (is.environment(v)) flat(v) else v
    }
    out
  }
  list(methods = flat(tbl), update_ggplot = ggplot2::update_ggplot,
       geom_line = ggplot2::geom_line, geom_point = ggplot2::geom_point,
       GeomLine = as.list(ggplot2::GeomLine), GeomPoint = as.list(ggplot2::GeomPoint),
       attached = if ("package:ggplot2" %in% search()) as.list(as.environment("package:ggplot2")))
}

test_that("enable, disable and enabled report and restore the state", {
  before <- ggplot2_state()
  expect_false(ggfast_enabled())
  all_on <- c("geom_line", "geom_step", "geom_area", "geom_ribbon", "geom_path", "geom_point",
              "geom_histogram", "geom_freqpoly", "geom_bin_2d", "geom_hex", "geom_bar",
              "geom_count", "geom_density", "geom_density_2d", "geom_density_2d_filled",
              "geom_boxplot", "geom_violin", "stat_summary",
              "geom_segment", "geom_spoke", "geom_rug", "geom_rect", "geom_tile", "geom_col")
  expect_message(on <- ggfast_enable(), paste0(
    "ggfast is on for: geom_line\\(\\), geom_step\\(\\), geom_area\\(\\), geom_ribbon\\(\\), ",
    "geom_path\\(\\) above 100,000 rows, geom_point\\(\\) above 100,000 rows, ",
    "geom_histogram\\(\\), geom_freqpoly\\(\\), geom_bin_2d\\(\\), geom_hex\\(\\), ",
    "geom_bar\\(\\), geom_count\\(\\) above 100,000 rows, geom_density\\(\\), ",
    "geom_density_2d\\(\\), geom_density_2d_filled\\(\\) above 100,000 rows, ",
    "geom_boxplot\\(\\), geom_violin\\(\\), stat_summary\\(\\) above 100,000 rows, ",
    "geom_segment\\(\\), geom_spoke\\(\\), geom_rug\\(\\), geom_rect\\(\\), ",
    "geom_tile\\(\\), geom_col\\(\\) above 100,000 rows\\."))
  on.exit(ggfast_disable())
  expect_identical(on, all_on)
  expect_true(ggfast_enabled())
  for (k in c("lines", "points", "steps", "areas", "paths", "bins", "density", "summaries",
              "marks")) {
    expect_true(ggfast_enabled(k))
  }
  expect_false(identical(ggplot2_state()$methods, before$methods))
  expect_identical(ggfast_disable(), all_on)
  expect_false(ggfast_enabled())
  expect_identical(ggplot2_state(), before)
  expect_identical(ggfast_disable(), character())
  expect_identical(ggplot2_state(), before)
})

test_that("enabling twice is harmless and updates the settings", {
  before <- ggplot2_state()
  ggfast_enable(quiet = TRUE)
  during <- ggplot2_state()
  expect_message(on <- ggfast_enable(lines = FALSE, bins = FALSE, density = FALSE,
                                     summaries = FALSE, marks = FALSE, point_rows = 10),
                 "geom_point\\(\\) above 10 rows\\.")
  expect_identical(on, "geom_point")
  expect_identical(ggplot2_state(), during)
  expect_false(ggfast_enabled("lines"))
  expect_true(ggfast_enabled("points"))
  expect_identical(ggfast_disable(), "geom_point")
  expect_identical(ggplot2_state(), before)
  # the line family follows `lines` unless given
  expect_identical(ggfast_enable(lines = FALSE, points = FALSE, paths = TRUE, bins = FALSE,
                                 density = FALSE, summaries = FALSE, marks = FALSE,
                                 quiet = TRUE),
                   "geom_path")
  expect_false(ggfast_enabled("lines"))
  expect_true(ggfast_enabled("paths"))
  expect_message(ggfast_enable(points = FALSE, areas = FALSE, bins = FALSE, density = FALSE,
                               summaries = FALSE, marks = FALSE, line_rows = 10),
                 "geom_line\\(\\), geom_step\\(\\), geom_path\\(\\) above 10 rows\\.")
  ggfast_disable()
  # all off is the same as disable
  ggfast_enable(quiet = TRUE)
  expect_identical(ggfast_enable(lines = FALSE, points = FALSE, bins = FALSE, density = FALSE,
                                 summaries = FALSE, marks = FALSE), character())
  expect_false(ggfast_enabled())
  expect_identical(ggplot2_state(), before)
})

test_that("unloading the package turns the switch off", {
  before <- ggplot2_state()
  ggfast_enable(quiet = TRUE)
  on.exit(ggfast_disable())
  ggfast:::.onUnload(NULL)
  expect_false(ggfast_enabled())
  expect_identical(ggplot2_state(), before)
})

test_that("arguments are checked", {
  expect_error(ggfast_enable(lines = NA), "TRUE or FALSE")
  expect_error(ggfast_enable(points = "yes"), "TRUE or FALSE")
  expect_error(ggfast_enable(line_rows = -1), "number of rows")
  expect_error(ggfast_enable(point_rows = c(1, 2)), "number of rows")
  expect_error(ggfast_enable(steps = NA), "TRUE or FALSE")
  expect_error(ggfast_enable(areas = 1), "TRUE or FALSE")
  expect_error(ggfast_enable(bins = NA), "TRUE or FALSE")
  expect_error(ggfast_enable(bin_rows = -1), "number of rows")
  expect_error(ggfast_enable(density = NA), "TRUE or FALSE")
  expect_error(ggfast_enable(density_rows = -1), "number of rows")
  expect_error(ggfast_enable(marks = NA), "TRUE or FALSE")
  expect_error(ggfast_enable(mark_rows = -1), "number of rows")
  expect_error(ggfast_enabled("ribbons"))
  expect_false(ggfast_enabled())
})

test_that("decision table: lines", {
  d <- walk_data()
  local_enabled(line_rows = 1e4, point_rows = 1e4)
  base <- ggplot(d, aes(x, y))
  expect_true(swapped(base + geom_line()))
  expect_true(swapped(base + geom_line(colour = "red", linewidth = 0.3)))
  expect_true(swapped(ggplot(d, aes(x, y, colour = g)) + geom_line()))
  expect_true(swapped(base + geom_line() + coord_flip()))
  expect_true(swapped(base + geom_line(orientation = "y")))
  expect_false(swapped(ggplot(d[1:5000, ], aes(x, y)) + geom_line()))   # below threshold
  expect_false(swapped(ggplot(d, aes(f, y, group = 1)) + geom_line()))  # discrete x
  expect_false(swapped(base + geom_line() + coord_polar()))             # non-linear coord
  expect_false(swapped(base + geom_line() + coord_transform(y = "identity", x = "sqrt")))
  # not wrapped at all: the layer object is the one that was added
  for (l in list(geom_line(stat = "unique"),
                 geom_line(position = position_dodge(width = 1)),
                 geom_line_fast(), stat_m4())) {
    p <- base + l
    expect_identical(p@layers[[1]], l)
  }
})

test_that("decision table: points", {
  d <- cloud_data()
  local_enabled(line_rows = 1e4, point_rows = 1e4)
  base <- ggplot(d, aes(x, y))
  expect_true(swapped(base + geom_point()))
  expect_true(swapped(ggplot(d, aes(x, y, colour = k)) + geom_point()))
  expect_true(swapped(ggplot(d, aes(x, y, group = k)) + geom_point()))
  expect_true(swapped(base + geom_point() + coord_flip()))
  expect_true(swapped(base + geom_point() + facet_wrap(~k)))
  expect_false(swapped(ggplot(d[1:5000, ], aes(x, y)) + geom_point()))      # below threshold
  expect_true(swapped(ggplot(d, aes(x, y, colour = z)) + geom_point()))     # continuous colour
  # continuous colour with set alpha / size, mapped size / alpha: drawn
  # point by point as geom_point() draws them
  expect_true(swapped(ggplot(d, aes(x, y, colour = z)) + geom_point(alpha = 0.5)))
  expect_true(swapped(ggplot(d, aes(x, y, colour = z)) + geom_point(size = 3)))
  expect_true(swapped(ggplot(d, aes(x, y, size = z)) + geom_point()))
  expect_true(swapped(ggplot(d, aes(x, y, alpha = z, colour = k)) + geom_point()))
  expect_true(suppressWarnings(swapped(ggplot(d, aes(x, y, size = k, alpha = z, colour = z)) +
                                        geom_point())))
  expect_true(swapped(ggplot(d, aes(x, y, size = z)) + geom_point(size = 2)))  # set wins
  expect_false(swapped(ggplot(d, aes(x, y, size = as.Date("2020-01-01") + seq_along(z))) +
                         geom_point()))                                     # date size
  expect_false(swapped(ggplot(d, aes(x, y, colour = as.Date("2020-01-01") + seq_along(z))) +
                         geom_point()))                                     # date colour
  many <- transform(d, m = factor(seq_len(nrow(d)) %% 65))
  expect_false(swapped(ggplot(many, aes(x, y, colour = m)) + geom_point())) # > 64 levels
  # mapped shape (discrete), stroke (numeric) and fill (either): switched
  for (a in c("shape", "stroke", "fill", "fill_num")) {
    m <- aes(x, y)
    m[[sub("_num", "", a)]] <- if (a %in% c("shape", "fill")) quote(f) else quote(z)
    expect_true(swapped(ggplot(d, m) + geom_point()), label = paste("mapped", a))
  }
  # a numeric shape: left to geom_point(), which stops as it does without ggfast
  expect_error(swapped(ggplot(d, aes(x, y, shape = z)) + geom_point()), "continuous variable")
  expect_false(swapped(ggplot(d, aes(x, y, stroke = f)) + geom_point()))  # discrete stroke
  expect_false(swapped(ggplot(d, aes(x, y, label = f)) + geom_point()))    # other aesthetic
  expect_false(swapped(ggplot(d, aes(k, y)) + geom_point()))               # discrete x
  # non-linear coords: counts, a numeric colour and drawn points
  for (cs in list(coord_polar(), coord_radial(), coord_transform(x = "reverse"))) {
    expect_true(swapped(base + geom_point() + cs))
    expect_true(swapped(ggplot(d, aes(x, y, colour = z)) + geom_point() + cs))
    expect_true(swapped(base + geom_point(shape = 21, size = 2) + cs))
  }
  # set size / alpha / stroke / shapes 0 to 25 and "." (with a colour, a
  # fill or a discrete colour mapping): switched
  ok <- list(list(size = 2), list(alpha = 0.5), list(stroke = 1), list(shape = 16),
             list(shape = "."), list(size = 3, alpha = 0.2, colour = "red"),
             list(shape = "circle small", alpha = NA), list(shape = 3),
             list(shape = 21, alpha = 0.5, fill = "red"), list(shape = "triangle open"))
  for (a in ok) {
    expect_true(swapped(base + do.call(geom_point, a)), label = paste(names(a), collapse = " "))
  }
  expect_true(swapped(ggplot(d, aes(x, y, colour = k)) + geom_point(size = 2, alpha = 0.3)))
  # not wrapped: text shapes, fill or colour alone, vectors, other
  # positions and stats, other geoms
  set <- list(list(shape = "a"), list(shape = 26), list(fill = "red"),
              list(colour = "red"), list(size = -1), list(alpha = 2), list(size = 1:2 / 2),
              list(shape = 21, fill = c("red", "blue")))
  for (a in set) {
    l <- do.call(geom_point, a)
    expect_identical((base + l)@layers[[1]], l, label = paste("set", names(a), collapse = " "))
  }
  for (l in list(geom_jitter(), geom_point(position = "jitter"),
                 geom_point(stat = "unique"), geom_point_fast(), geom_point_raster())) {
    expect_identical((base + l)@layers[[1]], l)
  }
  # geom_count() is a count layer (bins switch), never a point layer
  expect_identical((base + geom_count())@layers[[1]]$ggfast_auto, "bins")
})

test_that("lines and points switch separately", {
  dl <- walk_data(); dp <- cloud_data()
  local_enabled(points = FALSE, line_rows = 1e4, point_rows = 1e4)
  expect_true(swapped(ggplot(dl, aes(x, y)) + geom_line()))
  l <- geom_point()
  expect_identical((ggplot(dp, aes(x, y)) + l)@layers[[1]], l)
  ggfast_enable(lines = FALSE, points = TRUE, line_rows = 1e4, point_rows = 1e4, quiet = TRUE)
  expect_true(swapped(ggplot(dp, aes(x, y)) + geom_point()))
  l <- geom_line()
  expect_identical((ggplot(dl, aes(x, y)) + l)@layers[[1]], l)
})

test_that("other packages' geoms and layers are untouched", {
  d <- walk_data()
  local_enabled(line_rows = 1e4, point_rows = 1e4)
  GeomMyLine <- ggproto("GeomMyLine", GeomLine)
  l1 <- layer(geom = GeomMyLine, stat = "identity", position = "identity")
  GeomMyPoint <- ggproto("GeomMyPoint", GeomPoint)
  l2 <- layer(geom = GeomMyPoint, stat = "identity", position = "identity")
  base_l <- geom_line()
  l3 <- ggproto("LayerOther", base_l)
  for (l in list(l1, l2, l3)) expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]], l)
  skip_if_not_installed("scattermore")
  l4 <- scattermore::geom_scattermore()
  expect_identical((ggplot(d, aes(x, y)) + l4)@layers[[1]], l4)
})

test_that("an enabled geom_line() draws the same pixels as geom_line_fast()", {
  withr::local_options(ggfast.raster = NA)
  d <- walk_data()
  explicit <- png_bytes(ggplot(d, aes(x, y)) + geom_line_fast())
  stock <- png_bytes(ggplot(d, aes(x, y)) + geom_line())
  local_enabled(line_rows = 1e4)
  p <- ggplot(d, aes(x, y)) + geom_line()
  auto <- png_bytes(p)
  expect_identical(auto, explicit)
  expect_true(p@layers[[1]]$ggfast_swapped)
  # a dense random walk: drawn as an image, the same as geom_line() but for
  # pixels covered exactly half (see geom_line_fast())
  expect_identical(p@layers[[1]]$last_reduction$mode, "raster")
  # the M4 rows draw a different picture
  expect_false(identical(png_bytes(ggplot(d, aes(x, y)) + geom_line_fast(raster = FALSE)), stock))
})

test_that("an enabled geom_point() draws the same pixels as geom_point_fast()", {
  d <- cloud_data()
  explicit <- png_bytes(ggplot(d, aes(x, y)) + geom_point_fast())
  explicit_col <- png_bytes(ggplot(d, aes(x, y, colour = k)) + geom_point_fast())
  local_enabled(point_rows = 1e4)
  expect_identical(png_bytes(ggplot(d, aes(x, y)) + geom_point()), explicit)
  expect_identical(png_bytes(ggplot(d, aes(x, y, colour = k)) + geom_point()), explicit_col)
})

test_that("an enabled geom_point() with a continuous colour, set alpha or mapped size draws as the fast layer", {
  d <- cloud_data()
  pz <- function(l) ggplot(d, aes(x, y, colour = z)) + l
  pa <- function(l) ggplot(d, aes(x, y, colour = k)) + l
  ps <- function(l) ggplot(d, aes(x, y, colour = z, size = k, alpha = z)) + l
  explicit_z <- png_bytes(pz(geom_point_fast()))
  explicit_a <- png_bytes(pa(geom_point_fast(size = 2, alpha = 0.3)))
  explicit_za <- png_bytes(pz(geom_point_fast(alpha = 0.3)))
  explicit_s <- suppressWarnings(png_bytes(ps(geom_point_fast())))
  stock_a <- png_bytes(pa(geom_point(size = 2, alpha = 0.3)))
  local_enabled(point_rows = 1e4)
  expect_identical(png_bytes(pz(geom_point())), explicit_z)
  expect_identical(png_bytes(pa(geom_point(size = 2, alpha = 0.3))), explicit_a)
  expect_identical(png_bytes(pz(geom_point(alpha = 0.3))), explicit_za)
  expect_identical(suppressWarnings(png_bytes(ps(geom_point()))), explicit_s)
  # other shapes, mapped shape and fill
  pf <- function(l) ggplot(d, aes(x, y, shape = k, fill = z)) + l
  explicit_f <- png_bytes(pf(geom_point_fast(size = 2)))
  explicit_21 <- png_bytes(pa(geom_point_fast(shape = 21, alpha = 0.3)))
  expect_identical(png_bytes(pf(geom_point(size = 2))), explicit_f)
  expect_identical(png_bytes(pa(geom_point(shape = 21, alpha = 0.3))), explicit_21)
  expect_false(identical(explicit_a, stock_a))  # rounding differs from ragg's
  # not switched: drawn by ggplot2 exactly
  stock_a <- png_bytes(pa(geom_point(shape = "a", alpha = 0.3)))
  ggfast_disable()
  expect_identical(png_bytes(pa(geom_point(shape = "a", alpha = 0.3))), stock_a)
})

test_that("facets and groups match the explicit fast layers", {
  d <- walk_data(groups = 3L)
  pl <- function(l) ggplot(d, aes(x, y, colour = g)) + l + facet_wrap(~f)
  pf <- function(l) ggplot(cloud_data(), aes(x, y, colour = k)) + l + facet_grid(f ~ .)
  ref_l <- png_bytes(pl(geom_line_fast()))
  ref_p <- png_bytes(pf(geom_point_fast()))
  ref_ld <- layer_data(pl(geom_line_fast()))
  local_enabled(line_rows = 1e4, point_rows = 1e4)
  expect_identical(layer_data(pl(geom_line())), ref_ld)
  expect_identical(png_bytes(pl(geom_line())), ref_l)
  expect_identical(png_bytes(pf(geom_point())), ref_p)
})

test_that("below the threshold the output is byte-identical to ggplot2", {
  dl <- walk_data(); dp <- cloud_data()
  pl <- function() ggplot(dl, aes(x, y, colour = f)) + geom_line()
  pp <- function() ggplot(dp, aes(x, y, colour = k)) + geom_point()
  stock_l <- png_bytes(pl()); stock_p <- png_bytes(pp())
  stock_ld <- layer_data(pl()); stock_pd <- layer_data(pp())
  local_enabled()   # default thresholds: 1e5 rows
  expect_false(swapped(pl())); expect_false(swapped(pp()))
  expect_identical(png_bytes(pl()), stock_l)
  expect_identical(png_bytes(pp()), stock_p)
  expect_identical(layer_data(pl()), stock_ld)
  expect_identical(layer_data(pp()), stock_pd)
})

test_that("plots made while enabled work after disable, and the reverse", {
  dl <- walk_data(); dp <- cloud_data()
  draw_built <- function(b) {
    f <- tempfile(fileext = ".png"); on.exit(unlink(f))
    ragg::agg_png(f, 800, 500, res = 72)
    grid::grid.newpage(); grid::grid.draw(ggplot_gtable(b))
    grDevices::dev.off()
    readBin(f, "raw", file.size(f))
  }
  stock_l <- png_bytes(ggplot(dl, aes(x, y)) + geom_line())
  stock_p <- png_bytes(ggplot(dp, aes(x, y, colour = k)) + geom_point())
  before_l <- ggplot(dl, aes(x, y)) + geom_line()     # made while off
  ggfast_enable(line_rows = 1e4, point_rows = 1e4, quiet = TRUE)
  on.exit(ggfast_disable())
  made_l <- ggplot(dl, aes(x, y)) + geom_line()
  made_p <- ggplot(dp, aes(x, y, colour = k)) + geom_point()
  ragg::agg_png(tempfile(fileext = ".png"), 800, 500, res = 72)
  built_p <- ggplot_build(made_p)                       # built while on
  grDevices::dev.off()
  expect_true(made_p@layers[[1]]$ggfast_swapped)
  fast_img <- draw_built(built_p)
  expect_identical(png_bytes(before_l), stock_l)        # never switched
  ggfast_disable()
  # made while on, drawn after: drawn as ggplot2 draws it
  expect_identical(png_bytes(made_l), stock_l)
  expect_identical(png_bytes(made_p), stock_p)
  expect_false(made_p@layers[[1]]$ggfast_swapped)
  # built while on, drawn after the same layer was rebuilt in stock mode:
  # still the fast picture, legends included
  expect_identical(draw_built(built_p), fast_img)
  expect_false(identical(fast_img, stock_p))
})

test_that("when the hook cannot be installed the switch stays off with a message", {
  before <- ggplot2_state()
  local_mocked_bindings(compat_hook_ok = function() FALSE)
  expect_message(on <- ggfast_enable(), "could not hook into ggplot2.*stays off")
  expect_identical(on, character())
  expect_false(ggfast_enabled())
  expect_identical(ggplot2_state(), before)
})

test_that("a method another package registered is left alone", {
  before <- ggplot2_state()
  local_mocked_bindings(compat_hook_taken = function() TRUE)
  expect_message(ggfast_enable(), "another package already has a method")
  expect_false(ggfast_enabled())
  expect_identical(ggplot2_state(), before)
})

test_that("a failing fast path falls back to the stock layer", {
  d <- cloud_data()
  stock <- png_bytes(ggplot(d, aes(x, y)) + geom_point())
  ggfast:::compat_reset()
  local_enabled(point_rows = 1e4)
  local_mocked_bindings(point_fast_reduce = function(...) stop("simulated"))
  p <- ggplot(d, aes(x, y)) + geom_point()
  expect_message(img <- png_bytes(p), "fast path failed: simulated")
  expect_identical(img, stock)
  expect_false(p@layers[[1]]$ggfast_swapped)
  ggfast:::compat_reset()
})

stack_data <- function(m = 1e4) {
  set.seed(3)
  data.frame(x = rep(seq_len(m), 3), g = rep(c("a", "b", "c"), each = m),
             y = abs(c(cumsum(rnorm(m)), cumsum(rnorm(m)), cumsum(rnorm(m)))))
}

test_that("decision table: steps, areas, ribbons, paths", {
  d <- walk_data()
  d$lo <- d$y - 1; d$hi <- d$y + 1; d$ay <- abs(d$y)
  local_enabled(line_rows = 1e4, point_rows = 1e4)
  base <- ggplot(d, aes(x, y))
  expect_true(swapped(base + geom_step()))
  expect_true(swapped(base + geom_step(direction = "vh", colour = "red")))
  expect_true(swapped(base + geom_path()))
  expect_true(swapped(ggplot(d, aes(x, y, colour = g)) + geom_path() + coord_flip()))
  expect_true(swapped(ggplot(d, aes(x, ay)) + geom_area()))
  expect_true(swapped(ggplot(d, aes(x, ay)) + geom_area(position = "identity", fill = "grey")))
  expect_true(swapped(ggplot(stack_data(), aes(x, y, fill = g)) + geom_area()))
  expect_true(swapped(ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon()))
  expect_true(swapped(ggplot(d, aes(x, ymax = hi)) + geom_ribbon(ymin = 0)))
  expect_true(swapped(ggplot(d, aes(y = x, xmin = lo, xmax = hi)) + geom_ribbon()))
  expect_false(swapped(ggplot(d[1:5000, ], aes(x, y)) + geom_step()))          # below threshold
  expect_false(swapped(ggplot(d, aes(f, y, group = 1)) + geom_path()))          # discrete x
  expect_false(swapped(base + geom_path() + coord_polar()))                     # non-linear coord
  expect_false(swapped(ggplot(d, aes(x, ymin = lo, ymax = hi)) + geom_ribbon() + coord_polar()))
  # an area stack that cannot be reduced exactly: stock, without a message
  # (a small device keeps the stock stack that is drawn small)
  uneven <- stack_data(3400)[-5, ]
  ragg::agg_png(tempfile(fileext = ".png"), 100, 100, res = 72)
  expect_no_message(s <- swapped(ggplot(uneven, aes(x, y, fill = g)) + geom_area()))
  grDevices::dev.off()
  expect_false(s)
  # not wrapped: other stats, positions, geoms (geom_density() is a density
  # swap, never a line-family one: see the density tests below)
  for (l in list(geom_step(stat = "ecdf"), geom_path(position = position_jitter()),
                 geom_area(position = "fill"), geom_area(stat = "identity"),
                 geom_ribbon(position = "stack"), geom_step_fast(),
                 geom_area_fast(), geom_ribbon_fast(), geom_path_fast())) {
    expect_identical((base + l)@layers[[1]], l)
  }
})

test_that("each line-family switch works on its own", {
  d <- walk_data()
  local_enabled(lines = FALSE, points = FALSE, steps = TRUE, line_rows = 1e4)
  expect_true(swapped(ggplot(d, aes(x, y)) + geom_step()))
  for (l in list(geom_line(), geom_path(), geom_area(), geom_ribbon(aes(ymin = y, ymax = y)))) {
    expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]], l)
  }
  ggfast_enable(lines = FALSE, points = FALSE, areas = TRUE, line_rows = 1e4, quiet = TRUE)
  expect_true(swapped(ggplot(d, aes(x, abs(y))) + geom_area()))
  l <- geom_step()
  expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]], l)
})

test_that("enabled steps, areas, ribbons and paths draw the same pixels as the fast layers", {
  d <- walk_data()
  d$lo <- d$y - 2; d$hi <- d$y + 1; d$ay <- abs(d$y)
  st <- stack_data(2e4)
  plots <- list(
    step = function(l) ggplot(d, aes(x, y)) + l,
    area = function(l) ggplot(d, aes(x, ay)) + l,
    stack = function(l) ggplot(st, aes(x, y, fill = g)) + l,
    ribbon = function(l) ggplot(d, aes(x, ymin = lo, ymax = hi)) + l,
    path = function(l) ggplot(d, aes(x, y, colour = f)) + l + facet_wrap(~f))
  # switched geom_path() layers choose rows or raster mode as geom_path_fast()
  fast <- list(step = geom_step_fast(direction = "mid"), area = geom_area_fast(),
               stack = geom_area_fast(), ribbon = geom_ribbon_fast(),
               path = geom_path_fast())
  ref <- lapply(names(plots), function(k) png_bytes(plots[[k]](fast[[k]])))
  stock <- lambda <- NULL
  local_enabled(line_rows = 1e4)
  plain <- list(step = function() geom_step(direction = "mid"), area = function() geom_area(),
                stack = function() geom_area(), ribbon = function() geom_ribbon(),
                path = function() geom_path())
  for (i in seq_along(plots)) {
    k <- names(plots)[i]
    p <- plots[[k]](plain[[k]]())
    expect_identical(png_bytes(p), ref[[i]], label = k)
    expect_true(p@layers[[1]]$ggfast_swapped, label = k)
  }
})

test_that("enabled lines, steps and paths use raster mode as the explicit layers do", {
  withr::local_options(ggfast.raster = NA)
  # dense random walks: the explicit layers draw them as images (raster =
  # NA), and so do the switched stock layers
  d <- walk_data(4e4)
  d$y[c(5, 20000)] <- NA
  set.seed(4)
  d$u <- d$x + runif(nrow(d))
  w2 <- data.frame(x = cumsum(rnorm(4e4)), y = cumsum(rnorm(4e4)))
  plots <- list(
    line = function(l) ggplot(d, aes(x, y)) + l,
    step = function(l) ggplot(d, aes(u, y)) + l,
    path = function(l) ggplot(w2, aes(x, y)) + l)
  explicit <- list(line = geom_line_fast(), step = geom_step_fast(), path = geom_path_fast())
  plain <- list(line = geom_line, step = geom_step, path = geom_path)
  warns <- function(p) {
    w <- character()
    img <- withCallingHandlers(png_bytes(p), warning = function(e) {
      w <<- c(w, conditionMessage(e)); invokeRestart("muffleWarning")
    })
    list(img = img, w = w)
  }
  ref <- lapply(names(plots), function(k) png_bytes(plots[[k]](explicit[[k]])))
  stock <- lapply(names(plots), function(k) warns(plots[[k]](plain[[k]]())))
  for (i in seq_along(plots)) {
    # built at the device's size (raster mode depends on it)
    p <- plots[[i]](explicit[[i]])
    invisible(png_bytes(p))
    expect_identical(p@layers[[1]]$last_reduction$mode, "raster", label = names(plots)[i])
  }
  # on: the same pixels as the explicit layer, the stock geom class and
  # ggplot2's own missing-values warning
  local({
    local_enabled(line_rows = 1e4)
    for (i in seq_along(plots)) {
      k <- names(plots)[i]
      p <- plots[[k]](plain[[k]]())
      got <- warns(p)
      expect_identical(got$img, ref[[i]], label = k)
      expect_true(p@layers[[1]]$ggfast_swapped, label = k)
      expect_identical(p@layers[[1]]$last_reduction$mode, "raster", label = k)
      expect_identical(class(p@layers[[1]]$geom), class(plain[[k]]()$geom), label = k)
      expect_identical(got$w, stock[[i]]$w, label = k)
    }
    # raster mode is decided per build: a smooth line keeps its M4 rows
    sm <- data.frame(x = seq_len(4e4), y = sin(seq_len(4e4) / 4000))
    p <- ggplot(sm, aes(x, y)) + geom_line()
    expect_true(swapped(p))
    expect_identical(p@layers[[1]]$last_reduction$mode, "rows")
  })
  # untouched: below the threshold and with the switch for lines off, the
  # stock picture byte for byte
  local({
    local_enabled(line_rows = 1e5)
    for (i in seq_along(plots)) {
      k <- names(plots)[i]
      p <- plots[[k]](plain[[k]]())
      expect_false(swapped(p), label = k)
      expect_identical(png_bytes(p), stock[[i]]$img, label = k)
    }
  })
  local({
    local_enabled(lines = FALSE, line_rows = 1e4)
    for (i in seq_along(plots)) {
      k <- names(plots)[i]
      expect_identical(png_bytes(plots[[k]](plain[[k]]())), stock[[i]]$img, label = k)
    }
  })
  # off: stock again
  expect_false(ggfast_enabled())
  for (i in seq_along(plots)) {
    k <- names(plots)[i]
    expect_identical(png_bytes(plots[[k]](plain[[k]]())), stock[[i]]$img, label = k)
  }
})

test_that("ggfast_enable(raster =) sets how switched lines, steps and paths are drawn", {
  d <- walk_data(4e4)
  set.seed(4)
  d$u <- d$x + runif(nrow(d))
  w2 <- data.frame(x = cumsum(rnorm(4e4)), y = cumsum(rnorm(4e4)))
  plots <- list(line = function() ggplot(d, aes(x, y)) + geom_line(),
                step = function() ggplot(d, aes(u, y)) + geom_step(),
                path = function() ggplot(w2, aes(x, y)) + geom_path())
  explicit <- list(line = function(r) ggplot(d, aes(x, y)) + geom_line_fast(raster = r),
                   step = function(r) ggplot(d, aes(u, y)) + geom_step_fast(raster = r),
                   path = function(r) ggplot(w2, aes(x, y)) + geom_path_fast(raster = r))
  mode_after_draw <- function(p) {
    img <- png_bytes(p)   # built at the device's size
    list(img = img, mode = p@layers[[1]]$last_reduction$mode)
  }
  for (r in list(FALSE, TRUE, NA)) {
    want <- if (isFALSE(r)) "rows" else "raster"
    ref <- lapply(explicit, function(f) png_bytes(f(r)))
    # the argument wins over the option
    withr::with_options(list(ggfast.raster = if (isFALSE(r)) TRUE else FALSE), {
      local({
        local_enabled(line_rows = 1e4, raster = r)
        for (k in names(plots)) {
          p <- plots[[k]]()
          got <- mode_after_draw(p)
          lab <- paste(k, format(r))
          expect_true(p@layers[[1]]$ggfast_swapped, label = lab)
          expect_identical(got$mode, want, label = lab)
          expect_identical(got$img, ref[[k]], label = lab)
        }
      })
    })
  }
  # the default is the option, read when ggfast_enable() is called
  local({
    withr::local_options(ggfast.raster = FALSE)
    local_enabled(line_rows = 1e4)
    p <- plots$line()
    expect_identical(mode_after_draw(p)$mode, "rows")
  })
  expect_error(ggfast_enable(raster = "yes"), "must be NA, TRUE or FALSE")
  withr::with_options(list(ggfast.raster = 2), {
    expect_error(ggfast_enable(), "ggfast.raster")
  })
  expect_false(ggfast_enabled())
})

test_that("a stacked area made while enabled is stock again after disable", {
  st <- stack_data(5000)
  stock <- png_bytes(ggplot(st, aes(x, y, fill = g)) + geom_area())
  ggfast_enable(line_rows = 1e4, quiet = TRUE)
  on.exit(ggfast_disable())
  p <- ggplot(st, aes(x, y, fill = g)) + geom_area()
  fast <- png_bytes(p)
  expect_true(p@layers[[1]]$ggfast_swapped)
  expect_false(is.null(p@layers[[1]]$last_reduction))
  expect_false(identical(p@layers[[1]]$position, p@layers[[1]]$ggfast_position))
  ggfast_disable()
  expect_identical(png_bytes(p), stock)
  expect_identical(p@layers[[1]]$position, p@layers[[1]]$ggfast_position)
})

# ---- binned layers ----------------------------------------------------------

bins_data <- function(n = 3e4) {
  set.seed(4)
  data.frame(x = rnorm(n), y = rnorm(n), w = rpois(n, 2),
             g = sample(c("a", "b", "c"), n, TRUE), f = sample(c("p", "q"), n, TRUE))
}

# layer_data() of p, built while the switch is in its current state.
ld_quiet <- function(p) suppressWarnings(suppressMessages(layer_data(p)))

test_that("decision table: binned layers", {
  d <- bins_data()
  # marks off: geom_col() and geom_bar(stat = "identity") are small marks
  local_enabled(bin_rows = 1e4, marks = FALSE)
  expect_true(swapped(ggplot(d, aes(x)) + geom_histogram(bins = 20)))
  expect_true(swapped(ggplot(d, aes(x, fill = g)) + geom_histogram(bins = 20, position = "dodge")))
  expect_true(swapped(ggplot(d, aes(y = x)) + geom_histogram(bins = 20) + coord_polar()))
  expect_true(swapped(ggplot(d, aes(x)) + stat_bin(bins = 20)))
  expect_true(swapped(ggplot(d, aes(x, y)) + geom_bin_2d(bins = 20) + facet_wrap(~f)))
  expect_true(swapped(ggplot(d, aes(x, y)) + stat_bin_2d(bins = 20)))
  skip_if_not_installed("hexbin")
  expect_true(swapped(ggplot(d, aes(x, y, weight = w)) + geom_hex(bins = 20)))
  expect_false(swapped(ggplot(d[1:5000, ], aes(x)) + geom_histogram(bins = 20)))  # below threshold
  # not wrapped: other geoms or stats, and the fast layers themselves
  expect_true(swapped(ggplot(d, aes(x)) + geom_bar(stat = "bin", bins = 20)))
  expect_true(swapped(ggplot(d, aes(x, y)) + geom_tile(stat = "bin2d", bins = 20)))
  # geom_histogram(stat = "count") is GeomBar + StatCount: a count layer
  expect_true(swapped(ggplot(d, aes(g)) + suppressWarnings(geom_histogram(stat = "count"))))
  for (l in list(geom_freqpoly(stat = "count"), geom_point(stat = "count"),
                 geom_point(stat = "bin2d"), geom_col(), geom_bar(stat = "identity"),
                 geom_point(stat = "binhex"), geom_histogram_fast(), geom_bin_2d_fast(),
                 geom_hex_fast(), geom_freqpoly_fast(), geom_ribbon(stat = "bin"),
                 geom_bar_fast(), geom_count_fast(), geom_line(stat = "sum"))) {
    expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]], l)
  }
})

test_that("frequency polygons and stat_bin() lines, steps, areas and points", {
  d <- bins_data()
  cases <- list(
    list(ggplot(d, aes(x, colour = g)), function() geom_freqpoly(bins = 25)),
    list(ggplot(d, aes(x, weight = w)) + facet_wrap(~f, scales = "free"),
         function() geom_freqpoly(binwidth = 0.2, boundary = 0)),
    list(ggplot(d, aes(x)), function() stat_bin(geom = "line", bins = 20)),
    list(ggplot(d, aes(x, colour = g)), function() stat_bin(geom = "step", bins = 20)),
    list(ggplot(d, aes(x, fill = g)), function() stat_bin(geom = "area", bins = 20)),
    list(ggplot(d, aes(x)), function() stat_bin(geom = "point", bins = 20)),
    list(ggplot(d, aes(x)), function() geom_line(stat = "bin", bins = 20)),
    list(ggplot(d, aes(x)), function() geom_area(stat = "bin", bins = 20)),
    list(ggplot(d, aes(x)), function() geom_point(stat = "bin", bins = 20)))
  stock <- lapply(cases, function(cs) ld_quiet(cs[[1]] + cs[[2]]()))
  # on: binned in Rust, never wrapped as a line, area or point layer
  local_enabled(bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4)
  for (i in seq_along(cases)) {
    p <- cases[[i]][[1]] + cases[[i]][[2]]()
    expect_identical(p@layers[[1]]$ggfast_auto, "bins")
    expect_identical(ld_quiet(p), stock[[i]])
    st <- ggfast:::bins_last_build(p@layers[[1]])
    expect_identical(st$mode, "reduced")
    expect_gt(st$rust, 0L)
    expect_identical(st$stock, 0L)
    expect_true(p@layers[[1]]$ggfast_swapped)
  }
  expect_false(swapped(ggplot(d[1:5000, ], aes(x)) + geom_freqpoly(bins = 20)))  # below threshold
  # bins off, lines, areas and points on: left alone
  ggfast_enable(bins = FALSE, bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4, quiet = TRUE)
  for (i in seq_along(cases)) {
    l <- cases[[i]][[2]]()
    p <- cases[[i]][[1]] + l
    expect_identical(p@layers[[1]], l)
    expect_identical(ld_quiet(p), stock[[i]])
  }
  # off: left alone
  ggfast_disable()
  l <- geom_freqpoly(bins = 25)
  expect_identical((ggplot(d, aes(x)) + l)@layers[[1]], l)
})

test_that("geom_hex() is left alone when hexbin is not installed", {
  local_enabled(bin_rows = 1e4)
  local_mocked_bindings(requireNamespace = function(package, ...) package != "hexbin",
                        .package = "base")
  l <- geom_hex()
  expect_identical((ggplot(bins_data(), aes(x, y)) + l)@layers[[1]], l)
})

test_that("enabled binned layers give the stock layer data, through the Rust path", {
  d <- bins_data()
  cases <- list(
    list(ggplot(d, aes(x, fill = g)), function() geom_histogram(bins = 25)),
    list(ggplot(d, aes(x, weight = w)) + facet_wrap(~f, scales = "free"),
         function() geom_histogram(binwidth = 0.2, boundary = 0)),
    list(ggplot(d, aes(x, y)), function() geom_bin_2d(bins = 15)))
  if (requireNamespace("hexbin", quietly = TRUE)) {
    cases <- c(cases, list(list(ggplot(d, aes(x, y)), function() geom_hex(bins = 15))))
  }
  stock <- lapply(cases, function(cs) ld_quiet(cs[[1]] + cs[[2]]()))
  local_enabled(bin_rows = 1e4)
  for (i in seq_along(cases)) {
    p <- cases[[i]][[1]] + cases[[i]][[2]]()
    expect_identical(ld_quiet(p), stock[[i]])
    st <- ggfast:::bins_last_build(p@layers[[1]])
    expect_identical(st$mode, "reduced")
    expect_gt(st$rust, 0L)
    expect_identical(st$stock, 0L)
    expect_true(p@layers[[1]]$ggfast_swapped)
  }
})

test_that("binned switch on, off, and plots made in one state built in the other", {
  d <- bins_data()
  stock <- ld_quiet(ggplot(d, aes(x)) + geom_histogram(bins = 30))
  local_enabled(lines = FALSE, points = FALSE, bins = FALSE, paths = TRUE, bin_rows = 1e4)
  expect_false(ggfast_enabled("bins"))
  l <- geom_histogram(bins = 30)
  expect_identical((ggplot(d, aes(x)) + l)@layers[[1]], l)
  ggfast_enable(bins = TRUE, lines = FALSE, points = FALSE, bin_rows = 1e4, quiet = TRUE)
  expect_true(ggfast_enabled("bins"))
  p <- ggplot(d, aes(x)) + geom_histogram(bins = 30)
  expect_true(swapped(p))
  ggfast_disable()
  expect_false(swapped(p))                        # made while on, built while off
  expect_identical(ld_quiet(p), stock)
  expect_identical(p@layers[[1]]$stat, ggplot2::StatBin)
})

test_that("a failing binned fast path falls back to the stock layer", {
  d <- bins_data()
  stock <- ld_quiet(ggplot(d, aes(x)) + geom_histogram(bins = 30))
  ggfast:::compat_reset()
  invisible(ggfast:::bins_ok("hist"))
  local_enabled(bin_rows = 1e4)
  local_mocked_bindings(bins_reduce = function(...) stop("simulated"))
  p <- ggplot(d, aes(x)) + geom_histogram(bins = 30)
  expect_message(ld <- suppressWarnings(layer_data(p)), "fast path failed: simulated")
  expect_identical(ld, stock)
  expect_false(p@layers[[1]]$ggfast_swapped)
  expect_identical(p@layers[[1]]$stat, ggplot2::StatBin)
  ggfast:::compat_reset()
})

# ---- count layers -------------------------------------------------------------

test_that("count layers: switched on, left alone off and below the threshold", {
  d <- bins_data()
  d$xr <- round(d$x)
  d$yr <- round(d$y)
  cases <- list(
    list(ggplot(d, aes(g, fill = f)), function() geom_bar(position = "dodge")),
    list(ggplot(d, aes(xr, weight = w)) + facet_wrap(~f, scales = "free"),
         function() geom_bar()),
    list(ggplot(d, aes(y = g)), function() stat_count()),
    list(ggplot(d, aes(g, y = after_stat(prop), group = 1)), function() geom_bar()),
    list(ggplot(d, aes(xr, yr, colour = g)), function() geom_count()),
    list(ggplot(d, aes(xr, yr)), function() stat_sum()),
    list(ggplot(d, aes(g, f)), function() geom_point(stat = "sum")))
  stock <- lapply(cases, function(cs) ld_quiet(cs[[1]] + cs[[2]]()))
  # on (with every other switch on too): counted in Rust, never wrapped as a
  # point layer
  local_enabled(bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4)
  for (i in seq_along(cases)) {
    p <- cases[[i]][[1]] + cases[[i]][[2]]()
    expect_identical(p@layers[[1]]$ggfast_auto, "bins")
    expect_identical(ld_quiet(p), stock[[i]])
    st <- ggfast:::bins_last_build(p@layers[[1]])
    expect_identical(st$mode, "reduced")
    expect_gt(st$rust, 0L)
    expect_true(p@layers[[1]]$ggfast_swapped)
  }
  # below the threshold: the stock stat counts, same data
  small <- d[1:5000, ]
  p <- ggplot(small, aes(g)) + geom_bar()
  expect_false(swapped(p))
  expect_identical(p@layers[[1]]$stat, ggplot2::StatCount)
  expect_identical(ld_quiet(p), ld_quiet(ggplot(small, aes(g)) + geom_bar()))
  expect_false(swapped(ggplot(small, aes(xr, yr)) + geom_count()))
  # bins off, every other switch on: left alone
  ggfast_enable(bins = FALSE, bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4, quiet = TRUE)
  for (i in seq_along(cases)) {
    l <- cases[[i]][[2]]()
    p <- cases[[i]][[1]] + l
    expect_identical(p@layers[[1]], l)
    expect_identical(ld_quiet(p), stock[[i]])
  }
  # off: left alone
  ggfast_disable()
  l <- geom_bar()
  expect_identical((ggplot(d, aes(g)) + l)@layers[[1]], l)
  l <- geom_count()
  expect_identical((ggplot(d, aes(xr, yr)) + l)@layers[[1]], l)
})

# ---- density layers -----------------------------------------------------------

test_that("decision table: density layers", {
  d <- bins_data()
  local_enabled(density_rows = 1e4, line_rows = 1e4, point_rows = 1e4)
  expect_true(swapped(ggplot(d, aes(x)) + geom_density()))
  expect_true(swapped(ggplot(d, aes(x, fill = g)) + geom_density(position = "stack")))
  expect_true(swapped(ggplot(d, aes(x)) + stat_density()))
  expect_true(swapped(ggplot(d, aes(x)) + geom_line(stat = "density")))
  expect_true(swapped(ggplot(d, aes(x)) + geom_area(stat = "density")))
  expect_false(swapped(ggplot(d[1:5000, ], aes(x)) + geom_density()))  # below threshold
  skip_if_not_installed("MASS")
  expect_true(swapped(ggplot(d, aes(x, y)) + geom_density_2d()))
  expect_true(swapped(ggplot(d, aes(x, y)) + geom_density_2d_filled() + facet_wrap(~f)))
  expect_true(swapped(ggplot(d, aes(x, y)) +
                        stat_density_2d(geom = "raster", aes(fill = after_stat(density)),
                                        contour = FALSE)))
  # never wrapped as line / area / point layers, never the fast layers again
  for (l in list(geom_density_fast(), geom_density_2d_fast(), geom_density_2d_filled_fast(),
                 geom_ribbon(stat = "density", aes(ymin = 0, ymax = after_stat(density))),
                 stat_density_2d(geom = "polygon"))) {
    expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]], l)
  }
})

test_that("enabled density layers give the stock layer data, through the Rust path", {
  d <- bins_data()
  cases <- list(
    list(ggplot(d, aes(x, fill = g)), function() geom_density(position = "stack")),
    list(ggplot(d, aes(x, weight = w)) + facet_wrap(~f, scales = "free"),
         function() geom_density(bounds = c(-1, Inf), adjust = 0.5)),
    list(ggplot(d, aes(x, colour = g)), function() geom_line(stat = "density", n = 100)),
    list(ggplot(d, aes(y = x)), function() stat_density(geom = "area")))
  if (requireNamespace("MASS", quietly = TRUE)) {
    cases <- c(cases, list(
      list(ggplot(d, aes(x, y)), function() geom_density_2d(n = 40)),
      list(ggplot(d, aes(x, y)) + facet_wrap(~g), function() geom_density_2d_filled(bins = 5))))
  }
  stock <- lapply(cases, function(cs) ld_quiet(cs[[1]] + cs[[2]]()))
  local_enabled(density_rows = 1e4, line_rows = 1e4, point_rows = 1e4)
  for (i in seq_along(cases)) {
    p <- cases[[i]][[1]] + cases[[i]][[2]]()
    expect_identical(p@layers[[1]]$ggfast_auto, "density")
    expect_true(ggfast:::dens_close(ld_quiet(p), stock[[i]]))
    st <- ggfast:::bins_last_build(p@layers[[1]])
    expect_identical(st$mode, "reduced")
    expect_gt(st$rust, 0L)
    expect_identical(st$stock, 0L)
    expect_true(p@layers[[1]]$ggfast_swapped)
  }
  # density off, everything else on: left alone (and never a line or area swap)
  ggfast_enable(density = FALSE, density_rows = 1e4, line_rows = 1e4, point_rows = 1e4,
                quiet = TRUE)
  expect_false(ggfast_enabled("density"))
  for (i in seq_along(cases)) {
    l <- cases[[i]][[2]]()
    p <- cases[[i]][[1]] + l
    expect_identical(p@layers[[1]], l)
    expect_identical(ld_quiet(p), stock[[i]])
  }
})

test_that("density switch: made while on, built while off; and a failing fast path", {
  d <- bins_data()
  stock <- ld_quiet(ggplot(d, aes(x)) + geom_density())
  local_enabled(density_rows = 1e4)
  p <- ggplot(d, aes(x)) + geom_density()
  expect_true(swapped(p))
  ggfast_disable()
  expect_false(swapped(p))
  expect_identical(ld_quiet(p), stock)
  expect_identical(p@layers[[1]]$stat, ggplot2::StatDensity)
  ggfast:::compat_reset()
  invisible(ggfast:::dens_ok("density"))
  ggfast_enable(density_rows = 1e4, quiet = TRUE)
  local_mocked_bindings(bins_reduce = function(...) stop("simulated"))
  p <- ggplot(d, aes(x)) + geom_density()
  expect_message(ld <- suppressWarnings(layer_data(p)), "fast path failed: simulated")
  expect_identical(ld, stock)
  expect_false(p@layers[[1]]$ggfast_swapped)
  ggfast:::compat_reset()
})

# ---- summary layers -------------------------------------------------------------

test_that("summary layers: switched on, left alone off, below the threshold, unsupported", {
  d <- bins_data()
  d$xr <- round(d$x)
  exact <- list(
    list(ggplot(d, aes(g, y, fill = f)), function() geom_boxplot()),
    list(ggplot(d, aes(y, g)) + facet_wrap(~f), function() geom_boxplot(notch = TRUE)),
    list(ggplot(d, aes(g, y)), function() stat_boxplot()),
    list(ggplot(d, aes(xr, y, colour = g)), function() stat_summary(fun = median, geom = "line")),
    list(ggplot(d, aes(g, y)), function() stat_summary(fun = max, geom = "point")),
    list(ggplot(d, aes(g, y)), function() stat_summary(fun.min = min, fun.max = max,
                                                       geom = "linerange")))
  # means (sums of doubles) and violin densities (see dens_close()): compared
  # to 1e-9
  inexact <- list(
    list(ggplot(d, aes(g, y, fill = f)), function() geom_violin(quantiles = 0.5)),
    list(ggplot(d, aes(g, y)), function() stat_ydensity()),
    list(ggplot(d, aes(g, y)), function() stat_summary()),
    list(ggplot(d, aes(xr, y)), function() stat_summary(fun = mean, geom = "line")))
  cases <- c(exact, inexact)
  is_exact <- seq_along(cases) <= length(exact)
  stock <- lapply(cases, function(cs) ld_quiet(cs[[1]] + cs[[2]]()))
  # on (with every other switch on too): computed in Rust, never wrapped as a
  # line or point layer
  local_enabled(bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4, summary_rows = 1e4)
  for (i in seq_along(cases)) {
    p <- cases[[i]][[1]] + cases[[i]][[2]]()
    expect_identical(p@layers[[1]]$ggfast_auto, "summaries")
    if (is_exact[i]) {
      expect_identical(ld_quiet(p), stock[[i]])
    } else {
      expect_true(ggfast:::dens_close(ld_quiet(p), stock[[i]]))
    }
    st <- ggfast:::bins_last_build(p@layers[[1]])
    expect_identical(st$mode, "reduced")
    expect_gt(st$rust, 0L)
    expect_true(p@layers[[1]]$ggfast_swapped)
  }
  # a summary function of the user's own: left alone
  l <- stat_summary(fun = function(v) mean(v))
  expect_identical((ggplot(d, aes(g, y)) + l)@layers[[1]], l)
  # a weighted boxplot: wrapped, drawn by the stock stat, silently
  p <- ggplot(d, aes(g, y, weight = w)) + geom_boxplot()
  expect_no_message(suppressWarnings(layer_data(p)))
  expect_identical(ggfast:::bins_last_build(p@layers[[1]])$mode, "full")
  # below the threshold: the stock stat, same data
  small <- d[1:5000, ]
  p <- ggplot(small, aes(g, y)) + geom_boxplot()
  expect_false(swapped(p))
  expect_identical(p@layers[[1]]$stat, ggplot2::StatBoxplot)
  expect_identical(ld_quiet(p), ld_quiet(ggplot(small, aes(g, y)) + geom_boxplot()))
  expect_false(swapped(ggplot(small, aes(g, y)) + stat_summary(fun = median)))
  # summaries off, every other switch on: left alone
  ggfast_enable(summaries = FALSE, bin_rows = 1e4, line_rows = 1e4, point_rows = 1e4,
                quiet = TRUE)
  for (i in seq_along(cases)) {
    l <- cases[[i]][[2]]()
    p <- cases[[i]][[1]] + l
    expect_identical(p@layers[[1]], l)
    expect_identical(ld_quiet(p), stock[[i]])
  }
  # off: left alone
  ggfast_disable()
  l <- geom_boxplot()
  expect_identical((ggplot(d, aes(g, y)) + l)@layers[[1]], l)
  l <- stat_summary(fun = median)
  expect_identical((ggplot(d, aes(g, y)) + l)@layers[[1]], l)
  l <- geom_violin()
  expect_identical((ggplot(d, aes(g, y)) + l)@layers[[1]], l)
})
