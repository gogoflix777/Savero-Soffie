//! 1:1 Mathematical Port of iOS `ThemeEngine.swift` (WCAG 2.1 Tonal Engine + 6 Curated Presets).

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct RgbColor {
    pub r: u8,
    pub g: u8,
    pub b: u8,
}

impl RgbColor {
    #[must_use]
    pub const fn new(r: u8, g: u8, b: u8) -> Self {
        Self { r, g, b }
    }

    #[must_use]
    pub fn from_hex(hex: &str) -> Option<Self> {
        let cleaned = hex.trim().trim_start_matches('#');
        if cleaned.len() != 6 {
            return None;
        }
        let val = u32::from_str_radix(cleaned, 16).ok()?;
        Some(Self {
            r: ((val >> 16) & 0xFF) as u8,
            g: ((val >> 8) & 0xFF) as u8,
            b: (val & 0xFF) as u8,
        })
    }

    #[must_use]
    pub fn hex_string(self) -> String {
        format!("#{:02X}{:02X}{:02X}", self.r, self.g, self.b)
    }

    #[must_use]
    pub fn hex_bare(self) -> String {
        format!("{:02X}{:02X}{:02X}", self.r, self.g, self.b)
    }

    #[must_use]
    pub fn rgba_css(self, alpha: f64) -> String {
        format!(
            "rgba({}, {}, {}, {:.3})",
            self.r,
            self.g,
            self.b,
            alpha.clamp(0.0, 1.0)
        )
    }

    /// WCAG 2.1 relative luminance matching `ThemeEngine.swift`.
    #[must_use]
    pub fn relative_luminance(self) -> f64 {
        fn linear(channel: u8) -> f64 {
            let v = f64::from(channel) / 255.0;
            if v <= 0.03928 {
                v / 12.92
            } else {
                ((v + 0.055) / 1.055).powf(2.4)
            }
        }
        0.2126 * linear(self.r) + 0.7152 * linear(self.g) + 0.0722 * linear(self.b)
    }

    #[must_use]
    pub fn hsl(self) -> (f64, f64, f64) {
        let rf = f64::from(self.r) / 255.0;
        let gf = f64::from(self.g) / 255.0;
        let bf = f64::from(self.b) / 255.0;
        let mx = rf.max(gf).max(bf);
        let mn = rf.min(gf).min(bf);
        let l = (mx + mn) * 0.5;
        let d = mx - mn;
        if d <= 1e-6 {
            return (0.0, 0.0, l);
        }
        let s = d / (1.0 - (2.0 * l - 1.0).abs()).max(1e-6);
        let mut h = if (mx - rf).abs() < 1e-9 {
            60.0 * (((gf - bf) / d) % 6.0)
        } else if (mx - gf).abs() < 1e-9 {
            60.0 * (((bf - rf) / d) + 2.0)
        } else {
            60.0 * (((rf - gf) / d) + 4.0)
        };
        h = ((h % 360.0) + 360.0) % 360.0;
        (h, s, l)
    }

