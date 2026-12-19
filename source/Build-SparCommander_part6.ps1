# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part6.ps1
# ECO3 - Appends impl eframe::App (Subtitle, Output->ERL/Localization, Right ScrollArea::both(), Log 1-9 minor grid, Target Z f_min)

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 6/8 (eframe::App) ===" -ForegroundColor Cyan

$mainPath = (Resolve-Path (Join-Path $ProjectDir "src\main.rs")).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$mainPart2 = @'
impl eframe::App for SparCommanderApp {
    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        let win_dark = detect_windows_dark_mode();
        if win_dark != self.dark_mode {
            self.dark_mode = win_dark;
            Self::apply_theme_visuals(ctx, self.dark_mode);
        }

        let mut need_readout_refresh = false;
        let mut need_cache_rebuild = false;

        egui::TopBottomPanel::top("top_menu_bar").show(ctx, |ui| {
            ui.label(
                RichText::new("Created by Istvan Nagy for SERDES channel and PDN analysis of digital boards")
                    .strong()
                    .size(13.0),
            );
            ui.separator();

            egui::MenuBar::new().ui(ui, |ui| {
                ui.menu_button("File", |ui| {
                    if ui.button("Open...").on_hover_text("Open 2..32 port Touchstone files (.s2p .. .s32p) in RI, MA, or DB format.").clicked() {
                        ui.close();
                        self.open_touchstone_dialog();
                    }
                    ui.separator();
                    if ui.button("Clear All Datasets").clicked() {
                        ui.close();
                        self.datasets.clear();
                        self.display_cache.clear();
                        self.readout_lines.clear();
                        self.passivity_result_msg.clear();
                        self.causality_result_msg.clear();
                        self.localization_result_msg.clear();
                        self.deltal_result_msg.clear();
                        self.erl_result_msg.clear();
                        self.status_log = "Cleared all datasets.".into();
                    }
                    if ui.button("Exit").clicked() {
                        ctx.send_viewport_cmd(egui::ViewportCommand::Close);
                    }
                });

                ui.menu_button("Transformation", |ui| {
                    if ui.button("Port Re-numbering...").on_hover_text("Permutes port rows & columns and updates the Port-Numbering Assumption diagram.").clicked() {
                        ui.close();
                        self.init_port_renumber_dialog();
                    }
                    if ui.button("Single-ended to Mixed-Mode...").on_hover_text("Transforms SE N-port data into Mixed-Mode (SDD, SCC, SCD, SDC) with SDD1,1 enabled.").clicked() {
                        ui.close();
                        self.init_mixed_mode_dialog();
                    }
                    if ui.button("Derived S-parameters (FA, ILD/ILDD, ICR, PSXT)...").on_hover_text("Computes FA, ILD (SE) / ILDD (Differential), PSXT, and ICR.").clicked() {
                        ui.close();
                        self.init_derived_dialog();
                    }
                    if ui.button("Smooth (40-pt x2 Averaging)").on_hover_text("Applies a 40-sample moving average twice, padded at both ends with low-40 / high-40 averages during filtering only.").clicked() {
                        ui.close();
                        if let Some(ds) = self.current_matrix_dataset().cloned() {
                            match smooth_40_x2(&ds) {
                                Ok(out) => {
                                    self.status_log = format!("Applied 40-pt x2 smoothing -> '{}'.", out.name);
                                    self.push_dataset(out);
                                }
                                Err(e) => self.status_log = format!("Smooth error: {e}"),
                            }
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Cut Off (Inductive Trajectory)...").on_hover_text("Replaces VNA PDN noise above MHz threshold with a smooth inductive trajectory.").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() { self.dialog = ActiveDialog::CutOff; }
                        else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Scale (Multiply / Divide by N)...").on_hover_text("Scales S-parameter gain or PDN shunt impedance N times larger or smaller (for parallel/series VRM blocks).").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() { self.dialog = ActiveDialog::Scale; }
                        else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Expand Range...").on_hover_text("Extends frequency range preserving Linear or Logarithmic sampling.").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() { self.dialog = ActiveDialog::Expand; }
                        else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("SNR vs Frequency...").on_hover_text("Computes SNR = IL / (RL + NEXT + FEXT) in mV, displayed in dB.").clicked() {
                        ui.close();
                        self.init_snr_dialog();
                    }
                    if ui.button("Sweep (+/-10% Trace Z & IL)").on_hover_text("Generates 4 swept S-parameter datasets (+/-10% Ref Z0 header, 1.1x/0.9x transmission).").clicked() {
                        ui.close();
                        if let Some(ds) = self.current_matrix_dataset().cloned() {
                            let gid = self.next_sweep_group_id;
                            self.next_sweep_group_id += 1;
                            match generate_sweep(&ds, gid) {
                                Ok(list) => {
                                    for item in list { self.datasets.push(item); }
                                    self.active_dataset_idx = self.datasets.len() - 1;
                                    self.status_log = format!("Generated 4 Sweep datasets (Group #{gid}).");
                                    need_cache_rebuild = true;
                                    self.fit_all_requested = true;
                                    need_readout_refresh = true;
                                }
                                Err(e) => self.status_log = format!("Sweep error: {e}"),
                            }
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Deembedding...").on_hover_text("Basic or 2x-Thru fixture de-embedding for 2-port & 4-port coupled channels.").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() { self.dialog = ActiveDialog::Deembed; }
                        else { self.status_log = "Open a DUT matrix S-parameter file first.".into(); }
                    }
                    ui.separator();
                    if ui.button("S-to-Z Conversion (PDN Shunt Ohms)").on_hover_text("Converts 2-port VNA shunt-through S-parameters into PDN impedance Z_pdn = (Z0/2)*S21/(1-S21) in Ohms.").clicked() {
                        ui.close();
                        if let Some(ds) = self.current_matrix_dataset().cloned() {
                            match compute_shunt_pdn_z(&ds) {
                                Ok(zds) => {
                                    self.status_log = format!("Computed PDN Shunt Impedance -> '{}'.", zds.name);
                                    self.push_dataset(zds);
                                }
                                Err(e) => self.status_log = format!("S-to-Z error: {e}"),
                            }
                        } else { self.status_log = "Open a 2-port Touchstone (.s2p) file first.".into(); }
                    }
                });

                ui.menu_button("Output", |ui| {
                    if ui.button("Passivity Check").on_hover_text("Checks sigma_max(S(f)) <= 1 and reports passivity limit on Readouts panel.").clicked() {
                        ui.close();
                        if let Some(ds) = self.current_matrix_dataset().cloned() {
                            match check_passivity(&ds, 1e-4) {
                                Ok(rep) => {
                                    self.passivity_result_msg = rep.summary.clone();
                                    self.status_log = rep.summary;
                                    need_readout_refresh = true;
                                }
                                Err(e) => self.status_log = format!("Passivity error: {e}"),
                            }
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Causality Check...").on_hover_text("Checks IFFT precursor & Kramers-Kronig residual, reporting causal frequency on Readouts panel.").clicked() {
                        ui.close();
                        if let Some(ds) = self.current_matrix_dataset() {
                            self.causality_term_idx = if ds.num_ports >= 2 { 1 * ds.num_ports + 0 } else { 0 };
                            self.dialog = ActiveDialog::Causality;
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("ERL (Effective Return Loss)...").on_hover_text("Computes IEEE 802.3 Annex 93A.5 Effective Return Loss purely from S-parameters (no IBIS/SPICE).").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() {
                            self.erl_baud_gbd = (self.nyquist_ghz * 2.0).max(1.0);
                            self.dialog = ActiveDialog::Erl;
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Localization Check...").on_hover_text("Evaluates worst-case victim diff-pair leaked/received energy up to Nyquist with 5-grade rating (Very Good..Very Bad).").clicked() {
                        ui.close();
                        if self.current_matrix_dataset().is_some() {
                            self.loc_victim_lane = self.victim_lane_idx;
                            self.dialog = ActiveDialog::LocalizationCheck;
                        } else { self.status_log = "Open a matrix S-parameter file first.".into(); }
                    }
                    if ui.button("Save/Export (.S*P)").on_hover_text("Exports active dataset (or all 4 Sweep files) in QUCS-compatible DB+Deg single-tab Touchstone format.").clicked() {
                        ui.close();
                        self.save_export_dialog();
                    }
                    ui.separator();
                    if ui.button("Delta-L...").on_hover_text("Delta-L PCB loss extraction (Differential SDD21 or Single-Ended S21) using Long & Short traces.").clicked() {
                        ui.close();
                        if let Some(np) = self.current_matrix_dataset().map(|ds| ds.num_ports) {
                            self.deltal_nyq_ghz = self.nyquist_ghz;
                            self.deltal_use_diff = np >= 4;
                            self.deltal_term_idx = if np >= 2 { 1 * np + 0 } else { 0 };
                            self.dialog = ActiveDialog::DeltaL;
                        } else { self.status_log = "Open the Long trace S-parameter file first.".into(); }
                    }
                    if ui.button("TDR (Convolution Window)...").on_hover_text("Opens convolution-based TDR window with rise time, SE/Diff, Fit All, and H/V zoom.").clicked() {
                        ui.close();
                        self.open_tdr_window();
                    }
                    if ui.button("SKEW Window...").on_hover_text("Opens SKEW vs Frequency window with Unwrapped Phase Skew, IEEE Skew, and EIPS.").clicked() {
                        ui.close();
                        self.open_skew_window();
                    }
                });
            });
        });

        egui::TopBottomPanel::bottom("status_bar").show(ctx, |ui| {
            ui.horizontal(|ui| {
                ui.label(RichText::new("Status:").strong());
                ui.label(&self.status_log);
            });
        });

        egui::SidePanel::left("left_readout_panel")
            .default_width(305.0)
            .min_width(235.0)
            .max_width(470.0)
            .resizable(true)
            .show(ctx, |ui| {
                ui.heading("Nyquist & System Z0");
                ui.separator();

                ui.horizontal(|ui| {
                    ui.label("Nyquist (GHz):");
                    if ui.add(egui::DragValue::new(&mut self.nyquist_ghz).speed(0.1).range(0.0001..=200.0).fixed_decimals(4)).changed() {
                        need_readout_refresh = true;
                    }
                });

                ui.horizontal(|ui| {
                    if ui.checkbox(&mut self.use_custom_display_z0, "Display Ref Z0:").changed() {
                        need_cache_rebuild = true;
                        need_readout_refresh = true;
                    }
                    ui.add_enabled_ui(self.use_custom_display_z0, |ui| {
                        if ui.add(egui::DragValue::new(&mut self.display_ref_z0).speed(0.5).range(1.0..=500.0).fixed_decimals(2).suffix(" Ohm")).changed() {
                            need_cache_rebuild = true;
                            need_readout_refresh = true;
                        }
                    });
                });

                if let Some(spec_nyq) = spec_nyquist_ghz(self.selected_spec, &self.jesd_cfg) {
                    ui.horizontal(|ui| {
                        ui.label(format!("Spec Nyq: {:.4} GHz", spec_nyq));
                        if ui.small_button("Use Spec Nyq").clicked() {
                            self.nyquist_ghz = spec_nyq;
                            need_readout_refresh = true;
                        }
                    });
                }

                ui.separator();
                ui.label(RichText::new("Readouts & Worst-Case Margins:").strong());

                let text_dump = if self.readout_lines.is_empty() {
                    "No visible curves.\nOpen a file and select curves on the right tree.".to_string()
                } else {
                    self.readout_lines.join("\n")
                };

                let num_ports = self.current_matrix_dataset().map(|d| d.num_ports).unwrap_or(0);
                let ro_rows = if num_ports > 2 { 15 } else { 26 };

                egui::ScrollArea::vertical().id_salt("readout_scroll").max_height(if num_ports > 2 { 255.0 } else { 520.0 }).show(ui, |ui| {
                    let mut ro_text = text_dump.clone();
                    ui.add(
                        egui::TextEdit::multiline(&mut ro_text)
                            .font(egui::TextStyle::Monospace)
                            .desired_width(f32::INFINITY)
                            .desired_rows(ro_rows)
                            .interactive(false),
                    );
                });

                if num_ports > 2 {
                    ui.separator();
                    ui.label(RichText::new("Port-Numbering Assumption:").strong());
                    let prev_pm = self.port_mode;
                    egui::ComboBox::from_id_salt("port_mode_cb")
                        .selected_text(self.port_mode.label())
                        .width(275.0)
                        .show_ui(ui, |ui| {
                            for &pm in PortNumberingMode::all() {
                                ui.selectable_value(&mut self.port_mode, pm, pm.label());
                            }
                        });
                    if self.port_mode != prev_pm { need_readout_refresh = true; }

                    let lanes = self.current_diff_lanes();
                    if lanes.len() > 1 {
                        ui.horizontal(|ui| {
                            ui.label("Victim Pair:");
                            let vic_i = self.victim_lane_idx.min(lanes.len() - 1);
                            let vl = &lanes[vic_i];
                            let cur_txt = format!("Lane {} (p{}+/p{}- => p{}+/p{}-)", vic_i + 1, vl.tx_p + 1, vl.tx_n + 1, vl.rx_p + 1, vl.rx_n + 1);
                            egui::ComboBox::from_id_salt("vic_lane_cb").selected_text(cur_txt).width(205.0).show_ui(ui, |ui| {
                                for (li, l) in lanes.iter().enumerate() {
                                    let lbl = format!("Lane {} (p{}+/p{}- => p{}+/p{}-)", li + 1, l.tx_p + 1, l.tx_n + 1, l.rx_p + 1, l.rx_n + 1);
                                    ui.selectable_value(&mut self.victim_lane_idx, li, lbl);
                                }
                            });
                        });
                    }

                    egui::ScrollArea::vertical().id_salt("port_map_scroll").max_height(135.0).show(ui, |ui| {
                        let mut diag = String::new();
                        let vic_i = self.victim_lane_idx.min(lanes.len().saturating_sub(1));
                        let mut agg_k = 1usize;
                        for (li, l) in lanes.iter().enumerate() {
                            let role = if li == vic_i {
                                "vic".to_string()
                            } else {
                                let s = format!("agg{agg_k}");
                                agg_k += 1;
                                s
                            };
                            diag.push_str(&format!(
                                "p{}+/p{}-  =====>  p{}+/p{}- ({role})\n",
                                l.tx_p + 1, l.tx_n + 1, l.rx_p + 1, l.rx_n + 1
                            ));
                        }
                        if diag.is_empty() { diag = "Odd/even port count < 4.".into(); }
                        ui.label(RichText::new(diag).monospace().size(11.5));
                    });
                }
            });

        egui::SidePanel::right("right_curve_tree")
            .default_width(250.0)
            .min_width(180.0)
            .max_width(480.0)
            .resizable(true)
            .show(ctx, |ui| {
                ui.set_clip_rect(ui.max_rect());
                ui.horizontal(|ui| {
                    ui.heading("Curve Selector");
                    ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                        if ui.button("Global All Off").on_hover_text("Turn off all curves across all loaded datasets.").clicked() {
                            for ds in &mut self.datasets {
                                for v in &mut ds.visible { *v = false; }
                            }
                            need_cache_rebuild = true;
                            need_readout_refresh = true;
                        }
                    });
                });
                ui.separator();

                if self.datasets.is_empty() {
                    ui.label("No datasets loaded.");
                } else {
                    egui::ScrollArea::both().id_salt("curve_tree_scroll").show(ui, |ui| {
                        let mut changed = false;
                        let mut active_pick = self.active_dataset_idx.min(self.datasets.len().saturating_sub(1));
                        let n_ds = self.datasets.len();

                        for ds_idx in 0..n_ds {
                            let ds_name = self.datasets[ds_idx].name.clone();
                            let is_active = ds_idx == active_pick;
                            let header_text = if is_active { format!("* {ds_name}") } else { ds_name };

                            egui::CollapsingHeader::new(RichText::new(header_text).strong())
                                .id_salt(format!("ds_tree_{ds_idx}"))
                                .default_open(true)
                                .show(ui, |ui| {
                                    ui.horizontal(|ui| {
                                        if ui.selectable_label(is_active, "Active").clicked() { active_pick = ds_idx; }
                                        if ui.small_button("All Off").clicked() {
                                            for v in &mut self.datasets[ds_idx].visible { *v = false; }
                                            changed = true;
                                        }
                                        if ui.small_button("All On").clicked() {
                                            for v in &mut self.datasets[ds_idx].visible { *v = true; }
                                            changed = true;
                                        }
                                    });

                                    let ds = &mut self.datasets[ds_idx];
                                    let count = ds.curve_count();
                                    for ci in 0..count {
                                        let lbl = ds.labels[ci].clone();
                                        if ui.checkbox(&mut ds.visible[ci], lbl).changed() { changed = true; }
                                    }
                                });
                        }
                        self.active_dataset_idx = active_pick;
                        if changed {
                            need_cache_rebuild = true;
                            need_readout_refresh = true;
                        }
                    });
                }
            });

        if need_cache_rebuild {
            self.rebuild_display_cache();
        }

        egui::CentralPanel::default().show(ctx, |ui| {
            ui.horizontal(|ui| {
                ui.label(RichText::new("X:").strong());
                if ui.radio_value(&mut self.x_scale, AxisScale::Linear, "Lin").changed() { self.fit_all_requested = true; }
                if ui.radio_value(&mut self.x_scale, AxisScale::Log, "Log").changed() { self.fit_all_requested = true; }
                ui.separator();
                ui.label(RichText::new("Y:").strong());
                if ui.radio_value(&mut self.y_scale, AxisScale::Linear, "Lin").changed() { self.fit_all_requested = true; }
                if ui.radio_value(&mut self.y_scale, AxisScale::Log, "Log").changed() { self.fit_all_requested = true; }
                ui.separator();
                if ui.button("Fit All").on_hover_text("Reset zoom and stretch X/Y independently to fit all visible curves.").clicked() {
                    self.fit_all_requested = true;
                }
                ui.label("Zoom H:");
                if ui.small_button("+").on_hover_text("Zoom in horizontally (or Shift+Scroll)").clicked() { self.zoom_h_factor = Some(0.7); }
                if ui.small_button("-").on_hover_text("Zoom out horizontally (or Shift+Scroll)").clicked() { self.zoom_h_factor = Some(1.42); }
                ui.label("V:");
                if ui.small_button("+").on_hover_text("Zoom in vertically (or Alt+Scroll)").clicked() { self.zoom_v_factor = Some(0.7); }
                if ui.small_button("-").on_hover_text("Zoom out vertically (or Alt+Scroll)").clicked() { self.zoom_v_factor = Some(1.42); }
            });

            ui.horizontal_wrapped(|ui| {
                ui.label(RichText::new("Limit Standard:").strong());
                let prev_spec = self.selected_spec;
                egui::ComboBox::from_id_salt("limit_std_combo")
                    .selected_text(self.selected_spec.label())
                    .width(235.0)
                    .show_ui(ui, |ui| {
                        for &std_opt in SpecStandard::all() {
                            ui.selectable_value(&mut self.selected_spec, std_opt, std_opt.label());
                        }
                    });
                if self.selected_spec != prev_spec { need_readout_refresh = true; }

                if self.selected_spec == SpecStandard::TargetImpedance {
                    ui.label("Z (Ohm):");
                    if ui.add(egui::TextEdit::singleline(&mut self.target_z_cfg.text_buf).desired_width(68.0)).changed() {
                        if let Ok(v) = self.target_z_cfg.text_buf.trim().parse::<f64>() {
                            if v.is_finite() && v > 0.0 { self.target_z_cfg.target_z_ohms = v; need_readout_refresh = true; }
                        }
                    }
                    ui.label("Fmax (MHz):");
                    if ui.add(egui::DragValue::new(&mut self.target_z_cfg.f_max_mhz).speed(5.0).range(0.01..=200_000.0).fixed_decimals(2)).changed() {
                        need_readout_refresh = true;
                    }
                } else if self.selected_spec == SpecStandard::SingleVia {
                    ui.label("Diff-RL (dB):");
                    if ui.add(egui::DragValue::new(&mut self.single_via_cfg.diff_rl_db).speed(0.25).range(-60.0..=-1.0).fixed_decimals(2)).changed() {
                        need_readout_refresh = true;
                    }
                } else {
                    ui.label(RichText::new("Curve:").strong());
                    let prev_curve = self.selected_limit_curve;
                    egui::ComboBox::from_id_salt("limit_curve_combo")
                        .selected_text(self.selected_limit_curve.label())
                        .width(175.0)
                        .show_ui(ui, |ui| {
                            for &c_opt in LimitCurveType::all() {
                                ui.selectable_value(&mut self.selected_limit_curve, c_opt, c_opt.label());
                            }
                        });
                    if self.selected_limit_curve != prev_curve { need_readout_refresh = true; }
                    if self.selected_spec.is_jesd() && ui.button("JESD204 Rate/Mod...").clicked() {
                        self.dialog = ActiveDialog::JesdConfig;
                    } else if self.selected_spec == SpecStandard::UserDefined && ui.button("Edit Points (1-5)...").clicked() {
                        self.dialog = ActiveDialog::UserLimitPoints;
                    }
                    if self.selected_spec.is_standard_channel_spec() {
                        ui.label("IL%:");
                        if ui.add(egui::DragValue::new(&mut self.link_budget_cfg.il_budget_pct).speed(1.0).range(1.0..=300.0).fixed_decimals(1)).changed() {
                            need_readout_refresh = true;
                        }
                        ui.label("RL Shift(dB):");
                        if ui.add(egui::DragValue::new(&mut self.link_budget_cfg.rl_offset_db).speed(0.25).range(-30.0..=20.0).fixed_decimals(1))
                            .on_hover_text("Negative = tighter RL (e.g. -5 dB), Positive = relaxed RL (e.g. +2 dB).")
                            .changed()
                        {
                            need_readout_refresh = true;
                        }
                    }
                }
            });

            if let Some(note) = spec_limit_provenance_note(self.selected_spec, self.selected_limit_curve, &self.jesd_cfg) {
                ui.colored_label(
                    if self.dark_mode { Color32::from_rgb(255, 210, 120) } else { Color32::from_rgb(165, 80, 0) },
                    note,
                );
            }

            ui.separator();

            if need_readout_refresh { self.recompute_nyquist_readouts(); }

            let y_is_impedance = self.has_visible_impedance_only();
            let plot_bg = if self.dark_mode { Color32::BLACK } else { Color32::WHITE };
            let grid_col = if self.dark_mode { Color32::from_gray(55) } else { Color32::from_gray(190) };
            let mut frame_style = (*ctx.style()).clone();
            frame_style.visuals.extreme_bg_color = plot_bg;
            frame_style.visuals.window_fill = plot_bg;
            frame_style.visuals.panel_fill = plot_bg;
            frame_style.visuals.widgets.noninteractive.bg_stroke.color = grid_col;

            let (shift_down, alt_down, scroll_y) = ctx.input(|i| (i.modifiers.shift, i.modifiers.alt, i.smooth_scroll_delta.y));
            let fit_req = self.fit_all_requested;
            let mut zh = self.zoom_h_factor;
            let mut zv = self.zoom_v_factor;
            self.fit_all_requested = false;
            self.zoom_h_factor = None;
            self.zoom_v_factor = None;

            ui.scope(|ui| {
                ui.set_style(frame_style);

                let x_label = if self.x_scale == AxisScale::Log { "Frequency (Log Scale)" } else { "Frequency (GHz)" };
                let y_label = if y_is_impedance {
                    if self.y_scale == AxisScale::Log { "Impedance (Log Scale)" } else { "Impedance (Ohms)" }
                } else if self.y_scale == AxisScale::Log { "Magnitude (Log Scale)" } else { "Magnitude (dB)" };

                let x_scale_mode = self.x_scale;
                let y_scale_mode = self.y_scale;
                let transform_pt = move |p: [f64; 2]| -> Option<[f64; 2]> {
                    if !p[0].is_finite() || !p[1].is_finite() { return None; }
                    let x = match x_scale_mode {
                        AxisScale::Linear => p[0],
                        AxisScale::Log => if p[0] > 1e-12 { p[0].log10() } else { return None; },
                    };
                    let y = match y_scale_mode {
                        AxisScale::Linear => p[1],
                        AxisScale::Log => if p[1].abs() > 1e-12 { p[1].abs().log10() } else { return None; },
                    };
                    if x.is_finite() && y.is_finite() { Some([x, y]) } else { None }
                };

                let inv_x = move |vx: f64| -> f64 { match x_scale_mode { AxisScale::Linear => vx, AxisScale::Log => 10f64.powf(vx.clamp(-12.0, 12.0)) } };
                let inv_y = move |vy: f64| -> f64 { match y_scale_mode { AxisScale::Linear => vy, AxisScale::Log => 10f64.powf(vy.clamp(-12.0, 12.0)) } };

                let mut f_min_data = f64::INFINITY;
                let mut f_max = self.nyquist_ghz * 1.5;
                let mut y_max_data = f64::NEG_INFINITY;
                for ds in &self.display_cache {
                    if let (Some(&lo), Some(&hi)) = (ds.freqs_hz.first(), ds.freqs_hz.last()) {
                        let lo_ghz = lo / 1e9;
                        if lo_ghz > 0.0 { f_min_data = f_min_data.min(lo_ghz); }
                        else if ds.freqs_hz.len() > 1 && ds.freqs_hz[1] > 0.0 { f_min_data = f_min_data.min(ds.freqs_hz[1] / 1e9); }
                        f_max = f_max.max(hi / 1e9);
                    }
                    for ci in 0..ds.curve_count() {
                        if ds.visible[ci] {
                            for p in ds.curve_xy_for_display(ci) {
                                if p[1].is_finite() { y_max_data = y_max_data.max(p[1]); }
                            }
                        }
                    }
                }
                let f_min = if f_min_data.is_finite() { f_min_data.max(1e-12) } else { 0.05 };
                let upward_ceil = if y_max_data.is_finite() && y_max_data > self.target_z_cfg.target_z_ohms {
                    Some(y_max_data * 2.0)
                } else {
                    Some(self.target_z_cfg.target_z_ohms * 100.0)
                };

                let mut plot = Plot::new("main_spar_plot")
                    .legend(Legend::default())
                    .x_axis_label(x_label)
                    .y_axis_label(y_label)
                    .show_grid(true)
                    
                    .allow_drag(true)
                    .allow_zoom(true)
                    .allow_scroll(!(shift_down || alt_down))
                    .x_axis_formatter(move |mark, _range| {
                        let f = inv_x(mark.value);
                        if x_scale_mode == AxisScale::Log { format_freq_ghz(f) } else { format!("{:.3}", f) }
                    })
                    .y_axis_formatter(move |mark, _range| {
                        let v = inv_y(mark.value);
                        if y_is_impedance { format_impedance_ohms(v) }
                        else if y_scale_mode == AxisScale::Log { format!("{:.4}", v) }
                        else { format!("{:.2}", v) }
                    })
                    .coordinates_formatter(
                        Corner::LeftTop,
                        CoordinatesFormatter::new(move |pt, _| {
                            let f_str = format_freq_ghz(inv_x(pt.x));
                            let v = inv_y(pt.y);
                            let v_str = if y_is_impedance { format_impedance_ohms(v) } else { format!("{:.3}", v) };
                            format!("Cursor: f = {f_str}, val = {v_str}")
                        }),
                    );

                if x_scale_mode == AxisScale::Log { plot = plot.x_grid_spacer(log10_grid_marks); }
                if y_scale_mode == AxisScale::Log { plot = plot.y_grid_spacer(log10_grid_marks); }
                if fit_req { plot = plot.auto_bounds([true, true]); }

                plot.show(ui, |plot_ui| {
                    let mut min_x = f64::INFINITY;
                    let mut max_x = f64::NEG_INFINITY;
                    let mut min_y = f64::INFINITY;
                    let mut max_y = f64::NEG_INFINITY;
                    let mut track = |pts: &[[f64; 2]]| {
                        for p in pts {
                            if p[0].is_finite() && p[1].is_finite() {
                                min_x = min_x.min(p[0]); max_x = max_x.max(p[0]);
                                min_y = min_y.min(p[1]); max_y = max_y.max(p[1]);
                            }
                        }
                    };

                    if let Some(nx) = transform_pt([self.nyquist_ghz, 1.0]) {
                        let nyq_col = if self.dark_mode { Color32::from_rgb(175, 175, 175) } else { Color32::from_rgb(110, 110, 110) };
                        plot_ui.vline(VLine::new("Nyquist", nx[0]).color(nyq_col).style(LineStyle::Dashed { length: 6.0 }));
                    }

                    let mut color_idx = 0usize;
                    for ds in &self.display_cache {
                        for ci in 0..ds.curve_count() {
                            if !ds.visible[ci] { color_idx += 1; continue; }
                            let base_col = curve_palette_light(color_idx);
                            let col = if self.dark_mode { invert_rgb(base_col) } else { base_col };
                            color_idx += 1;
                            let mapped: Vec<[f64; 2]> = ds.curve_xy_for_display(ci).into_iter().filter_map(transform_pt).collect();
                            if !mapped.is_empty() {
                                track(&mapped);
                                plot_ui.line(Line::new(format!("{} | {}", ds.labels[ci], ds.name), PlotPoints::new(mapped)).color(col).width(1.8));
                            }
                        }
                    }

                    let limits = sample_limit_curves(
                        self.selected_spec, self.selected_limit_curve, &self.jesd_cfg,
                        &self.target_z_cfg, &self.single_via_cfg, &self.link_budget_cfg,
                        &self.user_limit_pts, self.nyquist_ghz, f_min, f_max, upward_ceil,
                    );
                    let lim_col = if self.dark_mode { invert_rgb(Color32::from_rgb(200, 0, 0)) } else { Color32::from_rgb(200, 0, 0) };
                    for (lname, lpts) in limits {
                        let mapped: Vec<[f64; 2]> = lpts.into_iter().filter_map(transform_pt).collect();
                        if !mapped.is_empty() {
                            track(&mapped);
                            plot_ui.line(Line::new(lname, PlotPoints::new(mapped)).color(lim_col).style(LineStyle::Dashed { length: 8.0 }).width(2.0));
                        }
                    }

                    if fit_req && min_x.is_finite() && max_x.is_finite() && min_y.is_finite() && max_y.is_finite() {
                        let dx = (max_x - min_x).max(1e-6);
                        let dy = (max_y - min_y).max(1e-6);
                        plot_ui.set_plot_bounds(PlotBounds::from_min_max([min_x - 0.04 * dx, min_y - 0.06 * dy], [max_x + 0.04 * dx, max_y + 0.06 * dy]));
                    }

                    if plot_ui.response().hovered() && scroll_y.abs() > 0.1 {
                        let fac = (1.0 - scroll_y * 0.002).clamp(0.5, 1.8) as f64;
                        if shift_down { zh = Some(zh.unwrap_or(1.0) * fac); }
                        if alt_down { zv = Some(zv.unwrap_or(1.0) * fac); }
                    }

                    if zh.is_some() || zv.is_some() {
                        let b = plot_ui.plot_bounds();
                        if b.min()[0].is_finite() && b.max()[0].is_finite() && b.min()[1].is_finite() && b.max()[1].is_finite() {
                            let cx = 0.5 * (b.min()[0] + b.max()[0]);
                            let cy = 0.5 * (b.min()[1] + b.max()[1]);
                            let hx = (0.5 * (b.max()[0] - b.min()[0]) * zh.unwrap_or(1.0)).max(1e-9);
                            let hy = (0.5 * (b.max()[1] - b.min()[1]) * zv.unwrap_or(1.0)).max(1e-9);
                            plot_ui.set_plot_bounds(PlotBounds::from_min_max([cx - hx, cy - hy], [cx + hx, cy + hy]));
                        }
                    }
                });
            });
        });

        self.show_dialogs(ctx);
        self.show_tdr_window(ctx);
        self.show_skew_window(ctx);
    }
}
'@
[IO.File]::AppendAllText($mainPath, $mainPart2 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 6/8 complete (eframe::App appended)." -ForegroundColor Green
