//! Free, zero-API-key anime filler & recap detector combining:
//! 1. ARM (`arm.haglund.dev`) multi-season TMDB -> MyAnimeList ID resolution
//! 2. Jikan v4 (`api.jikan.moe`) episode filler/recap metadata with polite rate limiting
//! 3. AnimeFillerList (`animefillerlist.com`) HTML parser for `Mixed Canon/Filler` upgrades & fallback

use futures_util::future::join;
use reqwest::StatusCode;
use savero_core::models::{AnimeEpisodeFillerEntry, AnimeFillerKind, CinemaAnimeFillerData};
use serde_json::Value;
use std::collections::HashSet;
use std::time::Duration;

const ARM_TIMEOUT: Duration = Duration::from_secs(5);
const JIKAN_TIMEOUT: Duration = Duration::from_secs(6);
const AFL_TIMEOUT: Duration = Duration::from_millis(4500);
const JIKAN_RATE_LIMIT_DELAY: Duration = Duration::from_millis(350);
const MAX_SEASONAL_MAL_IDS: usize = 6;
const MAX_LONG_RUNNER_PAGES: u32 = 12;
const MAX_SEASONAL_PAGES: u32 = 3;

/// Fetches anime canon/mixed/filler/recap episode metadata from free public sources
/// (ARM -> Jikan v4 primary, enhanced and backed up by AnimeFillerList).
///
/// Returns `None` only when zero episodes could be retrieved from all sources.
pub async fn fetch_anime_filler_data(
    tmdb_id: i64,
    title: &str,
    total_seasons: i32,
) -> Option<CinemaAnimeFillerData> {
    let client = crate::http_pool::shared_http_client();

    let arm_and_jikan = async {
        let mal_ids = resolve_arm_mal_ids(&client, tmdb_id).await;
        let jikan_eps = fetch_jikan_episodes(&client, &mal_ids, total_seasons).await;
        (mal_ids, jikan_eps)
    };

    let ((mal_ids, jikan_episodes), afl_episodes) = join(
        arm_and_jikan,
        fetch_animefillerlist_episodes(&client, title),
    )
    .await;

    let (episodes, source) = if !jikan_episodes.is_empty() {
        let (merged, upgraded) = merge_jikan_with_afl(jikan_episodes, &afl_episodes);
        let src = if upgraded { "jikan+afl" } else { "jikan" };
        (merged, src.to_owned())
    } else if !afl_episodes.is_empty() {
        (afl_episodes, "animefillerlist".to_owned())
    } else {
        return None;
    };

    let mut data = CinemaAnimeFillerData {
        tmdb_id,
        mal_ids,
        source,
        episodes,
        canon_count: 0,
        filler_count: 0,
        mixed_count: 0,
        recap_count: 0,
        fetched_at: Some(chrono::Utc::now().to_rfc3339()),
    };
    data.recompute_counts();
    Some(data)
}

/// Collects all unique positive `myanimelist` IDs in order from an ARM API JSON array.
#[must_use]
pub fn parse_arm_mal_ids(json: &Value) -> Vec<i64> {
    let Some(entries) = json.as_array() else {
        return Vec::new();
    };
    let mut seen = HashSet::new();
    let mut ids = Vec::new();
    for entry in entries {
        if let Some(mal_id) = entry.get("myanimelist").and_then(Value::as_i64)
            && mal_id > 0
            && seen.insert(mal_id)
        {
            ids.push(mal_id);
        }
    }
    ids
}

