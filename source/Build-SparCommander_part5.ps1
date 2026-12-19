# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part5.ps1
# ECO3 - Writes Part 1 of src\main.rs (Copyright header, crisp Light/Dark theme visuals, Victim selection, State, Readouts)

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 5/8 (main.rs part 1) ===" -ForegroundColor Cyan

$srcDir = (Resolve-Path (Join-Path $ProjectDir "src")).Path
$mainPath = Join-Path $srcDir "main.rs"
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$mainPart1 = @'
// Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod math_rf;
mod specs;
mod touchstone;

use eframe::egui;
use egui::{Color32, RichText};
use egui_plot::{
    CoordinatesFormatter, Corner, GridInput, GridMark, HLine, Legend, Line, LineStyle, Plot,
    PlotBounds, PlotPoints, VLine,
};
use math_rf::{
    build_diff_lanes, check_causality, check_localization, check_passivity, compute_delta_l,
    compute_derived, compute_erl, compute_shunt_pdn_z, compute_skew_and_eips, compute_snr,
    compute_tdr_convolution, cutoff_inductive_mhz, deembed_2x_thru, deembed_basic,
    detect_freq_grid_description, expand_range, generate_sweep, renormalize_dataset,
    renumber_ports, scale_by_factor, smooth_40_x2, to_mixed_mode, DeembedSide, DerivedOpts,
    DiffLanePorts, FaFormula, LocalizationStructure, PortNumberingMode, ScaleMode, SkewMode,
    ThruPortOrder,
};
use specs::{
    evaluate_limit_value, sample_limit_curves, spec_limit_provenance_note, spec_nyquist_ghz,
    JesdConfig, JesdModulation, LimitCurveType, LinkBudgetConfig, SingleViaConfig, SpecStandard,
    TargetZConfig, UserLimitPoint,
};
use std::path::PathBuf;
use touchstone::{
    export_touchstone_qucs, format_freq_ghz, format_impedance_ohms, parse_touchstone, DatasetKind,
    SParamDataset,
};

fn detect_windows_dark_mode() -> bool {
    #[cfg(target_os = "windows")]
    {
        use winreg::enums::*;
        use winreg::RegKey;
        let hkcu = RegKey::predef(HKEY_CURRENT_USER);
        if let Ok(sub) = hkcu.open_subkey("Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize") {
            if let Ok(val) = sub.get_value::<u32, _>("AppsUseLightTheme") {
                return val == 0;
            }
        }
    }
    false
}

fn invert_rgb(c: Color32) -> Color32 {
    Color32::from_rgb(255 - c.r(), 255 - c.g(), 255 - c.b())
}

fn log10_grid_marks(input: GridInput) -> Vec<GridMark> {
    let (lo, hi) = input.bounds;
    let mut marks = Vec::new();
    if !lo.is_finite() || !hi.is_finite() || hi <= lo {
        return marks;
    }
    let dec_min = (lo.floor() as i32 - 1).clamp(-15, 15);
    let dec_max = (hi.ceil() as i32 + 1).clamp(-15, 15);
    let span = (hi - lo).abs();
    for k in dec_min..=dec_max {
        let base = k as f64;
        if base >= lo - 0.5 && base <= hi + 0.5 {
            marks.push(GridMark { value: base, step_size: 1.0 });
        }
        if span <= 8.0 {
            for m in 2..=9 {
                let v = base + (m as f64).log10();
                if v >= lo - 0.05 && v <= hi + 0.05 {
                    marks.push(GridMark { value: v, step_size: 0.2 });
                }
            }
        }
    }
    marks
}

