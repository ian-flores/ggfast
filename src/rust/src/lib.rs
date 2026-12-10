// Exported extendr kernels take many flat arguments and return nested
// tuples by design.
#![allow(clippy::too_many_arguments, clippy::type_complexity)]

use extendr_api::prelude::*;
use rayon::prelude::*;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};

// ---------------------------------------------------------------------------
// Thread control: every parallel section runs inside a cached rayon pool whose
// size is set from R (ggfast_threads(); defaults to 2 under CRAN-style core
// limits). 0 = all available cores.
// ---------------------------------------------------------------------------

static THREADS: AtomicUsize = AtomicUsize::new(0);
static POOL: Mutex<Option<(usize, Arc<rayon::ThreadPool>)>> = Mutex::new(None);

fn effective_threads() -> usize {
    // WebAssembly builds of R (webR) cannot start threads.
    if cfg!(target_family = "wasm") {
        return 1;
    }
    let n = THREADS.load(Ordering::Relaxed);
    if n == 0 {
        std::thread::available_parallelism()
            .map(|v| v.get())
            .unwrap_or(1)
    } else {
        n
    }
}

fn with_pool<T: Send, F: FnOnce() -> T + Send>(f: F) -> T {
    let n = effective_threads();
    let pool = {
        let mut guard = POOL.lock().unwrap();
        match &*guard {
            Some((k, p)) if *k == n => p.clone(),
            _ => {
                // On WebAssembly the calling thread is the pool's only
                // worker, so nothing is spawned. n is always 1 there, so
                // the pool is built once and the thread registered once.
                let builder = rayon::ThreadPoolBuilder::new().num_threads(n);
                let builder = if cfg!(target_family = "wasm") {
                    builder.use_current_thread()
                } else {
                    builder
                };
                let p = Arc::new(builder.build().expect("failed to build thread pool"));
                *guard = Some((n, p.clone()));
                p
            }
        }
    };
    pool.install(f)
}

/// Threads rayon actually uses inside the ggfast pool (for tests).
/// @noRd
#[extendr]
fn pool_threads_raw() -> i32 {
    with_pool(|| rayon::current_num_threads() as i32)
}

/// Set the number of threads (0 = all cores); returns the effective count.
/// @noRd
#[extendr]
fn set_threads_raw(n: i32) -> i32 {
    THREADS.store(n.max(0) as usize, Ordering::Relaxed);
    effective_threads() as i32
}

// ---------------------------------------------------------------------------
// M4 decimation
// ---------------------------------------------------------------------------

/// Core M4 kernel on plain slices. Returns sorted unique 0-based indices.
///
/// Rows where x or y is not finite are skipped. Buckets span the finite x
/// range [xmin, xmax] split into n_bins equal-width buckets; bucket of a row
/// is floor((x - xmin) * (n_bins / (xmax - xmin))) clamped to n_bins - 1.
/// For each non-empty bucket we keep the first and last row (by row order)
/// and the row with the minimum and the maximum y (first occurrence on ties).
/// x is assumed sorted ascending for the result to be a faithful line; the
/// algorithm itself does not depend on sortedness.
pub fn m4_core(x: &[f64], y: &[f64], n_bins: usize) -> Vec<usize> {
    let n = x.len().min(y.len());
    let mut xmin = f64::INFINITY;
    let mut xmax = f64::NEG_INFINITY;
    for i in 0..n {
        let (xi, yi) = (x[i], y[i]);
        if xi.is_finite() && yi.is_finite() {
            if xi < xmin {
                xmin = xi;
            }
            if xi > xmax {
                xmax = xi;
            }
        }
    }
    // Same as !(xmin <= xmax): also true when either bound is NaN.
    if !matches!(
        xmin.partial_cmp(&xmax),
        Some(std::cmp::Ordering::Less | std::cmp::Ordering::Equal)
    ) || n_bins == 0
    {
        return Vec::new();
    }
    let span = xmax - xmin;
    let scale = if span > 0.0 {
        n_bins as f64 / span
    } else {
        0.0
    };
    const NONE: usize = usize::MAX;
    let mut first = vec![NONE; n_bins];
    let mut last = vec![NONE; n_bins];
    let mut imin = vec![NONE; n_bins];
    let mut imax = vec![NONE; n_bins];
    let mut vmin = vec![f64::INFINITY; n_bins];
    let mut vmax = vec![f64::NEG_INFINITY; n_bins];
    for i in 0..n {
        let (xi, yi) = (x[i], y[i]);
        if !(xi.is_finite() && yi.is_finite()) {
            continue;
        }
        let mut b = ((xi - xmin) * scale).floor() as usize;
        if b >= n_bins {
            b = n_bins - 1;
        }
        if first[b] == NONE {
            first[b] = i;
        }
        last[b] = i;
        if yi < vmin[b] {
            vmin[b] = yi;
            imin[b] = i;
        }
        if yi > vmax[b] {
            vmax[b] = yi;
            imax[b] = i;
        }
    }
    let mut out = Vec::with_capacity(4 * n_bins);
    for b in 0..n_bins {
        if first[b] == NONE {
            continue;
        }
        let mut k = [first[b], last[b], imin[b], imax[b]];
        k.sort_unstable();
        let mut prev = NONE;
        for &v in k.iter() {
            if v != prev {
                out.push(v);
                prev = v;
            }
        }
    }
    // Per-bucket groups are already sorted; buckets are disjoint in index
    // space only when x is sorted, so sort globally to be safe.
    out.sort_unstable();
    out.dedup();
    out
}

/// M4 decimation indices (Rust kernel, raw). Use the R wrapper m4_indices().
/// @noRd
#[extendr]
fn m4_indices_raw(x: &[f64], y: &[f64], n_bins: i32) -> Robj {
    if x.len() != y.len() {
        throw_r_error("x and y must have the same length");
    }
    if n_bins < 1 {
        throw_r_error("n_bins must be >= 1");
    }
    let idx = m4_core(x, y, n_bins as usize);
    let v: Vec<i32> = idx.into_iter().map(|i| (i + 1) as i32).collect();
    v.into_robj()
}

// ---------------------------------------------------------------------------
// 2D count binning
// ---------------------------------------------------------------------------

#[inline(always)]
fn bin_index(v: f64, lo: f64, hi: f64, scale: f64, nb: usize) -> Option<usize> {
    // NaN fails both comparisons, so this also skips NA/NaN/Inf (Inf is out of
    // any finite range).
    if !(v >= lo && v <= hi) {
        return None;
    }
    let mut b = ((v - lo) * scale).floor() as usize;
    if b >= nb {
        b = nb - 1;
    }
    Some(b)
}

fn bin2d_chunk(
    x: &[f64],
    y: &[f64],
    xr: (f64, f64, f64),
    yr: (f64, f64, f64),
    w: usize,
    h: usize,
    counts: &mut [i32],
) {
    for (xi, yi) in x.iter().zip(y.iter()) {
        if let (Some(bx), Some(by)) = (
            bin_index(*xi, xr.0, xr.1, xr.2, w),
            bin_index(*yi, yr.0, yr.1, yr.2, h),
        ) {
            counts[bx + by * w] += 1;
        }
    }
}

fn check_bin2d_args(
    x: &[f64],
    y: &[f64],
    xmin: f64,
    xmax: f64,
    ymin: f64,
    ymax: f64,
    w: i32,
    h: i32,
) -> ((f64, f64, f64), (f64, f64, f64), usize, usize) {
    if x.len() != y.len() {
        throw_r_error("x and y must have the same length");
    }
    if w < 1 || h < 1 {
        throw_r_error("w and h must be >= 1");
    }
    if !(xmin.is_finite() && xmax.is_finite() && ymin.is_finite() && ymax.is_finite()) {
        throw_r_error("range limits must be finite");
    }
    if !(xmax >= xmin && ymax >= ymin) {
        throw_r_error("need xmax >= xmin and ymax >= ymin");
    }
    let (w, h) = (w as usize, h as usize);
    let sx = if xmax > xmin {
        w as f64 / (xmax - xmin)
    } else {
        0.0
    };
    let sy = if ymax > ymin {
        h as f64 / (ymax - ymin)
    } else {
        0.0
    };
    ((xmin, xmax, sx), (ymin, ymax, sy), w, h)
}

/// 2D count binning (Rust, single-threaded).
///
/// Returns an integer vector of length w*h in column-major order of a w x h
/// matrix: element (i, j) counts points in x-bin i (left to right) and y-bin j
/// (bottom to top). The R wrapper adds the dim attribute.
/// @noRd
#[extendr]
fn bin2d_raw(
    x: &[f64],
    y: &[f64],
    xmin: f64,
    xmax: f64,
    ymin: f64,
    ymax: f64,
    w: i32,
    h: i32,
) -> Robj {
    let (xr, yr, w, h) = check_bin2d_args(x, y, xmin, xmax, ymin, ymax, w, h);
    let mut counts = vec![0i32; w * h];
    bin2d_chunk(x, y, xr, yr, w, h, &mut counts);
    counts.into_robj()
}

/// 2D count binning (Rust, rayon parallel over chunks with per-thread grids).
/// Same contract as bin2d_raw.
/// @noRd
#[extendr]
fn bin2d_par_raw(
    x: &[f64],
    y: &[f64],
    xmin: f64,
    xmax: f64,
    ymin: f64,
    ymax: f64,
    w: i32,
    h: i32,
) -> Robj {
    let (xr, yr, w, h) = check_bin2d_args(x, y, xmin, xmax, ymin, ymax, w, h);
    let total = with_pool(|| {
        let nthreads = rayon::current_num_threads().max(1);
        let chunk = (x.len() / nthreads).max(1 << 16);
        x.par_chunks(chunk)
            .zip(y.par_chunks(chunk))
            .map(|(xc, yc)| {
                let mut c = vec![0i32; w * h];
                bin2d_chunk(xc, yc, xr, yr, w, h, &mut c);
                c
            })
            .reduce(
                || vec![0i32; w * h],
                |mut a, b| {
                    for (ai, bi) in a.iter_mut().zip(b.iter()) {
                        *ai += *bi;
                    }
                    a
                },
            )
    });
    total.into_robj()
}

// ---------------------------------------------------------------------------
// Grouped, NA-breaking, windowed M4 (used by geom_line_fast and stat_m4)
// ---------------------------------------------------------------------------

const NONE: usize = usize::MAX;
const LEFT: i64 = -1;

#[derive(Clone)]
struct M4State {
    bucket: i64, // current bucket; i64::MIN = none
    first: usize,
    last: usize,
    imin: usize,
    imax: usize,
    vmin: f64,
    vmax: f64,
    nf_first: usize, // current run of non-finite y, NONE if not in a run
    nf_last: usize,
    nf_class: u8, // 1 = NA/NaN, 2 = +Inf, 3 = -Inf
}

impl M4State {
    fn new() -> Self {
        M4State {
            bucket: i64::MIN,
            first: NONE,
            last: NONE,
            imin: NONE,
            imax: NONE,
            vmin: f64::INFINITY,
            vmax: f64::NEG_INFINITY,
            nf_first: NONE,
            nf_last: NONE,
            nf_class: 0,
        }
    }
    fn flush(&mut self, n_bins: i64, out: &mut Vec<usize>) {
        if self.bucket == i64::MIN {
            return;
        }
        if self.bucket == LEFT {
            // left of the window: only the row closest to the window
            out.push(self.last);
        } else if self.bucket == n_bins {
            // right of the window: only the row closest to the window
            out.push(self.first);
        } else {
            out.push(self.first);
            out.push(self.last);
            out.push(self.imin);
            out.push(self.imax);
        }
        self.bucket = i64::MIN;
    }
    fn flush_nf(&mut self, out: &mut Vec<usize>) {
        if self.nf_first != NONE {
            out.push(self.nf_first);
            out.push(self.nf_last);
            self.nf_first = NONE;
            self.nf_last = NONE;
            self.nf_class = 0;
        }
    }
}

fn nonfinite_class(v: f64) -> u8 {
    if v.is_nan() {
        1
    } else if v > 0.0 {
        2
    } else {
        3
    }
}

/// Grouped M4. Rows are visited in x order within each group (data order if
/// already sorted per group, otherwise a computed permutation).
/// * Rows with non-finite x are all kept untouched (ggplot2 then removes NA x
///   with its usual warning, or draws Inf x at the panel edge).
/// * A run of rows with non-finite y of one class (NA/NaN, +Inf or -Inf) is
///   kept as its first and last row and resets the bucket state, so NA breaks
///   the line and Inf runs are drawn along the panel edge, as in geom_line.
/// * Buckets are equal-width over the group's window [lo, hi]: the group's
///   entry in group_windows (2 * n_groups values; NaN = unset) else the
///   global [lo_in, hi_in] else the finite x range of all rows. Rows left of
///   lo keep only the last one, rows right of hi only the first one (so a
///   zoomed window still draws its edge segments).
///
/// group: empty = one group; otherwise ids in 1..=n_groups (others dropped).
/// Returns sorted unique 0-based row indices.
pub fn m4_grouped_core(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: usize,
    lo_in: f64,
    hi_in: f64,
    n_bins: usize,
    group_windows: &[f64],
) -> Vec<usize> {
    let n = x.len();
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) } else { 1 };
    let gid = |i: usize| -> Option<usize> {
        if grouped {
            let g = group[i];
            if g >= 1 && (g as usize) <= ng {
                Some(g as usize - 1)
            } else {
                None
            }
        } else {
            Some(0)
        }
    };
    if n_bins == 0 {
        return Vec::new();
    }
    let has_gw = group_windows.len() == 2 * ng;
    // global window (data range if unset)
    let (mut lo, mut hi) = (lo_in, hi_in);
    if !lo.is_finite() || !hi.is_finite() {
        let mut mn = f64::INFINITY;
        let mut mx = f64::NEG_INFINITY;
        for (i, &xi) in x.iter().enumerate() {
            if xi.is_finite() && gid(i).is_some() {
                if xi < mn {
                    mn = xi;
                }
                if xi > mx {
                    mx = xi;
                }
            }
        }
        if !lo.is_finite() {
            lo = mn;
        }
        if !hi.is_finite() {
            hi = mx;
        }
    }
    let nb = n_bins as i64;
    // per-group (lo, hi, scale)
    let mut win: Vec<(f64, f64, f64)> = Vec::with_capacity(ng);
    for g in 0..ng {
        let (mut l, mut h) = (lo, hi);
        if has_gw {
            if group_windows[2 * g].is_finite() {
                l = group_windows[2 * g];
            }
            if group_windows[2 * g + 1].is_finite() {
                h = group_windows[2 * g + 1];
            }
        }
        let span = h - l;
        let sc = if span > 0.0 {
            n_bins as f64 / span
        } else {
            0.0
        };
        win.push((l, h, sc));
    }
    let bucket_of = |g: usize, xi: f64| -> i64 {
        let (l, h, sc) = win[g];
        if xi < l {
            LEFT
        } else if xi > h {
            nb
        } else {
            let b = ((xi - l) * sc).floor() as i64;
            if b >= nb {
                nb - 1
            } else {
                b
            }
        }
    };
    // sortedness per group (finite x only)
    let mut last_x = vec![f64::NEG_INFINITY; ng];
    let mut sorted = true;
    for (i, &xi) in x.iter().enumerate() {
        if !xi.is_finite() {
            continue;
        }
        if let Some(g) = gid(i) {
            if xi < last_x[g] {
                sorted = false;
                break;
            }
            last_x[g] = xi;
        }
    }
    let mut st = vec![M4State::new(); ng];
    let mut out: Vec<usize> = Vec::with_capacity(4 * n_bins.min(n) + 16);
    let visit = |i: usize, st: &mut Vec<M4State>, out: &mut Vec<usize>| {
        let g = match gid(i) {
            Some(g) => g,
            None => return,
        };
        let xi = x[i];
        if !xi.is_finite() {
            out.push(i);
            return;
        }
        let s = &mut st[g];
        let yi = y[i];
        if !yi.is_finite() {
            s.flush(nb, out);
            let c = nonfinite_class(yi);
            if s.nf_first != NONE && s.nf_class != c {
                s.flush_nf(out);
            }
            if s.nf_first == NONE {
                s.nf_first = i;
                s.nf_class = c;
            }
            s.nf_last = i;
            return;
        }
        s.flush_nf(out);
        let b = bucket_of(g, xi);
        if b != s.bucket {
            s.flush(nb, out);
            s.bucket = b;
            s.first = i;
            s.imin = i;
            s.imax = i;
            s.vmin = yi;
            s.vmax = yi;
        } else {
            if yi < s.vmin {
                s.vmin = yi;
                s.imin = i;
            }
            if yi > s.vmax {
                s.vmax = yi;
                s.imax = i;
            }
        }
        s.last = i;
    };
    if sorted {
        for i in 0..n {
            visit(i, &mut st, &mut out);
        }
    } else {
        let mut perm: Vec<u32> = Vec::with_capacity(n);
        for (i, xi) in x.iter().enumerate() {
            if gid(i).is_none() {
                continue;
            }
            if xi.is_finite() {
                perm.push(i as u32);
            } else {
                out.push(i);
            }
        }
        with_pool(|| {
            perm.par_sort_unstable_by(|&a, &b| {
                let (a, b) = (a as usize, b as usize);
                gid(a)
                    .cmp(&gid(b))
                    .then(x[a].partial_cmp(&x[b]).unwrap())
                    .then(a.cmp(&b))
            })
        });
        for &i in perm.iter() {
            visit(i as usize, &mut st, &mut out);
        }
    }
    for s in st.iter_mut() {
        s.flush(nb, &mut out);
        s.flush_nf(&mut out);
    }
    out.sort_unstable();
    out.dedup();
    out
}

/// @noRd
#[extendr]
fn m4_grouped_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: i32,
    lo: f64,
    hi: f64,
    n_bins: i32,
    group_windows: &[f64],
) -> Robj {
    if x.len() != y.len() {
        throw_r_error("x and y must have the same length");
    }
    if !group_windows.is_empty() && group_windows.len() != 2 * (n_groups.max(1) as usize) {
        throw_r_error("group_windows must be empty or have length 2 * n_groups");
    }
    if !group.is_empty() && group.len() != x.len() {
        throw_r_error("group must be empty or the same length as x");
    }
    if x.len() >= u32::MAX as usize {
        throw_r_error("too many rows");
    }
    if n_bins < 1 {
        throw_r_error("n_bins must be >= 1");
    }
    let idx = m4_grouped_core(
        x,
        y,
        group,
        n_groups.max(1) as usize,
        lo,
        hi,
        n_bins as usize,
        group_windows,
    );
    let v: Vec<i32> = idx.into_iter().map(|i| (i + 1) as i32).collect();
    v.into_robj()
}

// ---------------------------------------------------------------------------
// Grouped finite range and grouped 2D binning (used by geom_point_fast)
// ---------------------------------------------------------------------------

/// Per group: over rows where both x and y are finite, returns a double
/// vector of length 8 * n_groups laid out per group as
/// (xmin, xmax, ymin, ymax, i_xmin, i_xmax, i_ymin, i_ymax) (1-based row
/// indices stored as doubles; NaN / 0 when the group has no finite rows).
/// group: empty = one group. One pass, no copies of x or y.
/// @noRd
#[extendr]
fn range2d_grouped_raw(x: &[f64], y: &[f64], group: &[i32], n_groups: i32) -> Robj {
    if x.len() != y.len() || (!group.is_empty() && group.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) as usize } else { 1 };
    let mut r = vec![
        [
            f64::INFINITY,
            f64::NEG_INFINITY,
            f64::INFINITY,
            f64::NEG_INFINITY
        ];
        ng
    ];
    let mut ix = vec![[NONE; 4]; ng];
    for i in 0..x.len() {
        let (xi, yi) = (x[i], y[i]);
        if !(xi.is_finite() && yi.is_finite()) {
            continue;
        }
        let g = if grouped {
            let g = group[i];
            if g < 1 || g as usize > ng {
                continue;
            }
            g as usize - 1
        } else {
            0
        };
        let (rg, ig) = (&mut r[g], &mut ix[g]);
        if xi < rg[0] {
            rg[0] = xi;
            ig[0] = i;
        }
        if xi > rg[1] {
            rg[1] = xi;
            ig[1] = i;
        }
        if yi < rg[2] {
            rg[2] = yi;
            ig[2] = i;
        }
        if yi > rg[3] {
            rg[3] = yi;
            ig[3] = i;
        }
    }
    let mut out = Vec::with_capacity(8 * ng);
    for g in 0..ng {
        for (&ik, &rk) in ix[g].iter().zip(r[g].iter()) {
            out.push(if ik == NONE { f64::NAN } else { rk });
        }
        for &ik in ix[g].iter() {
            out.push(if ik == NONE { 0.0 } else { (ik + 1) as f64 });
        }
    }
    out.into_robj()
}

/// Per-group 2D binning. windows: 4 * n_groups doubles
/// (xmin, xmax, ymin, ymax) per group (a group with a non-finite window is
/// skipped). Returns integer vector n_groups * w * h; block g is a w x h
/// column-major grid with the same convention as bin2d_raw.
/// @noRd
#[extendr]
fn bin2d_grouped_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: i32,
    windows: &[f64],
    w: i32,
    h: i32,
    parallel: bool,
) -> Robj {
    if x.len() != y.len() || (!group.is_empty() && group.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    if w < 1 || h < 1 {
        throw_r_error("w and h must be >= 1");
    }
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) as usize } else { 1 };
    if windows.len() != 4 * ng {
        throw_r_error("windows must have length 4 * n_groups");
    }
    let (w, h) = (w as usize, h as usize);
    let cell = w * h;
    let mut params: Vec<Option<((f64, f64, f64), (f64, f64, f64))>> = Vec::with_capacity(ng);
    for g in 0..ng {
        let (x0, x1, y0, y1) = (
            windows[4 * g],
            windows[4 * g + 1],
            windows[4 * g + 2],
            windows[4 * g + 3],
        );
        if x0.is_finite()
            && x1.is_finite()
            && y0.is_finite()
            && y1.is_finite()
            && x1 >= x0
            && y1 >= y0
        {
            let sx = if x1 > x0 { w as f64 / (x1 - x0) } else { 0.0 };
            let sy = if y1 > y0 { h as f64 / (y1 - y0) } else { 0.0 };
            params.push(Some(((x0, x1, sx), (y0, y1, sy))));
        } else {
            params.push(None);
        }
    }
    let run = |lo: usize, hi: usize, counts: &mut [i32]| {
        for i in lo..hi {
            let g = if grouped {
                let g = group[i];
                if g < 1 || g as usize > ng {
                    continue;
                }
                g as usize - 1
            } else {
                0
            };
            if let Some((xr, yr)) = params[g] {
                if let (Some(bx), Some(by)) = (
                    bin_index(x[i], xr.0, xr.1, xr.2, w),
                    bin_index(y[i], yr.0, yr.1, yr.2, h),
                ) {
                    counts[g * cell + bx + by * w] += 1;
                }
            }
        }
    };
    let n = x.len();
    let total = if parallel && n > (1 << 20) && ng * cell <= (1 << 24) {
        with_pool(|| {
            let nthreads = rayon::current_num_threads().max(1);
            let chunk = (n / nthreads).max(1 << 16);
            let starts: Vec<usize> = (0..n).step_by(chunk).collect();
            starts
                .par_iter()
                .map(|&s| {
                    let mut c = vec![0i32; ng * cell];
                    run(s, (s + chunk).min(n), &mut c);
                    c
                })
                .reduce(
                    || vec![0i32; ng * cell],
                    |mut a, b| {
                        for (ai, bi) in a.iter_mut().zip(b.iter()) {
                            *ai += *bi;
                        }
                        a
                    },
                )
        })
    } else {
        let mut c = vec![0i32; ng * cell];
        run(0, n, &mut c);
        c
    };
    total.into_robj()
}

/// Map a w x h count grid (bin2d layout) to a row-major nativeRaster pixel
/// vector (h rows top to bottom, w columns). keys: sorted distinct counts,
/// cols: packed native RGBA ints for each key. Zero / unknown -> transparent.
/// @noRd
#[extendr]
fn counts_to_native_raw(counts: &[i32], w: i32, h: i32, keys: &[i32], cols: &[i32]) -> Robj {
    let (w, h) = (w as usize, h as usize);
    if counts.len() != w * h || keys.len() != cols.len() {
        throw_r_error("bad dimensions");
    }
    let mut out = vec![0i32; w * h];
    for r in 0..h {
        let by = h - 1 - r;
        for c in 0..w {
            let v = counts[c + by * w];
            if v > 0 {
                if let Ok(k) = keys.binary_search(&v) {
                    out[r * w + c] = cols[k];
                }
            }
        }
    }
    out.into_robj()
}

fn srgb_to_linear(c: f64) -> f64 {
    let c = c / 255.0;
    if c <= 0.04045 {
        c / 12.92
    } else {
        ((c + 0.055) / 1.055).powf(2.4)
    }
}

fn linear_to_srgb(v: f64) -> f64 {
    let v = v.clamp(0.0, 1.0);
    let c = if v <= 0.0031308 {
        12.92 * v
    } else {
        1.055 * v.powf(1.0 / 2.4) - 0.055
    };
    c * 255.0
}

/// Blend per-level count grids into one row-major nativeRaster.
/// counts: n_levels blocks of w x h (bin2d layout). rgb: 3 * n_levels values
/// 0-255 (level k at 3k..3k+2). Cell colour = count-weighted mean of the
/// level colours, in linear light (decode sRGB, average, re-encode) when
/// `linear`, else of the sRGB values. Alpha: looked up from the cell's total
/// count in (alpha_keys sorted, alpha_vals in 0..1) when given, else
/// min_alpha + (1 - min_alpha) * log1p(total) / log1p(max_total). Empty
/// cells are transparent.
/// @noRd
#[extendr]
fn blend_native_raw(
    counts: &[i32],
    n_levels: i32,
    w: i32,
    h: i32,
    rgb: &[f64],
    linear: bool,
    alpha_keys: &[i32],
    alpha_vals: &[f64],
    max_total: f64,
    min_alpha: f64,
) -> Robj {
    let (l, w, h) = (n_levels.max(0) as usize, w as usize, h as usize);
    let cell = w * h;
    if counts.len() != l * cell || rgb.len() != 3 * l || alpha_keys.len() != alpha_vals.len() {
        throw_r_error("bad dimensions");
    }
    let col: Vec<f64> = if linear {
        rgb.iter().map(|&c| srgb_to_linear(c)).collect()
    } else {
        rgb.to_vec()
    };
    let denom = (1.0 + max_total.max(1.0)).ln();
    let mut out = vec![0i32; cell];
    for r in 0..h {
        let by = h - 1 - r;
        for c in 0..w {
            let idx = c + by * w;
            let mut tot = 0.0f64;
            let mut tot_i: i64 = 0;
            let (mut sr, mut sg, mut sb) = (0.0f64, 0.0f64, 0.0f64);
            for k in 0..l {
                let v = counts[k * cell + idx];
                if v > 0 {
                    tot_i += v as i64;
                    let v = v as f64;
                    tot += v;
                    sr += v * col[3 * k];
                    sg += v * col[3 * k + 1];
                    sb += v * col[3 * k + 2];
                }
            }
            if tot > 0.0 {
                let a = if alpha_keys.is_empty() {
                    min_alpha + (1.0 - min_alpha) * ((1.0 + tot).ln() / denom).min(1.0)
                } else {
                    match alpha_keys.binary_search(&(tot_i.min(i32::MAX as i64) as i32)) {
                        Ok(j) => alpha_vals[j],
                        Err(_) => 1.0,
                    }
                };
                let (mr, mg, mb) = (sr / tot, sg / tot, sb / tot);
                let (er, eg, eb) = if linear {
                    (linear_to_srgb(mr), linear_to_srgb(mg), linear_to_srgb(mb))
                } else {
                    (mr, mg, mb)
                };
                let px = |v: f64| -> u32 { (v.round().clamp(0.0, 255.0)) as u32 };
                let packed: u32 =
                    px(er) | (px(eg) << 8) | (px(eb) << 16) | (px(a.clamp(0.0, 1.0) * 255.0) << 24);
                out[r * w + c] = packed as i32;
            }
        }
    }
    out.into_robj()
}

/// Per-group 2D binning with a grid size per group. windows: 4 * n_groups
/// (xmin, xmax, ymin, ymax); ws, hs: grid size per group. Returns the
/// concatenation of the groups' w x h blocks (bin2d layout), block g of
/// length ws(g) * hs(g), in group order.
/// @noRd
#[extendr]
fn bin2d_grouped_var_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: i32,
    windows: &[f64],
    ws: &[i32],
    hs: &[i32],
    parallel: bool,
) -> Robj {
    if x.len() != y.len() || (!group.is_empty() && group.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) as usize } else { 1 };
    if windows.len() != 4 * ng || ws.len() != ng || hs.len() != ng {
        throw_r_error("windows / ws / hs have the wrong length");
    }
    let mut off = vec![0usize; ng + 1];
    let mut params: Vec<Option<((f64, f64, f64), (f64, f64, f64), usize, usize)>> =
        Vec::with_capacity(ng);
    for g in 0..ng {
        let (w, h) = (ws[g].max(1) as usize, hs[g].max(1) as usize);
        off[g + 1] = off[g] + w * h;
        let (x0, x1, y0, y1) = (
            windows[4 * g],
            windows[4 * g + 1],
            windows[4 * g + 2],
            windows[4 * g + 3],
        );
        if x0.is_finite()
            && x1.is_finite()
            && y0.is_finite()
            && y1.is_finite()
            && x1 >= x0
            && y1 >= y0
        {
            let sx = if x1 > x0 { w as f64 / (x1 - x0) } else { 0.0 };
            let sy = if y1 > y0 { h as f64 / (y1 - y0) } else { 0.0 };
            params.push(Some(((x0, x1, sx), (y0, y1, sy), w, h)));
        } else {
            params.push(None);
        }
    }
    let total_cells = off[ng];
    let run = |lo: usize, hi: usize, counts: &mut [i32]| {
        for i in lo..hi {
            let g = if grouped {
                let g = group[i];
                if g < 1 || g as usize > ng {
                    continue;
                }
                g as usize - 1
            } else {
                0
            };
            if let Some((xr, yr, w, h)) = params[g] {
                if let (Some(bx), Some(by)) = (
                    bin_index(x[i], xr.0, xr.1, xr.2, w),
                    bin_index(y[i], yr.0, yr.1, yr.2, h),
                ) {
                    counts[off[g] + bx + by * w] += 1;
                }
            }
        }
    };
    let n = x.len();
    let total = if parallel && n > (1 << 20) && total_cells <= (1 << 24) {
        with_pool(|| {
            let nthreads = rayon::current_num_threads().max(1);
            let chunk = (n / nthreads).max(1 << 16);
            let starts: Vec<usize> = (0..n).step_by(chunk).collect();
            starts
                .par_iter()
                .map(|&s| {
                    let mut c = vec![0i32; total_cells];
                    run(s, (s + chunk).min(n), &mut c);
                    c
                })
                .reduce(
                    || vec![0i32; total_cells],
                    |mut a, b| {
                        for (ai, bi) in a.iter_mut().zip(b.iter()) {
                            *ai += *bi;
                        }
                        a
                    },
                )
        })
    } else {
        let mut c = vec![0i32; total_cells];
        run(0, n, &mut c);
        c
    };
    total.into_robj()
}

/// Hasher for CHARSXP addresses: one multiply plus a shift (Fibonacci
/// hashing). Addresses are distinct per cached string, so no DoS resistance
/// is needed and SipHash would dominate the loop.
#[derive(Default)]
struct PtrHasher(u64);

impl std::hash::Hasher for PtrHasher {
    fn finish(&self) -> u64 {
        self.0
    }
    fn write(&mut self, bytes: &[u8]) {
        for &b in bytes {
            self.0 = (self.0.rotate_left(8) ^ b as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15);
        }
    }
    fn write_usize(&mut self, i: usize) {
        let h = (i as u64).wrapping_mul(0x9E37_79B9_7F4A_7C15);
        self.0 = h ^ (h >> 29);
    }
}

type PtrMap = std::collections::HashMap<usize, i32, std::hash::BuildHasherDefault<PtrHasher>>;

