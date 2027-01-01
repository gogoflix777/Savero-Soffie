//! Modular Show-Specific Theme Registry (`ShowThemeRegistry`).
//!
//! Maps signature franchises/series (starting with *Harry Potter* — both the
//! 2026 HBO TV series `224377` and all 8 Wizarding World feature films) to
//! curated editorial player palettes and interactive lore presets without
//! cluttering UI view modules.

use crate::models::CinemaMediaType;
use serde::{Deserialize, Serialize};

/// TMDB TV ID for the 2026 HBO *Harry Potter* series.
pub const HARRY_POTTER_SERIES_TMDB_ID: i64 = 224_377;

/// Official TMDB Movie IDs for all 8 *Harry Potter* feature films (Collection `1241`).
pub const HARRY_POTTER_MOVIE_TMDB_IDS: [i64; 8] = [
    671,    // Philosopher's / Sorcerer's Stone (2001)
    672,    // Chamber of Secrets (2002)
    673,    // Prisoner of Azkaban (2004)
    674,    // Goblet of Fire (2005)
    675,    // Order of the Phoenix (2007)
    767,    // Half-Blood Prince (2009)
    12_444, // Deathly Hallows – Part 1 (2010)
    12_445, // Deathly Hallows – Part 2 (2011)
];

/// Exclusive show themes supported by the Cinema Player workspace.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum ShowThemeKind {
    HarryPotter,
}

impl ShowThemeKind {
    /// Detects whether a movie or series belongs to an exclusive show theme.
    #[must_use]
    pub fn detect(
        media_type: CinemaMediaType,
        tmdb_id: Option<i64>,
        title: &str,
        collection_name: Option<&str>,
    ) -> Option<Self> {
        if let Some(tid) = tmdb_id {
            if media_type != CinemaMediaType::Movie && tid == HARRY_POTTER_SERIES_TMDB_ID {
                return Some(Self::HarryPotter);
            }
            if media_type == CinemaMediaType::Movie && HARRY_POTTER_MOVIE_TMDB_IDS.contains(&tid) {
                return Some(Self::HarryPotter);
            }
        }
        if let Some(col) = collection_name {
            let col_lc = col.trim().to_ascii_lowercase();
            if col_lc.contains("harry potter") {
                return Some(Self::HarryPotter);
            }
        }
        let title_lc = title.trim().to_ascii_lowercase();
        if title_lc == "harry potter" || title_lc.starts_with("harry potter ") {
            return Some(Self::HarryPotter);
        }
        None
    }

    #[must_use]
    pub const fn slug(self) -> &'static str {
        match self {
            Self::HarryPotter => "harry-potter",
        }
    }

    #[must_use]
    pub const fn display_name(self) -> &'static str {
        match self {
            Self::HarryPotter => "Wizarding World (Hogwarts)",
        }
    }
}

/// Hogwarts dormitory / aesthetic presets for the Harry Potter Cinema Player theme.
/// Defaults to `Classic` (Great Hall Antique Gold & Obsidian), allowing instant
/// switching to any of the 4 book-canon Hogwarts Houses.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HogwartsHouse {
    #[default]
    Classic,
    Gryffindor,
    Slytherin,
    Ravenclaw,
    Hufflepuff,
}

impl HogwartsHouse {
    pub const ALL: [Self; 5] = [
        Self::Classic,
        Self::Gryffindor,
        Self::Slytherin,
        Self::Ravenclaw,
        Self::Hufflepuff,
    ];

    #[must_use]
    pub const fn slug(self) -> &'static str {
        match self {
            Self::Classic => "classic",
            Self::Gryffindor => "gryffindor",
            Self::Slytherin => "slytherin",
            Self::Ravenclaw => "ravenclaw",
            Self::Hufflepuff => "hufflepuff",
        }
    }

    #[must_use]
    pub const fn label(self) -> &'static str {
        match self {
            Self::Classic => "Hogwarts",
            Self::Gryffindor => "Gryffindor",
            Self::Slytherin => "Slytherin",
            Self::Ravenclaw => "Ravenclaw",
            Self::Hufflepuff => "Hufflepuff",
        }
    }

    #[must_use]
    pub const fn dorm_location(self) -> &'static str {
        match self {
            Self::Classic => "Great Hall (Klasik)",
            Self::Gryffindor => "Menara Gryffindor",
            Self::Slytherin => "Ruang Bawah Tanah",
            Self::Ravenclaw => "Menara Ravenclaw",
            Self::Hufflepuff => "Basement Dapur",
        }
    }

    #[must_use]
    pub const fn motto_id(self) -> &'static str {
        match self {
            Self::Classic => "Draco Dormiens Nunquam Titillandus",
            Self::Gryffindor => "Keberanian & Tekad",
            Self::Slytherin => "Ambisi & Kecerdikan",
            Self::Ravenclaw => "Kebijaksanaan & Nalar",
            Self::Hufflepuff => "Kesetiaan & Dedikasi",
        }
    }

    #[must_use]
    pub const fn accent_hex(self) -> &'static str {
        match self {
            Self::Classic => "#D4AF37",
            Self::Gryffindor => "#D99B38",
            Self::Slytherin => "#34A87E",
            Self::Ravenclaw => "#CE9350",
            Self::Hufflepuff => "#EAB308",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_harry_potter_hbo_series_and_all_eight_movies() {
        assert_eq!(
            ShowThemeKind::detect(
                CinemaMediaType::Tv,
                Some(HARRY_POTTER_SERIES_TMDB_ID),
                "Harry Potter",
                None
            ),
            Some(ShowThemeKind::HarryPotter)
        );
        for mid in HARRY_POTTER_MOVIE_TMDB_IDS {
            assert_eq!(
                ShowThemeKind::detect(CinemaMediaType::Movie, Some(mid), "Film", None),
                Some(ShowThemeKind::HarryPotter),
                "movie id {mid} must activate Harry Potter theme"
            );
        }
        assert_eq!(
            ShowThemeKind::detect(
                CinemaMediaType::Movie,
                Some(999_999),
                "Unknown Special",
                Some("Harry Potter Collection")
            ),
            Some(ShowThemeKind::HarryPotter)
        );
        assert_eq!(
            ShowThemeKind::detect(CinemaMediaType::Tv, Some(100_088), "The Last of Us", None),
            None
        );
    }

    #[test]
    fn hogwarts_house_defaults_to_classic_and_roundtrips_all_five() {
        assert_eq!(HogwartsHouse::default(), HogwartsHouse::Classic);
        assert_eq!(HogwartsHouse::ALL.len(), 5);
        for house in HogwartsHouse::ALL {
            assert!(!house.slug().is_empty());
            assert!(!house.label().is_empty());
            assert!(!house.dorm_location().is_empty());
            assert!(house.accent_hex().starts_with('#'));
        }
    }
}
