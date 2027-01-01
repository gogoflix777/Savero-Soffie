//! Free, zero-API-key critic scores & critical reception aggregator.
//!
//! Combines:
//! - Wikidata SPARQL (CC0): Rotten Tomatoes (`Q105584`), Metacritic (`Q150248`),
//!   IMDb (`Q37312`) review scores (`P444`) and English Wikipedia sitelink.
//! - English Wikipedia MediaWiki API (CC BY-SA): extracts clean multi-paragraph
//!   prose from `"Critical response"` / `"Critical reception"` / `"Reception"`.
//! - TMDB user reviews passed in by the caller.

use reqwest::header::{ACCEPT, USER_AGENT};
use savero_core::models::{CinemaCriticReviews, CinemaMediaType, TmdbUserReview};
use serde_json::Value;
use std::borrow::Cow;
use std::fmt::Write as _;
use std::time::Duration;

const CRITIC_USER_AGENT: &str =
    "SaveroSoffieDesktop/1.0 (couple cinema app; https://savero-soffie.local)";
const BROWSER_USER_AGENT: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36";
const WIKIDATA_SPARQL_ENDPOINT: &str = "https://query.wikidata.org/sparql";
const WIKIPEDIA_API_ENDPOINT: &str = "https://en.wikipedia.org/w/api.php";
const ROTTEN_TOMATOES_BASE: &str = "https://www.rottentomatoes.com";
const METACRITIC_BASE: &str = "https://www.metacritic.com";
const REQUEST_TIMEOUT: Duration = Duration::from_millis(5500);
const MAX_SUMMARY_PARAGRAPHS: usize = 3;
const MAX_SUMMARY_CHARS: usize = 1400;

const QID_ROTTEN_TOMATOES: &str = "Q105584";
const QID_METACRITIC: &str = "Q150248";
const QID_IMDB: &str = "Q37312";

#[derive(Debug, Clone, Default, PartialEq)]
struct WikidataCriticData {
    rotten_tomatoes_pct: Option<u8>,
    metacritic_score: Option<u8>,
    imdb_rating: Option<f64>,
    wikipedia_page: Option<String>,
    rt_slug: Option<String>,
    mc_slug: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
struct RottenTomatoesScorecard {
    critics_pct: Option<u8>,
    critics_certified: Option<bool>,
    audience_pct: Option<u8>,
    audience_certified: Option<bool>,
    release_year: Option<i32>,
}

/// Fetches critic review scores and Wikipedia critical reception from zero-key
/// open sources (Wikidata CC0 + Rotten Tomatoes Scorecard + Metacritic + Wikipedia CC BY-SA)
/// and merges `tmdb_reviews`.
pub async fn fetch_critic_reviews(
    tmdb_id: i64,
    media_type: CinemaMediaType,
    imdb_id: Option<&str>,
    title: &str,
    release_year: Option<i32>,
    tmdb_reviews: Vec<TmdbUserReview>,
) -> CinemaCriticReviews {
    let client = crate::http_pool::shared_http_client();
    let clean_imdb_id = normalize_imdb_id(imdb_id);

    let wikidata = match clean_imdb_id.as_deref() {
        Some(id) => fetch_wikidata_critic_data(&client, id).await,
        None => WikidataCriticData::default(),
    };

    let rt_fut = fetch_rotten_tomatoes_scorecard(
        &client,
        wikidata.rt_slug.as_deref(),
        title,
        release_year,
        media_type,
    );
    let mc_fut = async {
        if wikidata.metacritic_score.is_some() {
            return wikidata.metacritic_score;
        }
        fetch_metacritic_score(
            &client,
            wikidata.mc_slug.as_deref(),
            title,
            release_year,
            media_type,
        )
        .await
    };
    let wiki_fut = async {
        let wiki_page = match wikidata.wikipedia_page.clone() {
            Some(page) => Some(page),
            None => search_wikipedia_page(&client, title, release_year, media_type).await,
        };
        match wiki_page.as_deref() {
            Some(page) => fetch_wikipedia_reception(&client, page).await,
            None => (None, None),
        }
    };

    let (rt_live, mc_live, (resolved_url, wikipedia_summary)) =
        tokio::join!(rt_fut, mc_fut, wiki_fut);

    let wikipedia_url = resolved_url.or_else(|| {
        wikidata
            .wikipedia_page
            .as_deref()
            .and_then(build_wikipedia_url)
    });

    CinemaCriticReviews {
        media_type: media_type.as_str().to_owned(),
        tmdb_id,
        imdb_id: clean_imdb_id.or_else(|| {
            imdb_id
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        }),
        rotten_tomatoes_pct: rt_live.critics_pct.or(wikidata.rotten_tomatoes_pct),
        rotten_tomatoes_critics_certified: rt_live.critics_certified,
        rotten_tomatoes_audience_pct: rt_live.audience_pct,
        rotten_tomatoes_audience_certified: rt_live.audience_certified,
        metacritic_score: wikidata.metacritic_score.or(mc_live),
        imdb_rating: wikidata.imdb_rating,
        wikipedia_url,
        wikipedia_summary,
        tmdb_reviews,
        fetched_at: Some(chrono::Utc::now().to_rfc3339()),
    }
}

fn normalize_imdb_id(raw: Option<&str>) -> Option<String> {
    let trimmed = raw?.trim();
    let digits = trimmed
        .strip_prefix("tt")
        .or_else(|| trimmed.strip_prefix("TT"))?;
    if !digits.is_empty() && digits.len() <= 16 && digits.bytes().all(|b| b.is_ascii_digit()) {
        Some(format!("tt{digits}"))
    } else {
        None
    }
}

async fn fetch_wikidata_critic_data(client: &reqwest::Client, imdb_id: &str) -> WikidataCriticData {
    let query = format!(
        "SELECT ?article ?rtId ?mcId ?score ?det WHERE {{ \
         ?item wdt:P345 \"{imdb_id}\" . \
         OPTIONAL {{ ?article schema:about ?item ; schema:isPartOf <https://en.wikipedia.org/> . }} \
         OPTIONAL {{ ?item wdt:P1258 ?rtId . }} \
         OPTIONAL {{ ?item wdt:P1712 ?mcId . }} \
         OPTIONAL {{ ?item p:P444 ?stmt . ?stmt ps:P444 ?score . OPTIONAL {{ ?stmt pq:P447 ?det . }} }} \
         }} LIMIT 64"
    );
    let url = format!(
        "{WIKIDATA_SPARQL_ENDPOINT}?query={}&format=json",
        urlencoding::encode(&query)
    );

    let resp = match client
        .get(&url)
        .header(ACCEPT, "application/sparql-results+json")
        .header(USER_AGENT, CRITIC_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
    {
        Ok(r) => r,
        Err(err) => {
            tracing::debug!(imdb_id, error = %err, "wikidata sparql request failed");
            return WikidataCriticData::default();
        }
    };

    if !resp.status().is_success() {
        tracing::debug!(
            imdb_id,
            status = resp.status().as_u16(),
            "wikidata sparql returned non-success status"
        );
        return WikidataCriticData::default();
    }

    match resp.json::<Value>().await {
        Ok(json) => parse_wikidata_review_scores(&json),
        Err(err) => {
            tracing::debug!(imdb_id, error = %err, "wikidata sparql json decode failed");
            WikidataCriticData::default()
        }
    }
}

fn parse_wikidata_review_scores(json: &Value) -> WikidataCriticData {
    let mut data = WikidataCriticData::default();
    let Some(bindings) = json
        .get("results")
        .and_then(|r| r.get("bindings"))
        .and_then(Value::as_array)
    else {
        return data;
    };

    for binding in bindings {
        if data.wikipedia_page.is_none()
            && let Some(article_url) = binding
                .get("article")
                .and_then(|a| a.get("value"))
                .and_then(Value::as_str)
        {
            data.wikipedia_page = extract_wikipedia_title_from_url(article_url);
        }
        if data.rt_slug.is_none()
            && let Some(rt_raw) = binding
                .get("rtId")
                .and_then(|v| v.get("value"))
                .and_then(Value::as_str)
        {
            data.rt_slug = sanitize_external_slug(rt_raw);
        }
        if data.mc_slug.is_none()
            && let Some(mc_raw) = binding
                .get("mcId")
                .and_then(|v| v.get("value"))
                .and_then(Value::as_str)
        {
            data.mc_slug = sanitize_external_slug(mc_raw);
        }

        let Some(score) = binding
            .get("score")
            .and_then(|s| s.get("value"))
            .and_then(Value::as_str)
        else {
            continue;
        };
        let Some(det) = binding
            .get("det")
            .and_then(|d| d.get("value"))
            .and_then(Value::as_str)
        else {
            continue;
        };

        let det_trimmed = det.trim();
        let qid = det_trimmed.rsplit('/').next().unwrap_or(det_trimmed);
        match qid {
            QID_ROTTEN_TOMATOES
                if data.rotten_tomatoes_pct.is_none()
                    && (score.contains('%') || score.contains('/')) =>
            {
                data.rotten_tomatoes_pct = parse_review_score_pct(score);
            }
            QID_METACRITIC if data.metacritic_score.is_none() => {
                data.metacritic_score = parse_review_score_pct(score);
            }
            QID_IMDB if data.imdb_rating.is_none() => {
                data.imdb_rating = parse_imdb_score(score);
            }
            _ => {}
        }
    }

    data
}

fn sanitize_external_slug(raw: &str) -> Option<String> {
    let trimmed = raw.trim().trim_matches('/');
    if trimmed.is_empty() || trimmed.len() > 140 {
        return None;
    }
    if trimmed.contains("..")
        || !trimmed
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'/' | b'_' | b'-'))
    {
        return None;
    }
    Some(trimmed.to_owned())
}