    #[must_use]
    pub fn from_hsl(h: f64, s: f64, l: f64) -> Self {
        let hh = ((h % 360.0) + 360.0) % 360.0;
        let c = (1.0 - (2.0 * l - 1.0).abs()) * s;
        let x = c * (1.0 - (((hh / 60.0) % 2.0) - 1.0).abs());
        let m = l - c * 0.5;
        let (rf, gf, bf) = if hh < 60.0 {
            (c, x, 0.0)
        } else if hh < 120.0 {
            (x, c, 0.0)
        } else if hh < 180.0 {
            (0.0, c, x)
        } else if hh < 240.0 {
            (0.0, x, c)
        } else if hh < 300.0 {
            (x, 0.0, c)
        } else {
            (c, 0.0, x)
        };
        let to_u8 = |v: f64| ((v + m) * 255.0).round().clamp(0.0, 255.0) as u8;
        Self::new(to_u8(rf), to_u8(gf), to_u8(bf))
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ThemePreset {
    pub id: &'static str,
    pub name: &'static str,
    pub primary: RgbColor,
    pub accent: RgbColor,
    pub secondary: RgbColor,
}

/// 8 curated presets (6 iOS-synced palettes + authentic Netflix & Spotify themes).
pub const CURATED_PRESETS: [ThemePreset; 8] = [
    ThemePreset {
        id: "warm-charcoal",
        name: "Charcoal",
        primary: RgbColor::new(20, 19, 18),
        accent: RgbColor::new(235, 92, 114),
        secondary: RgbColor::new(218, 162, 86),
    },
    ThemePreset {
        id: "warm-linen",
        name: "Linen Hangat",
        primary: RgbColor::new(250, 247, 242),
        accent: RgbColor::new(214, 72, 96),
        secondary: RgbColor::new(196, 134, 62),
    },
    ThemePreset {
        id: "ios-dark",
        name: "Obsidian",
        primary: RgbColor::new(10, 10, 12),
        accent: RgbColor::new(10, 132, 255),
        secondary: RgbColor::new(94, 92, 230),
    },
    ThemePreset {
        id: "ios-light",
        name: "Porcelain",
        primary: RgbColor::new(255, 255, 255),
        accent: RgbColor::new(0, 122, 255),
        secondary: RgbColor::new(88, 86, 214),
    },
    ThemePreset {
        id: "netflix",
        name: "Netflix",
        primary: RgbColor::new(20, 20, 20),
        accent: RgbColor::new(229, 9, 20),
        secondary: RgbColor::new(184, 29, 36),
    },
    ThemePreset {
        id: "spotify",
        name: "Spotify",
        primary: RgbColor::new(18, 18, 18),
        accent: RgbColor::new(29, 185, 84),
        secondary: RgbColor::new(30, 215, 96),
    },
    ThemePreset {
        id: "forest",
        name: "Pine",
        primary: RgbColor::new(16, 26, 22),
        accent: RgbColor::new(52, 199, 112),
        secondary: RgbColor::new(198, 154, 78),
    },
    ThemePreset {
        id: "sand",
        name: "Sandstone",
        primary: RgbColor::new(244, 239, 230),
        accent: RgbColor::new(208, 92, 72),
        secondary: RgbColor::new(74, 138, 118),
    },
];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct MimoPalette {
    pub body: RgbColor,
    pub eye: RgbColor,
    pub accent: RgbColor,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct DerivedPalette {
    pub is_light: bool,
    pub canvas: RgbColor,
    pub surface: RgbColor,
    pub surface2: RgbColor,
    pub ink: RgbColor,
    pub secondary_ink: RgbColor,
    pub muted_ink: RgbColor,
    pub accent: RgbColor,
    pub accent_ink: RgbColor,
    pub secondary_accent: RgbColor,
    pub secondary_accent_ink: RgbColor,
    pub incoming_bubble: RgbColor,
    pub incoming_ink: RgbColor,
    pub mimo: MimoPalette,
}

impl DerivedPalette {
    /// Exact formula from `DerivedPalette.derive(...)` in `ThemeEngine.swift`.
    #[must_use]
    pub fn derive(
        primary: RgbColor,
        accent: RgbColor,
        secondary: Option<RgbColor>,
        surface_override: Option<RgbColor>,
    ) -> Self {
        let is_light = primary.relative_luminance() >= 0.34;
        let (ph, ps, pl) = primary.hsl();
        let accent_ink = if accent.relative_luminance() > 0.32 {
            RgbColor::new(11, 11, 13)
        } else {
            RgbColor::new(255, 255, 255)
        };

        let resolved_secondary = secondary.unwrap_or_else(|| {
            let (ah, asat, al) = accent.hsl();
            let l = if is_light {
                al.clamp(0.38, 0.56)
            } else {
                al.clamp(0.54, 0.72)
            };
            RgbColor::from_hsl(ah + 32.0, (asat * 0.82).max(0.32), l)
        });
        let secondary_accent_ink = if resolved_secondary.relative_luminance() > 0.36 {
            RgbColor::new(11, 11, 13)
        } else {
            RgbColor::new(255, 255, 255)
        };

        if is_light {
            let cs = (ps * 0.65).min(0.42);
            let cl = if pl >= 0.86 {
                (pl - 0.045).max(0.78)
            } else {
                (pl + 0.062).min(0.95)
            };
            let surf = surface_override.unwrap_or_else(|| RgbColor::from_hsl(ph, cs, cl));
            let (sh, ss, sl) = surf.hsl();
            let surf2 = RgbColor::from_hsl(sh, ss, (sl - 0.045).max(0.70));
            let ink = RgbColor::from_hsl(ph, (ps * 0.20).min(0.14), 0.09);
            let sec = RgbColor::from_hsl(ph, (ps * 0.22).min(0.16), 0.38);
            let mut_ink = RgbColor::from_hsl(ph, (ps * 0.16).min(0.14), 0.54);
            let body = if pl > 0.94 {
                RgbColor::new(26, 27, 32)
            } else {
                RgbColor::from_hsl(ph, (ps * 0.80).min(0.56), (pl - 0.52).max(0.18))
            };
            Self {
                is_light: true,
                canvas: primary,
                surface: surf,
                surface2: surf2,
                ink,
                secondary_ink: sec,
                muted_ink: mut_ink,
                accent,
                accent_ink,
                secondary_accent: resolved_secondary,
                secondary_accent_ink,
                incoming_bubble: surf,
                incoming_ink: ink,
                mimo: MimoPalette {
                    body,
                    eye: RgbColor::new(252, 252, 255),
                    accent,
                },
            }
        } else {
            let cs = (ps * 0.72).min(0.48);
            let cl = (pl + 0.058 + 0.020 * (1.0 - pl)).min(0.42);
            let surf = surface_override.unwrap_or_else(|| RgbColor::from_hsl(ph, cs, cl));
            let (sh, ss, sl) = surf.hsl();
            let surf2 = RgbColor::from_hsl(sh, ss, (sl + 0.055).min(0.50));
            let ink = RgbColor::from_hsl(ph, (ps * 0.14).min(0.10), 0.96);
            let sec = RgbColor::from_hsl(ph, (ps * 0.18).min(0.14), 0.66);
            let mut_ink = RgbColor::from_hsl(ph, (ps * 0.16).min(0.12), 0.48);
            let body = RgbColor::from_hsl(ph, (ps * 0.86).min(0.62), (pl + 0.08).min(0.34));
            Self {
                is_light: false,
                canvas: primary,
                surface: surf,
                surface2: surf2,
                ink,
                secondary_ink: sec,
                muted_ink: mut_ink,
                accent,
                accent_ink,
                secondary_accent: resolved_secondary,
                secondary_accent_ink,
                incoming_bubble: surf,
                incoming_ink: ink,
                mimo: MimoPalette {
                    body,
                    eye: RgbColor::new(252, 252, 255),
                    accent,
                },
            }
        }
    }

    #[must_use]
    pub fn from_preset_id(preset_id: &str) -> Self {
        let preset = CURATED_PRESETS
            .iter()
            .find(|p| p.id == preset_id)
            .copied()
            .unwrap_or(CURATED_PRESETS[0]);
        Self::derive(preset.primary, preset.accent, Some(preset.secondary), None)
    }

    /// Generates an inline CSS custom-property block applied to `.app-root`.
    #[must_use]
    pub fn to_inline_style(self) -> String {
        let sep_alpha = if self.is_light { 0.06 } else { 0.045 };
        let hover_alpha = if self.is_light { 0.045 } else { 0.065 };
        let active_alpha = if self.is_light { 0.085 } else { 0.12 };
        let glass_alpha = if self.is_light { 0.84 } else { 0.86 };
        let (ch, cs, cl) = self.canvas.hsl();
        let canvas_deep = if self.is_light {
            RgbColor::from_hsl(ch, (cs * 0.85).min(0.32), (cl - 0.045).max(0.84))
        } else {
            RgbColor::from_hsl(ch, (cs * 0.80).min(0.36), (cl - 0.032).max(0.025))
        };
        let sidebar_glass = if self.is_light {
            self.surface.rgba_css(0.82)
        } else {
            self.surface.rgba_css(0.84)
        };
        let glass_highlight = "transparent";
        let card_shadow = if self.is_light {
            "0 2px 10px rgba(0, 0, 0, 0.06), 0 1px 2px rgba(0, 0, 0, 0.04)"
        } else {
            "0 10px 28px rgba(0, 0, 0, 0.34)"
        };
        let modal_shadow = if self.is_light {
            "0 24px 64px rgba(0, 0, 0, 0.18)"
        } else {
            "0 28px 72px rgba(0, 0, 0, 0.62)"
        };
        format!(
            "--canvas:{};--canvas-deep:{};--surface:{};--surface2:{};--ink:{};--secondary-ink:{};--muted-ink:{};--accent:{};--accent-ink:{};--secondary-accent:{};--secondary-accent-ink:{};--incoming-bubble:{};--incoming-ink:{};--separator:{};--hover-bg:{};--active-bg:{};--glass-bg:{};--sidebar-glass:{};--glass-border:transparent;--glass-highlight:{};--card-shadow:{};--modal-shadow:{};--mimo-body:{};--mimo-eye:{};",
            self.canvas.hex_string(),
            canvas_deep.hex_string(),
            self.surface.hex_string(),
            self.surface2.hex_string(),
            self.ink.hex_string(),
            self.secondary_ink.hex_string(),
            self.muted_ink.hex_string(),
            self.accent.hex_string(),
            self.accent_ink.hex_string(),
            self.secondary_accent.hex_string(),
            self.secondary_accent_ink.hex_string(),
            self.incoming_bubble.hex_string(),
            self.incoming_ink.hex_string(),
            self.ink.rgba_css(sep_alpha),
            self.ink.rgba_css(hover_alpha),
            self.ink.rgba_css(active_alpha),
            self.surface.rgba_css(glass_alpha),
            sidebar_glass,
            glass_highlight,
            card_shadow,
            modal_shadow,
            self.mimo.body.hex_string(),
            self.mimo.eye.hex_string(),
        )
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WallpaperOption {
    pub id: &'static str,
    pub label: &'static str,
}

/// Exact Chat Wallpaper presets matching iOS `ChatWallpaperPreset` in `ThemeEngine.swift`.
pub const CHAT_WALLPAPERS: [WallpaperOption; 7] = [
    WallpaperOption {
        id: "none",
        label: "Polos",
    },
    WallpaperOption {
        id: "softDoodle",
        label: "Pola Halus",
    },
    WallpaperOption {
        id: "twilight",
        label: "Twilight",
    },
    WallpaperOption {
        id: "sakuraSilk",
        label: "Sakura",
    },
    WallpaperOption {
        id: "oceanMist",
        label: "Ocean",
    },
    WallpaperOption {
        id: "forestCalm",
        label: "Forest",
    },
    WallpaperOption {
        id: "warmSand",
        label: "Sand",
    },
];

/// Exact 1:1 iOS `ThemeEngine.accentSwatches`.
pub const ACCENT_SWATCHES: [(&str, RgbColor); 7] = [
    ("iOS Blue", RgbColor::new(0, 122, 255)),
    ("Sakura", RgbColor::new(235, 92, 114)),
    ("Emerald", RgbColor::new(48, 209, 88)),
    ("Violet", RgbColor::new(191, 90, 242)),
    ("Cyan", RgbColor::new(50, 210, 242)),
    ("Coral", RgbColor::new(255, 107, 91)),
    ("Amber", RgbColor::new(255, 179, 0)),
];

/// Exact 1:1 iOS `ThemeEngine.primarySwatches`.
pub const PRIMARY_SWATCHES: [(&str, RgbColor); 7] = [
    ("Charcoal", RgbColor::new(20, 19, 18)),
    ("OLED", RgbColor::new(10, 10, 12)),
    ("Midnight", RgbColor::new(13, 27, 42)),
    ("Forest", RgbColor::new(16, 26, 22)),
    ("Espresso", RgbColor::new(31, 23, 20)),
    ("Linen", RgbColor::new(250, 247, 242)),
    ("Porcelain", RgbColor::new(255, 255, 255)),
];

fn default_theme_mode() -> String {
    "dark".to_owned()
}

fn default_chat_wallpaper() -> String {
    "none".to_owned()
}

const fn default_wallpaper_dimming() -> u8 {
    20
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DesktopThemeSettings {
    pub preset_id: String,
    #[serde(default = "default_theme_mode")]
    pub theme_mode: String,
    pub custom_primary_hex: Option<String>,
    pub custom_accent_hex: Option<String>,
    #[serde(default)]
    pub custom_secondary_hex: Option<String>,
    #[serde(default)]
    pub use_custom_surface: bool,
    #[serde(default)]
    pub custom_surface_hex: Option<String>,
    #[serde(default = "default_chat_wallpaper")]
    pub chat_wallpaper: String,
    #[serde(default = "default_wallpaper_dimming")]
    pub wallpaper_dimming: u8,
}

impl Default for DesktopThemeSettings {
    fn default() -> Self {
        Self {
            preset_id: "warm-charcoal".to_owned(),
            theme_mode: "dark".to_owned(),
            custom_primary_hex: None,
            custom_accent_hex: None,
            custom_secondary_hex: None,
            use_custom_surface: false,
            custom_surface_hex: None,
            chat_wallpaper: "none".to_owned(),
            wallpaper_dimming: 20,
        }
    }
}

impl DesktopThemeSettings {
    #[must_use]
    pub fn resolve(&self) -> DerivedPalette {
        let base = CURATED_PRESETS
            .iter()
            .find(|p| p.id == self.preset_id)
            .copied()
            .unwrap_or(CURATED_PRESETS[0]);
        let primary = self
            .custom_primary_hex
            .as_deref()
            .and_then(RgbColor::from_hex)
            .unwrap_or(base.primary);
        let accent = self
            .custom_accent_hex
            .as_deref()
            .and_then(RgbColor::from_hex)
            .unwrap_or(base.accent);
        let secondary = self
            .custom_secondary_hex
            .as_deref()
            .and_then(RgbColor::from_hex)
            .unwrap_or(base.secondary);
        let surface_override = if self.use_custom_surface {
            self.custom_surface_hex
                .as_deref()
                .and_then(RgbColor::from_hex)
        } else {
            None
        };
        DerivedPalette::derive(primary, accent, Some(secondary), surface_override)
    }

    /// Generates CSS background style for the selected iOS Chat Wallpaper preset.
    #[must_use]
    pub fn chat_wallpaper_css(&self) -> String {
        let is_light = self.resolve().is_light;
        match self.chat_wallpaper.as_str() {
            "twilight" => {
                if is_light {
                    "linear-gradient(135deg, #EBF0FF 0%, #F5E8FC 100%)".to_owned()
                } else {
                    "linear-gradient(135deg, #0F1429 0%, #241438 100%)".to_owned()
                }
            }
            "sakuraSilk" => {
                if is_light {
                    "linear-gradient(135deg, #FFF0F5 0%, #FFF7ED 100%)".to_owned()
                } else {
                    "linear-gradient(135deg, #2B121F 0%, #170F1C 100%)".to_owned()
                }
            }
            "oceanMist" => {
                if is_light {
                    "linear-gradient(180deg, #E6F7FF 0%, #EDF2FC 100%)".to_owned()
                } else {
                    "linear-gradient(180deg, #0A1F30 0%, #0F1221 100%)".to_owned()
                }
            }
            "forestCalm" => {
                if is_light {
                    "linear-gradient(135deg, #E8F7ED 0%, #F5FAF2 100%)".to_owned()
                } else {
                    "linear-gradient(135deg, #0D211A 0%, #0A1412 100%)".to_owned()
                }
            }
            "warmSand" => {
                if is_light {
                    "linear-gradient(135deg, #F7F0E3 0%, #FCF7ED 100%)".to_owned()
                } else {
                    "linear-gradient(135deg, #261C14 0%, #17120F 100%)".to_owned()
                }
            }
            "softDoodle" => {
                if is_light {
                    "radial-gradient(rgba(20, 19, 18, 0.065) 1px, transparent 1px)".to_owned()
                } else {
                    "radial-gradient(rgba(245, 244, 242, 0.07) 1px, transparent 1px)".to_owned()
                }
            }
            _ => "var(--canvas)".to_owned(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn curated_presets_derive_valid_light_and_dark_surfaces() {
        let dark = DerivedPalette::from_preset_id("warm-charcoal");
        assert!(!dark.is_light);
        assert_eq!(dark.canvas.hex_string(), "#141312");
        assert_eq!(dark.accent.hex_string(), "#EB5C72");
        assert_eq!(dark.accent_ink.hex_string(), "#FFFFFF");

        let light = DerivedPalette::from_preset_id("warm-linen");
        assert!(light.is_light);
        assert_eq!(light.canvas.hex_string(), "#FAF7F2");
        assert_eq!(light.accent.hex_string(), "#D64860");
        assert!(light.ink.relative_luminance() < 0.05);

        let netflix = DerivedPalette::from_preset_id("netflix");
        assert!(!netflix.is_light);
        assert_eq!(netflix.canvas.hex_string(), "#141414");
        assert_eq!(netflix.accent.hex_string(), "#E50914");
        assert_eq!(netflix.accent_ink.hex_string(), "#FFFFFF");

        let spotify = DerivedPalette::from_preset_id("spotify");
        assert!(!spotify.is_light);
        assert_eq!(spotify.canvas.hex_string(), "#121212");
        assert_eq!(spotify.accent.hex_string(), "#1DB954");
        assert_eq!(spotify.accent_ink.hex_string(), "#0B0B0D");
    }

    #[test]
    fn hex_roundtrip_works() {
        let c = RgbColor::from_hex("#EB5C72").unwrap_or(RgbColor::new(0, 0, 0));
        assert_eq!(c, RgbColor::new(235, 92, 114));
        assert_eq!(c.hex_string(), "#EB5C72");
    }
}
