use serde::Serialize;

use crate::presets::{self, MIN_AMD_DRIVER_STR};

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Hardware {
    pub gpu: Option<String>,
    pub vendor_id: Option<u32>,
    /// An AMD Radeon RX 9000 (RDNA 4) card ([`is_rdna4`]).
    pub rdna4: bool,
    pub vram_bytes: Option<usize>,
    pub ram_bytes: Option<u64>,
    pub amd_driver: Option<String>,
    pub amd_driver_ok: bool,
    pub min_amd_driver: &'static str,
    pub max_preset: &'static str,
    pub logical_cores: usize,
    pub cpu: Cpu,
    pub os: String,
}

/// The CPU as the game sizes its pipeline and shader compile workers by
/// (`larp_core::cpu`): name, core design, cores and compute class.
#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Cpu {
    /// The marketing name, `None` when the CPU reports none.
    pub name: Option<String>,
    /// The core design (`Zen4`, `AlderLake`, `Unknown`).
    pub arch: String,
    pub p_cores: usize,
    pub e_cores: usize,
    pub threads: usize,
    /// Throughput in Zen 3 core equivalents, one decimal.
    pub compute: f32,
    /// `low`, `mid`, `high` or `enthusiast`.
    pub tier: &'static str,
}

pub fn cpu() -> Cpu {
    use larp_core::cpu::Tier;
    let p = larp_core::cpu::profile();
    let compute = p.compute();
    let t = &p.topology;
    Cpu {
        name: (!p.brand.is_empty()).then(|| p.brand.clone()),
        arch: format!("{:?}", p.arch),
        p_cores: t.p_cores,
        e_cores: t.e_cores,
        threads: t.logical,
        compute: (compute.total() * 10.0).round() / 10.0,
        tier: match compute.tier() {
            Tier::Low => "low",
            Tier::Mid => "mid",
            Tier::High => "high",
            Tier::Enthusiast => "enthusiast",
        },
    }
}

/// The game's memory tuning turned on by default on an RDNA 4 card: the
/// kept mip textures trimmed in steps with small ones last
/// (`LARP_SMART_TRIM`), and fine ones unseen for a second dropped early
/// (`LARP_VIEW_RESIDENCY`). From the jaxe fork, which turns them on for
/// RDNA 4 only. A value the player set (their environment or the custom
/// environment variables) wins.
pub const RDNA4_MEMORY_ENV: &[(&str, &str)] = &[("LARP_SMART_TRIM", "1"), ("LARP_VIEW_RESIDENCY", "1")];

/// Defaults for an AMD integrated GPU (UMA, [`is_amd_igpu`]): the memory
/// tuning of [`RDNA4_MEMORY_ENV`], the memory saver, and the scheduling the
/// Radeon 890M (same RDNA 3.5 family) user in issue #126 reported as a huge
/// improvement: list translators awaited by a title thread raised above the
/// title's own threads (`LARP_THIN_BOOST=highest`), and decompression workers
/// yielding while a title thread waits on them (`LARP_DSTORAGE_YIELD_MS=4`).
/// The memory saver otherwise turns itself on for PCs with 24 GiB of RAM
/// installed or less, while an APU may have 32 GiB installed with 8 GiB
/// carved out for the card. A value the player set (their environment or the
/// custom environment variables) wins.
pub const IGPU_ENV: &[(&str, &str)] = &[
    ("LARP_SMART_TRIM", "1"),
    ("LARP_VIEW_RESIDENCY", "1"),
    ("LARP_MEMORY_SAVER", "1"),
    ("LARP_THIN_BOOST", "highest"),
    ("LARP_DSTORAGE_YIELD_MS", "4"),
];

