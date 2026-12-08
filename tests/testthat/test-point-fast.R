library(ggplot2)

pf_data <- function(n, seed = 9) {
  set.seed(seed)
  k <- sample.int(3L, n, replace = TRUE)
  data.frame(x = rnorm(n, c(0, 3, 1)[k], c(1, 0.6, 0.4)[k]),
             y = rnorm(n, c(0, 2, -2)[k], c(1, 0.6, 0.4)[k]),
             f = factor(sample(c("p", "q"), n, TRUE), levels = c("p", "q", "empty")))
}
# Expected raster (nativeRaster ints) from bin2d + the built fill scale.
expected_native <- function(counts, fill_scale) {
  w <- nrow(counts); h <- ncol(counts)
  v <- as.vector(counts)
  out <- integer(length(v))
  nz <- v > 0
  out[nz] <- ggfast:::colours_to_native(fill_scale$map(fill_scale$transform(v[nz])))
  m <- matrix(out, w, h)
  # nativeRaster is row-major (h rows, top first); the column-major vector of
  # the w x h matrix with y flipped is exactly that order
  as.vector(m[, h:1, drop = FALSE])
}
raster_grob <- function(g) {
  # geom_point_fast wraps its raster in a draw-time probe gTree
  if (inherits(g, "ggfast_fast_raster")) g <- g$children[[1]]
  expect_s3_class(g, "rastergrob")
  g
}
raster_of <- function(p, panel = 1) raster_grob(layer_grob(p)[[panel]])$raster

test_that("drawn counts match bin2d with the trained fill scale", {
  d <- pf_data(2e5)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(300, 200))
  b <- ggplot_build(p)
  expect_lte(nrow(b$data[[1]]), 1000)  # tiny layer data
  cnt <- bin2d(d$x, d$y, min(d$x), max(d$x), min(d$y), max(d$y), 300, 200)
  nr <- raster_of(p)
  expect_identical(dim(nr), c(200L, 300L))
  expect_identical(as.vector(unclass(nr)),
                   expected_native(cnt, b$plot$scales$get_scales("fill")))
  # scales trained on the true data range
  expect_equal(b$layout$panel_params[[1]]$x$continuous_range,
               range(d$x) + c(-1, 1) * 0.05 * diff(range(d$x)))
  expect_equal(b$layout$panel_params[[1]]$y$continuous_range,
               range(d$y) + c(-1, 1) * 0.05 * diff(range(d$y)))
})

test_that("legend for count is present and titled 'count'", {
  d <- pf_data(5e4)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(100, 80))
  gt <- ggplotGrob(p)
  expect_true(any(grepl("^guide-box", gt$layout$name)))
  gb <- gt$grobs[[grep("^guide-box-right", gt$layout$name)]]
  expect_false(inherits(gb, "zeroGrob"))
  expect_identical(get_labs(p)$fill, "count")
  # axis titles keep the user's mapping
  p2 <- ggplot(d, aes(x * 2, y)) + geom_point_fast(bins = c(100, 80))
  expect_identical(get_labs(p2)$x, "x * 2")
})

test_that("user-supplied fill scale with a transform is applied", {
  d <- pf_data(1e5)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(200, 150)) +
    scale_fill_viridis_c(trans = "log10")
  b <- ggplot_build(p)
  sc <- b$plot$scales$get_scales("fill")
  expect_identical(sc$trans$name, "log-10")
  cnt <- bin2d(d$x, d$y, min(d$x), max(d$x), min(d$y), max(d$y), 200, 150)
  expect_identical(as.vector(unclass(raster_of(p))), expected_native(cnt, sc))
  # differs from the default scale's colours
  p0 <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(200, 150))
  expect_false(identical(raster_of(p), raster_of(p0)))
})

