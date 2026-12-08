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

# ---- what falls back to geom_point() ----------------------------------------

test_that("unsupported cases are drawn by geom_point() with one message", {
  d <- pd_data(3000)
  d$day <- as.Date("2020-01-01") + seq_len(nrow(d))
  cases <- list(
    mapped_size = list(aes(x, y, size = z), list()),
    mapped_alpha = list(aes(x, y, alpha = z), list()),
    shape_21 = list(aes(x, y), list(shape = 21, alpha = 0.5)),
    continuous_and_alpha = list(aes(x, y, colour = z), list(alpha = 0.5)),
    date_colour = list(aes(x, y, colour = day), list()))
  if (!full_run) cases <- cases[c("mapped_size", "continuous_and_alpha")]
  for (nm in names(cases)) {
    cs <- cases[[nm]]
    fast <- ggplot(d, cs[[1]]) + do.call(geom_point_fast, cs[[2]])
    stock <- ggplot(d, cs[[1]]) + do.call(geom_point, cs[[2]])
    expect_message(B <- render_arr(fast), "drew this layer with", label = nm)
    A <- render_arr(stock)
    expect_identical(A, B, label = nm)
  }
  # a theme point shape the layer does not draw: geom_point() at draw time
  th <- theme(geom = element_geom(pointshape = 21))
  fast <- ggplot(d, aes(x, y)) + geom_point_fast(alpha = 0.5) + th
  stock <- ggplot(d, aes(x, y)) + geom_point(alpha = 0.5) + th
  ggfast:::compat_reset()
  expect_message(B <- render_arr(fast), "theme")
  expect_identical(render_arr(stock), B)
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
