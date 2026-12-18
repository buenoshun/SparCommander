# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part3.ps1
# ECO3 - Writes Part 1 of src\math_rf.rs (Renormalization, FA fix + Skin+Diel default, PortMap, Mixed-Mode, Derived, 40-pt smooth, Scale by N)

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 3/8 (math_rf.rs part 1) ===" -ForegroundColor Cyan

$srcDir = (Resolve-Path (Join-Path $ProjectDir "src")).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$mathPart1 = @'
// Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.

use crate::touchstone::{
    default_se_labels, interpolate_complex, interpolate_real, CustomCurve, DatasetKind,
    SParamDataset,
};
use num_complex::Complex64;
use rustfft::FftPlanner;
use std::f64::consts::PI;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FaFormula {
    SkinDielectric,
    PolySqrtAndLinear,
    Poly4Term,
}

impl FaFormula {
    pub fn label(self) -> &'static str {
        match self {
            Self::SkinDielectric => "Skin + Dielectric (a1*sqrt(f) + a2*f) [Default]",
            Self::PolySqrtAndLinear => "IEEE Polynomial (a0 + a1*sqrt(f) + a2*f, DC-Constrained)",
            Self::Poly4Term => "4-Term High-Freq (a0 + a1*sqrt(f) + a2*f + a3*f^2)",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ScaleMode { TransmissionOnly, AllTerms, ShuntImpedance }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum DeembedSide { LeftAndRight, LeftOnly, RightOnly }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ThruPortOrder { AutoDetect, Paths12And34, Paths13And24 }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum PortNumberingMode {
    OddLeftEvenRight,
    BanksLeftRight,
    SequentialPairs,
}

impl PortNumberingMode {
    pub fn all() -> &'static [PortNumberingMode] {
        &[Self::OddLeftEvenRight, Self::BanksLeftRight, Self::SequentialPairs]
    }
    pub fn label(self) -> &'static str {
        match self {
            Self::OddLeftEvenRight => "Zigzag / Odd-Left Even-Right (p1+/p3- => p2+/p4-)",
            Self::BanksLeftRight => "Split Banks (Left 1..N/2 => Right N/2+1..N)",
            Self::SequentialPairs => "Sequential Adjacent (p1+/p2- => p3+/p4-)",
        }
    }
}

#[derive(Clone, Debug)]
pub struct DiffLanePorts {
    pub tx_p: usize,
    pub tx_n: usize,
    pub rx_p: usize,
    pub rx_n: usize,
}