test_that("facets: per-panel counts over each panel's range; empty panel ok", {
  d <- pf_data(1e5)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(120, 90)) +
    facet_wrap(~f, drop = FALSE)
  b <- ggplot_build(p)
  expect_identical(nrow(b$layout$layout), 3L)
  sc <- b$plot$scales$get_scales("fill")
  grobs <- layer_grob(p)
  for (lv in c("p", "q")) {
    s <- d[d$f == lv, ]
    cnt <- bin2d(s$x, s$y, min(s$x), max(s$x), min(s$y), max(s$y), 120, 90)
    pn <- b$layout$layout$PANEL[b$layout$layout$f == lv]
    expect_identical(as.vector(unclass(raster_grob(grobs[[pn]])$raster)), expected_native(cnt, sc))
  }
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 600)
  expect_no_error(print(p)); dev.off()
  # free scales also work
  ragg::agg_png(f, 1200, 600)
  expect_no_error(print(ggplot(d, aes(x, y)) + geom_point_fast() + facet_wrap(~f, scales = "free")))
  dev.off()
})

test_that("axis limits: coord zoom and scale limits bin over the window", {
  d <- pf_data(1e5)
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(100, 100)) +
    coord_cartesian(xlim = c(0, 2), ylim = c(-1, 1))
  b <- ggplot_build(p)
  cnt <- bin2d(d$x, d$y, 0, 2, -1, 1, 100, 100)
  expect_identical(as.vector(unclass(raster_of(p))),
                   expected_native(cnt, b$plot$scales$get_scales("fill")))
  p2 <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(100, 100)) +
    scale_x_continuous(limits = c(0, 2)) + scale_y_continuous(limits = c(-1, 1))
  expect_identical(as.vector(unclass(raster_of(p2))), as.vector(unclass(raster_of(p))))
  # log x scale: binned in log space
  d$x2 <- exp(d$x)
  p3 <- ggplot(d, aes(x2, y)) + geom_point_fast(bins = c(100, 100)) + scale_x_log10()
  lx <- log10(d$x2)
  cnt3 <- bin2d(lx, d$y, min(lx), max(lx), min(d$y), max(d$y), 100, 100)
  expect_identical(as.vector(unclass(raster_of(p3))),
                   expected_native(cnt3, ggplot_build(p3)$plot$scales$get_scales("fill")))
})

test_that("a text shape falls back to geom_point(); NA rows ignored; empty data ok", {
  d <- pf_data(2e4)
  expect_message(ld <- layer_data(ggplot(d, aes(x, y)) + geom_point_fast(shape = "a")),
                 "drew this layer with")
  expect_identical(nrow(ld), nrow(d))
  d$x[1:100] <- NA
  p <- ggplot(d, aes(x, y)) + geom_point_fast(bins = c(50, 50))
  b <- ggplot_build(p)
  st <- p@layers[[1]]$geom_params$ggfast_store
  tok <- as.character(b$data[[1]]$ggfast_token[1])
  expect_equal(sum(st$builds[[tok]]$panels[[1]]$counts),
               sum(is.finite(d$x) & is.finite(d$y)))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f)
  expect_no_error(print(ggplot(d[0, ], aes(x, y)) + geom_point_fast()))
  dev.off()
})

test_that("bins = 'panel' gives one bin per device pixel (single panel and facets)", {
  d <- pf_data(1e5)
  for (fc in list(NULL, facet_wrap(~f))) {
    p <- ggplot(d, aes(x, y)) + geom_point_fast() + fc
    f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 800, res = 72)
    print(p); dev.off()
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
  }
  # panel mode bins over the panel's expanded range: every point is counted
  b <- ggplot_build(ggplot(d, aes(x, y)) + geom_point_fast())
  st <- b$plot@layers[[1]]$geom_params$ggfast_store
  tot <- sum(vapply(st$builds[[as.character(b$data[[1]]$ggfast_token[1])]]$panels,
                    function(pn) sum(pn$counts), 0))
  expect_equal(tot, nrow(d))
  # 'estimate' and explicit sizes still work
  p2 <- ggplot(d, aes(x, y)) + geom_point_fast(bins = "estimate")
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 800, res = 72)
  expect_no_error(print(p2)); dev.off()
})

# ---- discrete colour: per-level counts blended into one raster -------------

