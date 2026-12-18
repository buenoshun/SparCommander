# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part4.ps1
# ECO3 - Appends Part 2 of src\math_rf.rs (CutOff MHz, Expand, Sweep, Deembed, Delta-L, Passivity, Causality, Localization Check <= Nyq, TDR, PDN Z, SKEW+EIPS, ERL)

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 4/8 (math_rf.rs part 2) ===" -ForegroundColor Cyan

$mathPath = (Resolve-Path (Join-Path $ProjectDir "src\math_rf.rs")).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$mathPart2 = @'
pub fn cutoff_inductive_mhz(ds: &SParamDataset, cutoff_mhz: f64, pdn_shunt_mode: bool) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Cut-off requires a matrix S-parameter dataset.".into());
    }
    let cut_hz = cutoff_mhz * 1e6;
    let idx0 = ds.freqs_hz.iter().rposition(|&f| f <= cut_hz)
        .ok_or_else(|| "Cutoff frequency is below the lowest frequency sample in dataset.".to_string())?;
    let f0 = ds.freqs_hz[idx0].max(1.0);
    let n = ds.num_ports;
    let mut mats = ds.matrices.clone();

    if pdn_shunt_mode && n == 2 {
        let s21_0 = mats[idx0][2];
        let denom = (Complex64::new(1.0, 0.0) - s21_0).norm_sqr().max(1e-18);
        let z_0 = (ds.z0 * 0.5) * (s21_0 * (Complex64::new(1.0, 0.0) - s21_0).conj()) / denom;
        let r0 = z_0.re.max(1e-5);
        let l_eff = if z_0.im > 0.0 { z_0.im / (2.0 * PI * f0) } else { (z_0.norm() / (2.0 * PI * f0)).max(1e-13) };
        let phase_offset = z_0.arg() - (Complex64::new(r0, 2.0 * PI * f0 * l_eff)).arg();

        for k in (idx0 + 1)..ds.freqs_hz.len() {
            let f = ds.freqs_hz[k];
            let z_raw = Complex64::new(r0, 2.0 * PI * f * l_eff);
            let blend = ((f - f0) / f0).min(1.0);
            let z = z_raw * Complex64::from_polar(1.0, phase_offset * (1.0 - blend))
                * ((z_0.norm() / z_raw.norm()).powf(1.0 - blend));
            let s21 = (2.0 * z) / (2.0 * z + Complex64::new(ds.z0, 0.0));
            let s11 = Complex64::new(-ds.z0, 0.0) / (2.0 * z + Complex64::new(ds.z0, 0.0));
            mats[k][0] = s11; mats[k][1] = s21; mats[k][2] = s21; mats[k][3] = s11;
        }
    } else {
        for r in 0..n {
            for c in 0..n {
                let t = r * n + c;
                let s0 = mats[idx0][t];
                let mag0 = s0.norm().max(1e-12);
                let arg0 = s0.arg();
                let dphi_df = if idx0 > 0 {
                    let mut d = mats[idx0][t].arg() - mats[idx0 - 1][t].arg();
                    while d > PI { d -= 2.0 * PI; }
                    while d < -PI { d += 2.0 * PI; }
                    d / (ds.freqs_hz[idx0] - ds.freqs_hz[idx0 - 1]).max(1.0)
                } else { 0.0 };
                for k in (idx0 + 1)..ds.freqs_hz.len() {
                    let f = ds.freqs_hz[k];
                    let ratio = f / f0;
                    let new_mag = if r != c && mag0 < 0.7 {
                        let z_eq = mag0 / (1.0 - mag0).max(1e-6);
                        let z_f = z_eq * ratio;
                        (z_f / (1.0 + z_f)).min(0.999)
                    } else { (mag0 / ratio).min(0.999) };
                    mats[k][t] = Complex64::from_polar(new_mag, arg0 + dphi_df * (f - f0));
                }
            }
        }
    }
    Ok(SParamDataset::new_matrix(
        format!("{} [CutOff>{:.2}M]", ds.name, cutoff_mhz), None, ds.kind.clone(), n, ds.z0, ds.freqs_hz.clone(), mats, ds.labels.clone(), true,
    ))
}

pub fn detect_freq_grid_description(freqs_hz: &[f64]) -> (bool, f64, String) {
    let m = freqs_hz.len();
    if m < 3 {
        let step = if m == 2 { (freqs_hz[1] - freqs_hz[0]).max(1.0) } else { 1e7 };
        return (false, step, format!("Linear ({:.4} GHz/step)", step / 1e9));
    }
    let mut diffs = Vec::with_capacity(m - 1);
    let mut ratios = Vec::with_capacity(m - 1);
    for i in 0..(m - 1) {
        let d = freqs_hz[i + 1] - freqs_hz[i];
        if d > 0.0 { diffs.push(d); }
        if freqs_hz[i] > 0.0 && freqs_hz[i + 1] > freqs_hz[i] {
            ratios.push((freqs_hz[i + 1] / freqs_hz[i]).ln());
        }
    }
    let cv = |vals: &[f64]| -> f64 {
        if vals.len() < 2 { return 999.0; }
        let mean = vals.iter().sum::<f64>() / vals.len() as f64;
        if mean.abs() < 1e-18 { return 999.0; }
        (vals.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / vals.len() as f64).sqrt() / mean.abs()
    };
    if freqs_hz[0] > 0.0 && ratios.len() == m - 1 && cv(&ratios) < cv(&diffs) * 0.65 {
        let tail = ratios.len().saturating_sub(10);
        let ratio = (ratios[tail..].iter().sum::<f64>() / (ratios.len() - tail) as f64).exp().max(1.0001);
        (true, ratio, format!("Logarithmic ({:.4}x/step)", ratio))
    } else {
        let tail = diffs.len().saturating_sub(10);
        let step = (diffs[tail..].iter().sum::<f64>() / (diffs.len() - tail).max(1) as f64).max(1.0);
        (false, step, format!("Linear ({:.5} GHz/step)", step / 1e9))
    }
}

pub fn expand_range(ds: &SParamDataset, new_max_ghz: f64) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Expand requires a matrix S-parameter dataset.".into());
    }
    let old_max_hz = *ds.freqs_hz.last().ok_or("Empty frequency list.")?;
    let new_max_hz = new_max_ghz * 1e9;
    if new_max_hz <= old_max_hz { return Err("Target max frequency must exceed current dataset max frequency.".into()); }
    let (is_log, param, desc) = detect_freq_grid_description(&ds.freqs_hz);
    let n = ds.num_ports;
    let m_old = ds.freqs_hz.len();
    let fit_start = (m_old as f64 * 0.65) as usize;
    let fit_slice = &ds.freqs_hz[fit_start.min(m_old.saturating_sub(4))..];

    let mut freqs_hz = ds.freqs_hz.clone();
    let mut f = old_max_hz;
    let mut added = 0usize;
    loop {
        f = if is_log { f * param } else { f + param };
        if f >= new_max_hz * (1.0 - 1e-9) { freqs_hz.push(new_max_hz); break; }
        freqs_hz.push(f);
        added += 1;
        if added >= 50_000 { freqs_hz.push(new_max_hz); break; }
    }

    let extra_len = freqs_hz.len() - m_old;
    let mut mats = ds.matrices.clone();
    mats.resize(freqs_hz.len(), vec![Complex64::new(0.0, 0.0); n * n]);

    for t in 0..(n * n) {
        let vals_db: Vec<f64> = (0..m_old).map(|k| 20.0 * ds.matrices[k][t].norm().max(1e-15).log10()).collect();
        let fit_db = &vals_db[fit_start.min(m_old.saturating_sub(4))..];
        let basis = |f_ghz: f64| [1.0, f_ghz.max(0.0).sqrt(), f_ghz.max(0.0)];
        let mut ata = vec![vec![0.0; 3]; 3];
        let mut atb = vec![0.0; 3];
        for (&fh, &ydb) in fit_slice.iter().zip(fit_db.iter()) {
            let p = basis(fh / 1e9);
            for i in 0..3 { atb[i] += p[i] * ydb; for j in 0..3 { ata[i][j] += p[i] * p[j]; } }
        }
        let coeffs = solve_linear(ata, atb).unwrap_or_else(|| vec![vals_db[m_old - 1], 0.0, 0.0]);
        let eval_db = |f_hz: f64| -> f64 { let p = basis(f_hz / 1e9); p[0] * coeffs[0] + p[1] * coeffs[1] + p[2] * coeffs[2] };
        let anchor_offset = vals_db[m_old - 1] - eval_db(old_max_hz);

        let last_arg = ds.matrices[m_old - 1][t].arg();
        let dphi_df = if m_old >= 2 {
            let mut d = last_arg - ds.matrices[m_old - 2][t].arg();
            while d > PI { d -= 2.0 * PI; }
            while d < -PI { d += 2.0 * PI; }
            d / (ds.freqs_hz[m_old - 1] - ds.freqs_hz[m_old - 2]).max(1.0)
        } else { 0.0 };

        for k in 0..extra_len {
            let fk = freqs_hz[m_old + k];
            let db_k = (eval_db(fk) + anchor_offset).min(-0.001);
            let mag_k = 10f64.powf(db_k / 20.0).min(0.9999);
            mats[m_old + k][t] = Complex64::from_polar(mag_k, last_arg + dphi_df * (fk - old_max_hz));
        }
    }

    Ok(SParamDataset::new_matrix(
        format!("{} [Expand->{:.1}G {}]", ds.name, new_max_ghz, desc), None, ds.kind.clone(), n, ds.z0, freqs_hz, mats, ds.labels.clone(), true,
    ))
}