pub fn build_diff_lanes(num_ports: usize, mode: PortNumberingMode) -> Vec<DiffLanePorts> {
    if num_ports < 4 || num_ports % 2 != 0 {
        return Vec::new();
    }
    let n_lanes = num_ports / 4;
    let mut lanes = Vec::with_capacity(n_lanes.max(1));
    match mode {
        PortNumberingMode::OddLeftEvenRight => {
            for k in 0..n_lanes {
                let b = k * 4;
                lanes.push(DiffLanePorts { tx_p: b, tx_n: b + 2, rx_p: b + 1, rx_n: b + 3 });
            }
        }
        PortNumberingMode::BanksLeftRight => {
            let m = num_ports / 2;
            for k in 0..n_lanes {
                let b = k * 2;
                lanes.push(DiffLanePorts { tx_p: b, tx_n: b + 1, rx_p: m + b, rx_n: m + b + 1 });
            }
        }
        PortNumberingMode::SequentialPairs => {
            for k in 0..n_lanes {
                let b = k * 4;
                lanes.push(DiffLanePorts { tx_p: b, tx_n: b + 1, rx_p: b + 2, rx_n: b + 3 });
            }
        }
    }
    lanes
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SkewMode { GroupDelayDiff, IeeePhaseDelay }

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LocalizationStructure { ViaDiscontinuity, WholeChannel }

pub fn mat_mul(a: &[Complex64], b: &[Complex64], n: usize) -> Vec<Complex64> {
    let mut out = vec![Complex64::new(0.0, 0.0); n * n];
    for r in 0..n {
        for c in 0..n {
            let mut sum = Complex64::new(0.0, 0.0);
            for k in 0..n { sum += a[r * n + k] * b[k * n + c]; }
            out[r * n + c] = sum;
        }
    }
    out
}

pub fn mat_inv(mat: &[Complex64], n: usize) -> Option<Vec<Complex64>> {
    let mut a = vec![vec![Complex64::new(0.0, 0.0); 2 * n]; n];
    for r in 0..n {
        for c in 0..n { a[r][c] = mat[r * n + c]; }
        a[r][n + r] = Complex64::new(1.0, 0.0);
    }
    for col in 0..n {
        let mut piv = col;
        let mut max_v = a[col][col].norm();
        for r in (col + 1)..n {
            if a[r][col].norm() > max_v { max_v = a[r][col].norm(); piv = r; }
        }
        if max_v < 1e-15 { return None; }
        a.swap(col, piv);
        let diag = a[col][col];
        for c in 0..(2 * n) { a[col][c] /= diag; }
        for r in 0..n {
            if r != col {
                let factor = a[r][col];
                for c in 0..(2 * n) {
                    let v = factor * a[col][c];
                    a[r][c] -= v;
                }
            }
        }
    }
    let mut inv = vec![Complex64::new(0.0, 0.0); n * n];
    for r in 0..n {
        for c in 0..n { inv[r * n + c] = a[r][n + c]; }
    }
    Some(inv)
}

/// Exact N-port reference impedance renormalization: S' = (S - Gamma*I) * (I - Gamma*S)^(-1)
pub fn renormalize_dataset(ds: &SParamDataset, target_z0: f64) -> SParamDataset {
    if (ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode)
        || (ds.z0 - target_z0).abs() < 1e-6
        || target_z0 <= 0.1
    {
        return ds.clone();
    }
    let n = ds.num_ports;
    let gamma = (target_z0 - ds.z0) / (target_z0 + ds.z0);
    let mut out_mats = Vec::with_capacity(ds.matrices.len());
    for mat in &ds.matrices {
        let mut num = vec![Complex64::new(0.0, 0.0); n * n];
        let mut den = vec![Complex64::new(0.0, 0.0); n * n];
        for r in 0..n {
            for c in 0..n {
                let s = mat[r * n + c];
                let eye = if r == c { 1.0 } else { 0.0 };
                num[r * n + c] = s - Complex64::new(gamma * eye, 0.0);
                den[r * n + c] = Complex64::new(eye, 0.0) - s * gamma;
            }
        }
        if let Some(den_inv) = mat_inv(&den, n) {
            out_mats.push(mat_mul(&num, &den_inv, n));
        } else {
            out_mats.push(mat.clone());
        }
    }
    let mut out = ds.clone();
    out.z0 = target_z0;
    out.matrices = out_mats;
    out
}

fn solve_linear(mut a: Vec<Vec<f64>>, mut b: Vec<f64>) -> Option<Vec<f64>> {
    let n = b.len();
    for col in 0..n {
        let mut piv = col;
        let mut max_v = a[col][col].abs();
        for r in (col + 1)..n {
            if a[r][col].abs() > max_v { max_v = a[r][col].abs(); piv = r; }
        }
        if max_v < 1e-18 { return None; }
        a.swap(col, piv);
        b.swap(col, piv);
        let diag = a[col][col];
        for r in (col + 1)..n {
            let factor = a[r][col] / diag;
            for c in col..n { a[r][c] -= factor * a[col][c]; }
            b[r] -= factor * b[col];
        }
    }
    let mut x = vec![0.0; n];
    for i in (0..n).rev() {
        let mut sum = b[i];
        for c in (i + 1)..n { sum -= a[i][c] * x[c]; }
        x[i] = sum / a[i][i];
    }
    Some(x)
}

fn ols_fit(freqs_hz: &[f64], ys: &[f64], basis: impl Fn(f64) -> Vec<f64>) -> Option<Vec<f64>> {
    let m = basis(1.0).len();
    let mut ata = vec![vec![0.0; m]; m];
    let mut atb = vec![0.0; m];
    for (&f_hz, &y) in freqs_hz.iter().zip(ys.iter()) {
        let phi = basis(f_hz / 1e9);
        for i in 0..m {
            atb[i] += phi[i] * y;
            for j in 0..m { ata[i][j] += phi[i] * phi[j]; }
        }
    }
    solve_linear(ata, atb)
}

pub fn fitted_attenuation_db(freqs_hz: &[f64], il_db: &[f64], formula: FaFormula) -> Vec<f64> {
    if freqs_hz.len() < 4 || freqs_hz.len() != il_db.len() { return il_db.to_vec(); }
    match formula {
        FaFormula::SkinDielectric => {
            let basis = |f: f64| vec![f.max(0.0).sqrt(), f.max(0.0)];
            if let Some(c) = ols_fit(freqs_hz, il_db, basis) {
                freqs_hz.iter().map(|&fh| { let p = basis(fh / 1e9); p[0] * c[0] + p[1] * c[1] }).collect()
            } else { il_db.to_vec() }
        }
        FaFormula::PolySqrtAndLinear => {
            let basis = |f: f64| vec![1.0, f.max(0.0).sqrt(), f.max(0.0)];
            if let Some(c) = ols_fit(freqs_hz, il_db, basis) {
                if (-0.5..=0.0).contains(&c[0]) {
                    return freqs_hz.iter().map(|&fh| { let p = basis(fh / 1e9); c[0] + p[1] * c[1] + p[2] * c[2] }).collect();
                }
                let a0 = c[0].clamp(-0.5, 0.0).min(il_db[0].clamp(-0.5, 0.0));
                let shifted: Vec<f64> = il_db.iter().map(|&y| y - a0).collect();
                let b2 = |f: f64| vec![f.max(0.0).sqrt(), f.max(0.0)];
                if let Some(c2) = ols_fit(freqs_hz, &shifted, b2) {
                    return freqs_hz.iter().map(|&fh| { let p = b2(fh / 1e9); a0 + p[0] * c2[0] + p[1] * c2[1] }).collect();
                }
            }
            il_db.to_vec()
        }
        FaFormula::Poly4Term => {
            let basis = |f: f64| vec![1.0, f.max(0.0).sqrt(), f.max(0.0), f.max(0.0) * f.max(0.0)];
            if let Some(c) = ols_fit(freqs_hz, il_db, basis) {
                let a0 = c[0].clamp(-0.5, 0.0).min(il_db[0].clamp(-0.5, 0.0));
                let shifted: Vec<f64> = il_db.iter().map(|&y| y - a0).collect();
                let b3 = |f: f64| vec![f.max(0.0).sqrt(), f.max(0.0), f.max(0.0) * f.max(0.0)];
                if let Some(c3) = ols_fit(freqs_hz, &shifted, b3) {
                    return freqs_hz.iter().map(|&fh| { let p = b3(fh / 1e9); a0 + p[0] * c3[0] + p[1] * c3[1] + p[2] * c3[2] }).collect();
                }
            }
            il_db.to_vec()
        }
    }
}

pub fn renumber_ports(ds: &SParamDataset, new_to_old_0idx: &[usize]) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Port re-numbering requires a matrix S-parameter dataset.".into());
    }
    let n = ds.num_ports;
    if new_to_old_0idx.len() != n { return Err("Port mapping length does not match port count.".into()); }
    let mut seen = vec![false; n];
    for &old_p in new_to_old_0idx {
        if old_p >= n || seen[old_p] { return Err("Port mapping must be a valid permutation of ports 1..N.".into()); }
        seen[old_p] = true;
    }
    let mut new_mats = Vec::with_capacity(ds.matrices.len());
    for mat in &ds.matrices {
        let mut nm = vec![Complex64::new(0.0, 0.0); n * n];
        for r_new in 0..n {
            for c_new in 0..n { nm[r_new * n + c_new] = mat[new_to_old_0idx[r_new] * n + new_to_old_0idx[c_new]]; }
        }
        new_mats.push(nm);
    }
    Ok(SParamDataset::new_matrix(
        format!("{} [Renumbered]", ds.name), None, ds.kind.clone(), n, ds.z0, ds.freqs_hz.clone(), new_mats, ds.labels.clone(), true,
    ))
}