unpack_native <- function(v) {
  v <- as.double(v); v[v < 0] <- v[v < 0] + 2^32
  cbind(r = v %% 256, g = (v %/% 256) %% 256, b = (v %/% 65536) %% 256, a = v %/% 16777216)
}

srgb_dec <- function(c) { c <- c / 255; ifelse(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055)^2.4) }
srgb_enc <- function(v) { v <- pmin(pmax(v, 0), 1); 255 * ifelse(v <= 0.0031308, 12.92 * v, 1.055 * v^(1 / 2.4) - 0.055) }

test_that("discrete colour: blended raster matches an R reference (linear and srgb)", {
  d <- pf_data(1e5)
  d$cl <- factor(ifelse(d$y > 1, "hi", ifelse(d$x > 0.5, "mid", "lo")))
  cols <- c(hi = "#FF0000", mid = "#0000FF", lo = "#00FF00")
  xr <- range(d$x); yr <- range(d$y)
  per <- lapply(levels(d$cl), function(l) {
    s <- d[d$cl == l, ]; as.vector(bin2d(s$x, s$y, xr[1], xr[2], yr[1], yr[2], 60, 40))
  })
  tot <- Reduce(`+`, per)
  rgb <- grDevices::col2rgb(cols[levels(d$cl)])
  wmean <- function(ch, f) Reduce(`+`, Map(function(c, k) c * f(rgb[ch, k]), per, seq_along(per))) / pmax(tot, 1)
  # default alpha scale: log10(total) rescaled to c(0.3, 1) over the totals present
  lt <- log10(tot[tot > 0]); tr <- range(lt)
  exp_a <- 255 * (0.3 + 0.7 * (log10(pmax(tot, 1)) - tr[1]) / diff(tr))
  flip <- function(v) as.vector(matrix(v, 60, 40)[, 40:1])  # raster row-major order
  nz <- flip(tot) > 0
  for (bl in c("linear", "srgb")) {
    p <- ggplot(d, aes(x, y, colour = cl)) + geom_point_fast(bins = c(60, 40), blend = bl) +
      scale_colour_manual(values = cols)
    got <- unpack_native(unclass(raster_of(p)))
    f <- if (bl == "linear") srgb_dec else identity
    enc <- if (bl == "linear") srgb_enc else identity
    expect_identical(nz, got[, "a"] > 0)
    expect_lte(max(abs(got[nz, "r"] - flip(enc(wmean(1, f)))[nz])), 1)
    expect_lte(max(abs(got[nz, "g"] - flip(enc(wmean(2, f)))[nz])), 1)
    expect_lte(max(abs(got[nz, "b"] - flip(enc(wmean(3, f)))[nz])), 1)
    expect_lte(max(abs(got[nz, "a"] - flip(exp_a)[nz])), 1)
    # single-level cells carry exactly that level's colour
    only_hi <- flip(per[[1]] == tot & tot > 0)
    expect_true(all(got[only_hi, "r"] == 255 & got[only_hi, "g"] == 0 & got[only_hi, "b"] == 0))
  }
  # a 50/50 red/green mix is brighter in linear light than in sRGB
  mix <- function(f, enc) enc((f(255) + f(0)) / 2)
  expect_gt(mix(srgb_dec, srgb_enc), mix(identity, identity))
})

test_that("colour mode: count legend via alpha; user alpha scale respected", {
  d <- pf_data(5e4)
  d$cl <- sample(c("a", "b"), nrow(d), TRUE)
  p <- ggplot(d, aes(x, y, colour = cl)) + geom_point_fast(bins = c(80, 60))
  b <- ggplot_build(p)
  sa <- b$plot$scales$get_scales("alpha")
  expect_false(is.null(sa))
  expect_identical(sa$get_transformation()$name, "log-10")
  gt <- ggplotGrob(p)
  gb <- gt$grobs[[grep("^guide-box-right", gt$layout$name)]]
  titles <- unlist(lapply(gb$grobs, function(g) if (inherits(g, "gtable")) {
    unlist(lapply(g$grobs, function(x) if (inherits(x, "titleGrob")) x$children[[1]]$label))
  }))
  expect_true(all(c("cl", "count") %in% titles))
  # user-supplied alpha scale wins (no default added on top)
  p2 <- p + scale_alpha_continuous(range = c(0.5, 0.5))
  got <- unpack_native(unclass(raster_of(p2)))
  expect_true(all(got[got[, "a"] > 0, "a"] == round(0.5 * 255)))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 800, 600)
  expect_no_error(print(p2)); dev.off()
})