pub fn compute_snr(ds: &SParamDataset, il_idx: usize, rl_idx: Option<usize>, next_idxs: &[usize], fext_idxs: &[usize]) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("SNR requires a matrix S-parameter dataset.".into());
    }
    let mut snr_db = Vec::with_capacity(ds.freqs_hz.len());
    for mat in &ds.matrices {
        let to_mv = |idx: usize| -> f64 { 1000.0 * mat[idx].norm().max(1e-15) };
        let il_mv = to_mv(il_idx);
        let mut noise_mv = rl_idx.map(to_mv).unwrap_or(0.0);
        for &idx in next_idxs { noise_mv += to_mv(idx); }
        for &idx in fext_idxs { noise_mv += to_mv(idx); }
        snr_db.push(20.0 * (il_mv / noise_mv.max(1e-12)).max(1e-12).log10());
    }
    Ok(SParamDataset::new_custom(
        format!("{} [SNR]", ds.name), DatasetKind::Snr,
        vec![CustomCurve { name: format!("SNR({}) [dB]", ds.labels[il_idx]), freqs_hz: ds.freqs_hz.clone(), values: snr_db }],
        true,
    ))
}

pub fn generate_sweep(ds: &SParamDataset, group_id: usize) -> Result<Vec<SParamDataset>, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Sweep requires a matrix S-parameter dataset.".into());
    }
    let combos = [
        ("+10% TraceZ (R=0.9Z0), 1.1x IL", 1.10_f64, 0.90_f64),
        ("+10% TraceZ (R=0.9Z0), 0.9x IL", 0.90_f64, 0.90_f64),
        ("-10% TraceZ (R=1.1Z0), 1.1x IL", 1.10_f64, 1.10_f64),
        ("-10% TraceZ (R=1.1Z0), 0.9x IL", 0.90_f64, 1.10_f64),
    ];
    let n = ds.num_ports;
    let mut results = Vec::with_capacity(4);
    for (tag, il_mult, z_scale) in combos {
        let mut mats = ds.matrices.clone();
        for mat in &mut mats {
            for r in 0..n {
                for c in 0..n {
                    if r != c { mat[r * n + c] *= il_mult; }
                }
            }
        }
        let new_z0 = ds.z0 * z_scale;
        let mut out = SParamDataset::new_matrix(
            format!("{} [Sweep {} | R={:.1}]", ds.name, tag, new_z0),
            None, ds.kind.clone(), n, new_z0, ds.freqs_hz.clone(), mats, ds.labels.clone(), true,
        );
        out.sweep_group_id = Some(group_id);
        results.push(out);
    }
    Ok(results)
}

fn mat_sub(a: &[Complex64], b: &[Complex64]) -> Vec<Complex64> { a.iter().zip(b.iter()).map(|(x, y)| *x - *y).collect() }

fn s_block_to_t(s: &[Complex64], left: &[usize], right: &[usize], n: usize) -> Option<Vec<Complex64>> {
    let m = left.len();
    let sub = |rows: &[usize], cols: &[usize]| -> Vec<Complex64> {
        let mut out = vec![Complex64::new(0.0, 0.0); m * m];
        for (ri, &r) in rows.iter().enumerate() {
            for (ci, &c) in cols.iter().enumerate() { out[ri * m + ci] = s[r * n + c]; }
        }
        out
    };
    let sll = sub(left, left); let slr = sub(left, right);
    let srl = sub(right, left); let srr = sub(right, right);
    let srl_inv = mat_inv(&srl, m)?;
    let t12 = mat_mul(&sll, &srl_inv, m);
    let t11 = mat_sub(&slr, &mat_mul(&t12, &srr, m));
    let t21: Vec<Complex64> = mat_mul(&srl_inv, &srr, m).into_iter().map(|v| -v).collect();
    let t22 = srl_inv;

    let mut t = vec![Complex64::new(0.0, 0.0); (2 * m) * (2 * m)];
    for r in 0..m {
        for c in 0..m {
            t[r * (2 * m) + c] = t11[r * m + c];
            t[r * (2 * m) + (m + c)] = t12[r * m + c];
            t[(m + r) * (2 * m) + c] = t21[r * m + c];
            t[(m + r) * (2 * m) + (m + c)] = t22[r * m + c];
        }
    }
    Some(t)
}

fn t_block_to_s(t: &[Complex64], left: &[usize], right: &[usize], n: usize) -> Option<Vec<Complex64>> {
    let m = left.len();
    let mut t11 = vec![Complex64::new(0.0, 0.0); m * m];
    let mut t12 = vec![Complex64::new(0.0, 0.0); m * m];
    let mut t21 = vec![Complex64::new(0.0, 0.0); m * m];
    let mut t22 = vec![Complex64::new(0.0, 0.0); m * m];
    for r in 0..m {
        for c in 0..m {
            t11[r * m + c] = t[r * (2 * m) + c];
            t12[r * m + c] = t[r * (2 * m) + (m + c)];
            t21[r * m + c] = t[(m + r) * (2 * m) + c];
            t22[r * m + c] = t[(m + r) * (2 * m) + (m + c)];
        }
    }
    let srl = mat_inv(&t22, m)?;
    let sll = mat_mul(&t12, &srl, m);
    let slr = mat_sub(&t11, &mat_mul(&sll, &t21, m));
    let srr: Vec<Complex64> = mat_mul(&srl, &t21, m).into_iter().map(|v| -v).collect();

    let mut s = vec![Complex64::new(0.0, 0.0); n * n];
    for (ri, &r) in left.iter().enumerate() {
        for (ci, &c) in left.iter().enumerate() { s[r * n + c] = sll[ri * m + ci]; }
        for (ci, &c) in right.iter().enumerate() { s[r * n + c] = slr[ri * m + ci]; }
    }
    for (ri, &r) in right.iter().enumerate() {
        for (ci, &c) in left.iter().enumerate() { s[r * n + c] = srl[ri * m + ci]; }
        for (ci, &c) in right.iter().enumerate() { s[r * n + c] = srr[ri * m + ci]; }
    }
    Some(s)
}

fn detect_4port_left_right(ds: &SParamDataset, order: ThruPortOrder) -> (Vec<usize>, Vec<usize>) {
    match order {
        ThruPortOrder::Paths12And34 => (vec![0, 2], vec![1, 3]),
        ThruPortOrder::Paths13And24 => (vec![0, 1], vec![2, 3]),
        ThruPortOrder::AutoDetect => {
            if ds.matrices.is_empty() { return (vec![0, 2], vec![1, 3]); }
            let mat = &ds.matrices[ds.matrices.len().min(4) / 2];
            let t12 = mat[1 * 4 + 0].norm() + mat[3 * 4 + 2].norm();
            let t13 = mat[2 * 4 + 0].norm() + mat[3 * 4 + 1].norm();
            if t13 > t12 { (vec![0, 1], vec![2, 3]) } else { (vec![0, 2], vec![1, 3]) }
        }
    }
}

