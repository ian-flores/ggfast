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
                let p = Arc::new(
                    rayon::ThreadPoolBuilder::new()
                        .num_threads(n)
                        .build()
                        .expect("failed to build thread pool"),
                );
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
    let s = x.as_slice();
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

extendr_module! {
    mod ggfast;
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
}
