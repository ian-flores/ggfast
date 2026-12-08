library(ggplot2)

# geom_segment_fast(), geom_spoke_fast(), geom_rug_fast(), geom_rect_fast(),
# geom_tile_fast(), geom_col_fast(): the stock build, drawn as one image per
# panel. The kernels reproduce ragg (AGG cells for strokes, ragg's snapped
# rects), so these tests compare against ragg pixel by pixel.

mk_render <- function(p, w = 500, h = 350, res = 72) {
  f <- withr::local_tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = res)
  tryCatch(print(p), finally = grDevices::dev.off())
  png::readPNG(f) * 255
}

# Max channel difference per pixel between the stock and the fast plot, at
# several panel offsets (fonts put the panel at different sub-pixel
# positions on different platforms) and two resolutions.
mk_diffs <- function(stock, fast, res = c(72, 144)) {
  out <- numeric()
  for (r in res) {
    # warm up: the first render at a resolution can lay out text differently
    mk_render(ggplot(data.frame(x = 1, y = 1), aes(x, y)) + geom_point(), res = r)
    for (sh in c(0, 0.3, 0.7)) {
      th <- theme(plot.margin = margin(5.5 + sh, 5.5 + sh * 0.6, 5.5 + sh, 5.5 + sh))
      A <- suppressMessages(mk_render(stock + th, res = r))
      B <- suppressMessages(mk_render(fast + th, res = r))
      out[paste(r, sh)] <- max(abs(A - B))
    }
  }
  out
}

mk_grob <- function(p) layer_grob(p)[[1]]
is_image <- function(p) inherits(mk_grob(p), "ggfast_mark")

mk_segments <- function(n = 3000, seed = 1) {
  set.seed(seed)
  d <- data.frame(x = runif(n), y = runif(n), g = sample(letters[1:3], n, TRUE))
  d$xend <- d$x + rnorm(n, 0, 0.05)
  d$yend <- d$y + rnorm(n, 0, 0.05)
  d
}

# Alpha channel drawn by ragg on a transparent device inside a clipping
# viewport at a fractional position, and the same from the kernels.
mk_vp <- function(w, h) {
  L <- 3.3; R <- w - 2.6; Tp <- 2.2; B <- h - 3.7
  list(vp = grid::viewport(x = grid::unit(L / 72, "in"), y = grid::unit((h - B) / 72, "in"),
                           width = grid::unit((R - L) / 72, "in"),
                           height = grid::unit((B - Tp) / 72, "in"),
                           just = c("left", "bottom"), clip = "on"),
       dev = c(L, R - L, B, -(B - Tp), L, R, Tp, B))
}
mk_ragg_alpha <- function(draw, w, h) {
  f <- withr::local_tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = 72, background = "transparent")
  grid::grid.newpage()
  grid::pushViewport(mk_vp(w, h)$vp)
  draw()
  grDevices::dev.off()
  matrix(as.integer(round(png::readPNG(f)[, , 4] * 255)), h, w)
}
mk_alpha8 <- function(nr, w, h) {
  a <- bitwAnd(bitwShiftR(nr, 24L), 255L)
  a[is.na(nr)] <- 128L
  matrix(a, h, w, byrow = TRUE)
}

