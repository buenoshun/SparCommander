# Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.
# Build-SparCommander_part2.ps1
# ECO3 - Writes src\specs.rs (Same-Family + Same-Reach Fallbacks, Exact Target Z Start Freq)

param(
    [string]$ProjectDir = ".\SparCommander"
)

$ErrorActionPreference = "Stop"
Write-Host "=== SparCommander v1.0 (ECO3) - Part 2/8 (specs.rs) ===" -ForegroundColor Cyan

$srcDir = (Resolve-Path (Join-Path $ProjectDir "src")).Path

$specsRs = @'
// Copyright (c) 2026 Istvan Nagy. Licensed under the MIT License.

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SpecStandard {
    None,
    TargetImpedance,
    SingleVia,
    OifCei6_224gVsr,
    OifCei6_224gMr,
    OifCei6_224gLr,
    OifCei6_112gVsr,
    OifCei6_112gMr,
    OifCei6_112gLr,
    OifCei6_56gVsr,
    OifCei6_56gMr,
    OifCei6_56gLr,
    OifCei6_28gLr,
    Ieee802_3ap10gKr,
    Ieee802_3by25gC2m,
    Ieee802_3by25gC2c,
    Ieee802_3by25gKr,
    Ieee802_3cd50gC2m,
    Ieee802_3cd50gC2c,
    Ieee802_3cd50gPam4,
    Ieee802_3ck100gC2m,
    Ieee802_3ck100gC2c,
    Ieee802_3ck100gKr,
    Ieee802_3dj200gC2m,
    Ieee802_3dj200gC2c,
    Ieee802_3dj200gKr,
    Sff8431_10g,
    Sff8636_25g,
    SffTa1002_56g,
    SffTa1002_112g,
    PcieGen3_8g,
    PcieGen4_16g,
    PcieGen5_32g,
    PcieGen6_64gPam4,
    PcieGen7_128gPam4,
    Jesd204B,
    Jesd204C,
    Jesd204D,
    UserDefined,
}

