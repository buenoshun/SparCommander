# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part7.ps1
# ECO3 - Appends show_dialogs (Scale by N, CutOff MHz, Localization Check <= Nyq, ERL, Delta-L, SNR) and show_tdr_window

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 7/8 (Dialogs & TDR Window) ===" -ForegroundColor Cyan

$mainPath = (Resolve-Path (Join-Path $ProjectDir "src\main.rs")).Path
$utf8NoBom = New-Object System.Text.UTF8Encoding $false

$mainPart3 = @'
impl SparCommanderApp {
    fn show_dialogs(&mut self, ctx: &egui::Context) {
        let mut close_dialog = false;
        let mut refresh_readouts = false;

        match self.dialog.clone() {
            ActiveDialog::None => {}

            ActiveDialog::PortRenumber => {
                egui::Window::new("Port Re-numbering").collapsible(false).resizable(false).show(ctx, |ui| {
                    let n = self.renumber_map.len();
                    ui.label("Select which Original Port becomes each New Port:");
                    ui.separator();
                    egui::Grid::new("renum_grid").num_columns(2).show(ui, |ui| {
                        for new_p in 0..n {
                            ui.label(format!("New Port {}  <--  Original Port:", new_p + 1));
                            egui::ComboBox::from_id_salt(format!("renum_cb_{new_p}"))
                                .selected_text(format!("Port {}", self.renumber_map[new_p] + 1))
                                .show_ui(ui, |ui| {
                                    for old_p in 0..n {
                                        ui.selectable_value(&mut self.renumber_map[new_p], old_p, format!("Port {}", old_p + 1));
                                    }
                                });
                            ui.end_row();
                        }
                    });
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Apply").clicked() {
                            if let Some(ds) = self.current_matrix_dataset().cloned() {
                                match renumber_ports(&ds, &self.renumber_map) {
                                    Ok(out) => {
                                        if self.port_perm.len() == n {
                                            let mut inv_map = vec![0usize; n];
                                            for (new_p, &old_p) in self.renumber_map.iter().enumerate() {
                                                if old_p < n { inv_map[old_p] = new_p; }
                                            }
                                            self.port_perm = self.port_perm.iter().map(|&op| inv_map[op]).collect();
                                        }
                                        self.status_log = format!("Port re-numbering applied -> '{}'.", out.name);
                                        self.push_dataset(out);
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Renumber error: {e}"),
                                }
                            }
                        }
                        if ui.button("Cancel").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::MixedMode => {
                egui::Window::new("Single-Ended to Mixed-Mode").collapsible(false).resizable(false).show(ctx, |ui| {
                    let n = self.mm_pairs.len() * 2;
                    ui.label("Assign differential pairs (+ / -) for Mixed-Mode conversion:");
                    ui.separator();
                    for (pi, pair) in self.mm_pairs.iter_mut().enumerate() {
                        ui.horizontal(|ui| {
                            ui.label(format!("Diff Pair {}:", pi + 1));
                            egui::ComboBox::from_id_salt(format!("mm_p_{pi}")).selected_text(format!("Port {}", pair.0 + 1)).show_ui(ui, |ui| {
                                for p in 0..n { ui.selectable_value(&mut pair.0, p, format!("Port {}", p + 1)); }
                            });
                            ui.label("+ / -");
                            egui::ComboBox::from_id_salt(format!("mm_n_{pi}")).selected_text(format!("Port {}", pair.1 + 1)).show_ui(ui, |ui| {
                                for p in 0..n { ui.selectable_value(&mut pair.1, p, format!("Port {}", p + 1)); }
                            });
                        });
                    }
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Convert to Mixed-Mode").clicked() {
                            if let Some(ds) = self.current_matrix_dataset().cloned() {
                                match to_mixed_mode(&ds, &self.mm_pairs) {
                                    Ok(out) => {
                                        self.status_log = format!("Converted to Mixed-Mode -> '{}' (SDD1,1 enabled).", out.name);
                                        self.push_dataset(out);
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Mixed-Mode error: {e}"),
                                }
                            }
                        }
                        if ui.button("Cancel").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::DerivedSparam => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    let n = ds.num_ports;
                    egui::Window::new("Derived S-parameters (FA, ILD/ILDD, PSXT, ICR)")
                        .collapsible(false)
                        .resizable(true)
                        .show(ctx, |ui| {
                            ui.horizontal(|ui| {
                                ui.label("Mode:");
                                ui.radio_value(&mut self.derived_is_diff, false, "Single-Ended (S21 -> ILD)");
                                ui.radio_value(&mut self.derived_is_diff, true, "Differential (SDD21 -> ILDD)");
                            });
                            ui.horizontal(|ui| {
                                ui.label("Output (Victim RX):");
                                egui::ComboBox::from_id_salt("der_rx").selected_text(format!("Port/Pair {}", self.derived_rx + 1)).show_ui(ui, |ui| {
                                    for p in 0..n { ui.selectable_value(&mut self.derived_rx, p, format!("Port/Pair {}", p + 1)); }
                                });
                                ui.label("Input (Victim TX):");
                                egui::ComboBox::from_id_salt("der_tx").selected_text(format!("Port/Pair {}", self.derived_tx + 1)).show_ui(ui, |ui| {
                                    for p in 0..n { ui.selectable_value(&mut self.derived_tx, p, format!("Port/Pair {}", p + 1)); }
                                });
                            });
                            ui.horizontal(|ui| {
                                ui.label("FA Formula:");
                                egui::ComboBox::from_id_salt("der_fa_fmt").selected_text(self.derived_fa_formula.label()).show_ui(ui, |ui| {
                                    for f in [FaFormula::SkinDielectric, FaFormula::PolySqrtAndLinear, FaFormula::Poly4Term] {
                                        ui.selectable_value(&mut self.derived_fa_formula, f, f.label());
                                    }
                                });
                            });
                            ui.horizontal(|ui| {
                                ui.checkbox(&mut self.derived_inc_fa, if self.derived_is_diff { "FA_DD" } else { "FA" });
                                ui.checkbox(&mut self.derived_inc_ild, if self.derived_is_diff { "ILDD" } else { "ILD" });
                                ui.checkbox(&mut self.derived_inc_psxt, if self.derived_is_diff { "PSXT_DD" } else { "PSXT" });
                                ui.checkbox(&mut self.derived_inc_icr, if self.derived_is_diff { "ICR_DD" } else { "ICR" });
                            });
                            if self.derived_inc_psxt || self.derived_inc_icr {
                                ui.separator();
                                ui.label("Select Aggressor Crosstalk Terms:");
                                egui::ScrollArea::vertical().max_height(140.0).show(ui, |ui| {
                                    ui.horizontal_wrapped(|ui| {
                                        for (idx, lbl) in ds.labels.iter().enumerate() {
                                            if idx < self.derived_aggressors.len() {
                                                ui.checkbox(&mut self.derived_aggressors[idx], lbl);
                                            }
                                        }
                                    });
                                });
                            }
                            ui.separator();
                            ui.horizontal(|ui| {
                                if ui.button("Compute").clicked() {
                                    let aggr: Vec<usize> = self.derived_aggressors.iter().enumerate().filter(|(_, &on)| on).map(|(i, _)| i).collect();
                                    let opts = DerivedOpts {
                                        victim_rx_idx: self.derived_rx,
                                        victim_tx_idx: self.derived_tx,
                                        aggressor_term_idxs: aggr,
                                        fa_formula: self.derived_fa_formula,
                                        is_differential: self.derived_is_diff,
                                        include_fa: self.derived_inc_fa,
                                        include_ild: self.derived_inc_ild,
                                        include_psxt: self.derived_inc_psxt,
                                        include_icr: self.derived_inc_icr,
                                    };
                                    match compute_derived(&ds, &opts) {
                                        Ok(out) => {
                                            self.status_log = format!("Computed derived curves -> '{}'.", out.name);
                                            self.push_dataset(out);
                                            close_dialog = true;
                                        }
                                        Err(e) => self.status_log = format!("Derived error: {e}"),
                                    }
                                }
                                if ui.button("Cancel").clicked() { close_dialog = true; }
                            });
                        });
                } else { close_dialog = true; }
            }

            ActiveDialog::LocalizationCheck => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    let lanes = self.current_diff_lanes();
                    egui::Window::new("Localization Check (Worst-Case <= Nyquist)").collapsible(false).resizable(false).show(ctx, |ui| {
                        ui.label(format!("Evaluates victim boundary energy loss/reception up to Nyquist ({:.3} GHz).", self.nyquist_ghz));
                        ui.separator();
                        ui.label("Structure Type:");
                        ui.radio_value(&mut self.loc_structure, LocalizationStructure::ViaDiscontinuity, "Via / Launch / Discontinuity (Total Leaked Power)");
                        ui.radio_value(&mut self.loc_structure, LocalizationStructure::WholeChannel, "Whole Channel (Excess Loss above Fitted Attenuation)");

                        if lanes.len() > 1 {
                            ui.horizontal(|ui| {
                                ui.label("Victim Diff-Pair:");
                                let vi = self.loc_victim_lane.min(lanes.len() - 1);
                                let l = &lanes[vi];
                                let txt = format!("Lane {} (p{}+/p{}- => p{}+/p{}-)", vi + 1, l.tx_p + 1, l.tx_n + 1, l.rx_p + 1, l.rx_n + 1);
                                egui::ComboBox::from_id_salt("loc_vic_cb").selected_text(txt).show_ui(ui, |ui| {
                                    for (li, ln) in lanes.iter().enumerate() {
                                        let lbl = format!("Lane {} (p{}+/p{}- => p{}+/p{}-)", li + 1, ln.tx_p + 1, ln.tx_n + 1, ln.rx_p + 1, ln.rx_n + 1);
                                        ui.selectable_value(&mut self.loc_victim_lane, li, lbl);
                                    }
                                });
                            });
                        }
                        ui.checkbox(&mut self.loc_plot_curve, "Also add victim P_leak (%) curve to plot");
                        ui.separator();
                        ui.horizontal(|ui| {
                            if ui.button("Run Localization Check").clicked() {
                                let chosen_lane = lanes.get(self.loc_victim_lane).or_else(|| lanes.first());
                                let vic_lbl = if let Some(l) = chosen_lane {
                                    format!("Lane{}(p{}+/p{}-)", self.loc_victim_lane + 1, l.tx_p + 1, l.tx_n + 1)
                                } else {
                                    "Port1".to_string()
                                };
                                match check_localization(&ds, chosen_lane, &vic_lbl, self.loc_structure, self.nyquist_ghz, self.loc_plot_curve) {
                                    Ok(rep) => {
                                        self.localization_result_msg = rep.summary.clone();
                                        self.status_log = rep.summary;
                                        if let Some(c) = rep.leak_curve {
                                            self.push_dataset(c);
                                        } else {
                                            refresh_readouts = true;
                                        }
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Localization error: {e}"),
                                }
                            }
                            if ui.button("Cancel").clicked() { close_dialog = true; }
                        });
                    });
                } else { close_dialog = true; }
            }

            ActiveDialog::CutOff => {
                egui::Window::new("Cut Off (PDN Inductive Trajectory)").collapsible(false).resizable(false).show(ctx, |ui| {
                    ui.horizontal(|ui| {
                        ui.label("Cutoff Frequency Threshold (MHz):");
                        ui.add(egui::DragValue::new(&mut self.cutoff_mhz).speed(0.1).range(0.001..=100_000.0).fixed_decimals(3));
                    });
                    ui.checkbox(&mut self.cutoff_pdn_shunt, "2-port Shunt-Through PDN Inductive Model (Z = R + jwLeff)");
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Apply").clicked() {
                            if let Some(ds) = self.current_matrix_dataset().cloned() {
                                match cutoff_inductive_mhz(&ds, self.cutoff_mhz, self.cutoff_pdn_shunt) {
                                    Ok(out) => {
                                        self.status_log = format!("Applied Cut-Off > {:.3} MHz -> '{}'.", self.cutoff_mhz, out.name);
                                        self.push_dataset(out);
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Cut-off error: {e}"),
                                }
                            }
                        }
                        if ui.button("Cancel").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::Scale => {
                egui::Window::new("Scale by Factor N (VRM Parallel / Series)").collapsible(false).resizable(false).show(ctx, |ui| {
                    ui.horizontal(|ui| {
                        ui.label("Multiplier N:");
                        ui.add(egui::DragValue::new(&mut self.scale_n).speed(0.1).range(0.001..=10_000.0).fixed_decimals(3));
                        ui.radio_value(&mut self.scale_larger, true, "Larger (x N)");
                        ui.radio_value(&mut self.scale_larger, false, "Smaller (/ N)");
                    });
                    let eff = if self.scale_larger { self.scale_n } else { 1.0 / self.scale_n.max(1e-9) };
                    ui.label(format!("Effective linear factor: {eff:.5}x"));
                    ui.separator();
                    ui.radio_value(&mut self.scale_mode, ScaleMode::ShuntImpedance, "PDN Shunt Impedance Scaling (Z_new = Z * factor)");
                    ui.radio_value(&mut self.scale_mode, ScaleMode::TransmissionOnly, "Transmission Sij (i!=j) Scaling");
                    ui.radio_value(&mut self.scale_mode, ScaleMode::AllTerms, "All S-Matrix Terms Scaling");
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Apply").clicked() {
                            if let Some(ds) = self.current_matrix_dataset().cloned() {
                                match scale_by_factor(&ds, self.scale_n, self.scale_larger, self.scale_mode) {
                                    Ok(out) => {
                                        self.status_log = format!("Scaled by {eff:.4}x -> '{}'.", out.name);
                                        self.push_dataset(out);
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Scale error: {e}"),
                                }
                            }
                        }
                        if ui.button("Cancel").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::Expand => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    let (_, _, desc) = detect_freq_grid_description(&ds.freqs_hz);
                    egui::Window::new("Expand Frequency Range (Auto Grid)").collapsible(false).resizable(false).show(ctx, |ui| {
                        ui.label(format!("Detected Data Sampling: {desc}"));
                        ui.horizontal(|ui| {
                            ui.label("New Max Frequency (GHz):");
                            ui.add(egui::DragValue::new(&mut self.expand_max_ghz).speed(0.5).range(1.0..=250.0));
                        });
                        ui.separator();
                        ui.horizontal(|ui| {
                            if ui.button("Expand").clicked() {
                                match expand_range(&ds, self.expand_max_ghz) {
                                    Ok(out) => {
                                        self.status_log = format!("Expanded range to {:.2} GHz ({desc}) -> '{}'.", self.expand_max_ghz, out.name);
                                        self.push_dataset(out);
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Expand error: {e}"),
                                }
                            }
                            if ui.button("Cancel").clicked() { close_dialog = true; }
                        });
                    });
                } else { close_dialog = true; }
            }

            ActiveDialog::Snr => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    egui::Window::new("SNR vs Frequency [IL / (RL + NEXT + FEXT) in mV]")
                        .collapsible(false).resizable(true).default_size([640.0, 520.0]).min_size([420.0, 320.0])
                        .show(ctx, |ui| {
                            ui.horizontal_wrapped(|ui| {
                                ui.label("IL Term:");
                                egui::ComboBox::from_id_salt("snr_il").selected_text(&ds.labels[self.snr_il_idx.min(ds.labels.len() - 1)]).show_ui(ui, |ui| {
                                    for (i, l) in ds.labels.iter().enumerate() { ui.selectable_value(&mut self.snr_il_idx, i, l); }
                                });
                                ui.label("RL Term:");
                                let rl_txt = self.snr_rl_idx.map(|i| ds.labels[i].as_str()).unwrap_or("None");
                                egui::ComboBox::from_id_salt("snr_rl").selected_text(rl_txt).show_ui(ui, |ui| {
                                    ui.selectable_value(&mut self.snr_rl_idx, None, "None");
                                    for (i, l) in ds.labels.iter().enumerate() { ui.selectable_value(&mut self.snr_rl_idx, Some(i), l); }
                                });
                            });
                            ui.separator();
                            egui::ScrollArea::vertical().id_salt("snr_outer_scroll").max_height(370.0).show(ui, |ui| {
                                ui.horizontal(|ui| {
                                    ui.label(RichText::new("NEXT Terms:").strong());
                                    if ui.small_button("Clear NEXT").clicked() { for b in &mut self.snr_next_sel { *b = false; } }
                                });
                                ui.horizontal_wrapped(|ui| {
                                    for (i, l) in ds.labels.iter().enumerate() {
                                        if i < self.snr_next_sel.len() { ui.checkbox(&mut self.snr_next_sel[i], l); }
                                    }
                                });
                                ui.separator();
                                ui.horizontal(|ui| {
                                    ui.label(RichText::new("FEXT Terms:").strong());
                                    if ui.small_button("Clear FEXT").clicked() { for b in &mut self.snr_fext_sel { *b = false; } }
                                });
                                ui.horizontal_wrapped(|ui| {
                                    for (i, l) in ds.labels.iter().enumerate() {
                                        if i < self.snr_fext_sel.len() { ui.checkbox(&mut self.snr_fext_sel[i], l); }
                                    }
                                });
                            });
                            ui.separator();
                            ui.horizontal(|ui| {
                                if ui.button("Compute SNR").clicked() {
                                    let nexts: Vec<usize> = self.snr_next_sel.iter().enumerate().filter(|(_, &b)| b).map(|(i, _)| i).collect();
                                    let fexts: Vec<usize> = self.snr_fext_sel.iter().enumerate().filter(|(_, &b)| b).map(|(i, _)| i).collect();
                                    match compute_snr(&ds, self.snr_il_idx, self.snr_rl_idx, &nexts, &fexts) {
                                        Ok(out) => {
                                            self.status_log = format!("Computed SNR -> '{}'.", out.name);
                                            self.push_dataset(out);
                                            close_dialog = true;
                                        }
                                        Err(e) => self.status_log = format!("SNR error: {e}"),
                                    }
                                }
                                if ui.button("Cancel").clicked() { close_dialog = true; }
                            });
                        });
                } else { close_dialog = true; }
            }

            ActiveDialog::Deembed => {
                egui::Window::new("Fixture Deembedding").collapsible(false).resizable(false).show(ctx, |ui| {
                    ui.radio_value(&mut self.deembed_is_2x_thru, false, "Basic Fixture Deembedding (2-port or 4-port)");
                    ui.radio_value(&mut self.deembed_is_2x_thru, true, "2x-Thru Deembedding (Time-Gated Half-Fixture)");
                    ui.separator();
                    ui.label("4-Port Thru Path Mapping:");
                    ui.horizontal(|ui| {
                        ui.radio_value(&mut self.deembed_thru_order, ThruPortOrder::AutoDetect, "Auto-Detect");
                        ui.radio_value(&mut self.deembed_thru_order, ThruPortOrder::Paths12And34, "1->2 & 3->4");
                        ui.radio_value(&mut self.deembed_thru_order, ThruPortOrder::Paths13And24, "1->3 & 2->4");
                    });
                    if !self.deembed_is_2x_thru {
                        ui.horizontal(|ui| {
                            ui.label("Fixture Side:");
                            ui.radio_value(&mut self.deembed_side, DeembedSide::LeftAndRight, "Both");
                            ui.radio_value(&mut self.deembed_side, DeembedSide::LeftOnly, "Left Only");
                            ui.radio_value(&mut self.deembed_side, DeembedSide::RightOnly, "Right Only");
                        });
                    }
                    ui.horizontal(|ui| {
                        if ui.button("Choose Fixture / 2x-Thru File...").clicked() {
                            if let Some(p) = rfd::FileDialog::new().add_filter("Touchstone", &["s2p", "s4p", "ts"]).pick_file() {
                                self.deembed_fixture_path = Some(p);
                            }
                        }
                        let ptxt = self.deembed_fixture_path.as_ref().and_then(|p| p.file_name()).map(|s| s.to_string_lossy().to_string()).unwrap_or_else(|| "None selected".into());
                        ui.label(ptxt);
                    });
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Run Deembedding").clicked() {
                            if let (Some(dut), Some(fpath)) = (self.current_matrix_dataset().cloned(), self.deembed_fixture_path.clone()) {
                                match parse_touchstone(&fpath) {
                                    Ok(fix) => {
                                        let res = if self.deembed_is_2x_thru {
                                            deembed_2x_thru(&dut, &fix, self.deembed_thru_order)
                                        } else {
                                            deembed_basic(&dut, &fix, self.deembed_side, self.deembed_thru_order)
                                        };
                                        match res {
                                            Ok(out) => {
                                                self.status_log = format!("Deembedded -> '{}'.", out.name);
                                                self.push_dataset(out);
                                                close_dialog = true;
                                            }
                                            Err(e) => self.status_log = format!("Deembed error: {e}"),
                                        }
                                    }
                                    Err(e) => self.status_log = format!("Fixture load error: {e}"),
                                }
                            } else { self.status_log = "Select a fixture S-parameter file first.".into(); }
                        }
                        if ui.button("Cancel").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::DeltaL => {
                if let Some(long_ds) = self.current_matrix_dataset().cloned() {
                    let vic_lane = self.current_victim_lane();
                    egui::Window::new("Delta-L Trace Loss Extraction").collapsible(false).resizable(false).show(ctx, |ui| {
                        ui.label(format!("Long Trace (Active): {}", long_ds.name));
                        ui.horizontal(|ui| {
                            ui.label("Mode:");
                            ui.radio_value(&mut self.deltal_use_diff, true, "Differential (SDD21)");
                            ui.radio_value(&mut self.deltal_use_diff, false, "Single-Ended (Sij)");
                        });
                        ui.horizontal(|ui| {
                            if ui.button("Select Short Trace File...").clicked() {
                                if let Some(p) = rfd::FileDialog::new().add_filter("Touchstone", &["s2p", "s4p", "s8p", "ts"]).pick_file() {
                                    self.deltal_short_path = Some(p);
                                }
                            }
                            let s_txt = self.deltal_short_path.as_ref().and_then(|p| p.file_name()).map(|s| s.to_string_lossy().to_string()).unwrap_or_else(|| "None selected".into());
                            ui.label(s_txt);
                        });
                        ui.horizontal(|ui| {
                            ui.label("Long Length (in):");
                            ui.add(egui::DragValue::new(&mut self.deltal_long_len_in).speed(0.1).range(0.1..=100.0));
                            ui.label("Short Length (in):");
                            ui.add(egui::DragValue::new(&mut self.deltal_short_len_in).speed(0.1).range(0.05..=100.0));
                        });
                        ui.horizontal(|ui| {
                            ui.label("Nyquist (GHz):");
                            ui.add(egui::DragValue::new(&mut self.deltal_nyq_ghz).speed(0.1).range(0.05..=200.0));
                            if !self.deltal_use_diff {
                                ui.label("Term:");
                                let tid = self.deltal_term_idx.min(long_ds.labels.len().saturating_sub(1));
                                egui::ComboBox::from_id_salt("dl_term").selected_text(&long_ds.labels[tid]).show_ui(ui, |ui| {
                                    for (i, l) in long_ds.labels.iter().enumerate() { ui.selectable_value(&mut self.deltal_term_idx, i, l); }
                                });
                            }
                        });
                        ui.horizontal(|ui| {
                            ui.label("FA Formula:");
                            egui::ComboBox::from_id_salt("dl_fa").selected_text(self.deltal_formula.label()).show_ui(ui, |ui| {
                                for f in [FaFormula::SkinDielectric, FaFormula::PolySqrtAndLinear, FaFormula::Poly4Term] {
                                    ui.selectable_value(&mut self.deltal_formula, f, f.label());
                                }
                            });
                        });
                        ui.separator();
                        ui.horizontal(|ui| {
                            if ui.button("Calculate Delta-L").clicked() {
                                if let Some(spath) = self.deltal_short_path.clone() {
                                    match parse_touchstone(&spath) {
                                        Ok(short_ds) => {
                                            let tid = self.deltal_term_idx.min(short_ds.labels.len().saturating_sub(1));
                                            match compute_delta_l(
                                                &long_ds, &short_ds, self.deltal_use_diff, vic_lane.as_ref(),
                                                self.deltal_term_idx, tid, self.deltal_long_len_in,
                                                self.deltal_short_len_in, self.deltal_nyq_ghz, self.deltal_formula,
                                            ) {
                                                Ok(res) => {
                                                    self.deltal_result_msg = res.summary_text.clone();
                                                    self.status_log = res.summary_text;
                                                    self.datasets.push(short_ds);
                                                    self.push_dataset(res.fa_dataset);
                                                    close_dialog = true;
                                                }
                                                Err(e) => self.status_log = format!("Delta-L error: {e}"),
                                            }
                                        }
                                        Err(e) => self.status_log = format!("Short trace error: {e}"),
                                    }
                                } else { self.status_log = "Select a Short trace Touchstone file first.".into(); }
                            }
                            if ui.button("Cancel").clicked() { close_dialog = true; }
                        });
                    });
                } else { close_dialog = true; }
            }

            ActiveDialog::Erl => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    let vic_lane = self.current_victim_lane();
                    egui::Window::new("ERL (Effective Return Loss - IEEE 802.3 Annex 93A.5)")
                        .collapsible(false).resizable(false).show(ctx, |ui| {
                            ui.horizontal(|ui| {
                                ui.label("Baud Rate (GBd):");
                                ui.add(egui::DragValue::new(&mut self.erl_baud_gbd).speed(0.25).range(1.0..=150.0));
                                ui.radio_value(&mut self.erl_is_pam4, true, "PAM4");
                                ui.radio_value(&mut self.erl_is_pam4, false, "NRZ");
                            });
                            ui.horizontal(|ui| {
                                ui.label("T_fx (ns):");
                                ui.add(egui::DragValue::new(&mut self.erl_t_fx_ns).speed(0.01).range(0.0..=5.0));
                                ui.label("N_bx (UI):");
                                ui.add(egui::DragValue::new(&mut self.erl_n_bx_ui).speed(1).range(4..=200));
                            });
                            ui.horizontal(|ui| {
                                ui.label("DER_0:");
                                ui.add(egui::DragValue::new(&mut self.erl_der0).speed(1e-5).range(1e-7..=1e-2));
                                ui.label("beta_x (1/ns):");
                                ui.add(egui::DragValue::new(&mut self.erl_beta_x).speed(0.05).range(0.0..=5.0));
                            });
                            ui.separator();
                            ui.horizontal(|ui| {
                                if ui.button("Compute ERL").clicked() {
                                    match compute_erl(&ds, vic_lane.as_ref(), self.erl_baud_gbd, self.erl_is_pam4, self.erl_t_fx_ns, self.erl_n_bx_ui, self.erl_der0, self.erl_beta_x) {
                                        Ok((_erl_db, msg)) => {
                                            self.erl_result_msg = msg.clone();
                                            self.status_log = msg;
                                            refresh_readouts = true;
                                            close_dialog = true;
                                        }
                                        Err(e) => self.status_log = format!("ERL error: {e}"),
                                    }
                                }
                                if ui.button("Cancel").clicked() { close_dialog = true; }
                            });
                        });
                } else { close_dialog = true; }
            }

            ActiveDialog::Causality => {
                if let Some(ds) = self.current_matrix_dataset().cloned() {
                    egui::Window::new("Causality Check").collapsible(false).resizable(false).show(ctx, |ui| {
                        let tid = self.causality_term_idx.min(ds.labels.len().saturating_sub(1));
                        ui.horizontal(|ui| {
                            ui.label("Evaluate S-Parameter Term:");
                            egui::ComboBox::from_id_salt("caus_term").selected_text(&ds.labels[tid]).show_ui(ui, |ui| {
                                for (i, l) in ds.labels.iter().enumerate() { ui.selectable_value(&mut self.causality_term_idx, i, l); }
                            });
                        });
                        ui.separator();
                        ui.horizontal(|ui| {
                            if ui.button("Run Causality Check").clicked() {
                                match check_causality(&ds, tid) {
                                    Ok(rep) => {
                                        self.causality_result_msg = rep.summary.clone();
                                        self.status_log = rep.summary;
                                        refresh_readouts = true;
                                        close_dialog = true;
                                    }
                                    Err(e) => self.status_log = format!("Causality error: {e}"),
                                }
                            }
                            if ui.button("Cancel").clicked() { close_dialog = true; }
                        });
                    });
                } else { close_dialog = true; }
            }

            ActiveDialog::UserLimitPoints => {
                egui::Window::new("User Definable Limit Line (1-5 Points)").collapsible(false).resizable(false).show(ctx, |ui| {
                    let mut remove_idx = None;
                    let pt_count = self.user_limit_pts.len();
                    for (i, pt) in self.user_limit_pts.iter_mut().enumerate() {
                        ui.horizontal(|ui| {
                            ui.label(format!("P{}:", i + 1));
                            ui.label("Freq (GHz):");
                            if ui.add(egui::DragValue::new(&mut pt.freq_ghz).speed(0.1).range(0.001..=200.0)).changed() { refresh_readouts = true; }
                            ui.label("Limit (dB):");
                            if ui.add(egui::DragValue::new(&mut pt.limit_db).speed(0.2).range(-120.0..=60.0)).changed() { refresh_readouts = true; }
                            if pt_count > 1 && ui.small_button("X").clicked() { remove_idx = Some(i); }
                        });
                    }
                    if let Some(idx) = remove_idx { self.user_limit_pts.remove(idx); refresh_readouts = true; }
                    ui.horizontal(|ui| {
                        if self.user_limit_pts.len() < 5 && ui.button("+ Add Point").clicked() {
                            let last_f = self.user_limit_pts.last().map(|p| p.freq_ghz + 5.0).unwrap_or(10.0);
                            let last_y = self.user_limit_pts.last().map(|p| p.limit_db - 5.0).unwrap_or(-10.0);
                            self.user_limit_pts.push(UserLimitPoint { freq_ghz: last_f, limit_db: last_y });
                            refresh_readouts = true;
                        }
                        if ui.button("Done").clicked() { close_dialog = true; }
                    });
                });
            }

            ActiveDialog::JesdConfig => {
                egui::Window::new("JESD204 Variable Rate & Modulation").collapsible(false).resizable(false).show(ctx, |ui| {
                    ui.horizontal(|ui| {
                        ui.label("Lane Data Rate (Gbps):");
                        if ui.add(egui::DragValue::new(&mut self.jesd_cfg.data_rate_gbps).speed(0.25).range(0.5..=250.0)).changed() { refresh_readouts = true; }
                    });
                    ui.horizontal(|ui| {
                        ui.label("Modulation:");
                        for m in [JesdModulation::Nrz, JesdModulation::Pam4, JesdModulation::Pam6] {
                            if ui.radio_value(&mut self.jesd_cfg.modulation, m, m.label()).changed() { refresh_readouts = true; }
                        }
                    });
                    let nyq = self.jesd_cfg.modulation.nyquist_ghz(self.jesd_cfg.data_rate_gbps);
                    ui.label(format!("Computed JESD Nyquist = {:.4} GHz", nyq));
                    ui.separator();
                    ui.horizontal(|ui| {
                        if ui.button("Apply & Sync Nyquist").clicked() { self.nyquist_ghz = nyq; refresh_readouts = true; close_dialog = true; }
                        if ui.button("Close").clicked() { close_dialog = true; }
                    });
                });
            }
        }

        if close_dialog { self.dialog = ActiveDialog::None; }
        if refresh_readouts { self.recompute_nyquist_readouts(); }
    }

    fn show_tdr_window(&mut self, ctx: &egui::Context) {
        if !self.tdr_win.open { return; }
        let mut open = self.tdr_win.open;
        let mut recalc = false;
        let dark = self.dark_mode;

        egui::Window::new("SparCommander - TDR (Convolution Time-Domain Simulation)")
            .open(&mut open)
            .default_size([780.0, 500.0])
            .resizable(true)
            .show(ctx, |ui| {
                if let Some(ds) = self.display_cache.get(self.tdr_win.dataset_idx) {
                    ui.horizontal_wrapped(|ui| {
                        ui.label("Reflection Term:");
                        let tid = self.tdr_win.term_idx.min(ds.labels.len().saturating_sub(1));
                        egui::ComboBox::from_id_salt("tdr_term").selected_text(&ds.labels[tid]).show_ui(ui, |ui| {
                            for (i, l) in ds.labels.iter().enumerate() {
                                if ui.selectable_value(&mut self.tdr_win.term_idx, i, l).changed() { recalc = true; }
                            }
                        });
                        ui.label("Rise Time (ps):");
                        if ui.add(egui::DragValue::new(&mut self.tdr_win.rise_time_ps).speed(0.5).range(2.0..=500.0)).changed() { recalc = true; }
                        if ui.radio_value(&mut self.tdr_win.is_differential, false, "Single-Ended").changed() { self.tdr_win.nominal_z = ds.z0; recalc = true; }
                        if ui.radio_value(&mut self.tdr_win.is_differential, true, "Differential").changed() { self.tdr_win.nominal_z = 2.0 * ds.z0; recalc = true; }
                    });
                    ui.horizontal(|ui| {
                        ui.label("Nominal Z (Ohms):");
                        ui.add(egui::DragValue::new(&mut self.tdr_win.nominal_z).speed(0.5).range(1.0..=300.0));
                        ui.label("Tol (+/- %):");
                        ui.add(egui::DragValue::new(&mut self.tdr_win.tol_pct).speed(0.5).range(0.5..=50.0));
                        if ui.button("Recompute").clicked() { recalc = true; }
                        ui.separator();
                        if ui.button("Fit All").clicked() { self.tdr_win.fit_all_requested = true; }
                        ui.label("Zoom H:");
                        if ui.small_button("+").clicked() { self.tdr_win.zoom_h_factor = Some(0.7); }
                        if ui.small_button("-").clicked() { self.tdr_win.zoom_h_factor = Some(1.42); }
                        ui.label("V:");
                        if ui.small_button("+").clicked() { self.tdr_win.zoom_v_factor = Some(0.7); }
                        if ui.small_button("-").clicked() { self.tdr_win.zoom_v_factor = Some(1.42); }
                    });
                    ui.label(&self.tdr_win.status);
                    ui.separator();
                    let fit_req = self.tdr_win.fit_all_requested;
                    let zh = self.tdr_win.zoom_h_factor;
                    let zv = self.tdr_win.zoom_v_factor;
                    self.tdr_win.fit_all_requested = false;
                    self.tdr_win.zoom_h_factor = None;
                    self.tdr_win.zoom_v_factor = None;

                    let plot_bg = if dark { Color32::BLACK } else { Color32::WHITE };
                    let grid_col = if dark { Color32::from_gray(55) } else { Color32::from_gray(190) };
                    let mut st = (*ctx.style()).clone();
                    st.visuals.extreme_bg_color = plot_bg;
                    st.visuals.widgets.noninteractive.bg_stroke.color = grid_col;
                    ui.scope(|ui| {
                        ui.set_style(st);
                        let z_nom = self.tdr_win.nominal_z;
                        let z_hi = z_nom * (1.0 + self.tdr_win.tol_pct / 100.0);
                        let z_lo = z_nom * (1.0 - self.tdr_win.tol_pct / 100.0);
                        let z_col = if dark { invert_rgb(Color32::from_rgb(0, 72, 186)) } else { Color32::from_rgb(0, 72, 186) };
                        let mut plot = Plot::new("tdr_plot").legend(Legend::default()).x_axis_label("Time (ns)").y_axis_label("Impedance (Ohms)");
                        if fit_req { plot = plot.auto_bounds([true, true]); }
                        plot.show(ui, |plot_ui| {
                            plot_ui.line(Line::new("TDR Z(t)", PlotPoints::new(self.tdr_win.points.clone())).color(z_col).width(2.0));
                            plot_ui.hline(HLine::new(format!("Nominal ({:.1} Ohm)", z_nom), z_nom).color(Color32::from_rgb(0, 150, 60)).style(LineStyle::Dashed { length: 6.0 }));
                            plot_ui.hline(HLine::new(format!("+Tol ({:.1} Ohm)", z_hi), z_hi).color(Color32::from_rgb(200, 30, 30)).style(LineStyle::Dotted { spacing: 5.0 }));
                            plot_ui.hline(HLine::new(format!("-Tol ({:.1} Ohm)", z_lo), z_lo).color(Color32::from_rgb(200, 30, 30)).style(LineStyle::Dotted { spacing: 5.0 }));

                            if fit_req && !self.tdr_win.points.is_empty() {
                                let mut min_x = f64::INFINITY; let mut max_x = f64::NEG_INFINITY;
                                let mut min_y = z_lo.min(z_nom); let mut max_y = z_hi.max(z_nom);
                                for p in &self.tdr_win.points {
                                    min_x = min_x.min(p[0]); max_x = max_x.max(p[0]);
                                    min_y = min_y.min(p[1]); max_y = max_y.max(p[1]);
                                }
                                let dx = (max_x - min_x).max(1e-6); let dy = (max_y - min_y).max(1e-3);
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
                }
            });
        self.tdr_win.open = open;
        if recalc { self.recompute_tdr(); }
    }
}
'@

$curMain = [IO.File]::ReadAllText($mainPath)
$showIdx = $curMain.IndexOf("    fn show_dialogs(")
if ($showIdx -ge 0) {
    $implIdx = $curMain.LastIndexOf("impl SparCommanderApp {", $showIdx)
    if ($implIdx -ge 0) { $curMain = $curMain.Substring(0, $implIdx) }
}
[IO.File]::WriteAllText($mainPath, $curMain + $mainPart3 + [Environment]::NewLine, $utf8NoBom)
Write-Host "[OK] Part 7/8 complete (dialogs & TDR window written)." -ForegroundColor Green
