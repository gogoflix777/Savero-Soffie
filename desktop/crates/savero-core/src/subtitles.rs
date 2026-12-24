//! Pure Rust SRT & WebVTT subtitle parser + fast active-cue lookup.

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
    let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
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
    if cues.is_empty() || time_sec < 0.0 {
        return None;
    }
    let idx = cues.partition_point(|c| c.start <= time_sec);
    if idx == 0 {
        return None;
    }
    let candidate = &cues[idx - 1];
    if time_sec >= candidate.start && time_sec <= candidate.end {
        Some(candidate.text.as_str())
    } else {
        None
    }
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
    for ch in input.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(ch),
            _ => {}
        }
    }
    out.trim().to_owned()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_srt_and_resolves_active_cue() {
        let srt = "1\n00:00:01,500 --> 00:00:04,000\n<i>Halo</i> Savero!\n\n2\n00:00:05,000 --> 00:00:08,250\nNonton bareng yuk.\n";
        let cues = parse_subtitles(srt);
        assert_eq!(cues.len(), 2);
        assert_eq!(active_cue_at(&cues, 2.0), Some("Halo Savero!"));
        assert_eq!(active_cue_at(&cues, 4.5), None);
        assert_eq!(active_cue_at(&cues, 6.0), Some("Nonton bareng yuk."));
    }
}
