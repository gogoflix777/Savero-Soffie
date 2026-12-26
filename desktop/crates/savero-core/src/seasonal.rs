//! Calendar-Aware Seasonal Themes & Celebrations Engine (Indonesia + Global + Couple).
//!
//! Automatically activates festive atmosphere, interactive Canvas physics particles
//! (e.g. real snow piles reacting to scroll/hover velocity on Christmas), and seasonal
//! Cinema Hero/Shelf curation — always user-toggleable on/off from topbar or Settings.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SeasonalThemeKind {
    #[default]
    None,
    Christmas,
    NewYear,
    LunarNewYear,
    Valentines,
    RamadanEid,
    IndependenceDay,
    CoupleAnniversary,
    Halloween,
}

impl SeasonalThemeKind {
    pub const ALL_FESTIVE: [Self; 8] = [
        Self::Christmas,
        Self::NewYear,
        Self::LunarNewYear,
        Self::Valentines,
        Self::RamadanEid,
        Self::IndependenceDay,
        Self::CoupleAnniversary,
        Self::Halloween,
    ];

    #[must_use]
    pub const fn id(self) -> &'static str {
        match self {
            Self::None => "none",
            Self::Christmas => "christmas",
            Self::NewYear => "new_year",
            Self::LunarNewYear => "lunar_new_year",
            Self::Valentines => "valentines",
            Self::RamadanEid => "ramadan_eid",
            Self::IndependenceDay => "independence_day",
            Self::CoupleAnniversary => "couple_anniversary",
            Self::Halloween => "halloween",
        }
    }

    #[must_use]
    pub fn from_id(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "none" | "off" => Some(Self::None),
            "christmas" | "natal" => Some(Self::Christmas),
            "new_year" | "tahun_baru" => Some(Self::NewYear),
            "lunar_new_year" | "imlek" => Some(Self::LunarNewYear),
            "valentines" | "valentine" => Some(Self::Valentines),
            "ramadan_eid" | "ramadan" | "lebaran" => Some(Self::RamadanEid),
            "independence_day" | "hut_ri" => Some(Self::IndependenceDay),
            "couple_anniversary" | "anniversary" => Some(Self::CoupleAnniversary),
            "halloween" => Some(Self::Halloween),
            _ => None,
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::None => "Normal",
            Self::Christmas => "Natal",
            Self::NewYear => "Tahun Baru",
            Self::LunarNewYear => "Imlek",
            Self::Valentines => "Valentine",
            Self::RamadanEid => "Ramadan & Lebaran",
            Self::IndependenceDay => "HUT RI",
            Self::CoupleAnniversary => "Anniversary",
            Self::Halloween => "Halloween",
        }
    }

    #[must_use]
    pub const fn greeting_badge(self) -> &'static str {
        match self {
            Self::None => "",
            Self::Christmas => "Spesial Natal",
            Self::NewYear => "Selamat Tahun Baru",
            Self::LunarNewYear => "Gong Xi Fa Cai",
            Self::Valentines => "Hari Kasih Sayang",
            Self::RamadanEid => "Berkah Ramadan & Lebaran",
            Self::IndependenceDay => "Dirgahayu Indonesia",
            Self::CoupleAnniversary => "Happy Anniversary",
            Self::Halloween => "Malam Halloween",
        }
    }

    #[must_use]
    pub const fn shelf_title(self) -> &'static str {
        match self {
            Self::None => "",
            Self::Christmas => "Spesial Natal Berdua",
            Self::NewYear => "Tontonan Seru Awal Tahun",
            Self::LunarNewYear => "Sinema Asia Spesial Imlek",
            Self::Valentines => "Romantis Spesial Valentine",
            Self::RamadanEid => "Hangat Bersama di Bulan Suci",
            Self::IndependenceDay => "Sinema Nusantara Pilihan",
            Self::CoupleAnniversary => "Romansa Pilihan Hari Jadi",
            Self::Halloween => "Horor & Misteri Malam Halloween",
        }
    }

    /// Particle physics engine preset rendered on the 60/120fps overlay `<canvas>`.
    #[must_use]
    pub const fn particle_mode(self) -> &'static str {
        match self {
            Self::None => "off",
            Self::Christmas => "snow",
            Self::NewYear => "fireworks",
            Self::LunarNewYear => "lanterns",
            Self::Valentines => "petals",
            Self::RamadanEid => "stars",
            Self::IndependenceDay => "ribbons",
            Self::CoupleAnniversary => "confetti",
            Self::Halloween => "embers",
        }
    }

    /// TMDB keyword ID for authentic holiday catalog curation (`with_keywords=...`).
    #[must_use]
    pub const fn tmdb_keyword_id(self) -> Option<&'static str> {
        match self {
            Self::Christmas => Some("207317"),
            Self::Halloween => Some("3335"),
            Self::Valentines => Some("9840"),
            Self::NewYear => Some("613"),
            Self::CoupleAnniversary => Some("9840"),
            _ => None,
        }
    }

    /// Fallback TMDB genre IDs when a holiday uses regional/mood discovery instead of a keyword.
    #[must_use]
    pub const fn tmdb_genre_fallback(self) -> &'static str {
        match self {
            Self::Christmas => "10751|35|14",
            Self::NewYear => "35|12|10751",
            Self::LunarNewYear => "28|14|35",
            Self::Valentines | Self::CoupleAnniversary => "10749|18",
            Self::RamadanEid => "18|10751",
            Self::IndependenceDay => "18|28|36",
            Self::Halloween => "27|53|9648",
            Self::None => "18",
        }
    }

    /// Optional original language filter for cultural celebrations (e.g. HUT RI -> `id`, Imlek -> `zh`).
    #[must_use]
    pub const fn tmdb_original_language(self) -> Option<&'static str> {
        match self {
            Self::IndependenceDay => Some("id"),
            Self::LunarNewYear => Some("zh"),
            _ => None,
        }
    }
}

