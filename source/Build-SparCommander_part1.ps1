# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part1.ps1
# ECO3 - Creates project directory, MIT LICENSE, Cargo.toml, and src\touchstone.rs

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 1/8 ===" -ForegroundColor Cyan

$srcDir = Join-Path $ProjectDir "src"
New-Item -ItemType Directory -Force -Path $srcDir | Out-Null
$projRoot = (Resolve-Path $ProjectDir).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$licenseTxt = @'
MIT License

Copyright (c) 2026 Istvan Nagy

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
'@
[IO.File]::WriteAllText((Join-Path $projRoot "LICENSE"), $licenseTxt + [Environment]::NewLine, $utf8NoBom)

$cargoToml = @'
# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.

[package]
name = "SparCommander"
version = "1.0.0"
edition = "2021"
license = "MIT"

[dependencies]
eframe = "0.33.3"
egui = "0.33.3"
egui_plot = "0.34.1"
rfd = "0.15"
num-complex = "0.4"
rustfft = "6.2"
winreg = "0.52"
'@
[IO.File]::WriteAllText((Join-Path $projRoot "Cargo.toml"), $cargoToml + [Environment]::NewLine, $utf8NoBom)

$touchstoneRs = @'
// Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.

use num_complex::Complex64;
use std::fs;
use std::io::Write;
use std::path::Path;

#[derive(Clone, Debug, PartialEq)]
pub enum DatasetKind {
    SingleEnded,
    MixedMode,
    Derived,
    Impedance,
    Snr,
}

#[derive(Clone, Debug)]
pub struct CustomCurve {
    pub name: String,
    pub freqs_hz: Vec<f64>,
    pub values: Vec<f64>,
}

#[derive(Clone, Debug)]
pub struct SParamDataset {
    pub name: String,
    pub file_path: Option<String>,
    pub kind: DatasetKind,
    pub num_ports: usize,
    pub z0: f64,
    pub per_port_z0: Vec<f64>,
    pub freqs_hz: Vec<f64>,
    pub matrices: Vec<Vec<Complex64>>,
    pub labels: Vec<String>,
    pub custom_curves: Vec<CustomCurve>,
    pub visible: Vec<bool>,
    pub sweep_group_id: Option<usize>,
}

impl SParamDataset {
    pub fn new_matrix(
        name: String,
        file_path: Option<String>,
        kind: DatasetKind,
        num_ports: usize,
        z0: f64,
        freqs_hz: Vec<f64>,
        matrices: Vec<Vec<Complex64>>,
        labels: Vec<String>,
        enable_first_only: bool,
    ) -> Self {
        let n_terms = labels.len();
        let mut visible = vec![false; n_terms];
        if enable_first_only && !visible.is_empty() {
            visible[0] = true;
        }
        Self {
            name,
            file_path,
            kind,
            num_ports,
            z0,
            per_port_z0: vec![z0; num_ports],
            freqs_hz,
            matrices,
            labels,
            custom_curves: Vec::new(),
            visible,
            sweep_group_id: None,
        }
    }

    pub fn new_custom(name: String, kind: DatasetKind, curves: Vec<CustomCurve>, enable_first_only: bool) -> Self {
        let labels: Vec<String> = curves.iter().map(|c| c.name.clone()).collect();
        let mut visible = vec![false; curves.len()];
        if enable_first_only && !visible.is_empty() {
            visible[0] = true;
        }
        let freqs_hz = curves.first().map(|c| c.freqs_hz.clone()).unwrap_or_default();
        Self {
            name,
            file_path: None,
            kind,
            num_ports: 0,
            z0: 50.0,
            per_port_z0: Vec::new(),
            freqs_hz,
            matrices: Vec::new(),
            labels,
            custom_curves: curves,
            visible,
            sweep_group_id: None,
        }
    }

    pub fn curve_count(&self) -> usize {
        match self.kind {
            DatasetKind::SingleEnded | DatasetKind::MixedMode => self.labels.len().min(self.visible.len()),
            _ => self.custom_curves.len().min(self.visible.len()),
        }
    }

    pub fn curve_xy_for_display(&self, curve_idx: usize) -> Vec<[f64; 2]> {
        match self.kind {
            DatasetKind::SingleEnded | DatasetKind::MixedMode => {
                let mut pts = Vec::with_capacity(self.freqs_hz.len());
                for (fi, f_hz) in self.freqs_hz.iter().enumerate() {
                    if let Some(mat) = self.matrices.get(fi) {
                        if let Some(&c) = mat.get(curve_idx) {
                            let mag = c.norm().max(1e-15);
                            let db = 20.0 * mag.log10();
                            pts.push([*f_hz / 1e9, db]);
                        }
                    }
                }
                pts
            }
            _ => {
                if let Some(c) = self.custom_curves.get(curve_idx) {
                    c.freqs_hz.iter().zip(c.values.iter()).map(|(&f_hz, &v)| [f_hz / 1e9, v]).collect()
                } else {
                    Vec::new()
                }
            }
        }
    }