test_that("rect_ink_raw fills rects as ragg does: snapped corners, clipped edges", {
  set.seed(3)
  w <- 60L; h <- 40L
  n <- 40
  xmin <- runif(n, -0.2, 1); xmax <- xmin + runif(n, 0, 0.4)
  ymin <- runif(n, -0.2, 1); ymax <- ymin + runif(n, 0, 0.4)
  a <- mk_ragg_alpha(function() {
    grid::grid.rect(xmin, ymax, xmax - xmin, ymax - ymin, just = c("left", "top"),
                    default.units = "npc", gp = grid::gpar(fill = "black", col = NA))
  }, w, h)
  nr <- ggfast:::rect_ink_raw(xmin, xmax, ymin, ymax, 1L, c(0, 0, 0, 1), mk_vp(w, h)$dev,
                              w, h, c(0, 0), FALSE)
  expect_identical(mk_alpha8(nr, w, h), a)
  # one band or many: the same image
  expect_identical(ggfast:::rect_ink_raw(xmin, xmax, ymin, ymax, 1L, c(0, 0, 0, 1),
                                         mk_vp(w, h)$dev, w, h, c(0, 0), TRUE), nr)
  # missing corners, zero width and a missing colour draw nothing
  none <- ggfast:::rect_ink_raw(c(NA, 0.2, 0.3), c(0.5, 0.2, 0.6), c(0, 0, 0), c(1, 1, 1),
                                c(1L, 1L, 0L), c(0, 0, 0, 1), mk_vp(w, h)$dev, w, h,
                                c(0, 0), FALSE)
  expect_true(all(none == 0L))
})

test_that("segment_ink_raw strokes segments as ragg strokes lines", {
  set.seed(4)
  w <- 60L; h <- 40L
  for (cap in c("butt", "round", "square")) for (lwd in c(0.7, 1.42, 5)) {
    # one segment at a time: no overlap, so the coverage is ragg's exactly
    for (k in 1:4) {
      x <- runif(2, -0.2, 1.2); y <- runif(2, -0.2, 1.2)
      a <- mk_ragg_alpha(function() {
        grid::grid.segments(x[1], y[1], x[2], y[2], default.units = "npc",
                            gp = grid::gpar(lwd = lwd, lineend = cap, col = "black"))
      }, w, h)
      nr <- ggfast:::segment_ink_raw(x[1], y[1], x[2], y[2], 1L, c(0, 0, 0, 1),
                                     lwd * 72 / 96 / 2, match(cap, c("butt", "round", "square")) - 1L,
                                     mk_vp(w, h)$dev, w, h, c(0, 0), FALSE, FALSE)
      expect_identical(mk_alpha8(nr, w, h), a, label = paste(cap, lwd, k))
    }
  }
  # a zero-length segment draws nothing, as in ragg
  nr <- ggfast:::segment_ink_raw(0.5, 0.5, 0.5, 0.5, 1L, c(0, 0, 0, 1), 3, 2L,
                                 mk_vp(w, h)$dev, w, h, c(0, 0), FALSE, FALSE)
  expect_true(all(nr == 0L))
})

test_that("grouping equal rug strokes gives the image of drawing every one", {
  set.seed(5)
  w <- 200L; h <- 120L
  n <- 5e4
  x <- round(runif(n), 3)
  dev <- mk_vp(w, h)$dev
  for (cap in c(0L, 2L)) for (a in c(1, 0.3)) {
    one <- ggfast:::segment_ink_raw(x, rep(0, n), x, rep(0.05, n), 1L, c(0.2, 0.3, 0.4, a),
                                    0.7, cap, dev, w, h, c(0, 0), TRUE, FALSE)
    grouped <- ggfast:::segment_ink_raw(x, rep(0, n), x, rep(0.05, n), 1L, c(0.2, 0.3, 0.4, a),
                                        0.7, cap, dev, w, h, c(0, 0), TRUE, TRUE)
    # floating-point rounding only (log sums against repeated composites)
    expect_lte(max(abs(mk_alpha8(one, w, h) - mk_alpha8(grouped, w, h))), 1)
  }
})