/// Parses one page from Jikan v4 `GET /v4/anime/{mal_id}/episodes`.
/// Returns `(episodes, has_next_page)`.
#[must_use]
pub fn parse_jikan_episodes_page(
    json: &Value,
    season_number: Option<i32>,
) -> (Vec<AnimeEpisodeFillerEntry>, bool) {
    let has_next_page = json
        .get("pagination")
        .and_then(|p| p.get("has_next_page"))
        .and_then(Value::as_bool)
        .unwrap_or(false);

    let Some(items) = json.get("data").and_then(Value::as_array) else {
        return (Vec::new(), has_next_page);
    };

    let mut entries = Vec::with_capacity(items.len());
    for item in items {
        let Some(raw_ep) = item
            .get("mal_id")
            .or_else(|| item.get("episode_number"))
            .and_then(Value::as_i64)
        else {
            continue;
        };
        let Ok(episode_number) = i32::try_from(raw_ep) else {
            continue;
        };
        if episode_number <= 0 {
            continue;
        }

        let is_recap = item.get("recap").and_then(Value::as_bool).unwrap_or(false);
        let is_filler = item.get("filler").and_then(Value::as_bool).unwrap_or(false);
        let kind = if is_recap {
            AnimeFillerKind::Recap
        } else if is_filler {
            AnimeFillerKind::Filler
        } else {
            AnimeFillerKind::Canon
        };

        let title = item
            .get("title")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .map(str::to_owned);

        entries.push(AnimeEpisodeFillerEntry {
            episode_number,
            season_number,
            kind,
            title,
        });
    }

    (entries, has_next_page)
}

/// Converts an anime title into an AnimeFillerList URL slug
/// (e.g. `"Naruto: Shippuden"` -> `"naruto-shippuden"`, `"One Piece"` -> `"one-piece"`).
#[must_use]
pub fn slugify_anime_title(title: &str) -> String {
    let mut slug = String::with_capacity(title.len());
    let mut prev_hyphen = true;

    for ch in title.chars() {
        if matches!(ch, '\'' | '\u{2018}' | '\u{2019}') {
            continue;
        }
        if ch.is_ascii_alphanumeric() {
            slug.push(ch.to_ascii_lowercase());
            prev_hyphen = false;
        } else if let Some(folded) = fold_latin_char(ch) {
            slug.push(folded);
            prev_hyphen = false;
        } else if !prev_hyphen {
            slug.push('-');
            prev_hyphen = true;
        }
    }

    if slug.ends_with('-') {
        slug.pop();
    }
    slug
}

/// Parses episode table rows from an AnimeFillerList show page into absolute episode entries.
#[must_use]
pub fn parse_animefillerlist_html(html: &str) -> Vec<AnimeEpisodeFillerEntry> {
    let mut entries = Vec::new();
    let mut seen_eps = HashSet::new();

    for (tr_open, tr_inner) in extract_tag_blocks(html, "tr") {
        let cells = extract_tag_blocks(tr_inner, "td");
        if cells.is_empty() {
            continue;
        }

        let tr_class = extract_html_attr(tr_open, "class").unwrap_or("");
        let type_cell = cells
            .iter()
            .find(|(td_open, _)| {
                extract_html_attr(td_open, "class")
                    .is_some_and(|c| c.to_ascii_lowercase().contains("type"))
            })
            .or_else(|| cells.get(2));

        let kind = classify_afl_kind(tr_class).or_else(|| {
            let (_, type_inner) = type_cell?;
            classify_afl_kind(type_inner)
                .or_else(|| classify_afl_kind(&clean_html_text(type_inner)))
        });
        let Some(kind) = kind else {
            continue;
        };

        let num_cell = cells
            .iter()
            .find(|(td_open, _)| {
                extract_html_attr(td_open, "class")
                    .is_some_and(|c| c.to_ascii_lowercase().contains("number"))
            })
            .or_else(|| cells.first());
        let Some((_, num_inner)) = num_cell else {
            continue;
        };
        let num_text = clean_html_text(num_inner);
        let Ok(episode_number) = num_text.parse::<i32>() else {
            continue;
        };
        if episode_number <= 0 || !seen_eps.insert(episode_number) {
            continue;
        }

        let title_cell = cells
            .iter()
            .find(|(td_open, _)| {
                extract_html_attr(td_open, "class")
                    .is_some_and(|c| c.to_ascii_lowercase().contains("title"))
            })
            .or_else(|| cells.get(1));
        let title = title_cell
            .map(|(_, inner)| clean_html_text(inner))
            .filter(|t| !t.is_empty());

        entries.push(AnimeEpisodeFillerEntry {
            episode_number,
            season_number: None,
            kind,
            title,
        });
    }

    entries
}