pub fn to_mixed_mode(ds: &SParamDataset, pairs_0idx: &[(usize, usize)]) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded {
        return Err("Mixed-mode conversion requires a Single-Ended S-parameter dataset.".into());
    }
    let n = ds.num_ports;
    if n < 4 || n % 2 != 0 { return Err(format!("Mixed-mode conversion requires an even port count >= 4 (got {n}).")); }
    let m = n / 2;
    if pairs_0idx.len() != m { return Err("Pair assignment count must equal N/2.".into()); }
    let mut used = vec![false; n];
    for &(p, neg) in pairs_0idx {
        if p >= n || neg >= n || p == neg || used[p] || used[neg] {
            return Err("Each port must appear exactly once in differential pair assignments.".into());
        }
        used[p] = true; used[neg] = true;
    }
    let mut labels = vec![String::new(); n * n];
    for r in 0..n {
        for c in 0..n {
            let r_mode = if r < m { "D" } else { "C" };
            let c_mode = if c < m { "D" } else { "C" };
            labels[r * n + c] = format!("S{}{}{},{}", r_mode, c_mode, (r % m) + 1, (c % m) + 1);
        }
    }
    let mut new_mats = Vec::with_capacity(ds.matrices.len());
    for mat in &ds.matrices {
        let mut mm = vec![Complex64::new(0.0, 0.0); n * n];
        for i in 0..m {
            let (ip, ineg) = pairs_0idx[i];
            for j in 0..m {
                let (jp, jneg) = pairs_0idx[j];
                let spp = mat[ip * n + jp];
                let spn = mat[ip * n + jneg];
                let snp = mat[ineg * n + jp];
                let snn = mat[ineg * n + jneg];
                mm[i * n + j] = 0.5 * (spp - spn - snp + snn);
                mm[i * n + (m + j)] = 0.5 * (spp + spn - snp - snn);
                mm[(m + i) * n + j] = 0.5 * (spp - spn + snp - snn);
                mm[(m + i) * n + (m + j)] = 0.5 * (spp + spn + snp + snn);
            }
        }
        new_mats.push(mm);
    }
    Ok(SParamDataset::new_matrix(
        format!("{} [Mixed-Mode]", ds.name), None, DatasetKind::MixedMode, n, ds.z0, ds.freqs_hz.clone(), new_mats, labels, true,
    ))
}