pub fn deembed_basic(dut: &SParamDataset, fix: &SParamDataset, side: DeembedSide, order: ThruPortOrder) -> Result<SParamDataset, String> {
    if dut.kind != DatasetKind::SingleEnded && dut.kind != DatasetKind::MixedMode {
        return Err("DUT must be a matrix S-parameter dataset.".into());
    }
    let n = dut.num_ports;
    if n == 4 && fix.num_ports == 4 {
        let (left, right) = detect_4port_left_right(fix, order);
        let mut out_mats = Vec::with_capacity(dut.freqs_hz.len());
        for (fi, &f_hz) in dut.freqs_hz.iter().enumerate() {
            let mut fix_mat = vec![Complex64::new(0.0, 0.0); 16];
            for idx in 0..16 {
                let series: Vec<Complex64> = fix.matrices.iter().map(|m| m[idx]).collect();
                fix_mat[idx] = interpolate_complex(&fix.freqs_hz, &series, f_hz);
            }
            let t_meas = s_block_to_t(&dut.matrices[fi], &left, &right, 4).ok_or("Singular 4-port DUT thru matrix.")?;
            let t_fix_l = s_block_to_t(&fix_mat, &left, &right, 4).ok_or("Singular 4-port fixture thru matrix.")?;
            let t_fix_r = s_block_to_t(&fix_mat, &right, &left, 4).ok_or("Singular 4-port flipped fixture.")?;
            let t_dut = match side {
                DeembedSide::LeftAndRight => {
                    let tl_inv = mat_inv(&t_fix_l, 4).ok_or("Singular left fixture T-matrix.")?;
                    let tr_inv = mat_inv(&t_fix_r, 4).ok_or("Singular right fixture T-matrix.")?;
                    mat_mul(&mat_mul(&tl_inv, &t_meas, 4), &tr_inv, 4)
                }
                DeembedSide::LeftOnly => mat_mul(&mat_inv(&t_fix_l, 4).ok_or("Singular left.")?, &t_meas, 4),
                DeembedSide::RightOnly => mat_mul(&t_meas, &mat_inv(&t_fix_r, 4).ok_or("Singular right.")?, 4),
            };
            out_mats.push(t_block_to_s(&t_dut, &left, &right, 4).ok_or("Singular de-embedded 4-port T-matrix.")?);
        }
        return Ok(SParamDataset::new_matrix(
            format!("{} [Deembed: {}]", dut.name, fix.name), None, dut.kind.clone(), 4, dut.z0, dut.freqs_hz.clone(), out_mats, dut.labels.clone(), true,
        ));
    }

    if fix.num_ports != 2 { return Err("Basic fixture de-embedding expects a 2-port (.s2p) or 4-port (.s4p) fixture.".into()); }
    let fix_s11: Vec<Complex64> = fix.matrices.iter().map(|m| m[0]).collect();
    let fix_s12: Vec<Complex64> = fix.matrices.iter().map(|m| m[1]).collect();
    let fix_s21: Vec<Complex64> = fix.matrices.iter().map(|m| m[2]).collect();
    let fix_s22: Vec<Complex64> = fix.matrices.iter().map(|m| m[3]).collect();
    let mut out_mats = Vec::with_capacity(dut.freqs_hz.len());

    for (fi, &f_hz) in dut.freqs_hz.iter().enumerate() {
        let fs = [
            interpolate_complex(&fix.freqs_hz, &fix_s11, f_hz),
            interpolate_complex(&fix.freqs_hz, &fix_s12, f_hz),
            interpolate_complex(&fix.freqs_hz, &fix_s21, f_hz),
            interpolate_complex(&fix.freqs_hz, &fix_s22, f_hz),
        ];
        if n == 2 {
            let m = &dut.matrices[fi];
            let t_meas = s_block_to_t(&[m[0], m[1], m[2], m[3]], &[0], &[1], 2).ok_or("Singular DUT S21.")?;
            let t_left = s_block_to_t(&fs, &[0], &[1], 2).ok_or("Singular Fixture S21.")?;
            let t_right = s_block_to_t(&fs, &[1], &[0], 2).ok_or("Singular Fixture S12.")?;
            let t_dut = match side {
                DeembedSide::LeftAndRight => {
                    let tl_inv = mat_inv(&t_left, 2).ok_or("Singular left fixture.")?;
                    let tr_inv = mat_inv(&t_right, 2).ok_or("Singular right fixture.")?;
                    mat_mul(&mat_mul(&tl_inv, &t_meas, 2), &tr_inv, 2)
                }
                DeembedSide::LeftOnly => mat_mul(&mat_inv(&t_left, 2).ok_or("Singular left.")?, &t_meas, 2),
                DeembedSide::RightOnly => mat_mul(&t_meas, &mat_inv(&t_right, 2).ok_or("Singular right.")?, 2),
            };
            out_mats.push(t_block_to_s(&t_dut, &[0], &[1], 2).ok_or("Singular output T.")?);
        } else {
            let s_meas = &dut.matrices[fi];
            let (s11, s12, s21, s22) = (fs[0], fs[1], fs[2], fs[3]);
            if s12.norm() < 1e-12 { return Err("Fixture S12 is near zero.".into()); }
            let mut b_dut = vec![Complex64::new(0.0, 0.0); n * n];
            let mut a_dut = vec![Complex64::new(0.0, 0.0); n * n];
            for r in 0..n {
                for c in 0..n {
                    let diff = s_meas[r * n + c] - if r == c { s11 } else { Complex64::new(0.0, 0.0) };
                    let b_val = diff / s12;
                    b_dut[r * n + c] = b_val;
                    a_dut[r * n + c] = (if r == c { s21 } else { Complex64::new(0.0, 0.0) }) + s22 * b_val;
                }
            }
            let a_inv = mat_inv(&a_dut, n).ok_or("Singular port de-embedding matrix.")?;
            out_mats.push(mat_mul(&b_dut, &a_inv, n));
        }
    }
    Ok(SParamDataset::new_matrix(
        format!("{} [Deembed: {}]", dut.name, fix.name), None, dut.kind.clone(), n, dut.z0, dut.freqs_hz.clone(), out_mats, dut.labels.clone(), true,
    ))
}

fn split_2x_thru_pair(freqs_hz: &[f64], s11_2x: &[Complex64], s21_2x: &[Complex64]) -> (Vec<Complex64>, Vec<Complex64>) {
    let n_fft = (freqs_hz.len() * 4).next_power_of_two().max(512);
    let f_max = *freqs_hz.last().unwrap();
    let df = f_max / (n_fft as f64 / 2.0);
    let mut planner = FftPlanner::<f64>::new();
    let ifft = planner.plan_fft_inverse(n_fft);
    let fft = planner.plan_fft_forward(n_fft);

    let build_herm = |series: &[Complex64]| -> Vec<Complex64> {
        let mut spec = vec![Complex64::new(0.0, 0.0); n_fft];
        let half = n_fft / 2;
        for k in 0..=half {
            let val = interpolate_complex(freqs_hz, series, k as f64 * df);
            spec[k] = val;
            if k > 0 && k < half { spec[n_fft - k] = val.conj(); }
        }
        spec[0] = Complex64::new(spec[0].re, 0.0);
        spec[half] = Complex64::new(spec[half].re, 0.0);
        spec
    };

    let mut td_21 = build_herm(s21_2x);
    ifft.process(&mut td_21);
    let peak_2x = td_21.iter().take(n_fft / 2).enumerate()
        .max_by(|a, b| a.1.norm().partial_cmp(&b.1.norm()).unwrap_or(std::cmp::Ordering::Equal))
        .map(|(i, _)| i).unwrap_or(n_fft / 8);
    let gate_idx = (peak_2x / 2).max(2);

    let mut td_11 = build_herm(s11_2x);
    ifft.process(&mut td_11);
    for (i, v) in td_11.iter_mut().enumerate() {
        *v /= n_fft as f64;
        if i > gate_idx && i < n_fft - gate_idx { *v = Complex64::new(0.0, 0.0); }
    }
    fft.process(&mut td_11);

    let mut s21_1x = Vec::with_capacity(freqs_hz.len());
    let mut s11_1x = Vec::with_capacity(freqs_hz.len());
    let mut prev_arg = s21_2x[0].arg();
    let mut unwrapped = prev_arg;
    for (k, &f) in freqs_hz.iter().enumerate() {
        let a = s21_2x[k].arg();
        let mut d = a - prev_arg;
        while d > PI { d -= 2.0 * PI; }
        while d < -PI { d += 2.0 * PI; }
        unwrapped += d;
        prev_arg = a;
        s21_1x.push(Complex64::from_polar(s21_2x[k].norm().sqrt().min(0.9999), 0.5 * unwrapped));

        let bin = (f / df).clamp(0.0, (n_fft / 2) as f64);
        let b0 = (bin.floor() as usize).min(n_fft / 2);
        let b1 = (b0 + 1).min(n_fft / 2);
        s11_1x.push(td_11[b0] * (1.0 - (bin - b0 as f64)) + td_11[b1] * (bin - b0 as f64));
    }
    (s11_1x, s21_1x)
}