/// Upgrades matching absolute Jikan episodes to [`AnimeFillerKind::Mixed`] using
/// AnimeFillerList rows while preserving Jikan's [`AnimeFillerKind::Recap`] markers.
/// Returns `(merged_episodes, upgraded_any)`.
#[must_use]
pub fn merge_jikan_with_afl(
    mut jikan_episodes: Vec<AnimeEpisodeFillerEntry>,
    afl_episodes: &[AnimeEpisodeFillerEntry],
) -> (Vec<AnimeEpisodeFillerEntry>, bool) {
    let afl_mixed_eps: HashSet<i32> = afl_episodes
        .iter()
        .filter(|ep| ep.season_number.is_none() && ep.kind == AnimeFillerKind::Mixed)
        .map(|ep| ep.episode_number)
        .collect();

    if afl_mixed_eps.is_empty() {
        return (jikan_episodes, false);
    }

    let mut upgraded_any = false;
    for ep in &mut jikan_episodes {
        if ep.season_number.is_none()
            && ep.kind != AnimeFillerKind::Recap
            && ep.kind != AnimeFillerKind::Mixed
            && afl_mixed_eps.contains(&ep.episode_number)
        {
            ep.kind = AnimeFillerKind::Mixed;
            upgraded_any = true;
        }
    }

    (jikan_episodes, upgraded_any)
}

async fn resolve_arm_mal_ids(client: &reqwest::Client, tmdb_id: i64) -> Vec<i64> {
    if tmdb_id <= 0 {
        return Vec::new();
    }

    let url = format!("https://arm.haglund.dev/api/v2/themoviedb?id={tmdb_id}&include=myanimelist");
    let response = match client
        .get(&url)
        .header("Accept", "application/json")
        .timeout(ARM_TIMEOUT)
        .send()
        .await
    {
        Ok(resp) => resp,
        Err(err) => {
            tracing::debug!(tmdb_id, error = %err, "arm mal id lookup failed");
            return Vec::new();
        }
    };

    if !response.status().is_success() {
        tracing::debug!(
            tmdb_id,
            status = response.status().as_u16(),
            "arm mal id lookup returned non-success status"
        );
        return Vec::new();
    }

    let Ok(json) = response.json::<Value>().await else {
        return Vec::new();
    };

    parse_arm_mal_ids(&json)
}

