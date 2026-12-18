# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part8.ps1
# ECO3 - Appends show_skew_window, fn main(), spc.ico + MIT build.rs, and builds SparCommander.exe

param(
    [string]$ProjectDir = ".\SparCommander",
    [switch]$Run
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3 + spc.ico) - Part 8/8 (SKEW, Icon & Build) ===" -ForegroundColor Cyan

$projRoot = (Resolve-Path $ProjectDir).Path
$mainPath = (Resolve-Path (Join-Path $projRoot "src\main.rs")).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$iconSrc = Join-Path (Get-Location).Path "spc.ico"
$iconRgbaPath = Join-Path $projRoot "src\icon.rgba"
if (Test-Path $iconSrc) {
    Write-Host "[INFO] Incorporating icon: $iconSrc" -ForegroundColor Yellow
    Copy-Item -Path $iconSrc -Destination (Join-Path $projRoot "spc.ico") -Force
    Add-Type -AssemblyName System.Drawing
    $ico = New-Object System.Drawing.Icon($iconSrc, 64, 64)
    $bmp = $ico.ToBitmap()
    $scaled = New-Object System.Drawing.Bitmap($bmp, 64, 64)
    $rgba = New-Object byte[] (64 * 64 * 4)
    $k = 0
    for ($y = 0; $y -lt 64; $y++) {
        for ($x = 0; $x -lt 64; $x++) {
            $c = $scaled.GetPixel($x, $y)
            $rgba[$k++] = $c.R; $rgba[$k++] = $c.G; $rgba[$k++] = $c.B; $rgba[$k++] = $c.A
        }
    }
    [IO.File]::WriteAllBytes($iconRgbaPath, $rgba)
    $scaled.Dispose(); $bmp.Dispose(); $ico.Dispose()
} else {
    Write-Host "[WARN] spc.ico not found next to ps1 scripts; building with default icon." -ForegroundColor Yellow
    if (-not (Test-Path $iconRgbaPath)) { [IO.File]::WriteAllBytes($iconRgbaPath, [byte[]]@()) }
}

