library(ggplot2)

# geom_path_fast() raster mode: the kernel reproduces ragg's stroking (AGG
# outline + cell coverage), so these tests compare against ragg pixel by
# pixel.

pi_walk <- function(n, seed = 3, groups = 1L) {
  set.seed(seed)
  data.frame(x = cumsum(rnorm(n)), y = cumsum(rnorm(n)),
             g = rep(letters[seq_len(groups)], length.out = n),
             f = rep(c("p", "q"), each = ceiling(n / 2))[seq_len(n)])
}

pi_render <- function(p, w = 500, h = 350, res = 72) {
  f <- withr::local_tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = res)
  tryCatch(print(p), finally = grDevices::dev.off())
  png::readPNG(f) * 255
}

# Alpha byte of nativeRaster ints (alpha 128 over black is INT_MIN, i.e. NA
# in R, but a valid pixel for the device).
pi_alpha8 <- function(nr) {
  a <- bitwAnd(bitwShiftR(nr, 24L), 255L)
  a[is.na(nr)] <- 128L
  a
}

pi_mode <- function(p) p@layers[[1]]$last_reduction$mode

# Alpha channel of a polyline drawn by ragg on a transparent device, and the
# same from path_ink_raw() (map = identity onto the device pixels).
pi_ragg_alpha <- function(x, y, lwd, cap = "butt", w = 60, h = 40, alpha = 1) {
  f <- withr::local_tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = 72, background = "transparent")
  grid::grid.newpage()
  grid::pushViewport(grid::viewport(xscale = c(0, w), yscale = c(h, 0), clip = "on"))
  grid::grid.lines(x, y, default.units = "native",
                   gp = grid::gpar(lwd = lwd, lineend = cap, linejoin = "round",
                                   col = grDevices::rgb(0, 0, 0, alpha)))
  grDevices::dev.off()
  matrix(as.integer(round(png::readPNG(f)[, , 4] * 255)), h, w)
}
pi_kernel_alpha <- function(x, y, lwd, cap = "butt", w = 60, h = 40, alpha = 1,
                            group = integer(), order = 1L) {
  nr <- ggfast:::path_ink_raw(as.double(x), as.double(y), as.integer(group), as.integer(order),
                              rep(c(0, 0, 0, alpha), length(order)),
                              rep(lwd * 72 / 96 / 2, length(order)),
                              match(cap, c("butt", "round", "square")) - 1L,
                              c(0, 1, 0, 0, 0, 1, 0, w, 0, h), as.integer(w), as.integer(h),
                              c(0, 0), FALSE)
  matrix(pi_alpha8(nr), h, w, byrow = TRUE)
}