async fn fetch_jikan_episodes(
    client: &reqwest::Client,
    mal_ids: &[i64],
    total_seasons: i32,
) -> Vec<AnimeEpisodeFillerEntry> {
    if mal_ids.is_empty() {
        return Vec::new();
    }

    let is_seasonal = mal_ids.len() > 1 && total_seasons > 1;
    let targets: Vec<(i64, Option<i32>, u32)> = if is_seasonal {
        mal_ids
            .iter()
            .take(MAX_SEASONAL_MAL_IDS)
            .enumerate()
            .filter_map(|(idx, &mal_id)| {
                let season = i32::try_from(idx + 1).ok()?;
                Some((mal_id, Some(season), MAX_SEASONAL_PAGES))
            })
            .collect()
    } else if let Some(&first_mal_id) = mal_ids.first() {
        vec![(first_mal_id, None, MAX_LONG_RUNNER_PAGES)]
    } else {
        return Vec::new();
    };

    let mut episodes = Vec::new();
    let mut seen_keys: HashSet<(Option<i32>, i32)> = HashSet::new();
    let mut made_request = false;

    'outer: for (mal_id, season_number, max_pages) in targets {
        for page in 1..=max_pages {
            if made_request {
                tokio::time::sleep(JIKAN_RATE_LIMIT_DELAY).await;
            }
            made_request = true;

            let url = format!("https://api.jikan.moe/v4/anime/{mal_id}/episodes?page={page}");
            let response = match client
                .get(&url)
                .header("Accept", "application/json")
                .timeout(JIKAN_TIMEOUT)
                .send()
                .await
            {
                Ok(resp) => resp,
                Err(err) => {
                    tracing::debug!(
                        mal_id,
                        page,
                        error = %err,
                        "jikan episode request failed; aborting remaining pages"
                    );
                    break 'outer;
                }
            };

            let status = response.status();
            if status == StatusCode::TOO_MANY_REQUESTS || status.is_server_error() {
                tracing::debug!(
                    mal_id,
                    page,
                    status = status.as_u16(),
                    "jikan rate-limited or server error; keeping already-fetched pages"
                );
                break 'outer;
            }
            if !status.is_success() {
                tracing::debug!(
                    mal_id,
                    page,
                    status = status.as_u16(),
                    "jikan returned non-success status for anime entry"
                );
                break;
            }

            let Ok(json) = response.json::<Value>().await else {
                break;
            };

            let (page_entries, has_next_page) = parse_jikan_episodes_page(&json, season_number);
            if page_entries.is_empty() {
                break;
            }
            for entry in page_entries {
                if seen_keys.insert((entry.season_number, entry.episode_number)) {
                    episodes.push(entry);
                }
            }

            if !has_next_page {
                break;
            }
        }
    }

    episodes
}

async fn fetch_animefillerlist_episodes(
    client: &reqwest::Client,
    title: &str,
) -> Vec<AnimeEpisodeFillerEntry> {
    let slug = slugify_anime_title(title);
    if slug.is_empty() {
        return Vec::new();
    }

    let url = format!("https://www.animefillerlist.com/shows/{slug}");
    let response = match client
        .get(&url)
        .header("Accept", "text/html,application/xhtml+xml")
        .timeout(AFL_TIMEOUT)
        .send()
        .await
    {
        Ok(resp) => resp,
        Err(err) => {
            tracing::debug!(slug = %slug, error = %err, "animefillerlist request failed");
            return Vec::new();
        }
    };

    if !response.status().is_success() {
        tracing::debug!(
            slug = %slug,
            status = response.status().as_u16(),
            "animefillerlist returned non-success status"
        );
        return Vec::new();
    }

    let Ok(html) = response.text().await else {
        return Vec::new();
    };

    parse_animefillerlist_html(&html)
}

fn classify_afl_kind(raw: &str) -> Option<AnimeFillerKind> {
    let lower = raw.to_ascii_lowercase();
    if lower.contains("mixed_canon/filler")
        || lower.contains("mixed canon/filler")
        || lower.contains("mixed_canon")
        || lower.contains("mixed-canon")
        || lower.contains("mixed canon")
    {
        return Some(AnimeFillerKind::Mixed);
    }
    if lower.contains("manga_canon")
        || lower.contains("anime_canon")
        || lower.contains("manga canon")
        || lower.contains("anime canon")
    {
        return Some(AnimeFillerKind::Canon);
    }
    if lower.contains("recap") {
        return Some(AnimeFillerKind::Recap);
    }
    if lower.contains("filler") {
        return Some(AnimeFillerKind::Filler);
    }
    if lower.trim() == "canon" {
        return Some(AnimeFillerKind::Canon);
    }
    None
}

