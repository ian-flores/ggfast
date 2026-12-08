library(ggplot2)

# geom_point_fast() with a continuous colour ("value" mode) or set size /
# alpha / shape / stroke ("ink" mode): rasterised at device resolution when
# drawn. Compared against geom_point() rendered by ragg.

# The first ragg render after a change of resolution can lay text out with
# metrics cached at the previous resolution (seen as a panel 7 px shorter
# at 72 dpi after a 150 dpi device, in stock plots too), so a throwaway
# plot is drawn first whenever the resolution changes.
.render_res <- new.env()
render_arr <- function(p, w = 500, h = 400, res = 72) {
  if (!identical(.render_res$res, res)) {
    f0 <- tempfile(fileext = ".png")
    ragg::agg_png(f0, w, h, res = res)
    tryCatch(print(ggplot(data.frame(x = 1, y = 1), aes(x, y)) + geom_point() +
                     labs(colour = "z")), finally = grDevices::dev.off())
    unlink(f0)
    .render_res$res <- res
  }
  f <- tempfile(fileext = ".png")
  ragg::agg_png(f, w, h, res = res)
  tryCatch(print(p), finally = grDevices::dev.off())
  on.exit(unlink(f))
  png::readPNG(f)
}

# Panel interior (panel box from the stock image minus its outer pixel
# ring: ragg clips every point at the panel edge separately, the raster
# once, so edge pixels with partly clipped points can differ).
# A panel background no anti-aliased grey text can produce, so the panel is
# found exactly (the default grey92 also occurs at the edges of axis text).
# Legend keys inherit panel.background in theme_grey(), so they get another
# colour: otherwise the box below would stretch from the panel to the
# legend and take in the panel's edge pixels.
th_panel <- theme(panel.background = element_rect(fill = "#D2E6F0", colour = NA),
                  legend.key = element_rect(fill = "white", colour = NA))
interior <- function(img, bg = "#D2E6F0") {
  rgb <- grDevices::col2rgb(bg)[, 1] / 255
  m <- abs(img[, , 1] - rgb[1]) < 0.5 / 255 & abs(img[, , 2] - rgb[2]) < 0.5 / 255 &
    abs(img[, , 3] - rgb[3]) < 0.5 / 255
  if (!any(m)) {
    box <- panel_box(img)
  } else {
    r <- range(which(rowSums(m) > 0)); c <- range(which(colSums(m) > 0))
    box <- list(rows = r[1]:r[2], cols = c[1]:c[2])
    # one panel: no stretch of 12 or more columns without the background
    # inside the box (grid lines are narrower)
    gaps <- rle(colSums(m[, box$cols, drop = FALSE]) > 0)
    stopifnot(!any(!gaps$values & gaps$lengths >= 12))
  }
  # drop the outer ring: a pixel the panel edge crosses gets the partial
  # coverage of every point clipped there composited once per point by
  # ragg, but only once for the image
  list(rows = box$rows[-c(1, length(box$rows))], cols = box$cols[-c(1, length(box$cols))])
}

# Per-pixel largest channel difference (0-255) over the panel interior.
interior_diff <- function(A, B) {
  ib <- interior(A)
  apply(abs(A[ib$rows, ib$cols, 1:3] - B[ib$rows, ib$cols, 1:3]), 1:2, max) * 255
}

# Fewer variants when testthat runs as on CRAN (R CMD check): the full sets
# run under devtools::test().
full_run <- identical(Sys.getenv("NOT_CRAN"), "true")

# ---- continuous colour ----------------------------------------------------

pd_data <- function(n, seed = 5) {
  set.seed(seed)
  data.frame(x = rnorm(n), y = rnorm(n), z = rexp(n), f = sample(c("a", "b"), n, TRUE))
}

# oob_squish() from the scales package, without depending on it
squish_finite <- function(x, range = c(0, 1), only.finite = TRUE) {
  f <- is.finite(x)
  x[f] <- pmin(pmax(x[f], min(range)), max(range))
  x
}

test_that("value 'last' at 72 dpi draws exactly what geom_point(shape = '.') draws", {
  # at 72 dpi a "." point is ragg's 1 x 1 px rectangle snapped to the pixel
  # holding the position, i.e. one bin per pixel with the last point on top
  d <- pd_data(4000)
  d$z[1:50] <- NA
  d$z[51:60] <- Inf
  d$z[61:70] <- -1
  scales <- list(
    default = NULL,
    viridis_log = scale_colour_viridis_c(transform = "log10"),
    limits_censor = scale_colour_gradient(limits = c(0.2, 2)),
    limits_squish = scale_colour_gradient(limits = c(0.2, 2), oob = squish_finite),
    na_value_na = scale_colour_continuous(na.value = NA),
    binned = scale_colour_binned())
  if (!full_run) scales <- scales[c("viridis_log", "limits_censor", "na_value_na")]
  for (nm in names(scales)) {
    sc <- scales[[nm]]
    stock <- ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".") + sc
    fast <- ggplot(d, aes(x, y, colour = z)) + geom_point_fast(colour_fun = "last") + sc
    A <- suppressWarnings(render_arr(stock))
    B <- suppressWarnings(render_arr(fast))
    # identical when measured; a position within rounding of a pixel edge
    # could land in the neighbouring pixel on another platform
    expect_gt(mean(A == B), 0.9999, label = nm)
  }
  # facets and a second panel size
  stock <- ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".") + facet_wrap(~f)
  fast <- ggplot(d, aes(x, y, colour = z)) + geom_point_fast(colour_fun = "last") + facet_wrap(~f)
  expect_gt(mean(suppressWarnings(render_arr(stock, 700, 350)) ==
                 suppressWarnings(render_arr(fast, 700, 350))), 0.9999)
})

