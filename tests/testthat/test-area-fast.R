library(ggplot2)

ar_walk <- function(n, seed = 13) {
  set.seed(seed)
  data.frame(x = seq_len(n) / n, y = abs(cumsum(rnorm(n))), f = sample(c("p", "q"), n, TRUE))
}
# Long-format stack: every group has the same x values.
ar_stack <- function(m, groups = c("a", "b", "c"), seed = 14) {
  set.seed(seed)
  k <- length(groups)
  data.frame(x = rep(seq_len(m) / m, k), g = rep(groups, each = m),
             y = abs(as.vector(apply(matrix(rnorm(m * k), m), 2, cumsum))))
}
strip_rn <- function(d) { rownames(d) <- NULL; d }

test_that("one area: first, last, lowest and highest row per bucket", {
  d <- ar_walk(5e4)
  p <- ggplot(d, aes(x, y)) + geom_area_fast(n_bins = 300)
  idx <- extrema_ref(d$x, list(d$y), n_bins = 300)
  expect_identical(strip_rn(layer_data(p)),
                   strip_rn(layer_data(ggplot(d[idx, ], aes(x, y)) + geom_area())))
  expect_s3_class(p@layers[[1]]$geom, "GeomArea")
  ld <- layer_data(p)
  expect_identical(range(ld$x), range(d$x))
  expect_identical(range(ld$y), range(d$y))
})

# Band boundaries (ymin and ymax of every group) at the original x
# positions, per bucket: lowest and highest over the segments touching it.
# Buckets over [lo, hi] (default: the range of xs).
# Compared to 1e-12, not bit for bit: cumsum() in ggplot2 accumulates in
# long double, which is wider than double on x86 and not on arm64, so the
# last digit of a stacked sum can differ from the vectorised stack.
band_extents <- function(ld, xs, nb, lo = min(xs), hi = max(xs)) {
  ld <- ld[ld$x %in% xs, ]
  lapply(split(ld, ld$group), function(b) {
    b <- b[order(b$x), ]
    list(seg_extents(list(x = b$x, y = b$ymin), lo, hi, nb),
         seg_extents(list(x = b$x, y = b$ymax), lo, hi, nb))
  })
}

test_that("stacked areas: shared x positions, exact band boundaries per bucket", {
  d <- ar_stack(3000)
  nb <- 60
  full <- layer_data(ggplot(d, aes(x, y, fill = g)) + geom_area())
  for (rev in c(FALSE, TRUE)) {
    pos <- position_stack(reverse = rev)
    p <- ggplot(d, aes(x, y, fill = g)) + geom_area_fast(position = pos, n_bins = nb)
    ld <- layer_data(p)
    kept <- split(ld$x[!ld$align_padding], ld$group[!ld$align_padding])
    expect_true(all(vapply(kept, function(k) identical(sort(unique(k)), sort(unique(kept[[1]]))), TRUE)))
    # same numbers as ggplot2's own stack of the reduced rows
    red <- p@layers[[1]]$last_reduction
    expect_lt(red$n_out, nrow(d) / 3)
    rows <- d[d$x %in% ld$x, ]
    stock <- layer_data(ggplot(rows, aes(x, y, fill = g)) + geom_area(position = pos))
    expect_equal(strip_rn(ld), strip_rn(stock), tolerance = 1e-12)
    full_r <- if (rev) layer_data(ggplot(d, aes(x, y, fill = g)) + geom_area(position = pos)) else full
    expect_equal(band_extents(ld, unique(d$x), nb), band_extents(full_r, unique(d$x), nb), tolerance = 1e-12)
  }
})