impl SpecStandard {
    pub fn all() -> &'static [SpecStandard] {
        use SpecStandard::*;
        &[
            None, TargetImpedance, SingleVia,
            OifCei6_224gVsr, OifCei6_224gMr, OifCei6_224gLr,
            OifCei6_112gVsr, OifCei6_112gMr, OifCei6_112gLr,
            OifCei6_56gVsr, OifCei6_56gMr, OifCei6_56gLr, OifCei6_28gLr,
            Ieee802_3ap10gKr,
            Ieee802_3by25gC2m, Ieee802_3by25gC2c, Ieee802_3by25gKr,
            Ieee802_3cd50gC2m, Ieee802_3cd50gC2c, Ieee802_3cd50gPam4,
            Ieee802_3ck100gC2m, Ieee802_3ck100gC2c, Ieee802_3ck100gKr,
            Ieee802_3dj200gC2m, Ieee802_3dj200gC2c, Ieee802_3dj200gKr,
            Sff8431_10g, Sff8636_25g, SffTa1002_56g, SffTa1002_112g,
            PcieGen3_8g, PcieGen4_16g, PcieGen5_32g, PcieGen6_64gPam4, PcieGen7_128gPam4,
            Jesd204B, Jesd204C, Jesd204D,
            UserDefined,
        ]
    }

    pub fn label(self) -> &'static str {
        use SpecStandard::*;
        match self {
            None => "NONE",
            TargetImpedance => "Target Impedance (PDN Ohms, run S>Z!)",
            SingleVia => "Single Via (Manual Diff-RL)",
            OifCei6_224gVsr => "OIF-CEI 6.0 - 224G-VSR (C2M PAM4)",
            OifCei6_224gMr => "OIF-CEI 6.0 - 224G-MR (C2C PAM4)",
            OifCei6_224gLr => "OIF-CEI 6.0 - 224G-LR (Backplane PAM4)",
            OifCei6_112gVsr => "OIF-CEI 6.0 - 112G-VSR (C2M PAM4)",
            OifCei6_112gMr => "OIF-CEI 6.0 - 112G-MR (C2C PAM4)",
            OifCei6_112gLr => "OIF-CEI 6.0 - 112G-LR (Backplane PAM4)",
            OifCei6_56gVsr => "OIF-CEI 6.0 - 56G-VSR (C2M PAM4)",
            OifCei6_56gMr => "OIF-CEI 6.0 - 56G-MR (C2C PAM4)",
            OifCei6_56gLr => "OIF-CEI 6.0 - 56G-LR (Backplane PAM4)",
            OifCei6_28gLr => "OIF-CEI 6.0 - 25G/28G-LR (NRZ)",
            Ieee802_3ap10gKr => "IEEE 802.3ap - 10GBASE-KR (10.3125G NRZ)",
            Ieee802_3by25gC2m => "IEEE 802.3by - 25GAUI C2M (25.78G NRZ)",
            Ieee802_3by25gC2c => "IEEE 802.3by - 25GAUI C2C (25.78G NRZ)",
            Ieee802_3by25gKr => "IEEE 802.3by - 25GBASE-KR/CR (25.78G NRZ)",
            Ieee802_3cd50gC2m => "IEEE 802.3cd - 50GAUI-1 C2M (53.125G PAM4)",
            Ieee802_3cd50gC2c => "IEEE 802.3cd - 50GAUI-1 C2C (53.125G PAM4)",
            Ieee802_3cd50gPam4 => "IEEE 802.3cd - 50GBASE-KR/CR (53.125G PAM4)",
            Ieee802_3ck100gC2m => "IEEE 802.3ck - 100GAUI-1 C2M (106.25G PAM4)",
            Ieee802_3ck100gC2c => "IEEE 802.3ck - 100GAUI-1 C2C (106.25G PAM4)",
            Ieee802_3ck100gKr => "IEEE 802.3ck - 100GBASE-KR1/CR1 (106.25G PAM4)",
            Ieee802_3dj200gC2m => "IEEE 802.3dj - 200GAUI-1 C2M (212.5G PAM4)",
            Ieee802_3dj200gC2c => "IEEE 802.3dj - 200GAUI-1 C2C (212.5G PAM4)",
            Ieee802_3dj200gKr => "IEEE 802.3dj - 200GBASE-KR1/CR1 (212.5G PAM4)",
            Sff8431_10g => "SFF - SFF-8431 (10G SFP+)",
            Sff8636_25g => "SFF - SFF-8636 / QSFP28 (25G/lane)",
            SffTa1002_56g => "SFF - SFF-TA-1002 (56G PAM4)",
            SffTa1002_112g => "SFF - SFF-TA-1002 (112G PAM4)",
            PcieGen3_8g => "PCIe - Gen3 (8 GT/s NRZ)",
            PcieGen4_16g => "PCIe - Gen4 (16 GT/s NRZ)",
            PcieGen5_32g => "PCIe - Gen5 (32 GT/s NRZ)",
            PcieGen6_64gPam4 => "PCIe - Gen6 (64 GT/s PAM4)",
            PcieGen7_128gPam4 => "PCIe - Gen7 (128 GT/s PAM4)",
            Jesd204B => "JESD204 - JESD204B (Variable Rate)",
            Jesd204C => "JESD204 - JESD204C (Variable Rate)",
            Jesd204D => "JESD204 - JESD204D (Variable Rate)",
            UserDefined => "User Definable (1-5 Points)",
        }
    }

    pub fn is_jesd(self) -> bool {
        matches!(self, Self::Jesd204B | Self::Jesd204C | Self::Jesd204D)
    }

    pub fn is_standard_channel_spec(self) -> bool {
        !matches!(self, Self::None | Self::TargetImpedance | Self::SingleVia | Self::UserDefined)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum LimitCurveType {
    DiffIl, DiffRl, DiffIld, DiffIcr,
    SeIl, SeRl, SeIld, SeIcr,
}

impl LimitCurveType {
    pub fn all() -> &'static [LimitCurveType] {
        use LimitCurveType::*;
        &[DiffIl, DiffRl, DiffIld, DiffIcr, SeIl, SeRl, SeIld, SeIcr]
    }

    pub fn label(self) -> &'static str {
        use LimitCurveType::*;
        match self {
            DiffIl => "Differential IL",
            DiffRl => "Differential RL",
            DiffIld => "Differential ILD / ILDD (+/- dB)",
            DiffIcr => "Differential ICR",
            SeIl => "Single-Ended IL",
            SeRl => "Single-Ended RL",
            SeIld => "Single-Ended ILD (+/- dB)",
            SeIcr => "Single-Ended ICR",
        }
    }

    pub fn is_single_ended(self) -> bool {
        matches!(self, Self::SeIl | Self::SeRl | Self::SeIld | Self::SeIcr)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum JesdModulation { Nrz, Pam4, Pam6 }

impl JesdModulation {
    pub fn label(self) -> &'static str {
        match self { Self::Nrz => "NRZ", Self::Pam4 => "PAM4", Self::Pam6 => "PAM6" }
    }
    pub fn nyquist_ghz(self, data_rate_gbps: f64) -> f64 {
        match self {
            Self::Nrz => data_rate_gbps / 2.0,
            Self::Pam4 => data_rate_gbps / 4.0,
            Self::Pam6 => data_rate_gbps / (2.0 * 6.0_f64.log2()),
        }
    }
}