/// First-appearance group ids for a character vector, hashing the CHARSXP
/// address (R caches CHARSXPs, so equal strings with the same encoding share
/// one address; NA_character_ is a single CHARSXP and so one group). Matches
/// vctrs::vec_group_id() when every non-ASCII value is UTF-8 marked; the R
/// caller checks that on the unique values and falls back otherwise.
/// Returns list(code = 1-based ids or NULL, first = 1-based row of each
/// group's first appearance, n = number of groups). Stops early once more
/// than max_levels groups are seen: then code is NULL and n = max_levels + 1.
/// @noRd
#[extendr]
fn chr_group_ids_raw(x: Strings, max_levels: i32) -> Robj {
    // An empty character vector has no data pointer to make a slice from.
    let s: &[Rstr] = if x.is_empty() { &[] } else { x.as_slice() };
    let n = s.len();
    let max_levels = max_levels.max(0) as usize;
    let mut code = Integers::new(n);
    // A linear scan over the few addresses seen was measured slower than
    // this map (branchy on random level order), so the map is used always.
    let mut first: Vec<i32> = Vec::new();
    let mut map = PtrMap::default();
    let (mut last_p, mut last_id) = (0usize, 0i32);
    let mut overflow = false;
    {
        let out: &mut [Rint] = &mut code;
        for (i, (r, o)) in s.iter().zip(out.iter_mut()).enumerate() {
            let p = unsafe { r.get() } as usize;
            if p != last_p || last_id == 0 {
                last_id = match map.get(&p) {
                    Some(&id) => id,
                    None => {
                        if first.len() >= max_levels {
                            overflow = true;
                            break;
                        }
                        first.push((i + 1) as i32);
                        let id = first.len() as i32;
                        map.insert(p, id);
                        id
                    }
                };
                last_p = p;
            }
            *o = Rint::from(last_id);
        }
    }
    if overflow {
        return list!(code = (), first = first, n = (max_levels + 1) as i32).into_robj();
    }
    let ng = first.len() as i32;
    list!(code = code, first = first, n = ng).into_robj()
}

/// Distinct integer codes present (for integer / logical / factor input),
/// found with a bitmap over the code range: one pass, no n-length output.
/// Returns c(min, max, has_na, present codes...) or NULL when the range is
/// wider than 2^24 (caller falls back to hashing).
/// @noRd
#[extendr]
fn code_levels_raw(code: &[i32]) -> Robj {
    let na = i32::MIN;
    let (mut mn, mut mx, mut has_na) = (i32::MAX, i32::MIN + 1, false);
    let mut any = false;
    for &c in code {
        if c == na {
            has_na = true;
            continue;
        }
        any = true;
        if c < mn {
            mn = c;
        }
        if c > mx {
            mx = c;
        }
    }
    if !any {
        return vec![0, -1, has_na as i32].into_robj();
    }
    let span = (mx as i64 - mn as i64 + 1) as usize;
    if span > (1 << 24) {
        return ().into_robj();
    }
    let mut seen = vec![false; span];
    for &c in code {
        if c != na {
            seen[(c as i64 - mn as i64) as usize] = true;
        }
    }
    let mut out = vec![mn, mx, has_na as i32];
    for (k, &s) in seen.iter().enumerate() {
        if s {
            out.push((mn as i64 + k as i64) as i32);
        }
    }
    out.into_robj()
}

/// 2D binning into (panel, level) blocks with the block id computed per row
/// from raw codes: level = lut(code - cmin) (0 = skip), NA code -> na_level
/// (0 = skip); block = panel + (level - 1) * n_panels. Panel g has grid
/// ws(g) x hs(g) and window windows(4g to 4g+3); blocks are level-major and
/// concatenated (same layout as bin2d_grouped_var_raw with those ids).
/// @noRd
#[extendr]
fn bin2d_levels_var_raw(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    n_panels: i32,
    code: &[i32],
    cmin: i32,
    lut: &[i32],
    na_level: i32,
    n_levels: i32,
    windows: &[f64],
    ws: &[i32],
    hs: &[i32],
    parallel: bool,
) -> Robj {
    let n = x.len();
    if y.len() != n || code.len() != n || (!panel.is_empty() && panel.len() != n) {
        throw_r_error("length mismatch");
    }
    let gp = n_panels.max(1) as usize;
    let nl = n_levels.max(1) as usize;
    if windows.len() != 4 * gp || ws.len() != gp || hs.len() != gp {
        throw_r_error("windows / ws / hs have the wrong length");
    }
    let nb = gp * nl;
    let mut off = vec![0usize; nb + 1];
    for b in 0..nb {
        let g = b % gp;
        off[b + 1] = off[b] + (ws[g].max(1) as usize) * (hs[g].max(1) as usize);
    }
    let mut params: Vec<Option<((f64, f64, f64), (f64, f64, f64), usize, usize)>> =
        Vec::with_capacity(gp);
    for g in 0..gp {
        let (w, h) = (ws[g].max(1) as usize, hs[g].max(1) as usize);
        let (x0, x1, y0, y1) = (
            windows[4 * g],
            windows[4 * g + 1],
            windows[4 * g + 2],
            windows[4 * g + 3],
        );
        if x0.is_finite()
            && x1.is_finite()
            && y0.is_finite()
            && y1.is_finite()
            && x1 >= x0
            && y1 >= y0
        {
            let sx = if x1 > x0 { w as f64 / (x1 - x0) } else { 0.0 };
            let sy = if y1 > y0 { h as f64 / (y1 - y0) } else { 0.0 };
            params.push(Some(((x0, x1, sx), (y0, y1, sy), w, h)));
        } else {
            params.push(None);
        }
    }
    let total_cells = off[nb];
    let na = i32::MIN;
    let run = |lo: usize, hi: usize, counts: &mut [i32]| {
        for i in lo..hi {
            let g = if panel.is_empty() {
                0
            } else {
                let p = panel[i];
                if p < 1 || p as usize > gp {
                    continue;
                }
                p as usize - 1
            };
            let c = code[i];
            let lv = if c == na {
                na_level
            } else {
                let k = c as i64 - cmin as i64;
                if k < 0 || k as usize >= lut.len() {
                    0
                } else {
                    lut[k as usize]
                }
            };
            if lv < 1 || lv as usize > nl {
                continue;
            }
            if let Some((xr, yr, w, h)) = params[g] {
                if let (Some(bx), Some(by)) = (
                    bin_index(x[i], xr.0, xr.1, xr.2, w),
                    bin_index(y[i], yr.0, yr.1, yr.2, h),
                ) {
                    let b = g + (lv as usize - 1) * gp;
                    counts[off[b] + bx + by * w] += 1;
                }
            }
        }
    };
    let total = if parallel && n > (1 << 20) && total_cells <= (1 << 24) {
        with_pool(|| {
            let nthreads = rayon::current_num_threads().max(1);
            let chunk = (n / nthreads).max(1 << 16);
            let starts: Vec<usize> = (0..n).step_by(chunk).collect();
            starts
                .par_iter()
                .map(|&s| {
                    let mut c = vec![0i32; total_cells];
                    run(s, (s + chunk).min(n), &mut c);
                    c
                })
                .reduce(
                    || vec![0i32; total_cells],
                    |mut a, b| {
                        for (ai, bi) in a.iter_mut().zip(b.iter()) {
                            *ai += *bi;
                        }
                        a
                    },
                )
        })
    } else {
        let mut c = vec![0i32; total_cells];
        run(0, n, &mut c);
        c
    };
    total.into_robj()
}

// ---------------------------------------------------------------------------
// Line-family kernels (geom_area_fast, geom_ribbon_fast, geom_path_fast)
// ---------------------------------------------------------------------------

/// Per-group bucket windows (lo, hi, scale): the group's entry in
/// group_windows (2 * ng values, NaN = unset) else the global [lo_in, hi_in]
/// else the finite x range of the rows whose id is valid.
fn bucket_windows(
    x: &[f64],
    gid: &dyn Fn(usize) -> Option<usize>,
    ng: usize,
    lo_in: f64,
    hi_in: f64,
    n_bins: usize,
    group_windows: &[f64],
) -> Vec<(f64, f64, f64)> {
    let (mut lo, mut hi) = (lo_in, hi_in);
    if !lo.is_finite() || !hi.is_finite() {
        let mut mn = f64::INFINITY;
        let mut mx = f64::NEG_INFINITY;
        for (i, &xi) in x.iter().enumerate() {
            if xi.is_finite() && gid(i).is_some() {
                mn = mn.min(xi);
                mx = mx.max(xi);
            }
        }
        if !lo.is_finite() {
            lo = mn;
        }
        if !hi.is_finite() {
            hi = mx;
        }
    }
    let has_gw = group_windows.len() == 2 * ng;
    (0..ng)
        .map(|g| {
            let (mut l, mut h) = (lo, hi);
            if has_gw {
                if group_windows[2 * g].is_finite() {
                    l = group_windows[2 * g];
                }
                if group_windows[2 * g + 1].is_finite() {
                    h = group_windows[2 * g + 1];
                }
            }
            let span = h - l;
            let sc = if span > 0.0 {
                n_bins as f64 / span
            } else {
                0.0
            };
            (l, h, sc)
        })
        .collect()
}

/// Bucket of x in a window: -1 left of it, n_bins right of it.
fn bucket_in(w: (f64, f64, f64), xi: f64, nb: i64) -> i64 {
    let (l, h, sc) = w;
    if xi < l {
        LEFT
    } else if xi > h {
        nb
    } else {
        (((xi - l) * sc).floor() as i64).min(nb - 1)
    }
}

/// Bucket state for k value series: first and last row, and per series the
/// rows holding the minimum and maximum (first occurrence on ties).
#[derive(Clone)]
struct ExtState {
    bucket: i64,
    first: usize,
    last: usize,
    imin: Vec<usize>,
    imax: Vec<usize>,
    vmin: Vec<f64>,
    vmax: Vec<f64>,
    na_first: usize,
    na_last: usize,
}

impl ExtState {
    fn new(k: usize) -> Self {
        ExtState {
            bucket: i64::MIN,
            first: NONE,
            last: NONE,
            imin: vec![NONE; k],
            imax: vec![NONE; k],
            vmin: vec![0.0; k],
            vmax: vec![0.0; k],
            na_first: NONE,
            na_last: NONE,
        }
    }
    fn flush(&mut self, nb: i64, out: &mut Vec<usize>) {
        if self.bucket == i64::MIN {
            return;
        }
        if self.bucket == LEFT {
            out.push(self.last);
        } else if self.bucket == nb {
            out.push(self.first);
        } else {
            out.push(self.first);
            out.push(self.last);
            out.extend_from_slice(&self.imin);
            out.extend_from_slice(&self.imax);
        }
        self.bucket = i64::MIN;
    }
    fn flush_na(&mut self, out: &mut Vec<usize>) {
        if self.na_first != NONE {
            out.push(self.na_first);
            out.push(self.na_last);
            self.na_first = NONE;
            self.na_last = NONE;
        }
    }
    /// Row i with values v (all non-NaN) in bucket b.
    fn add(&mut self, i: usize, b: i64, v: &dyn Fn(usize) -> f64, nb: i64, out: &mut Vec<usize>) {
        self.flush_na(out);
        if b != self.bucket {
            self.flush(nb, out);
            self.bucket = b;
            self.first = i;
            for s in 0..self.imin.len() {
                let vs = v(s);
                self.imin[s] = i;
                self.imax[s] = i;
                self.vmin[s] = vs;
                self.vmax[s] = vs;
            }
        } else {
            for s in 0..self.imin.len() {
                let vs = v(s);
                if vs < self.vmin[s] {
                    self.vmin[s] = vs;
                    self.imin[s] = i;
                }
                if vs > self.vmax[s] {
                    self.vmax[s] = vs;
                    self.imax[s] = i;
                }
            }
        }
        self.last = i;
    }
    /// Row i with a NaN value: ends the bucket, extends the NA run.
    fn add_na(&mut self, i: usize, nb: i64, out: &mut Vec<usize>) {
        self.flush(nb, out);
        if self.na_first == NONE {
            self.na_first = i;
        }
        self.na_last = i;
    }
}

/// Visiting order: 0..n if x is non-decreasing within every group (finite x
/// only), else the rows with finite x and a valid id sorted by (group, x,
/// row). Rows with non-finite x and a valid id are pushed to `passed`.
fn group_x_order(
    x: &[f64],
    gid: &(dyn Fn(usize) -> Option<usize> + Sync),
    ng: usize,
    passed: &mut Vec<usize>,
) -> Option<Vec<u32>> {
    let mut last_x = vec![f64::NEG_INFINITY; ng];
    let mut sorted = true;
    for (i, &xi) in x.iter().enumerate() {
        if !xi.is_finite() {
            continue;
        }
        if let Some(g) = gid(i) {
            if xi < last_x[g] {
                sorted = false;
                break;
            }
            last_x[g] = xi;
        }
    }
    if sorted {
        return None;
    }
    let mut perm: Vec<u32> = Vec::with_capacity(x.len());
    for (i, xi) in x.iter().enumerate() {
        if gid(i).is_none() {
            continue;
        }
        if xi.is_finite() {
            perm.push(i as u32);
        } else {
            passed.push(i);
        }
    }
    with_pool(|| {
        perm.par_sort_unstable_by(|&a, &b| {
            let (a, b) = (a as usize, b as usize);
            gid(a)
                .cmp(&gid(b))
                .then(x[a].partial_cmp(&x[b]).unwrap())
                .then(a.cmp(&b))
        })
    });
    Some(perm)
}

/// Grouped extrema reduction for k value series (k = 1: geom_area's y,
/// k = 2: geom_ribbon's ymin and ymax; R passes v2 empty for k = 1). Rows are visited in x order within each
/// group. Per group and bucket it keeps the first and last row and, for
/// every series, the rows holding its minimum and maximum. Same windows and
/// edge rules as m4_grouped_core. Differences from it: +-Inf values are
/// ordinary values (the largest / smallest), and a row where any series is
/// NaN / NA joins an NA run, which ends the bucket and keeps its first and
/// last row (so the ribbon breaks there as in ggplot2). Rows with non-finite
/// x are all kept.
/// vals: the k series, each of length n.
/// Returns sorted unique 0-based row indices.
pub fn extrema_grouped_core(
    x: &[f64],
    vals: &[&[f64]],
    group: &[i32],
    n_groups: usize,
    lo_in: f64,
    hi_in: f64,
    n_bins: usize,
    group_windows: &[f64],
) -> Vec<usize> {
    let n = x.len();
    let k = vals.len();
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) } else { 1 };
    let gid = |i: usize| -> Option<usize> {
        if grouped {
            let g = group[i];
            if g >= 1 && (g as usize) <= ng {
                Some(g as usize - 1)
            } else {
                None
            }
        } else {
            Some(0)
        }
    };
    if n_bins == 0 || k == 0 {
        return Vec::new();
    }
    let win = bucket_windows(x, &gid, ng, lo_in, hi_in, n_bins, group_windows);
    let nb = n_bins as i64;
    let mut out: Vec<usize> = Vec::with_capacity((2 + 2 * k) * n_bins.min(n) + 16);
    let perm = group_x_order(x, &gid, ng, &mut out);
    let mut st = vec![ExtState::new(k); ng];
    let mut visit = |i: usize, out: &mut Vec<usize>| {
        let g = match gid(i) {
            Some(g) => g,
            None => return,
        };
        let xi = x[i];
        if !xi.is_finite() {
            out.push(i);
            return;
        }
        let v = |s: usize| vals[s][i];
        if (0..k).any(|s| v(s).is_nan()) {
            st[g].add_na(i, nb, out);
            return;
        }
        let b = bucket_in(win[g], xi, nb);
        st[g].add(i, b, &v, nb, out);
    };
    match perm {
        None => {
            for i in 0..n {
                visit(i, &mut out);
            }
        }
        Some(p) => {
            for &i in p.iter() {
                visit(i as usize, &mut out);
            }
        }
    }
    for s in st.iter_mut() {
        s.flush(nb, &mut out);
        s.flush_na(&mut out);
    }
    out.sort_unstable();
    out.dedup();
    out
}

/// @noRd
#[extendr]
fn extrema_grouped_raw(
    x: &[f64],
    v1: &[f64],
    v2: &[f64],
    group: &[i32],
    n_groups: i32,
    lo: f64,
    hi: f64,
    n_bins: i32,
    group_windows: &[f64],
) -> Robj {
    if v1.len() != x.len() || (!v2.is_empty() && v2.len() != x.len()) {
        throw_r_error("v1 (and v2 unless empty) must have the length of x");
    }
    if !group.is_empty() && group.len() != x.len() {
        throw_r_error("group must be empty or the same length as x");
    }
    if !group_windows.is_empty() && group_windows.len() != 2 * (n_groups.max(1) as usize) {
        throw_r_error("group_windows must be empty or have length 2 * n_groups");
    }
    if x.len() >= u32::MAX as usize {
        throw_r_error("too many rows");
    }
    if n_bins < 1 {
        throw_r_error("n_bins must be >= 1");
    }
    let vals: Vec<&[f64]> = if v2.is_empty() {
        vec![v1]
    } else {
        vec![v1, v2]
    };
    let idx = extrema_grouped_core(
        x,
        &vals,
        group,
        n_groups.max(1) as usize,
        lo,
        hi,
        n_bins as usize,
        group_windows,
    );
    let v: Vec<i32> = idx.into_iter().map(|i| (i + 1) as i32).collect();
    v.into_robj()
}

/// Stacked-area reduction (geom_area with position_stack). Rows belong to a
/// panel (1..=n_panels) and a stack group (1..=n_sgroups, in ggplot2's
/// group order). Panels are reduced on their own:
/// * a panel with one stack group: as extrema_grouped_core with k = 1, but
///   two rows with the same x are an error (stacking would add them);
/// * a panel with several groups: every group must have the same x values,
///   each once, all y finite and either all y >= 0 or all y < 0. Then the
///   boundaries between the stacked bands are the running sums of y from
///   the bottom group: position_stack() puts the last group at the bottom,
///   or the first with reverse = TRUE. Per x bucket the kernel keeps the
///   first and last x position and the positions holding the minimum and
///   maximum of every running sum, and returns the rows of every group at
///   the kept positions.
///
/// Ok: sorted unique 0-based rows. Err: 1 = repeated x in a group, 2 = the
/// groups of a panel do not share their x values, 3 = non-finite x or y in a
/// panel with several groups, 4 = y of both signs in such a panel.
pub fn stack_extrema_core(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    n_panels: usize,
    sgroup: &[i32],
    n_sgroups: usize,
    lo_in: f64,
    hi_in: f64,
    n_bins: usize,
    panel_windows: &[f64],
    reverse: bool,
) -> std::result::Result<Vec<usize>, i32> {
    let n = x.len();
    let np = n_panels.max(1);
    let ns = n_sgroups.max(1);
    let pid = |i: usize| -> Option<usize> {
        if panel.is_empty() {
            return Some(0);
        }
        let p = panel[i];
        if p >= 1 && (p as usize) <= np {
            Some(p as usize - 1)
        } else {
            None
        }
    };
    let sid = |i: usize| -> usize {
        if sgroup.is_empty() {
            return 0;
        }
        let g = sgroup[i];
        if g >= 1 && (g as usize) <= ns {
            g as usize - 1
        } else {
            0
        }
    };
    if n_bins == 0 {
        return Ok(Vec::new());
    }
    let win = bucket_windows(x, &pid, np, lo_in, hi_in, n_bins, panel_windows);
    let nb = n_bins as i64;
    // groups present per panel
    let mut present = vec![vec![false; ns]; np];
    for i in 0..n {
        if let Some(p) = pid(i) {
            present[p][sid(i)] = true;
        }
    }
    let n_present: Vec<usize> = present
        .iter()
        .map(|v| v.iter().filter(|&&b| b).count())
        .collect();
    let mut out: Vec<usize> = Vec::new();
    // rows sorted by (panel, sgroup, x, row); non-finite x pass through in
    // single-group panels and are an error otherwise
    let mut perm: Vec<u32> = Vec::with_capacity(n);
    for (i, xi) in x.iter().enumerate() {
        let p = match pid(i) {
            Some(p) => p,
            None => continue,
        };
        if xi.is_finite() {
            perm.push(i as u32);
        } else if n_present[p] > 1 {
            return Err(3);
        } else {
            out.push(i);
        }
    }
    let key = |i: usize| (pid(i), sid(i));
    let sorted = perm.windows(2).all(|w| {
        let (a, b) = (w[0] as usize, w[1] as usize);
        key(a)
            .cmp(&key(b))
            .then(x[a].partial_cmp(&x[b]).unwrap())
            .is_le()
    });
    if !sorted {
        with_pool(|| {
            perm.par_sort_unstable_by(|&a, &b| {
                let (a, b) = (a as usize, b as usize);
                key(a)
                    .cmp(&key(b))
                    .then(x[a].partial_cmp(&x[b]).unwrap())
                    .then(a.cmp(&b))
            })
        });
    }
    // runs of one (panel, sgroup)
    let mut start = 0usize;
    let mut runs: Vec<(usize, usize, usize, usize)> = Vec::new(); // panel, sgroup, from, to
    while start < perm.len() {
        let k0 = key(perm[start] as usize);
        let mut end = start + 1;
        while end < perm.len() && key(perm[end] as usize) == k0 {
            end += 1;
        }
        runs.push((k0.0.unwrap(), k0.1, start, end));
        start = end;
    }
    let mut r = 0usize;
    while r < runs.len() {
        let p = runs[r].0;
        let mut r_end = r + 1;
        while r_end < runs.len() && runs[r_end].0 == p {
            r_end += 1;
        }
        let groups = &runs[r..r_end];
        for &(_, _, a, b) in groups {
            for j in a + 1..b {
                if x[perm[j] as usize] == x[perm[j - 1] as usize] {
                    return Err(1);
                }
            }
        }
        if groups.len() == 1 {
            let (_, _, a, b) = groups[0];
            let mut st = ExtState::new(1);
            for &iu in &perm[a..b] {
                let i = iu as usize;
                let yi = y[i];
                if yi.is_nan() {
                    st.add_na(i, nb, &mut out);
                } else {
                    let bk = bucket_in(win[p], x[i], nb);
                    st.add(i, bk, &|_| yi, nb, &mut out);
                }
            }
            st.flush(nb, &mut out);
            st.flush_na(&mut out);
        } else {
            let m = groups[0].3 - groups[0].2;
            let a0 = groups[0].2;
            for &(_, _, a, b) in groups {
                if b - a != m {
                    return Err(2);
                }
                for j in 0..m {
                    if x[perm[a + j] as usize] != x[perm[a0 + j] as usize] {
                        return Err(2);
                    }
                }
            }
            let (mut any_neg, mut any_nonneg) = (false, false);
            for &(_, _, a, b) in groups {
                for &iu in &perm[a..b] {
                    let yi = y[iu as usize];
                    if !yi.is_finite() {
                        return Err(3);
                    }
                    if yi < 0.0 {
                        any_neg = true;
                    } else {
                        any_nonneg = true;
                    }
                }
            }
            if any_neg && any_nonneg {
                return Err(4);
            }
            let sg = groups.len();
            // band boundaries per position: running sums from the bottom
            // group (the last group, or the first with reverse = TRUE)
            let mut cur = vec![0.0f64; sg];
            let mut st = ExtState::new(sg);
            let mut keep_pos: Vec<usize> = Vec::new();
            for j in 0..m {
                let mut acc = 0.0;
                for (g, c) in cur.iter_mut().enumerate() {
                    let gg = if reverse { g } else { sg - 1 - g };
                    acc += y[perm[groups[gg].2 + j] as usize];
                    *c = acc;
                }
                let b = bucket_in(win[p], x[perm[a0 + j] as usize], nb);
                // positions stand in for rows here
                st.add(j, b, &|s| cur[s], nb, &mut keep_pos);
            }
            st.flush(nb, &mut keep_pos);
            keep_pos.sort_unstable();
            keep_pos.dedup();
            for &(_, _, a, _) in groups {
                for &j in &keep_pos {
                    out.push(perm[a + j] as usize);
                }
            }
        }
        r = r_end;
    }
    out.sort_unstable();
    out.dedup();
    Ok(out)
}

/// @noRd
#[extendr]
fn stack_extrema_raw(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    n_panels: i32,
    sgroup: &[i32],
    n_sgroups: i32,
    lo: f64,
    hi: f64,
    n_bins: i32,
    panel_windows: &[f64],
    reverse: bool,
) -> Robj {
    if x.len() != y.len()
        || (!panel.is_empty() && panel.len() != x.len())
        || (!sgroup.is_empty() && sgroup.len() != x.len())
    {
        throw_r_error("length mismatch");
    }
    if !panel_windows.is_empty() && panel_windows.len() != 2 * (n_panels.max(1) as usize) {
        throw_r_error("panel_windows must be empty or have length 2 * n_panels");
    }
    if x.len() >= u32::MAX as usize {
        throw_r_error("too many rows");
    }
    if n_bins < 1 {
        throw_r_error("n_bins must be >= 1");
    }
    match stack_extrema_core(
        x,
        y,
        panel,
        n_panels.max(1) as usize,
        sgroup,
        n_sgroups.max(1) as usize,
        lo,
        hi,
        n_bins as usize,
        panel_windows,
        reverse,
    ) {
        Ok(idx) => {
            let v: Vec<i32> = idx.into_iter().map(|i| (i + 1) as i32).collect();
            list!(idx = v, status = 0i32).into_robj()
        }
        Err(code) => list!(idx = (), status = code).into_robj(),
    }
}

/// Path reduction with a box around the last kept row (radial distance
/// simplification, Chebyshev distance). Group g's window is
/// windows[4g..4g+4] = (xlo, xhi, ylo, yhi); a unit is 1 / nx of the x
/// window and 1 / ny of the y window. Rows are visited in data order within
/// each group. The first row of a stretch is kept; each later row is
/// dropped while it is within 1 unit of the last kept row in both
/// directions, and kept (becoming the new reference) as soon as it is not.
/// The last row before a break or the end of the group is always kept.
/// Every dropped row lies within 1 unit of a kept row on both sides of the
/// reduced segment, so the reduced path is within sqrt(2) units of the full
/// path and vice versa.
/// A row with NaN / NA x or y joins an NA run (first and last row kept; the
/// path breaks there as in ggplot2). A row with an infinite coordinate is
/// kept and ends the stretch.
/// Returns sorted unique 0-based row indices.
pub fn path_reduce_core(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: usize,
    windows: &[f64],
    nx: usize,
    ny: usize,
) -> Vec<usize> {
    let n = x.len();
    let grouped = !group.is_empty();
    let ng = if grouped { n_groups.max(1) } else { 1 };
    // per group (xlo, x units per data unit, ylo, y units per data unit)
    let sc: Vec<(f64, f64, f64, f64)> = (0..ng)
        .map(|g| {
            let w = &windows[4 * g..4 * g + 4];
            let fx = if w[1] > w[0] {
                nx as f64 / (w[1] - w[0])
            } else {
                0.0
            };
            let fy = if w[3] > w[2] {
                ny as f64 / (w[3] - w[2])
            } else {
                0.0
            };
            (w[0], fx, w[2], fy)
        })
        .collect();
    // per group: reference (kept) point in units, last row seen in the
    // stretch (NONE = no stretch), NA run first / last
    let mut anchor = vec![(0.0f64, 0.0f64); ng];
    let mut last = vec![NONE; ng];
    let mut na = vec![(NONE, NONE); ng];
    let mut out: Vec<usize> = Vec::with_capacity(1024);
    for i in 0..n {
        let g = if grouped {
            let g = group[i];
            if g < 1 || g as usize > ng {
                continue;
            }
            g as usize - 1
        } else {
            0
        };
        let (xi, yi) = (x[i], y[i]);
        if xi.is_nan() || yi.is_nan() {
            if last[g] != NONE {
                out.push(last[g]);
                last[g] = NONE;
            }
            if na[g].0 == NONE {
                na[g].0 = i;
            }
            na[g].1 = i;
            continue;
        }
        if na[g].0 != NONE {
            out.push(na[g].0);
            out.push(na[g].1);
            na[g] = (NONE, NONE);
        }
        if !(xi.is_finite() && yi.is_finite()) {
            if last[g] != NONE {
                out.push(last[g]);
                last[g] = NONE;
            }
            out.push(i);
            continue;
        }
        let (xl, fx, yl, fy) = sc[g];
        let u = ((xi - xl) * fx, (yi - yl) * fy);
        if last[g] == NONE {
            out.push(i);
            anchor[g] = u;
        } else {
            let a = anchor[g];
            if (u.0 - a.0).abs() > 1.0 || (u.1 - a.1).abs() > 1.0 {
                out.push(i);
                anchor[g] = u;
            }
        }
        last[g] = i;
    }
    for g in 0..ng {
        if last[g] != NONE {
            out.push(last[g]);
        }
        if na[g].0 != NONE {
            out.push(na[g].0);
            out.push(na[g].1);
        }
    }
    out.sort_unstable();
    out.dedup();
    out
}