fn extract_tag_blocks<'a>(html: &'a str, tag_name: &str) -> Vec<(&'a str, &'a str)> {
    let lower = html.to_ascii_lowercase();
    let open_needle = format!("<{tag_name}");
    let close_needle = format!("</{tag_name}>");
    let mut blocks = Vec::new();
    let mut cursor = 0usize;

    while let Some(tail) = lower.get(cursor..) {
        let Some(rel_start) = tail.find(&open_needle) else {
            break;
        };
        let tag_start = cursor + rel_start;
        let after_name_idx = tag_start + open_needle.len();

        let next_byte = lower.as_bytes().get(after_name_idx).copied();
        let valid_boundary = matches!(
            next_byte,
            Some(b'>' | b'/' | b' ' | b'\t' | b'\n' | b'\r')
        );
        if !valid_boundary {
            cursor = after_name_idx;
            continue;
        }

        let Some(open_tail) = lower.get(after_name_idx..) else {
            break;
        };
        let Some(rel_open_end) = open_tail.find('>') else {
            break;
        };
        let open_end = after_name_idx + rel_open_end;
        if open_end > tag_start && lower.as_bytes().get(open_end - 1) == Some(&b'/') {
            cursor = open_end + 1;
            continue;
        }

        let inner_start = open_end + 1;
        let Some(close_tail) = lower.get(inner_start..) else {
            break;
        };
        let Some(rel_close_start) = close_tail.find(&close_needle) else {
            break;
        };
        let inner_end = inner_start + rel_close_start;

        if let (Some(open_tag), Some(inner_html)) = (
            html.get(tag_start..=open_end),
            html.get(inner_start..inner_end),
        ) {
            blocks.push((open_tag, inner_html));
        }

        cursor = inner_end + close_needle.len();
    }

    blocks
}

fn extract_html_attr<'a>(open_tag: &'a str, attr_name: &str) -> Option<&'a str> {
    let lower = open_tag.to_ascii_lowercase();
    let needle = attr_name.to_ascii_lowercase();
    let bytes = lower.as_bytes();
    let mut search_from = 0usize;

    while let Some(tail) = lower.get(search_from..) {
        let rel = tail.find(&needle)?;
        let start = search_from + rel;
        let end = start + needle.len();
        search_from = end;

        let prev_ok = start > 0 && bytes.get(start - 1).is_some_and(u8::is_ascii_whitespace);
        if !prev_ok {
            continue;
        }

        let mut idx = end;
        while bytes.get(idx).is_some_and(u8::is_ascii_whitespace) {
            idx += 1;
        }
        if bytes.get(idx) != Some(&b'=') {
            continue;
        }
        idx += 1;
        while bytes.get(idx).is_some_and(u8::is_ascii_whitespace) {
            idx += 1;
        }

        let quote = bytes.get(idx).copied()?;
        if quote == b'"' || quote == b'\'' {
            let val_start = idx + 1;
            let rest = open_tag.get(val_start..)?;
            let val_len = rest.find(char::from(quote))?;
            return rest.get(..val_len);
        }

        let val_start = idx;
        let mut val_end = val_start;
        while let Some(&b) = bytes.get(val_end) {
            if b.is_ascii_whitespace() || b == b'>' || b == b'/' {
                break;
            }
            val_end += 1;
        }
        return open_tag.get(val_start..val_end);
    }

    None
}

fn clean_html_text(raw: &str) -> String {
    let stripped = strip_html_tags(raw);
    stripped.split_whitespace().collect::<Vec<_>>().join(" ")
}

fn strip_html_tags(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut in_tag = false;
    for ch in raw.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(ch),
            _ => {}
        }
    }
    decode_html_entities(&out)
}

fn decode_html_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.to_owned();
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(amp_idx) = rest.find('&') {
        if let Some(prefix) = rest.get(..amp_idx) {
            out.push_str(prefix);
        }
        let after_amp = rest.get(amp_idx + 1..).unwrap_or("");
        if let Some(semi_idx) = after_amp.find(';')
            && semi_idx > 0
            && semi_idx <= 10
            && let Some(entity) = after_amp.get(..semi_idx)
            && let Some(decoded) = decode_single_entity(entity)
        {
            out.push(decoded);
            rest = after_amp.get(semi_idx + 1..).unwrap_or("");
            continue;
        }
        out.push('&');
        rest = after_amp;
    }
    out.push_str(rest);
    out
}