#[derive(Clone, Debug)]
pub struct JesdConfig {
    pub data_rate_gbps: f64,
    pub modulation: JesdModulation,
}

impl Default for JesdConfig {
    fn default() -> Self {
        Self { data_rate_gbps: 32.0, modulation: JesdModulation::Pam4 }
    }
}

#[derive(Clone, Debug)]
pub struct TargetZConfig {
    pub target_z_ohms: f64,
    pub f_max_mhz: f64,
    pub text_buf: String,
}

impl Default for TargetZConfig {
    fn default() -> Self {
        Self { target_z_ohms: 1.0e-3, f_max_mhz: 500.0, text_buf: "1e-3".to_string() }
    }
}

#[derive(Clone, Debug)]
pub struct SingleViaConfig {
    pub diff_rl_db: f64,
}

impl Default for SingleViaConfig {
    fn default() -> Self {
        Self { diff_rl_db: -15.0 }
    }
}

#[derive(Clone, Debug)]
pub struct LinkBudgetConfig {
    pub il_budget_pct: f64,
    pub rl_offset_db: f64,
}

impl Default for LinkBudgetConfig {
    fn default() -> Self {
        Self { il_budget_pct: 100.0, rl_offset_db: 0.0 }
    }
}

#[derive(Clone, Debug)]
pub struct UserLimitPoint {
    pub freq_ghz: f64,
    pub limit_db: f64,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SpecFamily {
    OifCei,
    Ieee802_3,
    Sff,
    Pcie,
    Jesd204,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ReachClass {
    VsrC2m,
    MrC2c,
    LrKr,
}

impl ReachClass {
    pub fn label(self) -> &'static str {
        match self {
            Self::VsrC2m => "VSR/C2M",
            Self::MrC2c => "MR/C2C",
            Self::LrKr => "LR/KR",
        }
    }
}

#[derive(Clone, Copy, Debug)]
enum IldSpec {
    FunnelToNyq { low_db: f64, nyq_db: f64 },
    FunnelThenFlat { low_db: f64, corner_frac: f64, flat_db: f64 },
    FlatToNyq { flat_db: f64 },
}

#[derive(Clone, Copy)]
struct SpecEntry {
    spec: SpecStandard,
    family: SpecFamily,
    reach: ReachClass,
    f_nyq_ghz: f64,
    f_max_ghz: f64,
    il_nyq_db: f64,
    rl_native: Option<(f64, f64)>,
    ild_native: Option<IldSpec>,
    icr_nyq_db: f64,
}

fn spec_entry(spec: SpecStandard, jesd: &JesdConfig) -> Option<SpecEntry> {
    use IldSpec::*;
    use ReachClass::*;
    use SpecFamily::*;
    use SpecStandard::*;
    let e = match spec {
        None | UserDefined | TargetImpedance | SingleVia => return Option::None,
        // OIF-CEI 6.0
        OifCei6_224gVsr => SpecEntry { spec, family: OifCei, reach: VsrC2m, f_nyq_ghz: 53.125,  f_max_ghz: 80.0, il_nyq_db: -16.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 16.0 },
        OifCei6_224gMr  => SpecEntry { spec, family: OifCei, reach: MrC2c,  f_nyq_ghz: 53.125,  f_max_ghz: 80.0, il_nyq_db: -28.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 14.0 },
        OifCei6_224gLr  => SpecEntry { spec, family: OifCei, reach: LrKr,   f_nyq_ghz: 53.125,  f_max_ghz: 80.0, il_nyq_db: -35.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 13.0 },
        OifCei6_112gVsr => SpecEntry { spec, family: OifCei, reach: VsrC2m, f_nyq_ghz: 26.5625, f_max_ghz: 50.0, il_nyq_db: -16.0, rl_native: Option::None, ild_native: Some(FlatToNyq { flat_db: 1.5 }), icr_nyq_db: 17.0 },
        OifCei6_112gMr  => SpecEntry { spec, family: OifCei, reach: MrC2c,  f_nyq_ghz: 26.5625, f_max_ghz: 50.0, il_nyq_db: -25.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 15.0 },
        OifCei6_112gLr  => SpecEntry { spec, family: OifCei, reach: LrKr,   f_nyq_ghz: 26.5625, f_max_ghz: 50.0, il_nyq_db: -28.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 14.0 },
        OifCei6_56gVsr  => SpecEntry { spec, family: OifCei, reach: VsrC2m, f_nyq_ghz: 14.0,    f_max_ghz: 30.0, il_nyq_db: -12.0, rl_native: Some((-17.0, -9.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.2, corner_frac: 0.65, flat_db: 2.5 }), icr_nyq_db: 18.0 },
        OifCei6_56gMr   => SpecEntry { spec, family: OifCei, reach: MrC2c,  f_nyq_ghz: 14.0,    f_max_ghz: 30.0, il_nyq_db: -22.0, rl_native: Some((-17.0, -9.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.5, corner_frac: 0.70, flat_db: 3.0 }), icr_nyq_db: 16.0 },
        OifCei6_56gLr   => SpecEntry { spec, family: OifCei, reach: LrKr,   f_nyq_ghz: 14.0,    f_max_ghz: 30.0, il_nyq_db: -28.0, rl_native: Some((-17.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 3.5 }), icr_nyq_db: 15.0 },
        OifCei6_28gLr   => SpecEntry { spec, family: OifCei, reach: LrKr,   f_nyq_ghz: 14.0,    f_max_ghz: 25.0, il_nyq_db: -26.0, rl_native: Some((-18.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 4.0 }), icr_nyq_db: 15.0 },
        // IEEE 802.3
        Ieee802_3ap10gKr    => SpecEntry { spec, family: Ieee802_3, reach: LrKr,   f_nyq_ghz: 5.15625,  f_max_ghz: 12.0, il_nyq_db: -22.5, rl_native: Some((-18.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 4.0 }), icr_nyq_db: 15.0 },
        Ieee802_3by25gC2m   => SpecEntry { spec, family: Ieee802_3, reach: VsrC2m, f_nyq_ghz: 12.8906,  f_max_ghz: 25.0, il_nyq_db: -10.0, rl_native: Some((-16.5, -9.0)),  ild_native: Some(FunnelThenFlat { low_db: 1.0, corner_frac: 0.70, flat_db: 2.5 }), icr_nyq_db: 17.5 },
        Ieee802_3by25gC2c   => SpecEntry { spec, family: Ieee802_3, reach: MrC2c,  f_nyq_ghz: 12.8906,  f_max_ghz: 25.0, il_nyq_db: -20.0, rl_native: Some((-17.0, -9.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.2, corner_frac: 0.75, flat_db: 3.0 }), icr_nyq_db: 16.0 },
        Ieee802_3by25gKr    => SpecEntry { spec, family: Ieee802_3, reach: LrKr,   f_nyq_ghz: 12.8906,  f_max_ghz: 25.0, il_nyq_db: -30.0, rl_native: Some((-18.0, -9.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.5, corner_frac: 0.75, flat_db: 3.5 }), icr_nyq_db: 15.0 },
        Ieee802_3cd50gC2m   => SpecEntry { spec, family: Ieee802_3, reach: VsrC2m, f_nyq_ghz: 13.28125, f_max_ghz: 28.0, il_nyq_db: -12.0, rl_native: Some((-16.0, -8.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.0, corner_frac: 0.70, flat_db: 2.5 }), icr_nyq_db: 17.0 },
        Ieee802_3cd50gC2c   => SpecEntry { spec, family: Ieee802_3, reach: MrC2c,  f_nyq_ghz: 13.28125, f_max_ghz: 28.0, il_nyq_db: -20.0, rl_native: Some((-16.5, -9.0)),  ild_native: Some(FunnelToNyq { low_db: 1.2, nyq_db: 3.0 }), icr_nyq_db: 16.0 },
        Ieee802_3cd50gPam4  => SpecEntry { spec, family: Ieee802_3, reach: LrKr,   f_nyq_ghz: 13.28125, f_max_ghz: 28.0, il_nyq_db: -30.0, rl_native: Some((-17.0, -9.5)),  ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 3.5 }), icr_nyq_db: 15.5 },
        Ieee802_3ck100gC2m  => SpecEntry { spec, family: Ieee802_3, reach: VsrC2m, f_nyq_ghz: 26.5625,  f_max_ghz: 50.0, il_nyq_db: -16.0, rl_native: Option::None, ild_native: Some(FunnelThenFlat { low_db: 1.0, corner_frac: 0.80, flat_db: 2.0 }), icr_nyq_db: 17.0 },
        Ieee802_3ck100gC2c  => SpecEntry { spec, family: Ieee802_3, reach: MrC2c,  f_nyq_ghz: 26.5625,  f_max_ghz: 50.0, il_nyq_db: -20.0, rl_native: Option::None, ild_native: Some(FunnelToNyq { low_db: 1.0, nyq_db: 3.0 }), icr_nyq_db: 16.0 },
        Ieee802_3ck100gKr   => SpecEntry { spec, family: Ieee802_3, reach: LrKr,   f_nyq_ghz: 26.5625,  f_max_ghz: 50.0, il_nyq_db: -28.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 15.0 },
        Ieee802_3dj200gC2m  => SpecEntry { spec, family: Ieee802_3, reach: VsrC2m, f_nyq_ghz: 53.125,   f_max_ghz: 80.0, il_nyq_db: -18.0, rl_native: Option::None, ild_native: Some(FlatToNyq { flat_db: 1.5 }), icr_nyq_db: 16.0 },
        Ieee802_3dj200gC2c  => SpecEntry { spec, family: Ieee802_3, reach: MrC2c,  f_nyq_ghz: 53.125,   f_max_ghz: 80.0, il_nyq_db: -25.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 14.5 },
        Ieee802_3dj200gKr   => SpecEntry { spec, family: Ieee802_3, reach: LrKr,   f_nyq_ghz: 53.125,   f_max_ghz: 80.0, il_nyq_db: -40.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 13.0 },
        // SFF
        Sff8431_10g    => SpecEntry { spec, family: Sff, reach: VsrC2m, f_nyq_ghz: 5.15625, f_max_ghz: 12.0, il_nyq_db: -10.5, rl_native: Some((-17.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.2, nyq_db: 2.5 }), icr_nyq_db: 18.0 },
        Sff8636_25g    => SpecEntry { spec, family: Sff, reach: VsrC2m, f_nyq_ghz: 12.8906, f_max_ghz: 25.0, il_nyq_db: -12.0, rl_native: Some((-17.0, -9.5)),  ild_native: Some(FunnelToNyq { low_db: 1.2, nyq_db: 2.8 }), icr_nyq_db: 17.0 },
        SffTa1002_56g  => SpecEntry { spec, family: Sff, reach: MrC2c,  f_nyq_ghz: 14.0,    f_max_ghz: 30.0, il_nyq_db: -15.0, rl_native: Some((-16.0, -9.0)),  ild_native: Some(FunnelThenFlat { low_db: 1.2, corner_frac: 0.70, flat_db: 2.5 }), icr_nyq_db: 16.5 },
        SffTa1002_112g => SpecEntry { spec, family: Sff, reach: MrC2c,  f_nyq_ghz: 26.5625, f_max_ghz: 50.0, il_nyq_db: -18.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 15.5 },
        // PCIe
        PcieGen3_8g       => SpecEntry { spec, family: Pcie, reach: MrC2c, f_nyq_ghz: 4.0,  f_max_ghz: 10.0, il_nyq_db: -20.0, rl_native: Some((-15.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 3.0 }), icr_nyq_db: 18.0 },
        PcieGen4_16g      => SpecEntry { spec, family: Pcie, reach: MrC2c, f_nyq_ghz: 8.0,  f_max_ghz: 20.0, il_nyq_db: -28.0, rl_native: Some((-15.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.5, nyq_db: 3.0 }), icr_nyq_db: 16.0 },
        PcieGen5_32g      => SpecEntry { spec, family: Pcie, reach: MrC2c, f_nyq_ghz: 16.0, f_max_ghz: 32.0, il_nyq_db: -36.0, rl_native: Some((-15.0, -9.0)),  ild_native: Some(FunnelThenFlat { low_db: 1.5, corner_frac: 0.75, flat_db: 3.2 }), icr_nyq_db: 15.0 },
        PcieGen6_64gPam4  => SpecEntry { spec, family: Pcie, reach: MrC2c, f_nyq_ghz: 16.0, f_max_ghz: 35.0, il_nyq_db: -32.0, rl_native: Some((-15.0, -9.5)),  ild_native: Some(FunnelThenFlat { low_db: 1.2, corner_frac: 0.75, flat_db: 2.8 }), icr_nyq_db: 15.5 },
        PcieGen7_128gPam4 => SpecEntry { spec, family: Pcie, reach: MrC2c, f_nyq_ghz: 32.0, f_max_ghz: 64.0, il_nyq_db: -34.0, rl_native: Option::None, ild_native: Option::None, icr_nyq_db: 14.5 },
        // JESD204
        Jesd204B => {
            let f_nyq = jesd.modulation.nyquist_ghz(jesd.data_rate_gbps.max(0.5));
            SpecEntry { spec, family: Jesd204, reach: MrC2c, f_nyq_ghz: f_nyq, f_max_ghz: f_nyq * 2.0, il_nyq_db: -16.0, rl_native: Some((-16.0, -10.0)), ild_native: Some(FunnelToNyq { low_db: 1.2, nyq_db: 2.5 }), icr_nyq_db: 18.0 }
        }
        Jesd204C => {
            let f_nyq = jesd.modulation.nyquist_ghz(jesd.data_rate_gbps.max(0.5));
            SpecEntry { spec, family: Jesd204, reach: MrC2c, f_nyq_ghz: f_nyq, f_max_ghz: f_nyq * 2.0, il_nyq_db: -22.0, rl_native: Some((-16.0, -9.0)), ild_native: Some(FunnelToNyq { low_db: 1.2, nyq_db: 2.8 }), icr_nyq_db: 16.0 }
        }
        Jesd204D => {
            let f_nyq = jesd.modulation.nyquist_ghz(jesd.data_rate_gbps.max(0.5));
            let base_il = match jesd.modulation { JesdModulation::Nrz => -26.0, JesdModulation::Pam4 => -24.0, JesdModulation::Pam6 => -20.0 };
            SpecEntry { spec, family: Jesd204, reach: MrC2c, f_nyq_ghz: f_nyq, f_max_ghz: f_nyq * 2.0, il_nyq_db: base_il, rl_native: Some((-15.5, -8.5)), ild_native: Some(FlatToNyq { flat_db: 2.0 }), icr_nyq_db: 15.0 }
        }
    };
    Some(e)
}