    pub fn value_at_freq_ghz(&self, curve_idx: usize, freq_ghz: f64) -> Option<f64> {
        let target_hz = freq_ghz * 1e9;
        match self.kind {
            DatasetKind::SingleEnded | DatasetKind::MixedMode => {
                if self.freqs_hz.is_empty() { return None; }
                let vals_db: Vec<f64> = self
                    .matrices
                    .iter()
                    .map(|m| 20.0 * m.get(curve_idx).map(|c| c.norm()).unwrap_or(1e-15).max(1e-15).log10())
                    .collect();
                interpolate_real(&self.freqs_hz, &vals_db, target_hz)
            }
            _ => {
                let c = self.custom_curves.get(curve_idx)?;
                interpolate_real(&c.freqs_hz, &c.values, target_hz)
            }
        }
    }

    pub fn complex_series(&self, term_idx: usize) -> Vec<Complex64> {
        self.matrices.iter().map(|m| m.get(term_idx).copied().unwrap_or_default()).collect()
    }
}

pub fn format_impedance_ohms(z: f64) -> String {
    let az = z.abs();
    if az >= 1.0 {
        format!("{:.4} Ohm", z)
    } else if az >= 1e-4 {
        format!("{:.6} milli Ohm", z * 1e3)
    } else if az >= 1e-9 {
        format!("{:.4} micro Ohm", z * 1e6)
    } else {
        format!("{:.3e} Ohm", z)
    }
}

pub fn format_freq_ghz(f_ghz: f64) -> String {
    let af = f_ghz.abs();
    if af >= 1.0 {
        format!("{:.3} GHz", f_ghz)
    } else if af >= 1e-3 {
        format!("{:.3} MHz", f_ghz * 1e3)
    } else if af >= 1e-6 {
        format!("{:.3} kHz", f_ghz * 1e6)
    } else {
        format!("{:.3} Hz", f_ghz * 1e9)
    }
}

pub fn interpolate_real(xs: &[f64], ys: &[f64], x: f64) -> Option<f64> {
    if xs.is_empty() || ys.is_empty() || xs.len() != ys.len() { return None; }
    if x < xs[0] - 1e-6 * xs[0].abs().max(1.0) || x > xs[xs.len() - 1] + 1e-6 * xs[xs.len() - 1].abs().max(1.0) {
        return None;
    }
    if x <= xs[0] { return Some(ys[0]); }
    if x >= xs[xs.len() - 1] { return Some(ys[ys.len() - 1]); }
    let idx = xs.partition_point(|&v| v < x);
    if idx == 0 { return Some(ys[0]); }
    let x0 = xs[idx - 1];
    let x1 = xs[idx];
    let t = if (x1 - x0).abs() > 1e-30 { (x - x0) / (x1 - x0) } else { 0.0 };
    Some(ys[idx - 1] + t * (ys[idx] - ys[idx - 1]))
}

pub fn interpolate_complex(freqs_hz: &[f64], vals: &[Complex64], target_hz: f64) -> Complex64 {
    if freqs_hz.is_empty() || vals.is_empty() { return Complex64::new(0.0, 0.0); }
    if target_hz <= freqs_hz[0] { return vals[0]; }
    if target_hz >= freqs_hz[freqs_hz.len() - 1] { return vals[vals.len() - 1]; }
    let idx = freqs_hz.partition_point(|&f| f < target_hz);
    if idx == 0 { return vals[0]; }
    let f0 = freqs_hz[idx - 1];
    let f1 = freqs_hz[idx];
    let t = if (f1 - f0).abs() > 1e-30 { (target_hz - f0) / (f1 - f0) } else { 0.0 };
    vals[idx - 1] * (1.0 - t) + vals[idx] * t
}

pub fn default_se_labels(n: usize) -> Vec<String> {
    let mut labels = Vec::with_capacity(n * n);
    for r in 0..n {
        for c in 0..n {
            labels.push(format!("S({},{})", r + 1, c + 1));
        }
    }
    labels
}

#[derive(Clone, Copy, PartialEq)]
enum DataFormat { Ri, Ma, Db }