pub fn deembed_2x_thru(dut: &SParamDataset, thru_2x: &SParamDataset, order: ThruPortOrder) -> Result<SParamDataset, String> {
    if thru_2x.num_ports != 2 && thru_2x.num_ports != 4 {
        return Err("2x-Thru file must be 2-port (.s2p) or 4-port (.s4p).".into());
    }
    if thru_2x.freqs_hz.len() < 8 { return Err("2x-Thru file needs at least 8 frequency points.".into()); }

    if thru_2x.num_ports == 4 && dut.num_ports == 4 {
        let (left, right) = detect_4port_left_right(thru_2x, order);
        let s_thru_0: Vec<Complex64> = thru_2x.matrices.iter().map(|m| m[right[0] * 4 + left[0]]).collect();
        let s_thru_1: Vec<Complex64> = thru_2x.matrices.iter().map(|m| m[right[1] * 4 + left[1]]).collect();
        let s_refl_0: Vec<Complex64> = thru_2x.matrices.iter().map(|m| m[left[0] * 4 + left[0]]).collect();
        let s_refl_1: Vec<Complex64> = thru_2x.matrices.iter().map(|m| m[left[1] * 4 + left[1]]).collect();
        if s_thru_0[0].norm() < 0.05 || s_thru_1[0].norm() < 0.05 {
            return Err("Selected 2x-Thru paths have near-zero transmission. Check 1->2/3->4 vs 1->3/2->4 port mapping.".into());
        }
        let (r1x_0, t1x_0) = split_2x_thru_pair(&thru_2x.freqs_hz, &s_refl_0, &s_thru_0);
        let (r1x_1, t1x_1) = split_2x_thru_pair(&thru_2x.freqs_hz, &s_refl_1, &s_thru_1);
        let mut half_mats = Vec::with_capacity(thru_2x.freqs_hz.len());
        for k in 0..thru_2x.freqs_hz.len() {
            let mut m4 = vec![Complex64::new(0.0, 0.0); 16];
            m4[left[0] * 4 + left[0]] = r1x_0[k]; m4[left[1] * 4 + left[1]] = r1x_1[k];
            m4[right[0] * 4 + right[0]] = r1x_0[k] * 0.5; m4[right[1] * 4 + right[1]] = r1x_1[k] * 0.5;
            m4[right[0] * 4 + left[0]] = t1x_0[k]; m4[left[0] * 4 + right[0]] = t1x_0[k];
            m4[right[1] * 4 + left[1]] = t1x_1[k]; m4[left[1] * 4 + right[1]] = t1x_1[k];
            half_mats.push(m4);
        }
        let half_fix = SParamDataset::new_matrix(
            format!("1xHalf({})", thru_2x.name), None, DatasetKind::SingleEnded, 4, thru_2x.z0, thru_2x.freqs_hz.clone(), half_mats, default_se_labels(4), false,
        );
        let mut out = deembed_basic(dut, &half_fix, DeembedSide::LeftAndRight, order)?;
        out.name = format!("{} [2x-Thru Deembed: {}]", dut.name, thru_2x.name);
        return Ok(out);
    }

    let (s11_2x_raw, s21_2x_raw): (Vec<Complex64>, Vec<Complex64>) = if thru_2x.num_ports == 2 {
        (thru_2x.matrices.iter().map(|m| m[0]).collect(), thru_2x.matrices.iter().map(|m| m[2]).collect())
    } else {
        let (left, right) = detect_4port_left_right(thru_2x, order);
        let mm = to_mixed_mode(thru_2x, &[(left[0], left[1]), (right[0], right[1])])?;
        (mm.matrices.iter().map(|m| m[0]).collect(), mm.matrices.iter().map(|m| m[4]).collect())
    };
    let (s11_1x, s21_1x) = split_2x_thru_pair(&thru_2x.freqs_hz, &s11_2x_raw, &s21_2x_raw);
    let mut fix_mats = Vec::with_capacity(thru_2x.freqs_hz.len());
    for k in 0..thru_2x.freqs_hz.len() { fix_mats.push(vec![s11_1x[k], s21_1x[k], s21_1x[k], s11_1x[k] * 0.5]); }
    let half_fix = SParamDataset::new_matrix(
        format!("1xHalf({})", thru_2x.name), None, DatasetKind::SingleEnded, 2, thru_2x.z0, thru_2x.freqs_hz.clone(), fix_mats, default_se_labels(2), false,
    );
    let mut out = deembed_basic(dut, &half_fix, DeembedSide::LeftAndRight, order)?;
    out.name = format!("{} [2x-Thru Deembed: {}]", dut.name, thru_2x.name);
    Ok(out)
}

pub struct DeltaLResult {
    pub db_per_inch: f64,
    pub summary_text: String,
    pub fa_dataset: SParamDataset,
}

fn extract_sdd21_db(ds: &SParamDataset, lane: Option<&DiffLanePorts>, fallback_term: usize) -> (Vec<f64>, String) {
    if ds.kind == DatasetKind::MixedMode && ds.num_ports >= 4 {
        let idx = 1 * ds.num_ports + 0;
        return (ds.matrices.iter().map(|mat| 20.0 * mat[idx].norm().max(1e-15).log10()).collect(), ds.labels[idx].clone());
    }
    if ds.kind == DatasetKind::SingleEnded && ds.num_ports >= 4 {
        if let Some(l) = lane {
            let n = ds.num_ports;
            let vals: Vec<f64> = ds.matrices.iter().map(|mat| {
                let sdd = 0.5 * (mat[l.rx_p * n + l.tx_p] - mat[l.rx_p * n + l.tx_n] - mat[l.rx_n * n + l.tx_p] + mat[l.rx_n * n + l.tx_n]);
                20.0 * sdd.norm().max(1e-15).log10()
            }).collect();
            return (vals, format!("SDD21(p{}+/p{}- => p{}+/p{}-)", l.tx_p + 1, l.tx_n + 1, l.rx_p + 1, l.rx_n + 1));
        }
    }
    let tid = fallback_term.min(ds.labels.len().saturating_sub(1));
    (ds.matrices.iter().map(|mat| 20.0 * mat[tid].norm().max(1e-15).log10()).collect(), ds.labels[tid].clone())
}

pub fn compute_delta_l(
    long_ds: &SParamDataset,
    short_ds: &SParamDataset,
    use_differential: bool,
    lane: Option<&DiffLanePorts>,
    term_idx_long: usize,
    term_idx_short: usize,
    len_long_in: f64,
    len_short_in: f64,
    nyq_ghz: f64,
    formula: FaFormula,
) -> Result<DeltaLResult, String> {
    let dl = len_long_in - len_short_in;
    if dl.abs() < 1e-6 { return Err("Long trace length and Short trace length must differ.".into()); }
    let (long_db, tag_l) = if use_differential {
        extract_sdd21_db(long_ds, lane, term_idx_long)
    } else {
        (long_ds.matrices.iter().map(|m| 20.0 * m[term_idx_long].norm().max(1e-15).log10()).collect(), long_ds.labels[term_idx_long].clone())
    };
    let (short_db, _tag_s) = if use_differential {
        extract_sdd21_db(short_ds, lane, term_idx_short)
    } else {
        (short_ds.matrices.iter().map(|m| 20.0 * m[term_idx_short].norm().max(1e-15).log10()).collect(), short_ds.labels[term_idx_short].clone())
    };

    let fa_long = fitted_attenuation_db(&long_ds.freqs_hz, &long_db, formula);
    let fa_short = fitted_attenuation_db(&short_ds.freqs_hz, &short_db, formula);
    let nyq_hz = nyq_ghz * 1e9;
    let fa_long_nyq = interpolate_real(&long_ds.freqs_hz, &fa_long, nyq_hz).ok_or("Nyquist outside Long trace range.")?;
    let fa_short_nyq = interpolate_real(&short_ds.freqs_hz, &fa_short, nyq_hz).ok_or("Nyquist outside Short trace range.")?;

    let db_per_inch = ((-fa_long_nyq) - (-fa_short_nyq)) / dl;
    let summary_text = format!(
        "Delta-L [{}]: {:.4} dB/in @ {:.3} GHz (FA_long={:.2}dB, FA_short={:.2}dB)",
        tag_l, db_per_inch, nyq_ghz, fa_long_nyq, fa_short_nyq
    );
    let fa_dataset = SParamDataset::new_custom(
        format!("Delta-L FA ({:.3} dB/in @ {:.1}G)", db_per_inch, nyq_ghz),
        DatasetKind::Derived,
        vec![
            CustomCurve { name: format!("FA_Long ({:.2}\")", len_long_in), freqs_hz: long_ds.freqs_hz.clone(), values: fa_long },
            CustomCurve { name: format!("FA_Short ({:.2}\")", len_short_in), freqs_hz: short_ds.freqs_hz.clone(), values: fa_short },
        ],
        true,
    );
    Ok(DeltaLResult { db_per_inch, summary_text, fa_dataset })
}

