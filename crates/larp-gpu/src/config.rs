//! vodka_860m.ini configuration for AMD Radeon 860M (RDNA 3.5) optimizations

use std::collections::HashMap;
use std::sync::OnceLock;

/// Configuration loaded from vodka_860m.ini next to the executable
fn load_config() -> HashMap<String, String> {
    let mut config = HashMap::new();

    // Try to find config file next to executable
    if let Ok(exe_path) = std::env::current_exe() {
        if let Some(dir) = exe_path.parent() {
            let config_path = dir.join("vodka_860m.ini");
            if config_path.exists() {
                if let Ok(content) = std::fs::read_to_string(&config_path) {
                    for line in content.lines() {
                        let line = line.trim();
                        if line.is_empty() || line.starts_with('#') || line.starts_with(';') {
                            continue;
                        }
                        if let Some((key, value)) = line.split_once('=') {
                            config.insert(key.trim().to_lowercase(), value.trim().to_string());
                        }
                    }
                }
            }
        }
    }

    config
}

/// Get a config value with fallback to environment variable, then default
pub fn get_config<T: std::str::FromStr>(key: &str, env_key: &str, default: T) -> T
where
    T::Err: std::fmt::Debug,
{
    static CONFIG: OnceLock<HashMap<String, String>> = OnceLock::new();
    let config = CONFIG.get_or_init(load_config);

    // Priority: ini file > env var > default
    if let Some(v) = config.get(&key.to_lowercase()) {
        if let Ok(parsed) = v.parse::<T>() {
            return parsed;
        }
    }

    if let Ok(v) = std::env::var(env_key) {
        if let Ok(parsed) = v.parse::<T>() {
            return parsed;
        }
    }

    default
}

/// Get config as f32
pub fn get_f32(key: &str, env_key: &str, default: f32) -> f32 {
    get_config(key, env_key, default)
}

/// Get config as u32
pub fn get_u32(key: &str, env_key: &str, default: u32) -> u32 {
    get_config(key, env_key, default)
}

/// Get config as u64
pub fn get_u64(key: &str, env_key: &str, default: u64) -> u64 {
    get_config(key, env_key, default)
}

/// Get config as bool
pub fn get_bool(key: &str, env_key: &str, default: bool) -> bool {
    get_config(key, env_key, default)
}

/// 860M-specific configuration accessors
pub mod gfx1150 {
    use super::*;

    /// Reported VRAM budget in MB (caps QueryVideoMemoryInfo for LOCAL segment)
    /// Default: 5400 MB (5.27 GB) to leave headroom under 6.8 GB hardware limit
    pub fn reported_vram_budget_mb() -> u64 {
        get_u64("reported_vram_budget_mb", "LARP_REPORTED_VRAM_BUDGET_MB", 5400) << 20
    }

    /// MipLODBias injected into diffuse/albedo/normal samplers
    /// Range: 0.0 to 2.0, default 1.25
    pub fn mip_lod_bias() -> f32 {
        get_f32("mip_lod_bias", "LARP_MIP_LOD_BIAS", 1.25).clamp(0.0, 2.0)
    }

    /// Enable half-resolution DispatchRays for RTGI/reflection passes
    /// Default: true
    pub fn half_res_dxr() -> bool {
        get_bool("half_res_dxr", "LARP_HALF_RES_DXR", true)
    }

    /// TLAS update interval for dynamic instances (every N frames)
    /// Default: 2 (update every 2nd frame)
    pub fn tlas_update_interval() -> u32 {
        get_u32("tlas_update_interval", "LARP_TLAS_UPDATE_INTERVAL", 2).max(1)
    }

    /// Enable Wave32 preference for compute shaders
    /// Default: true
    pub fn prefer_wave32() -> bool {
        get_bool("prefer_wave32", "LARP_PREFER_WAVE32", true)
    }

    /// Log config at startup
    pub fn log_config() {
        tracing::info!(
            reported_vram_budget_mb = reported_vram_budget_mb() >> 20,
            mip_lod_bias = mip_lod_bias(),
            half_res_dxr = half_res_dxr(),
            tlas_update_interval = tlas_update_interval(),
            prefer_wave32 = prefer_wave32(),
            "vodka_860m config loaded"
        );
    }
}