# Positions on a coarse grid (distinct pixels), each repeated with random z.
grid_data <- function(reps = 7, seed = 2) {
  set.seed(seed)
  pos <- expand.grid(x = seq(0, 1, length.out = 15), y = seq(0, 1, length.out = 11))
  d <- pos[rep(seq_len(nrow(pos)), each = reps), ]
  d$z <- round(runif(nrow(d), 1, 100), 3)
  d$z[sample(nrow(d), 40)] <- NA
  d$z[d$x == 0 & d$y == 0] <- NA  # one position with only missing values
  d
}

test_that("value mean / min / max: per-pixel summary through the colour scale", {
  d <- grid_data()
  for (fun in if (full_run) c("mean", "min", "max") else "mean") {
    agg <- stats::aggregate(z ~ x + y, data = d, na.action = stats::na.pass,
                            FUN = function(v) {
                              v <- v[!is.na(v)]
                              if (!length(v)) NA_real_ else match.fun(fun)(v)
                            })
    lim <- range(d$z, na.rm = TRUE)
    for (sc in list(scale_colour_viridis_c(limits = lim),
                    scale_colour_viridis_c(limits = lim, transform = "log10"))) {
      # the reference: one "." point per position with the summary value;
      # summaries of a log scale are taken on the log values
      if (!identical(sc$get_transformation()$name, "identity")) {
        agg <- stats::aggregate(z ~ x + y, data = d, na.action = stats::na.pass,
                                FUN = function(v) {
                                  v <- v[!is.na(v)]
                                  if (!length(v)) NA_real_ else 10^match.fun(fun)(log10(v))
                                })
      }
      A <- render_arr(ggplot(agg, aes(x, y, colour = z)) + geom_point(shape = ".") + sc)
      B <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point_fast(colour_fun = fun) + sc)
      # means are summed in a different order than R's mean(): allow one
      # level per channel (hex colours of nearly equal values)
      expect_lte(max(abs(A - B)) * 255, 1 + 1e-9)
      expect_gt(mean(A == B), 0.999)
    }
  }
})

test_that("missing values do not poison a pixel's mean; all-missing pixel gets na.value", {
  d <- data.frame(x = c(0, 0, 0, 1, 1, 0.5), y = c(0, 0, 0, 1, 1, 0.5),
                  z = c(1, NA, 3, NA, NA, 2))
  p <- ggplot(d, aes(x, y, colour = z)) + geom_point_fast() +
    scale_colour_gradient(low = "#000000", high = "#FF0000", na.value = "#00FF00")
  render_arr(p)
  st <- p@layers[[1]]$geom_params$ggfast_store
  nr <- unclass(st$last_raster[["1"]])
  cols <- unique(nr[nr != 0])
  native <- function(x) ggfast:::colours_to_native(x)
  sc <- scale_colour_gradient(low = "#000000", high = "#FF0000")
  sc$train(c(1, 3))
  # (1 + 3) / 2 = 2: the same colour as the point with z = 2
  expect_setequal(cols, native(c(sc$map(2), "#00FF00")))
  expect_identical(sum(nr == native("#00FF00")), 1L)
  expect_identical(sum(nr == native(sc$map(2))), 2L)
})

test_that("value mode: legend equals geom_point()'s; layer data is tiny", {
  d <- pd_data(2e4)
  scs <- list(NULL, scale_colour_viridis_c(transform = "log10"),
              scale_colour_gradient(limits = c(0, 1), name = "zed"), scale_colour_binned())
  if (!full_run) scs <- scs[2:3]
  for (sc in scs) {
    stock <- ggplot(d, aes(x, y, colour = z)) + geom_point() + sc
    fast <- ggplot(d, aes(x, y, colour = z)) + geom_point_fast() + sc
    expect_identical(get_guide_data(fast, "colour"), get_guide_data(stock, "colour"))
    gs <- ggplotGrob(stock); gf <- ggplotGrob(fast)
    lg <- function(g) g$grobs[[grep("^guide-box-right", g$layout$name)]]
    A <- render_arr(stock); B <- render_arr(fast)
    box <- panel_box(A)
    right <- (max(box$cols) + 2):dim(A)[2]
    expect_identical(A[, right, ], B[, right, ])
    expect_identical(get_labs(fast)$colour, get_labs(stock)$colour)
  }
  b <- ggplot_build(ggplot(d, aes(x, y, colour = z)) + geom_point_fast())
  expect_lte(nrow(b$data[[1]]), 4)
  # scales trained on the true data range
  expect_equal(b$layout$panel_params[[1]]$x$continuous_range,
               range(d$x) + c(-1, 1) * 0.05 * diff(range(d$x)))
})

test_that("value mode at 150 and 300 dpi: one device pixel per position", {
  skip_on_cran()
  d <- grid_data(reps = 1)
  d$z[is.na(d$z)] <- 50
  for (res in c(150, 300)) {
    sc <- scale_colour_viridis_c()
    wh <- round(c(5, 3.5) * res)
    A <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".") + sc + th_panel,
                    wh[1], wh[2], res = res)
    fast <- ggplot(d, aes(x, y, colour = z)) + geom_point_fast() + sc + th_panel
    B <- render_arr(fast, wh[1], wh[2], res = res)
    g <- last_draw_geometry(fast@layers[[1]])
    expect_identical(c(g$ratio_w, g$ratio_h), c(1, 1))
    # every pixel the fast layer draws is inside the stock "." square of the
    # same position (1.5 or 3 px wide, snapped), with the same colour
    # same legend and layout, no visible points
    blank <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".", alpha = 0) +
                          sc + th_panel, wh[1], wh[2], res = res)
    ib <- interior(A)
    fb <- B[ib$rows, ib$cols, 1:3]
    drawn <- apply(abs(fb - blank[ib$rows, ib$cols, 1:3]) > 0.5 / 255, 1:2, any)
    expect_identical(sum(drawn), nrow(d))
    same <- apply(abs(fb - A[ib$rows, ib$cols, 1:3]) < 0.5 / 255, 1:2, all)
    expect_true(all(same[drawn]))
  }
})