test_that("discrete colour: normal legend, facets, user scale, limits on levels", {
  d <- pf_data(5e4)
  d$cl <- sample(c("a", "b", "c"), nrow(d), TRUE)
  p <- ggplot(d, aes(x, y, colour = cl)) + geom_point_fast(bins = c(80, 60)) + facet_wrap(~f)
  gt <- ggplotGrob(p)
  expect_false(inherits(gt$grobs[[grep("^guide-box-right", gt$layout$name)]], "zeroGrob"))
  expect_identical(get_labs(p)$colour, "cl")
  b <- ggplot_build(p)
  expect_setequal(b$plot$scales$get_scales("colour")$get_limits(), c("a", "b", "c"))
  st <- p@layers[[1]]$geom_params$ggfast_store$builds[[as.character(b$data[[1]]$ggfast_token[1])]]
  for (g in seq_along(st$panels)) if (!is.null(st$panels[[g]])) {
    expect_identical(st$panels[[g]]$levels, 3L)
  }
  expect_equal(sum(vapply(st$panels, function(pn) if (is.null(pn)) 0 else sum(pn$counts), 0)), nrow(d))
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 600)
  expect_no_error(print(p + scale_colour_viridis_d())); dev.off()
})

test_that("discrete stroke falls back; other aesthetics warn; >64 levels", {
  d <- pf_data(2e4)
  d$ord <- factor(sample(c("u", "v"), nrow(d), TRUE))
  expect_message(ld <- layer_data(ggplot(d, aes(x, y, stroke = ord)) + geom_point_fast()),
                 "drew this layer with")
  expect_identical(nrow(ld), nrow(d))  # the stock layer data
  # a mapped fill, shape or shape with more than 64 levels
  d$many <- factor(sample(1:100, nrow(d), TRUE))
  for (m in list(aes(x, y, fill = many), aes(x, y, shape = many))) {
    expect_message(ld <- suppressWarnings(layer_data(ggplot(d, m) + geom_point_fast())),
                   "at most 64 levels")
    expect_identical(nrow(ld), nrow(d))
  }
  # mapped size, alpha, shape, fill and stroke are drawn by the layer
  # itself (see test-point-draw.R)
  for (m in list(aes(x, y, size = x), aes(x, y, alpha = x), aes(x, y, shape = f),
                 aes(x, y, fill = f), aes(x, y, fill = x), aes(x, y, stroke = x))) {
    expect_no_message(ld <- layer_data(ggplot(d, m) + geom_point_fast()))
    expect_lte(nrow(ld), 2)
  }
  expect_warning(layer_data(ggplot(d, aes(x, y, label = f)) + geom_point_fast()), "ignores mapped")
  # continuous colour is drawn by the layer itself (see test-point-draw.R)
  expect_no_message(ld <- layer_data(ggplot(d, aes(x, y, colour = x)) + geom_point_fast()))
  expect_lte(nrow(ld), 2)
  expect_warning(ld <- layer_data(ggplot(d, aes(x, y, colour = many)) + geom_point_fast()), "64 colour levels")
  expect_true("fill" %in% names(ld))  # fell back to count mode
})

test_that("panel mode: unequal panels each binned at their own pixel size", {
  d <- pf_data(1e5)
  d$f <- factor(d$f, levels = c("p", "q"))
  d$x2 <- ifelse(d$f == "p", d$x * 10, d$x)
  p <- ggplot(d, aes(x2, y)) + geom_point_fast() +
    facet_grid(. ~ f, scales = "free_x", space = "free_x")
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 600, res = 72)
  print(p); dev.off()
  g <- last_draw_geometry(p@layers[[1]])
  expect_identical(nrow(g), 2L)
  expect_gt(g$cells_w[1], 5 * g$cells_w[2])          # very different widths
  expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
})