fn slugify_title(title: &str, sep: char) -> Option<String> {
    let mut out = String::with_capacity(title.len());
    let mut prev_sep = true;
    for ch in title.trim().chars() {
        if ch.is_ascii_alphanumeric() {
            out.push(ch.to_ascii_lowercase());
            prev_sep = false;
        } else if ch == '&' {
            if !prev_sep && !out.is_empty() {
                out.push(sep);
            }
            out.push_str("and");
            prev_sep = false;
        } else if matches!(ch, '\'' | '\u{2019}') {
            // Strip apostrophes cleanly (`It's` -> `its`, `SpongeBob's` -> `spongebobs`)
        } else if !prev_sep {
            out.push(sep);
            prev_sep = true;
        }
    }
    let cleaned = out.trim_matches(sep);
    if cleaned.is_empty() {
        None
    } else {
        Some(cleaned.to_owned())
    }
}

async fn fetch_rotten_tomatoes_scorecard(
    client: &reqwest::Client,
    wikidata_rt_slug: Option<&str>,
    title: &str,
    release_year: Option<i32>,
    media_type: CinemaMediaType,
) -> RottenTomatoesScorecard {
    // 1. Exact Wikidata P1258 slug has highest confidence (skip year gate)
    if let Some(slug) = wikidata_rt_slug
        && let Some(sc) = fetch_rt_slug_page(client, slug).await
        && (sc.critics_pct.is_some() || sc.audience_pct.is_some())
    {
        return sc;
    }

    // 2. Derived RT slug fallback (`m/{snake}` or `tv/{snake}`), validated against release_year
    let Some(base_slug) = slugify_title(title, '_') else {
        return RottenTomatoesScorecard::default();
    };
    let prefix = match media_type {
        CinemaMediaType::Movie => "m",
        CinemaMediaType::Tv | CinemaMediaType::Anime => "tv",
    };

    let primary_slug = format!("{prefix}/{base_slug}");
    let mut best: Option<RottenTomatoesScorecard> = None;

    if let Some(sc) = fetch_rt_slug_page(client, &primary_slug).await {
        let year_ok = match (release_year, sc.release_year) {
            (Some(want), Some(got)) => (want - got).abs() <= 2,
            _ => true,
        };
        if year_ok && (sc.critics_pct.is_some() || sc.audience_pct.is_some()) {
            return sc;
        }
        if year_ok {
            best = Some(sc);
        }
    }

    // 3. Disambiguated `{prefix}/{snake}_{year}` (e.g. `tv/one_piece_2023`, `m/dune_2021`)
    if let Some(year) = release_year.filter(|&y| y > 1900) {
        let dated_slug = format!("{prefix}/{base_slug}_{year}");
        if let Some(sc) = fetch_rt_slug_page(client, &dated_slug).await
            && (sc.critics_pct.is_some() || sc.audience_pct.is_some())
        {
            return sc;
        }
    }

    best.unwrap_or_default()
}