test_that("value mode on large data matches geom_point(shape = '.') exactly", {
  skip_on_cran()
  set.seed(8)
  n <- 3e5
  d <- data.frame(x = rnorm(n), y = rnorm(n))
  d$z <- d$x * d$y + rnorm(n, sd = 0.3)
  sc <- scale_colour_viridis_c()
  A <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".") + sc, 1600, 1000)
  B <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point_fast(colour_fun = "last") + sc,
                  1600, 1000)
  # positions on a pixel boundary up to rounding could land in the
  # neighbouring pixel in either renderer; none did when measured
  expect_gt(mean(A == B), 0.99999)
})

# ---- set size / alpha / shape ----------------------------------------------

isolated_check <- function(d, res, s, sh, a) {
  wh <- round(c(3.5, 2.5) * res)
  A <- render_arr(ggplot(d, aes(x, y)) + geom_point(size = s, shape = sh, alpha = a) + th_panel,
                  wh[1], wh[2], res)
  B <- render_arr(ggplot(d, aes(x, y)) + geom_point_fast(size = s, shape = sh, alpha = a) +
                    th_panel, wh[1], wh[2], res)
  info <- paste("res", res, "size", s, "shape", sh, "alpha", a)
  # measured: at most 14 (ragg rounds polygon vertices to 1/256 px and
  # coverage to 8 bits; the footprint tables place the centre in 1/32 px
  # steps, 1/16 px for points over 24 px in radius). Headroom: other
  # platforms place the panel at other sub-pixel offsets.
  expect_lte(max(interior_diff(A, B)), 24, label = info)
  # ink extent: the same total ink within 1 percent
  inkA <- sum(1 - A[, , 2]); inkB <- sum(1 - B[, , 2])
  expect_lt(abs(inkA - inkB) / inkA, 0.01, label = info)
}

test_that("isolated points match geom_point() (sizes, shapes, alpha, dpi)", {
  set.seed(3)
  d <- data.frame(x = runif(25), y = runif(25))
  for (res in c(72, 150)) for (sh in if (full_run || res == 72) c(19, 16, 20) else 19) {
    isolated_check(d, res, if (res == 72) 4 else 1.5, sh, 0.3)
  }
  # shape "." (ragg snaps it to whole pixels): exact
  for (res in c(72, 150)) {
    wh <- round(c(3.5, 2.5) * res)
    A <- render_arr(ggplot(d, aes(x, y)) + geom_point(shape = ".", alpha = 0.5) + th_panel,
                    wh[1], wh[2], res)
    B <- render_arr(ggplot(d, aes(x, y)) + geom_point_fast(shape = ".", alpha = 0.5) + th_panel,
                    wh[1], wh[2], res)
    expect_lte(max(interior_diff(A, B)), 1)
  }
})

test_that("isolated points match geom_point() on the full grid of sizes and dpi", {
  skip_on_cran()
  set.seed(3)
  d <- data.frame(x = runif(25), y = runif(25))
  for (res in c(72, 150, 300)) for (s in c(0.5, 1.5, 4, 8)) for (sh in list(19, 16, 20)) {
    for (a in c(1, 0.3)) isolated_check(d, res, s, sh, a)
  }
  isolated_check(d, 72, 3, "circle", 0.5)
  isolated_check(d, 72, 3, 19, NA)
})

test_that("exact overlaps: coverage is 1 - (1 - alpha)^n", {
  # n black points at one position on white: the centre pixel's ink
  ink_at_centre <- function(layer) {
    p <- ggplot(data.frame(x = 0.5, y = 0.5), aes(x, y)) + layer +
      scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
      scale_y_continuous(limits = c(0, 1), expand = c(0, 0)) +
      theme_void() + theme(plot.margin = margin(0, 0, 0, 0))
    img <- render_arr(p, 201, 201)
    255 * (1 - img[101, 101, 1])
  }
  for (a in if (full_run) c(0.1, 0.3) else 0.3) for (k in c(1, 2, 5, 20)) {
    pts <- data.frame(x = rep(0.5, k), y = 0.5)
    fast <- ink_at_centre(geom_point_fast(data = pts, alpha = a, size = 4, colour = "black"))
    stock <- ink_at_centre(geom_point(data = pts, alpha = a, size = 4, colour = "black"))
    exact <- 255 * (1 - (1 - round(a * 255) / 255)^k)
    expect_lte(abs(fast - exact), 1, label = paste(a, k))
    # ragg rounds to 8 bits after every point; measured up to 3 levels here
    expect_lte(abs(stock - exact), 4, label = paste(a, k))
  }
})

test_that("several colours in one pixel are composited in data order", {
  centre <- function(layer) {
    p <- ggplot(data.frame(x = 0.5, y = 0.5), aes(x, y)) + layer +
      scale_colour_manual(values = c(r = "#FF0000", b = "#0000FF"), guide = "none") +
      scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
      scale_y_continuous(limits = c(0, 1), expand = c(0, 0)) +
      theme_void() + theme(plot.margin = margin(0, 0, 0, 0))
    255 * render_arr(p, 201, 201)[101, 101, 1:3]
  }
  for (ord in list(c("r", "b", "b"), c("b", "r", "b"), c("b", "b", "r"))) {
    pts <- data.frame(x = 0.5, y = 0.5, g = ord)
    fast <- centre(geom_point_fast(aes(colour = g), data = pts, alpha = 0.5, size = 4))
    stock <- centre(geom_point(aes(colour = g), data = pts, alpha = 0.5, size = 4))
    expect_lte(max(abs(fast - stock)), 2, label = paste(ord, collapse = ""))
  }
  # and the order matters
  f1 <- centre(geom_point_fast(aes(colour = g), data = data.frame(x = 0.5, y = 0.5, g = c("r", "b")),
                               alpha = 0.5, size = 4))
  f2 <- centre(geom_point_fast(aes(colour = g), data = data.frame(x = 0.5, y = 0.5, g = c("b", "r")),
                               alpha = 0.5, size = 4))
  expect_gt(max(abs(f1 - f2)), 50)
})