/// Whether the adapter is an AMD integrated GPU (an APU's Radeon: Radeon
/// 860M / 890M / 880M Graphics, 8060S, Radeon Graphics, Vega 8 Graphics,
/// 610M, 680M, R-series Graphics), and not a discrete Radeon (RX ..., R9/R7/R5
/// with a model number, HD ..., Radeon VII, Pro / AI PRO, a mobile discrete
/// like the RX 7600M XT).
pub fn is_amd_igpu(vendor_id: Option<u32>, gpu: Option<&str>) -> bool {
    if vendor_id != Some(0x1002) {
        return false;
    }
    let Some(gpu) = gpu else { return false };
    let upper = gpu.to_ascii_uppercase();
    let tokens: Vec<&str> = upper
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|t| !t.is_empty())
        .collect();
    for (i, &t) in tokens.iter().enumerate() {
        // A model number after the line's name: "R9 390", "R5 230", "HD 7970",
        // "HD 8790M", "HD 8650G" (while "R7 Graphics" has none).
        let model_after = tokens.get(i + 1).is_some_and(|n| n.starts_with(|c: char| c.is_ascii_digit()));
        match t {
            "RX" | "PRO" | "VII" => return false,
            "R9" | "R7" | "R5" | "HD" if model_after => return false,
            _ => {}
        }
    }
    if tokens.contains(&"GRAPHICS") {
        return true;
    }
    tokens.iter().enumerate().any(|(i, &t)| {
        if t == "VEGA" {
            return tokens.get(i + 1).is_some_and(|n| n.chars().all(|c| c.is_ascii_digit()));
        }
        let digits = t.strip_suffix('M').or_else(|| t.strip_suffix('S')).unwrap_or("");
        !digits.is_empty() && digits.len() <= 4 && digits.chars().all(|c| c.is_ascii_digit())
    })
}

/// Whether the adapter is an AMD RDNA 4 card: AMD's vendor ID and a name of
/// the RX 9000 series ("Radeon RX 9070 XT", "RX 9060 XT") or of the
/// workstation R9000 series ("Radeon AI PRO R9700").
pub fn is_rdna4(vendor_id: Option<u32>, gpu: Option<&str>) -> bool {
    if vendor_id != Some(0x1002) {
        return false;
    }
    let Some(gpu) = gpu else { return false };
    let upper = gpu.to_ascii_uppercase();
    // "RX" or "R" then optional spaces, then 9 and three more digits.
    let series = |prefix: &str| {
        upper.match_indices(prefix).any(|(at, _)| {
            let before_ok = upper[..at].chars().next_back().is_none_or(|c| !c.is_ascii_alphanumeric());
            let rest = upper[at + prefix.len()..].trim_start();
            let digits: String = rest.chars().take_while(char::is_ascii_digit).collect();
            before_ok && digits.len() == 4 && digits.starts_with('9')
        })
    };
    series("RX") || series("R")
}

#[cfg(windows)]
fn query_reg_output(args: &[&str]) -> Option<String> {
    let out = crate::process::command("reg.exe").args(args).output().ok()?;
    if !out.status.success() {
        return None;
    }
    Some(String::from_utf8_lossy(&out.stdout).into_owned())
}

#[cfg(windows)]
fn extract_reg_value(section: &str, name: &str) -> Option<String> {
    section.lines().find_map(|line| {
        let line = line.trim();
        let rest = line.strip_prefix(name)?;
        if !rest.starts_with(char::is_whitespace) {
            return None;
        }
        let rest = rest.trim_start();
        let (_kind, data) = rest.split_once(char::is_whitespace)?;
        let val = data.trim();
        (!val.is_empty()).then(|| val.to_owned())
    })
}

#[cfg(any(windows, test))]
type DriverVersion = ((u32, u32, u32), String);

#[cfg(any(windows, test))]
fn newest(current: Option<DriverVersion>, candidate: DriverVersion) -> DriverVersion {
    match current {
        Some(previous) if previous.0 >= candidate.0 => previous,
        _ => candidate,
    }
}

/// Reads the installed AMD Adrenalin software version (e.g. `"26.11.2"`) from Windows registry.
/// Prefers the display adapter subkey matching `gpu_name`, then any AMD display adapter subkey
/// (highest version), then `HKLM\SOFTWARE\AMD\CN`.
#[cfg(windows)]
pub fn detect_amd_driver(gpu_name: Option<&str>) -> Option<String> {
    const DISPLAY_CLASS: &str =
        r"HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}";

    let mut matched = None;
    let mut best_any = None;

    if let Some(output) = query_reg_output(&["query", DISPLAY_CLASS, "/s", "/v", "RadeonSoftwareVersion"]) {
        let mut current_key = String::new();
        for line in output.lines() {
            let trimmed = line.trim();
            if trimmed.starts_with("HKEY_") {
                current_key = trimmed.to_owned();
                continue;
            }
            if let Some(ver) = extract_reg_value(trimmed, "RadeonSoftwareVersion") {
                if let Some(parsed) = presets::parse_amd_driver_version(&ver) {
                    if let Some(target_gpu) = gpu_name
                        && !current_key.is_empty()
                        && let Some(desc_out) =
                            query_reg_output(&["query", &current_key, "/v", "DriverDesc"])
                        && let Some(desc) = extract_reg_value(&desc_out, "DriverDesc")
                        && desc.eq_ignore_ascii_case(target_gpu)
                    {
                        matched = Some(newest(matched, (parsed, ver.clone())));
                    }
                    best_any = Some(newest(best_any, (parsed, ver)));
                }
            }
        }
    }

    if let Some((_, ver)) = matched.or(best_any) {
        return Some(ver);
    }

    query_reg_output(&["query", r"HKLM\SOFTWARE\AMD\CN", "/v", "RadeonSoftwareVersion"])
        .and_then(|out| extract_reg_value(&out, "RadeonSoftwareVersion"))
}