/// @noRd
#[extendr]
fn path_reduce_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    n_groups: i32,
    windows: &[f64],
    nx: i32,
    ny: i32,
) -> Robj {
    if x.len() != y.len() || (!group.is_empty() && group.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    let ng = if group.is_empty() {
        1
    } else {
        n_groups.max(1) as usize
    };
    if windows.len() != 4 * ng {
        throw_r_error("windows must have length 4 * n_groups");
    }
    if nx < 1 || ny < 1 {
        throw_r_error("nx and ny must be >= 1");
    }
    let idx = path_reduce_core(x, y, group, ng, windows, nx as usize, ny as usize);
    let v: Vec<i32> = idx.into_iter().map(|i| (i + 1) as i32).collect();
    v.into_robj()
}

// Path ink (geom_path_fast() raster mode): a path drawn at device
// resolution the way ragg draws a polyline. ragg strokes with AGG 2.4:
// vcgen_stroke / math_stroke turn each polyline into one closed outline
// polygon (caps, joins), and rasterizer_scanline_aa fills it with the
// non-zero rule from exact cell coverage on a 1/256 pixel grid. The code
// below follows those algorithms step by step (same formulas, same integer
// arithmetic, including the clipping to the panel), so the coverage is
// ragg's; only the compositing of overlapping pieces differs (here in
// floating point, ragg in 8 bits per piece).
//
// This part is a port to Rust of code from Anti-Grain Geometry:
//
//   Anti-Grain Geometry - Version 2.4
//   Copyright (C) 2002-2005 Maxim Shemanarev (http://www.antigrain.com)
//
//   Permission to copy, use, modify, sell and distribute this software
//   is granted provided this copyright notice appears in all copies.
//   This software is provided "as is" without express or implied
//   warranty, and with no claim as to its suitability for any purpose.

const INK_SHIFT: i32 = 8;
const INK_SCALE: i32 = 1 << INK_SHIFT;
const INK_MASK: i32 = INK_SCALE - 1;

/// AGG math_stroke settings for one group.
#[derive(Clone, Copy)]
struct Stroker {
    width: f64, // half width
    width_eps: f64,
    line_join: i32, // 0 miter, 1 round, 2 bevel (only round is used)
    cap: i32,       // 0 butt, 1 round, 2 square
    inner_miter_limit: f64,
    approx_scale: f64,
}

#[inline]
fn agg_cross(x1: f64, y1: f64, x2: f64, y2: f64, x: f64, y: f64) -> f64 {
    (x - x2) * (y2 - y1) - (y - y2) * (x2 - x1)
}

#[inline]
fn agg_intersection(
    ax: f64,
    ay: f64,
    bx: f64,
    by: f64,
    cx: f64,
    cy: f64,
    dx: f64,
    dy: f64,
) -> Option<(f64, f64)> {
    let num = (ay - cy) * (dx - cx) - (ax - cx) * (dy - cy);
    let den = (bx - ax) * (dy - cy) - (by - ay) * (dx - cx);
    if den.abs() < 1.0e-30 {
        return None;
    }
    let r = num / den;
    Some((ax + r * (bx - ax), ay + r * (by - ay)))
}

impl Stroker {
    fn arc(
        &self,
        vc: &mut Vec<(f64, f64)>,
        x: f64,
        y: f64,
        dx1: f64,
        dy1: f64,
        dx2: f64,
        dy2: f64,
    ) {
        let a1 = dy1.atan2(dx1);
        let mut a2 = dy2.atan2(dx2);
        let da = (self.width / (self.width + 0.125 / self.approx_scale)).acos() * 2.0;
        vc.push((x + dx1, y + dy1));
        let mut a1 = a1;
        if a1 > a2 {
            a2 += 2.0 * std::f64::consts::PI;
        }
        let n = ((a2 - a1) / da) as i32;
        let da = (a2 - a1) / (n + 1) as f64;
        a1 += da;
        for _ in 0..n {
            vc.push((x + a1.cos() * self.width, y + a1.sin() * self.width));
            a1 += da;
        }
        vc.push((x + dx2, y + dy2));
    }

    fn miter(
        &self,
        vc: &mut Vec<(f64, f64)>,
        v0: (f64, f64),
        v1: (f64, f64),
        v2: (f64, f64),
        dx1: f64,
        dy1: f64,
        dx2: f64,
        dy2: f64,
        mlimit: f64,
    ) {
        // calc_miter() with miter_join_revert
        let lim = self.width * mlimit;
        let mut exceeded = true;
        match agg_intersection(
            v0.0 + dx1,
            v0.1 - dy1,
            v1.0 + dx1,
            v1.1 - dy1,
            v1.0 + dx2,
            v1.1 - dy2,
            v2.0 + dx2,
            v2.1 - dy2,
        ) {
            Some((xi, yi)) => {
                let di = ((xi - v1.0) * (xi - v1.0) + (yi - v1.1) * (yi - v1.1)).sqrt();
                if di <= lim {
                    vc.push((xi, yi));
                    exceeded = false;
                }
            }
            None => {
                let (x2, y2) = (v1.0 + dx1, v1.1 - dy1);
                if (agg_cross(v0.0, v0.1, v1.0, v1.1, x2, y2) < 0.0)
                    == (agg_cross(v1.0, v1.1, v2.0, v2.1, x2, y2) < 0.0)
                {
                    vc.push((v1.0 + dx1, v1.1 - dy1));
                    exceeded = false;
                }
            }
        }
        if exceeded {
            vc.push((v1.0 + dx1, v1.1 - dy1));
            vc.push((v1.0 + dx2, v1.1 - dy2));
        }
    }

    /// math_stroke::calc_join()
    fn join(
        &self,
        vc: &mut Vec<(f64, f64)>,
        v0: (f64, f64),
        v1: (f64, f64),
        v2: (f64, f64),
        len1: f64,
        len2: f64,
    ) {
        let w = self.width;
        let dx1 = w * (v1.1 - v0.1) / len1;
        let dy1 = w * (v1.0 - v0.0) / len1;
        let dx2 = w * (v2.1 - v1.1) / len2;
        let dy2 = w * (v2.0 - v1.0) / len2;
        vc.clear();
        let cp = agg_cross(v0.0, v0.1, v1.0, v1.1, v2.0, v2.1);
        if cp != 0.0 && (cp > 0.0) == (w > 0.0) {
            // inner join, inner_miter
            let mut limit = len1.min(len2) / w;
            if limit < self.inner_miter_limit {
                limit = self.inner_miter_limit;
            }
            self.miter(vc, v0, v1, v2, dx1, dy1, dx2, dy2, limit);
        } else {
            // outer join
            let dx = (dx1 + dx2) / 2.0;
            let dy = (dy1 + dy2) / 2.0;
            let dbevel = (dx * dx + dy * dy).sqrt();
            if (self.line_join == 1 || self.line_join == 2)
                && self.approx_scale * (w - dbevel) < self.width_eps
            {
                match agg_intersection(
                    v0.0 + dx1,
                    v0.1 - dy1,
                    v1.0 + dx1,
                    v1.1 - dy1,
                    v1.0 + dx2,
                    v1.1 - dy2,
                    v2.0 + dx2,
                    v2.1 - dy2,
                ) {
                    Some(p) => vc.push(p),
                    None => vc.push((v1.0 + dx1, v1.1 - dy1)),
                }
                return;
            }
            self.arc(vc, v1.0, v1.1, dx1, -dy1, dx2, -dy2);
        }
    }

    /// math_stroke::calc_cap()
    fn cap(&self, vc: &mut Vec<(f64, f64)>, v0: (f64, f64), v1: (f64, f64), len: f64) {
        vc.clear();
        let w = self.width;
        let dx1 = (v1.1 - v0.1) / len * w;
        let dy1 = (v1.0 - v0.0) / len * w;
        if self.cap != 1 {
            let (mut dx2, mut dy2) = (0.0, 0.0);
            if self.cap == 2 {
                dx2 = dy1;
                dy2 = dx1;
            }
            vc.push((v0.0 - dx1 - dx2, v0.1 + dy1 - dy2));
            vc.push((v0.0 + dx1 - dx2, v0.1 - dy1 - dy2));
        } else {
            let da = (w / (w + 0.125 / self.approx_scale)).acos() * 2.0;
            let n = (std::f64::consts::PI / da) as i32;
            let da = std::f64::consts::PI / (n + 1) as f64;
            vc.push((v0.0 - dx1, v0.1 + dy1));
            let mut a1 = dy1.atan2(-dx1);
            a1 += da;
            for _ in 0..n {
                vc.push((v0.0 + a1.cos() * w, v0.1 + a1.sin() * w));
                a1 += da;
            }
            vc.push((v0.0 + dx1, v0.1 - dy1));
        }
    }

    /// Part k of the outline polygon of the open polyline v (m >= 2
    /// vertices, dist[i] = |v[i] v[i+1]|): 0 = start cap, 1..m-2 = joins
    /// going forward, m-1 = end cap, m..2m-3 = joins going back (as
    /// vcgen_stroke emits them).
    fn part(&self, vc: &mut Vec<(f64, f64)>, v: &[(f64, f64)], dist: &[f64], k: usize) {
        let m = v.len();
        if k == 0 {
            self.cap(vc, v[0], v[1], dist[0]);
        } else if k < m - 1 {
            self.join(vc, v[k - 1], v[k], v[k + 1], dist[k - 1], dist[k]);
        } else if k == m - 1 {
            self.cap(vc, v[m - 1], v[m - 2], dist[m - 2]);
        } else {
            let i = 2 * m - 2 - k; // m -> m-2, 2m-3 -> 1
            self.join(vc, v[i + 1], v[i], v[i - 1], dist[i], dist[i - 1]);
        }
    }
}

#[inline]
fn agg_iround(v: f64) -> i32 {
    (if v < 0.0 { v - 0.5 } else { v + 0.5 }) as i32
}

/// Cell accumulator of rasterizer_cells_aa over a w x h raster (one extra
/// column on the left collects the cover of every cell left of the raster;
/// cells right of, above or below the raster cannot change a raster pixel
/// and are dropped). Atomic, so that parts of one polygon can be added from
/// several threads (integer sums do not depend on the order).
struct InkCells {
    w: i32,
    h: i32,
    cover: Vec<std::sync::atomic::AtomicI32>,
    area: Vec<std::sync::atomic::AtomicI32>,
    lo: Vec<std::sync::atomic::AtomicI32>,
    hi: Vec<std::sync::atomic::AtomicI32>,
}

/// Where CellCursor puts each cell it completes (cover and area of the
/// cell at column x, row y of the raster).
trait CellSink {
    fn add_cell(&self, x: i32, y: i32, cover: i32, area: i32);
}

impl CellSink for InkCells {
    #[inline]
    fn add_cell(&self, x: i32, y: i32, cover: i32, area: i32) {
        if y >= 0 && y < self.h && x < self.w {
            let col = if x < 0 { 0 } else { x + 1 };
            let k = (y * (self.w + 1) + col) as usize;
            self.cover[k].fetch_add(cover, Ordering::Relaxed);
            self.area[k].fetch_add(area, Ordering::Relaxed);
            self.lo[y as usize].fetch_min(col, Ordering::Relaxed);
            self.hi[y as usize].fetch_max(col, Ordering::Relaxed);
        }
    }
}

struct CellCursor<'a, S: CellSink = InkCells> {
    cells: &'a S,
    x: i32,
    y: i32,
    cover: i32,
    area: i32,
}

impl<S: CellSink> CellCursor<'_, S> {
    #[inline]
    fn flush(&mut self) {
        if (self.cover | self.area) != 0 {
            self.cells.add_cell(self.x, self.y, self.cover, self.area);
        }
        self.cover = 0;
        self.area = 0;
    }
    #[inline]
    fn set(&mut self, x: i32, y: i32) {
        if x != self.x || y != self.y {
            self.flush();
            self.x = x;
            self.y = y;
        }
    }

    /// rasterizer_cells_aa::render_hline()
    fn render_hline(&mut self, ey: i32, x1: i32, y1: i32, x2: i32, y2: i32) {
        let mut ex1 = x1 >> INK_SHIFT;
        let ex2 = x2 >> INK_SHIFT;
        let fx1 = x1 & INK_MASK;
        let fx2 = x2 & INK_MASK;
        let mut y1 = y1;
        if y1 == y2 {
            self.set(ex2, ey);
            return;
        }
        if ex1 == ex2 {
            let delta = y2 - y1;
            self.cover += delta;
            self.area += (fx1 + fx2) * delta;
            return;
        }
        let mut p = (INK_SCALE - fx1) * (y2 - y1);
        let mut first = INK_SCALE;
        let mut incr = 1;
        let mut dx = x2 - x1;
        if dx < 0 {
            p = fx1 * (y2 - y1);
            first = 0;
            incr = -1;
            dx = -dx;
        }
        let mut delta = p / dx;
        let mut modv = p % dx;
        if modv < 0 {
            delta -= 1;
            modv += dx;
        }
        self.cover += delta;
        self.area += (fx1 + first) * delta;
        ex1 += incr;
        self.set(ex1, ey);
        y1 += delta;
        if ex1 != ex2 {
            let p = INK_SCALE * (y2 - y1 + delta);
            let mut lift = p / dx;
            let mut rem = p % dx;
            if rem < 0 {
                lift -= 1;
                rem += dx;
            }
            modv -= dx;
            while ex1 != ex2 {
                delta = lift;
                modv += rem;
                if modv >= 0 {
                    modv -= dx;
                    delta += 1;
                }
                self.cover += delta;
                self.area += INK_SCALE * delta;
                y1 += delta;
                ex1 += incr;
                self.set(ex1, ey);
            }
        }
        let delta = y2 - y1;
        self.cover += delta;
        self.area += (fx2 + INK_SCALE - first) * delta;
    }

    /// rasterizer_cells_aa::line()
    fn line(&mut self, x1: i32, y1: i32, x2: i32, y2: i32) {
        const DX_LIMIT: i32 = 16384 << INK_SHIFT;
        let dx = x2 - x1;
        if dx >= DX_LIMIT || dx <= -DX_LIMIT {
            let cx = ((x1 as i64 + x2 as i64) >> 1) as i32;
            let cy = ((y1 as i64 + y2 as i64) >> 1) as i32;
            self.line(x1, y1, cx, cy);
            self.line(cx, cy, x2, y2);
            return;
        }
        let mut dy = y2 - y1;
        let ex1 = x1 >> INK_SHIFT;
        let mut ey1 = y1 >> INK_SHIFT;
        let ey2 = y2 >> INK_SHIFT;
        let fy1 = y1 & INK_MASK;
        let fy2 = y2 & INK_MASK;
        self.set(ex1, ey1);
        if ey1 == ey2 {
            self.render_hline(ey1, x1, fy1, x2, fy2);
            return;
        }
        let mut incr = 1;
        if dx == 0 {
            let ex = x1 >> INK_SHIFT;
            let two_fx = (x1 - (ex << INK_SHIFT)) << 1;
            let mut first = INK_SCALE;
            if dy < 0 {
                first = 0;
                incr = -1;
            }
            let mut delta = first - fy1;
            self.cover += delta;
            self.area += two_fx * delta;
            ey1 += incr;
            self.set(ex, ey1);
            delta = first + first - INK_SCALE;
            let area = two_fx * delta;
            while ey1 != ey2 {
                self.cover = delta;
                self.area = area;
                ey1 += incr;
                self.set(ex, ey1);
            }
            let delta = fy2 - INK_SCALE + first;
            self.cover += delta;
            self.area += two_fx * delta;
            return;
        }
        let mut p = (INK_SCALE - fy1) * dx;
        let mut first = INK_SCALE;
        if dy < 0 {
            p = fy1 * dx;
            first = 0;
            incr = -1;
            dy = -dy;
        }
        let mut delta = p / dy;
        let mut modv = p % dy;
        if modv < 0 {
            delta -= 1;
            modv += dy;
        }
        let mut x_from = x1 + delta;
        self.render_hline(ey1, x1, fy1, x_from, first);
        ey1 += incr;
        self.set(x_from >> INK_SHIFT, ey1);
        if ey1 != ey2 {
            let p = INK_SCALE * dx;
            let mut lift = p / dy;
            let mut rem = p % dy;
            if rem < 0 {
                lift -= 1;
                rem += dy;
            }
            modv -= dy;
            while ey1 != ey2 {
                delta = lift;
                modv += rem;
                if modv >= 0 {
                    modv -= dy;
                    delta += 1;
                }
                let x_to = x_from + delta;
                self.render_hline(ey1, x_from, INK_SCALE - first, x_to, first);
                x_from = x_to;
                ey1 += incr;
                self.set(x_from >> INK_SHIFT, ey1);
            }
        }
        self.render_hline(ey1, x_from, INK_SCALE - first, x2, fy2);
    }
}

impl InkCells {
    fn new(w: usize, h: usize) -> InkCells {
        use std::sync::atomic::AtomicI32;
        let n = (w + 1) * h;
        InkCells {
            w: w as i32,
            h: h as i32,
            cover: (0..n).map(|_| AtomicI32::new(0)).collect(),
            area: (0..n).map(|_| AtomicI32::new(0)).collect(),
            lo: (0..h).map(|_| AtomicI32::new(i32::MAX)).collect(),
            hi: (0..h).map(|_| AtomicI32::new(-1)).collect(),
        }
    }
}

/// Clip box in device subpixels (ras_conv_int::upscale of the panel edges)
/// and the raster origin in subpixels.
#[derive(Clone, Copy)]
struct InkClip {
    x1: i32,
    y1: i32,
    x2: i32,
    y2: i32,
    ox: i32,
    oy: i32,
}

impl InkClip {
    #[inline]
    fn flags(&self, x: i32, y: i32) -> u32 {
        (x > self.x2) as u32
            | (((y > self.y2) as u32) << 1)
            | (((x < self.x1) as u32) << 2)
            | (((y < self.y1) as u32) << 3)
    }
    #[inline]
    fn flags_y(&self, y: i32) -> u32 {
        (((y > self.y2) as u32) << 1) | (((y < self.y1) as u32) << 3)
    }
}

/// ras_conv_int::mul_div()
#[inline]
fn agg_mul_div(a: i32, b: i32, c: i32) -> i32 {
    agg_iround(a as f64 * b as f64 / c as f64)
}

impl<S: CellSink> CellCursor<'_, S> {
    /// rasterizer_sl_clip::line_clip_y(); coordinates in device subpixels.
    fn line_clip_y(&mut self, cb: &InkClip, x1: i32, y1: i32, x2: i32, y2: i32, f1: u32, f2: u32) {
        let (f1, f2) = (f1 & 10, f2 & 10);
        let (ox, oy) = (cb.ox, cb.oy);
        if (f1 | f2) == 0 {
            self.line(x1 - ox, y1 - oy, x2 - ox, y2 - oy);
            return;
        }
        if f1 == f2 {
            return;
        }
        let (mut tx1, mut ty1, mut tx2, mut ty2) = (x1, y1, x2, y2);
        if f1 & 8 != 0 {
            tx1 = x1 + agg_mul_div(cb.y1 - y1, x2 - x1, y2 - y1);
            ty1 = cb.y1;
        }
        if f1 & 2 != 0 {
            tx1 = x1 + agg_mul_div(cb.y2 - y1, x2 - x1, y2 - y1);
            ty1 = cb.y2;
        }
        if f2 & 8 != 0 {
            tx2 = x1 + agg_mul_div(cb.y1 - y1, x2 - x1, y2 - y1);
            ty2 = cb.y1;
        }
        if f2 & 2 != 0 {
            tx2 = x1 + agg_mul_div(cb.y2 - y1, x2 - x1, y2 - y1);
            ty2 = cb.y2;
        }
        self.line(tx1 - ox, ty1 - oy, tx2 - ox, ty2 - oy);
    }

    /// rasterizer_sl_clip::line_to() for the edge (x1, y1) -> (x2, y2).
    fn clip_line(&mut self, cb: &InkClip, x1: i32, y1: i32, x2: i32, y2: i32) {
        let f1 = cb.flags(x1, y1);
        let f2 = cb.flags(x2, y2);
        if (f1 & 10) == (f2 & 10) && (f1 & 10) != 0 {
            return;
        }
        match ((f1 & 5) << 1) | (f2 & 5) {
            0 => self.line_clip_y(cb, x1, y1, x2, y2, f1, f2),
            1 => {
                let y3 = y1 + agg_mul_div(cb.x2 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                self.line_clip_y(cb, x1, y1, cb.x2, y3, f1, f3);
                self.line_clip_y(cb, cb.x2, y3, cb.x2, y2, f3, f2);
            }
            2 => {
                let y3 = y1 + agg_mul_div(cb.x2 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                self.line_clip_y(cb, cb.x2, y1, cb.x2, y3, f1, f3);
                self.line_clip_y(cb, cb.x2, y3, x2, y2, f3, f2);
            }
            3 => self.line_clip_y(cb, cb.x2, y1, cb.x2, y2, f1, f2),
            4 => {
                let y3 = y1 + agg_mul_div(cb.x1 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                self.line_clip_y(cb, x1, y1, cb.x1, y3, f1, f3);
                self.line_clip_y(cb, cb.x1, y3, cb.x1, y2, f3, f2);
            }
            6 => {
                let y3 = y1 + agg_mul_div(cb.x2 - x1, y2 - y1, x2 - x1);
                let y4 = y1 + agg_mul_div(cb.x1 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                let f4 = cb.flags_y(y4);
                self.line_clip_y(cb, cb.x2, y1, cb.x2, y3, f1, f3);
                self.line_clip_y(cb, cb.x2, y3, cb.x1, y4, f3, f4);
                self.line_clip_y(cb, cb.x1, y4, cb.x1, y2, f4, f2);
            }
            8 => {
                let y3 = y1 + agg_mul_div(cb.x1 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                self.line_clip_y(cb, cb.x1, y1, cb.x1, y3, f1, f3);
                self.line_clip_y(cb, cb.x1, y3, x2, y2, f3, f2);
            }
            9 => {
                let y3 = y1 + agg_mul_div(cb.x1 - x1, y2 - y1, x2 - x1);
                let y4 = y1 + agg_mul_div(cb.x2 - x1, y2 - y1, x2 - x1);
                let f3 = cb.flags_y(y3);
                let f4 = cb.flags_y(y4);
                self.line_clip_y(cb, cb.x1, y1, cb.x1, y3, f1, f3);
                self.line_clip_y(cb, cb.x1, y3, cb.x2, y4, f3, f4);
                self.line_clip_y(cb, cb.x2, y4, cb.x2, y2, f4, f2);
            }
            12 => self.line_clip_y(cb, cb.x1, y1, cb.x1, y2, f1, f2),
            _ => {}
        }
    }
}

/// Adds one polygon edge (device pixels) to the cells, clipped to the panel
/// as rasterizer_sl_clip clips it. Geometry more than 2^20 px outside the
/// device is first cut in floating point (a part beyond the left edge kept
/// as a vertical line, which keeps its cover), so that the subpixel
/// integers cannot overflow; AGG would overflow there.
fn ink_edge<S: CellSink>(cur: &mut CellCursor<S>, cb: &InkClip, a: (f64, f64), b: (f64, f64)) {
    const BIG: f64 = 1048576.0;
    let (mut a, mut b) = (a, b);
    if !(a.0.is_finite() && a.1.is_finite() && b.0.is_finite() && b.1.is_finite()) {
        return;
    }
    let up = |p: (f64, f64)| -> (i32, i32) {
        (
            agg_iround(p.0 * INK_SCALE as f64),
            agg_iround(p.1 * INK_SCALE as f64),
        )
    };
    let inside = |p: (f64, f64)| p.0.abs() <= BIG && p.1.abs() <= BIG;
    if !(inside(a) && inside(b)) {
        if (a.1 < -BIG && b.1 < -BIG) || (a.1 > BIG && b.1 > BIG) || (a.0 > BIG && b.0 > BIG) {
            return;
        }
        let at_y = |p: (f64, f64), q: (f64, f64), yy: f64| -> (f64, f64) {
            (p.0 + (q.0 - p.0) * (yy - p.1) / (q.1 - p.1), yy)
        };
        let at_x = |p: (f64, f64), q: (f64, f64), xx: f64| -> (f64, f64) {
            (xx, p.1 + (q.1 - p.1) * (xx - p.0) / (q.0 - p.0))
        };
        if a.1 < -BIG {
            a = at_y(a, b, -BIG);
        } else if a.1 > BIG {
            a = at_y(a, b, BIG);
        }
        if b.1 < -BIG {
            b = at_y(b, a, -BIG);
        } else if b.1 > BIG {
            b = at_y(b, a, BIG);
        }
        if a.0 > BIG {
            a = at_x(a, b, BIG);
        } else if b.0 > BIG {
            b = at_x(b, a, BIG);
        }
        if a.0 < -BIG && b.0 < -BIG {
            let (p, q) = (up((-BIG, a.1)), up((-BIG, b.1)));
            cur.clip_line(cb, p.0, p.1, q.0, q.1);
            return;
        }
        if a.0 < -BIG {
            let s = at_x(a, b, -BIG);
            let (p, q) = (up((-BIG, a.1)), up(s));
            cur.clip_line(cb, p.0, p.1, q.0, q.1);
            a = s;
        } else if b.0 < -BIG {
            let s = at_x(b, a, -BIG);
            let (p, q) = (up(a), up(s));
            cur.clip_line(cb, p.0, p.1, q.0, q.1);
            let (p, q) = (up(s), up((-BIG, b.1)));
            cur.clip_line(cb, p.0, p.1, q.0, q.1);
            return;
        }
    }
    let (p, q) = (up(a), up(b));
    cur.clip_line(cb, p.0, p.1, q.0, q.1);
}

/// Adds the outline polygon of one piece (vcgen_stroke over the polyline v)
/// to the cells: parts kk in [k0, k1) and the edges that leave them.
fn ink_outline(
    cells: &InkCells,
    st: &Stroker,
    v: &[(f64, f64)],
    dist: &[f64],
    k0: usize,
    k1: usize,
    cb: &InkClip,
) {
    let m = v.len();
    let np = 2 * m - 2;
    let mut cur = CellCursor {
        cells,
        x: i32::MIN,
        y: i32::MIN,
        cover: 0,
        area: 0,
    };
    let mut part = Vec::with_capacity(16);
    let mut next = Vec::with_capacity(16);
    st.part(&mut part, v, dist, k0);
    for k in k0..k1 {
        for e in part.windows(2) {
            ink_edge(&mut cur, cb, e[0], e[1]);
        }
        // edge to the first vertex of the next part (the polygon closes
        // back to part 0)
        st.part(&mut next, v, dist, (k + 1) % np);
        if let (Some(&a), Some(&b)) = (part.last(), next.first()) {
            ink_edge(&mut cur, cb, a, b);
        }
        std::mem::swap(&mut part, &mut next);
    }
    cur.flush();
}

/// rasterizer_scanline_aa::calculate_alpha(), non-zero rule, no gamma.
#[inline]
fn agg_alpha(area: i32) -> i32 {
    let mut cover = area >> (INK_SHIFT * 2 + 1 - 8);
    if cover < 0 {
        cover = -cover;
    }
    cover.min(255)
}

/// How path_ink_core() orders and expands the rows of each group.
/// geom_path(): rows in data order, one vertex per row. geom_line(): rows
/// sorted by the run coordinate (x, or y for orientation "y"), stable, NaN
/// last, as GeomLine$setup_data() orders them. geom_step(): rows sorted the
/// same way (as stairstep() sorts them) and expanded into stair vertices on
/// the fly, as stairstep() expands them.
pub struct InkOpts<'a> {
    /// sort each group's rows by the run coordinate
    pub sort: bool,
    /// the run coordinate is y
    pub run_y: bool,
    /// 0 one vertex per row; stair vertices: 1 "hv", 2 "vh", 3 "mid"
    /// (in run / value terms: 1 = value changes after the run step)
    pub step: i32,
    /// 0-based rows left out (rows geom_step() drops as missing first)
    pub skip: &'a [i32],
}

impl InkOpts<'_> {
    pub const PATH: InkOpts<'static> = InkOpts {
        sort: false,
        run_y: false,
        step: 0,
        skip: &[],
    };
}

/// Order of two run values as R's order() puts them: NaN (NA) last.
#[inline]
fn cmp_nan_last(a: f64, b: f64) -> std::cmp::Ordering {
    match (a.is_nan(), b.is_nan()) {
        (false, false) => a.partial_cmp(&b).unwrap_or(std::cmp::Ordering::Equal),
        (true, false) => std::cmp::Ordering::Greater,
        (false, true) => std::cmp::Ordering::Less,
        (true, true) => std::cmp::Ordering::Equal,
    }
}

/// Sorts rows (indices into r) by r, stable, NaN last; leaves sorted input
/// untouched (one pass). Large inputs are sorted as (value, row) pairs in
/// parallel (stable merge sort).
fn sort_rows_nan_last(rows: &mut [u32], r: &[f64]) {
    let sorted = rows
        .windows(2)
        .all(|w| cmp_nan_last(r[w[0] as usize], r[w[1] as usize]) != std::cmp::Ordering::Greater);
    if sorted {
        return;
    }
    let mut kv: Vec<(f64, u32)> = rows.iter().map(|&i| (r[i as usize], i)).collect();
    if kv.len() >= 1 << 16 {
        with_pool(|| kv.par_sort_by(|a, b| cmp_nan_last(a.0, b.0)));
    } else {
        kv.sort_by(|a, b| cmp_nan_last(a.0, b.0));
    }
    for (o, (_, i)) in rows.iter_mut().zip(kv) {
        *o = i;
    }
}

/// Draws paths into a w x h canvas (row-major, top row first) as ragg draws
/// them: the rows of each group in `order` (ids as in `group`, 1-based;
/// empty group = all rows are group 1), in data order, split into pieces at
/// rows whose position is missing (NaN / NA), each piece one stroked
/// polyline (half width hw[k] px, round joins, cap 0 butt / 1 round / 2
/// square), filled with AGG's coverage and composited source-over in the
/// group's colour (rgba per entry of `order`), piece by piece, in floating
/// point. The polygon is clipped to the panel (map's edges) as AGG clips it.
/// origin: device pixel of the raster's top-left corner (whole pixels).
/// Returns premultiplied RGBA floats.
pub fn path_ink_core(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    order: &[i32],
    rgba: &[f64],
    hw: &[f64],
    cap: i32,
    map: &[f64],
    w: usize,
    h: usize,
    origin: (f64, f64),
    parallel: bool,
    opts: &InkOpts,
) -> Vec<f32> {
    let n = x.len();
    let dm = DevMap::from_slice(map);
    let mut canvas = vec![0f32; 4 * w * h];
    if w == 0 || h == 0 || order.is_empty() {
        return canvas;
    }
    // rows of each group, data order (counting sort)
    let ng = if group.is_empty() {
        1
    } else {
        group.iter().copied().max().unwrap_or(0).max(0) as usize
    };
    let mut start = vec![0usize; ng + 2];
    if group.is_empty() {
        start[2] = n;
    } else {
        for &g in group {
            if g >= 1 {
                start[g as usize + 1] += 1;
            }
        }
        for g in 1..=ng + 1 {
            start[g] += start[g - 1];
        }
    }
    let mut rows = vec![0u32; start[ng + 1]];
    if group.is_empty() {
        for (i, r) in rows.iter_mut().enumerate() {
            *r = i as u32;
        }
    } else {
        let mut pos = start.clone();
        for (i, &g) in group.iter().enumerate() {
            if g >= 1 {
                rows[pos[g as usize]] = i as u32;
                pos[g as usize] += 1;
            }
        }
    }
    // panel clip box in device subpixels; the raster origin is whole pixels
    let (ox, oy) = (origin.0.round(), origin.1.round());
    let cb = InkClip {
        x1: agg_iround((dm.el + ox) * INK_SCALE as f64),
        y1: agg_iround((dm.et + oy) * INK_SCALE as f64),
        x2: agg_iround((dm.er + ox) * INK_SCALE as f64),
        y2: agg_iround((dm.eb + oy) * INK_SCALE as f64),
        ox: ox as i32 * INK_SCALE,
        oy: oy as i32 * INK_SCALE,
    };
    let cells = InkCells::new(w, h);
    let nthreads = if parallel {
        with_pool(rayon::current_num_threads).max(1)
    } else {
        1
    };
    let mut skip = Vec::new();
    if !opts.skip.is_empty() {
        skip = vec![false; n];
        for &i in opts.skip {
            if i >= 0 && (i as usize) < n {
                skip[i as usize] = true;
            }
        }
    }
    let mut v: Vec<(f64, f64)> = Vec::new();
    let mut dist: Vec<f64> = Vec::new();
    let draw_piece =
        |v: &[(f64, f64)], dist: &[f64], st: &Stroker, c: &[f32; 4], canvas: &mut [f32]| {
            let m = v.len();
            if m < 2 {
                return;
            }
            let np = 2 * m - 2;
            if nthreads > 1 && np >= (1 << 15) {
                let chunk = np.div_ceil(nthreads * 8).max(1 << 12);
                let starts: Vec<usize> = (0..np).step_by(chunk).collect();
                with_pool(|| {
                    starts.par_iter().for_each(|&s| {
                        ink_outline(&cells, st, v, dist, s, (s + chunk).min(np), &cb)
                    })
                });
            } else {
                ink_outline(&cells, st, v, dist, 0, np, &cb);
            }
            // sweep: per pixel alpha from the cover summed from the left and
            // the cell's own area; clear the cells
            let wp = w + 1;
            let sweep = |j: usize, row: &mut [f32]| {
                let lo = cells.lo[j].swap(i32::MAX, Ordering::Relaxed);
                let hi = cells.hi[j].swap(-1, Ordering::Relaxed);
                if lo > hi {
                    return;
                }
                let base = j * wp;
                let mut cover: i32 = 0;
                let mut col = lo as usize;
                loop {
                    if col >= wp {
                        break;
                    }
                    let k = base + col;
                    let cv = cells.cover[k].swap(0, Ordering::Relaxed);
                    let ar = cells.area[k].swap(0, Ordering::Relaxed);
                    cover = cover.wrapping_add(cv);
                    if col > 0 {
                        let i = col - 1;
                        let a = agg_alpha((cover << (INK_SHIFT + 1)).wrapping_sub(ar));
                        if a > 0 {
                            let o = c[3] * (a as f32 / 255.0);
                            if o > 0.0 {
                                let p = &mut row[4 * i..4 * i + 4];
                                let t = 1.0 - o;
                                p[0] = p[0] * t + c[0] * o;
                                p[1] = p[1] * t + c[1] * o;
                                p[2] = p[2] * t + c[2] * o;
                                p[3] = p[3] * t + o;
                            }
                        }
                    }
                    col += 1;
                    if col as i32 > hi && cover == 0 {
                        break;
                    }
                }
            };
            if nthreads > 1 && np >= (1 << 15) {
                with_pool(|| {
                    canvas
                        .par_chunks_mut(4 * w)
                        .enumerate()
                        .for_each(|(j, row)| sweep(j, row))
                });
            } else {
                for (j, row) in canvas.chunks_mut(4 * w).enumerate() {
                    sweep(j, row);
                }
            }
        };
    for (k, &g) in order.iter().enumerate() {
        if g < 1 || g as usize > ng {
            continue;
        }
        let c = [
            rgba[4 * k] as f32,
            rgba[4 * k + 1] as f32,
            rgba[4 * k + 2] as f32,
            rgba[4 * k + 3] as f32,
        ];
        let half = hw[k];
        // skip transparent or zero-width groups (and NaN)
        if c[3].is_nan() || c[3] <= 0.0 || half.is_nan() || half <= 0.0 {
            continue;
        }
        let st = Stroker {
            width: half,
            width_eps: half / 1024.0,
            line_join: 1,
            cap,
            inner_miter_limit: 1.01,
            approx_scale: 1.0,
        };
        let g = g as usize;
        v.clear();
        dist.clear();
        let flush = |v: &mut Vec<(f64, f64)>, dist: &mut Vec<f64>, canvas: &mut [f32]| {
            draw_piece(v, dist, &st, &c, canvas);
            v.clear();
            dist.clear();
        };
        let mut emit = |px: f64, py: f64, v: &mut Vec<(f64, f64)>, dist: &mut Vec<f64>| {
            match dm.map(px, py) {
                Some((pu, pv)) => {
                    let p = (pu + ox, pv + oy);
                    // vertex_sequence: drop a vertex within 1e-14 of the
                    // previous one
                    if let Some(&q) = v.last() {
                        let d = ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1)).sqrt();
                        if d > 1e-14 {
                            dist.push(d);
                            v.push(p);
                        }
                    } else {
                        v.push(p);
                    }
                }
                None => flush(v, dist, &mut canvas),
            }
        };
        let grows = &rows[start[g]..start[g + 1]];
        if !opts.sort && opts.step == 0 && skip.is_empty() {
            for &r in grows {
                let i = r as usize;
                emit(x[i], y[i], &mut v, &mut dist);
            }
        } else {
            let mut gr: Vec<u32> = if skip.is_empty() {
                grows.to_vec()
            } else {
                grows
                    .iter()
                    .copied()
                    .filter(|&r| !skip[r as usize])
                    .collect()
            };
            let (rv, vv) = if opts.run_y { (y, x) } else { (x, y) };
            if opts.sort {
                sort_rows_nan_last(&mut gr, rv);
            }
            // a vertex given as (run, value)
            let mut emit_rv = |a: f64, b: f64, v: &mut Vec<(f64, f64)>, dist: &mut Vec<f64>| {
                if opts.run_y {
                    emit(b, a, v, dist)
                } else {
                    emit(a, b, v, dist)
                }
            };
            let mut prev: Option<usize> = None;
            for &r in &gr {
                let i = r as usize;
                match (opts.step, prev) {
                    (0, _) | (_, None) => emit_rv(rv[i], vv[i], &mut v, &mut dist),
                    (1, Some(j)) => {
                        emit_rv(rv[i], vv[j], &mut v, &mut dist);
                        emit_rv(rv[i], vv[i], &mut v, &mut dist);
                    }
                    (2, Some(j)) => {
                        emit_rv(rv[j], vv[i], &mut v, &mut dist);
                        emit_rv(rv[i], vv[i], &mut v, &mut dist);
                    }
                    (_, Some(j)) => {
                        // stairstep(): data$x[-n] + gaps / 2
                        let m = rv[j] + (rv[i] - rv[j]) / 2.0;
                        emit_rv(m, vv[j], &mut v, &mut dist);
                        emit_rv(m, vv[i], &mut v, &mut dist);
                    }
                }
                prev = Some(i);
            }
            if let (3, Some(j)) = (opts.step, prev) {
                if gr.len() >= 2 {
                    emit_rv(rv[j], vv[j], &mut v, &mut dist);
                }
            }
        }
        flush(&mut v, &mut dist, &mut canvas);
    }
    canvas
}

