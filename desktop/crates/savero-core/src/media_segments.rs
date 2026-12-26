//! 4-Layer Accurate Skip Intro / Recap / Credits / Preview Engine.
//!
//! Priority order (never guesses static arbitrary cutoffs):
//! 1. **TheIntroDB v4** (`api.theintrodb.org/v4/media?tmdb_id=...`) — exact ms timestamps
//!    for TV shows, K-Dramas, Anime, and Movies (`recap`, `intro`, `credits`, `preview`).
//! 2. **AniSkip v2** (`api.aniskip.com/v2/skip-times/{mal_id}/{ep}`) — anime OP/ED/Recap fallback.
//! 3. **Subtitle Dialogue-End Heuristic** — detects real end-credits onset when the last spoken
//!    subtitle cue ends cleanly in `[82%, 98.5%]` of duration (ignoring `[music]`/translator tags).
//! 4. **Exact Stream-End Safe Fallback** — triggers only at `duration - 3s`, never cutting story.

use crate::subtitles::CinemaSubtitleCue;
use serde::{Deserialize, Serialize};
use serde_json::Value;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum MediaSegmentKind {
    Recap,
    Intro,
    Credits,
    Preview,
}

impl MediaSegmentKind {
    #[must_use]
    pub const fn skip_button_label(self) -> &'static str {
        match self {
            Self::Recap => "Lewati Rekap",
            Self::Intro => "Lewati Intro",
            Self::Credits => "Lewati Credits",
            Self::Preview => "Lewati Cuplikan",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
pub enum SkipSegmentSource {
    TheIntroDb,
    AniSkip,
    SubtitleDialogueEnd,
    StreamEnd,
    #[default]
    None,
}

impl SkipSegmentSource {
    #[must_use]
    pub const fn short_label(self) -> &'static str {
        match self {
            Self::TheIntroDb => "TheIntroDB",
            Self::AniSkip => "AniSkip",
            Self::SubtitleDialogueEnd => "Deteksi Dialog",
            Self::StreamEnd => "Akhir Video",
            Self::None => "",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct MediaSegment {
    pub start_sec: f64,
    /// `None` means the segment runs through the very end of the episode/movie.
    pub end_sec: Option<f64>,
}

#[derive(Debug, Clone, PartialEq, Default, Serialize, Deserialize)]
pub struct MediaSkipSegments {
    pub source: SkipSegmentSource,
    #[serde(default)]
    pub recap: Vec<MediaSegment>,
    #[serde(default)]
    pub intro: Vec<MediaSegment>,
    #[serde(default)]
    pub credits: Vec<MediaSegment>,
    #[serde(default)]
    pub preview: Vec<MediaSegment>,
}

#[derive(Debug, Clone, PartialEq)]
pub struct ActiveSkipPrompt {
    pub kind: MediaSegmentKind,
    pub label: &'static str,
    pub target_sec: f64,
    pub remaining_sec: f64,
}

impl MediaSkipSegments {
    #[must_use]
    pub fn is_empty(&self) -> bool {
        self.recap.is_empty()
            && self.intro.is_empty()
            && self.credits.is_empty()
            && self.preview.is_empty()
    }

    /// Returns the active Skip button prompt (`Lewati Rekap` / `Lewati Intro` / `Lewati Cuplikan`)
    /// at the current video playback position, compensating for verified audio-sync offset.
    #[must_use]
    pub fn active_skip_prompt(
        &self,
        current_sec: f64,
        duration_sec: f64,
        sub_offset_sec: f64,
    ) -> Option<ActiveSkipPrompt> {
        if !current_sec.is_finite() || current_sec < 0.0 {
            return None;
        }
        let shift = sanitize_offset(sub_offset_sec);

        for (kind, list) in [
            (MediaSegmentKind::Recap, &self.recap),
            (MediaSegmentKind::Intro, &self.intro),
            (MediaSegmentKind::Preview, &self.preview),
        ] {
            for seg in list {
                let start = (seg.start_sec - shift).max(0.0);
                let end = match seg.end_sec {
                    Some(e) => (e - shift).max(start),
                    None if duration_sec > start + 2.0 => duration_sec,
                    None => continue,
                };
                if end - start < 4.0 {
                    continue;
                }
                // Appear slightly before / during segment; hide once < 2.2s remain
                if current_sec >= (start - 0.5).max(0.0) && current_sec < end - 2.2 {
                    let target = if duration_sec > 0.0 {
                        end.min((duration_sec - 1.0).max(0.0))
                    } else {
                        end
                    };
                    return Some(ActiveSkipPrompt {
                        kind,
                        label: kind.skip_button_label(),
                        target_sec: target,
                        remaining_sec: (end - current_sec).max(0.0),
                    });
                }
            }
        }
        None
    }

    /// Resolves the exact video playback timestamp where end-credits begin for Netflix Post-Play
    /// Auto-Next. Never mis-triggers on opening credits (e.g. Stranger Things S1E2 has two
    /// `credits` entries: opening credits at 04:35 and terminal end credits at 53:13).
    #[must_use]
    pub fn effective_credits_start_sec(
        &self,
        duration_sec: f64,
        sub_offset_sec: f64,
        sub_cues: &[CinemaSubtitleCue],
    ) -> Option<(f64, SkipSegmentSource)> {
        let shift = sanitize_offset(sub_offset_sec);

        // Layer 1 & 2: Verified API end-credits segment (TheIntroDB / AniSkip)
        if !self.credits.is_empty() {
            let mut best: Option<f64> = None;
            for seg in &self.credits {
                let adj_start = (seg.start_sec - shift).max(0.0);
                let is_terminal = seg.end_sec.is_none()
                    || (duration_sec > 60.0 && adj_start >= duration_sec * 0.55)
                    || (duration_sec <= 60.0 && adj_start >= 300.0);
                if !is_terminal {
                    continue;
                }
                if duration_sec > 60.0 && adj_start >= duration_sec - 1.5 {
                    continue;
                }
                best = Some(best.map_or(adj_start, |prev| prev.max(adj_start)));
            }
            if let Some(start) = best {
                return Some((start, self.source));
            }
        }

        // Layer 3: Subtitle dialogue-end heuristic (when APIs returned 404 for brand-new episodes)
        if let Some(sub_credits_start) =
            infer_credits_start_from_subtitles(sub_cues, duration_sec, shift)
        {
            return Some((sub_credits_start, SkipSegmentSource::SubtitleDialogueEnd));
        }

        // Layer 4: Exact stream-end safe fallback (never cuts off actual scenes)
        if duration_sec.is_finite() && duration_sec >= 60.0 {
            return Some(((duration_sec - 3.0).max(0.0), SkipSegmentSource::StreamEnd));
        }

        None
    }
}

/// Parses TheIntroDB v4 (`api.theintrodb.org/v4/media`) JSON response.
/// Handles `start_ms: null` as `0.0`, `end_ms: null` as open-ended (`None`), and filters out
/// placeholder `0..0` segments.
#[must_use]
pub fn parse_theintrodb_json(json: &Value) -> MediaSkipSegments {
    let parse_arr = |key: &str| -> Vec<MediaSegment> {
        json.get(key)
            .and_then(Value::as_array)
            .map(|arr| {
                arr.iter()
                    .filter_map(|entry| {
                        let start_sec = entry
                            .get("start_ms")
                            .and_then(Value::as_f64)
                            .map_or(0.0, |ms| (ms / 1000.0).max(0.0));
                        let end_sec = entry
                            .get("end_ms")
                            .and_then(Value::as_f64)
                            .map(|ms| (ms / 1000.0).max(0.0));
                        // Filter degenerate placeholder rows like `{"start_ms":0,"end_ms":0}`
                        if let Some(end) = end_sec
                            && end <= start_sec + 1.0
                        {
                            return None;
                        }
                        Some(MediaSegment { start_sec, end_sec })
                    })
                    .collect()
            })
            .unwrap_or_default()
    };

    let recap = parse_arr("recap");
    let intro = parse_arr("intro");
    let credits = parse_arr("credits");
    let preview = parse_arr("preview");
    let has_any =
        !recap.is_empty() || !intro.is_empty() || !credits.is_empty() || !preview.is_empty();

    MediaSkipSegments {
        source: if has_any {
            SkipSegmentSource::TheIntroDb
        } else {
            SkipSegmentSource::None
        },
        recap,
        intro,
        credits,
        preview,
    }
}

/// Parses AniSkip v2 (`api.aniskip.com/v2/skip-times/{mal_id}/{ep}`) JSON response.
#[must_use]
pub fn parse_aniskip_json(json: &Value) -> MediaSkipSegments {
    let mut out = MediaSkipSegments::default();
    let Some(results) = json.get("results").and_then(Value::as_array) else {
        return out;
    };

    for entry in results {
        let Some(kind_str) = entry.get("skipType").and_then(Value::as_str) else {
            continue;
        };
        let Some(interval) = entry.get("interval") else {
            continue;
        };
        let Some(start) = interval.get("startTime").and_then(Value::as_f64) else {
            continue;
        };
        let end = interval.get("endTime").and_then(Value::as_f64);
        if let Some(e) = end
            && e <= start + 1.0
        {
            continue;
        }
        let seg = MediaSegment {
            start_sec: start.max(0.0),
            end_sec: end.map(|e| e.max(0.0)),
        };
        match kind_str {
            "op" | "mixed-op" => out.intro.push(seg),
            "ed" | "mixed-ed" => out.credits.push(seg),
            "recap" => out.recap.push(seg),
            _ => {}
        }
    }

    if !out.is_empty() {
        out.source = SkipSegmentSource::AniSkip;
    }
    out
}

/// Infers end-credits onset from the final spoken dialogue cue in subtitles when API databases
/// have no entry yet. Only activates when there is a clean silent/non-dialogue tail of 15s–260s
/// inside `[82%, 98.5%]` of the video duration, adding a 6-second breathing cushion after dialogue.
#[must_use]
pub fn infer_credits_start_from_subtitles(
    cues: &[CinemaSubtitleCue],
    duration_sec: f64,
    sub_offset_sec: f64,
) -> Option<f64> {
    if cues.len() < 15 || !duration_sec.is_finite() || duration_sec < 180.0 {
        return None;
    }
    let shift = sanitize_offset(sub_offset_sec);

    for cue in cues.iter().rev() {
        if is_non_dialogue_tail_cue(&cue.text) {
            continue;
        }
        let end_video_sec = cue.end - shift;
        let tail = duration_sec - end_video_sec;
        let frac = end_video_sec / duration_sec;
        if (0.82..=0.985).contains(&frac) && (15.0..=260.0).contains(&tail) {
            let trigger = (end_video_sec + 6.0).min(duration_sec - 4.0);
            if trigger > duration_sec * 0.75 {
                return Some(trigger);
            }
        }
        // Only inspect the true final spoken line; stop immediately once found
        break;
    }
    None
}

fn is_non_dialogue_tail_cue(raw: &str) -> bool {
    let lower = raw.trim().to_ascii_lowercase();
    if lower.is_empty() {
        return true;
    }
    if lower.contains('♪')
        || lower.contains("♫")
        || lower.contains("opensubtitles")
        || lower.contains("subtitles by")
        || lower.contains("synced by")
        || lower.contains("translated by")
        || lower.contains("terjemahan")
        || lower.contains("diterjemahkan")
        || lower.contains("http://")
        || lower.contains("https://")
        || lower.contains("www.")
    {
        return true;
    }
    let stripped =
        lower.trim_matches(|c: char| matches!(c, '[' | ']' | '(' | ')' | '-' | ' ' | '\n' | '\r'));
    stripped.is_empty()
        || stripped.contains("music")
        || stripped.contains("musik")
        || stripped.contains("theme song")
        || stripped.contains("ending")
        || stripped.contains("credits")
        || stripped.contains("lagu")
}

fn sanitize_offset(raw: f64) -> f64 {
    if raw.is_finite() {
        raw.clamp(-15.0, 15.0)
    } else {
        0.0
    }
}

#[cfg(test)]
#[allow(clippy::expect_used)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn stranger_things_s1e2_ignores_opening_credits_and_picks_terminal_end_credits() {
        // Exact live payload observed from api.theintrodb.org/v4/media?tmdb_id=66732&season=1&episode=2
        let payload = json!({
            "tvdb_id": 305288,
            "type": "tv",
            "season": 1,
            "episode": 2,
            "intro": [{"start_ms": 274689, "end_ms": 324123}],
            "recap": [{"start_ms": 0, "end_ms": 0}],
            "credits": [
                {"start_ms": 275985, "end_ms": 324887},
                {"start_ms": 3193450, "end_ms": null}
            ]
        });
        let segs = parse_theintrodb_json(&payload);
        assert_eq!(segs.source, SkipSegmentSource::TheIntroDb);
        assert!(
            segs.recap.is_empty(),
            "0..0 recap placeholder must be ignored"
        );
        assert_eq!(segs.intro.len(), 1);

        // Active skip intro prompt fires at 280s -> jumps to 324.123s
        let prompt = segs
            .active_skip_prompt(280.0, 3360.0, 0.0)
            .expect("intro prompt active");
        assert_eq!(prompt.kind, MediaSegmentKind::Intro);
        assert_eq!(prompt.label, "Lewati Intro");
        assert!((prompt.target_sec - 324.123).abs() < 0.01);

        // End credits MUST pick 3193.45s, NEVER opening credits at 275.985s!
        let (cred_sec, src) = segs
            .effective_credits_start_sec(3360.0, 0.0, &[])
            .expect("credits found");
        assert_eq!(src, SkipSegmentSource::TheIntroDb);
        assert!((cred_sec - 3193.45).abs() < 0.05);
    }

    #[test]
    fn the_boys_null_start_ms_and_offset_compensation() {
        // Exact live payload from api.theintrodb.org/v4/media?tmdb_id=76479&season=1&episode=2
        let payload = json!({
            "intro": [{"start_ms": null, "end_ms": 14733}],
            "credits": [{"start_ms": 3425975, "end_ms": null}]
        });
        let segs = parse_theintrodb_json(&payload);
        // If provider added a +4.0s bumper, sub_offset is -4.0 -> video time shifts +4.0s
        let prompt = segs
            .active_skip_prompt(5.0, 3600.0, -4.0)
            .expect("intro with bumper compensation");
        assert!((prompt.target_sec - 18.733).abs() < 0.01);

        let (cred_sec, _) = segs
            .effective_credits_start_sec(3600.0, -4.0, &[])
            .expect("credits compensated");
        assert!((cred_sec - 3429.975).abs() < 0.05);
    }

    #[test]
    fn aniskip_parses_op_and_ed_accurately() {
        let payload = json!({
            "found": true,
            "results": [
                {"interval": {"startTime": 3.221, "endTime": 93.221}, "skipType": "op"},
                {"interval": {"startTime": 1378.647, "endTime": 1470.0}, "skipType": "ed"}
            ]
        });
        let segs = parse_aniskip_json(&payload);
        assert_eq!(segs.source, SkipSegmentSource::AniSkip);
        let prompt = segs
            .active_skip_prompt(12.0, 1470.0, 0.0)
            .expect("anime OP prompt");
        assert_eq!(prompt.kind, MediaSegmentKind::Intro);
        let (cred_sec, src) = segs
            .effective_credits_start_sec(1470.0, 0.0, &[])
            .expect("anime ED credits");
        assert_eq!(src, SkipSegmentSource::AniSkip);
        assert!((cred_sec - 1378.647).abs() < 0.01);
    }

    #[test]
    fn subtitle_dialogue_end_fallback_skips_music_and_translator_tags() {
        let mut cues = Vec::new();
        for i in 0..20 {
            let t = 60.0 + f64::from(i) * 120.0;
            cues.push(CinemaSubtitleCue {
                start: t,
                end: t + 3.0,
                text: format!("Dialog episode baris {i}"),
            });
        }
        // Final real dialogue at 2520s in a 2700s (45m) episode -> 180s credits tail
        cues.push(CinemaSubtitleCue {
            start: 2515.0,
            end: 2520.0,
            text: "Sampai jumpa besok pagi.".into(),
        });
        cues.push(CinemaSubtitleCue {
            start: 2530.0,
            end: 2545.0,
            text: "♪ Ending theme music ♪".into(),
        });
        cues.push(CinemaSubtitleCue {
            start: 2685.0,
            end: 2690.0,
            text: "Subtitles by OpenSubtitles.org".into(),
        });

        let empty = MediaSkipSegments::default();
        let (cred_sec, src) = empty
            .effective_credits_start_sec(2700.0, 0.0, &cues)
            .expect("subtitle dialogue end fallback");
        assert_eq!(src, SkipSegmentSource::SubtitleDialogueEnd);
        assert!((cred_sec - 2526.0).abs() < 0.01);
    }

    #[test]
    fn empty_segments_without_subs_falls_back_to_stream_end_only() {
        let empty = MediaSkipSegments::default();
        let (cred_sec, src) = empty
            .effective_credits_start_sec(2700.0, 0.0, &[])
            .expect("stream end fallback");
        assert_eq!(src, SkipSegmentSource::StreamEnd);
        assert!((cred_sec - 2697.0).abs() < 0.01);
    }
}