pub struct DerivedOpts {
    pub victim_rx_idx: usize,
    pub victim_tx_idx: usize,
    pub aggressor_term_idxs: Vec<usize>,
    pub fa_formula: FaFormula,
    pub is_differential: bool,
    pub include_fa: bool,
    pub include_ild: bool,
    pub include_psxt: bool,
    pub include_icr: bool,
}

pub fn compute_derived(ds: &SParamDataset, opts: &DerivedOpts) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Derived S-parameters require a matrix S-parameter dataset.".into());
    }
    let n = ds.num_ports;
    let il_term = opts.victim_rx_idx * n + opts.victim_tx_idx;
    if il_term >= n * n { return Err("Invalid victim RX/TX port index.".into()); }
    let il_label = &ds.labels[il_term];
    let il_db: Vec<f64> = ds.matrices.iter().map(|m| 20.0 * m[il_term].norm().max(1e-15).log10()).collect();
    let fa_db = fitted_attenuation_db(&ds.freqs_hz, &il_db, opts.fa_formula);

    let (fa_tag, ild_tag, psxt_tag, icr_tag) = if opts.is_differential {
        ("FA_DD", "ILDD", "PSXT_DD", "ICR_DD")
    } else {
        ("FA", "ILD", "PSXT", "ICR")
    };

    let mut curves = Vec::new();
    if opts.include_fa {
        curves.push(CustomCurve { name: format!("{fa_tag}({il_label})"), freqs_hz: ds.freqs_hz.clone(), values: fa_db.clone() });
    }
    if opts.include_ild {
        let ild: Vec<f64> = il_db.iter().zip(fa_db.iter()).map(|(a, f)| a - f).collect();
        curves.push(CustomCurve { name: format!("{ild_tag}({il_label})"), freqs_hz: ds.freqs_hz.clone(), values: ild });
    }
    if (opts.include_psxt || opts.include_icr) && !opts.aggressor_term_idxs.is_empty() {
        let mut psxt_db = Vec::with_capacity(ds.freqs_hz.len());
        let mut icr_db = Vec::with_capacity(ds.freqs_hz.len());
        for (fi, mat) in ds.matrices.iter().enumerate() {
            let mut sum_sq = 0.0_f64;
            for &idx in &opts.aggressor_term_idxs {
                if idx < mat.len() { let mag = mat[idx].norm(); sum_sq += mag * mag; }
            }
            let p_db = 10.0 * sum_sq.max(1e-18).log10();
            psxt_db.push(p_db);
            icr_db.push(il_db[fi] - p_db);
        }
        if opts.include_psxt {
            curves.push(CustomCurve { name: format!("{psxt_tag}(P{})", opts.victim_rx_idx + 1), freqs_hz: ds.freqs_hz.clone(), values: psxt_db });
        }
        if opts.include_icr {
            curves.push(CustomCurve { name: format!("{icr_tag}({il_label})"), freqs_hz: ds.freqs_hz.clone(), values: icr_db });
        }
    }
    if curves.is_empty() { return Err("No derived curves selected.".into()); }
    Ok(SParamDataset::new_custom(format!("{} [Derived]", ds.name), DatasetKind::Derived, curves, true))
}