async fn fetch_rt_slug_page(
    client: &reqwest::Client,
    slug: &str,
) -> Option<RottenTomatoesScorecard> {
    let url = format!("{ROTTEN_TOMATOES_BASE}/{slug}");
    let resp = client
        .get(&url)
        .header(ACCEPT, "text/html,application/xhtml+xml")
        .header(USER_AGENT, BROWSER_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let html = resp.text().await.ok()?;
    parse_rt_scorecard_html(&html)
}

fn parse_rt_scorecard_html(html: &str) -> Option<RottenTomatoesScorecard> {
    let mut out = RottenTomatoesScorecard::default();

    // Extract optional release year from JSON-LD (`dateCreated`: `"1999-10-20"`)
    if let Some(ld_json) = extract_script_body(html, "application/ld+json")
        && let Ok(val) = serde_json::from_str::<Value>(ld_json)
        && let Some(dc) = val.get("dateCreated").and_then(Value::as_str)
        && let Some(y_str) = dc.trim().get(..4)
        && let Ok(y) = y_str.parse::<i32>()
        && (1890..=2100).contains(&y)
    {
        out.release_year = Some(y);
    }

    // Primary source: `<script ... id="media-scorecard-json">...</script>`
    if let Some(sc_json) = extract_script_body(html, "media-scorecard-json")
        && let Ok(val) = serde_json::from_str::<Value>(sc_json)
    {
        if let Some(crit) = val.get("criticsScore") {
            out.critics_pct = crit
                .get("scorePercent")
                .and_then(Value::as_str)
                .and_then(parse_review_score_pct);
            if out.critics_pct.is_some() {
                out.critics_certified = crit.get("certified").and_then(Value::as_bool);
            }
        }
        if let Some(aud) = val.get("audienceScore") {
            out.audience_pct = aud
                .get("scorePercent")
                .and_then(Value::as_str)
                .and_then(parse_review_score_pct);
            if out.audience_pct.is_some() {
                out.audience_certified = aud.get("certified").and_then(Value::as_bool);
            }
        }
        return Some(out);
    }

    None
}

async fn fetch_metacritic_score(
    client: &reqwest::Client,
    wikidata_mc_slug: Option<&str>,
    title: &str,
    release_year: Option<i32>,
    media_type: CinemaMediaType,
) -> Option<u8> {
    if let Some(slug) = wikidata_mc_slug
        && let Some(score) = fetch_mc_slug_page(client, slug, None).await
    {
        return Some(score);
    }

    let base_slug = slugify_title(title, '-')?;
    let prefix = match media_type {
        CinemaMediaType::Movie => "movie",
        CinemaMediaType::Tv | CinemaMediaType::Anime => "tv",
    };
    let primary = format!("{prefix}/{base_slug}");
    if let Some(score) = fetch_mc_slug_page(client, &primary, release_year).await {
        return Some(score);
    }
    if let Some(year) = release_year.filter(|&y| y > 1900) {
        let dated = format!("{prefix}/{base_slug}-{year}");
        if let Some(score) = fetch_mc_slug_page(client, &dated, release_year).await {
            return Some(score);
        }
    }
    None
}

async fn fetch_mc_slug_page(
    client: &reqwest::Client,
    slug: &str,
    expected_year: Option<i32>,
) -> Option<u8> {
    let url = format!("{METACRITIC_BASE}/{slug}/");
    let resp = client
        .get(&url)
        .header(ACCEPT, "text/html,application/xhtml+xml")
        .header(USER_AGENT, BROWSER_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let html = resp.text().await.ok()?;
    parse_metacritic_json_ld(&html, expected_year)
}

fn parse_metacritic_json_ld(html: &str, expected_year: Option<i32>) -> Option<u8> {
    let raw = extract_script_body(html, "application/ld+json")?;
    let val: Value = serde_json::from_str(raw).ok()?;
    let obj = if val.is_array() {
        val.as_array()?.first()?
    } else {
        &val
    };
    if let Some(want_year) = expected_year
        && let Some(date_pub) = obj.get("datePublished").and_then(Value::as_str)
        && let Some(y_str) = date_pub.trim().get(..4)
        && let Ok(got_year) = y_str.parse::<i32>()
        && (want_year - got_year).abs() > 2
    {
        return None;
    }
    let agg = obj.get("aggregateRating")?;
    let rv = agg.get("ratingValue")?;
    if let Some(n) = rv.as_u64() {
        (n <= 100).then_some(n as u8)
    } else if let Some(f) = rv.as_f64() {
        (f.is_finite() && (0.0..=100.0).contains(&f)).then_some(f.round() as u8)
    } else if let Some(s) = rv.as_str() {
        parse_review_score_pct(s)
    } else {
        None
    }
}

fn extract_script_body<'a>(html: &'a str, marker: &str) -> Option<&'a str> {
    let mut pos = 0usize;
    while let Some(tail) = html.get(pos..) {
        let rel_script = tail.find("<script")?;
        let open_start = pos + rel_script;
        let open_tail = html.get(open_start..)?;
        let rel_gt = open_tail.find('>')?;
        let open_tag = open_tail.get(..rel_gt)?;
        let content_start = open_start + rel_gt + 1;
        let after = html.get(content_start..)?;
        let rel_close = after.find("</script>")?;
        if open_tag.contains(marker) {
            return after.get(..rel_close).map(str::trim);
        }
        pos = content_start + rel_close + "</script>".len();
    }
    None
}

fn parse_review_score_pct(raw: &str) -> Option<u8> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }

    let numeric = if let Some(pct) = trimmed.strip_suffix('%') {
        pct.trim().parse::<f64>().ok()?
    } else if let Some((num_raw, denom_raw)) = trimmed.split_once('/') {
        let num = num_raw.trim().parse::<f64>().ok()?;
        let denom = denom_raw.trim().parse::<f64>().ok()?;
        if !num.is_finite() || !denom.is_finite() || (denom - 100.0).abs() > 1e-6 {
            return None;
        }
        num
    } else {
        trimmed.parse::<f64>().ok()?
    };

    if !numeric.is_finite() || !(0.0..=100.0).contains(&numeric) {
        return None;
    }
    Some(numeric.round().clamp(0.0, 100.0) as u8)
}

fn parse_imdb_score(raw: &str) -> Option<f64> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }

    let val = if let Some((num_raw, denom_raw)) = trimmed.split_once('/') {
        let num = num_raw.trim().parse::<f64>().ok()?;
        let denom = denom_raw.trim().parse::<f64>().ok()?;
        if !num.is_finite() || !denom.is_finite() || (denom - 10.0).abs() > 1e-6 {
            return None;
        }
        num
    } else {
        trimmed.parse::<f64>().ok()?
    };

    if !val.is_finite() || val <= 0.0 || val > 10.0 {
        return None;
    }
    Some((val * 10.0).round() / 10.0)
}

fn extract_wikipedia_title_from_url(article_url: &str) -> Option<String> {
    let trimmed = article_url.trim();
    let idx = trimmed.find("/wiki/")?;
    let after = trimmed.get(idx + "/wiki/".len()..)?;
    let raw_title = after.split(['#', '?']).next().unwrap_or(after).trim();
    if raw_title.is_empty() {
        return None;
    }
    let decoded = urlencoding::decode(raw_title)
        .map_or_else(|_| raw_title.to_owned(), Cow::into_owned);
    let cleaned = decoded.trim();
    if cleaned.is_empty() {
        None
    } else {
        Some(cleaned.to_owned())
    }
}

fn build_wikipedia_url(page_title: &str) -> Option<String> {
    let trimmed = page_title.trim();
    if trimmed.is_empty() {
        return None;
    }
    let slug = trimmed.replace(' ', "_");
    let mut encoded = String::with_capacity(slug.len());
    for byte in slug.bytes() {
        let keep = byte.is_ascii_alphanumeric()
            || matches!(
                byte,
                b'_' | b'-' | b'.' | b'(' | b')' | b':' | b',' | b'!' | b'\'' | b'/'
            );
        if keep {
            encoded.push(char::from(byte));
        } else {
            let _ = write!(encoded, "%{byte:02X}");
        }
    }
    Some(format!("https://en.wikipedia.org/wiki/{encoded}"))
}