test_that("ink mode: discrete colour, facets, limits, zoom and Inf positions", {
  d <- pd_data(1.5e4)
  d$x[1:5] <- Inf; d$y[6:10] <- -Inf
  cases <- list(
    colour_facets = list(aes(x, y, colour = f), facet_wrap(~f)),
    scale_limits = list(aes(x, y), scale_x_continuous(limits = c(-1, 2))),
    zoom = list(aes(x, y, colour = f), coord_cartesian(xlim = c(-1, 1))),
    flip = list(aes(x, y, colour = f), coord_flip()))
  if (!full_run) cases <- cases[c("colour_facets", "zoom")]
  # plot margins that move the panel edges by fractions of a pixel (fonts
  # do the same from platform to platform)
  shifts <- if (full_run) c(0, 0.3, 0.6, 0.9) else c(0, 0.6)
  for (nm in names(cases)) for (sh in shifts) {
    cs <- cases[[nm]]
    th <- th_panel + theme(plot.margin = margin(5.5 + sh, 5.5 + sh * 0.7, 5.5 + sh, 5.5 + sh))
    A <- suppressWarnings(render_arr(ggplot(d, cs[[1]]) + geom_point(size = 2, alpha = 0.3) +
                                       cs[[2]] + th, 700, 450))
    pb_fast <- ggplot(d, cs[[1]]) + geom_point_fast(size = 2, alpha = 0.3) + cs[[2]] + th
    B <- suppressWarnings(render_arr(pb_fast, 700, 450))
    lab <- paste(nm, "shift", sh)
    # outside the device pixels the layer's images cover (whole pixels
    # around each panel) every pixel is the same: legends, axes, strips
    boxes <- pb_fast@layers[[1]]$geom_params$ggfast_store$last_raster_box
    inside <- matrix(FALSE, dim(A)[1], dim(A)[2])
    for (bx in boxes) inside[bx[["rows1"]]:bx[["rows2"]], bx[["cols1"]]:bx[["cols2"]]] <- TRUE
    expect_identical(A[, , 1:3][rep(!inside, 3)], B[, , 1:3][rep(!inside, 3)], label = lab)
    for (pb in if (nm == "colour_facets") list(c(1, 350), c(351, 700)) else list(c(1, 700))) {
      Ap <- A[, pb[1]:pb[2], ]; Bp <- B[, pb[1]:pb[2], ]
      dd <- interior_diff(Ap, Bp)
      # measured over 15 panel offsets (macOS) and on Linux: max 6 to 8,
      # mean 0.2 to 0.7 (ragg's per-point 8-bit rounding in overlaps)
      expect_lte(max(dd), 16, label = lab)
      expect_lt(mean(dd), 1, label = lab)
    }
  }
})

test_that("ink mode legend keys equal geom_point()'s", {
  d <- pd_data(5e3)
  stock <- ggplot(d, aes(x, y, colour = f)) + geom_point(size = 3, alpha = 0.4)
  fast <- ggplot(d, aes(x, y, colour = f)) + geom_point_fast(size = 3, alpha = 0.4)
  expect_identical(get_guide_data(fast, "colour"), get_guide_data(stock, "colour"))
  A <- render_arr(stock); B <- render_arr(fast)
  right <- (max(panel_box(A)$cols) + 2):dim(A)[2]
  expect_identical(A[, right, ], B[, right, ])
  # no count legend in ink mode
  expect_null(get_guide_data(fast, "fill"))
})

test_that("ink mode on large random data stays within measured bounds", {
  skip_on_cran()
  set.seed(42)
  n <- 1e6
  d <- data.frame(x = rnorm(n), y = rnorm(n), g = factor(sample(c("a", "b", "c"), n, TRUE)))
  A <- render_arr(ggplot(d, aes(x, y)) + geom_point(alpha = 0.1) + th_panel, 1600, 1000)
  B <- render_arr(ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.1) + th_panel, 1600, 1000)
  dd <- interior_diff(A, B)
  # measured (macOS arm64): max 5, mean 0.52, 92 percent of pixels within 3.
  # ragg rounds to 8 bits after every point (its result stalls short of the
  # exact coverage in dense pixels); this layer rounds once.
  expect_lte(max(dd), 10)
  expect_lt(mean(dd), 1)
  expect_gt(mean(dd <= 3), 0.85)
  A <- render_arr(ggplot(d, aes(x, y, colour = g)) + geom_point(alpha = 0.2) + th_panel, 1600, 1000)
  B <- render_arr(ggplot(d, aes(x, y, colour = g)) + geom_point_fast(alpha = 0.2) + th_panel,
                  1600, 1000)
  dd <- interior_diff(A, B)
  # measured: max 7, mean 0.46, 98.7 percent within 3
  expect_lte(max(dd), 12)
  expect_lt(mean(dd), 1)
  expect_gt(mean(dd <= 3), 0.95)
})

# ---- continuous colour with discs; mapped size and alpha ---------------------

test_that("one point rasterised on its own equals the footprint tables", {
  # PointRaster (per-row radii) and circle_footprint() compute the same
  # exact areas; at a table's sub-pixel position they agree to float
  # rounding
  for (r in c(0.7, 1.7, 3.3, 7.2, 12.5, 23.4)) for (lw in c(0, 0.9, 2.5)) {
    fp <- ggfast:::point_footprint_raw(r, lw)
    q <- fp$q; side <- 2 * fp$k + 1
    for (ph in c(0, 17, q * q - 1)) {
      u <- (ph %% q + 0.5) / q; v <- (ph %/% q + 0.5) / q
      pr <- ggfast:::point_raster_raw(u, v, r, lw)
      off <- ph * side^2 + seq_len(side^2)
      expect_identical(pr$k, fp$k)
      expect_lt(max(abs(pr$cf - fp$cf[off]), abs(pr$cs - fp$cs[off])), 1e-4)
    }
  }
})