test_that("stacked areas: group order from two discrete aesthetics, negatives, facets", {
  d <- ar_stack(2000, groups = c("b", "a", "c", "d"))
  d$k <- factor(ifelse(d$g %in% c("a", "d"), "z", "y"), levels = c("z", "y"))
  nb <- 40
  for (m in list(aes(x, y, fill = g, linetype = k), aes(x, y, linetype = k, fill = g))) {
    full <- layer_data(ggplot(d, m) + geom_area())
    ld <- layer_data(ggplot(d, m) + geom_area_fast(n_bins = nb))
    expect_equal(band_extents(ld, unique(d$x), nb), band_extents(full, unique(d$x), nb), tolerance = 1e-12)
  }
  n <- d
  n$y <- -n$y - 0.01
  full <- layer_data(ggplot(n, aes(x, y, fill = g)) + geom_area())
  ld <- layer_data(ggplot(n, aes(x, y, fill = g)) + geom_area_fast(n_bins = nb))
  expect_equal(band_extents(ld, unique(n$x), nb), band_extents(full, unique(n$x), nb), tolerance = 1e-12)
  # facets: one stack per panel; the panels' x values may differ (buckets
  # span the whole layer's x range: the facet scales are fixed)
  e <- rbind(transform(ar_stack(1500, seed = 1), f = "p"),
             transform(ar_stack(2500, seed = 2), f = "q"))
  p <- ggplot(e, aes(x, y, fill = g)) + geom_area_fast(n_bins = nb) + facet_wrap(~f)
  ld <- layer_data(p)
  full <- layer_data(ggplot(e, aes(x, y, fill = g)) + geom_area() + facet_wrap(~f))
  for (pn in 1:2) {
    xs <- unique(e$x[e$f == c("p", "q")[pn]])
    expect_equal(band_extents(ld[ld$PANEL == pn, ], xs, nb, min(e$x), max(e$x)),
                     band_extents(full[full$PANEL == pn, ], xs, nb, min(e$x), max(e$x)),
                     tolerance = 1e-12)
  }
})

test_that("stacks that cannot be reduced exactly are drawn unreduced with a message", {
  d <- ar_stack(1200)
  cases <- list(
    "same x values" = d[-10, ],
    "same x" = rbind(d, d[d$g == "a", ][1, ]),
    "missing or infinite" = transform(d, y = replace(y, 7, NA)),
    "negative and non-negative" = transform(d, y = replace(y, 7, -1)))
  for (why in names(cases)) {
    ggfast:::compat_reset()
    dd <- cases[[why]]
    p <- ggplot(dd, aes(x, y, fill = g)) + geom_area_fast(n_bins = 50)
    expect_message(ld <- suppressWarnings(layer_data(p)), why, fixed = TRUE)
    expect_identical(ld, suppressWarnings(layer_data(ggplot(dd, aes(x, y, fill = g)) + geom_area())))
    expect_null(p@layers[[1]]$last_reduction)
    expect_no_message(suppressWarnings(layer_data(p)))
  }
  ggfast:::compat_reset()
  for (pos in list(position_fill(), position_dodge(width = 0.1))) {
    p <- ggplot(d, aes(x, y, fill = g)) + geom_area_fast(position = pos, n_bins = 50)
    expect_message(ld <- suppressWarnings(layer_data(p)), "unreduced")
    expect_identical(ld, suppressWarnings(layer_data(ggplot(d, aes(x, y, fill = g)) + geom_area(position = pos))))
  }
  ggfast:::compat_reset()
})

test_that("position = 'identity' reduces every group on its own", {
  d <- ar_stack(4000)
  d <- d[!(d$g == "b" & d$x > 0.5), ]                # groups need not share x
  p <- ggplot(d, aes(x, y, fill = g)) + geom_area_fast(position = "identity", n_bins = 100)
  idx <- extrema_ref(d$x, list(d$y), as.integer(factor(d$g)), n_bins = 100)
  expect_identical(strip_rn(layer_data(p)),
                   strip_rn(layer_data(ggplot(d[idx, ], aes(x, y, fill = g)) + geom_area(position = "identity"))))
})