test_that("path_ink_raw: exact coverage on hand-built strokes", {
  # horizontal butt stroke 3 px wide on whole pixels: rows 4-6, columns 2-7
  a <- pi_kernel_alpha(c(2, 8), c(5.5, 5.5), lwd = 3 * 96 / 72, w = 10, h = 10)
  want <- matrix(0L, 10, 10); want[5:7, 3:8] <- 255L
  expect_identical(a, want)
  # half width 0.5 centred at y = 5.25: a quarter of row 4, three quarters
  # of row 5 (AGG: 64 and 192 of 256 subpixel rows)
  a <- pi_kernel_alpha(c(2, 8), c(5.25, 5.25), lwd = 96 / 72, w = 10, h = 10)
  expect_identical(a[5:6, 4], c(64L, 192L))
  expect_identical(sum(a[c(1:4, 7:10), ]), 0L)
  # square caps extend by the half width, round caps add half discs
  sq <- pi_kernel_alpha(c(3, 7), c(5, 5), lwd = 2 * 96 / 72, cap = "square", w = 10, h = 10)
  expect_identical(sq[5:6, 3:8], matrix(255L, 2, 6))
  rd <- pi_kernel_alpha(c(3, 7), c(5, 5), lwd = 2 * 96 / 72, cap = "round", w = 10, h = 10)
  expect_true(all(rd[5:6, 3] > 0 & rd[5:6, 3] < 255))
  # NA splits pieces: two overlapping pieces composite (alpha 0.5 twice =
  # 0.75), one self-overlapping piece is filled once (0.5)
  two <- pi_kernel_alpha(c(1, 9, NA, 5, 5), c(5, 5, NA, 1, 9), lwd = 2 * 96 / 72,
                         alpha = 0.5, w = 10, h = 10)
  one <- pi_kernel_alpha(c(1, 9, 5, 5), c(5, 5, 1, 9), lwd = 2 * 96 / 72,
                         alpha = 0.5, w = 10, h = 10)
  expect_identical(two[5, 5], 191L)
  expect_identical(one[5, 5], 128L)
  expect_identical(one[5, 2], 128L)
  # groups are drawn in the order given
  nr <- ggfast:::path_ink_raw(c(1, 9, 5, 5), c(5, 5, 1, 9), c(1L, 1L, 2L, 2L), c(2L, 1L),
                              c(1, 0, 0, 1, 0, 0, 1, 1), c(1, 1), 0L,
                              c(0, 1, 0, 0, 0, 1, 0, 10, 0, 10), 10L, 10L, c(0, 0), FALSE)
  m <- matrix(nr, 10, 10, byrow = TRUE)
  # group 2 (red) first, group 1 (blue) on top
  expect_identical(bitwAnd(m[5, 5], 0xFFFFFFL), 0xFF0000L)
})

test_that("path_ink_raw matches ragg's stroke of small polylines exactly", {
  set.seed(11)
  for (cap in c("butt", "round", "square")) for (lwd in c(0.7, 1.42, 4, 11)) {
    x <- c(-5, runif(40, 0, 60), 70); y <- c(20, runif(40, 0, 40), 35)
    expect_identical(pi_kernel_alpha(x, y, lwd, cap), pi_ragg_alpha(x, y, lwd, cap),
                     label = paste(cap, lwd))
  }
  # sharp turns, a reversal, repeated and nearly repeated vertices
  x <- c(5, 30, 6, 30, 30, 30 + 1e-15, 50, 10, 55)
  y <- c(5, 6, 8, 30, 30, 30, 5, 20, 20.5)
  for (lwd in c(1, 6)) {
    expect_identical(pi_kernel_alpha(x, y, lwd), pi_ragg_alpha(x, y, lwd), label = lwd)
  }
})

test_that("raster mode draws a random walk exactly like geom_path()", {
  # Measured 2026-12-07 (macOS, ragg): identical PNGs for one opaque
  # colour, at every panel offset and both resolutions below (but see the
  # alpha 128 note). Where pieces
  # or groups of different colour or alpha < 1 overlap, the image is
  # composited in floating point and ragg composites each piece in 8 bits:
  # max 3 levels per channel. The panel edges are clipped as ragg clips.
  d <- pi_walk(2e4, groups = 3L)
  base <- theme_minimal()
  for (res in c(72, 144)) for (sh in c(0, 0.3, 0.7)) {
    # the first ragg render at a new resolution in a session can lay out
    # text differently (font metrics cached from the previous resolution)
    if (sh == 0) pi_render(ggplot(d[1:10, ], aes(x, y)) + geom_path() + base, res = res)
    th <- base + theme(plot.margin = margin(5.5 + sh, 5.5 + sh * 0.6, 5.5 + sh, 5.5 + sh))
    lab <- paste("res", res, "shift", sh)
    p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100) + th
    A <- pi_render(ggplot(d, aes(x, y)) + geom_path() + th, res = res)
    B <- pi_render(p, res = res)
    expect_identical(pi_mode(p), "raster")
    # identical except where the coverage is exactly 128 of 255: black at
    # alpha 128 cannot be stored in a nativeRaster (it is NA_integer_), so
    # it is stored with red 1, one level off in red
    expect_lte(max(abs(A - B)), 1, label = lab)
    expect_identical(A[, , -1], B[, , -1], label = lab)
    q <- ggplot(d, aes(x, y, colour = g)) + geom_path_fast(raster = TRUE, n_bins = 100, alpha = 0.6) + th
    A <- pi_render(ggplot(d, aes(x, y, colour = g)) + geom_path(alpha = 0.6) + th, res = res)
    B <- pi_render(q, res = res)
    expect_lte(max(abs(A - B)), 3 + 3, label = lab)
  }
  # black at alpha 0.5 (raster pixels with alpha 128 over black)
  pi_render(ggplot(d[1:10, ], aes(x, y)) + geom_path())
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100, colour = "black", alpha = 0.5)
  A <- pi_render(ggplot(d, aes(x, y)) + geom_path(colour = "black", alpha = 0.5))
  expect_lte(max(abs(A - pi_render(p))), 2)
})