pub struct PassivityReport { pub summary: String }

fn spectral_norm(mat: &[Complex64], n: usize) -> f64 {
    let mut a = vec![Complex64::new(0.0, 0.0); n * n];
    for i in 0..n {
        for j in 0..n {
            let mut sum = Complex64::new(0.0, 0.0);
            for k in 0..n { sum += mat[k * n + i].conj() * mat[k * n + j]; }
            a[i * n + j] = sum;
        }
    }
    let mut v: Vec<Complex64> = (0..n).map(|i| Complex64::new(1.0 / ((i + 1) as f64), 0.1 * (i as f64))).collect();
    let norm0 = v.iter().map(|c| c.norm_sqr()).sum::<f64>().sqrt().max(1e-12);
    for x in &mut v { *x /= norm0; }
    let mut lambda = 0.0;
    for _ in 0..20 {
        let mut w = vec![Complex64::new(0.0, 0.0); n];
        for i in 0..n {
            let mut s = Complex64::new(0.0, 0.0);
            for j in 0..n { s += a[i * n + j] * v[j]; }
            w[i] = s;
        }
        let nrm = w.iter().map(|c| c.norm_sqr()).sum::<f64>().sqrt();
        if nrm < 1e-18 { return 0.0; }
        lambda = nrm;
        for i in 0..n { v[i] = w[i] / nrm; }
    }
    lambda.sqrt()
}

pub fn check_passivity(ds: &SParamDataset, tol: f64) -> Result<PassivityReport, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Passivity check requires a matrix S-parameter dataset.".into());
    }
    let n = ds.num_ports;
    let mut max_sigma = 0.0_f64;
    let mut max_freq = 0.0_f64;
    let mut first_fail: Option<(usize, f64)> = None;
    for (fi, mat) in ds.matrices.iter().enumerate() {
        let s = spectral_norm(mat, n);
        let f_ghz = ds.freqs_hz[fi] / 1e9;
        if s > max_sigma { max_sigma = s; max_freq = f_ghz; }
        if s > 1.0 + tol && first_fail.is_none() { first_fail = Some((fi, s)); }
    }
    let summary = match first_fail {
        None => format!("PASSIVE up to {:.3} GHz (max sigma={:.5} @ {:.3} GHz)", ds.freqs_hz.last().unwrap_or(&0.0) / 1e9, max_sigma, max_freq),
        Some((idx, s_fail)) => {
            let up_to = if idx > 0 { ds.freqs_hz[idx - 1] / 1e9 } else { 0.0 };
            format!("PASSIVE up to {:.3} GHz (viol sigma={:.4} @ {:.3} GHz)", up_to, s_fail, ds.freqs_hz[idx] / 1e9)
        }
    };
    Ok(PassivityReport { summary })
}

pub struct CausalityReport { pub summary: String }

pub fn check_causality(ds: &SParamDataset, term_idx: usize) -> Result<CausalityReport, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Causality check requires a matrix S-parameter dataset.".into());
    }
    let m = ds.freqs_hz.len();
    if m < 16 { return Err("At least 16 frequency points are required for causality analysis.".into()); }
    let series = ds.complex_series(term_idx);
    let f_max = *ds.freqs_hz.last().unwrap();
    let n_fft = (m * 4).next_power_of_two().max(512);
    let df = f_max / (n_fft as f64 / 2.0);
    let mut spec = vec![Complex64::new(0.0, 0.0); n_fft];
    let half = n_fft / 2;
    for k in 0..=half {
        let val = interpolate_complex(&ds.freqs_hz, &series, k as f64 * df);
        let taper = if k > (half as f64 * 0.95) as usize {
            0.5 * (1.0 - (PI * ((half - k) as f64 / ((half as f64 * 0.05).max(1.0)))).cos())
        } else { 1.0 };
        let v = val * taper;
        spec[k] = v;
        if k > 0 && k < half { spec[n_fft - k] = v.conj(); }
    }
    spec[0] = Complex64::new(spec[0].re, 0.0);
    spec[half] = Complex64::new(spec[half].re, 0.0);
    let mut planner = FftPlanner::<f64>::new();
    planner.plan_fft_inverse(n_fft).process(&mut spec);

    let causal_e: f64 = spec[0..half].iter().map(|c| c.norm_sqr()).sum();
    let anticausal_e: f64 = spec[(half + 8)..(n_fft - 4)].iter().map(|c| c.norm_sqr()).sum();
    let precursor_ratio = (anticausal_e / (causal_e + anticausal_e).max(1e-24)).sqrt();

    let n_grid = 256usize;
    let mut re_u = Vec::with_capacity(n_grid);
    let mut im_u = Vec::with_capacity(n_grid);
    let mut f_u = Vec::with_capacity(n_grid);
    for k in 0..n_grid {
        let f = (k as f64 + 0.5) / (n_grid as f64) * f_max;
        let v = interpolate_complex(&ds.freqs_hz, &series, f);
        f_u.push(f); re_u.push(v.re); im_u.push(v.im);
    }
    let mut local_err = Vec::with_capacity(n_grid);
    for i in 0..n_grid {
        let mut sum = 0.0;
        for j in 0..n_grid {
            if i != j {
                sum += (re_u[j] - re_u[i]) * (2.0 * f_u[i] / (f_u[j] * f_u[j] - f_u[i] * f_u[i])) * (f_max / n_grid as f64);
            }
        }
        let im_kk = -(1.0 / PI) * sum;
        local_err.push((im_u[i] - im_kk).abs() / Complex64::new(re_u[i], im_u[i]).norm().max(0.05));
    }
    let interior = &local_err[8..(n_grid - 16)];
    let kk_rms_error = (interior.iter().map(|e| e * e).sum::<f64>() / interior.len().max(1) as f64).sqrt();
    let mut causal_up_to_ghz = f_max / 1e9;
    let mut consec = 0usize;
    for i in 8..(n_grid - 12) {
        if local_err[i] > 0.28 { consec += 1; if consec >= 4 { causal_up_to_ghz = f_u[i - 3] / 1e9; break; } } else { consec = 0; }
    }
    let is_causal = precursor_ratio < 0.08 && causal_up_to_ghz >= (f_max / 1e9) * 0.85;
    let summary = if is_causal {
        format!("CAUSAL ({}) up to {:.3} GHz (precursor={:.2}%, KK={:.3})", ds.labels[term_idx], causal_up_to_ghz, precursor_ratio * 100.0, kk_rms_error)
    } else {
        format!("CAUSAL ({}) up to {:.3} GHz [WARN: precursor={:.2}%, KK={:.3}]", ds.labels[term_idx], causal_up_to_ghz, precursor_ratio * 100.0, kk_rms_error)
    };
    Ok(CausalityReport { summary })
}

pub struct LocalizationReport {
    pub summary: String,
    pub leak_curve: Option<SParamDataset>,
}