test_that("geom_tile_fast() and stacked geom_col_fast() draw the stock pixels", {
  set.seed(6)
  gr <- expand.grid(x = 1:60, y = 1:40)
  gr$z <- rnorm(nrow(gr))
  # Measured 2026-12-08 (macOS, ragg): identical PNGs at every offset and
  # both resolutions (opaque fills cover whole pixels after ragg's rounding)
  expect_true(is_image(ggplot(gr, aes(x, y, fill = z)) + geom_tile_fast()))
  expect_true(all(mk_diffs(ggplot(gr, aes(x, y, fill = z)) + geom_tile(),
                           ggplot(gr, aes(x, y, fill = z)) + geom_tile_fast()) == 0))
  dc <- data.frame(x = rep(1:300, 3), y = runif(900, -0.3, 1), g = rep(c("a", "b", "c"), each = 300))
  expect_true(all(mk_diffs(ggplot(dc, aes(x, y, fill = g)) + geom_col(),
                           ggplot(dc, aes(x, y, fill = g)) + geom_col_fast()) == 0))
  # flipped, filled bars
  expect_true(all(mk_diffs(ggplot(dc, aes(y, x, fill = g)) + geom_col(position = "fill"),
                           ggplot(dc, aes(y, x, fill = g)) + geom_col_fast(position = "fill"),
                           res = 72) == 0))
})

test_that("translucent and overlapping rects stay within a few levels", {
  d <- mk_segments(300)
  # translucent tiles cut by the panel edge: one composite per pixel (1)
  gr <- expand.grid(x = 1:60, y = 1:40)
  gr$z <- rnorm(nrow(gr))
  ex <- list(scale_x_continuous(expand = c(0, 0)), scale_y_continuous(expand = c(0, 0)))
  expect_lte(max(mk_diffs(ggplot(gr, aes(x, y, fill = z)) + geom_tile(alpha = 0.7) + ex,
                          ggplot(gr, aes(x, y, fill = z)) + geom_tile_fast(alpha = 0.7) + ex)),
             1 + 1)
  # overlapping translucent rects: ragg composites in 8 bits, the image in
  # floating point (measured max 3)
  m <- aes(xmin = x, xmax = xend, ymin = y, ymax = yend, fill = g)
  expect_lte(max(mk_diffs(ggplot(d, m) + geom_rect(alpha = 0.4),
                          ggplot(d, m) + geom_rect_fast(alpha = 0.4))), 3 + 3)
})

test_that("segments, spokes and rugs match the stock layers within a few levels", {
  d <- mk_segments()
  m <- aes(x, y, xend = xend, yend = yend)
  # Measured 2026-12-08 (macOS, ragg): one opaque colour max 2 (overlapping
  # anti-aliased edges), three colours with alpha 0.5 max 4, rug max 3,
  # rug with alpha 0.3 max 5
  expect_lte(max(mk_diffs(ggplot(d, m) + geom_segment(), ggplot(d, m) + geom_segment_fast())),
             2 + 2)
  expect_lte(max(mk_diffs(ggplot(d, aes(x, y, xend = xend, yend = yend, colour = g)) +
                            geom_segment(alpha = 0.5, linewidth = 1.2, lineend = "square"),
                          ggplot(d, aes(x, y, xend = xend, yend = yend, colour = g)) +
                            geom_segment_fast(alpha = 0.5, linewidth = 1.2, lineend = "square"),
                          res = 72)), 4 + 3)
  d$angle <- d$x * 6; d$radius <- d$y / 20
  ms <- aes(x, y, angle = angle, radius = radius)
  expect_lte(max(mk_diffs(ggplot(d, ms) + geom_spoke(), ggplot(d, ms) + geom_spoke_fast(),
                          res = 72)), 2 + 2)
  expect_lte(max(mk_diffs(ggplot(d, aes(x, y)) + geom_rug(),
                          ggplot(d, aes(x, y)) + geom_rug_fast())), 3 + 2)
  expect_lte(max(mk_diffs(ggplot(d, aes(x, y)) + geom_rug(alpha = 0.3, sides = "trbl",
                                                          length = unit(3, "mm")),
                          ggplot(d, aes(x, y)) + geom_rug_fast(alpha = 0.3, sides = "trbl",
                                                               length = unit(3, "mm")),
                          res = 72)), 5 + 3)
  # facets, coord_flip, zoom with Inf ends
  d$f <- rep(c("p", "q"), length.out = nrow(d))
  d$xend[1:20] <- Inf
  for (extra in list(facet_wrap(~f), coord_flip(), coord_cartesian(xlim = c(0.2, 0.6)))) {
    expect_lte(max(mk_diffs(ggplot(d, m) + geom_segment() + extra,
                            ggplot(d, m) + geom_segment_fast() + extra, res = 72)), 2 + 2)
  }
  expect_lte(max(mk_diffs(ggplot(d, aes(x, y)) + geom_rug() + coord_flip(),
                          ggplot(d, aes(x, y)) + geom_rug_fast() + coord_flip(), res = 72)),
             3 + 2)
})