fn find_family_reach_rl_source(target: &SpecEntry, jesd: &JesdConfig) -> (SpecEntry, Option<String>) {
    if target.rl_native.is_some() { return (*target, Option::None); }
    let mut best: Option<SpecEntry> = Option::None;
    for &cand_std in SpecStandard::all() {
        if let Some(cand) = spec_entry(cand_std, jesd) {
            if cand.family == target.family && cand.reach == target.reach && cand.rl_native.is_some() && cand.f_nyq_ghz <= target.f_nyq_ghz + 1e-6 {
                match best {
                    Option::None => best = Some(cand),
                    Some(b) if cand.f_nyq_ghz > b.f_nyq_ghz => best = Some(cand),
                    _ => {}
                }
            }
        }
    }
    if let Some(src) = best {
        (src, Some(format!("Note: RL limit constructed by freq-scaling {} (same {} reach)", src.spec.label(), src.reach.label())))
    } else {
        (*target, Option::None)
    }
}

fn find_family_reach_ild_source(target: &SpecEntry, jesd: &JesdConfig) -> (SpecEntry, Option<String>) {
    if target.ild_native.is_some() { return (*target, Option::None); }
    let mut best: Option<SpecEntry> = Option::None;
    for &cand_std in SpecStandard::all() {
        if let Some(cand) = spec_entry(cand_std, jesd) {
            if cand.family == target.family && cand.reach == target.reach && cand.ild_native.is_some() && cand.f_nyq_ghz <= target.f_nyq_ghz + 1e-6 {
                match best {
                    Option::None => best = Some(cand),
                    Some(b) if cand.f_nyq_ghz > b.f_nyq_ghz => best = Some(cand),
                    _ => {}
                }
            }
        }
    }
    if let Some(src) = best {
        (src, Some(format!("Note: ILD limit constructed by freq-scaling {} (same {} reach)", src.spec.label(), src.reach.label())))
    } else {
        (*target, Option::None)
    }
}

