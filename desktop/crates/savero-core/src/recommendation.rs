//! Pure Rust Netflix-grade Behavioral Discovery Engine:
//! - Multi-signal Couple Match % Score (Weapon #3: Algorithmic Intimacy + Match Trophy)
//! - Emotional Micro-Genre Taxonomy & 3-Word Mood Tags (Weapon #2: Quantum Theory Tagging)
//! - Active Couple Mood + Quick Mood Chip Mapping
//! - 3-Candidate Fast Picker ("Pilihkan Cepat", solving Paradox of Choice while preserving agency)

use crate::models::{CinemaCatalogItem, CinemaWatchProgressRow};
use std::collections::{HashMap, HashSet};

/// Quick emotional mood presets synced both to Savero/Soffie's active couple mood AND
/// user-selectable Quick Mood Chips on the Cinema home screen.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum CinemaMoodPreset {
    Hangat,
    Ngakak,
    Tegang,
    Baper,
    Mikir,
    Santai,
}

impl CinemaMoodPreset {
    pub const ALL: [Self; 6] = [
        Self::Hangat,
        Self::Ngakak,
        Self::Tegang,
        Self::Baper,
        Self::Mikir,
        Self::Santai,
    ];

    #[must_use]
    pub const fn id(self) -> &'static str {
        match self {
            Self::Hangat => "hangat",
            Self::Ngakak => "ngakak",
            Self::Tegang => "tegang",
            Self::Baper => "baper",
            Self::Mikir => "mikir",
            Self::Santai => "santai",
        }
    }

    #[must_use]
    pub const fn chip_label(self) -> &'static str {
        match self {
            Self::Hangat => "Hangat",
            Self::Ngakak => "Ngakak",
            Self::Tegang => "Tegang",
            Self::Baper => "Baper",
            Self::Mikir => "Bikin Mikir",
            Self::Santai => "Santai",
        }
    }

    #[must_use]
    pub const fn shelf_title(self) -> &'static str {
        match self {
            Self::Hangat => "Hangat & Bikin Senyum Berdua",
            Self::Ngakak => "Komedi Ringan Buat Hilangin Penat",
            Self::Tegang => "Tegang & Penuh Adrenalin",
            Self::Baper => "Romantis & Menyentuh Hati",
            Self::Mikir => "Misteri & Sci-Fi Bikin Mikir",
            Self::Santai => "Tontonan Santai Buat Rebahan",
        }
    }

    /// TMDB genre IDs (covering both Movie & TV taxonomies) that match this emotional mood.
    #[must_use]
    pub const fn tmdb_genre_ids(self) -> &'static [i32] {
        match self {
            Self::Hangat => &[10749, 10751, 35, 16, 18],
            Self::Ngakak => &[35, 10751, 16],
            Self::Tegang => &[53, 28, 10759, 80, 27],
            Self::Baper => &[10749, 18, 10402],
            Self::Mikir => &[9648, 878, 10765, 80, 99],
            Self::Santai => &[16, 35, 10751, 12, 14],
        }
    }

    /// Pipe-separated TMDB `with_genres` query string for Movie discover.
    #[must_use]
    pub const fn tmdb_movie_discover_genres(self) -> &'static str {
        match self {
            Self::Hangat => "10749|10751|35",
            Self::Ngakak => "35",
            Self::Tegang => "53|28|80",
            Self::Baper => "10749|18",
            Self::Mikir => "9648|878",
            Self::Santai => "16|10751|12",
        }
    }

    /// Pipe-separated TMDB `with_genres` query string for TV discover.
    #[must_use]
    pub const fn tmdb_tv_discover_genres(self) -> &'static str {
        match self {
            Self::Hangat => "35|10751|18",
            Self::Ngakak => "35|16",
            Self::Tegang => "10759|80|9648",
            Self::Baper => "18",
            Self::Mikir => "9648|10765|80",
            Self::Santai => "16|35|10751",
        }
    }

    /// Maps Savero / Soffie's live couple mood slug (`state.my_mood`) to the best cinema mood.
    #[must_use]
    pub fn from_couple_mood_slug(slug: &str) -> Self {
        match slug.trim().to_ascii_lowercase().as_str() {
            "gemas-sayang" => Self::Baper,
            "serius" => Self::Mikir,
            "semangat" => Self::Tegang,
            "mengantuk" => Self::Santai,
            "sedih" => Self::Hangat,
            _ => Self::Ngakak,
        }
    }

    #[must_use]
    pub fn couple_mood_reason(slug: &str) -> &'static str {
        match slug.trim().to_ascii_lowercase().as_str() {
            "gemas-sayang" => "Pas untuk mood sayang kalian",
            "serius" => "Pas untuk mood fokus & mikir",
            "semangat" => "Pas untuk mood semangat kalian",
            "mengantuk" => "Ringan buat temani santai malam",
            "sedih" => "Tontonan hangat biar lebih tenang",
            _ => "Pas untuk mood ceria kalian",
        }
    }
}