test_that("the layer data and warnings are the stock layer's", {
  d <- mk_segments(500)
  d$x[3] <- NA
  m <- aes(x, y, xend = xend, yend = yend, colour = g)
  expect_identical(layer_data(ggplot(d, m) + geom_segment_fast()),
                   layer_data(ggplot(d, m) + geom_segment()))
  w_stock <- tryCatch(mk_grob(ggplot(d, m) + geom_segment()), warning = conditionMessage)
  w_fast <- tryCatch(mk_grob(ggplot(d, m) + geom_segment_fast()), warning = conditionMessage)
  expect_identical(w_fast, w_stock)
  dc <- data.frame(x = rep(1:50, 3), y = runif(150, -1, 1), g = rep(c("a", "b", "c"), each = 50))
  for (pos in c("stack", "fill")) {
    expect_equal(layer_data(ggplot(dc, aes(x, y, fill = g)) + geom_col_fast(position = pos)),
                 layer_data(ggplot(dc, aes(x, y, fill = g)) + geom_col(position = pos)),
                 tolerance = 1e-12)
  }
  # the overlap warning of position_stack()
  ov <- data.frame(x = c(1, 1, 1.5, 2), y = 1:4)
  expect_warning(layer_data(ggplot(ov, aes(x, y)) + geom_col_fast(width = 1)),
                 "non-overlapping")
})

test_that("panels the image cannot draw are drawn by the stock geom, with a message", {
  ggfast:::compat_reset()
  d <- mk_segments(200)
  m <- aes(x, y, xend = xend, yend = yend)
  cases <- list(
    list(ggplot(d, m) + geom_segment_fast(arrow = arrow()), "arrows"),
    list(ggplot(d, m) + geom_segment_fast(linetype = 2), "linetype"),
    list(ggplot(d, m) + geom_segment_fast() + coord_polar(), "non-linear"),
    list(ggplot(d, m) + geom_segment_fast() + coord_cartesian(clip = "off"), "does not clip"),
    list(ggplot(d, aes(x, y)) + geom_rug_fast(outside = TRUE), "outside"),
    list(ggplot(d, aes(xmin = x, xmax = xend, ymin = y, ymax = yend)) +
           geom_rect_fast(colour = "black"), "border"))
  for (cs in cases) {
    expect_message(g <- mk_grob(cs[[1]]), cs[[2]])
    expect_false(inherits(g, "ggfast_mark"))
  }
  # a border drawn with linewidth 0 or linetype "blank" is no border
  r <- aes(xmin = x, xmax = xend, ymin = y, ymax = yend)
  expect_true(is_image(ggplot(d, r) + geom_rect_fast(colour = "black", linewidth = 0)))
  expect_true(is_image(ggplot(d, r) + geom_rect_fast(colour = "black", linetype = "blank")))
  # dodged bars keep the stock position, and are drawn as an image
  dc <- data.frame(x = rep(1:5, 2), y = 1:10, g = rep(c("a", "b"), each = 5))
  l <- geom_col_fast(position = "dodge")
  expect_s3_class(l$position, "PositionDodge")
  expect_true(is_image(ggplot(dc, aes(x, y, fill = g)) + l))
})