pub fn spec_limit_provenance_note(spec: SpecStandard, curve_type: LimitCurveType, jesd: &JesdConfig) -> Option<String> {
    let e = spec_entry(spec, jesd)?;
    match curve_type {
        LimitCurveType::DiffRl | LimitCurveType::SeRl => find_family_reach_rl_source(&e, jesd).1,
        LimitCurveType::DiffIld | LimitCurveType::SeIld => find_family_reach_ild_source(&e, jesd).1,
        _ => Option::None,
    }
}

pub fn spec_nyquist_ghz(spec: SpecStandard, jesd: &JesdConfig) -> Option<f64> {
    spec_entry(spec, jesd).map(|p| p.f_nyq_ghz)
}

pub fn evaluate_limit_value(
    spec: SpecStandard,
    curve_type: LimitCurveType,
    jesd: &JesdConfig,
    target_z: &TargetZConfig,
    single_via: &SingleViaConfig,
    budget: &LinkBudgetConfig,
    user_pts: &[UserLimitPoint],
    nyq_ghz: f64,
    freq_ghz: f64,
) -> Option<f64> {
    if spec == SpecStandard::None || freq_ghz < 0.0 { return Option::None; }

    if spec == SpecStandard::TargetImpedance {
        let fmax_ghz = (target_z.f_max_mhz / 1000.0).max(1e-9);
        return if freq_ghz <= fmax_ghz * 1.0001 { Some(target_z.target_z_ohms.max(1e-12)) } else { Option::None };
    }

    if spec == SpecStandard::SingleVia {
        return if freq_ghz <= nyq_ghz * 1.0001 { Some(single_via.diff_rl_db) } else { Option::None };
    }

    if spec == SpecStandard::UserDefined {
        let mut pts: Vec<(f64, f64)> = user_pts.iter().filter(|p| p.freq_ghz.is_finite() && p.limit_db.is_finite()).map(|p| (p.freq_ghz, p.limit_db)).collect();
        if pts.is_empty() { return Option::None; }
        pts.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
        if pts.len() == 1 { return Some(pts[0].1); }
        if freq_ghz <= pts[0].0 { return Some(pts[0].1); }
        if freq_ghz >= pts[pts.len() - 1].0 { return Some(pts[pts.len() - 1].1); }
        let idx = pts.partition_point(|p| p.0 < freq_ghz);
        let (f0, y0) = pts[idx - 1];
        let (f1, y1) = pts[idx];
        let t = if (f1 - f0).abs() > 1e-12 { (freq_ghz - f0) / (f1 - f0) } else { 0.0 };
        return Some(y0 + t * (y1 - y0));
    }

    let p = spec_entry(spec, jesd)?;
    if matches!(curve_type, LimitCurveType::DiffIld | LimitCurveType::SeIld) && freq_ghz > p.f_nyq_ghz * 1.0001 {
        return Option::None;
    }
    if freq_ghz > p.f_max_ghz * 1.15 { return Option::None; }

    let se_il_offset = if curve_type.is_single_ended() { -0.5 } else { 0.0 };
    let se_rl_offset = if curve_type.is_single_ended() { 1.5 } else { 0.0 };
    let se_icr_offset = if curve_type.is_single_ended() { -2.0 } else { 0.0 };
    let ratio = (freq_ghz / p.f_nyq_ghz.max(1e-6)).max(0.0);

    let val = match curve_type {
        LimitCurveType::DiffIl | LimitCurveType::SeIl => {
            let raw_il = -((-p.il_nyq_db) * (0.45 * ratio.sqrt() + 0.55 * ratio) + (-se_il_offset));
            raw_il * (budget.il_budget_pct.clamp(1.0, 300.0) / 100.0)
        }
        LimitCurveType::DiffRl | LimitCurveType::SeRl => {
            let (src, _) = find_family_reach_rl_source(&p, jesd);
            let (rl_lf, rl_nyq) = src.rl_native.unwrap_or((-16.0, -9.0));
            let r_clamped = ratio.min(1.5);
            let rl = rl_lf + (rl_nyq - rl_lf) * (r_clamped.powf(0.8)).min(1.1);
            (rl + se_rl_offset + budget.rl_offset_db).min(-1.0)
        }
        LimitCurveType::DiffIld | LimitCurveType::SeIld => {
            let (src, _) = find_family_reach_ild_source(&p, jesd);
            let ild_spec = src.ild_native.unwrap_or(IldSpec::FlatToNyq { flat_db: 1.5 });
            let add_se = if curve_type.is_single_ended() { 0.25 } else { 0.0 };
            let r = ratio.min(1.0);
            match ild_spec {
                IldSpec::FunnelToNyq { low_db, nyq_db } => (low_db + (nyq_db - low_db) * r) + add_se,
                IldSpec::FunnelThenFlat { low_db, corner_frac, flat_db } => {
                    let cf = corner_frac.clamp(0.05, 1.0);
                    let base = if r < cf { low_db + (flat_db - low_db) * (r / cf) } else { flat_db };
                    base + add_se
                }
                IldSpec::FlatToNyq { flat_db } => flat_db + add_se,
            }
        }
        LimitCurveType::DiffIcr | LimitCurveType::SeIcr => {
            let f_safe = freq_ghz.max(0.05);
            let icr = p.icr_nyq_db - 13.3 * (f_safe / p.f_nyq_ghz.max(0.1)).log10();
            (icr + se_icr_offset).clamp(5.0, 50.0)
        }
    };
    Some(val)
}