/// 40-sample moving average run twice, padded with low-40 and high-40 sample averages during filter runs only
pub fn smooth_40_x2(ds: &SParamDataset) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Smooth requires a matrix S-parameter dataset.".into());
    }
    let m = ds.freqs_hz.len();
    if m < 3 { return Err("At least 3 frequency points are required for smoothing.".into()); }
    let n_terms = ds.num_ports * ds.num_ports;
    let mut mats = ds.matrices.clone();
    let end_cnt = m.min(40);
    let win = 40usize;
    let pad = 20usize;

    for pass in 0..2 {
        let prev = mats.clone();
        for t in 0..n_terms {
            let mut low_avg = Complex64::new(0.0, 0.0);
            for k in 0..end_cnt { low_avg += prev[k][t]; }
            low_avg /= end_cnt as f64;

            let mut high_avg = Complex64::new(0.0, 0.0);
            for k in (m - end_cnt)..m { high_avg += prev[k][t]; }
            high_avg /= end_cnt as f64;

            let mut ext = Vec::with_capacity(m + 2 * pad);
            for _ in 0..pad { ext.push(low_avg); }
            for k in 0..m { ext.push(prev[k][t]); }
            for _ in 0..pad { ext.push(high_avg); }

            let left_off = if pass == 0 { 19 } else { 20 };
            for k in 0..m {
                let start = k + pad - left_off;
                let mut sum = Complex64::new(0.0, 0.0);
                for j in start..(start + win) { sum += ext[j]; }
                mats[k][t] = sum / (win as f64);
            }
        }
    }

    Ok(SParamDataset::new_matrix(
        format!("{} [Smoothed-40x2]", ds.name), None, ds.kind.clone(), ds.num_ports, ds.z0, ds.freqs_hz.clone(), mats, ds.labels.clone(), true,
    ))
}

/// Linear scaling by N times larger (factor = N) or N times smaller (factor = 1/N)
pub fn scale_by_factor(ds: &SParamDataset, n_val: f64, larger: bool, mode: ScaleMode) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Scale requires a matrix S-parameter dataset.".into());
    }
    if n_val <= 0.0 || !n_val.is_finite() {
        return Err("Scale multiplier N must be a positive finite number.".into());
    }
    let factor = if larger { n_val } else { 1.0 / n_val };
    let n = ds.num_ports;
    let mut mats = ds.matrices.clone();
    for mat in &mut mats {
        if mode == ScaleMode::ShuntImpedance && n == 2 {
            let s21 = mat[2];
            let denom = Complex64::new(1.0, 0.0) - s21;
            if denom.norm() > 1e-12 {
                let z_new = ((ds.z0 * 0.5) * s21 / denom) * factor;
                let s21_new = (2.0 * z_new) / (2.0 * z_new + Complex64::new(ds.z0, 0.0));
                let s11_new = Complex64::new(-ds.z0, 0.0) / (2.0 * z_new + Complex64::new(ds.z0, 0.0));
                mat[0] = s11_new; mat[1] = s21_new; mat[2] = s21_new; mat[3] = s11_new;
            }
        } else {
            for r in 0..n {
                for c in 0..n {
                    if mode == ScaleMode::AllTerms || r != c { mat[r * n + c] *= factor; }
                }
            }
        }
    }
    let tag = if larger { format!("x{:.3}", n_val) } else { format!("/{:.3}", n_val) };
    Ok(SParamDataset::new_matrix(
        format!("{} [Scale {}]", ds.name, tag), None, ds.kind.clone(), n, ds.z0, ds.freqs_hz.clone(), mats, ds.labels.clone(), true,
    ))
}
'@
[IO.File]::WriteAllText((Join-Path $srcDir "math_rf.rs"), $mathPart1 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 3/8 complete (math_rf.rs part 1)." -ForegroundColor Green