/// geom_path_fast() raster mode: path_ink_core() packed as nativeRaster
/// ints (straight RGBA, 0 = transparent).
/// @noRd
#[extendr]
fn path_ink_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    order: &[i32],
    rgba: &[f64],
    hw: &[f64],
    cap: i32,
    map: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    parallel: bool,
) -> Robj {
    let n = x.len();
    if y.len() != n || (!group.is_empty() && group.len() != n) {
        throw_r_error("length mismatch");
    }
    if rgba.len() != 4 * order.len() || hw.len() != order.len() || origin.len() != 2 {
        throw_r_error("rgba must have 4 values and hw one value per group drawn");
    }
    if !(0..=2).contains(&cap) {
        throw_r_error("cap must be 0, 1 or 2");
    }
    let (w, h) = (w.max(0) as usize, h.max(0) as usize);
    let canvas = path_ink_core(
        x,
        y,
        group,
        order,
        rgba,
        hw,
        cap,
        map,
        w,
        h,
        (origin[0], origin[1]),
        parallel,
        &InkOpts::PATH,
    );
    ink_to_native(&canvas)
}

/// geom_line_fast() / geom_step_fast() raster mode: path_ink_raw() with the
/// rows of each group sorted by the run coordinate (y when run_y) and, for
/// step 1 / 2 / 3, expanded into "hv" / "vh" / "mid" stairs (direction as
/// stairstep() sees it, i.e. already swapped for orientation "y"). skip:
/// 1-based rows left out.
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn line_ink_raw(
    x: &[f64],
    y: &[f64],
    group: &[i32],
    order: &[i32],
    rgba: &[f64],
    hw: &[f64],
    cap: i32,
    map: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    parallel: bool,
    run_y: bool,
    step: i32,
    skip: &[i32],
) -> Robj {
    let n = x.len();
    if y.len() != n || (!group.is_empty() && group.len() != n) {
        throw_r_error("length mismatch");
    }
    if rgba.len() != 4 * order.len() || hw.len() != order.len() || origin.len() != 2 {
        throw_r_error("rgba must have 4 values and hw one value per group drawn");
    }
    if !(0..=2).contains(&cap) || !(0..=3).contains(&step) {
        throw_r_error("cap must be 0, 1 or 2 and step 0 to 3");
    }
    let skip0: Vec<i32> = skip.iter().map(|&i| i - 1).collect();
    let (w, h) = (w.max(0) as usize, h.max(0) as usize);
    let canvas = path_ink_core(
        x,
        y,
        group,
        order,
        rgba,
        hw,
        cap,
        map,
        w,
        h,
        (origin[0], origin[1]),
        parallel,
        &InkOpts {
            sort: true,
            run_y,
            step,
            skip: &skip0,
        },
    );
    ink_to_native(&canvas)
}

// ---------------------------------------------------------------------------
// Small marks: geom_segment_fast(), geom_rug_fast(), geom_rect_fast() and
// the layers drawn as rects (geom_tile_fast(), geom_col_fast()). Each mark
// is rasterised as ragg rasterises it (AGG cells for strokes, ragg's
// snapped fill for rects) and composited source-over in data order, in
// floating point, into one image per panel.
// ---------------------------------------------------------------------------

/// npc -> device pixels for the mark kernels (u = x0 + npc * xs, v = y0 +
/// npc * ys, absolute device pixels with v pointing down), the panel's clip
/// box in device subpixels (as ragg's clip_box) and the raster.
struct MarkDev {
    x0: f64,
    xs: f64,
    y0: f64,
    ys: f64,
    cb: InkClip,
    w: usize,
    h: usize,
    px0: i32,
    py0: i32,
}

impl MarkDev {
    fn new(dev: &[f64], w: i32, h: i32, origin: &[f64]) -> MarkDev {
        if dev.len() != 8 || origin.len() != 2 {
            throw_r_error("dev needs 8 values and origin 2");
        }
        let (ox, oy) = (origin[0].round(), origin[1].round());
        MarkDev {
            x0: dev[0],
            xs: dev[1],
            y0: dev[2],
            ys: dev[3],
            cb: InkClip {
                x1: agg_iround(dev[4].min(dev[5]) * INK_SCALE as f64),
                y1: agg_iround(dev[6].min(dev[7]) * INK_SCALE as f64),
                x2: agg_iround(dev[4].max(dev[5]) * INK_SCALE as f64),
                y2: agg_iround(dev[6].max(dev[7]) * INK_SCALE as f64),
                ox: ox as i32 * INK_SCALE,
                oy: oy as i32 * INK_SCALE,
            },
            w: w.max(0) as usize,
            h: h.max(0) as usize,
            px0: ox as i32,
            py0: oy as i32,
        }
    }
    #[inline]
    fn u(&self, x: f64) -> f64 {
        self.x0 + x * self.xs
    }
    #[inline]
    fn v(&self, y: f64) -> f64 {
        self.y0 + y * self.ys
    }
    /// Row bands for parallel drawing: (first row, rows).
    fn bands(&self, parallel: bool) -> usize {
        let nt = if parallel {
            with_pool(rayon::current_num_threads).max(1)
        } else {
            1
        };
        if nt == 1 {
            self.h.max(1)
        } else {
            self.h.div_ceil(nt * 4).max(8)
        }
    }
}

/// Straight RGBA (0..1) of row i: palette entry col[i] (1-based; col of
/// length 1 applies to every row; 0, NA or out of range: not drawn). None
/// when nothing is drawn.
#[inline]
fn mark_rgba(col: &[i32], pal: &[f64], i: usize) -> Option<[f32; 4]> {
    let k = if col.len() == 1 { col[0] } else { col[i] };
    if k < 1 || (k as usize) * 4 > pal.len() {
        return None;
    }
    let b = 4 * (k as usize - 1);
    let c = [
        pal[b] as f32,
        pal[b + 1] as f32,
        pal[b + 2] as f32,
        pal[b + 3] as f32,
    ];
    if c[3].is_nan() || c[3] <= 0.0 {
        return None;
    }
    Some(c)
}

/// Source-over of colour c at AGG coverage a (0..255), `times` times (the
/// same mark drawn that many times; times = 1 is one composite), into the
/// premultiplied pixel p, as path_ink_core() composites.
#[inline]
fn mark_blend(p: &mut [f32], c: &[f32; 4], a: i32, times: u32) {
    let mut o = c[3] * (a as f32 / 255.0);
    if o <= 0.0 {
        return;
    }
    if times > 1 {
        o = 1.0 - (1.0 - o).powi(times as i32);
    }
    let t = 1.0 - o;
    p[0] = p[0] * t + c[0] * o;
    p[1] = p[1] * t + c[1] * o;
    p[2] = p[2] * t + c[2] * o;
    p[3] = p[3] * t + o;
}

/// Rows (of n) touching each band of `band` raster rows (nb bands), each
/// list in data order: (offsets, rows), band k's rows are
/// rows[off[k]..off[k + 1]]. rows_of(i): the raster rows [r0, r1) row i
/// draws into, or None.
fn mark_band_rows<F: Fn(usize) -> Option<(usize, usize)> + Sync>(
    n: usize,
    band: usize,
    nb: usize,
    rows_of: F,
    parallel: bool,
) -> (Vec<usize>, Vec<u32>) {
    let mut span = vec![(u32::MAX, 0u32); n];
    let chunk = 1 << 14;
    let fill = |k: usize, s: &mut [(u32, u32)]| {
        for (j, e) in s.iter_mut().enumerate() {
            if let Some((r0, r1)) = rows_of(k * chunk + j) {
                if r1 > r0 {
                    *e = ((r0 / band) as u32, ((r1 - 1) / band) as u32);
                }
            }
        }
    };
    if parallel && n > chunk {
        with_pool(|| {
            span.par_chunks_mut(chunk)
                .enumerate()
                .for_each(|(k, s)| fill(k, s))
        });
    } else {
        for (k, s) in span.chunks_mut(chunk).enumerate() {
            fill(k, s);
        }
    }
    let mut off = vec![0usize; nb + 1];
    for &(a, b) in &span {
        if a != u32::MAX {
            for k in a..=b {
                off[k as usize + 1] += 1;
            }
        }
    }
    for k in 1..=nb {
        off[k] += off[k - 1];
    }
    let mut pos = off.clone();
    let mut rows = vec![0u32; off[nb]];
    for (i, &(a, b)) in span.iter().enumerate() {
        if a != u32::MAX {
            for k in a..=b {
                rows[pos[k as usize]] = i as u32;
                pos[k as usize] += 1;
            }
        }
    }
    (off, rows)
}

/// Runs draw(band index, first row, band rows) over bands of `band` rows
/// (in parallel when there is more than one band).
fn mark_run_bands<F: Fn(usize, usize, &mut [f32]) + Sync>(
    canvas: &mut [f32],
    w: usize,
    h: usize,
    band: usize,
    draw: &F,
) {
    if band >= h {
        draw(0, 0, canvas);
    } else {
        with_pool(|| {
            canvas
                .par_chunks_mut(4 * w * band)
                .enumerate()
                .for_each(|(k, rows)| draw(k, k * band, rows))
        });
    }
}

/// The box a rect fills as ragg fills it without a border (snap_rect, the
/// default of its devices): corners rounded to whole device pixels, then
/// clipped to the panel's subpixel clip box (beyond it AGG moves the edge
/// onto the box). Subpixels relative to the raster: (xa, xb, ya, yb, up),
/// or None when it covers nothing. up = 1 when grid hands ragg the corners
/// in the order that makes AGG's cell areas negative (xmax > xmin and
/// ymax > ymin, or both reversed): AGG's coverage of a partly covered
/// pixel then rounds up instead of down.
#[inline]
fn mark_rect_box(md: &MarkDev, xmin: f64, xmax: f64, ymin: f64, ymax: f64) -> Option<[i32; 5]> {
    let (a, b) = (md.u(xmin), md.u(xmax));
    let (c, d) = (md.v(ymin), md.v(ymax));
    if !(a.is_finite() && b.is_finite() && c.is_finite() && d.is_finite()) {
        return None;
    }
    let cb = md.cb;
    let sc = INK_SCALE as f64;
    let (cx1, cx2) = (cb.x1 - cb.ox, cb.x2 - cb.ox);
    let (cy1, cy2) = (cb.y1 - cb.oy, cb.y2 - cb.oy);
    let (ox, oy) = (md.px0 as f64, md.py0 as f64);
    let clamp = |v: f64, lo: i32, hi: i32| -> i32 {
        ((v * sc).clamp(lo as f64, hi as f64) as i32).clamp(lo, hi)
    };
    let xa = clamp(a.min(b).round() - ox, cx1, cx2);
    let xb = clamp(a.max(b).round() - ox, cx1, cx2);
    let ya = clamp(c.min(d).round() - oy, cy1, cy2);
    let yb = clamp(c.max(d).round() - oy, cy1, cy2);
    if xa >= xb || ya >= yb {
        None
    } else {
        Some([xa, xb, ya, yb, ((b < a) != (d < c)) as i32])
    }
}

/// Rects filled as ragg fills a rect without a border (mark_rect_box()),
/// rasterised by AGG: for an axis-aligned rect that is full coverage
/// inside and the covered fraction of the pixel where the panel edge cuts
/// it. Rows in data order; rows with a missing corner, no colour or no area
/// draw nothing.
#[allow(clippy::too_many_arguments)]
fn rect_ink_core(
    xmin: &[f64],
    xmax: &[f64],
    ymin: &[f64],
    ymax: &[f64],
    col: &[i32],
    pal: &[f64],
    md: &MarkDev,
    parallel: bool,
) -> Vec<f32> {
    let (w, h) = (md.w, md.h);
    let mut canvas = vec![0f32; 4 * w * h];
    if w == 0 || h == 0 {
        return canvas;
    }
    let n = xmin.len();
    let band = md.bands(parallel);
    let nb = h.div_ceil(band);
    let (off, list) = mark_band_rows(
        n,
        band,
        nb,
        |i| {
            mark_rgba(col, pal, i)?;
            let r = mark_rect_box(md, xmin[i], xmax[i], ymin[i], ymax[i])?;
            let r0 = (r[2] >> INK_SHIFT).max(0) as usize;
            let r1 = (((r[3] - 1) >> INK_SHIFT) + 1).clamp(0, h as i32) as usize;
            Some((r0, r1))
        },
        parallel,
    );
    let draw = |k: usize, r0: usize, rows: &mut [f32]| {
        let r1 = r0 + rows.len() / (4 * w);
        // band rows in subpixels
        let (b0, b1) = ((r0 as i32) << INK_SHIFT, (r1 as i32) << INK_SHIFT);
        for &i in &list[off[k]..off[k + 1]] {
            let i = i as usize;
            let (Some(rgba), Some(r)) = (
                mark_rgba(col, pal, i),
                mark_rect_box(md, xmin[i], xmax[i], ymin[i], ymax[i]),
            ) else {
                continue;
            };
            let [xa, xb, ya, yb, up] = r;
            // coverage of a pixel covered dy x dx subpixels (AGG's
            // calculate_alpha(), rounding by the sign of the area)
            let cov = |dy: i32, dx: i32| -> i32 { (dy * dx + up * INK_MASK) >> INK_SHIFT };
            let (ya, yb) = (ya.max(b0), yb.min(b1));
            if ya >= yb {
                continue;
            }
            let (exl, fxl) = (xa >> INK_SHIFT, xa & INK_MASK);
            let (exr, fxr) = (xb >> INK_SHIFT, xb & INK_MASK);
            for ey in (ya >> INK_SHIFT)..=((yb - 1) >> INK_SHIFT) {
                let dy = yb.min((ey + 1) << INK_SHIFT) - ya.max(ey << INK_SHIFT);
                if dy <= 0 || ey < 0 || ey as usize >= h {
                    continue;
                }
                let rr = ey as usize - r0;
                let row = &mut rows[4 * w * rr..4 * w * (rr + 1)];
                let put = |row: &mut [f32], x: i32, a: i32| {
                    if x >= 0 && (x as usize) < w && a > 0 {
                        let k = 4 * x as usize;
                        mark_blend(&mut row[k..k + 4], &rgba, a.min(255), 1);
                    }
                };
                if exl == exr {
                    put(row, exl, cov(dy, fxr - fxl));
                    continue;
                }
                put(row, exl, cov(dy, INK_SCALE - fxl));
                let full = dy.min(255);
                let (lo, hi) = ((exl + 1).max(0), exr.min(w as i32));
                if lo < hi {
                    let span = &mut row[4 * lo as usize..4 * hi as usize];
                    if full == 255 && rgba[3] >= 1.0 {
                        for p in span.chunks_mut(4) {
                            p.copy_from_slice(&rgba);
                        }
                    } else {
                        for p in span.chunks_mut(4) {
                            mark_blend(p, &rgba, full, 1);
                        }
                    }
                }
                if fxr > 0 {
                    put(row, exr, cov(dy, fxr));
                }
            }
        }
    };
    mark_run_bands(&mut canvas, w, h, band, &draw);
    canvas
}

/// geom_rect_fast() and the rect layers: rect_ink_core() packed as
/// nativeRaster ints. Positions in panel npc; dev: npc -> device map and
/// the panel edges (x0, xs, y0, ys, left, right, top, bottom, device
/// pixels); origin: device pixel of the raster's top-left corner.
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn rect_ink_raw(
    xmin: &[f64],
    xmax: &[f64],
    ymin: &[f64],
    ymax: &[f64],
    col: &[i32],
    pal: &[f64],
    dev: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    parallel: bool,
) -> Robj {
    let n = xmin.len();
    if xmax.len() != n || ymin.len() != n || ymax.len() != n {
        throw_r_error("length mismatch");
    }
    if (col.len() != n && col.len() != 1) || pal.len() % 4 != 0 {
        throw_r_error("col needs one value per row (or one) and pal 4 per colour");
    }
    let md = MarkDev::new(dev, w, h, origin);
    ink_to_native(&rect_ink_core(
        xmin, xmax, ymin, ymax, col, pal, &md, parallel,
    ))
}

/// Cell store for one mark: an InkCells of at least bw x bh, reused.
fn mark_cells(cells: &mut InkCells, bw: usize, bh: usize) {
    let need = (bw + 1) * bh;
    if cells.cover.len() < need || cells.lo.len() < bh {
        *cells = InkCells::new(bw.max(64), bh.max(64));
    }
    cells.w = bw as i32;
    cells.h = bh as i32;
}

/// Sweeps the cells of one mark (bw x bh pixels from raster column bx0,
/// raster row by0) into the canvas rows of a band starting at raster row
/// r0, compositing colour c `times` times as path_ink_core() does; clears
/// the cells.
#[allow(clippy::too_many_arguments)]
fn mark_sweep(
    cells: &InkCells,
    rows: &mut [f32],
    w: usize,
    r0: usize,
    bx0: usize,
    by0: usize,
    c: &[f32; 4],
    times: u32,
) {
    let wp = cells.w as usize + 1;
    for j in 0..cells.h as usize {
        let lo = cells.lo[j].swap(i32::MAX, Ordering::Relaxed);
        let hi = cells.hi[j].swap(-1, Ordering::Relaxed);
        if lo > hi {
            continue;
        }
        let base = j * wp;
        let rr = by0 + j - r0;
        let row = &mut rows[4 * w * rr..4 * w * (rr + 1)];
        let mut cover: i32 = 0;
        let mut col = lo as usize;
        loop {
            if col >= wp {
                break;
            }
            let k = base + col;
            let cv = cells.cover[k].swap(0, Ordering::Relaxed);
            let ar = cells.area[k].swap(0, Ordering::Relaxed);
            cover = cover.wrapping_add(cv);
            if col > 0 {
                let a = agg_alpha((cover << (INK_SHIFT + 1)).wrapping_sub(ar));
                let x = bx0 + col - 1;
                if a > 0 && x < w {
                    mark_blend(&mut row[4 * x..4 * x + 4], c, a, times);
                }
            }
            col += 1;
            if col as i32 > hi && cover == 0 {
                break;
            }
        }
    }
}

/// The segments a stroke kernel draws, in drawing order: given ends (one
/// per row), or a rug's strokes (per side, in GeomRug's order bottom, top,
/// left, right, one per row: from the panel edge to `len` npc inside it).
enum MarkSegs<'a> {
    Ends {
        x0: &'a [f64],
        y0: &'a [f64],
        x1: &'a [f64],
        y1: &'a [f64],
    },
    Rug {
        x: &'a [f64],
        y: &'a [f64],
        sides: Vec<i32>,
        hlen: f64,
        wlen: f64,
        nrow: usize,
    },
}

impl MarkSegs<'_> {
    fn len(&self) -> usize {
        match self {
            MarkSegs::Ends { x0, .. } => x0.len(),
            MarkSegs::Rug { sides, nrow, .. } => sides.len() * nrow,
        }
    }
    /// The data row of stroke i (for per-row colours and widths).
    #[inline]
    fn row(&self, i: usize) -> usize {
        match self {
            MarkSegs::Ends { .. } => i,
            MarkSegs::Rug { nrow, .. } => i % nrow,
        }
    }
    /// Ends of stroke i in npc: (x0, y0, x1, y1).
    #[inline]
    fn ends(&self, i: usize) -> [f64; 4] {
        match self {
            MarkSegs::Ends { x0, y0, x1, y1 } => [x0[i], y0[i], x1[i], y1[i]],
            MarkSegs::Rug {
                x,
                y,
                sides,
                hlen,
                wlen,
                nrow,
            } => {
                let r = i % nrow;
                match sides[i / nrow] {
                    0 => [x[r], 0.0, x[r], *hlen],
                    1 => [x[r], 1.0, x[r], 1.0 - hlen],
                    2 => [0.0, y[r], *wlen, y[r]],
                    _ => [1.0, y[r], 1.0 - wlen, y[r]],
                }
            }
        }
    }
}

/// The outline of one stroked segment: (p0, p1, |p0 p1|) in absolute
/// device pixels, or None when ragg draws nothing (a missing end, or ends
/// closer than vertex_sequence's 1e-14).
#[inline]
fn mark_segment(md: &MarkDev, e: [f64; 4]) -> Option<[(f64, f64); 2]> {
    let [x0, y0, x1, y1] = e;
    let p = (md.u(x0), md.v(y0));
    let q = (md.u(x1), md.v(y1));
    if !(p.0.is_finite() && p.1.is_finite() && q.0.is_finite() && q.1.is_finite()) {
        return None;
    }
    let d = ((p.0 - q.0) * (p.0 - q.0) + (p.1 - q.1) * (p.1 - q.1)).sqrt();
    if d > 1e-14 {
        Some([p, q])
    } else {
        None
    }
}

/// Stroker of one segment (half width hw device pixels, ragg's settings).
#[inline]
fn mark_stroker(hw: f64, cap: i32) -> Stroker {
    Stroker {
        width: hw,
        width_eps: hw / 1024.0,
        line_join: 1,
        cap,
        inner_miter_limit: 1.01,
        approx_scale: 1.0,
    }
}

/// The raster pixel box a stroke around p, q with half width hw can touch
/// (clamped to the raster): (bx0, bx1, by0, by1).
#[inline]
fn mark_pixel_box(md: &MarkDev, p: (f64, f64), q: (f64, f64), hw: f64) -> (i64, i64, i64, i64) {
    let (w, h) = (md.w as f64, md.h as f64);
    let (px0, py0) = (md.px0 as f64, md.py0 as f64);
    let m = hw * 1.5 + 2.0;
    let bx0 = ((p.0.min(q.0) - m).floor() - px0).clamp(0.0, w) as i64;
    let bx1 = ((p.0.max(q.0) + m).ceil() - px0).clamp(0.0, w) as i64;
    let by0 = ((p.1.min(q.1) - m).floor() - py0).clamp(0.0, h) as i64;
    let by1 = ((p.1.max(q.1) + m).ceil() - py0).clamp(0.0, h) as i64;
    (bx0, bx1, by0, by1)
}

/// Cells of one mark in the box (bx0, bx1, by0, by1) cut to the band rows
/// [r0, r1): sizes the store and returns the clip with the box origin, or
/// None when the box misses the band.
#[inline]
fn mark_box_cells(
    md: &MarkDev,
    cells: &mut InkCells,
    bx: (i64, i64, i64, i64),
    r0: usize,
    r1: usize,
) -> Option<(InkClip, usize, usize)> {
    let (bx0, bx1) = (bx.0, bx.1);
    let (by0, by1) = (bx.2.max(r0 as i64), bx.3.min(r1 as i64));
    if bx0 >= bx1 || by0 >= by1 {
        return None;
    }
    mark_cells(cells, (bx1 - bx0) as usize, (by1 - by0) as usize);
    let cb = InkClip {
        ox: md.cb.ox + (bx0 as i32) * INK_SCALE,
        oy: md.cb.oy + (by0 as i32) * INK_SCALE,
        ..md.cb
    };
    Some((cb, bx0 as usize, by0 as usize))
}

/// Hasher for integer polygon keys: one multiply per 8 bytes.
#[derive(Default)]
struct MarkHasher(u64);

impl std::hash::Hasher for MarkHasher {
    fn finish(&self) -> u64 {
        self.0 ^ (self.0 >> 31)
    }
    fn write(&mut self, bytes: &[u8]) {
        for ch in bytes.chunks(8) {
            let mut b = [0u8; 8];
            b[..ch.len()].copy_from_slice(ch);
            self.0 = (self.0.rotate_left(29) ^ u64::from_le_bytes(b))
                .wrapping_mul(0x9E37_79B9_7F4A_7C15);
        }
    }
}

/// The butt or square capped outline of a segment as AGG's integer
/// subpixel polygon (start cap, end cap: 4 vertices), when every vertex is
/// within the range ink_edge() takes without cutting.
fn mark_outline_int(st: &Stroker, v: &[(f64, f64); 2]) -> Option<[i32; 8]> {
    let d = ((v[0].0 - v[1].0).powi(2) + (v[0].1 - v[1].1).powi(2)).sqrt();
    // math_stroke::calc_cap() for butt (cap 0) and square (cap 2) ends
    let w = st.width;
    let cap = |v0: (f64, f64), v1: (f64, f64)| -> [(f64, f64); 2] {
        let dx1 = (v1.1 - v0.1) / d * w;
        let dy1 = (v1.0 - v0.0) / d * w;
        let (dx2, dy2) = if st.cap == 2 { (dy1, dx1) } else { (0.0, 0.0) };
        [
            (v0.0 - dx1 - dx2, v0.1 + dy1 - dy2),
            (v0.0 + dx1 - dx2, v0.1 - dy1 - dy2),
        ]
    };
    let a = cap(v[0], v[1]);
    let b = cap(v[1], v[0]);
    let mut out = [0i32; 8];
    for (k, p) in a.iter().chain(b.iter()).enumerate() {
        if !(p.0.abs() <= 1048576.0 && p.1.abs() <= 1048576.0) {
            return None;
        }
        out[2 * k] = agg_iround(p.0 * INK_SCALE as f64);
        out[2 * k + 1] = agg_iround(p.1 * INK_SCALE as f64);
    }
    Some(out)
}

/// Segments of one colour c and one half width drawn as segment_ink_core()
/// draws them, faster when many share a polygon: rows are grouped by their
/// AGG integer polygon (mark_outline_int()), each distinct polygon is
/// rasterised once, and per pixel the composites of every segment are
/// summed as log transmittance (one colour: alpha = 1 - prod(1 - o_i),
/// whatever the order). Fixed chunks summed in order, so the result does
/// not depend on the thread count.
#[allow(clippy::too_many_arguments)]
fn mark_dedup(
    sg: &MarkSegs,
    c: &[f32; 4],
    half: f64,
    cap: i32,
    md: &MarkDev,
    parallel: bool,
    canvas: &mut [f32],
) {
    let n = sg.len();
    let (w, h) = (md.w, md.h);
    let st = mark_stroker(half, cap);
    type Key = [i32; 8];
    type KeyMap = std::collections::HashMap<Key, u32, std::hash::BuildHasherDefault<MarkHasher>>;
    // one chunk per thread: each chunk's map holds most distinct polygons,
    // so more chunks only add merging
    let nt = if parallel {
        with_pool(rayon::current_num_threads).max(1)
    } else {
        1
    };
    let chunk = n.div_ceil(nt).max(1 << 14);
    let count = |s: usize| -> (KeyMap, Vec<u32>) {
        let mut m = KeyMap::default();
        let mut other = Vec::new();
        for i in s..(s + chunk).min(n) {
            let Some(v) = mark_segment(md, sg.ends(i)) else {
                continue;
            };
            match mark_outline_int(&st, &v) {
                Some(k) => *m.entry(k).or_insert(0) += 1,
                None => other.push(i as u32),
            }
        }
        (m, other)
    };
    let starts: Vec<usize> = (0..n).step_by(chunk).collect();
    let parts: Vec<(KeyMap, Vec<u32>)> = if parallel {
        with_pool(|| starts.par_iter().map(|&s| count(s)).collect())
    } else {
        starts.iter().map(|&s| count(s)).collect()
    };
    let mut all = KeyMap::default();
    let mut other = Vec::new();
    for (m, o) in parts {
        for (k, v) in m {
            *all.entry(k).or_insert(0) += v;
        }
        other.extend(o);
    }
    let mut keys: Vec<(Key, u32)> = all.into_iter().collect();
    keys.sort_unstable();
    // items: distinct polygons, then the segments too far out for keys
    let fx = |v: i32| v as f64 / INK_SCALE as f64;
    let item_box = |k: usize| -> (i64, i64, i64, i64) {
        if k < keys.len() {
            let q = &keys[k].0;
            let xs = [q[0], q[2], q[4], q[6]];
            let ys = [q[1], q[3], q[5], q[7]];
            let a = (fx(*xs.iter().min().unwrap()), fx(*ys.iter().min().unwrap()));
            let b = (fx(*xs.iter().max().unwrap()), fx(*ys.iter().max().unwrap()));
            mark_pixel_box(md, a, b, 0.0)
        } else {
            let i = other[k - keys.len()] as usize;
            match mark_segment(md, sg.ends(i)) {
                Some(v) => mark_pixel_box(md, v[0], v[1], half),
                None => (0, 0, 0, 0),
            }
        }
    };
    let m = keys.len() + other.len();
    // union of the boxes: the accumulation buffers cover it
    let (mut ux0, mut ux1, mut uy0, mut uy1) = (w as i64, 0i64, h as i64, 0i64);
    for k in 0..m {
        let b = item_box(k);
        if b.0 < b.1 && b.2 < b.3 {
            ux0 = ux0.min(b.0);
            ux1 = ux1.max(b.1);
            uy0 = uy0.min(b.2);
            uy1 = uy1.max(b.3);
        }
    }
    if ux0 >= ux1 || uy0 >= uy1 {
        return;
    }
    let (uw, uh) = ((ux1 - ux0) as usize, (uy1 - uy0) as usize);
    const NCHUNK: usize = 8;
    let per = m.div_ceil(NCHUNK).max(1);
    let acc_chunk = |ck: usize| -> Vec<f32> {
        let mut s = vec![0f32; uw * uh];
        let mut cells = InkCells::new(64, 64);
        for k in (ck * per)..((ck + 1) * per).min(m) {
            let bx = item_box(k);
            let Some((cb, bx0, by0)) = mark_box_cells(md, &mut cells, bx, 0, h) else {
                continue;
            };
            let times = if k < keys.len() {
                let q = &keys[k].0;
                let mut cur = CellCursor {
                    cells: &cells,
                    x: i32::MIN,
                    y: i32::MIN,
                    cover: 0,
                    area: 0,
                };
                for e in 0..4 {
                    let f = (e + 1) % 4;
                    cur.clip_line(&cb, q[2 * e], q[2 * e + 1], q[2 * f], q[2 * f + 1]);
                }
                cur.flush();
                keys[k].1
            } else {
                let i = other[k - keys.len()] as usize;
                let Some(v) = mark_segment(md, sg.ends(i)) else {
                    continue;
                };
                let d = [((v[0].0 - v[1].0).powi(2) + (v[0].1 - v[1].1).powi(2)).sqrt()];
                ink_outline(&cells, &st, &v, &d, 0, 2, &cb);
                1
            };
            // sweep: add times * ln(1 - o) per pixel
            let wp = cells.w as usize + 1;
            for j in 0..cells.h as usize {
                let lo = cells.lo[j].swap(i32::MAX, Ordering::Relaxed);
                let hi = cells.hi[j].swap(-1, Ordering::Relaxed);
                if lo > hi {
                    continue;
                }
                let base = j * wp;
                let row = (by0 + j) - uy0 as usize;
                let mut cover: i32 = 0;
                let mut col = lo as usize;
                while col < wp {
                    let q = base + col;
                    cover = cover.wrapping_add(cells.cover[q].swap(0, Ordering::Relaxed));
                    let ar = cells.area[q].swap(0, Ordering::Relaxed);
                    if col > 0 {
                        let a = agg_alpha((cover << (INK_SHIFT + 1)).wrapping_sub(ar));
                        let x = bx0 + col - 1;
                        if a > 0 && x < w {
                            let o = (c[3] * (a as f32 / 255.0)).min(1.0);
                            s[row * uw + x - ux0 as usize] += times as f32 * (1.0 - o).ln();
                        }
                    }
                    col += 1;
                    if col as i32 > hi && cover == 0 {
                        break;
                    }
                }
            }
        }
        s
    };
    let bufs: Vec<Vec<f32>> = if parallel {
        with_pool(|| (0..NCHUNK).into_par_iter().map(acc_chunk).collect())
    } else {
        (0..NCHUNK).map(acc_chunk).collect()
    };
    for j in 0..uh {
        for i in 0..uw {
            let mut t = 0f32;
            for b in &bufs {
                t += b[j * uw + i];
            }
            if t < 0.0 {
                let a = 1.0 - t.exp();
                let p = &mut canvas[4 * ((uy0 as usize + j) * w + ux0 as usize + i)..][..4];
                p[0] = c[0] * a;
                p[1] = c[1] * a;
                p[2] = c[2] * a;
                p[3] = a;
            }
        }
    }
}