#[cfg(not(windows))]
pub fn detect_amd_driver(_gpu_name: Option<&str>) -> Option<String> {
    None
}

#[cfg(windows)]
pub fn detect() -> Hardware {
    use windows::{
        Wdk::System::SystemServices::RtlGetVersion,
        Win32::{
            Graphics::Dxgi::{
                CreateDXGIFactory1, DXGI_ADAPTER_FLAG_SOFTWARE,
                DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IDXGIAdapter1, IDXGIFactory1, IDXGIFactory6,
            },
            System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX, OSVERSIONINFOW},
        },
        core::Interface,
    };

    let mut version = OSVERSIONINFOW {
        dwOSVersionInfoSize: std::mem::size_of::<OSVERSIONINFOW>() as u32,
        ..Default::default()
    };
    // DXGI fills the adapter descriptor and ntdll fills the sized version structure.
    let adapter = unsafe {
        CreateDXGIFactory1::<IDXGIFactory1>()
            .ok()
            .and_then(|factory| {
                let preferred = factory.cast::<IDXGIFactory6>().ok();
                (0..)
                    .map_while(|index| {
                        preferred
                            .as_ref()
                            .map_or_else(
                                || factory.EnumAdapters1(index),
                                |factory| {
                                    factory.EnumAdapterByGpuPreference::<IDXGIAdapter1>(
                                        index,
                                        DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE,
                                    )
                                },
                            )
                            .ok()
                    })
                    .filter_map(|adapter| adapter.GetDesc1().ok())
                    .find(|desc| desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32 == 0)
            })
    };
    let ram_bytes = unsafe {
        let mut memory = MEMORYSTATUSEX {
            dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
            ..Default::default()
        };
        GlobalMemoryStatusEx(&mut memory)
            .ok()
            .map(|()| memory.ullTotalPhys)
    };
    let os = if unsafe { RtlGetVersion(&mut version) }.is_ok() {
        let name = if version.dwBuildNumber >= 22000 {
            "Windows 11"
        } else {
            "Windows"
        };
        format!(
            "{name} · {}.{}.{}",
            version.dwMajorVersion, version.dwMinorVersion, version.dwBuildNumber
        )
    } else {
        "Windows".into()
    };
    let gpu = adapter.as_ref().map(|desc| {
        String::from_utf16_lossy(&desc.Description)
            .trim_end_matches('\0')
            .to_owned()
    });
    let vendor_id = adapter.as_ref().map(|desc| desc.VendorId);
    let rdna4 = is_rdna4(vendor_id, gpu.as_deref());
    let igpu = is_amd_igpu(vendor_id, gpu.as_deref());
    let vram_bytes = adapter.map(|desc| desc.DedicatedVideoMemory);
    let amd_driver = if vendor_id == Some(0x1002) {
        detect_amd_driver(gpu.as_deref())
    } else {
        None
    };
    let amd_driver_ok = if vendor_id == Some(0x1002) {
        amd_driver
            .as_deref()
            .is_some_and(presets::amd_driver_meets_minimum)
    } else {
        true
    };
    let vram_gb = vram_bytes.unwrap_or(0) as f64 / (1u64 << 30) as f64;
    let ram_gb = ram_bytes.unwrap_or(0) as f64 / (1u64 << 30) as f64;
    // An integrated Radeon has no memory of its own: Medium's FSR Balanced,
    // 2x frame generation and default textures are too much for it, so Low
    // (Series S, 1080p, FSR Performance, frame generation off, textures two
    // levels down) is its ceiling. Graphics Override still unlocks the rest.
    let max_tier = if igpu { presets::Tier::Low } else { presets::max_unlocked_tier(vram_gb, ram_gb) };
    let max_preset = max_tier.id();

    Hardware {
        gpu,
        vendor_id,
        rdna4,
        vram_bytes,
        ram_bytes,
        amd_driver,
        amd_driver_ok,
        min_amd_driver: MIN_AMD_DRIVER_STR,
        max_preset,
        logical_cores: std::thread::available_parallelism().map_or(1, usize::from),
        cpu: cpu(),
        os,
    }
}