test_that("single areas: NA breaks, facets, log scale, flip, orientation", {
  d <- ar_walk(2e4)
  d$y[5001:5100] <- NA
  p <- ggplot(d, aes(x, y)) + geom_area_fast(n_bins = 200)
  idx <- extrema_ref(d$x, list(d$y), n_bins = 200)
  stock <- ggplot(d[idx, ], aes(x, y)) + geom_area()
  expect_identical(strip_rn(suppressWarnings(layer_data(p))), strip_rn(suppressWarnings(layer_data(stock))))
  pieces <- function(p) length(suppressWarnings(layer_grob(p))[[1]]$children)
  expect_identical(pieces(p), pieces(ggplot(d, aes(x, y)) + geom_area()))
  # one area per panel, panels share x: stacked per panel, nothing to add
  d <- ar_walk(4e4)
  d2 <- rbind(transform(d, f = "p"), transform(d, f = "q", y = y * 2))
  p <- ggplot(d2, aes(x, y)) + geom_area_fast(n_bins = 150) + facet_wrap(~f)
  idx <- extrema_ref(d2$x, list(d2$y), as.integer(factor(d2$f)), n_bins = 150)
  expect_equal(strip_rn(layer_data(p)),
               strip_rn(layer_data(ggplot(d2[idx, ], aes(x, y)) + geom_area() + facet_wrap(~f))),
               tolerance = 1e-12)
  set.seed(6)
  l <- data.frame(x = 10^seq(0, 5, length.out = 4e4), y = 10 + abs(cumsum(rnorm(4e4))))
  p <- ggplot(l, aes(x, y)) + geom_area_fast(n_bins = 100) + scale_x_log10()
  idx <- extrema_ref(log10(l$x), list(l$y), n_bins = 100)
  expect_identical(strip_rn(layer_data(p)),
                   strip_rn(layer_data(ggplot(l[idx, ], aes(x, y)) + geom_area() + scale_x_log10())))
  idx <- extrema_ref(d$x, list(d$y), n_bins = 300)
  p <- ggplot(d, aes(x, y)) + geom_area_fast(n_bins = 300) + coord_flip()
  expect_identical(strip_rn(layer_data(p)),
                   strip_rn(layer_data(ggplot(d[idx, ], aes(x, y)) + geom_area() + coord_flip())))
  o <- data.frame(y = d$x, x = d$y)
  p <- ggplot(o, aes(x, y)) + geom_area_fast(orientation = "y", n_bins = 300)
  ld <- layer_data(p)
  expect_true(all(ld$flipped_aes))
  expect_identical(strip_rn(ld), strip_rn(layer_data(ggplot(o[idx, ], aes(x, y)) + geom_area(orientation = "y"))))
})

test_that("log value scale: stacking adds transformed values, so does the reduction", {
  d <- ar_stack(3000)
  d$y <- d$y + 1
  nb <- 50
  full <- layer_data(ggplot(d, aes(x, y, fill = g)) + geom_area() + scale_y_log10())
  ld <- layer_data(ggplot(d, aes(x, y, fill = g)) + geom_area_fast(n_bins = nb) + scale_y_log10())
  expect_equal(band_extents(ld, unique(d$x), nb), band_extents(full, unique(d$x), nb), tolerance = 1e-12)
})

test_that("non-linear coords: unreduced with one message; small data is untouched", {
  ggfast:::compat_reset()
  d <- ar_walk(2e4)
  p <- ggplot(d, aes(x, y)) + geom_area_fast(n_bins = 100) + coord_polar()
  expect_message(ld <- layer_data(p), "non-linear")
  expect_identical(ld, layer_data(ggplot(d, aes(x, y)) + geom_area() + coord_polar()))
  expect_no_message(layer_data(p))
  ggfast:::compat_reset()
  s <- ar_stack(300)
  expect_identical(layer_data(ggplot(s, aes(x, y, fill = g)) + geom_area_fast()),
                   layer_data(ggplot(s, aes(x, y, fill = g)) + geom_area()))
  expect_identical(layer_data(ggplot(s, aes(x, y)) + geom_area_fast(position = "identity")),
                   layer_data(ggplot(s, aes(x, y)) + geom_area(position = "identity")))
})