/// Segments stroked as ragg strokes a line (drawLine(): a two-vertex path,
/// vcgen_stroke with the line end, AGG cells, clipped to the panel), each
/// composited on its own, in data order. hw: half width in device pixels
/// (one value, or one per row). With `dedup` (one colour and one width for
/// every row, butt or square ends) segments whose AGG polygons are the same
/// integer polygon are drawn once, composited as many times as they occur
/// (with one colour the order of the composites does not matter).
#[allow(clippy::too_many_arguments)]
fn segment_ink_core(
    sg: &MarkSegs,
    col: &[i32],
    pal: &[f64],
    hw: &[f64],
    cap: i32,
    md: &MarkDev,
    parallel: bool,
    dedup: bool,
) -> Vec<f32> {
    let (w, h) = (md.w, md.h);
    let mut canvas = vec![0f32; 4 * w * h];
    if w == 0 || h == 0 {
        return canvas;
    }
    let n = sg.len();
    let band = md.bands(parallel);
    let nb = h.div_ceil(band);
    let half_of = |i: usize| if hw.len() == 1 { hw[0] } else { hw[sg.row(i)] };
    let one_colour = col.len() == 1 || col.iter().all(|&c| c == col[0]);
    if dedup && one_colour && hw.len() == 1 && cap != 1 && n > 0 {
        let Some(c) = mark_rgba(col, pal, 0) else {
            return canvas;
        };
        let half = hw[0];
        if half.is_nan() || half <= 0.0 {
            return canvas;
        }
        mark_dedup(sg, &c, half, cap, md, parallel, &mut canvas);
        return canvas;
    }
    let (off, list) = mark_band_rows(
        n,
        band,
        nb,
        |i| {
            let half = half_of(i);
            if half.is_nan() || half <= 0.0 {
                return None;
            }
            mark_rgba(col, pal, sg.row(i))?;
            let v = mark_segment(md, sg.ends(i))?;
            let (bx0, bx1, by0, by1) = mark_pixel_box(md, v[0], v[1], half);
            if bx0 >= bx1 {
                return None;
            }
            Some((by0 as usize, by1 as usize))
        },
        parallel,
    );
    let draw = |k: usize, r0: usize, rows: &mut [f32]| {
        let r1 = r0 + rows.len() / (4 * w);
        let mut cells = InkCells::new(64, 64);
        for &i in &list[off[k]..off[k + 1]] {
            let i = i as usize;
            let half = half_of(i);
            let (Some(c), Some(v)) = (mark_rgba(col, pal, sg.row(i)), mark_segment(md, sg.ends(i)))
            else {
                continue;
            };
            let bx = mark_pixel_box(md, v[0], v[1], half);
            let Some((cb, bx0, by0)) = mark_box_cells(md, &mut cells, bx, r0, r1) else {
                continue;
            };
            let st = mark_stroker(half, cap);
            let d = [((v[0].0 - v[1].0).powi(2) + (v[0].1 - v[1].1).powi(2)).sqrt()];
            ink_outline(&cells, &st, &v, &d, 0, 2, &cb);
            mark_sweep(&cells, rows, w, r0, bx0, by0, &c, 1);
        }
    };
    mark_run_bands(&mut canvas, w, h, band, &draw);
    canvas
}

/// geom_col_fast()'s stack (stack_bars_fast()): running sums of y (rows
/// already sorted, missing values already 0) within runs starting where
/// brk is TRUE, from 0, added in order as pos_stack()'s cumsum(); with
/// fill, divided by the run's absolute total when it exceeds
/// sqrt(.Machine$double.eps). Returns list(before, after).
/// @noRd
#[extendr]
fn stack_runs_raw(y: &[f64], brk: &[Rbool], fill: bool) -> Robj {
    let n = y.len();
    if brk.len() != n {
        throw_r_error("length mismatch");
    }
    let mut before = vec![0f64; n];
    let mut after = vec![0f64; n];
    let mut s = 0usize;
    while s < n {
        let mut e = s + 1;
        while e < n && !brk[e].is_true() {
            e += 1;
        }
        let mut acc = 0f64;
        for i in s..e {
            before[i] = acc;
            acc += y[i];
            after[i] = acc;
        }
        if fill {
            let total = acc.abs();
            if total > f64::EPSILON.sqrt() {
                for i in s..e {
                    before[i] /= total;
                    after[i] /= total;
                }
            }
        }
        s = e;
    }
    list!(before = before, after = after).into_robj()
}

/// geom_segment_fast() and geom_rug_fast(): segment_ink_core() packed as
/// nativeRaster ints. Ends in panel npc; hw: half width in device pixels
/// (one, or one per row); cap 0 butt / 1 round / 2 square; dev and origin
/// as for rect_ink_raw().
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn segment_ink_raw(
    x0: &[f64],
    y0: &[f64],
    x1: &[f64],
    y1: &[f64],
    col: &[i32],
    pal: &[f64],
    hw: &[f64],
    cap: i32,
    dev: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    parallel: bool,
    dedup: bool,
) -> Robj {
    let n = x0.len();
    if y0.len() != n || x1.len() != n || y1.len() != n {
        throw_r_error("length mismatch");
    }
    if (col.len() != n && col.len() != 1) || pal.len() % 4 != 0 {
        throw_r_error("col needs one value per row (or one) and pal 4 per colour");
    }
    if hw.len() != n && hw.len() != 1 {
        throw_r_error("hw needs one value per row (or one)");
    }
    if !(0..=2).contains(&cap) {
        throw_r_error("cap must be 0, 1 or 2");
    }
    let md = MarkDev::new(dev, w, h, origin);
    let sg = MarkSegs::Ends { x0, y0, x1, y1 };
    ink_to_native(&segment_ink_core(
        &sg, col, pal, hw, cap, &md, parallel, dedup,
    ))
}

/// geom_rug_fast(): the strokes of a rug (MarkSegs::Rug; x, y in npc, empty
/// when not mapped; sides 0 bottom, 1 top, 2 left, 3 right; hlen / wlen:
/// the length in npc of the panel's height / width) drawn as
/// segment_ink_raw() draws segments.
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn rug_ink_raw(
    x: &[f64],
    y: &[f64],
    sides: &[i32],
    hlen: f64,
    wlen: f64,
    col: &[i32],
    pal: &[f64],
    hw: &[f64],
    cap: i32,
    dev: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    parallel: bool,
    dedup: bool,
) -> Robj {
    let nrow = x.len().max(y.len());
    let sides: Vec<i32> = sides
        .iter()
        .copied()
        .filter(|&k| {
            (0..=3).contains(&k)
                && if k < 2 {
                    x.len() == nrow
                } else {
                    y.len() == nrow
                }
        })
        .collect();
    if (col.len() != nrow && col.len() != 1) || pal.len() % 4 != 0 {
        throw_r_error("col needs one value per row (or one) and pal 4 per colour");
    }
    if hw.len() != nrow && hw.len() != 1 {
        throw_r_error("hw needs one value per row (or one)");
    }
    if !(0..=2).contains(&cap) {
        throw_r_error("cap must be 0, 1 or 2");
    }
    let md = MarkDev::new(dev, w, h, origin);
    let sg = MarkSegs::Rug {
        x,
        y,
        sides,
        hlen,
        wlen,
        nrow,
    };
    ink_to_native(&segment_ink_core(
        &sg, col, pal, hw, cap, &md, parallel, dedup,
    ))
}

/// Rows of each group (group empty = all rows in group 1; ids outside
/// 1..=ng dropped), each list in data order.
fn rows_by_group(group: &[i32], n: usize, ng: usize) -> Vec<Vec<u32>> {
    let mut out = vec![Vec::new(); ng.max(1)];
    if group.is_empty() {
        out[0] = (0..n as u32).collect();
    } else {
        for (i, &g) in group.iter().enumerate() {
            if g >= 1 && g as usize <= ng {
                out[g as usize - 1].push(i as u32);
            }
        }
    }
    out
}

/// Vertical travel of a line: per group, rows sorted by the run coordinate
/// (stable, NaN last), the sum of |value change| between consecutive rows
/// whose run and value are both finite. Returns c(travel of all rows,
/// travel of the rows in idx (1-based), min and max finite value).
/// geom_line_fast() compares the two travels to tell a noisy line (whose M4
/// rows travel much less) from a smooth one.
/// @noRd
#[extendr]
fn line_travel_raw(run: &[f64], val: &[f64], group: &[i32], n_groups: i32, idx: &[i32]) -> Robj {
    let n = run.len();
    if val.len() != n || (!group.is_empty() && group.len() != n) {
        throw_r_error("length mismatch");
    }
    let ng = n_groups.max(1) as usize;
    // travel over rows in the given order; false if they are not sorted
    let walk = |rows: &mut dyn Iterator<Item = usize>| -> (f64, bool) {
        let mut t = 0.0;
        let mut last: Option<f64> = None;
        let mut prev_run = f64::NEG_INFINITY;
        let mut sorted = true;
        for i in rows {
            let (a, b) = (run[i], val[i]);
            if sorted && cmp_nan_last(prev_run, a) == std::cmp::Ordering::Greater {
                sorted = false;
            }
            prev_run = a;
            if a.is_finite() && b.is_finite() {
                if let Some(q) = last {
                    t += (b - q).abs();
                }
                last = Some(b);
            } else {
                last = None;
            }
        }
        (t, sorted)
    };
    let travel = |rows: &mut Vec<u32>| -> f64 {
        sort_rows_nan_last(rows, run);
        walk(&mut rows.iter().map(|&r| r as usize)).0
    };
    let full = if group.is_empty() {
        match walk(&mut (0..n)) {
            (t, true) => t,
            _ => travel(&mut (0..n as u32).collect()),
        }
    } else {
        let mut all = rows_by_group(group, n, ng);
        with_pool(|| all.par_iter_mut().map(travel).sum())
    };
    let mut kept = vec![Vec::new(); ng];
    for &i in idx {
        if i < 1 || i as usize > n {
            continue;
        }
        let r = (i - 1) as u32;
        let g = if group.is_empty() {
            1
        } else {
            group[r as usize]
        };
        if g >= 1 && g as usize <= ng {
            kept[g as usize - 1].push(r);
        }
    }
    let red: f64 = kept.iter_mut().map(travel).sum();
    let (lo, hi) = val
        .iter()
        .filter(|v| v.is_finite())
        .fold((f64::INFINITY, f64::NEG_INFINITY), |(lo, hi), &v| {
            (lo.min(v), hi.max(v))
        });
    vec![full, red, lo, hi].into_robj()
}

/// Per group (ids 1..=n_groups, empty = one group) the first and last row
/// (1-based, data order; 0 when none) whose x and y are both not NaN, and
/// the rows GeomPath$handle_na() removes in data order: the rows of a group
/// before its first or after its last such row (all rows of a group without
/// one). Returns list(first, last, any = first row of the group whatever
/// its values, removed = count, drop = those rows (1-based) when want_drop,
/// else empty).
/// @noRd
#[extendr]
fn ink_complete_raw(x: &[f64], y: &[f64], group: &[i32], n_groups: i32, want_drop: bool) -> Robj {
    let n = x.len();
    if y.len() != n || (!group.is_empty() && group.len() != n) {
        throw_r_error("length mismatch");
    }
    let ng = n_groups.max(1) as usize;
    let gof = |i: usize| -> Option<usize> {
        if group.is_empty() {
            Some(0)
        } else {
            let g = group[i];
            (g >= 1 && g as usize <= ng).then(|| g as usize - 1)
        }
    };
    let mut first = vec![0i32; ng];
    let mut last = vec![0i32; ng];
    let mut any = vec![0i32; ng];
    for i in 0..n {
        let Some(g) = gof(i) else { continue };
        if any[g] == 0 {
            any[g] = i as i32 + 1;
        }
        if x[i].is_nan() || y[i].is_nan() {
            continue;
        }
        if first[g] == 0 {
            first[g] = i as i32 + 1;
        }
        last[g] = i as i32 + 1;
    }
    let mut removed = 0i32;
    let mut drop: Vec<i32> = Vec::new();
    for i in 0..n {
        let Some(g) = gof(i) else { continue };
        let r = i as i32 + 1;
        if first[g] == 0 || r < first[g] || r > last[g] {
            removed += 1;
            if want_drop {
                drop.push(r);
            }
        }
    }
    list!(
        first = first,
        last = last,
        any = any,
        removed = removed,
        drop = drop
    )
    .into_robj()
}

/// The number of rows GeomPath$handle_na() removes from a line: per group,
/// rows sorted by the run coordinate (stable, NaN last), the rows before
/// the first and after the last row whose run and value are both not NaN.
/// @noRd
#[extendr]
fn line_na_removed_raw(run: &[f64], val: &[f64], group: &[i32], n_groups: i32) -> i32 {
    let n = run.len();
    if val.len() != n || (!group.is_empty() && group.len() != n) {
        throw_r_error("length mismatch");
    }
    let ng = n_groups.max(1) as usize;
    // per group the first and last complete row in sorted order: (run, row)
    // compared lexicographically, as a stable sort orders them
    let mut lo: Vec<Option<(f64, usize)>> = vec![None; ng];
    let mut hi: Vec<Option<(f64, usize)>> = vec![None; ng];
    let gof = |i: usize| -> Option<usize> {
        if group.is_empty() {
            Some(0)
        } else {
            let g = group[i];
            if g >= 1 && g as usize <= ng {
                Some(g as usize - 1)
            } else {
                None
            }
        }
    };
    for i in 0..n {
        let Some(g) = gof(i) else { continue };
        if run[i].is_nan() || val[i].is_nan() {
            continue;
        }
        let k = (run[i], i);
        match lo[g] {
            Some(q) if q.0 <= k.0 => {}
            _ => lo[g] = Some(k),
        }
        match hi[g] {
            Some(q) if q.0 > k.0 => {}
            _ => hi[g] = Some(k),
        }
    }
    let mut removed = 0i32;
    for i in 0..n {
        let Some(g) = gof(i) else { continue };
        if !(run[i].is_nan() || val[i].is_nan()) {
            continue;
        }
        let out = match (lo[g], hi[g]) {
            (Some(a), Some(b)) => {
                let r = run[i];
                r.is_nan() || r < a.0 || (r == a.0 && i < a.1) || r > b.0 || (r == b.0 && i > b.1)
            }
            _ => true,
        };
        if out {
            removed += 1;
        }
    }
    removed
}

/// Premultiplied float canvas to nativeRaster ints (straight RGBA, 0 =
/// transparent).
fn ink_to_native(canvas: &[f32]) -> Robj {
    let to8 = |v: f32| -> u32 { (v * 255.0).round().clamp(0.0, 255.0) as u32 };
    let out: Vec<i32> = canvas
        .chunks(4)
        .map(|p| {
            let a8 = to8(p[3]);
            if a8 == 0 {
                0
            } else {
                let inv = 1.0 / p[3];
                let v = (to8(p[0] * inv)
                    | (to8(p[1] * inv) << 8)
                    | (to8(p[2] * inv) << 16)
                    | (a8 << 24)) as i32;
                // black at alpha 128 packs to INT_MIN, which R reads as NA
                // (drawn transparent): use red 1 instead (under half a
                // level once composited)
                if v == i32::MIN {
                    v | 1
                } else {
                    v
                }
            }
        })
        .collect();
    out.into_robj()
}

// ---------------------------------------------------------------------------
// Binned layers (geom_histogram_fast, geom_bin_2d_fast, geom_hex_fast)
//
// The bins themselves (breaks, hexagon lattice) are computed in R exactly as
// ggplot2 4.0 computes them; these kernels only assign rows to bins and add
// up counts and weights. Rows are visited through "segments": with an empty
// `perm`, each (start, end) pair of `ranges` is a range of row indices; with
// a non-empty `perm`, it is a range of positions in `perm` (0-based rows).
// Rows whose binned values are not finite are skipped (ggplot2 removes them
// before its stat runs).
// ---------------------------------------------------------------------------

/// Row-to-bin assignment shared by the binned-layer kernels: per bin, the
/// number of rows and (if `w` is not empty) the sum of their weights. A NaN
/// weight adds nothing to the sum (the callers decide what that means).
fn accumulate_bins<F>(
    perm: &[i32],
    ranges: &[i32],
    w: &[f64],
    n_out: usize,
    parallel: bool,
    bin_of: F,
) -> (Vec<f64>, Vec<f64>)
where
    F: Fn(usize) -> Option<usize> + Sync,
{
    const CHUNK: usize = 1 << 16;
    let weighted = !w.is_empty();
    // split the segments into pieces of at most CHUNK rows
    let mut segs: Vec<(usize, usize)> = Vec::new();
    for p in ranges.chunks(2) {
        if p.len() < 2 || p[0] < 0 || p[1] <= p[0] {
            continue;
        }
        let (mut s, e) = (p[0] as usize, p[1] as usize);
        while s < e {
            let t = (s + CHUNK).min(e);
            segs.push((s, t));
            s = t;
        }
    }
    let run = |acc: &mut (Vec<u64>, Vec<f64>), seg: &(usize, usize)| {
        for k in seg.0..seg.1 {
            let i = if perm.is_empty() { k } else { perm[k] as usize };
            if let Some(b) = bin_of(i) {
                acc.0[b] += 1;
                if weighted {
                    let wi = w[i];
                    if !wi.is_nan() {
                        acc.1[b] += wi;
                    }
                }
            }
        }
    };
    let ns = if weighted { n_out } else { 0 };
    let total: usize = segs.iter().map(|s| s.1 - s.0).sum();
    let (cnt, sum) = if parallel && total > CHUNK {
        with_pool(|| {
            segs.par_iter()
                .fold(
                    || (vec![0u64; n_out], vec![0f64; ns]),
                    |mut acc, seg| {
                        run(&mut acc, seg);
                        acc
                    },
                )
                .reduce(
                    || (vec![0u64; n_out], vec![0f64; ns]),
                    |mut a, b| {
                        for (ai, bi) in a.0.iter_mut().zip(b.0.iter()) {
                            *ai += *bi;
                        }
                        for (ai, bi) in a.1.iter_mut().zip(b.1.iter()) {
                            *ai += *bi;
                        }
                        a
                    },
                )
        })
    } else {
        let mut acc = (vec![0u64; n_out], vec![0f64; ns]);
        for seg in &segs {
            run(&mut acc, seg);
        }
        acc
    };
    (cnt.into_iter().map(|c| c as f64).collect(), sum)
}

fn check_segments(perm: &[i32], ranges: &[i32], n: usize) {
    if ranges.len() % 2 != 0 {
        throw_r_error("ranges must hold (start, end) pairs");
    }
    let lim = if perm.is_empty() { n } else { perm.len() };
    for p in ranges.chunks(2) {
        if p[0] < 0 || p[1] < p[0] || p[1] as usize > lim {
            throw_r_error("range out of bounds");
        }
    }
    if perm.iter().any(|&i| i < 0 || i as usize >= n) {
        throw_r_error("perm out of bounds");
    }
}