# n points with a mapped size: one size per point (more than 16 distinct
# radii: each point rasterised at its exact centre and radius) or a
# discrete size (few radii: footprint tables)
sized_check <- function(d, res, sh, a, kind, shift = 0) {
  wh <- round(c(3.5, 2.5) * res)
  th <- th_panel + theme(plot.margin = margin(5.5 + shift, 5.5 + shift * 0.7, 5.5 + shift,
                                              5.5 + shift))
  m <- if (kind == "cont") aes(x, y, size = s) else aes(x, y, size = g)
  sc <- if (kind == "cont") scale_size_identity() else
    scale_size_manual(values = c(a = 0.7, b = 3.1, c = 7.5))
  A <- render_arr(ggplot(d, m) + geom_point(shape = sh, alpha = a) + sc + th, wh[1], wh[2], res)
  B <- render_arr(ggplot(d, m) + geom_point_fast(shape = sh, alpha = a) + sc + th,
                  wh[1], wh[2], res)
  info <- paste("res", res, "shape", sh, "alpha", a, kind, "shift", shift)
  # measured (macOS, 72 / 150 / 300 dpi, two panel offsets): at most 3 for
  # points rasterised on their own (exact centre), at most 13 with the
  # tables (centre in 1/32 px steps, as for a set size)
  expect_lte(max(interior_diff(A, B)), if (kind == "cont") 8 else 24, label = info)
  inkA <- sum(1 - A[, , 2]); inkB <- sum(1 - B[, , 2])
  expect_lt(abs(inkA - inkB) / inkA, 0.01, label = info)
}

test_that("mapped size: isolated points of sizes 0.5 to 8 match geom_point()", {
  set.seed(3)
  d <- data.frame(x = runif(30), y = runif(30), s = seq(0.5, 8, length.out = 30),
                  g = factor(rep(c("a", "b", "c"), 10)))
  sized_check(d, 72, 19, 0.3, "cont")
  sized_check(d, 72, 19, 1, "disc")
  skip_on_cran()
  for (res in c(72, 150, 300)) for (sh in c(19, 16, 20)) for (a in c(1, 0.3)) {
    for (kind in c("cont", "disc")) sized_check(d, res, sh, a, kind, shift = if (a == 1) 0 else 0.4)
  }
})

test_that("mapped alpha: overlapping points composite in data order with their own alpha", {
  ink_at_centre <- function(layer) {
    p <- ggplot(data.frame(x = 0.5, y = 0.5), aes(x, y)) + layer +
      scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
      scale_y_continuous(limits = c(0, 1), expand = c(0, 0)) +
      scale_alpha_identity() +
      theme_void() + theme(plot.margin = margin(0, 0, 0, 0))
    img <- render_arr(p, 201, 201)
    255 * (1 - img[101, 101, 1])
  }
  pts <- data.frame(x = 0.5, y = 0.5, a = c(0.1, 0.5, 0.25, 0.8, 0.05))
  fast <- ink_at_centre(geom_point_fast(aes(alpha = a), data = pts, size = 4, colour = "black"))
  stock <- ink_at_centre(geom_point(aes(alpha = a), data = pts, size = 4, colour = "black"))
  exact <- 255 * (1 - prod(1 - round(pts$a * 255) / 255))
  expect_lte(abs(fast - exact), 1)
  expect_lte(abs(stock - exact), 4)
})

test_that("continuous colour with set alpha / size: discs in each point's own colour", {
  centre <- function(layer) {
    p <- ggplot(data.frame(x = 0.5, y = 0.5), aes(x, y)) + layer +
      scale_colour_gradient(low = "#FF0000", high = "#0000FF", guide = "none") +
      scale_x_continuous(limits = c(0, 1), expand = c(0, 0)) +
      scale_y_continuous(limits = c(0, 1), expand = c(0, 0)) +
      theme_void() + theme(plot.margin = margin(0, 0, 0, 0))
    255 * render_arr(p, 201, 201)[101, 101, 1:3]
  }
  for (z in list(c(0, 1, 0.5), c(1, 0, 0.2), c(0.5, 0.5, 1))) {
    pts <- data.frame(x = 0.5, y = 0.5, z = z)
    fast <- centre(geom_point_fast(aes(colour = z), data = pts, alpha = 0.5, size = 4))
    stock <- centre(geom_point(aes(colour = z), data = pts, alpha = 0.5, size = 4))
    expect_lte(max(abs(fast - stock)), 2, label = paste(z, collapse = " "))
  }
})

test_that("discs on large random data stay within measured bounds; legends equal", {
  skip_on_cran()
  set.seed(42)
  n <- 3e5
  d <- data.frame(x = rnorm(n), y = rnorm(n), z = rexp(n),
                  g = factor(sample(c("a", "b", "c"), n, TRUE)))
  cases <- list(
    colour_alpha = list(aes(x, y, colour = z), list(alpha = 0.1)),
    colour_size = list(aes(x, y, colour = z), list(size = 0.8)),
    size_alpha = list(aes(x, y, size = z), list(alpha = 0.05)),
    size_discrete_colour = list(aes(x, y, size = g, colour = z), list(alpha = 0.1)),
    alpha = list(aes(x, y, alpha = z), list(size = 0.5)),
    alpha_discrete = list(aes(x, y, alpha = g, colour = g), list(size = 0.5)))
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    A <- suppressWarnings(render_arr(ggplot(d, cs[[1]]) + do.call(geom_point, cs[[2]]) +
                                       th_panel, 1200, 800))
    pf <- ggplot(d, cs[[1]]) + do.call(geom_point_fast, cs[[2]]) + th_panel
    B <- suppressWarnings(render_arr(pf, 1200, 800))
    # everything outside the layer's image (legends, axes) is identical
    bx <- pf@layers[[1]]$geom_params$ggfast_store$last_raster_box[[1]]
    inside <- matrix(FALSE, dim(A)[1], dim(A)[2])
    inside[bx[["rows1"]]:bx[["rows2"]], bx[["cols1"]]:bx[["cols2"]]] <- TRUE
    expect_identical(A[, , 1:3][rep(!inside, 3)], B[, , 1:3][rep(!inside, 3)], label = nm)
    dd <- interior_diff(A, B)
    # measured at 1e6 points, 1600 x 1000 px (macOS): max 7 to 9, mean 0.3
    # to 1.2 (ragg's per-point 8-bit rounding in overlaps), 89 to 99
    # percent of pixels within 3
    expect_lte(max(dd), 16, label = nm)
    expect_lt(mean(dd), 2, label = nm)
    expect_gt(mean(dd <= 3), 0.8, label = nm)
  }
})