pub fn sample_limit_curves(
    spec: SpecStandard,
    curve_type: LimitCurveType,
    jesd: &JesdConfig,
    target_z: &TargetZConfig,
    single_via: &SingleViaConfig,
    budget: &LinkBudgetConfig,
    user_pts: &[UserLimitPoint],
    nyq_ghz: f64,
    f_min_ghz: f64,
    f_max_ghz: f64,
    upward_ceil_z: Option<f64>,
) -> Vec<(String, Vec<[f64; 2]>)> {
    if spec == SpecStandard::None { return Vec::new(); }

    if spec == SpecStandard::TargetImpedance {
        let z = target_z.target_z_ohms.max(1e-12);
        let fmax = (target_z.f_max_mhz / 1000.0).max(1e-9);
        let lo = f_min_ghz.max(1e-12).min(fmax * 0.99);
        let mut pts = vec![[lo, z], [fmax, z]];
        if let Some(ceil_z) = upward_ceil_z {
            if ceil_z > z { pts.push([fmax, ceil_z]); }
        }
        return vec![(format!("Target Z ({:.3e} Ohm <= {:.1} MHz)", z, target_z.f_max_mhz), pts)];
    }

    if spec == SpecStandard::SingleVia {
        let lo = f_min_ghz.min(nyq_ghz * 0.1).max(1e-5);
        let hi = nyq_ghz.max(lo + 1e-4);
        return vec![(format!("Single Via RL ({:.2} dB <= {:.2}G)", single_via.diff_rl_db, hi), vec![[lo, single_via.diff_rl_db], [hi, single_via.diff_rl_db]])];
    }

    if spec == SpecStandard::UserDefined {
        let mut pts: Vec<[f64; 2]> = user_pts.iter().filter(|p| p.freq_ghz.is_finite() && p.limit_db.is_finite()).map(|p| [p.freq_ghz, p.limit_db]).collect();
        pts.sort_by(|a, b| a[0].partial_cmp(&b[0]).unwrap_or(std::cmp::Ordering::Equal));
        if pts.len() == 1 {
            let y = pts[0][1];
            pts = vec![[f_min_ghz.max(0.001), y], [f_max_ghz.max(1.0), y]];
        }
        return vec![("Limit: User Defined".to_string(), pts)];
    }

    let p = match spec_entry(spec, jesd) { Some(v) => v, Option::None => return Vec::new() };
    let lo = f_min_ghz.max(0.005);
    let is_ild = matches!(curve_type, LimitCurveType::DiffIld | LimitCurveType::SeIld);
    let hi = if is_ild { p.f_nyq_ghz } else { f_max_ghz.min(p.f_max_ghz * 1.1).max(lo + 0.1) };
    if hi <= lo { return Vec::new(); }

    let n_pts = 200;
    let mut main_pts = Vec::with_capacity(n_pts);
    let mut neg_ild_pts = Vec::with_capacity(n_pts);

    for i in 0..n_pts {
        let f = lo + (hi - lo) * (i as f64 / (n_pts - 1) as f64);
        if let Some(v) = evaluate_limit_value(spec, curve_type, jesd, target_z, single_via, budget, user_pts, nyq_ghz, f) {
            main_pts.push([f, v]);
            if is_ild { neg_ild_pts.push([f, -v]); }
        }
    }

    let mut label = format!("Limit: {} [{}]", spec.label(), curve_type.label());
    if spec_limit_provenance_note(spec, curve_type, jesd).is_some() { label.push_str(" (Scaled Fallback)"); }
    let mut out = vec![(label, main_pts)];
    if !neg_ild_pts.is_empty() { out.push((format!("Limit (-): {}", curve_type.label()), neg_ild_pts)); }
    out
}
'@
[IO.File]::WriteAllText((Join-Path $srcDir "specs.rs"), $specsRs + [Environment]::NewLine, (New-Object System.Text.UTF8Encoding $false))
Write-Host "[OK] Part 2/8 complete (specs.rs)." -ForegroundColor Green