async fn search_wikipedia_page(
    client: &reqwest::Client,
    title: &str,
    release_year: Option<i32>,
    media_type: CinemaMediaType,
) -> Option<String> {
    let trimmed = title.trim();
    if trimmed.is_empty() {
        return None;
    }
    let kind_hint = match media_type {
        CinemaMediaType::Movie => "film",
        CinemaMediaType::Tv | CinemaMediaType::Anime => "television",
    };
    let srsearch = match release_year {
        Some(year) if year > 1880 => format!("{trimmed} {year} {kind_hint}"),
        _ => format!("{trimmed} {kind_hint}"),
    };
    let url = format!(
        "{WIKIPEDIA_API_ENDPOINT}?action=query&list=search&srsearch={}&format=json&srlimit=2",
        urlencoding::encode(&srsearch)
    );

    let resp = match client
        .get(&url)
        .header(ACCEPT, "application/json")
        .header(USER_AGENT, CRITIC_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r,
        Ok(r) => {
            tracing::debug!(
                title = trimmed,
                status = r.status().as_u16(),
                "wikipedia search returned non-success status"
            );
            return None;
        }
        Err(err) => {
            tracing::debug!(title = trimmed, error = %err, "wikipedia search failed");
            return None;
        }
    };

    let json = resp.json::<Value>().await.ok()?;
    pick_wikipedia_search_title(&json, trimmed)
}

fn pick_wikipedia_search_title(json: &Value, query_title: &str) -> Option<String> {
    let entries = json.get("query")?.get("search")?.as_array()?;
    let target_lower = query_title.trim().to_ascii_lowercase();
    let mut best: Option<(i32, usize, &str)> = None;

    for (idx, entry) in entries.iter().enumerate() {
        let Some(raw_title) = entry.get("title").and_then(Value::as_str).map(str::trim) else {
            continue;
        };
        if raw_title.is_empty() {
            continue;
        }
        let lower = raw_title.to_ascii_lowercase();
        let base = lower.split(" (").next().unwrap_or(lower.as_str()).trim();

        let mut score = 0i32;
        if base == target_lower {
            score += 40;
        } else if lower.starts_with(&target_lower) || base.contains(&target_lower) {
            score += 20;
        }
        if lower.contains("film)")
            || lower.contains("tv series)")
            || lower.contains("television series)")
        {
            score += 15;
        }
        if lower.starts_with("list of ")
            || lower.contains("(soundtrack)")
            || lower.contains("(video game)")
            || lower.contains("(disambiguation)")
        {
            score -= 35;
        }

        let is_better = match best {
            None => true,
            Some((best_score, best_idx, _)) => {
                score > best_score || (score == best_score && idx < best_idx)
            }
        };
        if is_better {
            best = Some((score, idx, raw_title));
        }
    }

    best.map(|(_, _, title)| title.to_owned())
}

async fn fetch_wikipedia_reception(
    client: &reqwest::Client,
    page: &str,
) -> (Option<String>, Option<String>) {
    let sections_url = format!(
        "{WIKIPEDIA_API_ENDPOINT}?action=parse&page={}&prop=sections&format=json&redirects=1",
        urlencoding::encode(page)
    );
    let sections_resp = match client
        .get(&sections_url)
        .header(ACCEPT, "application/json")
        .header(USER_AGENT, CRITIC_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r,
        Ok(r) => {
            tracing::debug!(
                page,
                status = r.status().as_u16(),
                "wikipedia sections request returned non-success status"
            );
            return (None, None);
        }
        Err(err) => {
            tracing::debug!(page, error = %err, "wikipedia sections request failed");
            return (None, None);
        }
    };

    let Ok(sections_json) = sections_resp.json::<Value>().await else {
        return (None, None);
    };
    if sections_json.get("parse").is_none() {
        return (None, None);
    }

    let resolved_page = sections_json
        .get("parse")
        .and_then(|p| p.get("title"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .unwrap_or(page);
    let canonical_url = build_wikipedia_url(resolved_page);

    let Some(section_idx) = find_reception_section_index(&sections_json) else {
        return (canonical_url, None);
    };

    let text_url = format!(
        "{WIKIPEDIA_API_ENDPOINT}?action=parse&page={}&prop=text&section={}&format=json&redirects=1",
        urlencoding::encode(resolved_page),
        urlencoding::encode(&section_idx),
    );
    let text_resp = match client
        .get(&text_url)
        .header(ACCEPT, "application/json")
        .header(USER_AGENT, CRITIC_USER_AGENT)
        .timeout(REQUEST_TIMEOUT)
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r,
        Ok(r) => {
            tracing::debug!(
                page = resolved_page,
                section = section_idx,
                status = r.status().as_u16(),
                "wikipedia section html request returned non-success status"
            );
            return (canonical_url, None);
        }
        Err(err) => {
            tracing::debug!(
                page = resolved_page,
                section = section_idx,
                error = %err,
                "wikipedia section html request failed"
            );
            return (canonical_url, None);
        }
    };

    let Ok(text_json) = text_resp.json::<Value>().await else {
        return (canonical_url, None);
    };
    let html = text_json
        .get("parse")
        .and_then(|p| p.get("text"))
        .and_then(|t| t.as_str().or_else(|| t.get("*").and_then(Value::as_str)));

    let summary = html.and_then(extract_wikipedia_reception_paragraphs);
    (canonical_url, summary)
}

fn find_reception_section_index(sections_json: &Value) -> Option<String> {
    let sections = sections_json.get("parse")?.get("sections")?.as_array()?;

    let mut best: Option<(u8, String)> = None;
    for sec in sections {
        let Some(raw_line) = sec.get("line").and_then(Value::as_str) else {
            continue;
        };
        let Some(index) = sec.get("index").and_then(Value::as_str).map(str::trim) else {
            continue;
        };
        if index.is_empty() {
            continue;
        }
        let clean_line = normalize_whitespace(&decode_html_entities(&strip_html_tags(raw_line)))
            .to_ascii_lowercase();
        let priority = match clean_line.as_str() {
            "critical response" | "critical reception" => 3,
            s if s.contains("critical response") || s.contains("critical reception") => 2,
            "reception" => 1,
            _ => 0,
        };
        if priority > 0 && best.as_ref().is_none_or(|(p, _)| priority > *p) {
            best = Some((priority, index.to_owned()));
        }
    }

    best.map(|(_, idx)| idx)
}

fn extract_wikipedia_reception_paragraphs(html: &str) -> Option<String> {
    let cleaned = strip_html_comments(html);
    let cleaned = strip_html_blocks(&cleaned, "style");
    let cleaned = strip_html_blocks(&cleaned, "script");
    let cleaned = strip_html_blocks(&cleaned, "table");
    let cleaned = strip_html_blocks(&cleaned, "sup");
    let cleaned = strip_editsection_spans(&cleaned);

    let raw_blocks = extract_p_elements(&cleaned);
    let candidates: Vec<&str> = if raw_blocks.is_empty() {
        vec![cleaned.as_str()]
    } else {
        raw_blocks
    };

    let mut kept: Vec<String> = Vec::with_capacity(MAX_SUMMARY_PARAGRAPHS);
    let mut total_chars = 0usize;

    for block in candidates {
        let text = strip_html_tags(block);
        let text = decode_html_entities(&text);
        let text = strip_residual_citations(&text);
        let text = normalize_whitespace(&text);
        if text.is_empty() || !text.chars().any(char::is_alphanumeric) {
            continue;
        }

        let sep_chars = if kept.is_empty() { 0 } else { 2 };
        let remaining = MAX_SUMMARY_CHARS.saturating_sub(total_chars + sep_chars);
        if remaining == 0 {
            break;
        }

        let para_chars = text.chars().count();
        if para_chars <= remaining {
            total_chars += sep_chars + para_chars;
            kept.push(text);
        } else if kept.is_empty() || remaining >= 140 {
            let truncated = truncate_at_boundary(&text, remaining);
            if !truncated.is_empty() {
                kept.push(truncated);
            }
            break;
        } else {
            break;
        }

        if kept.len() >= MAX_SUMMARY_PARAGRAPHS {
            break;
        }
    }

    if kept.is_empty() {
        None
    } else {
        Some(kept.join("\n\n"))
    }
}

fn tag_matches_name(tag_slice: &str, name: &str) -> bool {
    let Some(prefix) = tag_slice.get(..name.len()) else {
        return false;
    };
    if !prefix.eq_ignore_ascii_case(name) {
        return false;
    }
    match tag_slice.as_bytes().get(name.len()) {
        None => true,
        Some(&b) => b.is_ascii_whitespace() || b == b'/' || b == b'>',
    }
}

fn strip_html_comments(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(start) = rest.find("<!--") {
        if let Some(prefix) = rest.get(..start) {
            out.push_str(prefix);
        }
        let after_open = rest.get(start + 4..).unwrap_or("");
        if let Some(end) = after_open.find("-->") {
            rest = after_open.get(end + 3..).unwrap_or("");
        } else {
            return out;
        }
    }
    out.push_str(rest);
    out
}

fn strip_html_blocks(input: &str, tag_name: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pos = 0usize;
    let mut depth = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_lt) = tail.find('<') else {
            if depth == 0 {
                out.push_str(tail);
            }
            break;
        };
        let lt = pos + rel_lt;
        if depth == 0
            && let Some(before) = input.get(pos..lt)
        {
            out.push_str(before);
        }
        let Some(tag_tail) = input.get(lt + 1..) else {
            break;
        };
        let Some(rel_gt) = tag_tail.find('>') else {
            if depth == 0
                && let Some(rem) = input.get(lt..)
            {
                out.push_str(rem);
            }
            break;
        };
        if let Some(rel_next_lt) = tag_tail.find('<')
            && rel_next_lt < rel_gt
        {
            if depth == 0 {
                out.push('<');
            }
            pos = lt + 1;
            continue;
        }
        let gt = lt + 1 + rel_gt;
        let inner = input.get(lt + 1..gt).unwrap_or("").trim();

        if let Some(after_slash) = inner.strip_prefix('/') {
            let close_name = after_slash.trim_start();
            if tag_matches_name(close_name, tag_name) {
                depth = depth.saturating_sub(1);
                pos = gt + 1;
                continue;
            }
        } else if tag_matches_name(inner, tag_name) {
            if !inner.ends_with('/') {
                depth += 1;
            }
            pos = gt + 1;
            continue;
        }

        if depth == 0
            && let Some(raw_tag) = input.get(lt..=gt)
        {
            out.push_str(raw_tag);
        }
        pos = gt + 1;
    }

    out
}