test_that("discs: facets, zoom, flip and panel offsets", {
  d <- pd_data(1.5e4)
  d$s <- d$z
  cases <- list(
    facets = list(aes(x, y, colour = z, size = s), facet_wrap(~f)),
    zoom = list(aes(x, y, alpha = z, colour = f), coord_cartesian(xlim = c(-1, 1))),
    flip = list(aes(x, y, size = f, colour = z), coord_flip()))
  if (!full_run) cases <- cases["facets"]
  shifts <- if (full_run) c(0, 0.3, 0.6, 0.9) else c(0, 0.6)
  for (nm in names(cases)) for (sh in shifts) {
    cs <- cases[[nm]]
    th <- th_panel + theme(plot.margin = margin(5.5 + sh, 5.5 + sh * 0.7, 5.5 + sh, 5.5 + sh))
    A <- suppressWarnings(render_arr(ggplot(d, cs[[1]]) + geom_point(stroke = 0.3) +
                                       cs[[2]] + th, 700, 450))
    pb_fast <- ggplot(d, cs[[1]]) + geom_point_fast(stroke = 0.3) + cs[[2]] + th
    B <- suppressWarnings(render_arr(pb_fast, 700, 450))
    lab <- paste(nm, "shift", sh)
    boxes <- pb_fast@layers[[1]]$geom_params$ggfast_store$last_raster_box
    inside <- matrix(FALSE, dim(A)[1], dim(A)[2])
    for (bx in boxes) inside[bx[["rows1"]]:bx[["rows2"]], bx[["cols1"]]:bx[["cols2"]]] <- TRUE
    expect_identical(A[, , 1:3][rep(!inside, 3)], B[, , 1:3][rep(!inside, 3)], label = lab)
    for (pb in if (nm == "facets") list(c(1, 350), c(351, 700)) else list(c(1, 700))) {
      dd <- interior_diff(A[, pb[1]:pb[2], ], B[, pb[1]:pb[2], ])
      expect_lte(max(dd), 24, label = lab)
      expect_lt(mean(dd), 1, label = lab)
    }
  }
})

test_that("mapped size / alpha scales: limits, oob, transforms, binned, NA", {
  d <- pd_data(4000)
  d$z[1:30] <- NA
  d$g <- factor(sample(c("p", "q", NA), nrow(d), TRUE))
  cases <- list(
    size_limits = list(aes(x, y, size = z), scale_size(limits = c(0.2, 2))),
    size_log = list(aes(x, y, size = z), scale_size(transform = "log10")),
    size_area = list(aes(x, y, size = z), scale_size_area()),
    size_binned = list(aes(x, y, size = z), scale_size_binned()),
    size_na_level = list(aes(x, y, size = g), NULL),
    alpha_range = list(aes(x, y, alpha = z, colour = f), scale_alpha(range = c(0.2, 0.6))),
    alpha_limits = list(aes(x, y, alpha = z), scale_alpha(limits = c(0.5, 3))),
    colour_na_na = list(aes(x, y, colour = z, size = f),
                        scale_colour_viridis_c(na.value = NA, limits = c(0, 2))))
  if (!full_run) cases <- cases[c("size_limits", "alpha_limits", "colour_na_na")]
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    A <- suppressWarnings(render_arr(ggplot(d, cs[[1]]) + geom_point() + cs[[2]] + th_panel))
    pf <- ggplot(d, cs[[1]]) + geom_point_fast() + cs[[2]] + th_panel
    expect_no_message(B <- suppressWarnings(render_arr(pf)), message = "drew this layer")
    bx <- pf@layers[[1]]$geom_params$ggfast_store$last_raster_box[[1]]
    inside <- matrix(FALSE, dim(A)[1], dim(A)[2])
    inside[bx[["rows1"]]:bx[["rows2"]], bx[["cols1"]]:bx[["cols2"]]] <- TRUE
    expect_identical(A[, , 1:3][rep(!inside, 3)], B[, , 1:3][rep(!inside, 3)], label = nm)
    dd <- interior_diff(A, B)
    expect_lte(max(dd), 24, label = nm)
    expect_lt(mean(dd), 0.5, label = nm)
  }
})

test_that("shape '.' with a mapped size: exact (ragg ignores the size)", {
  d <- pd_data(3000)
  A <- render_arr(ggplot(d, aes(x, y, size = z)) + geom_point(shape = ".", alpha = 0.5) + th_panel)
  B <- render_arr(ggplot(d, aes(x, y, size = z)) + geom_point_fast(shape = ".", alpha = 0.5) +
                    th_panel)
  # one 8-bit level: overlapping squares are composited once, not per point
  expect_lte(max(interior_diff(A, B)), 1 + 1e-9)
})

test_that("colour_fun with discs: a message, points drawn in data order", {
  d <- pd_data(2000)
  expect_message(layer_data(ggplot(d, aes(x, y, colour = z)) +
                              geom_point_fast(alpha = 0.5, colour_fun = "max")),
                 "does not use")
  expect_no_message(layer_data(ggplot(d, aes(x, y, colour = z)) +
                                 geom_point_fast(alpha = 0.5, colour_fun = "last")))
  expect_no_message(layer_data(ggplot(d, aes(x, y, colour = z)) + geom_point_fast(alpha = 0.5)))
})