#[derive(Clone, Copy, PartialEq)]
enum MatrixFormat { Full, Lower, Upper }

fn infer_ports_from_ext(path: &Path) -> Option<usize> {
    let ext = path.extension()?.to_string_lossy().to_ascii_lowercase();
    if ext.starts_with('s') && ext.ends_with('p') && ext.len() >= 3 {
        if let Ok(n) = ext[1..ext.len() - 1].parse::<usize>() {
            if (1..=64).contains(&n) { return Some(n); }
        }
    }
    None
}

fn pair_to_complex(a: f64, b: f64, fmt: DataFormat) -> Complex64 {
    match fmt {
        DataFormat::Ri => Complex64::new(a, b),
        DataFormat::Ma => {
            let rad = b.to_radians();
            Complex64::new(a * rad.cos(), a * rad.sin())
        }
        DataFormat::Db => {
            let mag = 10f64.powf(a / 20.0);
            let rad = b.to_radians();
            Complex64::new(mag * rad.cos(), mag * rad.sin())
        }
    }
}

pub fn parse_touchstone(path: &Path) -> Result<SParamDataset, String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("Failed to read file: {e}"))?;
    let content = raw.trim_start_matches('\u{feff}');

    let mut freq_mult = 1e9_f64;
    let mut data_fmt = DataFormat::Ma;
    let mut z0 = 50.0_f64;
    let mut per_port_z0: Vec<f64> = Vec::new();
    let mut ports_v2: Option<usize> = None;
    let mut n_freqs_v2: Option<usize> = None;
    let mut mat_fmt = MatrixFormat::Full;
    let mut seen_network_data = false;

    let mut numeric_tokens: Vec<f64> = Vec::new();
    let mut line_token_counts: Vec<usize> = Vec::new();

    #[derive(PartialEq)]
    enum V2Section { None, Reference, PortOrder, NetworkData, Other }
    let mut v2_sec = V2Section::None;
    let mut is_v2 = false;

    for raw_line in content.lines() {
        let no_comment = match raw_line.find('!') { Some(pos) => &raw_line[..pos], None => raw_line };
        let line = no_comment.trim();
        if line.is_empty() { continue; }

        if line.starts_with('#') {
            let opts: Vec<String> = line[1..].split_whitespace().map(|s| s.to_ascii_uppercase()).collect();
            let mut i = 0;
            while i < opts.len() {
                match opts[i].as_str() {
                    "HZ" => freq_mult = 1.0,
                    "KHZ" => freq_mult = 1e3,
                    "MHZ" => freq_mult = 1e6,
                    "GHZ" => freq_mult = 1e9,
                    "RI" => data_fmt = DataFormat::Ri,
                    "MA" => data_fmt = DataFormat::Ma,
                    "DB" => data_fmt = DataFormat::Db,
                    "S" | "Y" | "Z" | "G" | "H" => {}
                    "R" => {
                        let mut r_vals = Vec::new();
                        while i + 1 < opts.len() {
                            if let Ok(v) = opts[i + 1].parse::<f64>() { r_vals.push(v); i += 1; } else { break; }
                        }
                        if !r_vals.is_empty() { z0 = r_vals[0]; per_port_z0 = r_vals; }
                    }
                    _ => {}
                }
                i += 1;
            }
            continue;
        }

        if line.starts_with('[') {
            is_v2 = true;
            let lower = line.to_ascii_lowercase();
            if lower.starts_with("[version]") { v2_sec = V2Section::Other; }
            else if lower.starts_with("[number of ports]") {
                if let Ok(p) = lower.trim_start_matches("[number of ports]").trim().parse::<usize>() { ports_v2 = Some(p); }
                v2_sec = V2Section::Other;
            } else if lower.starts_with("[number of frequencies]") {
                if let Ok(nf) = lower.trim_start_matches("[number of frequencies]").trim().parse::<usize>() { n_freqs_v2 = Some(nf); }
                v2_sec = V2Section::Other;
            } else if lower.starts_with("[reference]") {
                v2_sec = V2Section::Reference;
                let rest = line[line.find(']').unwrap_or(0) + 1..].trim();
                for tok in rest.split_whitespace() {
                    if let Ok(v) = tok.parse::<f64>() { per_port_z0.push(v); }
                }
            } else if lower.starts_with("[matrix format]") {
                let rest = lower.trim_start_matches("[matrix format]").trim();
                mat_fmt = if rest.contains("lower") { MatrixFormat::Lower } else if rest.contains("upper") { MatrixFormat::Upper } else { MatrixFormat::Full };
                v2_sec = V2Section::Other;
            } else if lower.starts_with("[network data]") {
                seen_network_data = true; v2_sec = V2Section::NetworkData;
            } else if lower.starts_with("[end]") { break; }
            else if lower.starts_with("[two-port data order]") { v2_sec = V2Section::PortOrder; }
            else { v2_sec = V2Section::Other; }
            continue;
        }

        if is_v2 && !seen_network_data {
            if v2_sec == V2Section::Reference {
                for tok in line.split_whitespace() {
                    if let Ok(v) = tok.parse::<f64>() { per_port_z0.push(v); }
                }
                if !per_port_z0.is_empty() { z0 = per_port_z0[0]; }
            }
            continue;
        }

        let mut count_on_line = 0usize;
        for tok in line.split_whitespace() {
            if let Ok(v) = tok.trim_end_matches(',').parse::<f64>() {
                numeric_tokens.push(v);
                count_on_line += 1;
            }
        }
        if count_on_line > 0 { line_token_counts.push(count_on_line); }
    }

    if numeric_tokens.is_empty() { return Err("No numeric S-parameter data found in file.".into()); }

    let num_ports = if let Some(p) = ports_v2.or_else(|| infer_ports_from_ext(path)) {
        p
    } else if let Some(nf) = n_freqs_v2 {
        let per_f = numeric_tokens.len() / nf.max(1);
        let n = (((per_f.saturating_sub(1)) / 2) as f64).sqrt().round() as usize;
        if (1..=32).contains(&n) && 1 + 2 * n * n == per_f { n } else { return Err("Could not determine port count.".into()); }
    } else if let Some(&first_line_cnt) = line_token_counts.first() {
        (1..=32usize)
            .find(|&cand| first_line_cnt == 1 + 2 * cand * cand && numeric_tokens.len() % first_line_cnt == 0)
            .ok_or_else(|| "Unable to infer port count; use .sNp extension.".to_string())?
    } else {
        return Err("Unable to infer port count.".into());
    };

    if !(1..=32).contains(&num_ports) { return Err(format!("Unsupported port count: {num_ports} (supported 1..32).")); }

    let complex_count_per_freq = match mat_fmt {
        MatrixFormat::Full => num_ports * num_ports,
        MatrixFormat::Lower | MatrixFormat::Upper => num_ports * (num_ports + 1) / 2,
    };
    let tokens_per_freq = 1 + 2 * complex_count_per_freq;
    if numeric_tokens.len() < tokens_per_freq {
        return Err(format!("Insufficient data points for {num_ports}-port Touchstone file."));
    }

    let n_freqs = numeric_tokens.len() / tokens_per_freq;
    let mut pairs: Vec<(f64, Vec<Complex64>)> = Vec::with_capacity(n_freqs);

    for k in 0..n_freqs {
        let base = k * tokens_per_freq;
        let freq_hz = numeric_tokens[base] * freq_mult;
        let mut mat = vec![Complex64::new(0.0, 0.0); num_ports * num_ports];
        match mat_fmt {
            MatrixFormat::Full => {
                if num_ports == 2 {
                    mat[0] = pair_to_complex(numeric_tokens[base + 1], numeric_tokens[base + 2], data_fmt);
                    mat[2] = pair_to_complex(numeric_tokens[base + 3], numeric_tokens[base + 4], data_fmt);
                    mat[1] = pair_to_complex(numeric_tokens[base + 5], numeric_tokens[base + 6], data_fmt);
                    mat[3] = pair_to_complex(numeric_tokens[base + 7], numeric_tokens[base + 8], data_fmt);
                } else {
                    for idx in 0..(num_ports * num_ports) {
                        mat[idx] = pair_to_complex(numeric_tokens[base + 1 + 2 * idx], numeric_tokens[base + 2 + 2 * idx], data_fmt);
                    }
                }
            }
            MatrixFormat::Lower => {
                let mut pos = 0usize;
                for r in 0..num_ports {
                    for c in 0..=r {
                        let val = pair_to_complex(numeric_tokens[base + 1 + 2 * pos], numeric_tokens[base + 2 + 2 * pos], data_fmt);
                        mat[r * num_ports + c] = val; mat[c * num_ports + r] = val; pos += 1;
                    }
                }
            }
            MatrixFormat::Upper => {
                let mut pos = 0usize;
                for r in 0..num_ports {
                    for c in r..num_ports {
                        let val = pair_to_complex(numeric_tokens[base + 1 + 2 * pos], numeric_tokens[base + 2 + 2 * pos], data_fmt);
                        mat[r * num_ports + c] = val; mat[c * num_ports + r] = val; pos += 1;
                    }
                }
            }
        }
        pairs.push((freq_hz, mat));
    }

    pairs.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let freqs_hz: Vec<f64> = pairs.iter().map(|p| p.0).collect();
    let matrices: Vec<Vec<Complex64>> = pairs.into_iter().map(|p| p.1).collect();
    let name = path.file_name().map(|s| s.to_string_lossy().to_string()).unwrap_or_else(|| format!("S{num_ports}P"));

    let mut ds = SParamDataset::new_matrix(
        name, Some(path.to_string_lossy().to_string()), DatasetKind::SingleEnded, num_ports, z0, freqs_hz, matrices, default_se_labels(num_ports), true,
    );
    if per_port_z0.len() == num_ports { ds.per_port_z0 = per_port_z0; }
    Ok(ds)
}