/// Computes a Netflix-style personalized Couple Match Score (`74..=99%`) from the couple's
/// saved My List genres, watch history, TMDB quality, and active emotional mood.
#[must_use]
pub fn compute_couple_match_pct(
    item: &CinemaCatalogItem,
    preferred_genre_ids: &[i32],
    active_mood: Option<CinemaMoodPreset>,
) -> u8 {
    let mut score: f64 = 72.0;

    // 1. Quality baseline (TMDB vote_average 5.0..9.2 -> 0..14 pts)
    if item.vote_average > 0.0 {
        score += ((item.vote_average - 5.0).clamp(0.0, 4.2) / 4.2) * 14.0;
    } else {
        score += 6.0;
    }

    // 2. Couple's genre affinity from My List + watch history (0..10 pts)
    if !preferred_genre_ids.is_empty() && !item.genre_ids.is_empty() {
        let mut weights: HashMap<i32, f64> = HashMap::new();
        for &g in preferred_genre_ids {
            *weights.entry(g).or_insert(0.0) += 1.0;
        }
        let max_w = weights.values().copied().fold(1.0_f64, f64::max);
        let hits: f64 = item
            .genre_ids
            .iter()
            .filter_map(|g| weights.get(g).map(|w| w / max_w))
            .sum();
        score += (hits * 5.2).min(10.0);
    } else {
        score += 4.5;
    }

    // 3. Active mood alignment boost (0..5 pts)
    if let Some(mood) = active_mood {
        let mood_genres = mood.tmdb_genre_ids();
        let mood_hits = item
            .genre_ids
            .iter()
            .filter(|g| mood_genres.contains(g))
            .count();
        if mood_hits >= 2 {
            score += 5.0;
        } else if mood_hits == 1 {
            score += 3.0;
        }
    }

    // 4. Tiny deterministic tie-breaker so neighboring cards feel organic rather than identical
    let jitter = ((item.tmdb_id.unsigned_abs() % 3) as f64) - 1.0;
    (score + jitter).round().clamp(74.0, 99.0) as u8
}

/// Derives 2–3 concise Indonesian emotional descriptors (Netflix 3-word hover tags) from TMDB genres.
#[must_use]
pub fn derive_mood_tags(item: &CinemaCatalogItem) -> Vec<&'static str> {
    let mut tags: Vec<&'static str> = Vec::with_capacity(3);
    for &gid in &item.genre_ids {
        let label = match gid {
            28 | 10759 => "Aksi",
            12 => "Petualangan",
            16 => "Animasi",
            35 => "Ringan",
            80 => "Kriminal",
            99 => "Dokumenter",
            18 => "Emosional",
            10751 => "Hangat",
            14 | 10765 => "Fantasi",
            36 => "Sejarah",
            27 => "Horor",
            10402 => "Musikal",
            9648 => "Misteri",
            10749 => "Romantis",
            878 => "Sci-Fi",
            53 => "Tegang",
            10752 | 10768 => "Epik",
            37 => "Klasik",
            _ => continue,
        };
        if !tags.contains(&label) {
            tags.push(label);
            if tags.len() == 3 {
                break;
            }
        }
    }
    if tags.is_empty() {
        tags.push(match item.media_type {
            crate::models::CinemaMediaType::Anime => "Anime",
            crate::models::CinemaMediaType::Tv => "Serial",
            crate::models::CinemaMediaType::Movie => "Sinema",
        });
    }
    tags
}

