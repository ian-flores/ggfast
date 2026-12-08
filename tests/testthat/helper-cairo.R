# TRUE if a cairo device really opens here. capabilities("cairo") can be
# TRUE on a machine where the cairo library fails to load (macOS without
# XQuartz): png(type = "cairo") then only warns and opens nothing.
cairo_works <- function() {
  if (.Platform$OS.type == "windows" || !isTRUE(capabilities("cairo"))) return(FALSE)
  before <- length(grDevices::dev.list())
  ok <- tryCatch({
    grDevices::png(nullfile(), 50, 50, type = "cairo")
    TRUE
  }, error = function(e) FALSE, warning = function(w) FALSE)
  opened <- length(grDevices::dev.list()) > before
  if (opened) grDevices::dev.off()
  ok && opened
}