fn decode_single_entity(entity: &str) -> Option<char> {
    match entity {
        "amp" => Some('&'),
        "lt" => Some('<'),
        "gt" => Some('>'),
        "quot" => Some('"'),
        "apos" => Some('\''),
        "nbsp" => Some(' '),
        other => {
            let num = other.strip_prefix('#')?;
            let code = if let Some(hex) = num.strip_prefix(['x', 'X']) {
                u32::from_str_radix(hex, 16).ok()?
            } else {
                num.parse::<u32>().ok()?
            };
            char::from_u32(code)
        }
    }
}

const fn fold_latin_char(ch: char) -> Option<char> {
    match ch {
        'ā' | 'Ā' | 'á' | 'Á' | 'à' | 'À' | 'â' | 'Â' | 'ä' | 'Ä' | 'ã' | 'Ã' => Some('a'),
        'ē' | 'Ē' | 'é' | 'É' | 'è' | 'È' | 'ê' | 'Ê' | 'ë' | 'Ë' => Some('e'),
        'ī' | 'Ī' | 'í' | 'Í' | 'ì' | 'Ì' | 'î' | 'Î' | 'ï' | 'Ï' => Some('i'),
        'ō' | 'Ō' | 'ó' | 'Ó' | 'ò' | 'Ò' | 'ô' | 'Ô' | 'ö' | 'Ö' | 'õ' | 'Õ' => Some('o'),
        'ū' | 'Ū' | 'ú' | 'Ú' | 'ù' | 'Ù' | 'û' | 'Û' | 'ü' | 'Ü' => Some('u'),
        'ñ' | 'Ñ' => Some('n'),
        'ç' | 'Ç' => Some('c'),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::{
        merge_jikan_with_afl, parse_animefillerlist_html, parse_arm_mal_ids,
        parse_jikan_episodes_page, slugify_anime_title,
    };
    use savero_core::models::{AnimeEpisodeFillerEntry, AnimeFillerKind, CinemaAnimeFillerData};
    use serde_json::Value;

    type TestResult = Result<(), Box<dyn std::error::Error>>;

    #[test]
    fn parse_arm_mal_ids_single_and_multi_season_dedup() -> TestResult {
        let single: Value = serde_json::from_str(r#"[{"myanimelist": 21}]"#)?;
        assert_eq!(parse_arm_mal_ids(&single), vec![21]);

        let multi: Value = serde_json::from_str(
            r#"[
                {"myanimelist": 38000},
                {"myanimelist": null},
                {"myanimelist": 47778},
                {"myanimelist": 38000},
                {"myanimelist": 0},
                {"myanimelist": -4},
                {"myanimelist": 51019}
            ]"#,
        )?;
        assert_eq!(parse_arm_mal_ids(&multi), vec![38000, 47778, 51019]);

        let non_array: Value = serde_json::from_str(r#"{"myanimelist": 21}"#)?;
        assert!(parse_arm_mal_ids(&non_array).is_empty());

        Ok(())
    }

    #[test]
    fn parse_jikan_episodes_page_canon_filler_recap_and_pagination() -> TestResult {
        let payload: Value = serde_json::from_str(
            r#"{
                "pagination": {
                    "last_visible_page": 11,
                    "has_next_page": true
                },
                "data": [
                    {
                        "mal_id": 1,
                        "title": "Romance Dawn",
                        "filler": false,
                        "recap": false
                    },
                    {
                        "mal_id": 54,
                        "title": "Precursor to a New Adventure!",
                        "filler": true,
                        "recap": false
                    },
                    {
                        "mal_id": 61,
                        "title": "  Recap Special  ",
                        "filler": true,
                        "recap": true
                    },
                    {
                        "mal_id": 62,
                        "title": "   ",
                        "filler": false,
                        "recap": true
                    }
                ]
            }"#,
        )?;

        let (entries, has_next) = parse_jikan_episodes_page(&payload, None);
        assert!(has_next);
        assert_eq!(entries.len(), 4);

        let e0 = entries.first().ok_or("missing episode 0")?;
        assert_eq!(e0.episode_number, 1);
        assert_eq!(e0.season_number, None);
        assert_eq!(e0.kind, AnimeFillerKind::Canon);
        assert_eq!(e0.title.as_deref(), Some("Romance Dawn"));

        let e1 = entries.get(1).ok_or("missing episode 1")?;
        assert_eq!(e1.episode_number, 54);
        assert_eq!(e1.kind, AnimeFillerKind::Filler);

        let e2 = entries.get(2).ok_or("missing episode 2")?;
        assert_eq!(e2.episode_number, 61);
        assert_eq!(e2.kind, AnimeFillerKind::Recap);
        assert_eq!(e2.title.as_deref(), Some("Recap Special"));

        let e3 = entries.get(3).ok_or("missing episode 3")?;
        assert_eq!(e3.episode_number, 62);
        assert_eq!(e3.kind, AnimeFillerKind::Recap);
        assert_eq!(e3.title, None);

        let seasonal_payload: Value = serde_json::from_str(
            r#"{
                "pagination": {"has_next_page": false},
                "data": [{"mal_id": 3, "title": "Sabito and Makomo", "filler": false, "recap": false}]
            }"#,
        )?;
        let (seasonal_eps, seasonal_next) = parse_jikan_episodes_page(&seasonal_payload, Some(2));
        assert!(!seasonal_next);
        let s0 = seasonal_eps.first().ok_or("missing seasonal ep")?;
        assert_eq!(s0.season_number, Some(2));
        assert_eq!(s0.episode_number, 3);
        assert_eq!(s0.kind, AnimeFillerKind::Canon);

        Ok(())
    }

    #[test]
    fn parse_animefillerlist_html_classifies_canon_mixed_and_filler() -> TestResult {
        let html = r#"
        <table class="EpisodeList">
          <thead>
            <tr><th>#</th><th>Title</th><th>Type</th><th>Airdate</th></tr>
          </thead>
          <tbody>
            <tr class="manga_canon odd" id="eps-1">
              <td class="Number">1</td>
              <td class="Title"><a href="/shows/naruto-shippuden/homecoming">Homecoming</a></td>
              <td class="Type"><span class="manga_canon">Manga Canon</span></td>
              <td class="Date">2007-02-15</td>
            </tr>
            <tr class="mixed_canon/filler even" id="eps-2">
              <td class="Number">2</td>
              <td class="Title"><a href="/shows/naruto-shippuden/akatsuki">The Akatsuki&#039;s Move &amp; Plan</a></td>
              <td class="Type"><span class="mixed_canon/filler">Mixed Canon/Filler</span></td>
              <td class="Date">2007-02-15</td>
            </tr>
            <tr class="filler odd" id="eps-28">
              <td class="Number">28</td>
              <td class="Title"><a href="/shows/naruto-shippuden/beasts">Beasts: Alive Again!</a></td>
              <td class="Type"><span class="filler">Filler</span></td>
              <td class="Date">2007-09-13</td>
            </tr>
            <tr class="anime_canon even" id="eps-57">
              <td class="Number">57</td>
              <td class="Title"><a href="/shows/naruto-shippuden/slumber">Deprived of Eternal Sleep</a></td>
              <td class="Type"><span class="anime_canon">Anime Canon</span></td>
              <td class="Date">2008-05-08</td>
            </tr>
            <tr class="odd">
              <td>99</td>
              <td>Fallback Type Cell</td>
              <td><span class="mixed_canon/filler">Mixed Canon/Filler</span></td>
            </tr>
          </tbody>
        </table>
        "#;

        let parsed = parse_animefillerlist_html(html);
        assert_eq!(parsed.len(), 5);

        let ep1 = parsed.first().ok_or("missing ep 1")?;
        assert_eq!(ep1.episode_number, 1);
        assert_eq!(ep1.season_number, None);
        assert_eq!(ep1.kind, AnimeFillerKind::Canon);
        assert_eq!(ep1.title.as_deref(), Some("Homecoming"));

        let ep2 = parsed.get(1).ok_or("missing ep 2")?;
        assert_eq!(ep2.episode_number, 2);
        assert_eq!(ep2.kind, AnimeFillerKind::Mixed);
        assert_eq!(ep2.title.as_deref(), Some("The Akatsuki's Move & Plan"));

        let ep28 = parsed.get(2).ok_or("missing ep 28")?;
        assert_eq!(ep28.episode_number, 28);
        assert_eq!(ep28.kind, AnimeFillerKind::Filler);
        assert_eq!(ep28.title.as_deref(), Some("Beasts: Alive Again!"));

        let ep57 = parsed.get(3).ok_or("missing ep 57")?;
        assert_eq!(ep57.episode_number, 57);
        assert_eq!(ep57.kind, AnimeFillerKind::Canon);

        let ep99 = parsed.get(4).ok_or("missing ep 99")?;
        assert_eq!(ep99.episode_number, 99);
        assert_eq!(ep99.kind, AnimeFillerKind::Mixed);
        assert_eq!(ep99.title.as_deref(), Some("Fallback Type Cell"));

        Ok(())
    }

    #[test]
    fn slugify_anime_title_and_merge_jikan_with_afl_mixed_upgrades() -> TestResult {
        assert_eq!(slugify_anime_title("Naruto: Shippuden"), "naruto-shippuden");
        assert_eq!(slugify_anime_title("One Piece"), "one-piece");
        assert_eq!(slugify_anime_title("Naruto: Shippūden"), "naruto-shippuden");
        assert_eq!(
            slugify_anime_title("JoJo's Bizarre Adventure"),
            "jojos-bizarre-adventure"
        );
        assert_eq!(
            slugify_anime_title("  Bleach: Thousand-Year Blood War! "),
            "bleach-thousand-year-blood-war"
        );
        assert_eq!(slugify_anime_title("!!!"), "");

        let mk = |ep: i32, kind: AnimeFillerKind| AnimeEpisodeFillerEntry {
            episode_number: ep,
            season_number: None,
            kind,
            title: None,
        };

        let jikan = vec![
            mk(1, AnimeFillerKind::Canon),
            mk(2, AnimeFillerKind::Canon),
            mk(28, AnimeFillerKind::Filler),
            mk(50, AnimeFillerKind::Recap),
            mk(55, AnimeFillerKind::Filler),
        ];
        let afl = vec![
            mk(1, AnimeFillerKind::Canon),
            mk(2, AnimeFillerKind::Mixed),
            mk(28, AnimeFillerKind::Mixed),
            mk(50, AnimeFillerKind::Mixed),
            mk(55, AnimeFillerKind::Filler),
        ];

        let (merged, upgraded) = merge_jikan_with_afl(jikan, &afl);
        assert!(upgraded);

        let mut data = CinemaAnimeFillerData {
            tmdb_id: 31910,
            mal_ids: vec![1735],
            source: "jikan+afl".to_owned(),
            episodes: merged,
            ..Default::default()
        };
        data.recompute_counts();

        assert_eq!(data.canon_count, 1);
        assert_eq!(data.mixed_count, 2);
        assert_eq!(data.recap_count, 1);
        assert_eq!(data.filler_count, 1);
        assert_eq!(
            data.kind_for_episode(1, 2, Some(2)),
            Some(AnimeFillerKind::Mixed)
        );
        assert_eq!(
            data.kind_for_episode(1, 28, Some(28)),
            Some(AnimeFillerKind::Mixed)
        );
        assert_eq!(
            data.kind_for_episode(1, 50, Some(50)),
            Some(AnimeFillerKind::Recap)
        );

        let (unmodified, upgraded_none) = merge_jikan_with_afl(
            vec![mk(1, AnimeFillerKind::Canon)],
            &[mk(1, AnimeFillerKind::Canon)],
        );
        assert!(!upgraded_none);
        assert_eq!(
            unmodified.first().ok_or("missing ep")?.kind,
            AnimeFillerKind::Canon
        );

        Ok(())
    }
}