fn strip_editsection_spans(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pos = 0usize;
    let mut depth = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_lt) = tail.find('<') else {
            if depth == 0 {
                out.push_str(tail);
            }
            break;
        };
        let lt = pos + rel_lt;
        if depth == 0
            && let Some(before) = input.get(pos..lt)
        {
            out.push_str(before);
        }
        let Some(tag_tail) = input.get(lt + 1..) else {
            break;
        };
        let Some(rel_gt) = tag_tail.find('>') else {
            if depth == 0
                && let Some(rem) = input.get(lt..)
            {
                out.push_str(rem);
            }
            break;
        };
        if let Some(rel_next_lt) = tag_tail.find('<')
            && rel_next_lt < rel_gt
        {
            if depth == 0 {
                out.push('<');
            }
            pos = lt + 1;
            continue;
        }
        let gt = lt + 1 + rel_gt;
        let inner = input.get(lt + 1..gt).unwrap_or("").trim();

        if depth == 0 {
            if !inner.starts_with('/')
                && tag_matches_name(inner, "span")
                && inner.to_ascii_lowercase().contains("mw-editsection")
            {
                if !inner.ends_with('/') {
                    depth = 1;
                }
                pos = gt + 1;
                continue;
            }
            if let Some(raw_tag) = input.get(lt..=gt) {
                out.push_str(raw_tag);
            }
        } else if let Some(after_slash) = inner.strip_prefix('/') {
            if tag_matches_name(after_slash.trim_start(), "span") {
                depth = depth.saturating_sub(1);
            }
        } else if tag_matches_name(inner, "span") && !inner.ends_with('/') {
            depth += 1;
        }

        pos = gt + 1;
    }

    out
}

fn extract_p_elements(input: &str) -> Vec<&str> {
    let mut paragraphs = Vec::new();
    let mut pos = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_lt) = tail.find('<') else {
            break;
        };
        let lt = pos + rel_lt;
        let Some(tag_tail) = input.get(lt + 1..) else {
            break;
        };
        let Some(rel_gt) = tag_tail.find('>') else {
            break;
        };
        if let Some(rel_next_lt) = tag_tail.find('<')
            && rel_next_lt < rel_gt
        {
            pos = lt + 1;
            continue;
        }
        let gt = lt + 1 + rel_gt;
        let inner_tag = input.get(lt + 1..gt).unwrap_or("").trim();

        if !inner_tag.starts_with('/')
            && !inner_tag.ends_with('/')
            && tag_matches_name(inner_tag, "p")
        {
            let content_start = gt + 1;
            let mut search_pos = content_start;
            let mut end_idx: Option<(usize, usize)> = None;

            while let Some(rem) = input.get(search_pos..) {
                let Some(r_lt) = rem.find('<') else {
                    break;
                };
                let c_lt = search_pos + r_lt;
                let Some(c_tail) = input.get(c_lt + 1..) else {
                    break;
                };
                let Some(r_gt) = c_tail.find('>') else {
                    break;
                };
                if let Some(r_nlt) = c_tail.find('<')
                    && r_nlt < r_gt
                {
                    search_pos = c_lt + 1;
                    continue;
                }
                let c_gt = c_lt + 1 + r_gt;
                let c_inner = input.get(c_lt + 1..c_gt).unwrap_or("").trim();
                if let Some(after_slash) = c_inner.strip_prefix('/')
                    && tag_matches_name(after_slash.trim_start(), "p")
                {
                    end_idx = Some((c_lt, c_gt + 1));
                    break;
                }
                search_pos = c_gt + 1;
            }

            if let Some((content_end, next_pos)) = end_idx {
                if let Some(slice) = input.get(content_start..content_end) {
                    paragraphs.push(slice);
                }
                pos = next_pos;
                continue;
            }
            if let Some(slice) = input.get(content_start..) {
                paragraphs.push(slice);
            }
            break;
        }

        pos = gt + 1;
    }

    paragraphs
}