test_that("mapped size: many sizes (rasterised one by one) and few sizes (tables) agree", {
  # the same sizes, once as 20 distinct values and once with every value
  # nudged by 1e-9 per row (all distinct): the two paths differ only by
  # the tables' 1/32 px centre steps
  set.seed(9)
  n <- 4000
  d <- data.frame(x = rnorm(n), y = rnorm(n), s = sample(seq(1, 5, length.out = 10), n, TRUE))
  d2 <- d; d2$s <- d2$s + seq_len(n) * 1e-9
  A <- render_arr(ggplot(d, aes(x, y, size = s)) + geom_point_fast(alpha = 0.3) +
                    scale_size_identity() + th_panel)
  B <- render_arr(ggplot(d2, aes(x, y, size = s)) + geom_point_fast(alpha = 0.3) +
                    scale_size_identity() + th_panel)
  dd <- interior_diff(A, B)
  expect_lte(max(dd), 16)
  expect_lt(mean(dd), 0.3)
})

# ---- what falls back to geom_point() ----------------------------------------

test_that("unsupported cases are drawn by geom_point() with one message", {
  d <- pd_data(3000)
  d$day <- as.Date("2020-01-01") + seq_len(nrow(d))
  cases <- list(
    text_shape = list(aes(x, y), list(shape = "a", alpha = 0.5)),
    explicit_bins_polar = list(aes(x, y), list(bins = c(30, 30)), coord_polar()),
    date_size = list(aes(x, y, size = day), list()),
    date_colour = list(aes(x, y, colour = day), list()))
  if (!full_run) cases <- cases[c("text_shape", "date_size")]
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    fast <- ggplot(d, cs[[1]]) + do.call(geom_point_fast, cs[[2]]) + cs[3]
    stock <- ggplot(d, cs[[1]]) + do.call(geom_point, cs[[2]][names(cs[[2]]) != "bins"]) + cs[3]
    expect_message(B <- render_arr(fast), "drew this layer with", label = nm)
    A <- render_arr(stock)
    expect_identical(A, B, label = nm)
  }
  # a theme point shape or a shape scale value the layer does not draw
  # (text): geom_point() at draw time
  th <- theme(geom = element_geom(pointshape = "a"))
  fast <- ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.5) + th
  stock <- ggplot(d, aes(x, y)) + geom_point(alpha = 0.5) + th
  ggfast:::compat_reset()
  expect_message(B <- render_arr(fast), "theme")
  expect_identical(render_arr(stock), B)
  sc <- scale_shape_manual(values = c(a = "a", b = "b"))
  fast <- ggplot(d, aes(x, y, shape = f)) + geom_point_fast() + sc
  stock <- ggplot(d, aes(x, y, shape = f)) + geom_point() + sc
  ggfast:::compat_reset()
  expect_message(B <- render_arr(fast), "shape scale")
  expect_identical(render_arr(stock), B)
  # a discrete stroke: geom_point() (which stops, as it does without ggfast)
  expect_message(expect_error(render_arr(ggplot(d, aes(x, y, stroke = f)) + geom_point_fast())),
                 "stroke that is discrete")
})

test_that("only the two newest builds keep their rows", {
  d <- pd_data(1000)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.5)
  b1 <- ggplot_build(p); b2 <- ggplot_build(p); b3 <- ggplot_build(p)
  st <- p@layers[[1]]$geom_params$ggfast_store
  kept <- vapply(st$builds, function(b) !is.null(b$x), TRUE)
  expect_identical(unname(kept), c(FALSE, TRUE, TRUE))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f)
  ggfast:::compat_reset()
  expect_message(grid::grid.draw(ggplot_gtable(b1)), "two most recent builds")
  expect_no_message(grid::grid.draw(ggplot_gtable(b3)))
  dev.off()
})

# ---- shapes 0 to 25 and mapped shape / fill / stroke (shape kernel) --------

# Every pass of every primitive goes through the AGG port (stroker, cell
# rasteriser, clipping), so the coverage is ragg's; what differs is the
# compositing: ragg rounds to 8 bits after each pass, the image once.
shape_check <- function(d, res, args, shift = 0, max_diff = 4, mapping = aes(x, y),
                        extra = NULL) {
  wh <- round(c(3.5, 2.5) * res)
  th <- th_panel + theme(plot.margin = margin(5.5 + shift, 5.5 + shift * 0.7, 5.5 + shift,
                                              5.5 + shift))
  stock <- ggplot(d, mapping) + do.call(geom_point, args) + extra + th
  fast <- ggplot(d, mapping) + do.call(geom_point_fast, args) + extra + th
  A <- suppressWarnings(render_arr(stock, wh[1], wh[2], res))
  expect_no_message(B <- suppressWarnings(render_arr(fast, wh[1], wh[2], res)),
                    message = "drew")
  info <- paste("res", res, "shift", shift, paste(names(args), args, collapse = " "))
  # measured: at most 2 on isolated points (the compositing), 3 where
  # translucent points overlap
  expect_lte(max(interior_diff(A, B)), max_diff, label = info)
  inkA <- sum(1 - A[, , 2]); inkB <- sum(1 - B[, , 2])
  expect_lt(abs(inkA - inkB) / inkA, 0.001, label = info)
  invisible(list(A = A, B = B, fast = fast))
}

test_that("shapes 0 to 25 match geom_point() (size, alpha, fill, stroke, dpi, offsets)", {
  set.seed(3)
  d <- data.frame(x = runif(25), y = runif(25))
  # (16, 19 and 20 with nothing mapped are drawn from the disc tables,
  # checked above)
  shapes <- if (full_run) setdiff(0:25, c(16, 19, 20)) else c(0, 2, 4, 8, 11, 15, 17, 18, 21, 22, 25)
  for (sh in shapes) {
    shape_check(d, 72, list(shape = sh, size = 4, alpha = 0.4, fill = "orange",
                            stroke = 1.2))
    if (!full_run) next
    shape_check(d, 72, list(shape = sh, size = 2, fill = "orange"), shift = 0.6)
    shape_check(d, 150, list(shape = sh, size = 3, alpha = 0.6, fill = "#3366CC80",
                             stroke = 0.3), shift = 0.3)
  }
  # names, zero stroke, an invisible border (ragg then snaps the square to
  # whole pixels)
  shape_check(d, 72, list(shape = "triangle down filled", size = 5, fill = "red"))
  shape_check(d, 72, list(shape = 21, size = 5, stroke = 0, fill = "red"))
  shape_check(d, 72, list(shape = 22, size = 5, colour = "transparent", fill = "red",
                          alpha = 0.5))
  # a missing colour: the point is not drawn, also with a fill
  A <- suppressWarnings(render_arr(ggplot(d, aes(x, y)) + th_panel +
                                     geom_point(shape = 22, size = 5, colour = NA, fill = "red")))
  B <- render_arr(ggplot(d, aes(x, y)) + th_panel +
                    geom_point_fast(shape = 22, size = 5, colour = NA, fill = "red"))
  expect_identical(A, B)
  if (full_run) {
    shape_check(d, 300, list(shape = 8, size = 1.5, stroke = 2))
    shape_check(d, 72, list(shape = 23, size = 0.5, fill = "red"))
  }
})

