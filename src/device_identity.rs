#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct DeviceIdentityResponse {
    pub mac: Option<String>,
    pub platform: String,
}

pub fn resolve_device_identity() -> DeviceIdentityResponse {
    DeviceIdentityResponse {
        mac: primary_mac(),
        platform: platform_label().to_string(),
    }
}

fn primary_mac() -> Option<String> {
    mac_address::get_mac_address()
        .ok()
        .flatten()
        .map(|addr| addr.to_string())
}

fn platform_label() -> &'static str {
    #[cfg(target_os = "windows")]
    {
        "Win32"
    }
    #[cfg(target_os = "macos")]
    {
        "MacIntel"
    }
    #[cfg(target_os = "linux")]
    {
        "Linux"
    }
    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    {
        "unknown"
    }
}