/// Detects the active celebration automatically from the local calendar date (`year`, `month`, `day`)
/// plus the couple's custom anniversary date (`"YYYY-MM-DD"`, e.g. `"2026-08-26"`).
#[must_use]
pub fn detect_active_season(
    year: i32,
    month: u32,
    day: u32,
    anniversary_date: &str,
) -> SeasonalThemeKind {
    // 1. Couple's own Anniversary (±2 days) takes highest personal priority!
    if let Some((ann_m, ann_d)) = parse_month_day(anniversary_date)
        && is_within_days(month, day, ann_m, ann_d, 2)
    {
        return SeasonalThemeKind::CoupleAnniversary;
    }

    // 2. Christmas / Natal (Dec 15 – Dec 31)
    if month == 12 && day >= 15 {
        return SeasonalThemeKind::Christmas;
    }

    // 3. New Year (Jan 1 – Jan 5)
    if month == 1 && day <= 5 {
        return SeasonalThemeKind::NewYear;
    }

    // 4. Valentine's Day (Feb 10 – Feb 16)
    if month == 2 && (10..=16).contains(&day) {
        return SeasonalThemeKind::Valentines;
    }

    // 5. HUT RI / Indonesian Independence Day (Aug 15 – Aug 19)
    if month == 8 && (15..=19).contains(&day) {
        return SeasonalThemeKind::IndependenceDay;
    }

    // 6. Halloween (Oct 22 – Nov 2)
    if (month == 10 && day >= 22) || (month == 11 && day <= 2) {
        return SeasonalThemeKind::Halloween;
    }

    // 7. Lunar New Year / Imlek (2025–2035 table, ±4 days window)
    if let Some((imlek_m, imlek_d)) = lunar_new_year_date(year)
        && is_within_days(month, day, imlek_m, imlek_d, 4)
    {
        return SeasonalThemeKind::LunarNewYear;
    }

    // 8. Ramadan & Idul Fitri (2025–2035 Gregorian window: last 10 days of Ramadan through Eid +5)
    if is_ramadan_eid_window(year, month, day) {
        return SeasonalThemeKind::RamadanEid;
    }

    SeasonalThemeKind::None
}

fn parse_month_day(iso: &str) -> Option<(u32, u32)> {
    let mut parts = iso.trim().split('-');
    let _y = parts.next()?;
    let m: u32 = parts.next()?.parse().ok()?;
    let d: u32 = parts.next()?.get(..2)?.parse().ok()?;
    if (1..=12).contains(&m) && (1..=31).contains(&d) {
        Some((m, d))
    } else {
        None
    }
}

fn approx_day_of_year(month: u32, day: u32) -> i32 {
    const CUM: [i32; 12] = [0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334];
    let idx = month.saturating_sub(1).min(11) as usize;
    CUM[idx] + day as i32
}

fn is_within_days(m: u32, d: u32, target_m: u32, target_d: u32, radius: i32) -> bool {
    let diff = (approx_day_of_year(m, d) - approx_day_of_year(target_m, target_d)).abs();
    diff <= radius || (365 - diff).abs() <= radius
}

const fn lunar_new_year_date(year: i32) -> Option<(u32, u32)> {
    match year {
        2025 => Some((1, 29)),
        2026 => Some((2, 17)),
        2027 => Some((2, 6)),
        2028 => Some((1, 26)),
        2029 => Some((2, 13)),
        2030 => Some((2, 3)),
        2031 => Some((1, 23)),
        2032 => Some((2, 11)),
        2033 => Some((1, 31)),
        2034 => Some((2, 19)),
        2035 => Some((2, 8)),
        _ => None,
    }
}

fn is_ramadan_eid_window(year: i32, month: u32, day: u32) -> bool {
    // Approximate Eid al-Fitr dates (2025–2035); highlight window covers 20 days before Eid through +5 days after
    let eid = match year {
        2025 => (3, 31),
        2026 => (3, 20),
        2027 => (3, 9),
        2028 => (2, 26),
        2029 => (2, 14),
        2030 => (2, 4),
        2031 => (1, 24),
        2032 => (1, 14),
        2033 => (1, 3),
        2034 => (12, 12),
        2035 => (12, 1),
        _ => return false,
    };
    let cur = approx_day_of_year(month, day);
    let target = approx_day_of_year(eid.0, eid.1);
    let delta = cur - target;
    (-20..=5).contains(&delta)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_christmas_in_late_december() {
        assert_eq!(
            detect_active_season(2026, 12, 27, "2026-08-26"),
            SeasonalThemeKind::Christmas
        );
    }

    #[test]
    fn detects_couple_anniversary_and_indonesian_holidays() {
        assert_eq!(
            detect_active_season(2026, 8, 26, "2026-08-26"),
            SeasonalThemeKind::CoupleAnniversary
        );
        assert_eq!(
            detect_active_season(2026, 8, 17, "2026-08-26"),
            SeasonalThemeKind::IndependenceDay
        );
        assert_eq!(
            detect_active_season(2026, 3, 20, "2026-08-26"),
            SeasonalThemeKind::RamadanEid
        );
        assert_eq!(
            detect_active_season(2026, 2, 14, "2026-08-26"),
            SeasonalThemeKind::Valentines
        );
        assert_eq!(
            detect_active_season(2026, 10, 31, "2026-08-26"),
            SeasonalThemeKind::Halloween
        );
        assert_eq!(
            detect_active_season(2026, 5, 12, "2026-08-26"),
            SeasonalThemeKind::None
        );
    }
}