fn strip_html_tags(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pos = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_lt) = tail.find('<') else {
            out.push_str(tail);
            break;
        };
        let lt = pos + rel_lt;
        if let Some(before) = input.get(pos..lt) {
            out.push_str(before);
        }
        let Some(tag_tail) = input.get(lt + 1..) else {
            out.push('<');
            break;
        };
        let Some(rel_gt) = tag_tail.find('>') else {
            if let Some(rem) = input.get(lt..) {
                out.push_str(rem);
            }
            break;
        };
        if let Some(rel_next_lt) = tag_tail.find('<')
            && rel_next_lt < rel_gt
        {
            out.push('<');
            pos = lt + 1;
            continue;
        }
        let gt = lt + 1 + rel_gt;
        let inner = input.get(lt + 1..gt).unwrap_or("").trim();
        let tag_word = inner.strip_prefix('/').unwrap_or(inner).trim_start();
        if tag_matches_name(tag_word, "br")
            || tag_matches_name(tag_word, "p")
            || tag_matches_name(tag_word, "div")
            || tag_matches_name(tag_word, "li")
        {
            out.push(' ');
        }
        pos = gt + 1;
    }

    out
}

fn decode_html_entities(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pos = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_amp) = tail.find('&') else {
            out.push_str(tail);
            break;
        };
        let amp = pos + rel_amp;
        if let Some(before) = input.get(pos..amp) {
            out.push_str(before);
        }
        let after_amp = input.get(amp + 1..).unwrap_or("");
        if let Some(semi) = after_amp.find(';')
            && (1..=12).contains(&semi)
            && let Some(entity) = after_amp.get(..semi)
            && let Some(decoded) = decode_single_entity(entity)
        {
            out.push_str(&decoded);
            pos = amp + 1 + semi + 1;
            continue;
        }
        out.push('&');
        pos = amp + 1;
    }

    out
}

fn decode_single_entity(entity: &str) -> Option<Cow<'static, str>> {
    let named = match entity {
        "amp" => Some("&"),
        "quot" => Some("\""),
        "apos" => Some("'"),
        "lt" => Some("<"),
        "gt" => Some(">"),
        "nbsp" => Some(" "),
        "ndash" => Some("\u{2013}"),
        "mdash" => Some("\u{2014}"),
        "lsquo" => Some("\u{2018}"),
        "rsquo" => Some("\u{2019}"),
        "ldquo" => Some("\u{201C}"),
        "rdquo" => Some("\u{201D}"),
        "hellip" => Some("\u{2026}"),
        "minus" => Some("\u{2212}"),
        "times" => Some("\u{00D7}"),
        "shy" => Some(""),
        _ => None,
    };
    if let Some(s) = named {
        return Some(Cow::Borrowed(s));
    }

    let num = entity.strip_prefix('#')?;
    let code = if let Some(hex) = num.strip_prefix('x').or_else(|| num.strip_prefix('X')) {
        u32::from_str_radix(hex, 16).ok()?
    } else {
        num.parse::<u32>().ok()?
    };
    if code == 0x00A0 {
        return Some(Cow::Borrowed(" "));
    }
    if code == 0x00AD {
        return Some(Cow::Borrowed(""));
    }
    let ch = char::from_u32(code)?;
    if ch.is_control() && !ch.is_whitespace() {
        return None;
    }
    Some(Cow::Owned(ch.to_string()))
}

fn strip_residual_citations(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pos = 0usize;

    while let Some(tail) = input.get(pos..) {
        let Some(rel_open) = tail.find('[') else {
            out.push_str(tail);
            break;
        };
        let open = pos + rel_open;
        if let Some(before) = input.get(pos..open) {
            out.push_str(before);
        }
        let after_open = input.get(open + 1..).unwrap_or("");
        if let Some(rel_close) = after_open.find(']')
            && rel_close <= 24
            && let Some(inner) = after_open.get(..rel_close)
            && is_citation_marker(inner)
        {
            pos = open + 1 + rel_close + 1;
            continue;
        }
        out.push('[');
        pos = open + 1;
    }

    out
}

fn is_citation_marker(inner: &str) -> bool {
    let t = inner.trim();
    if t.is_empty() {
        return false;
    }
    if t.bytes().all(|b| b.is_ascii_digit()) {
        return true;
    }
    if t.len() == 1 && t.bytes().all(|b| b.is_ascii_lowercase()) {
        return true;
    }
    let lower = t.to_ascii_lowercase();
    lower == "edit"
        || lower == "citation needed"
        || lower == "better source needed"
        || lower == "clarification needed"
        || lower.starts_with("note ")
}

fn normalize_whitespace(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut prev_space = true;
    for ch in input.chars() {
        if ch.is_whitespace() {
            if !prev_space {
                out.push(' ');
                prev_space = true;
            }
        } else {
            if prev_space && matches!(ch, '.' | ',' | ';' | ':' | '!' | '?') && out.ends_with(' ') {
                out.pop();
            }
            out.push(ch);
            prev_space = false;
        }
    }
    if out.ends_with(' ') {
        out.pop();
    }
    out
}

fn truncate_at_boundary(text: &str, max_chars: usize) -> String {
    if text.chars().count() <= max_chars {
        return text.to_owned();
    }
    let target = max_chars.saturating_sub(1);
    if target == 0 {
        return String::new();
    }
    let cut_byte = text
        .char_indices()
        .nth(target)
        .map_or(text.len(), |(byte_idx, _)| byte_idx);
    let prefix = text.get(..cut_byte).unwrap_or(text);

    let min_keep_bytes = (prefix.len() * 3) / 5;
    if let Some(sent_end) = prefix.rfind(['.', '!', '?'])
        && sent_end >= min_keep_bytes
        && let Some(clean) = prefix.get(..=sent_end)
    {
        return clean.trim_end().to_owned();
    }

    let word_cut = prefix
        .rfind(char::is_whitespace)
        .filter(|&idx| idx >= min_keep_bytes)
        .and_then(|idx| prefix.get(..idx))
        .unwrap_or(prefix)
        .trim_end_matches(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | ':'));

    format!("{word_cut}\u{2026}")
}

#[cfg(test)]
mod tests {
    use super::*;

    type TestResult = Result<(), Box<dyn std::error::Error>>;