test_that("panel mode accounts for other layers (small as-is, big sampled)", {
  d <- pf_data(1e5)
  small <- data.frame(yint = c(-1, 1), lab = c("a very long legend label for this test", "b"))
  big <- data.frame(x = seq(-3, 5, length.out = 2e5), y = rnorm(2e5),
                    series = sample(c("a long series name number one", "two"), 2e5, TRUE))
  for (extra in list(geom_hline(aes(yintercept = yint, linetype = lab), data = small),
                     geom_line(aes(x, y, colour = series), data = big))) {
    p <- ggplot(d, aes(x, y)) + geom_point_fast() + extra
    f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 800, res = 72)
    print(p); dev.off()
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
    expect_false(any(g$rebinned))
  }
})

test_that("panel mode measures on a device of the same kind and leaves devices as they were", {
  # ragg device -> in-memory ragg proxy (same font lookup as the real device);
  # cairo devices -> the same cairo device writing to nullfile(); anything
  # else -> pdf(NULL). Each call opens exactly one device and writes no file.
  withr::local_dir(withr::local_tempdir())
  n0 <- length(dev.list())
  expect_identical(open_proxy_device("agg_png", c(300, 200), 72, c(300, 200) / 72), "agg_capture")
  expect_true(startsWith(names(dev.cur()), "agg_capture"))
  expect_equal(dev.size("px"), c(300, 200))
  dev.off()
  cairo <- cairo_works()
  for (kind in c("png", "svg", "cairo_pdf")) {
    want <- if (cairo) kind else "pdf"
    expect_identical(open_proxy_device(kind, c(300, 200), 96, c(300, 200) / 96), want)
    expect_identical(names(dev.cur()), want)
    expect_equal(dev.size("in"), c(300, 200) / 96, tolerance = 1e-6)
    dev.off()
  }
  expect_identical(open_proxy_device("windows", c(300, 200), 72, c(300, 200) / 72), "pdf")
  expect_identical(names(dev.cur()), "pdf")
  dev.off()
  expect_length(dev.list(), n0)
  expect_length(list.files(all.files = TRUE, no.. = TRUE), 0L)

  # drawing with another device open: same device list, same current device
  d <- pf_data(2e4)
  small <- data.frame(yint = c(-1, 1), lab = c("a very long legend label for this test", "b"))
  p <- ggplot(d, aes(x, y)) + geom_point_fast() +
    geom_hline(aes(yintercept = yint, linetype = lab), data = small)
  pdf(NULL); other <- dev.cur()
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 600, 400, res = 72); cur <- dev.cur()
  before <- dev.list()
  print(p)
  expect_identical(dev.list(), before)
  expect_identical(dev.cur(), cur)
  dev.off(); dev.off(other)
  expect_true(all(last_draw_geometry(p@layers[[1]])$ratio_w == 1))
})

test_that("panel mode resolves function-valued layer data; a failing function is skipped", {
  d <- pf_data(1e5)
  small <- data.frame(yint = c(-1, 1), lab = c("a very long legend label for this test", "b"))
  ok_fun <- function(pd) small
  big <- data.frame(x = seq(-3, 5, length.out = 2e5), y = rnorm(2e5) * 1.5,
                    series = sample(c("a long series name number one", "two"), 2e5, TRUE))
  big_fun <- function(pd) big
  for (extra in list(geom_hline(aes(yintercept = yint, linetype = lab), data = ok_fun),
                     geom_line(aes(x, y, colour = series), data = big_fun))) {
    p <- ggplot(d, aes(x, y)) + geom_point_fast() + extra
    f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 800, res = 72)
    print(p); dev.off()
    g <- last_draw_geometry(p@layers[[1]])
    expect_true(all(c(g$ratio_w, g$ratio_h) == 1))
  }
  # a data function that errors when the proxy calls it: that layer is left
  # out of the measurement and the plot still renders. ggplot_build() calls
  # layer_data for all layers before setup_layer, so the proxy's call is the
  # second one.
  calls <- 0
  flaky <- function(pd) { calls <<- calls + 1; if (calls == 2) stop("boom") else small }
  p <- ggplot(d, aes(x, y)) + geom_point_fast() +
    geom_hline(aes(yintercept = yint, linetype = lab), data = flaky)
  f <- tempfile(fileext = ".png"); ragg::agg_png(f, 1200, 800, res = 72)
  expect_no_error(print(p)); dev.off()
  expect_false(is.null(last_draw_geometry(p@layers[[1]])))
})