test_that("raster mode: facets, coord_flip, zoom, limits, log scales, NA and Inf", {
  d <- pi_walk(2e4)
  d$x[seq(500, 2e4, by = 3000)] <- NA
  d$y[7000] <- Inf
  l <- transform(d, x = exp(x / 50))
  cases <- list(
    facets = list(d, aes(x, y), facet_wrap(~f, scales = "free")),
    flip = list(d, aes(x, y), coord_flip()),
    zoom = list(d, aes(x, y), coord_cartesian(xlim = c(-40, 40), ylim = c(-60, 20))),
    limits = list(d, aes(x, y), scale_x_continuous(limits = c(-40, 40))),
    log = list(l, aes(x, y), scale_x_log10()),
    lw_round = list(d, aes(x, y), NULL))
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    extra <- if (nm == "lw_round") list(linewidth = 1.7, lineend = "round") else list()
    p_stock <- ggplot(cs[[1]], cs[[2]]) + do.call(geom_path, extra) + cs[[3]]
    p_fast <- ggplot(cs[[1]], cs[[2]]) + do.call(geom_path_fast, c(extra, raster = TRUE, n_bins = 100)) + cs[[3]]
    A <- suppressWarnings(pi_render(p_stock))
    B <- suppressWarnings(pi_render(p_fast))
    expect_identical(pi_mode(p_fast), "raster", label = nm)
    # Inf rows map to the panel edge in floating point here and in grid:
    # measured max 1 level
    expect_lte(max(abs(A - B)), 2, label = nm)
  }
  # the same "Removed rows" warning as geom_path(), at draw time
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100) + scale_x_continuous(limits = c(-40, 40))
  w_fast <- character()
  withCallingHandlers(pi_render(p), warning = function(w) {
    w_fast <<- c(w_fast, conditionMessage(w)); invokeRestart("muffleWarning")
  })
  w_stock <- character()
  withCallingHandlers(pi_render(ggplot(d, aes(x, y)) + geom_path() + scale_x_continuous(limits = c(-40, 40))),
                      warning = function(w) {
                        w_stock <<- c(w_stock, conditionMessage(w)); invokeRestart("muffleWarning")
                      })
  expect_identical(sub("geom_path_fast", "geom_path", w_fast), w_stock)
  expect_length(w_fast, 1L)
})

test_that("raster mode hands ggplot2 a few rows, independent of the data size", {
  for (n in c(2e4, 2e5)) {
    d <- pi_walk(n, groups = 3L)
    p <- ggplot(d, aes(x, y, colour = g)) + geom_path_fast(raster = TRUE, n_bins = 100) + facet_wrap(~f)
    ld <- layer_data(p)
    r <- p@layers[[1]]$last_reduction
    # two rows per panel for the position scales, one per group and panel
    expect_lte(r$n_out, 2 * 2 + 3 * 2)
    expect_identical(nrow(ld), r$n_out)
    expect_identical(r$n_in, as.integer(n))
    expect_identical(sort(unique(ld$colour)), sort(unique(layer_data(
      ggplot(d[1:10, ], aes(x, y, colour = g)) + geom_path())$colour)))
  }
})