/// Localization check on the selected victim diffpair: worst-case up to Nyquist, 5-grade rating
pub fn check_localization(
    ds: &SParamDataset,
    lane: Option<&DiffLanePorts>,
    victim_label: &str,
    structure: LocalizationStructure,
    nyq_ghz: f64,
    include_curve: bool,
) -> Result<LocalizationReport, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("Localization check requires a matrix S-parameter dataset.".into());
    }
    let n = ds.num_ports;
    let m = ds.freqs_hz.len();
    if m == 0 { return Err("Dataset has no frequency points.".into()); }
    let nyq_hz = nyq_ghz * 1e9;

    // Victim excitation: total exiting port power fraction P_ports(f)
    let mut p_leak_raw = Vec::with_capacity(m);
    let mut il_db_series = Vec::with_capacity(m);
    let mut refl_pow_series = Vec::with_capacity(m);

    for mat in &ds.matrices {
        let mut p_ports = 0.0_f64;
        if ds.kind == DatasetKind::MixedMode && n >= 4 {
            let mm_pair = 0usize; // D1 excitation
            for r in 0..n { p_ports += mat[r * n + mm_pair].norm_sqr(); }
            let sdd21 = mat[1 * n + 0];
            let sdd11 = mat[0];
            il_db_series.push(20.0 * sdd21.norm().max(1e-15).log10());
            refl_pow_series.push(sdd11.norm_sqr());
        } else if let Some(l) = lane {
            if n >= 4 {
                for r in 0..n {
                    let b_r = (mat[r * n + l.tx_p] - mat[r * n + l.tx_n]) / 2.0_f64.sqrt();
                    p_ports += b_r.norm_sqr();
                }
                let sdd21 = 0.5 * (mat[l.rx_p * n + l.tx_p] - mat[l.rx_p * n + l.tx_n] - mat[l.rx_n * n + l.tx_p] + mat[l.rx_n * n + l.tx_n]);
                let sdd11 = 0.5 * (mat[l.tx_p * n + l.tx_p] - mat[l.tx_p * n + l.tx_n] - mat[l.tx_n * n + l.tx_p] + mat[l.tx_n * n + l.tx_n]);
                il_db_series.push(20.0 * sdd21.norm().max(1e-15).log10());
                refl_pow_series.push(sdd11.norm_sqr());
            } else {
                for r in 0..n { p_ports += mat[r * n + 0].norm_sqr(); }
                let s21 = if n >= 2 { mat[1 * n + 0] } else { Complex64::new(0.0, 0.0) };
                il_db_series.push(20.0 * s21.norm().max(1e-15).log10());
                refl_pow_series.push(mat[0].norm_sqr());
            }
        } else {
            for r in 0..n { p_ports += mat[r * n + 0].norm_sqr(); }
            let s21 = if n >= 2 { mat[1 * n + 0] } else { Complex64::new(0.0, 0.0) };
            il_db_series.push(20.0 * s21.norm().max(1e-15).log10());
            refl_pow_series.push(mat[0].norm_sqr());
        }
        p_leak_raw.push((1.0 - p_ports) * 100.0);
    }

    let fa_db = fitted_attenuation_db(&ds.freqs_hz, &il_db_series, FaFormula::SkinDielectric);
    let metric_pct: Vec<f64> = match structure {
        LocalizationStructure::ViaDiscontinuity => p_leak_raw.clone(),
        LocalizationStructure::WholeChannel => {
            (0..m).map(|k| {
                let p_thru_fa = 10f64.powf(fa_db[k] / 10.0).min(1.0);
                let p_fa_leak = (1.0 - (p_thru_fa + refl_pow_series[k]).min(1.0)) * 100.0;
                if p_leak_raw[k] < -0.5 { p_leak_raw[k] } else { (p_leak_raw[k] - p_fa_leak).max(0.0) }
            }).collect()
        }
    };

    // Scan worst-case across [f_min .. f_nyq]
    let mut worst_pos = f64::NEG_INFINITY;
    let mut worst_pos_f_ghz = ds.freqs_hz[0] / 1e9;
    let mut worst_neg = f64::INFINITY;
    let mut worst_neg_f_ghz = ds.freqs_hz[0] / 1e9;

    for (k, &fh) in ds.freqs_hz.iter().enumerate() {
        if fh > nyq_hz * 1.0001 { break; }
        let v = metric_pct[k];
        if v > worst_pos { worst_pos = v; worst_pos_f_ghz = fh / 1e9; }
        if v < worst_neg { worst_neg = v; worst_neg_f_ghz = fh / 1e9; }
    }
    let nyq_val = interpolate_real(&ds.freqs_hz, &metric_pct, nyq_hz)
        .unwrap_or(*metric_pct.last().unwrap_or(&0.0));
    if nyq_val > worst_pos { worst_pos = nyq_val; worst_pos_f_ghz = nyq_ghz; }
    if nyq_val < worst_neg { worst_neg = nyq_val; worst_neg_f_ghz = nyq_ghz; }

    let (worst_val, worst_f, grade, energy_dir) = if worst_neg < -0.5 {
        (worst_neg, worst_neg_f_ghz, "VERY BAD (Non-passive / Energy Received)", "received")
    } else {
        let g = match structure {
            LocalizationStructure::ViaDiscontinuity => {
                if worst_pos < 3.0 { "VERY GOOD" }
                else if worst_pos < 7.0 { "GOOD" }
                else if worst_pos <= 12.0 { "FAIR" }
                else if worst_pos <= 25.0 { "BAD" }
                else { "VERY BAD" }
            }
            LocalizationStructure::WholeChannel => {
                if worst_pos < 2.0 { "VERY GOOD" }
                else if worst_pos < 5.0 { "GOOD" }
                else if worst_pos <= 10.0 { "FAIR" }
                else if worst_pos <= 20.0 { "BAD" }
                else { "VERY BAD" }
            }
        };
        let dir = match structure {
            LocalizationStructure::ViaDiscontinuity => "leaked",
            LocalizationStructure::WholeChannel => "excess",
        };
        (worst_pos, worst_pos_f_ghz, g, dir)
    };

    let mode_str = match structure {
        LocalizationStructure::ViaDiscontinuity => "Via",
        LocalizationStructure::WholeChannel => "Channel",
    };
    let summary = format!(
        "LOCALIZATION ({} <= {:.2}G, {}): worst {:.2}% {} @ {:.2}G (Nyq={:.2}%) -> {}",
        mode_str, nyq_ghz, victim_label, worst_val, energy_dir, worst_f, nyq_val, grade
    );

    let leak_curve = if include_curve {
        Some(SParamDataset::new_custom(
            format!("{} [Localization %]", ds.name),
            DatasetKind::Derived,
            vec![CustomCurve { name: format!("P_{energy_dir}_pct({victim_label})"), freqs_hz: ds.freqs_hz.clone(), values: metric_pct }],
            true,
        ))
    } else { None };

    Ok(LocalizationReport { summary, leak_curve })
}

pub fn compute_tdr_convolution(ds: &SParamDataset, refl_term_idx: usize, rise_time_ps: f64, is_differential: bool) -> Result<(Vec<[f64; 2]>, f64), String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("TDR requires a matrix S-parameter dataset.".into());
    }
    if ds.freqs_hz.len() < 4 { return Err("At least 4 frequency points are required for TDR.".into()); }
    let s_series = ds.complex_series(refl_term_idx);
    let f_max = *ds.freqs_hz.last().unwrap();
    let n_fft = (ds.freqs_hz.len() * 8).next_power_of_two().max(2048);
    let dt = 1.0 / (2.0 * f_max);
    let df = (2.0 * f_max) / n_fft as f64;
    let half = n_fft / 2;
    let sigma = (rise_time_ps.max(1.0) * 1e-12) / 2.563103;
    let mut spec = vec![Complex64::new(0.0, 0.0); n_fft];
    for k in 0..=half {
        let f = k as f64 * df;
        let s_val = interpolate_complex(&ds.freqs_hz, &s_series, f);
        let gauss = (-2.0 * (PI * f * sigma).powi(2)).exp();
        let tukey = if f > 0.92 * f_max { 0.5 * (1.0 + (PI * (f - 0.92 * f_max) / (0.08 * f_max).max(1.0)).cos()) } else { 1.0 };
        let v = s_val * gauss * tukey;
        spec[k] = v;
        if k > 0 && k < half { spec[n_fft - k] = v.conj(); }
    }
    spec[0] = Complex64::new(spec[0].re, 0.0);
    spec[half] = Complex64::new(spec[half].re, 0.0);
    let mut planner = FftPlanner::<f64>::new();
    planner.plan_fft_inverse(n_fft).process(&mut spec);

    let z_ref = if is_differential { 2.0 * ds.z0 } else { ds.z0 };
    let max_samples = (((half as f64 * dt) * 1e9).min(15.0) * 1e-9 / dt) as usize;
    let max_samples = max_samples.min(half);
    let mut rho_step = 0.0_f64;
    let mut pts = Vec::with_capacity(max_samples);
    for i in 0..max_samples {
        rho_step += spec[i].re / (n_fft as f64);
        let rc = rho_step.clamp(-0.98, 0.98);
        pts.push([(i as f64 * dt) * 1e9, (z_ref * (1.0 + rc) / (1.0 - rc)).clamp(1.0, 500.0)]);
    }
    Ok((pts, z_ref))
}