    #[test]
    fn parse_wikidata_review_scores_extracts_rt_metacritic_imdb_and_sitelink() -> TestResult {
        let json: Value = serde_json::from_str(
            r#"{
                "results": {
                    "bindings": [
                        {
                            "article": { "type": "uri", "value": "https://en.wikipedia.org/wiki/Parasite_(2019_film)" },
                            "score": { "type": "literal", "value": "8.4/10" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q105584" }
                        },
                        {
                            "article": { "type": "uri", "value": "https://en.wikipedia.org/wiki/Parasite_(2019_film)" },
                            "score": { "type": "literal", "value": "99%" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q105584" }
                        },
                        {
                            "score": { "type": "literal", "value": "96/100" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q150248" }
                        },
                        {
                            "score": { "type": "literal", "value": "8.5/10" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q37312" }
                        },
                        {
                            "score": { "type": "literal", "value": "4/5" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q999999" }
                        }
                    ]
                }
            }"#,
        )?;

        let parsed = parse_wikidata_review_scores(&json);
        assert_eq!(parsed.rotten_tomatoes_pct, Some(99));
        assert_eq!(parsed.metacritic_score, Some(96));
        let imdb = parsed.imdb_rating.ok_or("expected imdb_rating to be Some")?;
        assert!((imdb - 8.5).abs() < 1e-6);
        assert_eq!(
            parsed.wikipedia_page.as_deref(),
            Some("Parasite_(2019_film)")
        );

        let alt_json: Value = serde_json::from_str(
            r#"{
                "results": {
                    "bindings": [
                        {
                            "article": { "type": "uri", "value": "https://en.wikipedia.org/wiki/Am%C3%A9lie#Reception" },
                            "score": { "type": "literal", "value": "93/100" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q105584" }
                        },
                        {
                            "score": { "type": "literal", "value": "90" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q150248" }
                        },
                        {
                            "score": { "type": "literal", "value": "8.4" },
                            "det": { "type": "uri", "value": "http://www.wikidata.org/entity/Q37312" }
                        }
                    ]
                }
            }"#,
        )?;

        let alt = parse_wikidata_review_scores(&alt_json);
        assert_eq!(alt.rotten_tomatoes_pct, Some(93));
        assert_eq!(alt.metacritic_score, Some(90));
        let alt_imdb = alt.imdb_rating.ok_or("expected alt imdb_rating")?;
        assert!((alt_imdb - 8.4).abs() < 1e-6);
        assert_eq!(alt.wikipedia_page.as_deref(), Some("Amélie"));
        Ok(())
    }

    #[test]
    fn extract_wikipedia_reception_paragraphs_strips_noise_and_decodes_entities() -> TestResult {
        let html = r##"
            <!-- NewPP limit report -->
            <style data-mw-deduplicate="mw-1">.mw-parser-output .infobox > tbody { display: none; }</style>
            <script>if (1 < 2 && 3 > 1) { console.log("ignore"); }</script>
            <h3>
                <span class="mw-headline" id="Critical_response">Critical response</span>
                <span class="mw-editsection">
                    <span class="mw-editsection-bracket">[</span>
                    <a href="/w/index.php?title=Test&amp;action=edit&amp;section=5">edit</a>
                    <span class="mw-editsection-bracket">]</span>
                </span>
            </h3>
            <table class="wikitable">
                <tbody>
                    <tr><td><p>Table text must never appear</p><table><tr><td>Nested cell</td></tr></table></td></tr>
                </tbody>
            </table>
            <p class="mw-empty-elt"></p>
            <p>On the review aggregator <a href="/wiki/Rotten_Tomatoes">Rotten Tomatoes</a>, <i>The Film</i> holds an approval rating of 93% &mdash; &quot;a triumph&quot; &amp; a landmark.<sup id="cite_ref-12" class="reference"><a href="#cite_note-12"><span>[</span>12<span>]</span></a></sup></p>
            <p>[The film] won praise for its script&#39;s pacing (90&ndash;95% positive)&nbsp;across critics.[4]</p>
            <p>Roger Ebert awarded four stars, highlighting its emotional depth and visual craft.</p>
            <p>This fourth paragraph should not be included because only three paragraphs are kept.</p>
        "##;

        let summary = extract_wikipedia_reception_paragraphs(html)
            .ok_or("expected extracted Wikipedia reception summary")?;

        assert!(!summary.contains("Table text"));
        assert!(!summary.contains("Nested cell"));
        assert!(!summary.contains("mw-parser-output"));
        assert!(!summary.contains("console.log"));
        assert!(!summary.contains("[edit]"));
        assert!(!summary.contains("[12]"));
        assert!(!summary.contains("[4]"));
        assert!(!summary.contains("fourth paragraph"));

        let paragraphs: Vec<&str> = summary.split("\n\n").collect();
        assert_eq!(paragraphs.len(), 3);
        assert_eq!(
            paragraphs.first().copied(),
            Some(
                "On the review aggregator Rotten Tomatoes, The Film holds an approval rating of 93% \u{2014} \"a triumph\" & a landmark."
            )
        );
        assert_eq!(
            paragraphs.get(1).copied(),
            Some("[The film] won praise for its script's pacing (90\u{2013}95% positive) across critics.")
        );
        assert_eq!(
            paragraphs.get(2).copied(),
            Some("Roger Ebert awarded four stars, highlighting its emotional depth and visual craft.")
        );
        Ok(())
    }

    #[test]
    fn extract_wikipedia_reception_paragraphs_respects_char_cap_with_multibyte_utf8() -> TestResult
    {
        let sentence = "Critics praised Am\u{00E9}lie \u{2014} calling it radiant and deeply human. ";
        let long_p1 = sentence.repeat(12);
        let long_p2 = sentence.repeat(15);
        let html = format!("<p>{long_p1}</p><p>{long_p2}</p>");

        let summary = extract_wikipedia_reception_paragraphs(&html)
            .ok_or("expected capped summary for long HTML")?;
        assert!(summary.chars().count() <= MAX_SUMMARY_CHARS);
        assert!(summary.contains("Am\u{00E9}lie \u{2014}"));
        Ok(())
    }

    #[test]
    fn parse_review_score_pct_and_imdb_score_edge_cases() -> TestResult {
        // Rotten Tomatoes / Metacritic percentage & /100 scores
        assert_eq!(parse_review_score_pct("93%"), Some(93));
        assert_eq!(parse_review_score_pct(" 93 % "), Some(93));
        assert_eq!(parse_review_score_pct("93.6%"), Some(94));
        assert_eq!(parse_review_score_pct("0%"), Some(0));
        assert_eq!(parse_review_score_pct("100%"), Some(100));
        assert_eq!(parse_review_score_pct("93/100"), Some(93));
        assert_eq!(parse_review_score_pct("90 / 100"), Some(90));
        assert_eq!(parse_review_score_pct("90"), Some(90));
        assert_eq!(parse_review_score_pct("0"), Some(0));
        assert_eq!(parse_review_score_pct("100"), Some(100));

        assert_eq!(parse_review_score_pct(""), None);
        assert_eq!(parse_review_score_pct("   "), None);
        assert_eq!(parse_review_score_pct("101%"), None);
        assert_eq!(parse_review_score_pct("-5%"), None);
        assert_eq!(parse_review_score_pct("105/100"), None);
        assert_eq!(parse_review_score_pct("8.4/10"), None);
        assert_eq!(parse_review_score_pct("4/5"), None);
        assert_eq!(parse_review_score_pct("90/0"), None);
        assert_eq!(parse_review_score_pct("101"), None);
        assert_eq!(parse_review_score_pct("-1"), None);
        assert_eq!(parse_review_score_pct("fresh"), None);
        assert_eq!(parse_review_score_pct("NaN"), None);
        assert_eq!(parse_review_score_pct("inf"), None);

        // IMDb /10 and bare scores
        let s1 = parse_imdb_score("8.4/10").ok_or("expected 8.4/10")?;
        assert!((s1 - 8.4).abs() < 1e-6);
        let s2 = parse_imdb_score(" 8.4 / 10 ").ok_or("expected spaced 8.4/10")?;
        assert!((s2 - 8.4).abs() < 1e-6);
        let s3 = parse_imdb_score("8.4").ok_or("expected bare 8.4")?;
        assert!((s3 - 8.4).abs() < 1e-6);
        let s4 = parse_imdb_score("10/10").ok_or("expected 10/10")?;
        assert!((s4 - 10.0).abs() < 1e-6);
        let s5 = parse_imdb_score("8.46").ok_or("expected rounded 8.5")?;
        assert!((s5 - 8.5).abs() < 1e-6);

        assert_eq!(parse_imdb_score(""), None);
        assert_eq!(parse_imdb_score("0"), None);
        assert_eq!(parse_imdb_score("0/10"), None);
        assert_eq!(parse_imdb_score("-2.0"), None);
        assert_eq!(parse_imdb_score("10.5"), None);
        assert_eq!(parse_imdb_score("11/10"), None);
        assert_eq!(parse_imdb_score("84/100"), None);
        assert_eq!(parse_imdb_score("84%"), None);
        assert_eq!(parse_imdb_score("N/A"), None);
        assert_eq!(parse_imdb_score("NaN"), None);
        assert_eq!(parse_imdb_score("inf"), None);
        Ok(())
    }

    #[test]
    fn find_reception_section_index_prefers_critical_subsections() -> TestResult {
        let with_critical: Value = serde_json::from_str(
            r#"{
                "parse": {
                    "title": "Inception",
                    "sections": [
                        { "line": "Plot", "index": "1" },
                        { "line": "Reception", "index": "5" },
                        { "line": "Box office", "index": "6" },
                        { "line": "Critical response", "index": "7" }
                    ]
                }
            }"#,
        )?;
        assert_eq!(
            find_reception_section_index(&with_critical).as_deref(),
            Some("7")
        );

        let with_critical_reception: Value = serde_json::from_str(
            r#"{
                "parse": {
                    "title": "Drama Series",
                    "sections": [
                        { "line": "Reception", "index": "4" },
                        { "line": "Critical reception", "index": "6" }
                    ]
                }
            }"#,
        )?;
        assert_eq!(
            find_reception_section_index(&with_critical_reception).as_deref(),
            Some("6")
        );

        let only_reception: Value = serde_json::from_str(
            r#"{
                "parse": {
                    "title": "Short Film",
                    "sections": [
                        { "line": "Plot", "index": "1" },
                        { "line": "Reception", "index": "3" }
                    ]
                }
            }"#,
        )?;
        assert_eq!(
            find_reception_section_index(&only_reception).as_deref(),
            Some("3")
        );

        let without_reception: Value = serde_json::from_str(
            r#"{
                "parse": {
                    "title": "Upcoming Film",
                    "sections": [
                        { "line": "Premise", "index": "1" },
                        { "line": "Production", "index": "2" }
                    ]
                }
            }"#,
        )?;
        assert_eq!(find_reception_section_index(&without_reception), None);
        Ok(())
    }

    #[test]
    fn imdb_normalization_wikipedia_url_and_search_picker_work() -> TestResult {
        assert_eq!(
            normalize_imdb_id(Some(" tt1375666 ")).as_deref(),
            Some("tt1375666")
        );
        assert_eq!(
            normalize_imdb_id(Some("TT0111161")).as_deref(),
            Some("tt0111161")
        );
        assert_eq!(normalize_imdb_id(Some("tt123\" ; DROP")), None);
        assert_eq!(normalize_imdb_id(Some("")), None);

        assert_eq!(
            build_wikipedia_url("Parasite (2019 film)").as_deref(),
            Some("https://en.wikipedia.org/wiki/Parasite_(2019_film)")
        );
        assert_eq!(
            build_wikipedia_url("What If...?").as_deref(),
            Some("https://en.wikipedia.org/wiki/What_If...%3F")
        );

        let search_json: Value = serde_json::from_str(
            r#"{
                "query": {
                    "search": [
                        { "title": "Parasite (soundtrack)" },
                        { "title": "Parasite (2019 film)" }
                    ]
                }
            }"#,
        )?;
        assert_eq!(
            pick_wikipedia_search_title(&search_json, "Parasite").as_deref(),
            Some("Parasite (2019 film)")
        );
        Ok(())
    }