test_that("auto mode: a random walk is drawn as an image, a smooth path as rows", {
  withr::local_options(ggfast.raster = NA)
  # with no device open the layer assumes 2000 x 1250 px: the image is used
  # when the kernel keeps more than 156250 rows and more than n / 16
  t <- seq(0, 6 * pi, length.out = 3e5)
  sp <- data.frame(x = sin(t) * (1 + t / 20), y = cos(1.5 * t) * (1 + t / 30))
  p <- ggplot(sp, aes(x, y)) + geom_path_fast()
  invisible(ggplot_build(p))
  expect_identical(pi_mode(p), "rows")
  w <- pi_walk(3e5)
  p <- ggplot(w, aes(x, y)) + geom_path_fast()
  invisible(ggplot_build(p))
  expect_identical(pi_mode(p), "raster")
  expect_gt(p@layers[[1]]$last_reduction$n_kernel, 3e5 / 16)
  p <- ggplot(w, aes(x, y)) + geom_path_fast(raster = FALSE)
  invisible(ggplot_build(p))
  expect_identical(pi_mode(p), "rows")
  expect_error(geom_path_fast(raster = "yes"), "raster")
})

test_that("unsupported combinations draw the kernel rows, with one message", {
  d <- pi_walk(2e4)
  d$z <- seq_len(nrow(d))
  cases <- list(
    linetype = list(aes(x, y), list(linetype = "dashed"), "linetype other than solid"),
    mapped_linetype = list(aes(x, y, linetype = f), list(), "mapped linetype"),
    arrow = list(aes(x, y), list(arrow = grid::arrow()), "arrows"),
    mitre = list(aes(x, y), list(linejoin = "mitre"), "linejoin"),
    colour_varies = list(aes(x, y, colour = z), list(), "colour that varies within a group"),
    position = list(aes(x, y), list(position = position_nudge(x = 1)), "position"))
  for (nm in names(cases)) {
    ggfast:::compat_reset()
    cs <- cases[[nm]]
    p <- ggplot(d, cs[[1]]) + do.call(geom_path_fast, c(cs[[2]], raster = TRUE, n_bins = 100))
    expect_message(ld <- layer_data(p), cs[[3]], label = nm)
    expect_identical(pi_mode(p), "rows", label = nm)
    expect_identical(nrow(ld), p@layers[[1]]$last_reduction$n_out, label = nm)
  }
  # alpha below 1 and a colour constant within each group are supported
  p <- ggplot(d, aes(x, y, colour = f)) + geom_path_fast(raster = TRUE, n_bins = 100, alpha = 0.4)
  expect_no_message(layer_data(p))
  expect_identical(pi_mode(p), "raster")
  ggfast:::compat_reset()
})

test_that("draw time: clip = 'off' and a non-solid theme linetype draw the kernel rows", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  d <- pi_walk(2e4)
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 200) +
    coord_cartesian(clip = "off")
  expect_message(g <- layer_grob(p)[[1]], "does not clip")
  expect_false(inherits(g, "ggfast_path_ink"))
  idx <- path_ref(d$x, d$y, windows = list(`1` = c(range(d$x), range(d$y))), nx = 200, ny = 200)
  expect_identical(length(g$x), length(idx))
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100) +
    theme(geom = element_geom(linetype = "dotted"))
  expect_message(g <- layer_grob(p)[[1]], "not solid")
  expect_false(inherits(g, "ggfast_path_ink"))
})

test_that("C13 failing: raster mode is not used, with one message", {
  ggfast:::compat_reset()
  on.exit(ggfast:::compat_reset())
  local_mocked_bindings(compat_path_ink_probe = function() stop("simulated"), .package = "ggfast")
  d <- pi_walk(2e4)
  p <- ggplot(d, aes(x, y)) + geom_path_fast(raster = TRUE, n_bins = 100)
  expect_message(layer_data(p), "does not behave as expected")
  expect_identical(pi_mode(p), "rows")
})