pub fn compute_shunt_pdn_z(ds: &SParamDataset) -> Result<SParamDataset, String> {
    if ds.kind != DatasetKind::SingleEnded || ds.num_ports != 2 {
        return Err("PDN Shunt-Through S-to-Z requires a Single-Ended 2-port (.s2p) dataset.".into());
    }
    let mut z_mag = Vec::with_capacity(ds.freqs_hz.len());
    let mut z_re = Vec::with_capacity(ds.freqs_hz.len());
    let mut z_im = Vec::with_capacity(ds.freqs_hz.len());
    for mat in &ds.matrices {
        let s21 = mat[2];
        let denom = Complex64::new(1.0, 0.0) - s21;
        let z = if denom.norm() > 1e-12 { (ds.z0 * 0.5) * s21 / denom } else { Complex64::new(1e6, 0.0) };
        z_mag.push(z.norm().max(1e-7)); z_re.push(z.re); z_im.push(z.im);
    }
    let curves = vec![
        CustomCurve { name: "|Z_pdn| (Ohms)".into(), freqs_hz: ds.freqs_hz.clone(), values: z_mag },
        CustomCurve { name: "Re(Z_pdn) (Ohms)".into(), freqs_hz: ds.freqs_hz.clone(), values: z_re },
        CustomCurve { name: "Im(Z_pdn) (Ohms)".into(), freqs_hz: ds.freqs_hz.clone(), values: z_im },
    ];
    Ok(SParamDataset::new_custom(format!("{} [PDN Shunt Z]", ds.name), DatasetKind::Impedance, curves, true))
}

fn unwrap_phase(series: &[Complex64]) -> Vec<f64> {
    let mut out = Vec::with_capacity(series.len());
    if series.is_empty() { return out; }
    let mut prev = series[0].arg();
    let mut acc = prev;
    out.push(acc);
    for c in &series[1..] {
        let a = c.arg();
        let mut d = a - prev;
        while d > PI { d -= 2.0 * PI; }
        while d < -PI { d += 2.0 * PI; }
        acc += d; prev = a;
        out.push(acc);
    }
    out
}

pub struct SkewEipsOutput {
    pub curve_pts: Vec<[f64; 2]>,
    pub avg_basic_unwrap_ps: f64,
    pub avg_ieee_skew_ps: f64,
    pub eips_abs_ps: f64,
    pub eips_signed_ps: f64,
    pub mixed_mode_warning: Option<String>,
}

pub fn compute_skew_and_eips(
    ds: &SParamDataset,
    lane: Option<&DiffLanePorts>,
    term_p_idx: usize,
    term_n_idx: usize,
    mode: SkewMode,
    invert_sign: bool,
    baudrate_gbd: f64,
    f_t_ghz: f64,
    f_r_ghz: f64,
) -> Result<SkewEipsOutput, String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("SKEW requires a matrix S-parameter dataset.".into());
    }
    if ds.freqs_hz.len() < 4 { return Err("At least 4 frequency points are required for SKEW / EIPS.".into()); }
    let n = ds.num_ports;
    let sign = if invert_sign { -1.0 } else { 1.0 };

    let mut warning = None;
    let (s2d1_series, s4d1_series, s21_s, s23_s, s41_s, s43_s): (
        Vec<Complex64>, Vec<Complex64>, Vec<Complex64>, Vec<Complex64>, Vec<Complex64>, Vec<Complex64>
    ) = if ds.kind == DatasetKind::MixedMode {
        let m = n / 2;
        if m >= 2 {
            let sdd = ds.complex_series(1 * n + 0);
            let scd = ds.complex_series((m + 1) * n + 0);
            let inv_s2 = 1.0 / 2.0_f64.sqrt();
            let s2d: Vec<Complex64> = sdd.iter().zip(scd.iter()).map(|(&a, &b)| (a + b) * inv_s2).collect();
            let s4d: Vec<Complex64> = sdd.iter().zip(scd.iter()).map(|(&a, &b)| (a - b) * inv_s2).collect();
            let lbl_p = &ds.labels[term_p_idx];
            let lbl_n = &ds.labels[term_n_idx];
            if lbl_p.starts_with("SDD") || lbl_n.starts_with("SCD") {
                warning = Some("Diff-mode already computed: direct SDD/SCD leg skew is invalid; EIPS/IEEE skew below automatically recovers S2d1=(SDD21+SCD21)/sqrt(2) and S4d1=(SDD21-SCD21)/sqrt(2).".into());
            }
            let z = vec![Complex64::new(0.0, 0.0); ds.freqs_hz.len()];
            (s2d, s4d, z.clone(), z.clone(), z.clone(), z)
        } else {
            return Err("Mixed-mode SKEW/EIPS requires at least 4 ports.".into());
        }
    } else if let Some(l) = lane {
        let s21 = ds.complex_series(l.rx_p * n + l.tx_p);
        let s23 = ds.complex_series(l.rx_p * n + l.tx_n);
        let s41 = ds.complex_series(l.rx_n * n + l.tx_p);
        let s43 = ds.complex_series(l.rx_n * n + l.tx_n);
        let inv_s2 = 1.0 / 2.0_f64.sqrt();
        let s2d: Vec<Complex64> = s21.iter().zip(s23.iter()).map(|(&a, &b)| (a - b) * inv_s2).collect();
        let s4d: Vec<Complex64> = s43.iter().zip(s41.iter()).map(|(&a, &b)| (a - b) * inv_s2).collect();
        (s2d, s4d, s21, s23, s41, s43)
    } else {
        let sp = ds.complex_series(term_p_idx);
        let sn = ds.complex_series(term_n_idx);
        let z = vec![Complex64::new(0.0, 0.0); ds.freqs_hz.len()];
        (sp.clone(), sn.clone(), sp, z.clone(), z, sn)
    };

    let phi_p = unwrap_phase(&ds.complex_series(term_p_idx));
    let phi_n = unwrap_phase(&ds.complex_series(term_n_idx));
    let phi_2d1 = unwrap_phase(&s2d1_series);
    let phi_4d1 = unwrap_phase(&s4d1_series);

    let m = ds.freqs_hz.len();
    let mut curve_pts = Vec::with_capacity(m);
    let mut sum_basic = 0.0;
    let mut cnt_basic = 0usize;
    let offset_basic = ((phi_p[0] - phi_n[0]) / (2.0 * PI)).round() * (2.0 * PI);
    let offset_ieee = ((phi_2d1[0] - phi_4d1[0]) / (2.0 * PI)).round() * (2.0 * PI);

    let mut ieee_skew_s = Vec::with_capacity(m);
    for k in 0..m {
        let f = ds.freqs_hz[k];
        if f > 1e3 {
            sum_basic += sign * (-((phi_p[k] - phi_n[k]) - offset_basic) / (2.0 * PI * f)) * 1e12;
            cnt_basic += 1;
            ieee_skew_s.push(sign * (-((phi_2d1[k] - phi_4d1[k]) - offset_ieee) / (2.0 * PI * f)));
        } else {
            ieee_skew_s.push(0.0);
        }

        match mode {
            SkewMode::GroupDelayDiff => {
                let (i0, i1) = if k == 0 { (0, 1) } else if k == m - 1 { (m - 2, m - 1) } else { (k - 1, k + 1) };
                let df = (ds.freqs_hz[i1] - ds.freqs_hz[i0]).max(1.0);
                let gd_p = -(phi_p[i1] - phi_p[i0]) / (2.0 * PI * df);
                let gd_n = -(phi_n[i1] - phi_n[i0]) / (2.0 * PI * df);
                curve_pts.push([f / 1e9, sign * (gd_p - gd_n) * 1e12]);
            }
            SkewMode::IeeePhaseDelay => {
                if f > 1e3 { curve_pts.push([f / 1e9, ieee_skew_s[k] * 1e12]); }
            }
        }
    }

    let fmin = ds.freqs_hz.first().copied().unwrap_or(1e7).max(1e6);
    let fmax = ds.freqs_hz.last().copied().unwrap_or(20e9).max(fmin + 1e6);
    let n_grid = 1024usize;
    let df_u = (fmax - fmin) / (n_grid as f64);
    let mut sk_grid = Vec::with_capacity(n_grid);
    let mut sum_abs_sk = 0.0;
    for i in 0..n_grid {
        let f = fmin + (i as f64 + 0.5) * df_u;
        let sk = interpolate_real(&ds.freqs_hz, &ieee_skew_s, f).unwrap_or(0.0);
        sum_abs_sk += sk.abs();
        sk_grid.push(sk);
    }
    let skew_ave_abs = sum_abs_sk / (n_grid as f64);
    let avg_ieee_skew_ps = (sk_grid.iter().sum::<f64>() / n_grid as f64) * 1e12;

    let baud_hz = (baudrate_gbd.max(0.5)) * 1e9;
    let ft_hz = (f_t_ghz.max(0.5)) * 1e9;
    let fr_hz = (f_r_ghz.max(0.5)) * 1e9;

    let mut wf1 = Vec::with_capacity(n_grid);
    let mut sum_wf1_df = 0.0;
    for i in 0..n_grid {
        let f = fmin + (i as f64 + 0.5) * df_u;
        let sk = sk_grid[i];
        let x = f / baud_hz;
        let sinc = if x.abs() < 1e-8 { 1.0 } else { (PI * x).sin() / (PI * x) };
        let psd = sinc * sinc * (1.0 / (1.0 + (f / ft_hz).powi(4))) * (1.0 / (1.0 + (f / fr_hz).powi(8)));

        let w_factor = if ds.kind == DatasetKind::MixedMode {
            let m_p = n / 2;
            let scd_f = interpolate_complex(&ds.freqs_hz, &ds.complex_series((m_p + 1) * n + 0), f);
            let sdd_f = interpolate_complex(&ds.freqs_hz, &ds.complex_series(1 * n + 0), f);
            let scd0 = scd_f - Complex64::from_polar(sdd_f.norm() * 0.5, sdd_f.arg()) * (Complex64::new(0.0, 2.0 * PI * f * sk).exp() - Complex64::new(1.0, 0.0));
            let scda = scd_f - Complex64::from_polar(sdd_f.norm() * 0.5, sdd_f.arg()) * (Complex64::new(0.0, 2.0 * PI * f * (sk - skew_ave_abs)).exp() - Complex64::new(1.0, 0.0));
            (20.0 * scda.norm().max(1e-12).log10() - 20.0 * scd0.norm().max(1e-12).log10()).abs() * psd
        } else {
            let s21 = interpolate_complex(&ds.freqs_hz, &s21_s, f);
            let s23 = interpolate_complex(&ds.freqs_hz, &s23_s, f);
            let s41 = interpolate_complex(&ds.freqs_hz, &s41_s, f);
            let s43 = interpolate_complex(&ds.freqs_hz, &s43_s, f);
            let ph0 = Complex64::from_polar(1.0, 2.0 * PI * f * sk);
            let pha = Complex64::from_polar(1.0, 2.0 * PI * f * (sk - skew_ave_abs));
            let scd0 = 0.5 * (s21 - s23 + s41 * ph0 - s43 * ph0);
            let scda = 0.5 * (s21 - s23 + s41 * pha - s43 * pha);
            (20.0 * scda.norm().max(1e-12).log10() - 20.0 * scd0.norm().max(1e-12).log10()).abs() * psd
        };
        wf1.push(w_factor);
        sum_wf1_df += w_factor * df_u;
    }

    let mut eips_abs_s = 0.0;
    let mut eips_signed_s = 0.0;
    if sum_wf1_df > 1e-30 {
        for i in 0..n_grid {
            let wf = wf1[i] / sum_wf1_df;
            eips_abs_s += wf * sk_grid[i].abs() * df_u;
            eips_signed_s += wf * sk_grid[i] * df_u;
        }
    }

    Ok(SkewEipsOutput {
        curve_pts,
        avg_basic_unwrap_ps: if cnt_basic > 0 { sum_basic / cnt_basic as f64 } else { 0.0 },
        avg_ieee_skew_ps,
        eips_abs_ps: eips_abs_s * 1e12,
        eips_signed_ps: eips_signed_s * 1e12,
        mixed_mode_warning: warning,
    })
}