pub fn export_touchstone_qucs(ds: &SParamDataset, path: &Path) -> Result<(), String> {
    if ds.freqs_hz.is_empty() { return Err("Dataset has no frequency points to export.".into()); }
    let mut file = fs::File::create(path).map_err(|e| format!("Failed to create file: {e}"))?;
    writeln!(file, "!\tCreated\tby\tSparCommander\tv1.0\t-\tQUCS\tDB+Deg\texport").map_err(|e| e.to_string())?;
    writeln!(file, "!\tDataset:\t{}", ds.name.replace(' ', "_")).map_err(|e| e.to_string())?;
    writeln!(file, "#\tGHZ\tS\tDB\tR\t{:.6}", ds.z0).map_err(|e| e.to_string())?;

    let to_db_deg = |c: Complex64| -> (f64, f64) { (20.0 * c.norm().max(1e-15).log10(), c.arg().to_degrees()) };

    if ds.kind == DatasetKind::SingleEnded || ds.kind == DatasetKind::MixedMode {
        let n = ds.num_ports;
        for (fi, &f_hz) in ds.freqs_hz.iter().enumerate() {
            let f_ghz = f_hz / 1e9;
            let mat = &ds.matrices[fi];
            if n == 1 {
                let (db, deg) = to_db_deg(mat[0]);
                writeln!(file, "{:.9}\t{:.6}\t{:.6}", f_ghz, db, deg).map_err(|e| e.to_string())?;
            } else if n == 2 {
                let (d11, a11) = to_db_deg(mat[0]);
                let (d21, a21) = to_db_deg(mat[2]);
                let (d12, a12) = to_db_deg(mat[1]);
                let (d22, a22) = to_db_deg(mat[3]);
                writeln!(file, "{:.9}\t{:.6}\t{:.6}\t{:.6}\t{:.6}\t{:.6}\t{:.6}\t{:.6}\t{:.6}", f_ghz, d11, a11, d21, a21, d12, a12, d22, a22).map_err(|e| e.to_string())?;
            } else {
                for r in 0..n {
                    let mut c_idx = 0;
                    while c_idx < n {
                        let chunk_end = (c_idx + 4).min(n);
                        let mut line = if r == 0 && c_idx == 0 { format!("{:.9}", f_ghz) } else { String::new() };
                        for c in c_idx..chunk_end {
                            let (db, deg) = to_db_deg(mat[r * n + c]);
                            if line.is_empty() { line.push_str(&format!("{:.6}\t{:.6}", db, deg)); }
                            else { line.push_str(&format!("\t{:.6}\t{:.6}", db, deg)); }
                        }
                        writeln!(file, "{line}").map_err(|e| e.to_string())?;
                        c_idx = chunk_end;
                    }
                }
            }
        }
    } else {
        for (fi, &f_hz) in ds.freqs_hz.iter().enumerate() {
            let f_ghz = f_hz / 1e9;
            let val = ds.custom_curves.first().and_then(|c| c.values.get(fi).copied()).unwrap_or(0.0);
            let val_db = if ds.kind == DatasetKind::Impedance { 20.0 * val.abs().max(1e-15).log10() } else { val };
            writeln!(file, "{:.9}\t-99.000000\t0.000000\t{:.6}\t0.000000\t{:.6}\t0.000000\t-99.000000\t0.000000", f_ghz, val_db, val_db).map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}
'@
[IO.File]::WriteAllText((Join-Path (Resolve-Path $srcDir).Path "touchstone.rs"), $touchstoneRs + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 1/8 complete (LICENSE, Cargo.toml, touchstone.rs)." -ForegroundColor Green