#[cfg(not(windows))]
pub fn detect() -> Hardware {
    Hardware {
        gpu: None,
        vendor_id: None,
        rdna4: false,
        vram_bytes: None,
        ram_bytes: None,
        amd_driver: None,
        amd_driver_ok: true,
        min_amd_driver: MIN_AMD_DRIVER_STR,
        max_preset: presets::Tier::Low.id(),
        logical_cores: std::thread::available_parallelism().map_or(1, usize::from),
        cpu: cpu(),
        os: std::env::consts::OS.to_owned(),
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn newest_driver_is_independent_of_registry_order() {
        let newer = ((26, 11, 2), String::from("26.11.2"));
        let older = ((26, 8, 1), String::from("26.8.1"));
        assert_eq!(super::newest(Some(newer.clone()), older.clone()), newer);
        assert_eq!(super::newest(Some(older), newer.clone()), newer);
    }

    use super::{is_amd_igpu, is_rdna4};

    #[test]
    fn amd_integrated_gpus_are_told_apart_from_discrete_radeons() {
        for name in [
            "AMD Radeon(TM) 860M Graphics",
            "AMD Radeon 890M Graphics",
            "AMD Radeon(TM) 780M Graphics",
            "AMD Radeon(TM) 8060S Graphics",
            "AMD Radeon(TM) Graphics",
            "AMD Radeon Vega 8 Graphics",
            "AMD Radeon(TM) Vega 10 Graphics",
            "AMD Radeon(TM) 610M",
            "AMD Radeon 680M",
            "AMD Radeon(TM) 880M",
            "AMD Radeon(TM) R7 Graphics",
        ] {
            assert!(is_amd_igpu(Some(0x1002), Some(name)), "{name}");
        }
        for name in [
            "AMD Radeon RX 9070 XT",
            "AMD Radeon RX 7900 XTX",
            "AMD Radeon RX 6800 XT",
            "AMD Radeon RX 580",
            "AMD Radeon RX 7600M XT",
            "AMD Radeon RX Vega 64",
            "AMD Radeon VII",
            "AMD Radeon PRO W7900",
            "AMD Radeon AI PRO R9700",
            "AMD Radeon R9 390",
            "AMD Radeon R7 240",
            "AMD Radeon HD 7970",
            "AMD Radeon HD 8790M",
            "AMD Radeon R7 M370",
            "AMD Radeon 625",
        ] {
            assert!(!is_amd_igpu(Some(0x1002), Some(name)), "{name}");
        }
        assert!(!is_amd_igpu(Some(0x10de), Some("NVIDIA GeForce RTX 4060")));
        assert!(!is_amd_igpu(None, Some("AMD Radeon 890M Graphics")));
        assert!(!is_amd_igpu(Some(0x1002), None));
    }

    #[test]
    fn rdna4_is_the_rx_9000_and_r9000_series_of_amd_only() {
        for name in [
            "AMD Radeon RX 9070 XT",
            "AMD Radeon RX 9070",
            "AMD Radeon RX 9070 GRE",
            "AMD Radeon RX 9060 XT",
            "AMD Radeon RX9070XT",
            "AMD Radeon AI PRO R9700",
        ] {
            assert!(is_rdna4(Some(0x1002), Some(name)), "{name}");
        }
        for name in [
            "AMD Radeon RX 7900 XTX",
            "AMD Radeon RX 6800 XT",
            "AMD Radeon RX 580",
            "AMD Radeon(TM) 890M Graphics",
            "AMD Radeon RX 90",
            "AMD Radeon PRO W7900",
        ] {
            assert!(!is_rdna4(Some(0x1002), Some(name)), "{name}");
        }
        assert!(!is_rdna4(Some(0x10de), Some("NVIDIA GeForce RTX 9070")));
        assert!(!is_rdna4(None, Some("AMD Radeon RX 9070 XT")));
        assert!(!is_rdna4(Some(0x1002), None));
    }
}