test_that("colour level coding in Rust gives the same output as the previous R coding", {
  # previous implementation (phase 4): combine_ids() + vec_unique / levels
  old_levels <- function(cv, n) {
    lid <- ggfast:::combine_ids(list(cv), n)
    lv <- if (is.factor(cv) && !anyNA(cv)) factor(levels(cv), levels(cv)) else vctrs::vec_unique(cv)
    list(code = lid$id, cmin = 1L, lut = seq_len(lid$n), na_level = 0L,
         L = as.integer(lid$n), level_values = lv)
  }
  d <- pf_data(6e4)
  set.seed(3)
  k <- sample(1:3, nrow(d), TRUE)
  inputs <- list(
    factor = factor(c("a", "b", "c")[k], levels = c("c", "a", "b", "unused")),
    factor_na = factor(ifelse(k == 2 & d$x > 1, NA, c("a", "b", "c")[k])),
    character = c("a", "b", "c")[k],
    character_na = ifelse(k == 3, NA_character_, c("a", "b", "c")[k]),
    logical = c(TRUE, FALSE, NA)[k],
    logical_no_na = c(TRUE, FALSE, TRUE)[k])
  render <- function(p) {
    b <- ggplot_build(p)
    list(raster = raster_of(p),
         colour_limits = b$plot$scales$get_scales("colour")$get_limits(),
         alpha_range = b$plot$scales$get_scales("alpha")$range$range)
  }
  for (nm in names(inputs)) {
    d$v <- inputs[[nm]]
    p <- ggplot(d, aes(x, y, colour = v)) + geom_point_fast(bins = c(70, 50))
    new <- render(p)
    local({
      local_mocked_bindings(colour_levels = old_levels, .package = "ggfast")
      old <- render(p)
      expect_identical(new$raster, old$raster, info = nm)
      expect_identical(sort(as.character(new$colour_limits)), sort(as.character(old$colour_limits)), info = nm)
      expect_identical(new$alpha_range, old$alpha_range, info = nm)
    })
  }
})

# ---- character colour ids in Rust (chr_group_ids_raw) ----------------------
# Previous character path: vctrs group ids + vec_unique level values.
vctrs_chr_levels <- function(cv, n) {
  lid <- ggfast:::combine_ids(list(cv), n)
  list(code = lid$id, cmin = 1L, lut = seq_len(lid$n), na_level = 0L,
       L = as.integer(lid$n), level_values = vctrs::vec_unique(cv))
}

test_that("character ids from Rust equal vctrs ids and unique values", {
  utf8 <- enc2utf8(c("\u00e9t\u00e9", "\u00fcber", "\u65e5\u672c", "na\u00efve"))
  cases <- list(
    unsorted_first = c("zeta", "alpha", "mid", "alpha", "zeta", "beta"),
    with_na = c(NA, "b", "a", NA, "b", "c", NA),
    all_na = rep(NA_character_, 7),
    single = rep("only", 9),
    empty_string = c("", "a", "", NA, "a"),
    utf8 = sample(c(utf8, "ascii", NA), 500, TRUE),
    sixty_four = as.character(sample(64, 2000, TRUE)),
    length_zero = character())
  for (nm in names(cases)) {
    cv <- cases[[nm]]
    new <- ggfast:::chr_colour_levels(cv)
    old <- vctrs_chr_levels(cv, length(cv))
    expect_false(is.null(new), info = nm)
    expect_identical(new$code, old$code, info = nm)
    expect_identical(new$L, old$L, info = nm)
    expect_identical(new$level_values, old$level_values, info = nm)
    expect_identical(new$lut, old$lut, info = nm)
  }
})