test_that("mapped shape, fill and stroke match geom_point(); legends equal", {
  set.seed(4)
  n <- 3000
  d <- data.frame(x = rnorm(n), y = rnorm(n), f = sample(c("a", "b", "c", "d"), n, TRUE),
                  g = factor(sample(c("p", "q", NA), n, TRUE)), z = rexp(n),
                  s = runif(n, 0, 2))
  d$s[1:20] <- NA
  cases <- list(
    shape = list(aes(x, y, shape = f), list(alpha = 0.5)),
    shape_colour_na = list(aes(x, y, shape = g, colour = f), list()),
    shape_manual = list(aes(x, y, shape = f), list(size = 2),
                        scale_shape_manual(values = c(21, 3, 17, 8))),
    fill_discrete = list(aes(x, y, fill = f), list(shape = 21, size = 3, alpha = 0.6)),
    fill_continuous = list(aes(x, y, fill = z), list(shape = 22, size = 3),
                           scale_fill_viridis_c(transform = "log10")),
    stroke = list(aes(x, y, stroke = s), list(shape = 21, fill = "white")),
    everything = list(aes(x, y, shape = f, fill = z, stroke = s, size = z, alpha = s / 2),
                      list(), scale_shape_manual(values = 21:24)))
  if (!full_run) cases <- cases[c("shape", "fill_continuous", "everything")]
  for (nm in names(cases)) for (sh in if (full_run) c(0, 0.6) else 0) {
    cs <- cases[[nm]]
    r <- shape_check(d, 72, cs[[2]], shift = sh, max_diff = 6, mapping = cs[[1]],
                     extra = cs[3])
    # outside the image every pixel is the same: axes and legends
    boxes <- r$fast@layers[[1]]$geom_params$ggfast_store$last_raster_box
    inside <- matrix(FALSE, dim(r$A)[1], dim(r$A)[2])
    for (bx in boxes) inside[bx[["rows1"]]:bx[["rows2"]], bx[["cols1"]]:bx[["cols2"]]] <- TRUE
    expect_identical(r$A[, , 1:3][rep(!inside, 3)], r$B[, , 1:3][rep(!inside, 3)], label = nm)
  }
  # the guides themselves
  p <- function(l) ggplot(d, aes(x, y, shape = f, fill = z)) + l
  expect_identical(get_guide_data(p(geom_point_fast()), "shape"),
                   get_guide_data(p(geom_point()), "shape"))
  expect_identical(get_guide_data(p(geom_point_fast()), "fill"),
                   get_guide_data(p(geom_point()), "fill"))
})

test_that("shape kernel on large random data stays within measured bounds", {
  skip_on_cran()
  set.seed(6)
  n <- 1e5
  d <- data.frame(x = rnorm(n), y = rnorm(n), k = sample(c("a", "b", "c"), n, TRUE))
  for (args in list(list(shape = 21, fill = "gold", alpha = 0.2, size = 2),
                    list(shape = 4, alpha = 0.1), list(shape = 15, alpha = 0.05))) {
    A <- render_arr(ggplot(d, aes(x, y, colour = k)) + do.call(geom_point, args) + th_panel,
                    800, 600)
    B <- render_arr(ggplot(d, aes(x, y, colour = k)) + do.call(geom_point_fast, args) +
                      th_panel, 800, 600)
    dd <- interior_diff(A, B)
    info <- paste(names(args), args, collapse = " ")
    # ragg's 8-bit rounding after each of many overlapping passes
    expect_lte(max(dd), 12, label = info)
    expect_lt(mean(dd), 1, label = info)
  }
})

test_that("non-linear coords: numeric colour and drawn points after the coord's transform", {
  set.seed(7)
  n <- 4000
  d <- data.frame(x = rnorm(n, 5), y = rexp(n), z = runif(n))
  coords <- list(polar = coord_polar(), radial = coord_radial(inner.radius = 0.2),
                 sqrt = coord_transform(y = "sqrt"))
  if (!full_run) coords <- coords[c("polar", "sqrt")]
  for (nm in names(coords)) {
    cs <- coords[[nm]]
    # a numeric colour, last value per pixel: exactly geom_point(shape = ".")
    A <- render_arr(ggplot(d, aes(x, y, colour = z)) + geom_point(shape = ".") + cs + th_panel)
    expect_no_message(B <- render_arr(ggplot(d, aes(x, y, colour = z)) +
                                        geom_point_fast(colour_fun = "last") + cs + th_panel),
                      message = "drew")
    expect_gt(mean(A == B), 0.9999, label = nm)
    # drawn points (disc kernel and shape kernel)
    for (args in list(list(alpha = 0.3), list(shape = 24, fill = "red", alpha = 0.5))) {
      A <- render_arr(ggplot(d, aes(x, y)) + do.call(geom_point, args) + cs + th_panel)
      B <- render_arr(ggplot(d, aes(x, y)) + do.call(geom_point_fast, args) + cs + th_panel)
      dd <- abs(A - B)[, , 1:3] * 255
      expect_lte(max(dd), 16, label = paste(nm, names(args)[1]))
      expect_lt(mean(dd), 0.2, label = paste(nm, names(args)[1]))
    }
  }
})