pub fn compute_erl(
    ds: &SParamDataset,
    lane: Option<&DiffLanePorts>,
    baud_gbd: f64,
    is_pam4: bool,
    t_fx_ns: f64,
    n_bx_ui: usize,
    der0: f64,
    beta_x_per_ns: f64,
) -> Result<(f64, String), String> {
    if ds.kind != DatasetKind::SingleEnded && ds.kind != DatasetKind::MixedMode {
        return Err("ERL requires a matrix S-parameter dataset.".into());
    }
    if ds.freqs_hz.len() < 16 { return Err("At least 16 frequency points required for ERL.".into()); }
    let n = ds.num_ports;
    let sdd11: Vec<Complex64> = if ds.kind == DatasetKind::MixedMode {
        ds.complex_series(0)
    } else if let Some(l) = lane {
        ds.matrices.iter().map(|m| 0.5 * (m[l.tx_p * n + l.tx_p] - m[l.tx_p * n + l.tx_n] - m[l.tx_n * n + l.tx_p] + m[l.tx_n * n + l.tx_n])).collect()
    } else {
        ds.complex_series(0)
    };

    let f_max = *ds.freqs_hz.last().unwrap();
    let n_fft = (ds.freqs_hz.len() * 8).next_power_of_two().max(4096);
    let dt = 1.0 / (2.0 * f_max);
    let df = (2.0 * f_max) / n_fft as f64;
    let half = n_fft / 2;

    let ui_s = 1.0 / (baud_gbd.max(0.5) * 1e9);
    let f_r = 0.75 * baud_gbd.max(0.5) * 1e9;
    let sigma = (0.25 * ui_s) / 1.68;

    let mut spec = vec![Complex64::new(0.0, 0.0); n_fft];
    for k in 0..=half {
        let f = k as f64 * df;
        let s = interpolate_complex(&ds.freqs_hz, &sdd11, f);
        let h_tx = (-2.0 * (PI * f * sigma).powi(2)).exp();
        let h_rx = 1.0 / (1.0 + (f / f_r).powi(4)).sqrt();
        let sinc_ui = if (f * ui_s).abs() < 1e-8 { 1.0 } else { (PI * f * ui_s).sin() / (PI * f * ui_s) };
        let v = s * h_tx * h_rx * sinc_ui;
        spec[k] = v;
        if k > 0 && k < half { spec[n_fft - k] = v.conj(); }
    }
    spec[0] = Complex64::new(spec[0].re, 0.0);
    spec[half] = Complex64::new(spec[half].re, 0.0);
    let mut planner = FftPlanner::<f64>::new();
    planner.plan_fft_inverse(n_fft).process(&mut spec);

    let mut taps = Vec::with_capacity(n_bx_ui.max(4));
    for k_ui in 0..n_bx_ui.clamp(4, 200) {
        let t_s = (t_fx_ns * 1e-9) + (k_ui as f64 + 0.5) * ui_s;
        let idx = (t_s / dt).round() as usize;
        if idx >= half { break; }
        let ptdr = spec[idx].re / (n_fft as f64);
        let g_loss = (beta_x_per_ns * (t_s * 1e9 - t_fx_ns).max(0.0)).exp().min(4.0);
        taps.push((ptdr * g_loss).abs());
    }
    if taps.is_empty() { return Err("Insufficient frequency span / time duration for ERL window.".into()); }

    let levels: &[f64] = if is_pam4 { &[-1.0, -1.0 / 3.0, 1.0 / 3.0, 1.0] } else { &[-1.0, 1.0] };
    let p_lvl = 1.0 / (levels.len() as f64);
    let max_sum: f64 = taps.iter().sum::<f64>().max(1e-6);
    let n_bins = 2001usize;
    let dv = (2.0 * max_sum) / ((n_bins - 1) as f64);
    let mid = (n_bins - 1) / 2;
    let mut pdf = vec![0.0_f64; n_bins];
    pdf[mid] = 1.0;

    for &h in &taps {
        if h < 1e-6 * max_sum { continue; }
        let mut next_pdf = vec![0.0_f64; n_bins];
        for &lv in levels {
            let shift = ((lv * h) / dv).round() as isize;
            for b in 0..n_bins {
                if pdf[b] > 0.0 {
                    let nb = (b as isize + shift).clamp(0, (n_bins - 1) as isize) as usize;
                    next_pdf[nb] += pdf[b] * p_lvl;
                }
            }
        }
        pdf = next_pdf;
    }

    let mut cdf_tail = 0.0;
    let mut r_eff = max_sum;
    for dist in (0..=mid).rev() {
        cdf_tail += pdf[mid + dist] + if dist > 0 { pdf[mid - dist] } else { 0.0 };
        if cdf_tail >= der0 { r_eff = (dist as f64) * dv; break; }
    }
    let erl_db = -20.0 * r_eff.max(1e-9).log10();
    let msg = format!("ERL = {:.2} dB (R_eff={:.4}, DER0={:.0e}, {:.2} GBd)", erl_db, r_eff, der0, baud_gbd);
    Ok((erl_db, msg))
}
'@
[IO.File]::AppendAllText($mathPath, $mathPart2 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 4/8 complete (math_rf.rs finished)." -ForegroundColor Green