test_that("a failed ggplot2 check draws the stock geoms; a failed stack check stacks as stock", {
  ggfast:::compat_reset()
  withr::defer(ggfast:::compat_reset())
  local_mocked_bindings(compat_marks_probe = function() stop("probe"))
  d <- mk_segments(200)
  expect_message(g <- mk_grob(ggplot(d, aes(x, y, xend = xend, yend = yend)) +
                                geom_segment_fast()), "check failed")
  expect_false(inherits(g, "ggfast_mark"))
  ggfast:::compat_reset()
  local_mocked_bindings(stack_fast_probe_bars = function() FALSE)
  l <- geom_col_fast()
  expect_identical(class(l$position), class(ggplot2::PositionStack))
})

test_that("ggfast_enable(): small marks switch above mark_rows, once, and only plain ones", {
  ggfast_enable(quiet = TRUE, marks = TRUE, mark_rows = 1000)
  withr::defer(ggfast_disable())
  d <- mk_segments(3000)
  m <- aes(x, y, xend = xend, yend = yend)
  p <- ggplot(d, m) + geom_segment()
  expect_identical(p@layers[[1]]$ggfast_auto, "marks")
  expect_true(is_image(p))
  expect_true(p@layers[[1]]$ggfast_swapped)
  # below the threshold: the stock geom
  q <- ggplot(d[1:500, ], m) + geom_segment()
  expect_false(is_image(q))
  expect_false(q@layers[[1]]$ggfast_swapped)
  # each mark geom with stat identity; others untouched
  dc <- data.frame(x = rep(1:1000, 2), y = runif(2000), g = rep(c("a", "b"), each = 1000))
  for (l in list(geom_rug(), geom_rect(aes(xmin = x, xmax = xend, ymin = y, ymax = yend)),
                 geom_spoke(aes(angle = x, radius = 0.01)))) {
    expect_identical((ggplot(d, aes(x, y)) + l)@layers[[1]]$ggfast_auto, "marks")
  }
  pc <- ggplot(dc, aes(x, y, fill = g)) + geom_col()
  expect_identical(pc@layers[[1]]$ggfast_auto, "marks")
  expect_true(is_image(pc))
  expect_equal(layer_data(pc), layer_data(ggplot(dc, aes(x, y, fill = g)) + geom_col_fast()),
               tolerance = 1e-12)
  pb <- ggplot(dc, aes(x, y, fill = g)) + geom_bar(stat = "identity")
  expect_identical(pb@layers[[1]]$ggfast_auto, "marks")
  gr <- expand.grid(x = 1:50, y = 1:30)
  expect_identical((ggplot(gr, aes(x, y)) + geom_tile())@layers[[1]]$ggfast_auto, "marks")
  # other stats are not marks (geom_bar() counts; summaries; densities)
  expect_false(identical((ggplot(dc, aes(x)) + geom_bar())@layers[[1]]$ggfast_auto, "marks"))
  expect_null((ggplot(d, aes(x, y)) + geom_segment(stat = "unique"))@layers[[1]]$ggfast_auto)
  # a fast layer is never wrapped again
  expect_null((ggplot(d, m) + geom_segment_fast())@layers[[1]]$ggfast_auto)
  # a switched panel the image cannot draw is drawn by the stock geom, silently
  expect_no_message(g <- mk_grob(ggplot(d, m) + geom_segment(arrow = arrow())))
  expect_false(inherits(g, "ggfast_mark"))
  # the same pixels as the explicit layer
  expect_identical(mk_render(ggplot(gr, aes(x, y, fill = x * y)) + geom_tile()),
                   mk_render(ggplot(gr, aes(x, y, fill = x * y)) + geom_tile_fast()))
  # switch off: built as stock; marks = FALSE leaves the layers alone
  ggfast_disable()
  expect_false(is_image(p))
  ggfast_enable(quiet = TRUE, marks = FALSE, mark_rows = 1000)
  expect_null((ggplot(d, m) + geom_segment())@layers[[1]]$ggfast_auto)
  expect_false(ggfast_enabled("marks"))
})