fn curve_palette_light(idx: usize) -> Color32 {
    const PALETTE: [Color32; 12] = [
        Color32::from_rgb(0, 72, 186),
        Color32::from_rgb(196, 30, 58),
        Color32::from_rgb(0, 128, 64),
        Color32::from_rgb(168, 85, 0),
        Color32::from_rgb(122, 31, 162),
        Color32::from_rgb(0, 130, 145),
        Color32::from_rgb(155, 110, 0),
        Color32::from_rgb(70, 70, 70),
        Color32::from_rgb(205, 50, 130),
        Color32::from_rgb(45, 95, 45),
        Color32::from_rgb(90, 40, 10),
        Color32::from_rgb(30, 115, 190),
    ];
    PALETTE[idx % PALETTE.len()]
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum AxisScale { Linear, Log }

#[derive(Clone, PartialEq, Eq)]
enum ActiveDialog {
    None,
    PortRenumber,
    MixedMode,
    DerivedSparam,
    LocalizationCheck,
    CutOff,
    Scale,
    Expand,
    Snr,
    Deembed,
    DeltaL,
    Erl,
    Causality,
    UserLimitPoints,
    JesdConfig,
}

struct TdrWindowState {
    open: bool,
    dataset_idx: usize,
    term_idx: usize,
    rise_time_ps: f64,
    is_differential: bool,
    nominal_z: f64,
    tol_pct: f64,
    points: Vec<[f64; 2]>,
    status: String,
    fit_all_requested: bool,
    zoom_h_factor: Option<f64>,
    zoom_v_factor: Option<f64>,
}

impl Default for TdrWindowState {
    fn default() -> Self {
        Self {
            open: false, dataset_idx: 0, term_idx: 0, rise_time_ps: 25.0,
            is_differential: false, nominal_z: 50.0, tol_pct: 10.0,
            points: Vec::new(), status: String::new(),
            fit_all_requested: true, zoom_h_factor: None, zoom_v_factor: None,
        }
    }
}

struct SkewWindowState {
    open: bool,
    dataset_idx: usize,
    term_p_idx: usize,
    term_n_idx: usize,
    mode: SkewMode,
    invert_sign: bool,
    baudrate_gbd: f64,
    f_t_ghz: f64,
    f_r_ghz: f64,
    points: Vec<[f64; 2]>,
    avg_basic_unwrap_ps: f64,
    avg_ieee_skew_ps: f64,
    eips_abs_ps: f64,
    eips_signed_ps: f64,
    mixed_mode_warning: Option<String>,
    status: String,
    fit_all_requested: bool,
    zoom_h_factor: Option<f64>,
    zoom_v_factor: Option<f64>,
}

impl Default for SkewWindowState {
    fn default() -> Self {
        Self {
            open: false, dataset_idx: 0, term_p_idx: 0, term_n_idx: 0,
            mode: SkewMode::IeeePhaseDelay, invert_sign: false,
            baudrate_gbd: 53.125, f_t_ghz: 12.0, f_r_ghz: 40.0,
            points: Vec::new(), avg_basic_unwrap_ps: 0.0, avg_ieee_skew_ps: 0.0,
            eips_abs_ps: 0.0, eips_signed_ps: 0.0, mixed_mode_warning: None,
            status: String::new(), fit_all_requested: true, zoom_h_factor: None, zoom_v_factor: None,
        }
    }
}

struct SparCommanderApp {
    datasets: Vec<SParamDataset>,
    display_cache: Vec<SParamDataset>,
    active_dataset_idx: usize,
    dark_mode: bool,
    x_scale: AxisScale,
    y_scale: AxisScale,
    nyquist_ghz: f64,

    use_custom_display_z0: bool,
    display_ref_z0: f64,

    port_mode: PortNumberingMode,
    port_perm: Vec<usize>,
    victim_lane_idx: usize,

    fit_all_requested: bool,
    zoom_h_factor: Option<f64>,
    zoom_v_factor: Option<f64>,

    selected_spec: SpecStandard,
    selected_limit_curve: LimitCurveType,
    jesd_cfg: JesdConfig,
    target_z_cfg: TargetZConfig,
    single_via_cfg: SingleViaConfig,
    link_budget_cfg: LinkBudgetConfig,
    user_limit_pts: Vec<UserLimitPoint>,

    dialog: ActiveDialog,
    status_log: String,
    readout_lines: Vec<String>,
    passivity_result_msg: String,
    causality_result_msg: String,
    localization_result_msg: String,
    deltal_result_msg: String,
    erl_result_msg: String,
    next_sweep_group_id: usize,

    renumber_map: Vec<usize>,
    mm_pairs: Vec<(usize, usize)>,
    derived_rx: usize,
    derived_tx: usize,
    derived_aggressors: Vec<bool>,
    derived_fa_formula: FaFormula,
    derived_is_diff: bool,
    derived_inc_fa: bool,
    derived_inc_ild: bool,
    derived_inc_psxt: bool,
    derived_inc_icr: bool,
    loc_structure: LocalizationStructure,
    loc_victim_lane: usize,
    loc_plot_curve: bool,
    cutoff_mhz: f64,
    cutoff_pdn_shunt: bool,
    scale_n: f64,
    scale_larger: bool,
    scale_mode: ScaleMode,
    expand_max_ghz: f64,
    snr_il_idx: usize,
    snr_rl_idx: Option<usize>,
    snr_next_sel: Vec<bool>,
    snr_fext_sel: Vec<bool>,
    deembed_is_2x_thru: bool,
    deembed_side: DeembedSide,
    deembed_thru_order: ThruPortOrder,
    deembed_fixture_path: Option<PathBuf>,
    deltal_short_path: Option<PathBuf>,
    deltal_long_len_in: f64,
    deltal_short_len_in: f64,
    deltal_nyq_ghz: f64,
    deltal_term_idx: usize,
    deltal_use_diff: bool,
    deltal_formula: FaFormula,
    erl_baud_gbd: f64,
    erl_is_pam4: bool,
    erl_t_fx_ns: f64,
    erl_n_bx_ui: usize,
    erl_der0: f64,
    erl_beta_x: f64,
    causality_term_idx: usize,
    tdr_win: TdrWindowState,
    skew_win: SkewWindowState,
}

impl SparCommanderApp {
    fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let dark_mode = detect_windows_dark_mode();
        Self::apply_theme_visuals(&cc.egui_ctx, dark_mode);

        Self {
            datasets: Vec::new(),
            display_cache: Vec::new(),
            active_dataset_idx: 0,
            dark_mode,
            x_scale: AxisScale::Linear,
            y_scale: AxisScale::Linear,
            nyquist_ghz: 26.5625,
            use_custom_display_z0: true,
            display_ref_z0: 50.0,
            port_mode: PortNumberingMode::OddLeftEvenRight,
            port_perm: Vec::new(),
            victim_lane_idx: 0,
            fit_all_requested: true,
            zoom_h_factor: None,
            zoom_v_factor: None,
            selected_spec: SpecStandard::None,
            selected_limit_curve: LimitCurveType::DiffIl,
            jesd_cfg: JesdConfig::default(),
            target_z_cfg: TargetZConfig::default(),
            single_via_cfg: SingleViaConfig::default(),
            link_budget_cfg: LinkBudgetConfig::default(),
            user_limit_pts: vec![
                UserLimitPoint { freq_ghz: 1.0, limit_db: -3.0 },
                UserLimitPoint { freq_ghz: 14.0, limit_db: -14.0 },
                UserLimitPoint { freq_ghz: 26.56, limit_db: -25.0 },
            ],
            dialog: ActiveDialog::None,
            status_log: "Ready. Use File -> Open to load a Touchstone (.s2p .. .s32p) file.".into(),
            readout_lines: Vec::new(),
            passivity_result_msg: String::new(),
            causality_result_msg: String::new(),
            localization_result_msg: String::new(),
            deltal_result_msg: String::new(),
            erl_result_msg: String::new(),
            next_sweep_group_id: 1,
            renumber_map: Vec::new(),
            mm_pairs: Vec::new(),
            derived_rx: 1,
            derived_tx: 0,
            derived_aggressors: Vec::new(),
            derived_fa_formula: FaFormula::SkinDielectric,
            derived_is_diff: false,
            derived_inc_fa: true,
            derived_inc_ild: true,
            derived_inc_psxt: false,
            derived_inc_icr: false,
            loc_structure: LocalizationStructure::ViaDiscontinuity,
            loc_victim_lane: 0,
            loc_plot_curve: false,
            cutoff_mhz: 1.0,
            cutoff_pdn_shunt: true,
            scale_n: 2.0,
            scale_larger: false,
            scale_mode: ScaleMode::ShuntImpedance,
            expand_max_ghz: 40.0,
            snr_il_idx: 0,
            snr_rl_idx: None,
            snr_next_sel: Vec::new(),
            snr_fext_sel: Vec::new(),
            deembed_is_2x_thru: false,
            deembed_side: DeembedSide::LeftAndRight,
            deembed_thru_order: ThruPortOrder::AutoDetect,
            deembed_fixture_path: None,
            deltal_short_path: None,
            deltal_long_len_in: 8.0,
            deltal_short_len_in: 2.0,
            deltal_nyq_ghz: 26.5625,
            deltal_term_idx: 0,
            deltal_use_diff: true,
            deltal_formula: FaFormula::SkinDielectric,
            erl_baud_gbd: 53.125,
            erl_is_pam4: true,
            erl_t_fx_ns: 0.0,
            erl_n_bx_ui: 32,
            erl_der0: 1e-4,
            erl_beta_x: 0.0,
            causality_term_idx: 0,
            tdr_win: TdrWindowState::default(),
            skew_win: SkewWindowState::default(),
        }
    }

    fn apply_theme_visuals(ctx: &egui::Context, dark_mode: bool) {
        let mut vis = if dark_mode { egui::Visuals::dark() } else { egui::Visuals::light() };
        if dark_mode {
            let text_col = Color32::from_rgb(235, 235, 235);
            vis.override_text_color = Some(text_col);
            vis.window_fill = Color32::from_rgb(16, 16, 18);
            vis.panel_fill = Color32::from_rgb(18, 18, 20);
            vis.extreme_bg_color = Color32::BLACK;
            vis.widgets.noninteractive.fg_stroke.color = text_col;
            vis.widgets.inactive.fg_stroke.color = text_col;
            vis.widgets.hovered.fg_stroke.color = Color32::WHITE;
            vis.widgets.active.fg_stroke.color = Color32::WHITE;
            vis.widgets.open.fg_stroke.color = Color32::WHITE;
            vis.selection.stroke.color = Color32::WHITE;
        } else {
            let black = Color32::BLACK;
            vis.override_text_color = Some(black);
            vis.window_fill = Color32::from_rgb(245, 245, 247);
            vis.panel_fill = Color32::from_rgb(245, 245, 247);
            vis.extreme_bg_color = Color32::WHITE;
            vis.widgets.noninteractive.fg_stroke.color = black;
            vis.widgets.inactive.fg_stroke.color = black;
            vis.widgets.hovered.fg_stroke.color = black;
            vis.widgets.active.fg_stroke.color = black;
            vis.widgets.open.fg_stroke.color = black;
            vis.selection.stroke.color = black;
        }
        ctx.set_visuals(vis);
    }

    fn rebuild_display_cache(&mut self) {
        self.display_cache = self.datasets.iter().map(|ds| {
            let mut d = if self.use_custom_display_z0 {
                renormalize_dataset(ds, self.display_ref_z0)
            } else {
                ds.clone()
            };
            d.visible = ds.visible.clone();
            d
        }).collect();
    }

    fn sync_port_perm_for_active(&mut self) {
        if let Some(np) = self.current_matrix_dataset().map(|ds| ds.num_ports) {
            if self.port_perm.len() != np {
                self.port_perm = (0..np).collect();
            }
            let n_lanes = np / 4;
            if n_lanes == 0 || self.victim_lane_idx >= n_lanes {
                self.victim_lane_idx = 0;
            }
        }
    }

    fn current_diff_lanes(&self) -> Vec<DiffLanePorts> {
        let ds = match self.current_matrix_dataset() { Some(d) => d, None => return Vec::new() };
        let base_lanes = build_diff_lanes(ds.num_ports, self.port_mode);
        if self.port_perm.len() == ds.num_ports {
            base_lanes.into_iter().map(|l| DiffLanePorts {
                tx_p: self.port_perm[l.tx_p],
                tx_n: self.port_perm[l.tx_n],
                rx_p: self.port_perm[l.rx_p],
                rx_n: self.port_perm[l.rx_n],
            }).collect()
        } else {
            base_lanes
        }
    }

    fn current_victim_lane(&self) -> Option<DiffLanePorts> {
        let lanes = self.current_diff_lanes();
        lanes.get(self.victim_lane_idx).or_else(|| lanes.first()).cloned()
    }

    fn current_matrix_dataset(&self) -> Option<&SParamDataset> {
        if let Some(ds) = self.datasets.get(self.active_dataset_idx) {
            if ds.kind == DatasetKind::SingleEnded || ds.kind == DatasetKind::MixedMode { return Some(ds); }
        }
        self.datasets.iter().rev().find(|d| d.kind == DatasetKind::SingleEnded || d.kind == DatasetKind::MixedMode)
    }

    fn has_visible_impedance_only(&self) -> bool {
        let mut any_imp = false;
        let mut any_other = false;
        for ds in &self.display_cache {
            for ci in 0..ds.curve_count() {
                if ds.visible[ci] {
                    if ds.kind == DatasetKind::Impedance { any_imp = true; } else { any_other = true; }
                }
            }
        }
        any_imp && !any_other
    }

    fn push_dataset(&mut self, ds: SParamDataset) {
        self.datasets.push(ds);
        self.active_dataset_idx = self.datasets.len() - 1;
        self.sync_port_perm_for_active();
        self.rebuild_display_cache();
        self.fit_all_requested = true;
        self.recompute_nyquist_readouts();
    }

    fn open_touchstone_dialog(&mut self) {
        if let Some(path) = rfd::FileDialog::new()
            .add_filter("Touchstone S-Parameters", &["s1p", "s2p", "s3p", "s4p", "s5p", "s6p", "s7p", "s8p", "s10p", "s12p", "s16p", "s20p", "s24p", "s32p", "ts", "txt"])
            .add_filter("All Files", &["*"])
            .pick_file()
        {
            match parse_touchstone(&path) {
                Ok(ds) => {
                    let f_max_ghz = ds.freqs_hz.last().copied().unwrap_or(20e9) / 1e9;
                    self.expand_max_ghz = (f_max_ghz * 2.0).ceil();
                    if self.nyquist_ghz > f_max_ghz { self.nyquist_ghz = (f_max_ghz * 0.5).max(0.1); }
                    self.display_ref_z0 = ds.z0;
                    self.port_perm = (0..ds.num_ports).collect();
                    self.victim_lane_idx = 0;
                    self.status_log = format!(
                        "Loaded '{}' ({}-port, {} pts, Z0={:.1} Ohm, {:.3}..{:.3} GHz).",
                        ds.name, ds.num_ports, ds.freqs_hz.len(), ds.z0,
                        ds.freqs_hz.first().copied().unwrap_or(0.0) / 1e9, f_max_ghz
                    );
                    self.passivity_result_msg.clear();
                    self.causality_result_msg.clear();
                    self.localization_result_msg.clear();
                    self.erl_result_msg.clear();
                    self.push_dataset(ds);
                }
                Err(err) => { self.status_log = format!("Open error: {err}"); }
            }
        }
    }

    fn save_export_dialog(&mut self) {
        if self.datasets.is_empty() { self.status_log = "No dataset available to save/export.".into(); return; }
        let idx = self.active_dataset_idx.min(self.datasets.len() - 1);
        let active = &self.datasets[idx];
        if let Some(gid) = active.sweep_group_id {
            let sweep_indices: Vec<usize> = self.datasets.iter().enumerate().filter(|(_, d)| d.sweep_group_id == Some(gid)).map(|(i, _)| i).collect();
            if sweep_indices.len() == 4 {
                if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                    let tags = ["p10tz_1p1il", "p10tz_0p9il", "m10tz_1p1il", "m10tz_0p9il"];
                    for (k, &ds_idx) in sweep_indices.iter().enumerate() {
                        let d = &self.datasets[ds_idx];
                        let ext = if d.num_ports >= 1 { format!("s{}p", d.num_ports) } else { "s2p".to_string() };
                        let fname = format!("sweep_{}_{}.{}", k + 1, tags[k], ext);
                        if let Err(e) = export_touchstone_qucs(d, &folder.join(fname)) {
                            self.status_log = format!("Sweep export failed: {e}");
                            return;
                        }
                    }
                    self.status_log = format!("Exported all 4 Sweep Touchstone files (QUCS DB+Deg, single-tab) to '{}'.", folder.display());
                    return;
                } else { return; }
            }
        }
        let ext = if active.num_ports >= 1 { format!("s{}p", active.num_ports) } else { "s2p".to_string() };
        if let Some(path) = rfd::FileDialog::new().set_file_name(format!("export.{ext}")).add_filter("Touchstone (QUCS DB+Deg, Tab)", &[&ext, "s2p", "s4p", "ts"]).save_file() {
            match export_touchstone_qucs(active, &path) {
                Ok(()) => self.status_log = format!("Exported '{}' in QUCS DB+Deg single-tab format to '{}'.", active.name, path.display()),
                Err(e) => self.status_log = format!("Export failed: {e}"),
            }
        }
    }

    fn recompute_nyquist_readouts(&mut self) {
        self.readout_lines.clear();
        let nyq = self.nyquist_ghz.max(1e-6);
        let spec = self.selected_spec;
        let lcurve = self.selected_limit_curve;

        let limit_at_nyq = evaluate_limit_value(
            spec, lcurve, &self.jesd_cfg,
            &self.target_z_cfg, &self.single_via_cfg, &self.link_budget_cfg,
            &self.user_limit_pts, nyq, nyq,
        );

        let mut worst_margin: Option<(f64, f64, f64, String, bool)> = None;
        let metric_tag = if spec == SpecStandard::TargetImpedance {
            "Z_MAR_MIN"
        } else if spec == SpecStandard::SingleVia {
            "VIA_RL_MAR_MIN"
        } else {
            match lcurve {
                LimitCurveType::DiffIl | LimitCurveType::SeIl => "IL_MAR_MIN",
                LimitCurveType::DiffRl | LimitCurveType::SeRl => "RL_MAR_MIN",
                LimitCurveType::DiffIld | LimitCurveType::SeIld => "ILD_MAR_MIN",
                LimitCurveType::DiffIcr | LimitCurveType::SeIcr => "ICR_MAR_MIN",
            }
        };

        let fmax_pdn_ghz = (self.target_z_cfg.f_max_mhz / 1000.0).max(1e-9);
        let (min_eval_f, max_eval_f) = if spec == SpecStandard::UserDefined && self.user_limit_pts.len() >= 2 {
            let lo = self.user_limit_pts.iter().map(|p| p.freq_ghz).fold(f64::INFINITY, f64::min);
            let hi = self.user_limit_pts.iter().map(|p| p.freq_ghz).fold(f64::NEG_INFINITY, f64::max);
            (lo, hi)
        } else if spec.is_standard_channel_spec() {
            (0.005, f64::INFINITY)
        } else {
            (0.0, f64::INFINITY)
        };

        let eval_margin = |val: f64, lim: f64| -> f64 {
            if spec == SpecStandard::SingleVia {
                lim - val
            } else {
                match lcurve {
                    LimitCurveType::DiffIl | LimitCurveType::SeIl => val - lim,
                    LimitCurveType::DiffRl | LimitCurveType::SeRl => lim - val,
                    LimitCurveType::DiffIld | LimitCurveType::SeIld => lim.abs() - val.abs(),
                    LimitCurveType::DiffIcr | LimitCurveType::SeIcr => val - lim,
                }
            }
        };

        let mut curve_lines = Vec::new();

        for ds in &self.display_cache {
            let count = ds.curve_count();
            for ci in 0..count {
                if !ds.visible[ci] { continue; }
                let label = &ds.labels[ci];

                if spec == SpecStandard::TargetImpedance && ds.kind == DatasetKind::Impedance {
                    let pts = ds.curve_xy_for_display(ci);
                    let mut peak_z = f64::NEG_INFINITY;
                    let mut peak_f_ghz = 0.0;
                    for p in &pts {
                        if p[0] <= fmax_pdn_ghz && p[1].is_finite() && p[1] > peak_z {
                            peak_z = p[1]; peak_f_ghz = p[0];
                        }
                    }
                    if peak_z.is_finite() {
                        let margin = self.target_z_cfg.target_z_ohms - peak_z;
                        let name_tag = format!("{} [{}]", label, ds.name);
                        curve_lines.push(format!("{}(max<=Fmax)={}@{:.2}M", label, format_impedance_ohms(peak_z), peak_f_ghz * 1e3));
                        match &worst_margin {
                            None => worst_margin = Some((margin, peak_f_ghz, self.target_z_cfg.target_z_ohms, name_tag, true)),
                            Some((best_m, _, _, _, _)) if margin < *best_m => {
                                worst_margin = Some((margin, peak_f_ghz, self.target_z_cfg.target_z_ohms, name_tag, true));
                            }
                            _ => {}
                        }
                    }
                } else {
                    if let Some(val_nyq) = ds.value_at_freq_ghz(ci, nyq) {
                        if ds.kind == DatasetKind::Impedance {
                            curve_lines.push(format!("{}@NYQ={}", label, format_impedance_ohms(val_nyq)));
                        } else {
                            curve_lines.push(format!("{}@NYQ={:.2}dB", label, val_nyq));
                        }
                    }

                    if spec != SpecStandard::None
                        && spec != SpecStandard::TargetImpedance
                        && ds.kind != DatasetKind::Impedance
                    {
                        let pts = ds.curve_xy_for_display(ci);
                        let mut curve_min_m = f64::INFINITY;
                        let mut curve_min_f = nyq;
                        let mut curve_min_lim = 0.0;

                        for p in &pts {
                            if p[0] < min_eval_f || p[0] > max_eval_f || !p[0].is_finite() || !p[1].is_finite() {
                                continue;
                            }
                            if let Some(lim) = evaluate_limit_value(
                                spec, lcurve, &self.jesd_cfg,
                                &self.target_z_cfg, &self.single_via_cfg, &self.link_budget_cfg,
                                &self.user_limit_pts, nyq, p[0],
                            ) {
                                let m = eval_margin(p[1], lim);
                                if m < curve_min_m {
                                    curve_min_m = m;
                                    curve_min_f = p[0];
                                    curve_min_lim = lim;
                                }
                            }
                        }

                        if nyq >= min_eval_f && nyq <= max_eval_f {
                            if let (Some(val_nyq), Some(lim_nyq)) = (ds.value_at_freq_ghz(ci, nyq), limit_at_nyq) {
                                let m_nyq = eval_margin(val_nyq, lim_nyq);
                                if m_nyq < curve_min_m {
                                    curve_min_m = m_nyq;
                                    curve_min_f = nyq;
                                    curve_min_lim = lim_nyq;
                                }
                            }
                        }

                        if curve_min_m.is_finite() {
                            let name_tag = format!("{} [{}]", label, ds.name);
                            match &worst_margin {
                                None => worst_margin = Some((curve_min_m, curve_min_f, curve_min_lim, name_tag, false)),
                                Some((best_m, _, _, _, _)) if curve_min_m < *best_m => {
                                    worst_margin = Some((curve_min_m, curve_min_f, curve_min_lim, name_tag, false));
                                }
                                _ => {}
                            }
                        }
                    }
                }
            }
        }

        if let Some((wm, wf_ghz, wlim, who, is_ohms)) = worst_margin {
            if is_ohms {
                let sign_str = if wm >= 0.0 { "+" } else { "-" };
                self.readout_lines.push(format!(
                    "{}(<= {:.1}M)={}{} @ {:.2}M ({})",
                    metric_tag, self.target_z_cfg.f_max_mhz, sign_str, format_impedance_ohms(wm.abs()), wf_ghz * 1e3, who
                ));
            } else {
                self.readout_lines.push(format!(
                    "{}={:+.2}dB @ {} ({})",
                    metric_tag, wm, format_freq_ghz(wf_ghz), who
                ));
            }
            self.readout_lines.push("--------------------------------".into());

            if spec == SpecStandard::TargetImpedance {
                self.readout_lines.push(format!(
                    "TARGET_Z(<= {:.1}M)={}",
                    self.target_z_cfg.f_max_mhz, format_impedance_ohms(self.target_z_cfg.target_z_ohms)
                ));
            } else {
                let mut lim_line = format!("LIMIT@{}={:.2}dB", format_freq_ghz(wf_ghz), wlim);
                if let Some(lim_nyq) = limit_at_nyq {
                    lim_line.push_str(&format!(" | @NYQ={:.2}dB", lim_nyq));
                }
                self.readout_lines.push(lim_line);
            }
            self.readout_lines.push("--------------------------------".into());
        } else if spec == SpecStandard::TargetImpedance {
            self.readout_lines.push(format!(
                "TARGET_Z(<= {:.1}M)={}",
                self.target_z_cfg.f_max_mhz, format_impedance_ohms(self.target_z_cfg.target_z_ohms)
            ));
            self.readout_lines.push("--------------------------------".into());
        } else if let Some(lim) = limit_at_nyq {
            self.readout_lines.push(format!("LIMIT@NYQ={:.2}dB", lim));
            self.readout_lines.push("--------------------------------".into());
        }

        for line in curve_lines { self.readout_lines.push(line); }

        if let Some(note) = spec_limit_provenance_note(spec, lcurve, &self.jesd_cfg) {
            self.readout_lines.push("--------------------------------".into());
            self.readout_lines.push(note);
        }

        if !self.passivity_result_msg.is_empty()
            || !self.causality_result_msg.is_empty()
            || !self.localization_result_msg.is_empty()
            || !self.deltal_result_msg.is_empty()
            || !self.erl_result_msg.is_empty()
        {
            self.readout_lines.push("--------------------------------".into());
            if !self.passivity_result_msg.is_empty() { self.readout_lines.push(self.passivity_result_msg.clone()); }
            if !self.causality_result_msg.is_empty() { self.readout_lines.push(self.causality_result_msg.clone()); }
            if !self.localization_result_msg.is_empty() { self.readout_lines.push(self.localization_result_msg.clone()); }
            if !self.erl_result_msg.is_empty() { self.readout_lines.push(self.erl_result_msg.clone()); }
            if !self.deltal_result_msg.is_empty() { self.readout_lines.push(self.deltal_result_msg.clone()); }
        }
    }
    fn init_port_renumber_dialog(&mut self) {
        if let Some(ds) = self.current_matrix_dataset().cloned() {
            self.renumber_map = (0..ds.num_ports).collect();
            self.dialog = ActiveDialog::PortRenumber;
        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
    }

    fn init_mixed_mode_dialog(&mut self) {
        if let Some(ds) = self.current_matrix_dataset().cloned() {
            if ds.kind != DatasetKind::SingleEnded || ds.num_ports < 4 || ds.num_ports % 2 != 0 {
                self.status_log = "Mixed-mode conversion requires a Single-Ended dataset with even ports >= 4.".into();
                return;
            }
            let lanes = self.current_diff_lanes();
            if !lanes.is_empty() {
                self.mm_pairs = lanes.iter().flat_map(|l| [(l.tx_p, l.tx_n), (l.rx_p, l.rx_n)]).collect();
            } else {
                let m = ds.num_ports / 2;
                self.mm_pairs = (0..m).map(|i| (2 * i, 2 * i + 1)).collect();
            }
            self.dialog = ActiveDialog::MixedMode;
        } else { self.status_log = "Open a Single-Ended S-parameter file first.".into(); }
    }

    fn init_derived_dialog(&mut self) {
        if let Some(ds) = self.current_matrix_dataset().cloned() {
            let n = ds.num_ports;
            self.derived_is_diff = ds.kind == DatasetKind::MixedMode;
            self.derived_rx = if n >= 2 { 1 } else { 0 };
            self.derived_tx = 0;
            self.derived_aggressors = vec![false; n * n];
            for c in 0..n {
                if c != self.derived_rx && c != self.derived_tx { self.derived_aggressors[self.derived_rx * n + c] = true; }
            }
            self.dialog = ActiveDialog::DerivedSparam;
        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
    }

    fn init_snr_dialog(&mut self) {
        if let Some(ds) = self.current_matrix_dataset().cloned() {
            let n = ds.num_ports;
            self.snr_il_idx = if n >= 2 { 1 * n + 0 } else { 0 };
            self.snr_rl_idx = Some(0);
            self.snr_next_sel = vec![false; n * n];
            self.snr_fext_sel = vec![false; n * n];
            self.dialog = ActiveDialog::Snr;
        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
    }

    fn open_tdr_window(&mut self) {
        if let Some((idx, ds)) = self.datasets.iter().enumerate().rev()
            .find(|(_, d)| d.kind == DatasetKind::SingleEnded || d.kind == DatasetKind::MixedMode)
        {
            self.tdr_win.dataset_idx = idx;
            self.tdr_win.term_idx = 0;
            self.tdr_win.is_differential = ds.kind == DatasetKind::MixedMode;
            self.tdr_win.nominal_z = if self.tdr_win.is_differential { 2.0 * ds.z0 } else { ds.z0 };
            self.tdr_win.fit_all_requested = true;
            self.tdr_win.open = true;
            self.recompute_tdr();
        } else { self.status_log = "Open a matrix S-parameter dataset for TDR.".into(); }
    }

    fn recompute_tdr(&mut self) {
        if let Some(ds) = self.display_cache.get(self.tdr_win.dataset_idx) {
            let term = self.tdr_win.term_idx.min(ds.labels.len().saturating_sub(1));
            match compute_tdr_convolution(ds, term, self.tdr_win.rise_time_ps, self.tdr_win.is_differential) {
                Ok((pts, z_ref)) => {
                    self.tdr_win.points = pts;
                    self.tdr_win.status = format!("TDR Convolution: {} (Z_ref={:.1} Ohm, tr={:.1} ps)", ds.labels[term], z_ref, self.tdr_win.rise_time_ps);
                }
                Err(e) => { self.tdr_win.status = format!("TDR Error: {e}"); }
            }
        }
    }

    fn open_skew_window(&mut self) {
        if let Some((idx, ds)) = self.datasets.iter().enumerate().rev()
            .find(|(_, d)| d.kind == DatasetKind::SingleEnded || d.kind == DatasetKind::MixedMode)
        {
            let n = ds.num_ports;
            self.skew_win.dataset_idx = idx;
            if let (true, Some(l)) = (ds.kind == DatasetKind::SingleEnded, self.current_victim_lane()) {
                self.skew_win.term_p_idx = l.rx_p * n + l.tx_p;
                self.skew_win.term_n_idx = l.rx_n * n + l.tx_n;
            } else if n >= 4 {
                self.skew_win.term_p_idx = 1 * n + 0;
                self.skew_win.term_n_idx = 3 * n + 2;
            } else if n >= 2 {
                self.skew_win.term_p_idx = 1 * n + 0;
                self.skew_win.term_n_idx = 0 * n + 1;
            } else {
                self.skew_win.term_p_idx = 0; self.skew_win.term_n_idx = 0;
            }
            self.skew_win.baudrate_gbd = (self.nyquist_ghz * 2.0).max(1.0);
            self.skew_win.f_r_ghz = (self.nyquist_ghz * 1.5).max(1.0);
            self.skew_win.fit_all_requested = true;
            self.skew_win.open = true;
            self.recompute_skew();
        } else { self.status_log = "Open a matrix S-parameter dataset for SKEW.".into(); }
    }

    fn recompute_skew(&mut self) {
        let vic_lane = self.current_victim_lane();
        if let Some(ds) = self.display_cache.get(self.skew_win.dataset_idx) {
            let max_i = ds.labels.len().saturating_sub(1);
            let tp = self.skew_win.term_p_idx.min(max_i);
            let tn = self.skew_win.term_n_idx.min(max_i);
            match compute_skew_and_eips(
                ds, vic_lane.as_ref(), tp, tn, self.skew_win.mode, self.skew_win.invert_sign,
                self.skew_win.baudrate_gbd, self.skew_win.f_t_ghz, self.skew_win.f_r_ghz,
            ) {
                Ok(out) => {
                    self.skew_win.points = out.curve_pts;
                    self.skew_win.avg_basic_unwrap_ps = out.avg_basic_unwrap_ps;
                    self.skew_win.avg_ieee_skew_ps = out.avg_ieee_skew_ps;
                    self.skew_win.eips_abs_ps = out.eips_abs_ps;
                    self.skew_win.eips_signed_ps = out.eips_signed_ps;
                    self.skew_win.mixed_mode_warning = out.mixed_mode_warning;
                    self.skew_win.status = format!("SKEW/EIPS computed ({} vs {}, {} pts)", ds.labels[tp], ds.labels[tn], self.skew_win.points.len());
                }
                Err(e) => { self.skew_win.status = format!("SKEW error: {e}"); }
            }
        }
    }
}
'@
[IO.File]::WriteAllText($mainPath, $mainPart1 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 5/8 complete (main.rs part 1 written)." -ForegroundColor Green
