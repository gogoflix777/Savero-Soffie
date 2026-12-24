//! Pure Rust multi-signal "You May Also Like" recommendation scoring.

use crate::models::{CinemaCatalogItem, CinemaWatchProgressRow};
use std::collections::{HashMap, HashSet};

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

    #[test]
    fn excludes_watched_and_boosts_matching_genres() {
        let items = vec![
            CinemaCatalogItem {
                tmdb_id: 1,
                media_type: CinemaMediaType::Movie,
                title: "Already Watched".into(),
                overview: String::new(),
                poster_path: None,
                backdrop_path: None,
                release_year: Some(2025),
                vote_average: 9.0,
                genre_ids: vec![18],
                reason_tag: None,
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
            },
            CinemaCatalogItem {
                tmdb_id: 2,
                media_type: CinemaMediaType::Movie,
                title: "Genre Match".into(),
                overview: String::new(),
                poster_path: None,
                backdrop_path: None,
                release_year: Some(2025),
                vote_average: 7.5,
                genre_ids: vec![18, 10749],
                reason_tag: None,
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
            },
            CinemaCatalogItem {
                tmdb_id: 3,
                media_type: CinemaMediaType::Movie,
                title: "Unrelated".into(),
                overview: String::new(),
                poster_path: None,
                backdrop_path: None,
                release_year: Some(2025),
                vote_average: 8.0,
                genre_ids: vec![27],
                reason_tag: None,
                titled_backdrop_url: None,
                logo_url: None,
                trailer_youtube_key: None,
            },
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
}
