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
            Self::TheIntroDb | Self::AniSkip | Self::SubtitleDialogueEnd | Self::StreamEnd | Self::None => "",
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
    /// Mid-episode commercial break / anime eyecatch transition intervals (e.g. Anime-Skip `Transition`),
    /// used by automatic multi-segment subtitle sync to locate exact A-Part / B-Part split points.
    #[serde(default)]
    pub transitions: Vec<MediaSegment>,
    /// Distinguishes legacy cached entries (saved before Anime-Skip transition lookup existed)
    /// from episodes already checked against Anime-Skip (even when 0 transitions exist).
    #[serde(default)]
    pub transitions_checked: bool,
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
    /// `credits` entries: opening credits at 04:35 and terminal end credits at 53:13) and NEVER
    /// mis-triggers on Segment 1 credits inside a paired 2-in-1 episode (e.g. Gumball 11m credits
    /// inside a 23m dual-segment stream).
    #[must_use]
    pub fn effective_credits_start_sec(
        &self,
        duration_sec: f64,
        sub_offset_sec: f64,
        sub_cues: &[CinemaSubtitleCue],
    ) -> Option<(f64, SkipSegmentSource)> {
        self.effective_credits_start_sec_with_floor(duration_sec, sub_offset_sec, sub_cues, None)
    }

    /// Same as [`Self::effective_credits_start_sec`], with an optional `min_credits_sec` floor
    /// (used for paired 2-in-1 episodes where end-credits MUST fall inside Segment 2's ending,
    /// e.g. `split_sec + (duration_sec - split_sec) * 0.78`, never Segment 1's midpoint!).
    #[must_use]
    pub fn effective_credits_start_sec_with_floor(
        &self,
        duration_sec: f64,
        sub_offset_sec: f64,
        sub_cues: &[CinemaSubtitleCue],
        min_credits_sec: Option<f64>,
    ) -> Option<(f64, SkipSegmentSource)> {
        let shift = sanitize_offset(sub_offset_sec);

        // Strict terminal floor: NEVER let `end_sec: None` bypass the minimum duration ratio!
        // A 23-min paired cartoon stream queried against a single 11-min TheIntroDB entry
        // returns `{ start_ms: 660000, end_ms: null }` (~47% of runtime), which MUST be rejected.
        let default_floor = if duration_sec > 300.0 {
            duration_sec * 0.78
        } else if duration_sec > 60.0 {
            duration_sec * 0.62
        } else {
            300.0
        };
        let floor_sec = min_credits_sec
            .filter(|v| v.is_finite() && *v > 0.0)
            .map_or(default_floor, |explicit| default_floor.max(explicit));

        // Layer 1 & 2: Verified API end-credits segment (TheIntroDB / AniSkip)
        if !self.credits.is_empty() {
            let mut best: Option<f64> = None;
            for seg in &self.credits {
                let adj_start = (seg.start_sec - shift).max(0.0);
                let is_terminal = adj_start >= floor_sec
                    && (seg.end_sec.is_none()
                        || duration_sec <= 60.0
                        || seg
                            .end_sec
                            .is_some_and(|e| (e - shift) >= duration_sec - 45.0));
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

        // Layer 3: Subtitle dialogue-end heuristic (when APIs returned 404 or single-segment data)
        if let Some(sub_credits_start) =
            infer_credits_start_from_subtitles(sub_cues, duration_sec, shift)
            && sub_credits_start >= floor_sec
        {
            return Some((sub_credits_start, SkipSegmentSource::SubtitleDialogueEnd));
        }

        // Layer 4: Exact stream-end safe fallback (never cuts off actual scenes or Segment 2)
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
        transitions: Vec::new(),
        transitions_checked: false,
    }
}

/// Parses Anime-Skip GraphQL (`api.anime-skip.com/graphql`) `searchShows` JSON response
/// to extract exact mid-episode `Transition` (eyecatch / commercial bumper) intervals for `(season, episode)`.
#[must_use]
pub fn parse_animeskip_transitions(
    json: &Value,
    target_title: &str,
    season: i32,
    episode: i32,
) -> Vec<MediaSegment> {
    let Some(shows) = json
        .pointer("/data/searchShows")
        .and_then(Value::as_array)
    else {
        return Vec::new();
    };
    if shows.is_empty() {
        return Vec::new();
    }

    let norm_title = |s: &str| -> String {
        s.to_ascii_lowercase()
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .collect()
    };
    let want_norm = norm_title(target_title);

    // Prefer exact normalized title match; fall back to first returned show
    let picked_show = shows
        .iter()
        .find(|sh| {
            sh.get("name")
                .and_then(Value::as_str)
                .is_some_and(|n| !want_norm.is_empty() && norm_title(n) == want_norm)
        })
        .or_else(|| {
            shows.iter().find(|sh| {
                sh.get("name")
                    .and_then(Value::as_str)
                    .is_some_and(|n| {
                        let nn = norm_title(n);
                        !want_norm.is_empty() && (nn.contains(&want_norm) || want_norm.contains(&nn))
                    })
            })
        })
        .or_else(|| shows.first());

    let Some(show) = picked_show else {
        return Vec::new();
    };
    let Some(episodes) = show.get("episodes").and_then(Value::as_array) else {
        return Vec::new();
    };

    let want_season = season.max(1).to_string();
    let want_ep = episode.max(1).to_string();

    let ep_obj = episodes
        .iter()
        .find(|e| {
            e.get("season").and_then(Value::as_str) == Some(want_season.as_str())
                && e.get("number").and_then(Value::as_str) == Some(want_ep.as_str())
        })
        .or_else(|| {
            episodes.iter().find(|e| {
                e.get("absoluteNumber").and_then(Value::as_str) == Some(want_ep.as_str())
            })
        });

    let Some(ep) = ep_obj else {
        return Vec::new();
    };
    let Some(raw_ts) = ep.get("timestamps").and_then(Value::as_array) else {
        return Vec::new();
    };

    let mut ordered: Vec<(f64, String)> = raw_ts
        .iter()
        .filter_map(|t| {
            let at = t.get("at").and_then(Value::as_f64)?;
            if !at.is_finite() || at < 0.0 {
                return None;
            }
            let kind = t
                .pointer("/type/name")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_ascii_lowercase();
            Some((at, kind))
        })
        .collect();
    ordered.sort_by(|a, b| a.0.total_cmp(&b.0));

    let mut transitions = Vec::new();
    for i in 0..ordered.len() {
        let (start, ref kind) = ordered[i];
        if kind != "transition" || start < 120.0 {
            continue;
        }
        let next_at = ordered.get(i + 1).map(|(t, _)| *t);
        if let Some(end) = next_at {
            let dur = end - start;
            if (1.5..=60.0).contains(&dur) {
                transitions.push(MediaSegment {
                    start_sec: start,
                    end_sec: Some(end),
                });
            }
        }
    }
    transitions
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

    #[test]
    fn gumball_paired_episode_never_triggers_autonext_at_segment_one_end() {
        // Real Gumball 2-in-1 stream (23:27 = 1407s) where TheIntroDB returns single 11-min
        // Segment 1 credits `{ start_ms: 660000, end_ms: null }` (~46.9% of runtime).
        let payload = json!({
            "intro": [{"start_ms": 0, "end_ms": 18000}],
            "credits": [{"start_ms": 660000, "end_ms": null}]
        });
        let segs = parse_theintrodb_json(&payload);

        // Even WITHOUT an explicit floor, 660s is < 78% of 1407s -> MUST reject & fall back to stream end!
        let (cred_default, src_default) = segs
            .effective_credits_start_sec(1407.0, 0.0, &[])
            .expect("fallback to stream end");
        assert_eq!(src_default, SkipSegmentSource::StreamEnd);
        assert!(
            cred_default > 1400.0,
            "must never trigger at Segment 1 end (660s), got {cred_default}"
        );

        // With explicit paired Segment 2 floor (split=703.5s -> floor = 703.5 + 703.5*0.78 = 1252.23s)
        // AND stitched Segment 2 subtitle cues ending at 1365s -> triggers cleanly at Segment 2's end!
        let mut cues = Vec::new();
        for i in 0..24 {
            let t = 20.0 + f64::from(i) * 55.0;
            cues.push(CinemaSubtitleCue {
                start: t,
                end: t + 3.0,
                text: format!("Gumball line {i}"),
            });
        }
        cues.push(CinemaSubtitleCue {
            start: 1360.0,
            end: 1365.0,
            text: "Ayo pulang, Darwin!".into(),
        });

        let seg2_floor = 703.5 + (1407.0 - 703.5) * 0.78;
        let (cred_paired, src_paired) = segs
            .effective_credits_start_sec_with_floor(1407.0, 0.0, &cues, Some(seg2_floor))
            .expect("triggers at Segment 2 end");
        assert_eq!(src_paired, SkipSegmentSource::SubtitleDialogueEnd);
        assert!(
            (cred_paired - 1371.0).abs() < 0.01,
            "expected Segment 2 credits at 1371s, got {cred_paired}"
        );
    }

    #[test]
    fn paired_floor_rejects_early_theintrodb_credits_inside_segment_two_middle() {
        // Even if an API returned credits at 80% of total (1125s = middle of Segment 2),
        // the paired Segment 2 floor (~89% = 1252s) strictly protects Segment 2!
        let payload = json!({
            "credits": [{"start_ms": 1125000, "end_ms": null}]
        });
        let segs = parse_theintrodb_json(&payload);
        let seg2_floor = 703.5 + (1407.0 - 703.5) * 0.78;
        let (cred, src) = segs
            .effective_credits_start_sec_with_floor(1407.0, 0.0, &[], Some(seg2_floor))
            .expect("safe stream end");
        assert_eq!(src, SkipSegmentSource::StreamEnd);
        assert!((cred - 1404.0).abs() < 0.01);
    }

    #[test]
    fn animeskip_parses_jujutsu_kaisen_eyecatch_transition() {
        let payload = json!({
            "data": {
                "searchShows": [
                    {
                        "id": "show-jjk",
                        "name": "JUJUTSU KAISEN",
                        "episodes": [
                            {
                                "season": "1",
                                "number": "3",
                                "name": "Girl of Steel",
                                "timestamps": [
                                    {"at": 0.0, "type": {"name": "Recap"}},
                                    {"at": 192.02, "type": {"name": "Intro"}},
                                    {"at": 670.01, "type": {"name": "Transition"}},
                                    {"at": 680.09, "type": {"name": "Canon"}},
                                    {"at": 1275.05, "type": {"name": "Credits"}}
                                ]
                            }
                        ]
                    }
                ]
            }
        });
        let trs = parse_animeskip_transitions(&payload, "Jujutsu Kaisen", 1, 3);
        assert_eq!(trs.len(), 1);
        assert!((trs[0].start_sec - 670.01).abs() < 0.01);
        assert!((trs[0].end_sec.unwrap_or(0.0) - 680.09).abs() < 0.01);
    }
}