/// Filters and ranks candidate titles matching a chosen `CinemaMoodPreset`.
#[must_use]
pub fn rank_by_mood(
    candidates: &[CinemaCatalogItem],
    history: &[CinemaWatchProgressRow],
    preferred_genre_ids: &[i32],
    mood: CinemaMoodPreset,
    limit: usize,
) -> Vec<CinemaCatalogItem> {
    let watched_tmdb: HashSet<i64> = history.iter().filter_map(|h| h.tmdb_id).collect();
    let mood_genres = mood.tmdb_genre_ids();
    let mut seen: HashSet<(i64, &'static str)> = HashSet::new();
    let mut scored: Vec<(CinemaCatalogItem, f64)> = Vec::new();

    for item in candidates {
        let key = (item.tmdb_id, item.media_type.as_str());
        if !seen.insert(key) {
            continue;
        }
        let mood_hits = item
            .genre_ids
            .iter()
            .filter(|g| mood_genres.contains(g))
            .count();
        if mood_hits == 0 {
            continue;
        }
        let match_pct = f64::from(compute_couple_match_pct(
            item,
            preferred_genre_ids,
            Some(mood),
        ));
        let watched_penalty = if watched_tmdb.contains(&item.tmdb_id) {
            -8.0
        } else {
            0.0
        };
        let total = match_pct + (mood_hits as f64) * 6.0 + watched_penalty;
        scored.push((item.clone(), total));
    }

    scored.sort_by(|a, b| b.1.total_cmp(&a.1));
    scored
        .into_iter()
        .take(limit)
        .map(|(item, _)| item)
        .collect()
}

/// Picks 3 diverse, unwatched, high-match candidates for the **"Pilihkan Cepat (3 Kandidat)"**
/// modal — replacing blind random autoplay with fast, high-agency decision making.
#[must_use]
pub fn pick_three_quick_candidates(
    candidates: &[CinemaCatalogItem],
    history: &[CinemaWatchProgressRow],
    preferred_genre_ids: &[i32],
    mood: Option<CinemaMoodPreset>,
    batch_index: usize,
) -> Vec<CinemaCatalogItem> {
    let watched_tmdb: HashSet<i64> = history.iter().filter_map(|h| h.tmdb_id).collect();
    let mut seen: HashSet<(i64, &'static str)> = HashSet::new();
    let mut pool: Vec<(CinemaCatalogItem, f64)> = Vec::new();

    for item in candidates {
        let key = (item.tmdb_id, item.media_type.as_str());
        if watched_tmdb.contains(&item.tmdb_id) || !seen.insert(key) {
            continue;
        }
        let mut score = f64::from(compute_couple_match_pct(item, preferred_genre_ids, mood));
        if let Some(m) = mood {
            let hits = item
                .genre_ids
                .iter()
                .filter(|g| m.tmdb_genre_ids().contains(g))
                .count();
            if hits > 0 {
                score += (hits as f64) * 7.5;
            }
        }
        if item.backdrop_path.is_some() || item.titled_backdrop_url.is_some() {
            score += 3.0;
        }
        pool.push((item.clone(), score));
    }

    pool.sort_by(|a, b| b.1.total_cmp(&a.1));
    if pool.len() <= 3 {
        return pool.into_iter().map(|(it, _)| it).collect();
    }

    let window = pool.len().min(18);
    let top_slice = &pool[..window];
    let start = (batch_index * 3) % window;
    let mut out = Vec::with_capacity(3);
    for i in 0..3 {
        let idx = (start + i) % window;
        out.push(top_slice[idx].0.clone());
    }
    out
}

/// Ranks candidate titles by shared genre affinity, quality, and exclusion of already-watched items.
#[must_use]
pub fn rank_recommendations(
    candidates: &[CinemaCatalogItem],
    history: &[CinemaWatchProgressRow],
    preferred_genre_ids: &[i32],
    limit: usize,
) -> Vec<CinemaCatalogItem> {
    let watched_tmdb: HashSet<i64> = history.iter().filter_map(|h| h.tmdb_id).collect();
    let genre_weights: HashMap<i32, f64> =
        preferred_genre_ids
            .iter()
            .fold(HashMap::new(), |mut m, &g| {
                *m.entry(g).or_insert(0.0) += 1.0;
                m
            });

    let mut dedup: HashMap<(i64, &'static str), (CinemaCatalogItem, f64)> = HashMap::new();
    for item in candidates {
        if watched_tmdb.contains(&item.tmdb_id) {
            continue;
        }
        let genre_score: f64 = item
            .genre_ids
            .iter()
            .filter_map(|g| genre_weights.get(g))
            .sum::<f64>()
            * 14.0;
        let quality_score = (item.vote_average - 5.5).max(0.0) * 6.0;
        let total = genre_score + quality_score;
        let key = (item.tmdb_id, item.media_type.as_str());

        let mut tagged = item.clone();
        if tagged.reason_tag.is_none() && genre_score >= 14.0 {
            tagged.reason_tag = Some("Cocok".to_owned());
        }
        dedup
            .entry(key)
            .and_modify(|existing| {
                if total > existing.1 {
                    *existing = (tagged.clone(), total);
                }
            })
            .or_insert((tagged, total));
    }

    let mut ranked: Vec<(CinemaCatalogItem, f64)> = dedup.into_values().collect();
    ranked.sort_by(|a, b| b.1.total_cmp(&a.1));
    ranked
        .into_iter()
        .take(limit)
        .map(|(item, _)| item)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::models::CinemaMediaType;

    fn sample_item(id: i64, title: &str, vote: f64, genres: Vec<i32>) -> CinemaCatalogItem {
        CinemaCatalogItem {
            tmdb_id: id,
            media_type: CinemaMediaType::Movie,
            title: title.into(),
            overview: String::new(),
            poster_path: None,
            backdrop_path: Some("/bg.jpg".into()),
            release_year: Some(2025),
            vote_average: vote,
            genre_ids: genres,
            reason_tag: None,
            titled_backdrop_url: None,
            logo_url: None,
            trailer_youtube_key: None,
            quality_label: None,
            latest_season: None,
            latest_episode: None,
        }
    }

    #[test]
    fn excludes_watched_and_boosts_matching_genres() {
        let items = vec![
            sample_item(1, "Already Watched", 9.0, vec![18]),
            sample_item(2, "Genre Match", 7.5, vec![18, 10749]),
            sample_item(3, "Unrelated", 8.0, vec![27]),
        ];
        let history = vec![CinemaWatchProgressRow {
            id: "h1".into(),
            profile: "Savero".into(),
            media_type: "movie".into(),
            external_id: "tmdb:1".into(),
            tmdb_id: Some(1),
            imdb_id: None,
            mal_id: None,
            title: "Already Watched".into(),
            poster_path: None,
            season: 1,
            episode: 1,
            anime_audio: None,
            provider_id: "vidfast".into(),
            position_sec: 100.0,
            duration_sec: 200.0,
            completed: false,
            updated_at: None,
        }];
        let out = rank_recommendations(&items, &history, &[18, 10749], 10);
        assert_eq!(out.len(), 2);
        assert_eq!(out[0].tmdb_id, 2);
        assert_eq!(out[0].reason_tag.as_deref(), Some("Cocok"));
    }

    #[test]
    fn couple_match_pct_and_mood_tags_reflect_affinity() {
        let strong = sample_item(10, "Romantic Hit", 8.4, vec![10749, 18, 10751]);
        let weak = sample_item(11, "Random Slasher", 5.8, vec![27]);
        let pct_strong =
            compute_couple_match_pct(&strong, &[10749, 18], Some(CinemaMoodPreset::Baper));
        let pct_weak = compute_couple_match_pct(&weak, &[10749, 18], Some(CinemaMoodPreset::Baper));
        assert!(pct_strong >= 90, "expected >=90, got {pct_strong}");
        assert!(pct_strong > pct_weak + 10);

        let tags = derive_mood_tags(&strong);
        assert_eq!(tags, vec!["Romantis", "Emosional", "Hangat"]);
    }

    #[test]
    fn quick_picker_cycles_batches_and_excludes_watched() {
        let items: Vec<CinemaCatalogItem> = (1..=8)
            .map(|i| sample_item(i, &format!("Film {i}"), 7.8, vec![53, 9648]))
            .collect();
        let batch0 =
            pick_three_quick_candidates(&items, &[], &[53], Some(CinemaMoodPreset::Tegang), 0);
        let batch1 =
            pick_three_quick_candidates(&items, &[], &[53], Some(CinemaMoodPreset::Tegang), 1);
        assert_eq!(batch0.len(), 3);
        assert_eq!(batch1.len(), 3);
        assert_ne!(batch0[0].tmdb_id, batch1[0].tmdb_id);
    }
}