$cargoPath = Join-Path $projRoot "Cargo.toml"
$cargoTxt = [IO.File]::ReadAllText($cargoPath)
if (-not $cargoTxt.Contains("winresource")) {
    $depAdd = "`r`n[target.'cfg(windows)'.build-dependencies]`r`nwinresource = `"0.1`"`r`n"
    [IO.File]::WriteAllText($cargoPath, $cargoTxt.TrimEnd() + $depAdd, $utf8NoBom)
}

$buildRs = @'
// Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.

fn main() {
    println!("cargo:rerun-if-changed=spc.ico");
    if std::env::var_os("CARGO_CFG_WINDOWS").is_some() && std::path::Path::new("spc.ico").exists() {
        let mut res = winresource::WindowsResource::new();
        res.set_icon("spc.ico");
        res.compile().expect("Failed to compile spc.ico Windows resource (ensure rc.exe is available)");
    }
}
'@
[IO.File]::WriteAllText((Join-Path $projRoot "build.rs"), $buildRs + [Environment]::NewLine, $utf8NoBom)

$mainPart4 = @'
impl SparCommanderApp {
    fn show_skew_window(&mut self, ctx: &egui::Context) {
        if !self.skew_win.open { return; }
        let mut open = self.skew_win.open;
        let mut recalc = false;
        let dark = self.dark_mode;

        egui::Window::new("SparCommander - SKEW & EIPS vs Frequency")
            .open(&mut open)
            .default_size([800.0, 540.0])
            .resizable(true)
            .show(ctx, |ui| {
                if let Some(ds) = self.display_cache.get(self.skew_win.dataset_idx) {
                    let max_i = ds.labels.len().saturating_sub(1);
                    let tp = self.skew_win.term_p_idx.min(max_i);
                    let tn = self.skew_win.term_n_idx.min(max_i);

                    if let Some(ref warn) = self.skew_win.mixed_mode_warning {
                        ui.colored_label(Color32::from_rgb(235, 80, 60), warn);
                    }

                    ui.horizontal_wrapped(|ui| {
                        ui.label("Leg +:");
                        egui::ComboBox::from_id_salt("skew_tp").selected_text(&ds.labels[tp]).show_ui(ui, |ui| {
                            for (i, l) in ds.labels.iter().enumerate() {
                                if ui.selectable_value(&mut self.skew_win.term_p_idx, i, l).changed() { recalc = true; }
                            }
                        });
                        ui.label("Leg -:");
                        egui::ComboBox::from_id_salt("skew_tn").selected_text(&ds.labels[tn]).show_ui(ui, |ui| {
                            for (i, l) in ds.labels.iter().enumerate() {
                                if ui.selectable_value(&mut self.skew_win.term_n_idx, i, l).changed() { recalc = true; }
                            }
                        });
                        ui.separator();
                        if ui.button("Fit All").clicked() { self.skew_win.fit_all_requested = true; }
                        ui.label("Zoom H:");
                        if ui.small_button("+").clicked() { self.skew_win.zoom_h_factor = Some(0.7); }
                        if ui.small_button("-").clicked() { self.skew_win.zoom_h_factor = Some(1.42); }
                        ui.label("V:");
                        if ui.small_button("+").clicked() { self.skew_win.zoom_v_factor = Some(0.7); }
                        if ui.small_button("-").clicked() { self.skew_win.zoom_v_factor = Some(1.42); }
                    });

                    ui.horizontal_wrapped(|ui| {
                        ui.label("Formula:");
                        if ui.radio_value(&mut self.skew_win.mode, SkewMode::GroupDelayDiff, "Group Delay Diff (gd+ - gd-)").changed() { recalc = true; }
                        if ui.radio_value(&mut self.skew_win.mode, SkewMode::IeeePhaseDelay, "IEEE Phase Skew (S2d1/S4d1)").changed() { recalc = true; }
                        if ui.checkbox(&mut self.skew_win.invert_sign, "Invert Sign (+/- CAD polarity)").changed() { recalc = true; }
                    });

                    ui.horizontal_wrapped(|ui| {
                        ui.label("EIPS Baud (GBd):");
                        if ui.add(egui::DragValue::new(&mut self.skew_win.baudrate_gbd).speed(0.25).range(0.5..=200.0)).changed() { recalc = true; }
                        ui.label("F_T (GHz):");
                        if ui.add(egui::DragValue::new(&mut self.skew_win.f_t_ghz).speed(0.25).range(0.5..=200.0)).changed() { recalc = true; }
                        ui.label("F_R (GHz):");
                        if ui.add(egui::DragValue::new(&mut self.skew_win.f_r_ghz).speed(0.25).range(0.5..=200.0)).changed() { recalc = true; }
                    });

                    ui.colored_label(
                        if dark { Color32::from_rgb(255, 210, 120) } else { Color32::from_rgb(150, 75, 0) },
                        "CAD Sign Note: Positive skew here means Leg+ delay > Leg- delay (td+ - td-). Toggle 'Invert Sign' if matching external CAD polarity.",
                    );
                    ui.separator();

                    let fit_req = self.skew_win.fit_all_requested;
                    let zh = self.skew_win.zoom_h_factor;
                    let zv = self.skew_win.zoom_v_factor;
                    self.skew_win.fit_all_requested = false;
                    self.skew_win.zoom_h_factor = None;
                    self.skew_win.zoom_v_factor = None;

                    let plot_bg = if dark { Color32::BLACK } else { Color32::WHITE };
                    let grid_col = if dark { Color32::from_gray(55) } else { Color32::from_gray(190) };
                    let mut st = (*ctx.style()).clone();
                    st.visuals.extreme_bg_color = plot_bg;
                    st.visuals.widgets.noninteractive.bg_stroke.color = grid_col;
                    ui.scope(|ui| {
                        ui.set_style(st);
                        let s_col = if dark { invert_rgb(Color32::from_rgb(180, 30, 50)) } else { Color32::from_rgb(180, 30, 50) };
                        let mut plot = Plot::new("skew_plot").legend(Legend::default()).x_axis_label("Frequency (GHz)").y_axis_label("Skew (ps)").height(280.0);
                        if fit_req { plot = plot.auto_bounds([true, true]); }
                        plot.show(ui, |plot_ui| {
                            plot_ui.line(Line::new("Skew (ps)", PlotPoints::new(self.skew_win.points.clone())).color(s_col).width(2.0));
                            plot_ui.hline(HLine::new("0 ps", 0.0).color(Color32::GRAY).style(LineStyle::Dashed { length: 5.0 }));

                            if fit_req && !self.skew_win.points.is_empty() {
                                let mut min_x = f64::INFINITY; let mut max_x = f64::NEG_INFINITY;
                                let mut min_y = 0.0_f64; let mut max_y = 0.0_f64;
                                for p in &self.skew_win.points {
                                    min_x = min_x.min(p[0]); max_x = max_x.max(p[0]);
                                    min_y = min_y.min(p[1]); max_y = max_y.max(p[1]);
                                }
                                let dx = (max_x - min_x).max(1e-6); let dy = (max_y - min_y).max(0.1);
                                plot_ui.set_plot_bounds(PlotBounds::from_min_max([min_x - 0.04 * dx, min_y - 0.08 * dy], [max_x + 0.04 * dx, max_y + 0.08 * dy]));
                            }
                            if zh.is_some() || zv.is_some() {
                                let b = plot_ui.plot_bounds();
                                let cx = 0.5 * (b.min()[0] + b.max()[0]); let cy = 0.5 * (b.min()[1] + b.max()[1]);
                                let hx = (0.5 * (b.max()[0] - b.min()[0]) * zh.unwrap_or(1.0)).max(1e-6);
                                let hy = (0.5 * (b.max()[1] - b.min()[1]) * zv.unwrap_or(1.0)).max(1e-6);
                                plot_ui.set_plot_bounds(PlotBounds::from_min_max([cx - hx, cy - hy], [cx + hx, cy + hy]));
                            }
                        });
                    });

                    ui.separator();
                    ui.label(
                        RichText::new(format!(
                            "Unwrapped Phase Skew (avg): {:.3} ps   |   IEEE S2d1/S4d1 Skew (avg): {:.3} ps\nEIPS (|skew|): {:.3} ps   |   EIPS (signed): {:.3} ps",
                            self.skew_win.avg_basic_unwrap_ps,
                            self.skew_win.avg_ieee_skew_ps,
                            self.skew_win.eips_abs_ps,
                            self.skew_win.eips_signed_ps,
                        ))
                        .monospace()
                        .strong(),
                    );
                }
            });
        self.skew_win.open = open;
        if recalc { self.recompute_skew(); }
    }
}

fn load_window_icon() -> Option<egui::IconData> {
    let bytes = include_bytes!("icon.rgba");
    if bytes.len() == 64 * 64 * 4 {
        Some(egui::IconData { rgba: bytes.to_vec(), width: 64, height: 64 })
    } else {
        None
    }
}

fn main() -> eframe::Result<()> {
    let mut vp = egui::ViewportBuilder::default()
        .with_title("SparCommander v1.0")
        .with_maximized(true)
        .with_min_inner_size([960.0, 620.0]);
    if let Some(icon) = load_window_icon() {
        vp = vp.with_icon(std::sync::Arc::new(icon));
    }

    let options = eframe::NativeOptions { viewport: vp, ..Default::default() };
    eframe::run_native("SparCommander v1.0", options, Box::new(|cc| Ok(Box::new(SparCommanderApp::new(cc)))))
}
'@

$curMain = [IO.File]::ReadAllText($mainPath)
$skewIdx = $curMain.IndexOf("    fn show_skew_window(")
if ($skewIdx -ge 0) {
    $implIdx = $curMain.LastIndexOf("impl SparCommanderApp {", $skewIdx)
    if ($implIdx -ge 0) { $curMain = $curMain.Substring(0, $implIdx) }
}
[IO.File]::WriteAllText($mainPath, $curMain + $mainPart4 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Updated SKEW window & fn main() in main.rs." -ForegroundColor Green

$cargoBin = Join-Path $env:USERPROFILE ".cargo\bin"
if ((Test-Path $cargoBin) -and ($env:PATH -notlike "*$cargoBin*")) { $env:PATH = "$cargoBin;$env:PATH" }
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) { throw "Rust 'cargo' not found in PATH or $cargoBin." }

if ((-not (Get-Command link.exe -ErrorAction SilentlyContinue)) -or (-not (Get-Command rc.exe -ErrorAction SilentlyContinue))) {
    Write-Host "[INFO] Locating Visual Studio C++ Build Tools & Windows SDK..." -ForegroundColor Yellow
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found. Install Visual Studio C++ Build Tools." }
    $vsInstallPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | Select-Object -First 1
    if (-not $vsInstallPath) { $vsInstallPath = & $vswhere -latest -products * -property installationPath | Select-Object -First 1 }
    if (-not $vsInstallPath) { throw "Visual Studio C++ Build Tools installation not found." }
    $vcvars = Join-Path $vsInstallPath "VC\Auxiliary\Build\vcvars64.bat"
    if (-not (Test-Path $vcvars)) { throw "vcvars64.bat not found at $vcvars." }
    $envLines = cmd.exe /c "`"$vcvars`" >nul 2>&1 && set"
    foreach ($line in $envLines) {
        if ($line -match "^([^=]+)=(.*)$") { [System.Environment]::SetEnvironmentVariable($matches[1], $matches[2], "Process") }
    }
    if (-not (Get-Command link.exe -ErrorAction SilentlyContinue)) { throw "Failed to initialize MSVC linker." }
}

Write-Host "[INFO] Building SparCommander v1.0 ECO3 (release, x86_64-pc-windows-msvc)..." -ForegroundColor Cyan
Push-Location $ProjectDir
try {
    & cargo build --release --target x86_64-pc-windows-msvc
    if ($LASTEXITCODE -ne 0) { throw "Cargo build failed with exit code $LASTEXITCODE" }
} finally { Pop-Location }

$exePath = Join-Path $ProjectDir "target\x86_64-pc-windows-msvc\release\SparCommander.exe"
Write-Host "[SUCCESS] Built: $exePath" -ForegroundColor Green
if ($Run) { Start-Process $exePath }
