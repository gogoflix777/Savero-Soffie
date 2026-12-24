//! Pure Rust SRT & WebVTT subtitle parser, O(log N) cue lookup,
//! and Intro-Offset / Auto-Calibration timing sync engine.

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CinemaSubtitleCue {
    pub start: f64,
    pub end: f64,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CinemaExternalSubtitleTrack {
    pub id: String,
    pub language_code: String,
    pub label: String,
    pub url: String,
}

/// Parses both `.srt` and `.vtt` subtitle text into clean, time-sorted cues.
#[must_use]
pub fn parse_subtitles(raw: &str) -> Vec<CinemaSubtitleCue> {
    let normalized = raw
        .trim_start_matches('\u{feff}')
        .replace("\r\n", "\n")
        .replace('\r', "\n");
    let mut cues = Vec::new();
    let lines: Vec<&str> = normalized.lines().collect();
    let mut i = 0;

    while i < lines.len() {
        let line = lines[i].trim();
        if let Some((start, end)) = parse_time_range(line) {
            i += 1;
            let mut body_lines = Vec::new();
            while i < lines.len() && !lines[i].trim().is_empty() {
                let cleaned = strip_html_tags(lines[i].trim());
                if !cleaned.is_empty() {
                    body_lines.push(cleaned);
                }
                i += 1;
            }
            if !body_lines.is_empty() && end > start {
                cues.push(CinemaSubtitleCue {
                    start,
                    end,
                    text: body_lines.join("\n"),
                });
            }
        } else {
            i += 1;
        }
    }

    cues.sort_by(|a, b| a.start.total_cmp(&b.start));
    cues
}

/// Finds the currently active subtitle text at `time_sec` (O(log N) binary search).
#[must_use]
pub fn active_cue_at(cues: &[CinemaSubtitleCue], time_sec: f64) -> Option<&str> {
    active_cue_at_with_offset(cues, time_sec, 0.0)
}

/// Finds the currently active subtitle text at `time_sec + offset_sec`.
/// Positive `offset_sec` shifts subtitles EARLIER (compensates when provider stripped a Netflix intro);
/// Negative `offset_sec` shifts subtitles LATER (compensates when provider added a Netflix/studio intro!).
#[must_use]
pub fn active_cue_at_with_offset(
    cues: &[CinemaSubtitleCue],
    video_time_sec: f64,
    offset_sec: f64,
) -> Option<&str> {
    let effective = video_time_sec + offset_sec;
    if cues.is_empty() || effective < 0.0 {
        return None;
    }
    let idx = cues.partition_point(|c| c.start <= effective);
    if idx == 0 {
        return None;
    }
    let candidate = &cues[idx - 1];
    if effective >= candidate.start && effective <= candidate.end {
        Some(candidate.text.as_str())
    } else {
        None
    }
}

/// Detects likely studio/Netflix intro prepended or stripped delta (in seconds).
///
/// Many providers serve an encode WITH a 4s-12s Netflix/HBO bumper while OpenSubtitles
/// was timed to a WEB-DL without the bumper (or vice versa). Comparing the actual `<video>`
/// duration against TMDB's canonical runtime or subtitle span detects clean 3.5s..14s shifts.
#[must_use]
pub fn estimate_intro_offset_sec(
    cues: &[CinemaSubtitleCue],
    video_duration_sec: f64,
    tmdb_runtime_minutes: Option<i32>,
) -> Option<f64> {
    if cues.len() < 10 || !video_duration_sec.is_finite() || video_duration_sec < 300.0 {
        return None;
    }
    if let Some(rt_min) = tmdb_runtime_minutes
        && rt_min >= 15
    {
        let expected_sec = f64::from(rt_min) * 60.0;
        let delta = video_duration_sec - expected_sec;
        // Classic studio bumper prepended (+4s to +12s) -> delay subtitle by -delta
        if (3.5..=12.5).contains(&delta) {
            return Some(-(delta * 2.0).round() / 2.0);
        }
        // Classic intro trimmed (-4s to -10s) -> advance subtitle by +|delta|
        if (-10.0..=-3.5).contains(&delta) {
            return Some(((-delta) * 2.0).round() / 2.0);
        }
    }
    None
}

/// Computes the exact `offset_sec` to align the nearest subtitle dialogue line onto `video_time_sec`.
/// Used by the 1-click **"Pas-kan ke Dialog Ini"** button when the user hears a line!
#[must_use]
pub fn snap_offset_to_nearest_cue(
    cues: &[CinemaSubtitleCue],
    video_time_sec: f64,
    current_offset_sec: f64,
) -> Option<f64> {
    if cues.is_empty() || video_time_sec < 0.0 {
        return None;
    }
    let probe = video_time_sec + current_offset_sec;
    let idx = cues.partition_point(|c| c.start <= probe);
    let mut best_cue: Option<&CinemaSubtitleCue> = None;
    let mut best_dist = 20.0_f64;

    for cand_idx in [idx.saturating_sub(1), idx, idx.saturating_add(1)] {
        if let Some(cue) = cues.get(cand_idx) {
            let dist = (cue.start - probe).abs();
            if dist < best_dist {
                best_dist = dist;
                best_cue = Some(cue);
            }
        }
    }

    best_cue.map(|cue| {
        let raw = cue.start - video_time_sec;
        (raw * 4.0).round() / 4.0
    })
}

fn parse_time_range(line: &str) -> Option<(f64, f64)> {
    let (left, right_raw) = line.split_once("-->")?;
    let right = right_raw.split_whitespace().next()?;
    let start = parse_timestamp(left.trim())?;
    let end = parse_timestamp(right.trim())?;
    Some((start, end))
}

fn parse_timestamp(ts: &str) -> Option<f64> {
    let clean = ts.trim().replace(',', ".");
    let parts: Vec<&str> = clean.split(':').collect();
    match parts.as_slice() {
        [h, m, s] => {
            let hh: f64 = h.parse().ok()?;
            let mm: f64 = m.parse().ok()?;
            let ss: f64 = s.parse().ok()?;
            Some(hh * 3600.0 + mm * 60.0 + ss)
        }
        [m, s] => {
            let mm: f64 = m.parse().ok()?;
            let ss: f64 = s.parse().ok()?;
            Some(mm * 60.0 + ss)
        }
        _ => None,
    }
}

fn strip_html_tags(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut in_tag = false;
    let mut in_brace = false;
    for ch in input.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            '{' => in_brace = true,
            '}' => in_brace = false,
            _ if !in_tag && !in_brace => out.push(ch),
            _ => {}
        }
    }
    out.trim().to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_srt_and_resolves_active_cue_with_intro_offset() {
        let srt = "\u{feff}1\n00:00:10,000 --> 00:00:14,000\n<i>Halo</i> Savero!\n\n2\n00:00:16,000 --> 00:00:19,500\n{\\an8}Nonton bareng yuk.\n";
        let cues = parse_subtitles(srt);
        assert_eq!(cues.len(), 2);
        assert_eq!(active_cue_at(&cues, 11.0), Some("Halo Savero!"));
        // Netflix 4s intro prepended -> dialogue occurs at video t=15s -> offset = -4.0s
        assert_eq!(
            active_cue_at_with_offset(&cues, 15.0, -4.0),
            Some("Halo Savero!")
        );
        assert_eq!(active_cue_at(&cues, 17.0), Some("Nonton bareng yuk."));
    }

    #[test]
    fn estimates_intro_offset_and_snaps_dialogue() {
        let cues: Vec<CinemaSubtitleCue> = (0..12)
            .map(|i| CinemaSubtitleCue {
                start: f64::from(i) * 10.0 + 10.0,
                end: f64::from(i) * 10.0 + 13.0,
                text: format!("Line {i}"),
            })
            .collect();
        // 45 min episode (2700s) + 5.5s Netflix Tudum intro -> suggests -5.5s offset
        let est = estimate_intro_offset_sec(&cues, 2705.5, Some(45));
        assert_eq!(est, Some(-5.5));

        // User hears cue at 10.0s when video is at 14.25s -> snaps offset to -4.25s
        let snapped = snap_offset_to_nearest_cue(&cues, 14.25, 0.0);
        assert_eq!(snapped, Some(-4.25));
    }
}