test_that("the vectorised stack matches position_stack(); a mismatch falls back", {
  ggfast:::compat_reset()
  expect_true(ggfast:::stack_fast_ok())
  ggfast:::compat_reset()
  local_mocked_bindings(stack_rows_fast = function(data, ...) data)
  expect_false(ggfast:::stack_fast_ok())
  # then the stock position stacks the reduced rows: same picture, slower
  d <- ar_stack(3000)
  p <- ggplot(d, aes(x, y, fill = g)) + geom_area_fast(n_bins = 60)
  ld <- layer_data(p)
  expect_false(is.null(p@layers[[1]]$last_reduction))
  expect_identical(p@layers[[1]]$position, p@layers[[1]]$ggfast_position)
  rows <- d[d$x %in% ld$x, ]
  expect_identical(strip_rn(ld), strip_rn(layer_data(ggplot(rows, aes(x, y, fill = g)) + geom_area())))
  ggfast:::compat_reset()
})

test_that("geom_area_fast draws like geom_area (one area at 1e6 rows, a stack at 2e5)", {
  # Measured 2026-12-07 on macOS, ragg 1600 x 1000, default multiplier 4:
  #   one area, 1e6-row |random walk| (seed 42): columns with top / bottom
  #     dark rows within 1 px 0.925; MAD all 0.120; > 64 levels: 0
  #   4 stacked groups x 5e4 rows (seed 44), opaque fills, no outline:
  #     per column and band, top / bottom rows within 1 px 0.935;
  #     MAD all 0.0757; > 64 levels: 0
  # Guards: within 1 px >= measured - 0.03, MAD all <= measured + 10%.
  skip_on_cran()
  set.seed(42)
  n <- 1e6
  d <- data.frame(x = seq_len(n) / n, y = cumsum(rnorm(n)))
  f_full <- withr::local_tempfile(fileext = ".png")
  f_fast <- withr::local_tempfile(fileext = ".png")
  render_png(ggplot(d, aes(x, y)) + geom_area(), f_full)
  render_png(ggplot(d, aes(x, y)) + geom_area_fast(), f_fast)
  ce <- column_extremes_agreement(f_full, f_fast); g <- gray_mad(f_full, f_fast)
  pd <- pixel_diff(f_full, f_fast)
  message(sprintf("area: within 1 px %.4f, MAD all %.4f, > 64 levels %.6f",
                  ce$frac_1px, g$mad_all, pd$frac_bigdiff_all))
  expect_gte(ce$frac_1px, 0.925 - 0.03)
  expect_lte(g$mad_all, 0.120 * 1.1)
  set.seed(44); m <- 5e4
  s <- data.frame(x = rep(seq_len(m) / m, 4), g = rep(c("a", "b", "c", "d"), each = m),
                  y = abs(c(cumsum(rnorm(m)), cumsum(rnorm(m)), cumsum(rnorm(m)), cumsum(rnorm(m)))))
  fills <- c("#e41a1c", "#377eb8", "#4daf4a", "#984ea3")
  sc <- scale_fill_manual(values = fills)
  render_png(ggplot(s, aes(x, y, fill = g)) + geom_area(colour = NA) + sc, f_full)
  render_png(ggplot(s, aes(x, y, fill = g)) + geom_area_fast(colour = NA) + sc, f_fast)
  be <- band_extremes_agreement(f_full, f_fast, fills); g <- gray_mad(f_full, f_fast)
  pd <- pixel_diff(f_full, f_fast)
  message(sprintf("area stack: within 1 px %.4f, MAD all %.4f, > 64 levels %.6f",
                  be$frac_1px, g$mad_all, pd$frac_bigdiff_all))
  expect_gte(be$frac_1px, 0.935 - 0.03)
  expect_lte(g$mad_all, 0.0757 * 1.1)
})