/// R's .bincode(x, breaks, right, include.lowest = TRUE), i.e. the bin
/// cut(x, breaks, right = right, include.lowest = TRUE) puts x in (0-based),
/// or None for NA. Same comparisons as the C code (binary search).
#[inline(always)]
fn bincode(v: f64, b: &[f64], right: bool) -> Option<usize> {
    let nb1 = b.len() - 1;
    let lft = !right;
    if v.is_nan() || v < b[0] || b[nb1] < v {
        return None;
    }
    let (mut lo, mut hi) = (0usize, nb1);
    while hi - lo >= 2 {
        let mid = (hi + lo) / 2;
        if v > b[mid] || (lft && v == b[mid]) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    Some(lo)
}

fn check_breaks(b: &[f64], what: &str) {
    if b.len() < 2 || b.iter().any(|v| v.is_nan()) || b.windows(2).any(|p| p[0] >= p[1]) {
        throw_r_error(format!("{what} must be at least two increasing values"));
    }
}

/// Grouping for the stand-in reduction of the binned layers. Rows are in
/// cells 1..n_cells (`cell` empty: all in cell 1). Returns
/// list(standin, perm, ranges):
/// * standin: sorted 1-based rows that stand in for the data in ggplot2's
///   pipeline: every row whose x (or y, when given) is not finite, and per
///   cell the first row with finite values, the rows with the lowest and
///   highest x and y (first occurrence), and the first row whose weight
///   differs from that first row's (if `w` is given).
/// * perm: the rows with finite values, ordered by cell (stable, 0-based).
/// * ranges: per cell the (start, end) positions of its rows in perm.
/// @noRd
#[extendr]
fn bins_prep_raw(x: &[f64], y: &[f64], w: &[f64], cell: &[i32], n_cells: i32) -> Robj {
    let n = x.len();
    let two_d = !y.is_empty();
    if (two_d && y.len() != n) || (!w.is_empty() && w.len() != n) {
        throw_r_error("length mismatch");
    }
    if !cell.is_empty() && cell.len() != n {
        throw_r_error("cell must have one value per row");
    }
    let nc = if cell.is_empty() {
        1
    } else {
        n_cells.max(1) as usize
    };
    let finite = |i: usize| x[i].is_finite() && (!two_d || y[i].is_finite());
    // per cell: first, xmin, xmax, ymin, ymax, first differing weight
    let mut keep = vec![[NONE; 6]; nc];
    let mut ext = vec![[0f64; 4]; nc];
    let mut count = vec![0usize; nc];
    let mut standin: Vec<usize> = Vec::new();
    for i in 0..n {
        let c = if cell.is_empty() {
            0
        } else {
            let c = cell[i];
            if c < 1 || c as usize > nc {
                throw_r_error("cell id out of range");
            }
            c as usize - 1
        };
        if !finite(i) {
            standin.push(i);
            continue;
        }
        count[c] += 1;
        let k = &mut keep[c];
        let e = &mut ext[c];
        let yi = if two_d { y[i] } else { 0.0 };
        if k[0] == NONE {
            *k = [i, i, i, i, i, NONE];
            *e = [x[i], x[i], yi, yi];
            continue;
        }
        if x[i] < e[0] {
            e[0] = x[i];
            k[1] = i;
        }
        if x[i] > e[1] {
            e[1] = x[i];
            k[2] = i;
        }
        if two_d {
            if yi < e[2] {
                e[2] = yi;
                k[3] = i;
            }
            if yi > e[3] {
                e[3] = yi;
                k[4] = i;
            }
        }
        if !w.is_empty() && k[5] == NONE && w[i] != w[k[0]] {
            k[5] = i;
        }
    }
    for k in &keep {
        standin.extend(k.iter().filter(|&&i| i != NONE));
    }
    standin.sort_unstable();
    standin.dedup();
    // counting sort of the finite rows by cell
    let mut ranges = vec![0i32; 2 * nc];
    let mut pos = vec![0usize; nc];
    let mut acc = 0usize;
    for c in 0..nc {
        pos[c] = acc;
        ranges[2 * c] = acc as i32;
        acc += count[c];
        ranges[2 * c + 1] = acc as i32;
    }
    let mut perm = vec![0i32; acc];
    for i in 0..n {
        if !finite(i) {
            continue;
        }
        let c = if cell.is_empty() {
            0
        } else {
            cell[i] as usize - 1
        };
        perm[pos[c]] = i as i32;
        pos[c] += 1;
    }
    let si: Vec<i32> = standin.into_iter().map(|i| (i + 1) as i32).collect();
    list!(standin = si, perm = perm, ranges = ranges).into_robj()
}

/// FxHash-style hasher for the count keys (std's default SipHash is several
/// times slower and the keys are not attacker-controlled).
#[derive(Default)]
struct CountHasher(u64);

impl std::hash::Hasher for CountHasher {
    #[inline(always)]
    fn finish(&self) -> u64 {
        self.0
    }
    #[inline(always)]
    fn write(&mut self, bytes: &[u8]) {
        for &b in bytes {
            self.write_u64(b as u64);
        }
    }
    #[inline(always)]
    fn write_u32(&mut self, x: u32) {
        self.write_u64(x as u64);
    }
    #[inline(always)]
    fn write_u64(&mut self, x: u64) {
        self.0 = (self.0.rotate_left(5) ^ x).wrapping_mul(0x51_7c_c1_b7_27_22_0a_95);
    }
}

type CountMap =
    std::collections::HashMap<(u32, u64, u64), usize, std::hash::BuildHasherDefault<CountHasher>>;

/// Bits of a finite double as a key: values that compare equal (0 and -0)
/// get the same key, as for R's unique().
#[inline(always)]
fn count_key_bits(v: f64) -> u64 {
    if v == 0.0 {
        0
    } else {
        v.to_bits()
    }
}

/// Per key (cell, a, b) of the rows of one chunk, in order of first
/// appearance: first row, sum of the weights (number of rows when `w` is
/// empty) and first row whose weight differs from the first row's.
type CountAcc = Vec<(usize, f64, usize)>;

fn count_chunk(
    a: &[f64],
    b: &[f64],
    cell: &[i32],
    w: &[f64],
    lo: usize,
    hi: usize,
) -> (CountMap, CountAcc) {
    let mut map = CountMap::default();
    let mut acc: CountAcc = Vec::new();
    for i in lo..hi {
        let bi = if b.is_empty() { 0.0 } else { b[i] };
        if !a[i].is_finite() || !bi.is_finite() {
            continue;
        }
        let c = if cell.is_empty() { 0 } else { cell[i] as u32 };
        let key = (c, count_key_bits(a[i]), count_key_bits(bi));
        let wi = if w.is_empty() { 1.0 } else { w[i] };
        match map.get(&key) {
            Some(&k) => {
                let e = &mut acc[k];
                e.1 += wi;
                if e.2 == NONE && !w.is_empty() && wi != w[e.0] {
                    e.2 = i;
                }
            }
            None => {
                map.insert(key, acc.len());
                acc.push((i, wi, NONE));
            }
        }
    }
    (map, acc)
}

/// Stand-in reduction of the count layers (stat_count(), stat_sum()). Rows
/// are keyed by (cell, a, b): `cell` as for bins_prep_raw(), `a` the
/// counted position (or a code of a discrete one), `b` the second position
/// of stat_sum() (empty for stat_count()). Returns list(standin, sum):
/// * standin: sorted 1-based rows that stand in for the data in ggplot2's
///   pipeline: every row whose a (or b) is not finite, per key the first
///   row and the first row whose weight differs from the first row's (if
///   `w` is given; so the same columns are constant within each group).
/// * sum: per stand-in row the sum of the weights of the rows of its key
///   (the number of rows when `w` is empty) on the key's first row, 0 on
///   every other stand-in row.
///
/// Weights must be finite (the caller checks). Sums are added in row order
/// within chunks of rows and the chunk sums in chunk order.
/// @noRd
#[extendr]
fn count_prep_raw(
    a: &[f64],
    b: &[f64],
    cell: &[i32],
    n_cells: i32,
    w: &[f64],
    parallel: bool,
) -> Robj {
    let n = a.len();
    if (!b.is_empty() && b.len() != n) || (!w.is_empty() && w.len() != n) {
        throw_r_error("length mismatch");
    }
    if !cell.is_empty() && cell.len() != n {
        throw_r_error("cell must have one value per row");
    }
    let nc = if cell.is_empty() {
        1
    } else {
        n_cells.max(1) as usize
    };
    if cell.iter().any(|&c| c < 1 || c as usize > nc) {
        throw_r_error("cell id out of range");
    }
    // rows that are not finite
    let extra: Vec<usize> = (0..n)
        .filter(|&i| !(a[i].is_finite() && (b.is_empty() || b[i].is_finite())))
        .collect();
    // per key: first row, sum and first differing weight, chunk by chunk
    let chunk = 1usize << 20;
    let nchunks = n.div_ceil(chunk).max(1);
    let one = |k: usize| count_chunk(a, b, cell, w, k * chunk, ((k + 1) * chunk).min(n));
    let parts: Vec<(CountMap, CountAcc)> = if parallel && nchunks > 1 {
        with_pool(|| (0..nchunks).into_par_iter().map(one).collect())
    } else {
        (0..nchunks).map(one).collect()
    };
    let mut parts = parts.into_iter();
    let (mut map, mut acc) = parts.next().unwrap_or_default();
    for (m, part) in parts {
        // in order of first appearance within the chunk
        let mut keys: Vec<((u32, u64, u64), usize)> = m.into_iter().collect();
        keys.sort_unstable_by_key(|kv| kv.1);
        for (key, k) in keys {
            let (i, s, d) = part[k];
            match map.get(&key) {
                Some(&j) => {
                    let e = &mut acc[j];
                    e.1 += s;
                    if e.2 == NONE && !w.is_empty() {
                        e.2 = if w[i] != w[e.0] { i } else { d };
                    }
                }
                None => {
                    map.insert(key, acc.len());
                    acc.push((i, s, d));
                }
            }
        }
    }
    // first rows carry the sums; the other stand-in rows add 0
    let mut rows: Vec<(usize, f64)> = Vec::with_capacity(acc.len() + extra.len());
    for &(i, s, d) in &acc {
        rows.push((i, s));
        if d != NONE {
            rows.push((d, 0.0));
        }
    }
    rows.extend(extra.into_iter().map(|i| (i, 0.0)));
    rows.sort_unstable_by_key(|r| r.0);
    let si: Vec<i32> = rows.iter().map(|r| (r.0 + 1) as i32).collect();
    let sums: Vec<f64> = rows.iter().map(|r| r.1).collect();
    list!(standin = si, sum = sums).into_robj()
}

// ---------------------------------------------------------------------------
// Per-group summaries (geom_boxplot_fast, stat_summary_fast)
//
// The stand-in reduction (bins_prep_raw, count_prep_raw) hands ggplot2 a few
// rows per cell; these kernels compute from all rows what the stock stats
// compute per group. A row belongs to slot `cell_slot[cell[i] - 1]` (1-based;
// 0 = none; `cell` empty: every row is in cell 1) and takes part only if its
// value, and its other position when one is given, is finite: ggplot2
// removes the other rows before the stat runs.
// ---------------------------------------------------------------------------

/// The rows of each slot in row order (a stable counting sort): offsets
/// (n_slots + 1) into the returned rows (0-based).
fn slot_rows(
    v: &[f64],
    other: &[f64],
    cell: &[i32],
    cell_slot: &[i32],
    n_slots: usize,
) -> (Vec<usize>, Vec<u32>) {
    let n = v.len();
    if (!other.is_empty() && other.len() != n) || (!cell.is_empty() && cell.len() != n) {
        throw_r_error("length mismatch");
    }
    if n > u32::MAX as usize {
        throw_r_error("too many rows");
    }
    if cell_slot.is_empty() || cell_slot.iter().any(|&s| s < 0 || s as usize > n_slots) {
        throw_r_error("slot id out of range");
    }
    if cell.iter().any(|&c| c < 1 || c as usize > cell_slot.len()) {
        throw_r_error("cell id out of range");
    }
    let slot = |i: usize| -> usize {
        if !v[i].is_finite() || (!other.is_empty() && !other[i].is_finite()) {
            return 0;
        }
        let c = if cell.is_empty() { 1 } else { cell[i] as usize };
        cell_slot[c - 1] as usize
    };
    let mut off = vec![0usize; n_slots + 1];
    for i in 0..n {
        let s = slot(i);
        if s > 0 {
            off[s] += 1;
        }
    }
    for s in 1..=n_slots {
        off[s] += off[s - 1];
    }
    let mut pos = off.clone();
    let mut rows = vec![0u32; off[n_slots]];
    for i in 0..n {
        let s = slot(i);
        if s > 0 {
            rows[pos[s - 1]] = i as u32;
            pos[s - 1] += 1;
        }
    }
    (off, rows)
}

/// Puts the order statistics at the sorted, distinct 0-based positions
/// `pos` in place (as sort(x, partial = pos + 1) does).
fn select_positions(s: &mut [f64], pos: &[usize]) {
    let mut start = 0usize;
    for &k in pos {
        if k < start || k >= s.len() {
            continue;
        }
        s[start..].select_nth_unstable_by(k - start, |a, b| a.total_cmp(b));
        start = k + 1;
    }
}

/// The 0-based order statistics R's quantile(type = 7) reads for `probs`
/// (in [0, 1]) of n > 0 values: floor and ceiling of 1 + (n - 1) p.
fn q7_positions(n: usize, probs: &[f64]) -> Vec<usize> {
    let nm1 = (n - 1) as f64;
    let mut pos = Vec::with_capacity(2 * probs.len());
    for &p in probs {
        let index = 1.0 + nm1 * p;
        pos.push(index.floor() as usize - 1);
        pos.push(index.ceil() as usize - 1);
    }
    pos
}

/// R's quantile(x, probs, type = 7) from values whose order statistics at
/// q7_positions() are in place: the same operations as quantile.default().
fn q7_values(s: &[f64], probs: &[f64]) -> Vec<f64> {
    let nm1 = (s.len() - 1) as f64;
    probs
        .iter()
        .map(|&p| {
            let index = 1.0 + nm1 * p;
            let lo = index.floor();
            let q = s[lo as usize - 1];
            let xh = s[index.ceil() as usize - 1];
            if index > lo && xh != q {
                let h = index - lo;
                (1.0 - h) * q + h * xh
            } else {
                q
            }
        })
        .collect()
}

/// Sum with Neumaier's compensation: within a few units in the last place
/// of the exact sum, whatever the number of terms. Falls back to the plain
/// sum if that overflows.
fn sum_comp<I: Iterator<Item = f64>>(it: I) -> f64 {
    let (mut s, mut c) = (0.0f64, 0.0f64);
    for x in it {
        let t = s + x;
        if s.abs() >= x.abs() {
            c += (s - t) + x;
        } else {
            c += (x - t) + s;
        }
        s = t;
    }
    let r = s + c;
    if r.is_finite() {
        r
    } else {
        s
    }
}

/// Boxplot statistics per slot, as StatBoxplot$compute_group() computes them
/// without weights: quantiles of type 7 at 0, 0.25, 0.5, 0.75 and 1, the
/// outliers (values below lower - coef * iqr or above upper + coef * iqr, in
/// row order) and, if there are any, the whisker ends (range of the lower
/// hinge, median, upper hinge and the other values). Returns list(n, stats,
/// out, out_off): per slot the number of rows, five statistics (ymin, lower,
/// middle, upper, ymax; NaN for an empty slot), the outliers of all slots
/// one after the other, and n_slots + 1 offsets into them.
/// @noRd
#[extendr]
fn boxplot_stats_raw(
    v: &[f64],
    other: &[f64],
    cell: &[i32],
    cell_slot: &[i32],
    n_slots: i32,
    coef: f64,
    parallel: bool,
) -> Robj {
    let ns = n_slots.max(0) as usize;
    let (off, rows) = slot_rows(v, other, cell, cell_slot, ns);
    let one = |g: usize| -> (i32, [f64; 5], Vec<f64>) {
        let r = &rows[off[g]..off[g + 1]];
        if r.is_empty() {
            return (0, [f64::NAN; 5], Vec::new());
        }
        let probs = [0.0, 0.25, 0.5, 0.75, 1.0];
        let mut s: Vec<f64> = r.iter().map(|&i| v[i as usize]).collect();
        let mut pos = q7_positions(s.len(), &probs);
        pos.sort_unstable();
        pos.dedup();
        select_positions(&mut s, &pos);
        let q = q7_values(&s, &probs);
        let iqr = q[3] - q[1];
        let lo_t = q[1] - coef * iqr;
        let hi_t = q[3] + coef * iqr;
        let mut out = Vec::new();
        let (mut mn, mut mx) = (q[1].min(q[2]).min(q[3]), q[1].max(q[2]).max(q[3]));
        for &i in r {
            let y = v[i as usize];
            if y < lo_t || y > hi_t {
                out.push(y);
            } else {
                if y < mn {
                    mn = y;
                }
                if y > mx {
                    mx = y;
                }
            }
        }
        let stats = if out.is_empty() {
            [q[0], q[1], q[2], q[3], q[4]]
        } else {
            [mn, q[1], q[2], q[3], mx]
        };
        (r.len() as i32, stats, out)
    };
    let res: Vec<(i32, [f64; 5], Vec<f64>)> = if parallel && ns > 1 {
        with_pool(|| (0..ns).into_par_iter().map(one).collect())
    } else {
        (0..ns).map(one).collect()
    };
    let mut n = Vec::with_capacity(ns);
    let mut stats = Vec::with_capacity(5 * ns);
    let mut out = Vec::new();
    let mut out_off = vec![0i32];
    for (k, s, o) in res {
        n.push(k);
        stats.extend_from_slice(&s);
        out.extend(o);
        out_off.push(out.len() as i32);
    }
    list!(n = n, stats = stats, out = out, out_off = out_off).into_robj()
}

/// Summaries per slot and, if `key` is given, per distinct key value within
/// the slot (0 and -0 alike), for stat_summary(). Each summary is of the
/// values of its rows in row order. Always: n, sum (compensated), min, max.
/// `flags`: 1 = mean as R's mean() computes it (sum / n, then the mean of
/// the residuals added: both sums compensated); 2 = also the sum of squared
/// deviations from that mean (var() = ss / (n - 1)); 4 = the sum of squared
/// deviations from sum / n (Hmisc's smean.sdl(), smean.cl.normal()); 8 =
/// order statistics: the median's (positions (n + 1) %/% 2 and the next)
/// and quantile(type = 7) at `probs`. Returns list(slot, key, n, sum, min,
/// max, mean, ss, ss_h, med_lo, med_hi, q), one value per summary (q:
/// length(probs) per summary), NaN where not computed.
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn summary_stats_raw(
    v: &[f64],
    key: &[f64],
    cell: &[i32],
    cell_slot: &[i32],
    n_slots: i32,
    probs: &[f64],
    flags: i32,
    parallel: bool,
) -> Robj {
    let ns = n_slots.max(0) as usize;
    if probs.iter().any(|p| !(0.0..=1.0).contains(p)) {
        throw_r_error("probs must be in [0, 1]");
    }
    let (off, rows) = slot_rows(v, key, cell, cell_slot, ns);
    let nq = probs.len();
    // one summary: (slot, key, [n, sum, min, max, mean, ss, ss_h, lo, hi], q)
    type Row = (i32, f64, [f64; 9], Vec<f64>);
    let summarise = |slot: usize, kv: f64, x: &mut Vec<f64>| -> Row {
        let n = x.len();
        let nf = n as f64;
        let sum = sum_comp(x.iter().copied());
        let (mut mn, mut mx) = (f64::INFINITY, f64::NEG_INFINITY);
        for &y in x.iter() {
            if y < mn {
                mn = y;
            }
            if y > mx {
                mx = y;
            }
        }
        let mut mean = f64::NAN;
        let mut ss = f64::NAN;
        let mut ss_h = f64::NAN;
        if flags & 3 != 0 {
            let m0 = sum / nf;
            mean = if m0.is_finite() {
                m0 + sum_comp(x.iter().map(|&y| y - m0)) / nf
            } else {
                m0
            };
            if flags & 2 != 0 {
                ss = sum_comp(x.iter().map(|&y| (y - mean) * (y - mean)));
            }
        }
        if flags & 4 != 0 {
            let xbar = sum / nf;
            ss_h = sum_comp(x.iter().map(|&y| (y - xbar) * (y - xbar)));
        }
        let (mut lo, mut hi) = (f64::NAN, f64::NAN);
        let mut q = vec![f64::NAN; nq];
        if flags & 8 != 0 {
            let half = n.div_ceil(2); // (n + 1) %/% 2, 1-based
            let mut pos = q7_positions(n, probs);
            pos.push(half - 1);
            if half < n {
                pos.push(half);
            }
            pos.sort_unstable();
            pos.dedup();
            select_positions(x, &pos);
            lo = x[half - 1];
            hi = if half < n { x[half] } else { f64::NAN };
            q = q7_values(x, probs);
        }
        (
            (slot + 1) as i32,
            kv,
            [nf, sum, mn, mx, mean, ss, ss_h, lo, hi],
            q,
        )
    };
    let one = |g: usize| -> Vec<Row> {
        let r = &rows[off[g]..off[g + 1]];
        if r.is_empty() {
            return Vec::new();
        }
        if key.is_empty() {
            let mut x: Vec<f64> = r.iter().map(|&i| v[i as usize]).collect();
            return vec![summarise(g, f64::NAN, &mut x)];
        }
        // rows ordered by key bits, then row: runs of equal keys
        let mut kr: Vec<(u64, u32)> = r
            .iter()
            .map(|&i| (count_key_bits(key[i as usize]), i))
            .collect();
        kr.sort_unstable();
        let mut out = Vec::new();
        let mut a = 0usize;
        while a < kr.len() {
            let mut b = a + 1;
            while b < kr.len() && kr[b].0 == kr[a].0 {
                b += 1;
            }
            let first = kr[a].1 as usize;
            let mut x: Vec<f64> = kr[a..b].iter().map(|p| v[p.1 as usize]).collect();
            out.push(summarise(g, key[first], &mut x));
            a = b;
        }
        out
    };
    let parts: Vec<Vec<Row>> = if parallel && ns > 1 {
        with_pool(|| (0..ns).into_par_iter().map(one).collect())
    } else {
        (0..ns).map(one).collect()
    };
    let total: usize = parts.iter().map(|p| p.len()).sum();
    let mut slot = Vec::with_capacity(total);
    let mut kv = Vec::with_capacity(total);
    let mut cols: Vec<Vec<f64>> = (0..9).map(|_| Vec::with_capacity(total)).collect();
    let mut q = Vec::with_capacity(total * nq);
    for (s, k, c, qq) in parts.into_iter().flatten() {
        slot.push(s);
        kv.push(k);
        for (j, col) in cols.iter_mut().enumerate() {
            col.push(c[j]);
        }
        q.extend(qq);
    }
    let n: Vec<i32> = cols[0].iter().map(|&x| x as i32).collect();
    list!(
        slot = slot,
        key = kv,
        n = n,
        sum = cols[1].clone(),
        min = cols[2].clone(),
        max = cols[3].clone(),
        mean = cols[4].clone(),
        ss = cols[5].clone(),
        ss_h = cols[6].clone(),
        med_lo = cols[7].clone(),
        med_hi = cols[8].clone(),
        q = q
    )
    .into_robj()
}

/// The values of each slot in row order (rows as for slot_rows()), for
/// geom_violin_fast(). Returns list(off, vals): the values of slot k (1-based)
/// are vals at positions off(k) + 1 to off(k + 1).
/// @noRd
#[extendr]
fn slot_values_raw(
    v: &[f64],
    other: &[f64],
    cell: &[i32],
    cell_slot: &[i32],
    n_slots: i32,
) -> Robj {
    let (off, rows) = slot_rows(v, other, cell, cell_slot, n_slots.max(0) as usize);
    let vals: Vec<f64> = rows.iter().map(|&i| v[i as usize]).collect();
    let off: Vec<f64> = off.iter().map(|&o| o as f64).collect();
    list!(off = off, vals = vals).into_robj()
}

/// Histogram counts: per bin of `breaks` (ggplot2's fuzzy breaks, closed on
/// the right if `right`), the number of rows (w empty) or the sum of their
/// weights (NaN weights add 0). Returns doubles, one per bin.
/// @noRd
#[extendr]
fn bin1d_raw(
    x: &[f64],
    w: &[f64],
    perm: &[i32],
    ranges: &[i32],
    breaks: &[f64],
    right: bool,
    parallel: bool,
) -> Robj {
    if !w.is_empty() && w.len() != x.len() {
        throw_r_error("length mismatch");
    }
    check_segments(perm, ranges, x.len());
    check_breaks(breaks, "breaks");
    let nb = breaks.len() - 1;
    let (cnt, sum) = accumulate_bins(perm, ranges, w, nb, parallel, |i| {
        let v = x[i];
        if v.is_finite() {
            bincode(v, breaks, right)
        } else {
            None
        }
    });
    if w.is_empty() {
        cnt.into_robj()
    } else {
        sum.into_robj()
    }
}

/// 2D counts on the grid of x and y breaks (as bin1d_raw per axis). Returns
/// list(n, s): per cell (x bin varying fastest) the number of rows and the
/// sum of the weights (s is empty when w is).
/// @noRd
#[extendr]
fn bin2d_cells_raw(
    x: &[f64],
    y: &[f64],
    w: &[f64],
    perm: &[i32],
    ranges: &[i32],
    xbreaks: &[f64],
    xright: bool,
    ybreaks: &[f64],
    yright: bool,
    parallel: bool,
) -> Robj {
    if y.len() != x.len() || (!w.is_empty() && w.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    check_segments(perm, ranges, x.len());
    check_breaks(xbreaks, "xbreaks");
    check_breaks(ybreaks, "ybreaks");
    let nx = xbreaks.len() - 1;
    let ny = ybreaks.len() - 1;
    let (cnt, sum) = accumulate_bins(perm, ranges, w, nx * ny, parallel, |i| {
        let (xi, yi) = (x[i], y[i]);
        if !(xi.is_finite() && yi.is_finite()) {
            return None;
        }
        match (bincode(xi, xbreaks, xright), bincode(yi, ybreaks, yright)) {
            (Some(bx), Some(by)) => Some(bx + by * nx),
            _ => None,
        }
    });
    list!(n = cnt, s = sum).into_robj()
}

/// hexbin's hbin (Fortran, hexbin 1.28): the hexagon cell of each row.
/// `size` is xbins, `rx` / `ry` the x / y bounds, `jmax` / `imax` the
/// lattice dimensions (hexbin's dimen). The Fortran source uses the
/// single-precision constants sqrt(3.) and 1.0/3.0, kept here; gfortran
/// contracts the squared distances into fused multiply-adds on arm64 (as in
/// the hexbin binaries built there), so this does too on aarch64 and not
/// elsewhere.
#[inline(always)]
fn hex_cell(xi: f64, yi: f64, xmin: f64, ymin: f64, c1: f64, c2: f64, iinc: i32, lat: i32) -> i64 {
    const CON1: f64 = 0.25;
    let con2: f64 = (1.0f32 / 3.0f32) as f64;
    let sx = (xi - xmin) * c1;
    let sy = (yi - ymin) * c2;
    let j1 = (sx + 0.5) as i32;
    let i1 = (sy + 0.5) as i32;
    let dist = |dx: f64, dy: f64| -> f64 {
        #[cfg(target_arch = "aarch64")]
        {
            dx.mul_add(dx, dy * dy * 3.0)
        }
        #[cfg(not(target_arch = "aarch64"))]
        {
            dx * dx + dy * dy * 3.0
        }
    };
    let dist1 = dist(sx - j1 as f64, sy - i1 as f64);
    let l1 = i1 as i64 * iinc as i64 + j1 as i64 + 1;
    if dist1 < CON1 {
        return l1;
    }
    let j2 = sx as i32;
    let i2 = sy as i32;
    let l2 = i2 as i64 * iinc as i64 + j2 as i64 + lat as i64;
    if dist1 > con2 {
        return l2;
    }
    let dist2 = dist(sx - j2 as f64 - 0.5, sy - i2 as f64 - 0.5);
    if dist2 >= dist1 {
        l1
    } else {
        l2
    }
}

/// Hexagon counts as hexbin::hexbin(x, y, xbins = size, shape, xbnds = rx,
/// ybnds = ry) computes them. Returns list(n, s): per lattice cell
/// (imax * jmax, hexbin's 1-based cell id - 1) the number of rows and the
/// sum of the weights (s empty when w is).
/// @noRd
#[extendr]
fn hexbin_raw(
    x: &[f64],
    y: &[f64],
    w: &[f64],
    perm: &[i32],
    ranges: &[i32],
    size: f64,
    shape: f64,
    rx: &[f64],
    ry: &[f64],
    imax: i32,
    jmax: i32,
    parallel: bool,
) -> Robj {
    if y.len() != x.len() || (!w.is_empty() && w.len() != x.len()) {
        throw_r_error("length mismatch");
    }
    if rx.len() != 2 || ry.len() != 2 || imax < 1 || jmax < 1 {
        throw_r_error("bad lattice");
    }
    check_segments(perm, ranges, x.len());
    let lmax = imax as i64 * jmax as i64;
    if lmax > (1i64 << 31) {
        throw_r_error("too many hexagons");
    }
    let sqrt3f = 3.0f32.sqrt() as f64;
    let (xmin, ymin) = (rx[0], ry[0]);
    let c1 = size / (rx[1] - xmin);
    let c2 = size * shape / ((ry[1] - ymin) * sqrt3f);
    let iinc = 2 * jmax;
    let lat = jmax + 1;
    let (cnt, sum) = accumulate_bins(perm, ranges, w, lmax as usize, parallel, |i| {
        let (xi, yi) = (x[i], y[i]);
        if !(xi.is_finite() && yi.is_finite()) {
            return None;
        }
        let l = hex_cell(xi, yi, xmin, ymin, c1, c2, iinc, lat);
        if l >= 1 && l <= lmax {
            Some((l - 1) as usize)
        } else {
            None
        }
    });
    list!(n = cnt, s = sum).into_robj()
}

// ---------------------------------------------------------------------------
// Density layers (geom_density_fast, geom_density_2d_fast)
//
// The passes over all rows of stats::density() and MASS::kde2d(): sums and
// order statistics for the bandwidth, R's linear binning (BinDist) and the
// Gaussian product kernel sums on the kde2d grid. Everything else (the FFT
// convolution, interpolation, contours) is done in R by R's own code. Rows
// are visited through segments as in the binned-layer kernels. Work is split
// into fixed chunks whose partial results are combined in chunk order, so
// the results do not depend on the number of threads.
// ---------------------------------------------------------------------------

/// The segments of `ranges` cut into pieces of at most `chunk` positions.
fn density_pieces(ranges: &[i32], chunk: usize) -> Vec<(usize, usize)> {
    let mut out = Vec::new();
    for p in ranges.chunks(2) {
        if p.len() < 2 || p[0] < 0 || p[1] <= p[0] {
            continue;
        }
        let (mut s, e) = (p[0] as usize, p[1] as usize);
        while s < e {
            let t = (s + chunk).min(e);
            out.push((s, t));
            s = t;
        }
    }
    out
}

/// Runs `f` on every piece (in parallel if asked) and returns the results in
/// piece order.
fn density_map<I: Sync, T: Send, F: Fn(&I) -> T + Sync>(
    items: &[I],
    parallel: bool,
    f: F,
) -> Vec<T> {
    if parallel && items.len() > 1 {
        with_pool(|| items.par_iter().map(&f).collect())
    } else {
        items.iter().map(f).collect()
    }
}

const DENSITY_CHUNK: usize = 1 << 16;

#[inline(always)]
fn density_row(perm: &[i32], k: usize) -> usize {
    if perm.is_empty() {
        k
    } else {
        perm[k] as usize
    }
}

/// Over the rows whose x is finite and within lo..hi: list(n, s, min, max,
/// first, wmin, wbad), where s is the sum of (w_i or c) / div, first the x
/// of the first such row in row order, wmin the smallest weight and wbad the
/// number of weights that are not finite.
/// @noRd
#[extendr]
fn density_sums_raw(
    x: &[f64],
    w: &[f64],
    perm: &[i32],
    ranges: &[i32],
    lo: f64,
    hi: f64,
    c: f64,
    div: f64,
    parallel: bool,
) -> Robj {
    if !w.is_empty() && w.len() != x.len() {
        throw_r_error("length mismatch");
    }
    check_segments(perm, ranges, x.len());
    let pieces = density_pieces(ranges, DENSITY_CHUNK);
    // (n, s, min, max, first row, first x, wmin, wbad)
    type Acc = (f64, f64, f64, f64, usize, f64, f64, f64);
    let parts: Vec<Acc> = density_map(&pieces, parallel, |seg| {
        let mut a: Acc = (
            0.0,
            0.0,
            f64::INFINITY,
            f64::NEG_INFINITY,
            usize::MAX,
            f64::NAN,
            f64::INFINITY,
            0.0,
        );
        for k in seg.0..seg.1 {
            let i = density_row(perm, k);
            let v = x[i];
            if !(v.is_finite() && lo <= v && v <= hi) {
                continue;
            }
            a.0 += 1.0;
            let wi = if w.is_empty() { c } else { w[i] };
            a.1 += wi / div;
            if v < a.2 {
                a.2 = v;
            }
            if v > a.3 {
                a.3 = v;
            }
            if i < a.4 {
                a.4 = i;
                a.5 = v;
            }
            if !wi.is_finite() {
                a.7 += 1.0;
            } else if wi < a.6 {
                a.6 = wi;
            }
        }
        a
    });
    let mut t: Acc = (
        0.0,
        0.0,
        f64::INFINITY,
        f64::NEG_INFINITY,
        usize::MAX,
        f64::NAN,
        f64::INFINITY,
        0.0,
    );
    for a in parts {
        t.0 += a.0;
        t.1 += a.1;
        t.2 = t.2.min(a.2);
        t.3 = t.3.max(a.3);
        if a.4 < t.4 {
            t.4 = a.4;
            t.5 = a.5;
        }
        t.6 = t.6.min(a.6);
        t.7 += a.7;
    }
    list!(
        n = t.0,
        s = t.1,
        min = t.2,
        max = t.3,
        first = t.5,
        wmin = t.6,
        wbad = t.7
    )
    .into_robj()
}

/// Over the rows whose x is finite and within lo..hi: list(n, var, ord),
/// var as R's var() computes it (mean refined by a second pass, then the
/// sum of squared deviations over n - 1) and ord the order statistics at
/// the 1-based positions `pos` (the values of sort(x) there).
/// @noRd
#[extendr]
fn density_moments_raw(
    x: &[f64],
    perm: &[i32],
    ranges: &[i32],
    lo: f64,
    hi: f64,
    pos: &[f64],
    parallel: bool,
) -> Robj {
    check_segments(perm, ranges, x.len());
    let pieces = density_pieces(ranges, DENSITY_CHUNK);
    let keep = |v: f64| v.is_finite() && lo <= v && v <= hi;
    let parts: Vec<Vec<f64>> = density_map(&pieces, parallel, |seg| {
        (seg.0..seg.1)
            .map(|k| x[density_row(perm, k)])
            .filter(|&v| keep(v))
            .collect()
    });
    let mut vals: Vec<f64> = Vec::with_capacity(parts.iter().map(|p| p.len()).sum());
    for p in &parts {
        vals.extend_from_slice(p);
    }
    let n = vals.len();
    let var = if n < 2 {
        f64::NAN
    } else {
        let nf = n as f64;
        let sum_by = |f: &(dyn Fn(f64) -> f64 + Sync)| -> f64 {
            let ps: Vec<f64> = density_map(&parts, parallel, |p: &Vec<f64>| {
                p.iter().fold(0.0, |s, &v| s + f(v))
            });
            ps.into_iter().fold(0.0, |s, v| s + v)
        };
        let mut mean = sum_by(&|v| v) / nf;
        if mean.is_finite() {
            let m0 = mean;
            mean = m0 + sum_by(&|v| v - m0) / nf;
        }
        sum_by(&|v| (v - mean) * (v - mean)) / (nf - 1.0)
    };
    let mut ord = Vec::with_capacity(pos.len());
    for &p in pos {
        if !(p >= 1.0 && p <= n as f64) {
            ord.push(f64::NAN);
            continue;
        }
        let k = p as usize - 1;
        let (_, v, _) = vals.select_nth_unstable_by(k, |a, b| a.total_cmp(b));
        ord.push(*v);
    }
    list!(n = n as f64, var = var, ord = ord).into_robj()
}

/// R's BinDist (stats/src/massdist.c): linear binning of the rows whose x is
/// finite and within blo..bhi onto n grid points spanning lo..up, in a
/// vector of 2n (the upper half is zero). A row's weight is c (w empty) or
/// (w_i / div1) / div2, the arithmetic of compute_density().
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn density_bindist_raw(
    x: &[f64],
    w: &[f64],
    perm: &[i32],
    ranges: &[i32],
    blo: f64,
    bhi: f64,
    c: f64,
    div1: f64,
    div2: f64,
    lo: f64,
    up: f64,
    n: i32,
    parallel: bool,
) -> Robj {
    if !w.is_empty() && w.len() != x.len() {
        throw_r_error("length mismatch");
    }
    if n < 2 {
        throw_r_error("n must be at least 2");
    }
    check_segments(perm, ranges, x.len());
    let n = n as usize;
    let ixmax = n as i64 - 2;
    let xdelta = (up - lo) / (n - 1) as f64;
    let pieces = density_pieces(ranges, DENSITY_CHUNK);
    let parts: Vec<Vec<f64>> = density_map(&pieces, parallel, |seg| {
        let mut y = vec![0f64; 2 * n];
        for k in seg.0..seg.1 {
            let i = density_row(perm, k);
            let v = x[i];
            if !(v.is_finite() && blo <= v && v <= bhi) {
                continue;
            }
            let wi = if w.is_empty() {
                c
            } else {
                (w[i] / div1) / div2
            };
            let xpos = (v - lo) / xdelta;
            let fl = xpos.floor();
            // (int) floor(xpos) in C; out-of-range values never index
            if !(fl > -2.0 && fl < (ixmax + 2) as f64) {
                continue;
            }
            let ix = fl as i64;
            let fx = xpos - ix as f64;
            if 0 <= ix && ix <= ixmax {
                y[ix as usize] += wi * (1.0 - fx);
                y[ix as usize + 1] += wi * fx;
            } else if ix == -1 {
                y[0] += wi * fx;
            } else if ix == ixmax + 1 {
                y[ix as usize] += wi * (1.0 - fx);
            }
        }
        y
    });
    let mut y = vec![0f64; 2 * n];
    for p in parts {
        for (a, b) in y.iter_mut().zip(p.iter()) {
            *a += *b;
        }
    }
    y.into_robj()
}

/// R's dnorm(x) (nmath/dnorm.c, mean 0, sd 1, without MATHLIB_FAST_dnorm).
#[inline(always)]
fn r_dnorm(x: f64) -> f64 {
    const M_1_SQRT_2PI: f64 = 0.398_942_280_401_432_7;
    if x.is_nan() {
        return x;
    }
    let x = x.abs();
    if x >= 2.0 * f64::MAX.sqrt() {
        return 0.0;
    }
    if x < 5.0 {
        return M_1_SQRT_2PI * (-0.5 * x * x).exp();
    }
    if x > dnorm_zero() {
        return 0.0;
    }
    let x1 = (x * 65536.0).round_ties_even() / 65536.0;
    let x2 = x - x1;
    M_1_SQRT_2PI * ((-0.5 * x1 * x1).exp() * ((-0.5 * x2 - x1) * x2).exp())
}

/// sqrt(-2 * M_LN2 * (DBL_MIN_EXP + 1 - DBL_MANT_DIG)): beyond it dnorm() is 0.
#[inline(always)]
fn dnorm_zero() -> f64 {
    (-2.0 * std::f64::consts::LN_2 * (f64::MIN_EXP as f64 + 1.0 - f64::MANTISSA_DIGITS as f64))
        .sqrt()
}

/// The grid points g[a..b] where dnorm((g - v) / h) can be non-zero: g is
/// increasing, so (g - v) / h is too (h > 0).
fn kde_window(g: &[f64], v: f64, h: f64) -> (usize, usize) {
    let cut = dnorm_zero() + 1.0;
    let a = g.partition_point(|&gi| (gi - v) / h < -cut);
    let b = g.partition_point(|&gi| (gi - v) / h <= cut);
    (a, b.max(a))
}

/// MASS::kde2d()'s sums: for grid point (gx_i, gy_j), at position
/// i + j * length(gx) of the result, the sum over rows of
/// dnorm((gx_i - x) / h1) * dnorm((gy_j - y) / h2), the kernel values as
/// R computes them (outer(gx, x, "-") / h, then dnorm()); kde2d divides by
/// n * h1 * h2 afterwards. Rows with a non-finite x or y are skipped.
/// @noRd
#[extendr]
#[allow(clippy::too_many_arguments)]
fn kde2d_raw(
    x: &[f64],
    y: &[f64],
    perm: &[i32],
    ranges: &[i32],
    gx: &[f64],
    gy: &[f64],
    h1: f64,
    h2: f64,
    parallel: bool,
) -> Robj {
    if y.len() != x.len() {
        throw_r_error("length mismatch");
    }
    // increasing grids (NaN fails the test) and positive bandwidths
    let increasing =
        |g: &[f64]| g.iter().all(|v| v.is_finite()) && g.windows(2).all(|p| p[0] <= p[1]);
    if gx.is_empty() || gy.is_empty() || !increasing(gx) || !increasing(gy) {
        throw_r_error("bad grid");
    }
    if !(h1.is_finite() && h2.is_finite() && h1 > 0.0 && h2 > 0.0) {
        throw_r_error("bad bandwidth");
    }
    check_segments(perm, ranges, x.len());
    let (nx, ny) = (gx.len(), gy.len());
    let pieces = density_pieces(ranges, DENSITY_CHUNK);
    // per piece: z with x varying slowest (rows of ny), added up in order
    let parts: Vec<Vec<f64>> = density_map(&pieces, parallel, |seg| {
        let mut z = vec![0f64; nx * ny];
        let mut ay = vec![0f64; ny];
        for k in seg.0..seg.1 {
            let i = density_row(perm, k);
            let (xi, yi) = (x[i], y[i]);
            if !(xi.is_finite() && yi.is_finite()) {
                continue;
            }
            let (ja, jb) = kde_window(gy, yi, h2);
            if ja == jb {
                continue;
            }
            for j in ja..jb {
                ay[j] = r_dnorm((gy[j] - yi) / h2);
            }
            let (ia, ib) = kde_window(gx, xi, h1);
            for ii in ia..ib {
                let a = r_dnorm((gx[ii] - xi) / h1);
                if a == 0.0 {
                    continue;
                }
                let row = &mut z[ii * ny + ja..ii * ny + jb];
                for (zv, bv) in row.iter_mut().zip(&ay[ja..jb]) {
                    *zv += a * *bv;
                }
            }
        }
        z
    });
    let mut z = vec![0f64; nx * ny];
    for p in parts {
        for (a, b) in z.iter_mut().zip(p.iter()) {
            *a += *b;
        }
    }
    // column-major for R: x varying fastest
    let mut out = vec![0f64; nx * ny];
    for i in 0..nx {
        for j in 0..ny {
            out[i + j * nx] = z[i * ny + j];
        }
    }
    out.into_robj()
}

// ---------------------------------------------------------------------------
// Scatter drawing at device resolution (geom_point_fast(): continuous
// colour, and constant size / alpha / shape / stroke). Both kernels work in
// raster-local device pixels: u to the right, v down, pixel (c, r) covering
// [c, c + 1] x [r, r + 1].
// ---------------------------------------------------------------------------

const NO_CELL: u32 = u32::MAX;

/// Affine map from transformed data (x, y) to raster-local device pixels,
/// plus the panel edges in the same coordinates (infinite positions are put
/// on the panel edge, as ggplot2 squishes them).
#[derive(Clone, Copy)]
struct DevMap {
    c0: f64,
    cx: f64,
    cy: f64,
    d0: f64,
    dx: f64,
    dy: f64,
    el: f64,
    er: f64,
    et: f64,
    eb: f64,
}

#[inline(always)]
fn lin(c0: f64, cx: f64, cy: f64, x: f64, y: f64) -> f64 {
    // skip zero terms so that an infinite coordinate does not give 0 * Inf
    let mut s = c0;
    if cx != 0.0 {
        s += cx * x;
    }
    if cy != 0.0 {
        s += cy * y;
    }
    s
}

#[inline(always)]
fn to_edge(u: f64, lo: f64, hi: f64) -> Option<f64> {
    if u.is_nan() {
        None
    } else if u == f64::INFINITY {
        Some(hi)
    } else if u == f64::NEG_INFINITY {
        Some(lo)
    } else {
        Some(u)
    }
}

impl DevMap {
    fn from_slice(a: &[f64]) -> DevMap {
        if a.len() != 10 {
            throw_r_error("device map needs 10 values");
        }
        DevMap {
            c0: a[0],
            cx: a[1],
            cy: a[2],
            d0: a[3],
            dx: a[4],
            dy: a[5],
            el: a[6].min(a[7]),
            er: a[6].max(a[7]),
            et: a[8].min(a[9]),
            eb: a[8].max(a[9]),
        }
    }
    #[inline(always)]
    fn map(&self, x: f64, y: f64) -> Option<(f64, f64)> {
        if x.is_nan() || y.is_nan() {
            return None;
        }
        let u = to_edge(lin(self.c0, self.cx, self.cy, x, y), self.el, self.er)?;
        let v = to_edge(lin(self.d0, self.dx, self.dy, x, y), self.et, self.eb)?;
        Some((u, v))
    }
}

#[inline(always)]
fn in_panel(panel: &[i32], which: i32, i: usize) -> bool {
    panel.is_empty() || panel[i] == which
}

/// Per device pixel summary of z over the points whose position falls in
/// the pixel (one panel: rows with panel == which_panel, or all rows when
/// panel is empty). map: 10 values (see DevMap). fun: 0 mean, 1 min, 2 max
/// (over finite z), 3 last (z of the last row in data order; with
/// skip_missing only rows with finite z count). A pixel with points but no
/// finite z gets the z of its last such row (NA, NaN or +-Inf), so the
/// colour scale maps it as ggplot2 maps that value. Returns
/// list(value = w * h doubles, count = w * h ints), row-major, top row first.
/// Rows are accumulated in data order on one thread (the per-row pixel
/// lookup runs in parallel), so sums do not depend on the thread count.
/// @noRd
#[extendr]
fn bin_value_raw(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    which_panel: i32,
    z: &[f64],
    map: &[f64],
    w: i32,
    h: i32,
    fun: i32,
    skip_missing: bool,
    parallel: bool,
) -> Robj {
    let n = x.len();
    if y.len() != n || z.len() != n || (!panel.is_empty() && panel.len() != n) {
        throw_r_error("length mismatch");
    }
    if !(0..=3).contains(&fun) {
        throw_r_error("fun must be 0 to 3");
    }
    let dm = DevMap::from_slice(map);
    let (w, h) = (w.max(0) as usize, h.max(0) as usize);
    let nc = w * h;
    if nc as u64 >= NO_CELL as u64 {
        throw_r_error("raster too large");
    }
    let cell_of = |i: usize| -> u32 {
        if !in_panel(panel, which_panel, i) {
            return NO_CELL;
        }
        match dm.map(x[i], y[i]) {
            Some((u, v)) => {
                let (fu, fv) = (u.floor(), v.floor());
                // a point exactly on the far edge (an infinite position on
                // an integer panel edge) belongs to the last pixel
                let cu = if fu == w as f64 && u == fu {
                    fu - 1.0
                } else {
                    fu
                };
                let cv = if fv == h as f64 && v == fv {
                    fv - 1.0
                } else {
                    fv
                };
                if cu < 0.0 || cv < 0.0 || cu >= w as f64 || cv >= h as f64 {
                    NO_CELL
                } else {
                    (cv as usize * w + cu as usize) as u32
                }
            }
            None => NO_CELL,
        }
    };
    let cells: Vec<u32> = if parallel && n > (1 << 18) {
        with_pool(|| (0..n).into_par_iter().map(cell_of).collect())
    } else {
        (0..n).map(cell_of).collect()
    };
    let mut cnt = vec![0i32; nc];
    let mut nfin = vec![0i32; nc];
    let init = match fun {
        1 => f64::INFINITY,
        2 => f64::NEG_INFINITY,
        _ => 0.0,
    };
    let mut acc = vec![init; nc];
    let mut last = vec![NO_CELL; nc];
    let mut last_miss = vec![NO_CELL; nc];
    for (i, &c) in cells.iter().enumerate() {
        if c == NO_CELL {
            continue;
        }
        let c = c as usize;
        cnt[c] += 1;
        let zi = z[i];
        if zi.is_finite() {
            nfin[c] += 1;
            match fun {
                0 => acc[c] += zi,
                1 => {
                    if zi < acc[c] {
                        acc[c] = zi
                    }
                }
                2 => {
                    if zi > acc[c] {
                        acc[c] = zi
                    }
                }
                _ => last[c] = i as u32,
            }
        } else {
            last_miss[c] = i as u32;
            if fun == 3 && !skip_missing {
                last[c] = i as u32;
            }
        }
    }
    // R's NA_real_: a NaN with payload 1954 in the low word
    let na = f64::from_bits(0x7FF0_0000_0000_07A2);
    let value: Vec<f64> = (0..nc)
        .map(|c| {
            if cnt[c] == 0 {
                return na;
            }
            if fun == 3 {
                return if last[c] != NO_CELL {
                    z[last[c] as usize]
                } else {
                    na
                };
            }
            if nfin[c] > 0 {
                if fun == 0 {
                    acc[c] / nfin[c] as f64
                } else {
                    acc[c]
                }
            } else if last_miss[c] != NO_CELL {
                z[last_miss[c] as usize]
            } else {
                na
            }
        })
        .collect();
    list!(value = value, count = cnt).into_robj()
}

/// Area of the polygon (vertices in order) inside the unit pixel
/// [px, px + 1] x [py, py + 1] (Sutherland-Hodgman clip, then shoelace).
fn poly_pixel_area(poly: &[(f64, f64)], px: f64, py: f64, buf: &mut [Vec<(f64, f64)>; 2]) -> f64 {
    let clips: [(usize, f64, bool); 4] = [
        (0, px, true),
        (0, px + 1.0, false),
        (1, py, true),
        (1, py + 1.0, false),
    ];
    buf[0].clear();
    buf[0].extend_from_slice(poly);
    for &(axis, lim, keep_above) in clips.iter() {
        let (src, dst) = {
            let (a, b) = buf.split_at_mut(1);
            (&a[0], &mut b[0])
        };
        dst.clear();
        let m = src.len();
        if m == 0 {
            break;
        }
        let inside = |p: (f64, f64)| {
            let c = if axis == 0 { p.0 } else { p.1 };
            if keep_above {
                c >= lim
            } else {
                c <= lim
            }
        };
        for k in 0..m {
            let cur = src[k];
            let prev = src[(k + m - 1) % m];
            let (ci, pi) = (inside(cur), inside(prev));
            if ci != pi {
                let (a0, a1) = if axis == 0 {
                    (prev.0, cur.0)
                } else {
                    (prev.1, cur.1)
                };
                let t = (lim - a0) / (a1 - a0);
                dst.push((prev.0 + t * (cur.0 - prev.0), prev.1 + t * (cur.1 - prev.1)));
            }
            if ci {
                dst.push(cur);
            }
        }
        buf.swap(0, 1);
    }
    let p = &buf[0];
    let m = p.len();
    if m < 3 {
        return 0.0;
    }
    let mut s = 0.0;
    for k in 0..m {
        let (a, b) = (p[k], p[(k + 1) % m]);
        s += a.0 * b.1 - b.0 * a.1;
    }
    (s * 0.5).abs()
}

/// Number of vertices ragg (1.5) uses for a circle of radius r device
/// pixels (AggDevice::drawCircle), and the radius after its clamp.
fn ragg_circle(r: f64) -> (f64, usize) {
    if r < 1.0 {
        (r.max(0.5), 4)
    } else if r < 2.5 {
        (r, 8)
    } else if r < 5.0 {
        (r, 16)
    } else if r < 10.0 {
        (r, 32)
    } else if r < 20.0 {
        (r, 64)
    } else {
        // agg::ellipse::calc_num_steps() with approximation scale 1
        let da = (r / (r + 0.125)).acos() * 2.0;
        (
            r,
            ((2.0 * std::f64::consts::PI / da).round() as usize).max(3),
        )
    }
}

fn regular_polygon(cx: f64, cy: f64, r: f64, n: usize) -> Vec<(f64, f64)> {
    (0..n)
        .map(|k| {
            let a = k as f64 / n as f64 * 2.0 * std::f64::consts::PI;
            (cx + a.cos() * r, cy + a.sin() * r)
        })
        .collect()
}

/// Outline of the polygon offset outwards by d with round joins drawn the
/// way agg::math_stroke::calc_arc() does (approximation scale 1).
fn offset_round(poly: &[(f64, f64)], d: f64) -> Vec<(f64, f64)> {
    round_offsets(poly, d)
        .into_iter()
        .map(|(k, ox, oy)| (poly[k].0 + ox, poly[k].1 + oy))
        .collect()
}

/// The outline of offset_round() as (vertex index, offset) pairs: vertex k
/// of the polygon plus the offset. The offsets depend on the edge
/// directions and d only, so they are the same for every centre and radius
/// of a regular polygon with the same vertex count.
fn round_offsets(poly: &[(f64, f64)], d: f64) -> Vec<(usize, f64, f64)> {
    let m = poly.len();
    let mut out = Vec::new();
    let da = (d / (d + 0.125)).acos() * 2.0;
    for k in 0..m {
        let prev = poly[(k + m - 1) % m];
        let cur = poly[k];
        let next = poly[(k + 1) % m];
        // outward normals of the edges into and out of this vertex (the
        // polygon is counter-clockwise in (u, v) with v down = clockwise on
        // screen; the normal sign is chosen to point away from the centre)
        let n1 = edge_normal(prev, cur);
        let n2 = edge_normal(cur, next);
        let a1 = n1.1.atan2(n1.0);
        let mut a2 = n2.1.atan2(n2.0);
        if a2 < a1 {
            a2 += 2.0 * std::f64::consts::PI;
        }
        let steps = ((a2 - a1) / da) as usize;
        let step = (a2 - a1) / (steps + 1) as f64;
        out.push((k, n1.0 * d, n1.1 * d));
        for s in 1..=steps {
            let a = a1 + step * s as f64;
            out.push((k, a.cos() * d, a.sin() * d));
        }
        out.push((k, n2.0 * d, n2.1 * d));
    }
    out
}

fn edge_normal(a: (f64, f64), b: (f64, f64)) -> (f64, f64) {
    let (ex, ey) = (b.0 - a.0, b.1 - a.1);
    let len = (ex * ex + ey * ey).sqrt();
    // vertices run with increasing angle (counter-clockwise in a y-up
    // frame); (ey, -ex) points outwards then
    (ey / len, -ex / len)
}

/// Per-pixel coverage tables of one point footprint for q x q sub-pixel
/// positions of the centre: fill (cf) and stroke (cs) area fractions for
/// the (2k + 1)^2 pixels around the pixel holding the centre.
struct Footprint {
    k: i64,
    q: usize,
    cf: Vec<f32>,
    cs: Vec<f32>,
}

impl Footprint {
    fn side(&self) -> usize {
        (2 * self.k + 1) as usize
    }
}

fn circle_footprint(r_in: f64, lw: f64, parallel: bool) -> Footprint {
    let (r, nv) = ragg_circle(r_in);
    let d = if lw > 0.0 { lw / 2.0 } else { 0.0 };
    let reach = r + d;
    let k = (reach.ceil() as i64) + 1;
    let side = (2 * k + 1) as usize;
    // sub-pixel positions per axis: centre error at most 1 / (2q) px
    let q = if k <= 24 {
        32
    } else if k <= 48 {
        16
    } else {
        8
    };
    let cosn = (std::f64::consts::PI / nv as f64).cos();
    let apothem = r * cosn;
    let a_in = apothem - d;
    let one_phase = |ph: usize| -> (Vec<f32>, Vec<f32>) {
        let (qu, qv) = (ph % q, ph / q);
        let cx = (qu as f64 + 0.5) / q as f64;
        let cy = (qv as f64 + 0.5) / q as f64;
        let fill = regular_polygon(cx, cy, r, nv);
        let outer = if d > 0.0 {
            offset_round(&fill, d)
        } else {
            Vec::new()
        };
        let inner = if d > 0.0 && a_in > 0.0 {
            regular_polygon(cx, cy, a_in / cosn, nv)
        } else {
            Vec::new()
        };
        let mut buf: [Vec<(f64, f64)>; 2] = [Vec::new(), Vec::new()];
        let mut cf = vec![0f32; side * side];
        let mut cs = vec![0f32; side * side];
        for j in 0..side {
            for i in 0..side {
                let px = i as f64 - k as f64;
                let py = j as f64 - k as f64;
                // nearest and farthest distance from the centre to the pixel
                let nx = (cx.clamp(px, px + 1.0) - cx).abs();
                let ny = (cy.clamp(py, py + 1.0) - cy).abs();
                let near = (nx * nx + ny * ny).sqrt();
                let fx = (cx - px).abs().max((cx - px - 1.0).abs());
                let fy = (cy - py).abs().max((cy - py - 1.0).abs());
                let far = (fx * fx + fy * fy).sqrt();
                let area = |poly: &Vec<(f64, f64)>,
                            rin: f64,
                            rout: f64,
                            b: &mut [Vec<(f64, f64)>; 2]|
                 -> f64 {
                    if poly.is_empty() || near >= rout {
                        0.0
                    } else if far <= rin {
                        1.0
                    } else {
                        poly_pixel_area(poly, px, py, b)
                    }
                };
                let f = area(&fill, apothem, r, &mut buf);
                cf[j * side + i] = f as f32;
                if d > 0.0 {
                    let o = area(&outer, apothem + d, r + d, &mut buf);
                    let inn = if inner.is_empty() {
                        0.0
                    } else {
                        area(&inner, a_in, a_in / cosn, &mut buf)
                    };
                    cs[j * side + i] = (o - inn).clamp(0.0, 1.0) as f32;
                }
            }
        }
        (cf, cs)
    };
    let phases: Vec<(Vec<f32>, Vec<f32>)> = if parallel {
        with_pool(|| (0..q * q).into_par_iter().map(one_phase).collect())
    } else {
        (0..q * q).map(one_phase).collect()
    };
    let mut cf = Vec::with_capacity(q * q * side * side);
    let mut cs = Vec::with_capacity(q * q * side * side);
    for (a, b) in phases {
        cf.extend_from_slice(&a);
        cs.extend_from_slice(&b);
    }
    Footprint { k, q, cf, cs }
}

/// Coverage tables of one footprint, for tests: list(k, q, cf, cs) with the
/// tables for phase (qu, qv) at offset (qv * q + qu) * side^2, row-major.
/// @noRd
#[extendr]
fn point_footprint_raw(r: f64, lw: f64) -> Robj {
    let fp = circle_footprint(r, lw, false);
    let cf: Vec<f64> = fp.cf.iter().map(|&v| v as f64).collect();
    let cs: Vec<f64> = fp.cs.iter().map(|&v| v as f64).collect();
    list!(k = fp.k as i32, q = fp.q as i32, cf = cf, cs = cs).into_robj()
}

/// Adds the edge p0 -> p1 to an accumulation buffer (rows of `stride`
/// cells): each cell gets the signed area the edge sweeps in it, so the
/// running sum along a row is the exact area coverage of the closed
/// outlines drawn (sign = winding direction). Coordinates are local to the
/// buffer, non-negative, with one spare column on the right.
fn acc_edge(acc: &mut [f32], stride: usize, rows: (usize, usize), p0: (f32, f32), p1: (f32, f32)) {
    if p0.1 == p1.1 {
        return;
    }
    let (dir, p0, p1) = if p0.1 < p1.1 {
        (1.0f32, p0, p1)
    } else {
        (-1.0f32, p1, p0)
    };
    let dxdy = (p1.0 - p0.0) / (p1.1 - p0.1);
    // only buffer rows rows.0..rows.1 are needed
    let y_start = (p0.1.floor() as usize).max(rows.0);
    let y_end = (p1.1.ceil() as usize).min(rows.1);
    if y_start >= y_end {
        return;
    }
    let mut x = p0.0 + dxdy * ((y_start as f32).max(p0.1) - p0.1);
    for y in y_start..y_end {
        let ls = y * stride;
        let dy = ((y + 1) as f32).min(p1.1) - (y as f32).max(p0.1);
        let xnext = x + dxdy * dy;
        let d = dy * dir;
        let (x0, x1) = if x < xnext { (x, xnext) } else { (xnext, x) };
        let x0f = x0.floor();
        let x0i = x0f as usize;
        let x1c = x1.ceil();
        let x1i = x1c as usize;
        if x1i <= x0i + 1 {
            // within one cell: the swept area splits at the mean x
            let xm = 0.5 * (x + xnext) - x0f;
            acc[ls + x0i] += d - d * xm;
            acc[ls + x0i + 1] += d * xm;
        } else {
            let s = 1.0 / (x1 - x0);
            let x0r = x0 - x0f;
            let a0 = 0.5 * s * (1.0 - x0r) * (1.0 - x0r);
            let x1r = x1 - x1c + 1.0;
            let am = 0.5 * s * x1r * x1r;
            acc[ls + x0i] += d * a0;
            if x1i == x0i + 2 {
                acc[ls + x0i + 1] += d * (1.0 - a0 - am);
            } else {
                let a1 = s * (1.5 - x0r);
                acc[ls + x0i + 1] += d * (a1 - a0);
                for c in acc[ls + x0i + 2..ls + x1i - 1].iter_mut() {
                    *c += d * s;
                }
                let a2 = a1 + (x1i - x0i - 3) as f32 * s;
                acc[ls + x1i - 1] += d * (1.0 - a2 - am);
            }
            acc[ls + x1i] += d * am;
        }
        x = xnext;
    }
}

/// A closed outline (vertices in order) into an accumulation buffer.
fn acc_outline(acc: &mut [f32], stride: usize, rows: (usize, usize), pts: &[(f32, f32)]) {
    let m = pts.len();
    for k in 0..m {
        acc_edge(acc, stride, rows, pts[k], pts[(k + 1) % m]);
    }
}

/// ragg's circle polygon with nv vertices as a unit polygon (centre 0,
/// radius 1), and the offsets of its round-joined stroke outline at half
/// width d (see round_offsets()); shared by every point with this vertex
/// count.
struct UnitCircle {
    unit: Vec<(f64, f64)>,
    cosn: f64,
    outer: Vec<(usize, f64, f64)>,
}

impl UnitCircle {
    fn new(nv: usize, d: f64) -> UnitCircle {
        let unit = regular_polygon(0.0, 0.0, 1.0, nv);
        let outer = if d > 0.0 {
            round_offsets(&unit, d)
        } else {
            Vec::new()
        };
        UnitCircle {
            unit,
            cosn: (std::f64::consts::PI / nv as f64).cos(),
            outer,
        }
    }
}

/// Scratch buffers for drawing one point at a time at its exact centre and
/// radius: fill and stroke accumulation buffers and the outline vertices.
struct PointRaster {
    fill: Vec<f32>,
    stroke: Vec<f32>,
    pts: Vec<(f32, f32)>,
    rows: (usize, usize),
    units: std::collections::HashMap<usize, UnitCircle>,
}

impl PointRaster {
    fn new() -> PointRaster {
        PointRaster {
            fill: Vec::new(),
            stroke: Vec::new(),
            pts: Vec::new(),
            rows: (0, 0),
            units: std::collections::HashMap::new(),
        }
    }

    /// Rasterises a circle point of radius r_in (before ragg's clamp) with
    /// stroke half width d, centre (cu, cv) in raster pixels, in raster
    /// rows rlo..rhi only. Returns the buffer geometry (k, stride, iu, iv):
    /// cell (i, j) of the buffers (row j, stride cells per row, after the
    /// row's running sum) covers raster pixel (iu - k + i, iv - k + j), for
    /// i, j in 0..2k + 1 (rows outside rlo..rhi are zero).
    fn draw(
        &mut self,
        cu: f64,
        cv: f64,
        r_in: f64,
        d: f64,
        rlo: i64,
        rhi: i64,
    ) -> (i64, usize, i64, i64) {
        let (r, nv) = ragg_circle(r_in);
        let k = ((r + d).ceil() as i64) + 1;
        let side = (2 * k + 1) as usize;
        let stride = side + 2;
        let need = side * stride;
        if self.fill.len() < need {
            self.fill.resize(need, 0.0);
            self.stroke.resize(need, 0.0);
        }
        let (iu, iv) = (cu.floor(), cv.floor());
        let top = iv as i64 - k;
        let rows = (
            (rlo - top).clamp(0, side as i64) as usize,
            (rhi - top).clamp(0, side as i64) as usize,
        );
        self.rows = rows;
        // centre in buffer coordinates
        let (lx, ly) = (cu - iu + k as f64, cv - iv + k as f64);
        let uc = self
            .units
            .entry(nv)
            .or_insert_with(|| UnitCircle::new(nv, d));
        self.pts.clear();
        self.pts.extend(
            uc.unit
                .iter()
                .map(|&(ux, uy)| ((lx + ux * r) as f32, (ly + uy * r) as f32)),
        );
        acc_outline(&mut self.fill, stride, rows, &self.pts);
        if d > 0.0 {
            self.pts.clear();
            self.pts.extend(uc.outer.iter().map(|&(kk, ox, oy)| {
                let (ux, uy) = uc.unit[kk];
                ((lx + ux * r + ox) as f32, (ly + uy * r + oy) as f32)
            }));
            acc_outline(&mut self.stroke, stride, rows, &self.pts);
            let a_in = r * uc.cosn - d;
            if a_in > 0.0 {
                // inner outline in the opposite direction: subtracts
                let ri = a_in / uc.cosn;
                self.pts.clear();
                self.pts.extend(
                    uc.unit
                        .iter()
                        .rev()
                        .map(|&(ux, uy)| ((lx + ux * ri) as f32, (ly + uy * ri) as f32)),
                );
                acc_outline(&mut self.stroke, stride, rows, &self.pts);
            }
        }
        // running sums along each row: coverage
        for j in rows.0..rows.1 {
            let row = j * stride;
            let mut sf = 0f32;
            let mut ss = 0f32;
            for i in 0..stride {
                sf += self.fill[row + i];
                ss += self.stroke[row + i];
                self.fill[row + i] = sf.abs().min(1.0);
                self.stroke[row + i] = ss.abs().min(1.0);
            }
        }
        (k, stride, iu as i64, iv as i64)
    }

    /// Clears the cells used by the last draw().
    fn clear(&mut self, stride: usize) {
        let (a, b) = (self.rows.0 * stride, self.rows.1 * stride);
        self.fill[a..b].fill(0.0);
        self.stroke[a..b].fill(0.0);
    }
}

/// Coverage of one point drawn by PointRaster, for tests: list(k, cf, cs)
/// with the (2k + 1)^2 fill and stroke coverages around the pixel holding
/// the centre (u, v), row-major (as one phase of point_footprint_raw()).
/// @noRd
#[extendr]
fn point_raster_raw(u: f64, v: f64, r: f64, lw: f64) -> Robj {
    let mut pr = PointRaster::new();
    let d = if lw > 0.0 { lw / 2.0 } else { 0.0 };
    let (k, stride, _, _) = pr.draw(u, v, r, d, i64::MIN / 4, i64::MAX / 4);
    let side = (2 * k + 1) as usize;
    let mut cf = Vec::with_capacity(side * side);
    let mut cs = Vec::with_capacity(side * side);
    for j in 0..side {
        for i in 0..side {
            cf.push(pr.fill[j * stride + i] as f64);
            cs.push(pr.stroke[j * stride + i] as f64);
        }
    }
    list!(k = k as i32, cf = cf, cs = cs).into_robj()
}

#[inline(always)]
fn level_of(code: &[i32], cmin: i32, lut: &[i32], na_level: i32, i: usize) -> i32 {
    if code.is_empty() {
        return 1;
    }
    let c = code[i];
    if c == i32::MIN {
        na_level
    } else {
        let k = c as i64 - cmin as i64;
        if k < 0 || k as usize >= lut.len() {
            0
        } else {
            lut[k as usize]
        }
    }
}

/// Most footprint tables stamp_points_raw() builds for per-row radii, and
/// the most memory they may take together.
const MAX_TABLES: usize = 16;
const TABLE_BYTES: f64 = 256.0 * 1024.0 * 1024.0;

/// The distinct finite values of v over the rows of one panel when there
/// are at most `max` of them: (values, per-row index into them, 255 for
/// rows not in the panel or not finite); None when there are more.
fn few_distinct(v: &[f64], panel: &[i32], which: i32, max: usize) -> Option<(Vec<f64>, Vec<u8>)> {
    let mut vals: Vec<f64> = Vec::new();
    let mut idx = vec![255u8; v.len()];
    let mut last = (f64::NAN, 255u8);
    for (i, &vi) in v.iter().enumerate() {
        if !vi.is_finite() || !in_panel(panel, which, i) {
            continue;
        }
        if vi.to_bits() == last.0.to_bits() {
            idx[i] = last.1;
            continue;
        }
        let k = match vals.iter().position(|&u| u.to_bits() == vi.to_bits()) {
            Some(k) => k,
            None => {
                if vals.len() >= max {
                    return None;
                }
                vals.push(vi);
                vals.len() - 1
            }
        };
        idx[i] = k as u8;
        last = (vi, k as u8);
    }
    Some((vals, idx))
}

/// Draws the points of one panel as ragg draws them and returns the
/// row-major nativeRaster (w x h ints, top row first, straight alpha).
/// shape: 0 = circle of radius r device pixels (ragg's polygon) filled and,
/// when lw > 0, stroked with width lw (two passes, each composited, as
/// ragg does); 1 = rectangle "." of half-size dot_half snapped to whole
/// pixels (ragg's snap_rect). Colour per row: level from code / cmin / lut /
/// na_level (as bin2d_levels_var_raw; empty code = level 1); rgba: 4 values
/// 0-1 per level (straight colour, alpha). Points are composited with
/// source-over in data order per pixel, in floating point (ragg rounds to
/// 8 bits after every point). origin: device pixel of the raster's top-left
/// corner (for the snapping of "."). Rows are split into bands drawn in
/// parallel; each band draws its points in data order.
/// Per-row aesthetics (each empty = not used): colid, the 1-based colour of
/// each row in rgba (0 or NA = not drawn; replaces the levels); alpha, the
/// alpha of each row (replaces the colour's alpha after rounding to 8 bits
/// as ggplot2::alpha() does; NaN keeps it); rad, the circle radius of each
/// row in device pixels (replaces r; non-finite = not drawn). With rad,
/// the panel's distinct radii get footprint tables when there are at most
/// MAX_TABLES of them (and the tables fit in TABLE_BYTES); otherwise every
/// point is rasterised at its exact centre and radius (PointRaster).
/// @noRd
#[extendr]
fn stamp_points_raw(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    which_panel: i32,
    code: &[i32],
    cmin: i32,
    lut: &[i32],
    na_level: i32,
    rgba: &[f64],
    map: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    shape: i32,
    r: f64,
    lw: f64,
    dot_half: f64,
    colid: &[i32],
    alpha: &[f64],
    rad: &[f64],
    parallel: bool,
) -> Robj {
    let n = x.len();
    if y.len() != n
        || (!panel.is_empty() && panel.len() != n)
        || (!code.is_empty() && code.len() != n)
        || (!colid.is_empty() && colid.len() != n)
        || (!alpha.is_empty() && alpha.len() != n)
        || (!rad.is_empty() && rad.len() != n)
    {
        throw_r_error("length mismatch");
    }
    let nl = rgba.len() / 4;
    if nl == 0 || rgba.len() != 4 * nl || origin.len() != 2 {
        throw_r_error("bad colours or origin");
    }
    let dm = DevMap::from_slice(map);
    let (w, h) = (w.max(0) as usize, h.max(0) as usize);
    let single = nl == 1;
    let ch = if single { 1 } else { 4 };
    let mut buf = vec![0f32; w * h * ch];
    if w == 0 || h == 0 {
        return Vec::<i32>::new().into_robj();
    }
    // footprint tables: one for a constant radius; with per-row radii, one
    // per distinct radius when there are few (a discrete size, say) and the
    // tables fit in TABLE_BYTES; otherwise every point is rasterised on its own
    let mut fps: Vec<Footprint> = Vec::new();
    let mut ridx: Vec<u8> = Vec::new();
    if shape == 0 {
        if rad.is_empty() {
            fps.push(circle_footprint(r, lw, parallel));
        } else if let Some((vals, idx)) = few_distinct(rad, panel, which_panel, MAX_TABLES) {
            let bytes: f64 = vals
                .iter()
                .map(|&ri| {
                    // as circle_footprint(): reach, sub-pixel steps, side
                    let k = (ri.max(0.5) + lw.max(0.0) / 2.0).ceil() + 1.0;
                    let q = if k <= 24.0 {
                        32.0
                    } else if k <= 48.0 {
                        16.0
                    } else {
                        8.0
                    };
                    q * q * (2.0 * k + 1.0).powi(2) * 8.0
                })
                .sum();
            if bytes <= TABLE_BYTES {
                fps = vals
                    .iter()
                    .map(|&ri| circle_footprint(ri, lw, parallel))
                    .collect();
                ridx = idx;
            }
        }
    }
    let per_point = shape == 0 && fps.is_empty();
    // the footprint table of a row (None: rasterised on its own, or ".")
    let fp_of = |i: usize| -> Option<&Footprint> {
        if fps.is_empty() {
            None
        } else if ridx.is_empty() {
            Some(&fps[0])
        } else {
            fps.get(ridx[i] as usize)
        }
    };
    let d_half = if lw > 0.0 { lw / 2.0 } else { 0.0 };
    // pixels around the centre pixel a row's point can touch (None: not drawn)
    let reach_of = |i: usize| -> Option<i64> {
        if per_point {
            let ri = rad[i];
            if !ri.is_finite() {
                return None;
            }
            Some((ri.max(0.5) + d_half).ceil() as i64 + 1)
        } else if shape == 0 {
            fp_of(i).map(|f| f.k)
        } else {
            Some(dot_half.ceil() as i64 + 1)
        }
    };
    let use_par = parallel && n > (1 << 14);
    let nthreads = if use_par {
        with_pool(rayon::current_num_threads).max(1)
    } else {
        1
    };
    let nbands = (nthreads * 4).min(h).max(1);
    let band_rows = h.div_ceil(nbands);
    let nbands = h.div_ceil(band_rows);
    // bucket the rows of this panel by the bands their footprint touches,
    // keeping data order within each band
    let bucket = |lo: usize, hi: usize| -> Vec<Vec<u32>> {
        let mut b: Vec<Vec<u32>> = vec![Vec::new(); nbands];
        for i in lo..hi {
            if !in_panel(panel, which_panel, i) {
                continue;
            }
            let reach = match reach_of(i) {
                Some(k) => k,
                None => continue,
            };
            if let Some((u, v)) = dm.map(x[i], y[i]) {
                let (iu, iv) = (u.floor() as i64, v.floor() as i64);
                if iu + reach < 0
                    || iu - reach >= w as i64
                    || iv + reach < 0
                    || iv - reach >= h as i64
                {
                    continue;
                }
                let r0 = (iv - reach).max(0) as usize / band_rows;
                let r1 = ((iv + reach).min(h as i64 - 1)) as usize / band_rows;
                for bb in b.iter_mut().take(r1 + 1).skip(r0) {
                    bb.push(i as u32);
                }
            }
        }
        b
    };
    let lists: Vec<Vec<u32>> = if use_par {
        let chunk = n.div_ceil(nthreads * 4).max(1 << 14);
        let starts: Vec<usize> = (0..n).step_by(chunk).collect();
        let parts: Vec<Vec<Vec<u32>>> = with_pool(|| {
            starts
                .par_iter()
                .map(|&s| bucket(s, (s + chunk).min(n)))
                .collect()
        });
        (0..nbands)
            .map(|bi| {
                let mut v = Vec::with_capacity(parts.iter().map(|p| p[bi].len()).sum());
                for p in parts.iter() {
                    v.extend_from_slice(&p[bi]);
                }
                v
            })
            .collect()
    } else {
        bucket(0, n)
    };
    let cols: Vec<[f32; 4]> = (0..nl)
        .map(|l| {
            [
                rgba[4 * l] as f32,
                rgba[4 * l + 1] as f32,
                rgba[4 * l + 2] as f32,
                rgba[4 * l + 3] as f32,
            ]
        })
        .collect();
    let (ox, oy) = (origin[0], origin[1]);
    let draw_band = |bi: usize, rows: &mut [f32]| {
        let row0 = (bi * band_rows) as i64;
        let nrows = (rows.len() / (w * ch)) as i64;
        let row1 = row0 + nrows; // exclusive
        let mut blend = |pix: usize, o: f32, c: &[f32; 4]| {
            if o <= 0.0 {
                return;
            }
            if single {
                let a = &mut rows[pix];
                *a += o * (1.0 - *a);
            } else {
                let p = &mut rows[4 * pix..4 * pix + 4];
                let t = 1.0 - o;
                p[0] = p[0] * t + c[0] * o;
                p[1] = p[1] * t + c[1] * o;
                p[2] = p[2] * t + c[2] * o;
                p[3] = p[3] * t + o;
            }
        };
        let mut pr = PointRaster::new();
        for &iu32 in lists[bi].iter() {
            let i = iu32 as usize;
            let lv = if colid.is_empty() {
                level_of(code, cmin, lut, na_level, i)
            } else if colid[i] == i32::MIN {
                0
            } else {
                colid[i]
            };
            if lv < 1 || lv as usize > nl {
                continue;
            }
            let c = &cols[lv as usize - 1];
            let a = if alpha.is_empty() || alpha[i].is_nan() {
                c[3]
            } else {
                // ggplot2::alpha() (farver): 8-bit alpha, ties to even
                ((alpha[i].clamp(0.0, 1.0) * 255.0).round_ties_even() / 255.0) as f32
            };
            if a <= 0.0 {
                continue;
            }
            let (u, v) = match dm.map(x[i], y[i]) {
                Some(p) => p,
                None => continue,
            };
            if per_point {
                let (k, stride, iu, iv) = pr.draw(u, v, rad[i], d_half, row0, row1);
                let j0 = (iv - k).max(row0);
                let j1 = (iv + k).min(row1 - 1);
                let i0 = (iu - k).max(0);
                let i1 = (iu + k).min(w as i64 - 1);
                for jj in j0..=j1 {
                    let krow = ((jj - iv + k) as usize) * stride;
                    let prow = ((jj - row0) as usize) * w;
                    for ii in i0..=i1 {
                        let kk = krow + (ii - iu + k) as usize;
                        let (cf, cs) = (pr.fill[kk], pr.stroke[kk]);
                        if cf == 0.0 && cs == 0.0 {
                            continue;
                        }
                        let o = 1.0 - (1.0 - a * cf) * (1.0 - a * cs);
                        blend(prow + ii as usize, o, c);
                    }
                }
                pr.clear(stride);
                continue;
            }
            match fp_of(i) {
                Some(f) => {
                    let (iu, iv) = (u.floor(), v.floor());
                    let q = f.q;
                    let qu = (((u - iu) * q as f64) as usize).min(q - 1);
                    let qv = (((v - iv) * q as f64) as usize).min(q - 1);
                    let side = f.side();
                    let base = (qv * q + qu) * side * side;
                    let (iu, iv) = (iu as i64, iv as i64);
                    let j0 = (iv - f.k).max(row0);
                    let j1 = (iv + f.k).min(row1 - 1);
                    let i0 = (iu - f.k).max(0);
                    let i1 = (iu + f.k).min(w as i64 - 1);
                    if j0 > j1 || i0 > i1 {
                        continue;
                    }
                    for jj in j0..=j1 {
                        let krow = base + ((jj - iv + f.k) as usize) * side;
                        let prow = ((jj - row0) as usize) * w;
                        for ii in i0..=i1 {
                            let kk = krow + (ii - iu + f.k) as usize;
                            let (cf, cs) = (f.cf[kk], f.cs[kk]);
                            if cf == 0.0 && cs == 0.0 {
                                continue;
                            }
                            // fill pass then stroke pass, same colour
                            let o = 1.0 - (1.0 - a * cf) * (1.0 - a * cs);
                            blend(prow + ii as usize, o, c);
                        }
                    }
                }
                None if shape == 0 => continue,
                None => {
                    // ragg snaps the rectangle to whole device pixels
                    let (dx, dy) = (u + ox, v + oy);
                    let c0 = (dx - dot_half).round() - ox;
                    let c1 = (dx + dot_half).round() - ox;
                    let r0 = (dy - dot_half).round() - oy;
                    let r1 = (dy + dot_half).round() - oy;
                    let i0 = (c0 as i64).max(0);
                    let i1 = (c1 as i64).min(w as i64);
                    let j0 = (r0 as i64).max(row0);
                    let j1 = (r1 as i64).min(row1);
                    for jj in j0..j1 {
                        let prow = ((jj - row0) as usize) * w;
                        for ii in i0..i1 {
                            blend(prow + ii as usize, a, c);
                        }
                    }
                }
            }
        }
    };
    let chunk_len = band_rows * w * ch;
    if use_par {
        with_pool(|| {
            buf.par_chunks_mut(chunk_len)
                .enumerate()
                .for_each(|(bi, rows)| draw_band(bi, rows))
        });
    } else {
        for (bi, rows) in buf.chunks_mut(chunk_len).enumerate() {
            draw_band(bi, rows);
        }
    }
    let to8 = |v: f32| -> u32 { (v * 255.0).round().clamp(0.0, 255.0) as u32 };
    let out: Vec<i32> = if single {
        let c = cols[0];
        let rgb = to8(c[0]) | (to8(c[1]) << 8) | (to8(c[2]) << 16);
        buf.iter()
            .map(|&a| {
                let a8 = to8(a);
                if a8 == 0 {
                    0
                } else {
                    (rgb | (a8 << 24)) as i32
                }
            })
            .collect()
    } else {
        buf.chunks(4)
            .map(|p| {
                let a8 = to8(p[3]);
                if a8 == 0 {
                    0
                } else {
                    let inv = 1.0 / p[3];
                    (to8(p[0] * inv)
                        | (to8(p[1] * inv) << 8)
                        | (to8(p[2] * inv) << 16)
                        | (a8 << 24)) as i32
                }
            })
            .collect()
    };
    out.into_robj()
}

// Point shapes as ragg draws them (geom_point_fast() ink mode for every
// shape other than a constant 16, 19, 20 or "." with nothing but size,
// alpha and colour mapped). R's graphics engine (GESymbol() in engine.c)
// turns a pch into rectangles, circles, polygons and lines; ragg 1.5
// (AggDevice::drawRect / drawCircle / drawPolygon / drawLine) fills each
// primitive and then strokes it with AGG (round joins and caps, the
// defaults grid passes for points), each pass rendered and composited on
// its own. Both passes go through the AGG port above (stroker, cell
// rasteriser, clipping to the panel), so the coverage of every pass is
// ragg's.

/// One rendered pass of a shape: closed contours (offsets from the point's
/// centre, device pixels, v down) filled with the non-zero rule, in the
/// colour of `role` (0 = colour, 1 = fill). `snap`: the fill of a
/// rectangle, which ragg snaps to whole pixels when it is not stroked;
/// `prim_stroked`: the pass's primitive also has a stroke pass.
struct ShapePass {
    contours: Vec<Vec<(f64, f64)>>,
    role: u8,
    stroke: bool,
    snap: bool,
    prim_stroked: bool,
}

struct ShapeTemplate {
    passes: Vec<ShapePass>,
    reach: i64,
}

/// A primitive of GESymbol(): rectangle (corners as R passes them to
/// GERect()), circle (radius), polygon or line, with the source of its
/// fill (None, 0 = colour, 1 = fill) and whether it is stroked.
enum ShapePrim {
    Rect(f64, f64, f64, f64),
    Circle(f64),
    Poly(Vec<(f64, f64)>),
    Line((f64, f64), (f64, f64)),
}

// GESymbol()'s constants
const PCH_RADIUS: f64 = 0.375;
const PCH_SMALL: f64 = 0.25;
const PCH_SQRC: f64 = 0.886_226_925_452_758;
const PCH_DMDC: f64 = 1.253_314_137_315_500_3;
const PCH_TRC0: f64 = 1.555_120_301_556_214_2;
const PCH_TRC1: f64 = 1.346_773_687_088_598_4;
const PCH_TRC2: f64 = 0.777_560_150_778_107_1;

/// The primitives GESymbol() draws for pch (0 to 25, or 46 for ".") at
/// symbol size s device pixels (font size; square pixels), in device
/// coordinates relative to the centre with v down (R's device y on ragg
/// grows downwards, so R's "y + yc" with a negative device height yc is
/// v - |yc| here). dot: half size of "." in pixels. Each entry:
/// (primitive, fill source, stroked).
fn pch_prims(pch: i32, s: f64, dot: f64) -> Option<Vec<(ShapePrim, Option<u8>, bool)>> {
    use ShapePrim::*;
    let a = PCH_RADIUS * s;
    let b = std::f64::consts::SQRT_2 * PCH_RADIUS * s;
    let rect = |c: f64| Rect(-c, c, c, -c);
    let tri_up = |a: f64| {
        Poly(vec![
            (0.0, -PCH_TRC0 * a),
            (PCH_TRC1 * a, PCH_TRC2 * a),
            (-PCH_TRC1 * a, PCH_TRC2 * a),
        ])
    };
    let tri_down = |a: f64| {
        Poly(vec![
            (0.0, PCH_TRC0 * a),
            (PCH_TRC1 * a, -PCH_TRC2 * a),
            (-PCH_TRC1 * a, -PCH_TRC2 * a),
        ])
    };
    // GESymbol's diamonds 5 and 9 / 18 start at the left vertex
    let diamond = |c: f64| Poly(vec![(-c, 0.0), (0.0, -c), (c, 0.0), (0.0, c)]);
    let plus = |c: f64| vec![Line((-c, 0.0), (c, 0.0)), Line((0.0, c), (0.0, -c))];
    let times = |c: f64| vec![Line((-c, c), (c, -c)), Line((-c, -c), (c, c))];
    let open = |v: Vec<ShapePrim>| v.into_iter().map(|p| (p, None, true)).collect::<Vec<_>>();
    let out = match pch {
        0 => open(vec![rect(a)]),
        1 => open(vec![Circle(a)]),
        2 => open(vec![tri_up(a)]),
        3 => open(plus(b)),
        4 => open(times(a)),
        5 => open(vec![diamond(b)]),
        6 => open(vec![tri_down(a)]),
        7 => {
            let mut v = vec![rect(a)];
            v.extend(times(a));
            open(v)
        }
        8 => {
            let mut v = times(a);
            v.extend(plus(b));
            open(v)
        }
        9 => {
            let mut v = plus(b);
            v.push(diamond(b));
            open(v)
        }
        10 => {
            let mut v = vec![Circle(a)];
            v.extend(plus(a));
            open(v)
        }
        11 => {
            let h = 0.5 * (PCH_TRC2 * a + PCH_TRC0 * a);
            let x = PCH_TRC1 * a;
            open(vec![
                Poly(vec![(0.0, PCH_TRC0 * a), (x, -h), (-x, -h)]),
                Poly(vec![(0.0, -PCH_TRC0 * a), (x, h), (-x, h)]),
            ])
        }
        12 => {
            let mut v = plus(a);
            v.push(rect(a));
            open(v)
        }
        13 => {
            let mut v = vec![Circle(a)];
            v.extend(times(a));
            open(v)
        }
        14 => open(vec![Poly(vec![(0.0, -a), (a, a), (-a, a)]), rect(a)]),
        15 => vec![(
            Poly(vec![(-a, a), (a, a), (a, -a), (-a, -a)]),
            Some(0),
            false,
        )],
        16 => vec![(Circle(a), Some(0), false)],
        17 => vec![(tri_up(a), Some(0), false)],
        18 => vec![(diamond(a), Some(0), false)],
        19 => vec![(Circle(a), Some(0), true)],
        20 => vec![(Circle(PCH_SMALL * s), Some(0), true)],
        21 => vec![(Circle(a), Some(1), true)],
        22 => vec![(rect(PCH_RADIUS * PCH_SQRC * s), Some(1), true)],
        23 => {
            let d = PCH_DMDC * a;
            vec![(
                Poly(vec![(0.0, d), (d, 0.0), (0.0, -d), (-d, 0.0)]),
                Some(1),
                true,
            )]
        }
        24 => vec![(tri_up(a), Some(1), true)],
        25 => vec![(tri_down(a), Some(1), true)],
        46 => vec![(rect(dot), Some(0), false)],
        _ => return None,
    };
    Some(out)
}

/// vertex_sequence: drops a vertex within 1e-14 px of the one before it
/// (and, closed, of the first one); returns the vertices and the distances
/// to the next vertex (closed: the last one to the first).
fn agg_vertex_sequence(v: &[(f64, f64)], closed: bool) -> (Vec<(f64, f64)>, Vec<f64>) {
    let d = |a: (f64, f64), b: (f64, f64)| {
        ((b.0 - a.0) * (b.0 - a.0) + (b.1 - a.1) * (b.1 - a.1)).sqrt()
    };
    let mut out: Vec<(f64, f64)> = Vec::with_capacity(v.len());
    for &p in v {
        let keep = match out.last() {
            Some(&q) => d(q, p) > 1e-14,
            None => true,
        };
        if keep {
            out.push(p);
        }
    }
    if closed {
        while out.len() > 1 && d(out[out.len() - 1], out[0]) <= 1e-14 {
            out.pop();
        }
    }
    let m = out.len();
    let dist = (0..m)
        .map(|i| {
            if i + 1 < m {
                d(out[i], out[i + 1])
            } else {
                d(out[i], out[0])
            }
        })
        .collect();
    (out, dist)
}

/// The outline contours vcgen_stroke makes of a polyline (closed: outer
/// and inner outline, joins only; open: one contour with caps).
fn agg_stroke_contours(st: &Stroker, v: &[(f64, f64)], closed: bool) -> Vec<Vec<(f64, f64)>> {
    let (v, dist) = agg_vertex_sequence(v, closed);
    let m = v.len();
    let mut tmp = Vec::with_capacity(16);
    if closed && m >= 3 {
        let mut o1 = Vec::new();
        for k in 0..m {
            let p = (k + m - 1) % m;
            st.join(&mut tmp, v[p], v[k], v[(k + 1) % m], dist[p], dist[k]);
            o1.extend_from_slice(&tmp);
        }
        let mut o2 = Vec::new();
        for k in (0..m).rev() {
            let p = (k + m - 1) % m;
            st.join(&mut tmp, v[(k + 1) % m], v[k], v[p], dist[k], dist[p]);
            o2.extend_from_slice(&tmp);
        }
        return vec![o1, o2];
    }
    if m < 2 {
        return Vec::new();
    }
    // an open polyline (a closed one of two vertices is stroked as open)
    let dist = &dist[..m - 1];
    let mut o = Vec::new();
    for k in 0..2 * m - 2 {
        st.part(&mut tmp, &v, dist, k);
        o.extend_from_slice(&tmp);
    }
    vec![o]
}

/// Passes of pch at symbol size s px and line width lw px (lw <= 0: no
/// stroke passes), for one point centred at the origin.
fn shape_template(pch: i32, s: f64, lw: f64, dot: f64) -> Option<ShapeTemplate> {
    let prims = pch_prims(pch, s, dot)?;
    let st = Stroker {
        width: lw / 2.0,
        width_eps: lw / 2.0 / 1024.0,
        line_join: 1,
        cap: 1,
        inner_miter_limit: 1.01,
        approx_scale: 1.0,
    };
    let mut passes = Vec::new();
    for (prim, fill, stroked) in prims {
        let stroked = stroked && lw > 0.0;
        let (path, closed, rect) = match prim {
            ShapePrim::Rect(x0, y0, x1, y1) => {
                (vec![(x0, y0), (x0, y1), (x1, y1), (x1, y0)], true, true)
            }
            ShapePrim::Circle(r) => {
                let (r, nv) = ragg_circle(r);
                (regular_polygon(0.0, 0.0, r, nv), true, false)
            }
            ShapePrim::Poly(v) => (v, true, false),
            ShapePrim::Line(a, b) => (vec![a, b], false, false),
        };
        if let Some(role) = fill {
            passes.push(ShapePass {
                contours: vec![path.clone()],
                role,
                stroke: false,
                snap: rect,
                prim_stroked: stroked,
            });
        }
        if stroked {
            passes.push(ShapePass {
                contours: agg_stroke_contours(&st, &path, closed),
                role: 0,
                stroke: true,
                snap: false,
                prim_stroked: true,
            });
        }
    }
    let mut ext: f64 = 0.0;
    for p in &passes {
        for c in &p.contours {
            for &(u, v) in c {
                ext = ext.max(u.abs()).max(v.abs());
            }
        }
    }
    if !ext.is_finite() {
        return None;
    }
    Some(ShapeTemplate {
        passes,
        reach: ext.ceil() as i64 + 2,
    })
}

/// Cell accumulator for one point at a time, as InkCells but for one
/// thread (no atomics): a box of w x h pixels.
struct PointCells {
    w: i32,
    h: i32,
    cover: Vec<std::cell::Cell<i32>>,
    area: Vec<std::cell::Cell<i32>>,
    lo: Vec<std::cell::Cell<i32>>,
    hi: Vec<std::cell::Cell<i32>>,
}

impl PointCells {
    fn new(w: usize, h: usize) -> PointCells {
        use std::cell::Cell;
        let n = (w + 1) * h;
        PointCells {
            w: w as i32,
            h: h as i32,
            cover: (0..n).map(|_| Cell::new(0)).collect(),
            area: (0..n).map(|_| Cell::new(0)).collect(),
            lo: (0..h).map(|_| Cell::new(i32::MAX)).collect(),
            hi: (0..h).map(|_| Cell::new(-1)).collect(),
        }
    }
}

impl CellSink for PointCells {
    #[inline]
    fn add_cell(&self, x: i32, y: i32, cover: i32, area: i32) {
        if y >= 0 && y < self.h && x < self.w {
            let col = if x < 0 { 0 } else { x + 1 };
            let k = (y * (self.w + 1) + col) as usize;
            self.cover[k].set(self.cover[k].get() + cover);
            self.area[k].set(self.area[k].get() + area);
            let (lo, hi) = (&self.lo[y as usize], &self.hi[y as usize]);
            lo.set(lo.get().min(col));
            hi.set(hi.get().max(col));
        }
    }
}

/// Pixels around the centre pixel a point of symbol size s and line width
/// lw can touch (an upper bound of every shape's template reach).
fn shape_reach_bound(s: f64, lw: f64, dot: f64) -> i64 {
    (0.6 * s.max(0.0) + lw.max(0.0) + dot.max(0.5) + 1.0).ceil() as i64 + 2
}

/// Geometry of every pass of the shapes of pch 0 to 25 and 46 (".") for
/// tests: list of passes (empty list for an unknown pch), each list(role,
/// stroke, contours = list of offsets from the centre in device pixels, v
/// down, as c(u, v) of each contour's vertices).
/// @noRd
#[extendr]
fn shape_template_raw(pch: i32, s: f64, lw: f64, dot: f64) -> Robj {
    let t = match shape_template(pch, s, lw, dot) {
        Some(t) => t,
        None => return List::from_values(Vec::<Robj>::new()).into_robj(),
    };
    let passes: Vec<Robj> = t
        .passes
        .iter()
        .map(|p| {
            let cs: Vec<Robj> = p
                .contours
                .iter()
                .map(|c| {
                    let mut v: Vec<f64> = c.iter().map(|q| q.0).collect();
                    v.extend(c.iter().map(|q| q.1));
                    v.into_robj()
                })
                .collect();
            list!(
                role = p.role as i32,
                stroke = p.stroke,
                contours = List::from_values(cs)
            )
            .into_robj()
        })
        .collect();
    List::from_values(passes).into_robj()
}

/// Draws the points of one panel with per-row shape, size, line width,
/// colour, fill and alpha, as ragg draws them (see pch_prims()), and
/// returns the row-major nativeRaster (w x h ints, top row first). Per-row
/// vectors (empty = the constant after it): shp (pch 0 to 25 or 46; others
/// and NA not drawn) / shape0; fs, the symbol size in device pixels
/// (font size, as grid passes it) / fs0; lw, the line width in device
/// pixels / lw0; cid and fid, 1-based colour and fill entries of pal
/// (4 straight RGBA values 0-1 per entry, NaN = missing colour) / cid0,
/// fid0 (a missing colour: the row is not drawn, as geom_point() removes
/// it; a missing fill: no fill); alpha (replaces the alpha of colour and fill after rounding to 8
/// bits, as ggplot2::alpha(); NaN keeps it). dot: half size of "." in
/// pixels. Passes are composited source-over in data order per pixel, in
/// floating point (ragg rounds to 8 bits after every pass). Rows are split
/// into bands drawn in parallel; each band draws its points in data order.
/// @noRd
#[extendr]
fn stamp_shapes_raw(
    x: &[f64],
    y: &[f64],
    panel: &[i32],
    which_panel: i32,
    map: &[f64],
    w: i32,
    h: i32,
    origin: &[f64],
    shp: &[i32],
    shape0: i32,
    fs: &[f64],
    fs0: f64,
    lw: &[f64],
    lw0: f64,
    cid: &[i32],
    cid0: i32,
    fid: &[i32],
    fid0: i32,
    pal: &[f64],
    alpha: &[f64],
    dot: f64,
    parallel: bool,
) -> Robj {
    let n = x.len();
    let bad = |v: usize| v != 0 && v != n;
    if y.len() != n
        || bad(panel.len())
        || bad(shp.len())
        || bad(fs.len())
        || bad(lw.len())
        || bad(cid.len())
        || bad(fid.len())
        || bad(alpha.len())
    {
        throw_r_error("length mismatch");
    }
    if pal.len() % 4 != 0 || origin.len() != 2 {
        throw_r_error("bad palette or origin");
    }
    let dm = DevMap::from_slice(map);
    let (w, h) = (w.max(0) as usize, h.max(0) as usize);
    if w == 0 || h == 0 {
        return Vec::<i32>::new().into_robj();
    }
    let npal = pal.len() / 4;
    let cols: Vec<[f32; 4]> = (0..npal)
        .map(|l| {
            [
                pal[4 * l] as f32,
                pal[4 * l + 1] as f32,
                pal[4 * l + 2] as f32,
                pal[4 * l + 3] as f32,
            ]
        })
        .collect();
    let gf = |v: &[f64], c: f64, i: usize| if v.is_empty() { c } else { v[i] };
    let gi = |v: &[i32], c: i32, i: usize| if v.is_empty() { c } else { v[i] };
    // panel clip box in device subpixels (as path_ink_core())
    let (ox, oy) = (origin[0].round(), origin[1].round());
    let clip = InkClip {
        x1: agg_iround((dm.el + ox) * INK_SCALE as f64),
        y1: agg_iround((dm.et + oy) * INK_SCALE as f64),
        x2: agg_iround((dm.er + ox) * INK_SCALE as f64),
        y2: agg_iround((dm.eb + oy) * INK_SCALE as f64),
        ox: 0,
        oy: 0,
    };
    let reach_of = |i: usize| -> Option<i64> {
        let (s, l) = (gf(fs, fs0, i), gf(lw, lw0, i));
        if !s.is_finite() || !l.is_finite() {
            return None;
        }
        Some(shape_reach_bound(s, l, dot))
    };
    let use_par = parallel && n > (1 << 12);
    let nthreads = if use_par {
        with_pool(rayon::current_num_threads).max(1)
    } else {
        1
    };
    let nbands = (nthreads * 4).min(h).max(1);
    let band_rows = h.div_ceil(nbands);
    let nbands = h.div_ceil(band_rows);
    let bucket = |lo: usize, hi: usize| -> Vec<Vec<u32>> {
        let mut b: Vec<Vec<u32>> = vec![Vec::new(); nbands];
        for i in lo..hi {
            if !in_panel(panel, which_panel, i) {
                continue;
            }
            let reach = match reach_of(i) {
                Some(k) => k,
                None => continue,
            };
            if let Some((u, v)) = dm.map(x[i], y[i]) {
                let (iu, iv) = (u.floor() as i64, v.floor() as i64);
                if iu + reach < 0
                    || iu - reach >= w as i64
                    || iv + reach < 0
                    || iv - reach >= h as i64
                {
                    continue;
                }
                let r0 = (iv - reach).max(0) as usize / band_rows;
                let r1 = ((iv + reach).min(h as i64 - 1)) as usize / band_rows;
                for bb in b.iter_mut().take(r1 + 1).skip(r0) {
                    bb.push(i as u32);
                }
            }
        }
        b
    };
    let lists: Vec<Vec<u32>> = if use_par {
        let chunk = n.div_ceil(nthreads * 4).max(1 << 12);
        let starts: Vec<usize> = (0..n).step_by(chunk).collect();
        let parts: Vec<Vec<Vec<u32>>> = with_pool(|| {
            starts
                .par_iter()
                .map(|&s| bucket(s, (s + chunk).min(n)))
                .collect()
        });
        (0..nbands)
            .map(|bi| {
                let mut v = Vec::with_capacity(parts.iter().map(|p| p[bi].len()).sum());
                for p in parts.iter() {
                    v.extend_from_slice(&p[bi]);
                }
                v
            })
            .collect()
    } else {
        bucket(0, n)
    };
    let colour_of = |id: i32, i: usize| -> Option<[f32; 4]> {
        if id < 1 || id as usize > npal {
            return None;
        }
        let mut c = cols[id as usize - 1];
        if c[3].is_nan() || c[0].is_nan() {
            return None;
        }
        if !alpha.is_empty() && !alpha[i].is_nan() {
            // ggplot2::alpha() (farver): 8-bit alpha, ties to even
            c[3] = ((alpha[i].clamp(0.0, 1.0) * 255.0).round_ties_even() / 255.0) as f32;
        }
        if c[3] <= 0.0 {
            None
        } else {
            Some(c)
        }
    };
    let draw_band = |bi: usize, rows: &mut [f32]| {
        let row0 = (bi * band_rows) as i64;
        let row1 = row0 + (rows.len() / (4 * w)) as i64;
        let mut templates: std::collections::HashMap<(i32, u64, u64), std::rc::Rc<ShapeTemplate>> =
            std::collections::HashMap::new();
        // the template of the previous row (most rows share one)
        let mut last: Option<((i32, u64, u64), std::rc::Rc<ShapeTemplate>)> = None;
        let mut cellbufs: std::collections::HashMap<usize, PointCells> =
            std::collections::HashMap::new();
        let mut pts: Vec<(f64, f64)> = Vec::new();
        for &iu32 in lists[bi].iter() {
            let i = iu32 as usize;
            let pch = gi(shp, shape0, i);
            let (s, l) = (gf(fs, fs0, i), gf(lw, lw0, i));
            // a missing colour removes the row (geom_point() drops rows with
            // a missing colour, also when the shape has a fill)
            let ci = gi(cid, cid0, i);
            if ci < 1 || ci as usize > npal || cols[ci as usize - 1][0].is_nan() {
                continue;
            }
            let col = colour_of(ci, i);
            let fill = colour_of(gi(fid, fid0, i), i);
            if col.is_none() && fill.is_none() {
                continue;
            }
            let (u, v) = match dm.map(x[i], y[i]) {
                Some(p) => p,
                None => continue,
            };
            let key = (pch, s.to_bits(), l.max(0.0).to_bits());
            if last.as_ref().map(|(k, _)| *k) != Some(key) {
                if !templates.contains_key(&key) {
                    if templates.len() >= 4096 {
                        templates.clear();
                    }
                    match shape_template(pch, s, l, dot) {
                        Some(t) => {
                            templates.insert(key, std::rc::Rc::new(t));
                        }
                        None => continue,
                    }
                }
                last = Some((key, templates[&key].clone()));
            }
            let t = &last.as_ref().unwrap().1;
            let k = t.reach;
            let side = (2 * k + 1) as usize;
            let cells = cellbufs
                .entry(side)
                .or_insert_with(|| PointCells::new(side, side));
            // centre in device pixels; the cell box's top-left device pixel
            let (cu, cv) = (u + ox, v + oy);
            let (bx, by) = (cu.floor() as i64 - k, cv.floor() as i64 - k);
            let cb = InkClip {
                ox: (bx as i32) * INK_SCALE,
                oy: (by as i32) * INK_SCALE,
                ..clip
            };
            let stroke_vis = col.is_some() && l > 0.0;
            for p in &t.passes {
                let c = match if p.role == 0 { col } else { fill } {
                    Some(c) => c,
                    None => continue,
                };
                let snap = p.snap && !(p.prim_stroked && stroke_vis);
                {
                    let mut cur = CellCursor {
                        cells,
                        x: i32::MIN,
                        y: i32::MIN,
                        cover: 0,
                        area: 0,
                    };
                    for ct in &p.contours {
                        pts.clear();
                        if snap {
                            pts.extend(
                                ct.iter()
                                    .map(|&(du, dv)| ((cu + du).round(), (cv + dv).round())),
                            );
                        } else {
                            pts.extend(ct.iter().map(|&(du, dv)| (cu + du, cv + dv)));
                        }
                        let m = pts.len();
                        for e in 0..m {
                            ink_edge(&mut cur, &cb, pts[e], pts[(e + 1) % m]);
                        }
                    }
                    cur.flush();
                }
                // sweep the cell box: coverage per pixel, composited into the
                // band's rows; every cell is cleared
                let wp = side + 1;
                for j in 0..side {
                    let lo = cells.lo[j].replace(i32::MAX);
                    let hi = cells.hi[j].replace(-1);
                    if lo > hi {
                        continue;
                    }
                    let rr = by + j as i64 - oy as i64; // raster row
                    let inside = rr >= row0 && rr < row1;
                    let base = j * wp;
                    let mut cover: i32 = 0;
                    let mut colx = lo as usize;
                    while colx < wp {
                        let kk = base + colx;
                        let cvv = cells.cover[kk].replace(0);
                        let ar = cells.area[kk].replace(0);
                        cover = cover.wrapping_add(cvv);
                        if colx > 0 && inside {
                            let rc = bx + colx as i64 - 1 - ox as i64; // raster column
                            if rc >= 0 && rc < w as i64 {
                                let a = agg_alpha((cover << (INK_SHIFT + 1)).wrapping_sub(ar));
                                if a > 0 {
                                    let o = c[3] * (a as f32 / 255.0);
                                    let q = 4 * ((rr - row0) as usize * w + rc as usize);
                                    let px = &mut rows[q..q + 4];
                                    let t1 = 1.0 - o;
                                    px[0] = px[0] * t1 + c[0] * o;
                                    px[1] = px[1] * t1 + c[1] * o;
                                    px[2] = px[2] * t1 + c[2] * o;
                                    px[3] = px[3] * t1 + o;
                                }
                            }
                        }
                        colx += 1;
                        if colx as i32 > hi && cover == 0 {
                            break;
                        }
                    }
                }
            }
        }
    };
    let mut buf = vec![0f32; 4 * w * h];
    let chunk_len = band_rows * w * 4;
    if use_par {
        with_pool(|| {
            buf.par_chunks_mut(chunk_len)
                .enumerate()
                .for_each(|(bi, rows)| draw_band(bi, rows))
        });
    } else {
        for (bi, rows) in buf.chunks_mut(chunk_len).enumerate() {
            draw_band(bi, rows);
        }
    }
    let to8 = |v: f32| -> u32 { (v * 255.0).round().clamp(0.0, 255.0) as u32 };
    let out: Vec<i32> = buf
        .chunks(4)
        .map(|p| {
            let a8 = to8(p[3]);
            if a8 == 0 {
                0
            } else {
                let inv = 1.0 / p[3];
                let v = (to8(p[0] * inv)
                    | (to8(p[1] * inv) << 8)
                    | (to8(p[2] * inv) << 16)
                    | (a8 << 24)) as i32;
                // black at alpha 128 packs to INT_MIN (NA in R): red 1 instead
                if v == i32::MIN {
                    v | 1
                } else {
                    v
                }
            }
        })
        .collect();
    out.into_robj()
}

/// Packed nativeRaster ints for colour strings "#RRGGBB" / "#RRGGBBAA"
/// (NA string -> 0, transparent). Other strings (colour names) give NA, for
/// the caller to convert with col2rgb().
/// @noRd
#[extendr]
fn hex_colours_native_raw(x: Strings) -> Robj {
    let hexv = |b: u8| -> Option<u32> {
        match b {
            b'0'..=b'9' => Some((b - b'0') as u32),
            b'a'..=b'f' => Some((b - b'a' + 10) as u32),
            b'A'..=b'F' => Some((b - b'A' + 10) as u32),
            _ => None,
        }
    };
    let byte = |s: &[u8], k: usize| -> Option<u32> { Some(hexv(s[k])? * 16 + hexv(s[k + 1])?) };
    let out: Vec<Option<i32>> = x
        .iter()
        .map(|s| {
            if s.is_na() {
                return Some(0);
            }
            let b: &str = s.as_ref();
            let b = b.as_bytes();
            if b.first() != Some(&b'#') || (b.len() != 7 && b.len() != 9) {
                return None;
            }
            let r = byte(b, 1)?;
            let g = byte(b, 3)?;
            let bl = byte(b, 5)?;
            let a = if b.len() == 9 { byte(b, 7)? } else { 255 };
            Some((r | (g << 8) | (bl << 16) | (a << 24)) as i32)
        })
        .collect();
    out.into_robj()
}

extendr_module! {
    mod ggfast;
    fn bin_value_raw;
    fn point_footprint_raw;
    fn point_raster_raw;
    fn stamp_points_raw;
    fn shape_template_raw;
    fn stamp_shapes_raw;
    fn hex_colours_native_raw;
    fn m4_indices_raw;
    fn bin2d_raw;
    fn bin2d_par_raw;
    fn m4_grouped_raw;
    fn range2d_grouped_raw;
    fn bin2d_grouped_raw;
    fn counts_to_native_raw;
    fn blend_native_raw;
    fn bin2d_grouped_var_raw;
    fn set_threads_raw;
    fn pool_threads_raw;
    fn code_levels_raw;
    fn chr_group_ids_raw;
    fn bin2d_levels_var_raw;
    fn extrema_grouped_raw;
    fn stack_extrema_raw;
    fn path_reduce_raw;
    fn path_ink_raw;
    fn line_ink_raw;
    fn rect_ink_raw;
    fn segment_ink_raw;
    fn rug_ink_raw;
    fn stack_runs_raw;
    fn line_travel_raw;
    fn line_na_removed_raw;
    fn ink_complete_raw;
    fn bins_prep_raw;
    fn count_prep_raw;
    fn boxplot_stats_raw;
    fn summary_stats_raw;
    fn slot_values_raw;
    fn bin1d_raw;
    fn bin2d_cells_raw;
    fn hexbin_raw;
    fn density_sums_raw;
    fn density_moments_raw;
    fn density_bindist_raw;
    fn kde2d_raw;
}