test_that("character ids fall back to vctrs for >64 groups and mixed encodings", {
  # > 64 groups: Rust stops early and reports 65; caller uses vctrs
  raw <- ggfast:::chr_group_ids_raw(as.character(1:100), 64L)
  expect_null(raw$code)
  expect_identical(raw$n, 65L)
  expect_null(ggfast:::chr_colour_levels(as.character(1:100)))
  # latin1 and UTF-8 spellings of the same text: two CHARSXPs, one vctrs group
  u <- enc2utf8("\u00e9"); l <- iconv(u, "UTF-8", "latin1")
  expect_identical(Encoding(c(u, l)), c("UTF-8", "latin1"))
  expect_null(ggfast:::chr_colour_levels(c(u, l, u)))
  lev <- ggfast:::colour_levels(c(u, l, u, NA), 4L)
  old <- vctrs_chr_levels(c(u, l, u, NA), 4L)
  expect_identical(lev$code, old$code)
  expect_identical(lev$L, old$L)
})

test_that("character colour renders identically to the vctrs path and to the factor", {
  d <- pf_data(6e4)
  set.seed(11)
  k <- sample(1:5, nrow(d), TRUE)
  # first appearance deliberately not sorted; includes UTF-8 and NA
  labs5 <- enc2utf8(c("q", "\u00e9clair", "b", "zz", "\u65e5"))
  inputs <- list(
    unsorted = labs5[k],
    with_na = ifelse(k == 4, NA_character_, labs5[k]),
    single = rep("one", nrow(d)))
  render <- function(p) {
    b <- ggplot_build(p)
    list(raster = raster_of(p),
         colour_limits = b$plot$scales$get_scales("colour")$get_limits(),
         alpha_range = b$plot$scales$get_scales("alpha")$range$range)
  }
  for (nm in names(inputs)) {
    d$v <- inputs[[nm]]
    p <- ggplot(d, aes(x, y, colour = v)) + geom_point_fast(bins = c(70, 50))
    new <- render(p)
    # same as the previous vctrs path, exactly (limits in the same order)
    local({
      local_mocked_bindings(colour_levels = vctrs_chr_levels, .package = "ggfast")
      old <- render(p)
      expect_identical(new$raster, old$raster, info = nm)
      expect_identical(new$colour_limits, old$colour_limits, info = nm)
      expect_identical(new$alpha_range, old$alpha_range, info = nm)
    })
    # same as the equivalent factor (levels = sorted unique, as the scale does)
    d$v <- factor(inputs[[nm]], levels = sort(unique(inputs[[nm]])))
    pf <- ggplot(d, aes(x, y, colour = v)) + geom_point_fast(bins = c(70, 50))
    fac <- render(pf)
    expect_identical(new$raster, fac$raster, info = nm)
    expect_identical(as.character(new$colour_limits), as.character(fac$colour_limits), info = nm)
    expect_identical(new$alpha_range, fac$alpha_range, info = nm)
  }
})

test_that("character colour with >64 levels still drops colour with the warning", {
  d <- pf_data(2e4)
  d$many <- as.character(sample(1:100, nrow(d), TRUE))
  expect_warning(ld <- layer_data(ggplot(d, aes(x, y, colour = many)) + geom_point_fast()),
                 "64 colour levels")
  expect_true("fill" %in% names(ld))
  local({
    local_mocked_bindings(colour_levels = vctrs_chr_levels, .package = "ggfast")
    expect_warning(old <- layer_data(ggplot(d, aes(x, y, colour = many)) + geom_point_fast()),
                   "64 colour levels")
    expect_identical(ld, old)
  })
})
