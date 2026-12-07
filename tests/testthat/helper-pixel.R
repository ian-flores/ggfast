render_png <- function(p, file, width = 1600, height = 1000) {
  ragg::agg_png(file, width = width, height = height, res = 72)
  on.exit(grDevices::dev.off())
  print(p)
  invisible(file)
}

# Compare two PNGs of equal size. A pixel "differs" if any RGBA channel
# differs (exact, 8-bit). "ink" pixels are those with luminance < 0.5 in
# either image (the drawn line; background, grid and panel are lighter).
pixel_diff <- function(f1, f2) {
  a <- png::readPNG(f1); b <- png::readPNG(f2)
  stopifnot(identical(dim(a), dim(b)))
  diff <- apply(abs(a - b) > (0.5 / 255), c(1, 2), any)
  lum <- function(m) 0.299 * m[, , 1] + 0.587 * m[, , 2] + 0.114 * m[, , 3]
  ink <- lum(a) < 0.5 | lum(b) < 0.5
  big <- apply(abs(a - b) > (64 / 255), c(1, 2), any)
  list(
    n_pixels = length(diff),
    frac_diff_all = mean(diff),
    frac_diff_ink = sum(diff & ink) / sum(ink),
    frac_bigdiff_all = mean(big),
    n_ink = sum(ink)
  )
}

# Panel bounding box: pixels equal to the default panel background grey92.
panel_box <- function(img) {
  bg <- abs(img[, , 1] - 235 / 255) < 0.5 / 255 & abs(img[, , 2] - 235 / 255) < 0.5 / 255 &
    abs(img[, , 3] - 235 / 255) < 0.5 / 255
  r <- range(which(rowSums(bg) > 0)); c <- range(which(colSums(bg) > 0))
  list(rows = r[1]:r[2], cols = c[1]:c[2])
}
gray255 <- function(img) 255 * (0.299 * img[, , 1] + 0.587 * img[, , 2] + 0.114 * img[, , 3])

# M4's guarantee: per pixel column (inside the panel), the top-most and
# bottom-most ink rows agree. Ink = gray < 128. A column with ink in only one
# image counts as a mismatch of Inf px.
column_extremes_agreement <- function(f_ref, f_test) {
  a <- png::readPNG(f_ref); b <- png::readPNG(f_test)
  box <- panel_box(a)
  ga <- gray255(a)[box$rows, box$cols] < 128
  gb <- gray255(b)[box$rows, box$cols] < 128
  # per COLUMN: first / last ink row. (max.col works per row, hence t().)
  ext <- function(m) {
    any_ink <- colSums(m) > 0
    top <- max.col(t(m), ties.method = "first")
    bot <- nrow(m) + 1L - max.col(t(m[nrow(m):1, , drop = FALSE]), ties.method = "first")
    top[!any_ink] <- NA; bot[!any_ink] <- NA
    list(any = any_ink, top = top, bot = bot)
  }
  ea <- ext(ga); eb <- ext(gb)
  cols <- ea$any | eb$any
  dt <- abs(ea$top - eb$top); db <- abs(ea$bot - eb$bot)
  dmax <- pmax(dt, db); dmax[is.na(dmax)] <- Inf
  dmax <- dmax[cols]
  list(n_cols = sum(cols), frac_0px = mean(dmax == 0), frac_1px = mean(dmax <= 1),
       max_px = max(dmax))
}

# Mean absolute grayscale difference (0-255) over all pixels and over ink
# pixels (gray < 128 in either image), whole image.
gray_mad <- function(f_ref, f_test) {
  ga <- gray255(png::readPNG(f_ref)); gb <- gray255(png::readPNG(f_test))
  d <- abs(ga - gb); ink <- ga < 128 | gb < 128
  list(mad_all = mean(d), mad_ink = mean(d[ink]))
}