    #[test]
    fn parse_rt_scorecard_and_metacritic_json_ld_handle_certified_and_audience() -> TestResult {
        let rt_html = r#"<html><head>
            <script type="application/ld+json">{"name":"Dune: Part Two","dateCreated":"2024-03-01"}</script>
            <script id="media-scorecard-json" type="application/json">{
                "criticsScore":{"scorePercent":"92%","certified":true,"sentiment":"POSITIVE"},
                "audienceScore":{"scorePercent":"95%","certified":true,"sentiment":"POSITIVE"}
            }</script>
        </head></html>"#;
        let sc = parse_rt_scorecard_html(rt_html).ok_or("expected RT scorecard")?;
        assert_eq!(sc.critics_pct, Some(92));
        assert_eq!(sc.critics_certified, Some(true));
        assert_eq!(sc.audience_pct, Some(95));
        assert_eq!(sc.audience_certified, Some(true));
        assert_eq!(sc.release_year, Some(2024));

        // Audience-only anime (like One Piece 1999)
        let rt_anime = r#"<html><head>
            <script type="application/ld+json">{"name":"One Piece","dateCreated":"1999-10-20"}</script>
            <script type="application/json" id="media-scorecard-json">{
                "criticsScore":{"likedCount":0,"title":"Avg. Tomatometer"},
                "audienceScore":{"scorePercent":"92%","certified":false,"sentiment":"POSITIVE"}
            }</script>
        </head></html>"#;
        let sc2 = parse_rt_scorecard_html(rt_anime).ok_or("expected anime RT scorecard")?;
        assert_eq!(sc2.critics_pct, None);
        assert_eq!(sc2.critics_certified, None);
        assert_eq!(sc2.audience_pct, Some(92));
        assert_eq!(sc2.audience_certified, Some(false));
        assert_eq!(sc2.release_year, Some(1999));

        // Metacritic JSON-LD
        let mc_html = r#"<html><head><script type="application/ld+json">{"datePublished":"2024-03-01","aggregateRating":{"name":"Metascore","ratingValue":79}}</script></head></html>"#;
        assert_eq!(parse_metacritic_json_ld(mc_html, Some(2024)), Some(79));
        assert_eq!(parse_metacritic_json_ld(mc_html, Some(1984)), None);

        // Title slugification
        assert_eq!(slugify_title("Dune: Part Two", '_').as_deref(), Some("dune_part_two"));
        assert_eq!(slugify_title("Dune: Part Two", '-').as_deref(), Some("dune-part-two"));
        assert_eq!(slugify_title("One Piece", '_').as_deref(), Some("one_piece"));
        assert_eq!(slugify_title("Fast & Furious", '_').as_deref(), Some("fast_and_furious"));
        Ok(())
    }
}
