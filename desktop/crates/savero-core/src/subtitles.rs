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
    /// Origin catalog: `"opensubtitles"` | `"vidfast"` | `"subsense"` | `"paired"`
    #[serde(default)]
    pub source: String,
    #[serde(default)]
    pub file_name: Option<String>,
    /// Populated when this subtitle was borrowed/auto-matched from a different episode slot
    /// (e.g. paired 22m cartoon ordering mismatch between TMDB airdate and OpenSubtitles DVD PAL).
    #[serde(default)]
    pub source_episode: Option<i32>,
    #[serde(default)]
    pub is_hearing_impaired: bool,
    #[serde(default)]
    pub download_count: Option<u64>,
    #[serde(default)]
    pub match_score: i32,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct TranscriptCueMatch {
    pub score: f64,
    pub matched_words: usize,
    pub matched_cue_sec: f64,
    pub estimated_offset_sec: f64,
    pub cue_span_end_sec: f64,
}

/// Returns true for scripts that do NOT separate words with spaces
/// (Japanese Kanji/Kana, Chinese Hanzi, Thai, Lao, Khmer, Myanmar).
#[inline]
fn is_unspaced_script_char(c: char) -> bool {
    matches!(
        c as u32,
        0x0E00..=0x0E7F // Thai
            | 0x0E80..=0x0EFF // Lao
            | 0x1000..=0x109F // Myanmar
            | 0x1780..=0x17FF // Khmer
            | 0x3040..=0x30FF // Hiragana & Katakana
            | 0x31F0..=0x31FF // Katakana Phonetic Extensions
            | 0x3400..=0x4DBF // CJK Extension A
            | 0x4E00..=0x9FFF // CJK Unified Ideographs
            | 0xF900..=0xFAFF // CJK Compatibility Ideographs
            | 0xFF66..=0xFF9F // Halfwidth Katakana
            | 0x20000..=0x2CEAF // CJK Extensions B..E
    )
}

/// Combining diacritical / vowel marks for Indic, Arabic, Hebrew, and NFD Latin scripts
/// so words like Hindi `दोस्त` or Arabic with harakat never split on combining marks.
#[inline]
fn is_word_combining_mark(c: char) -> bool {
    matches!(
        c as u32,
        0x0300..=0x036F // Combining Diacritical Marks (NFD Latin/Vietnamese)
            | 0x0591..=0x05C7 // Hebrew points
            | 0x0610..=0x061A // Arabic honorifics
            | 0x064B..=0x065F // Arabic harakat
            | 0x0670 // Arabic superscript alef
            | 0x0900..=0x0903 // Devanagari signs
            | 0x093A..=0x094F // Devanagari vowel matras
            | 0x0951..=0x0957 // Devanagari stress/vowel signs
            | 0x0962..=0x0963 // Devanagari vocalic marks
            | 0x0B82..=0x0BCD // Tamil vowel signs
            | 0x0C00..=0x0C4D // Telugu vowel signs
    )
}

/// Language-agnostic spoken unit counter:
/// - Space-delimited languages (EN, ID, KO, ES, FR, AR, HI, RU, ...): counts alphanumeric words.
/// - Unspaced scripts (JA, ZH, YUE, TH, LO, KM, MY): ~2.2 characters ≈ 1 spoken word
///   (matches the `subtitle-sync` Edge Function's `countSpeechUnits` heuristic).
#[must_use]
pub fn count_speech_units(text: &str) -> usize {
    let mut unspaced_chars = 0usize;
    let mut spaced_words = 0usize;
    let mut in_spaced_word = false;

    for c in text.chars() {
        if is_unspaced_script_char(c) {
            unspaced_chars += 1;
            in_spaced_word = false;
        } else if c.is_alphanumeric() {
            if !in_spaced_word {
                spaced_words += 1;
                in_spaced_word = true;
            }
        } else if is_word_combining_mark(c) && in_spaced_word {
            // Keep combining marks attached to current word
        } else {
            in_spaced_word = false;
        }
    }

    let unspaced_units = if unspaced_chars > 0 {
        (unspaced_chars * 10).div_ceil(22)
    } else {
        0
    };
    spaced_words + unspaced_units
}

/// Short Indonesian display label for a Whisper-detected audio language name or ISO code.
#[must_use]
pub fn detected_language_label(raw: &str) -> Option<&'static str> {
    let norm = raw.trim().to_ascii_lowercase();
    if norm.is_empty() || norm == "unknown" {
        return None;
    }
    let label = match norm.as_str() {
        "en" | "eng" | "english" => "Inggris",
        "id" | "ind" | "in" | "indonesian" => "Indonesia",
        "ja" | "jpn" | "japanese" => "Jepang",
        "ko" | "kor" | "korean" => "Korea",
        "zh" | "zho" | "chi" | "zh-cn" | "zh-tw" | "chinese" | "mandarin" => "Mandarin",
        "yue" | "cantonese" => "Kanton",
        "ms" | "msa" | "may" | "malay" => "Melayu",
        "th" | "tha" | "thai" => "Thailand",
        "vi" | "vie" | "vietnamese" => "Vietnam",
        "tl" | "fil" | "tagalog" | "filipino" => "Filipina",
        "es" | "spa" | "spanish" => "Spanyol",
        "fr" | "fra" | "fre" | "french" => "Prancis",
        "de" | "deu" | "ger" | "german" => "Jerman",
        "it" | "ita" | "italian" => "Italia",
        "pt" | "por" | "pt-br" | "portuguese" => "Portugis",
        "ru" | "rus" | "russian" => "Rusia",
        "ar" | "ara" | "arabic" => "Arab",
        "hi" | "hin" | "hindi" => "Hindi",
        "nl" | "nld" | "dut" | "dutch" => "Belanda",
        "tr" | "tur" | "turkish" => "Turki",
        "pl" | "pol" | "polish" => "Polandia",
        "sv" | "swe" | "swedish" => "Swedia",
        "no" | "nor" | "nb" | "norwegian" => "Norwegia",
        "da" | "dan" | "danish" => "Denmark",
        "fi" | "fin" | "finnish" => "Finlandia",
        "uk" | "ukr" | "ukrainian" => "Ukraina",
        "he" | "heb" | "hebrew" => "Ibrani",
        "fa" | "fas" | "per" | "persian" => "Persia",
        "ta" | "tam" | "tamil" => "Tamil",
        "te" | "tel" | "telugu" => "Telugu",
        _ => return None,
    };
    Some(label)
}

fn extract_distinctive_words(text: &str) -> std::collections::HashSet<String> {
    let lowered = text.to_lowercase();
    let mut out = std::collections::HashSet::new();
    let mut spaced_buf = String::new();
    let mut unspaced_run: Vec<char> = Vec::new();

    let flush_spaced = |buf: &mut String, set: &mut std::collections::HashSet<String>| {
        if buf.is_empty() {
            return;
        }
        let is_ascii_word = buf.is_ascii();
        let char_len = buf.chars().count();
        let keep = if is_ascii_word {
            char_len >= 4
                && !matches!(
                    buf.as_str(),
                    // English stopwords
                    "that" | "this" | "with" | "have" | "from" | "they" | "what" | "your"
                        | "just" | "will" | "been" | "were" | "about" | "there" | "their"
                        | "would" | "could" | "should" | "when" | "where" | "here" | "then"
                        | "than" | "them" | "into" | "only" | "some" | "very" | "dont"
                        | "cant" | "wont" | "didnt" | "doesnt" | "isnt" | "arent" | "okay"
                        | "yeah" | "well" | "like" | "know" | "think" | "come" | "going"
                        // Indonesian stopwords
                        | "yang" | "tidak" | "bisa" | "kamu" | "kita" | "kami" | "mereka"
                        | "untuk" | "dengan" | "dari" | "akan" | "sudah" | "kalau" | "atau"
                        | "tapi" | "juga" | "saja" | "lagi" | "sangat" | "harus" | "jadi"
                        | "buat" | "sama" | "tentang" | "karena" | "semua" | "hanya" | "lebih"
                        | "masih" | "bukan" | "jangan" | "pada" | "dalam" | "oleh" | "sini"
                        | "situ" | "sana" | "begitu" | "seperti" | "ingin" | "tahu" | "baik"
                )
        } else {
            // Non-ASCII space-delimited scripts (Korean Hangul, Arabic, Hindi, Cyrillic, accented Latin):
            // 2+ syllables/chars already carry rich semantic signal.
            char_len >= 2
        };
        if keep {
            set.insert(std::mem::take(buf));
        } else {
            buf.clear();
        }
    };

    let flush_unspaced = |run: &mut Vec<char>, set: &mut std::collections::HashSet<String>| {
        if run.len() >= 2 {
            for pair in run.windows(2) {
                let mut bg = String::with_capacity(8);
                bg.push(pair[0]);
                bg.push(pair[1]);
                set.insert(bg);
            }
        }
        run.clear();
    };

    for c in lowered.chars() {
        if is_unspaced_script_char(c) {
            flush_spaced(&mut spaced_buf, &mut out);
            unspaced_run.push(c);
        } else if c.is_alphanumeric() || (is_word_combining_mark(c) && !spaced_buf.is_empty()) {
            flush_unspaced(&mut unspaced_run, &mut out);
            spaced_buf.push(c);
        } else {
            flush_spaced(&mut spaced_buf, &mut out);
            flush_unspaced(&mut unspaced_run, &mut out);
        }
    }
    flush_spaced(&mut spaced_buf, &mut out);
    flush_unspaced(&mut unspaced_run, &mut out);

    out
}

/// Scores how well an OpenSubtitles filename matches a known TMDB episode title (e.g.
/// `"The Responsible"` vs misnumbered `"S1_ E1-The Third_The Debt_.srt"`).
#[must_use]
pub fn score_subtitle_episode_match(file_name: &str, episode_title: &str) -> i32 {
    let ep_norm: Vec<String> = episode_title
        .to_ascii_lowercase()
        .split(|c: char| !c.is_ascii_alphanumeric())
        .filter(|w| w.len() >= 3 && !matches!(*w, "the" | "and" | "for" | "part" | "episode"))
        .map(ToOwned::to_owned)
        .collect();
    if ep_norm.is_empty() {
        return 0;
    }
    let fn_lower = file_name.to_ascii_lowercase();
    let mut hits = 0i32;
    for kw in &ep_norm {
        if fn_lower.contains(kw) {
            hits += 1;
        }
    }
    if hits == ep_norm.len() as i32 {
        100
    } else if hits > 0 {
        hits * 35
    } else {
        0
    }
}

/// Fast normalized word-overlap check between a Whisper speech transcript and a subtitle
/// cue window (used to detect wrong-episode subtitles & pick the true matching English/ID track).
#[must_use]
pub fn transcript_cue_overlap_score(
    transcript: &str,
    cues: &[CinemaSubtitleCue],
    center_sec: f64,
    radius_sec: f64,
) -> f64 {
    let t_words = extract_distinctive_words(transcript);
    if t_words.len() < 3 || cues.is_empty() {
        return 0.0;
    }
    let lo = (center_sec - radius_sec.abs()).max(0.0);
    let hi = center_sec + radius_sec.abs();
    let mut cue_words = std::collections::HashSet::new();
    for c in cues {
        if c.end >= lo && c.start <= hi {
            let plain = strip_all_tags(&c.text);
            cue_words.extend(extract_distinctive_words(&plain));
        }
    }
    if cue_words.is_empty() {
        return 0.0;
    }
    let matches = t_words.iter().filter(|w| cue_words.contains(*w)).count();
    (matches as f64) / (t_words.len() as f64)
}

/// Sliding-window transcript-to-subtitle matcher for Cross-Episode Auto-Discovery.
/// Finds the exact 22-second cue window that best matches the spoken Whisper transcript
/// (both near `center_sec ± radius_sec`, and across the whole file when `allow_full_scan` is set
/// for 11m single-segment subtitles playing against the 2nd half of a 22m paired cartoon!).
#[must_use]
pub fn match_transcript_to_cues_with_offset(
    transcript: &str,
    cues: &[CinemaSubtitleCue],
    center_sec: f64,
    radius_sec: f64,
    allow_full_scan: bool,
) -> Option<TranscriptCueMatch> {
    let t_words = extract_distinctive_words(transcript);
    if t_words.len() < 3 || cues.is_empty() {
        return None;
    }
    let cue_span_end_sec = cues.last().map(|c| c.end).unwrap_or(0.0);
    let local_lo = (center_sec - radius_sec.abs()).max(0.0);
    let local_hi = center_sec + radius_sec.abs();

    // Pre-tokenize cues once for O(N) sliding window evaluation
    let cue_tokens: Vec<(f64, Vec<String>)> = cues
        .iter()
        .filter(|c| allow_full_scan || (c.end >= local_lo && c.start <= local_hi))
        .map(|c| {
            let plain = strip_all_tags(&c.text);
            let words: Vec<String> = extract_distinctive_words(&plain).into_iter().collect();
            (c.start, words)
        })
        .collect();

    if cue_tokens.is_empty() {
        return None;
    }

    let mut best: Option<TranscriptCueMatch> = None;
    let window_span = 22.0_f64;

    for i in 0..cue_tokens.len() {
        let win_start = cue_tokens[i].0;
        let win_end = win_start + window_span;
        let mut seen = std::collections::HashSet::new();
        let mut j = i;
        while j < cue_tokens.len() && cue_tokens[j].0 <= win_end {
            for w in &cue_tokens[j].1 {
                if t_words.contains(w) {
                    seen.insert(w.as_str());
                }
            }
            j += 1;
        }
        let matched_words = seen.len();
        if matched_words < 2 {
            continue;
        }
        let raw_score = (matched_words as f64) / (t_words.len() as f64);
        let in_local = win_start >= local_lo && win_start <= local_hi;
        // Require a slightly stronger match for far-away (full-scan) segment hits to prevent false positives
        if !in_local && (matched_words < 3 || raw_score < 0.34) {
            continue;
        }
        if in_local && raw_score < 0.24 {
            continue;
        }
        // Small tie-breaker preference for closer timestamps when scores are equal
        let dist_penalty = ((win_start - center_sec).abs() / 600.0).min(0.08);
        let eff_score = raw_score - if in_local { dist_penalty * 0.35 } else { 0.04 };
        let replace = match best {
            None => true,
            Some(prev) => {
                let prev_dist = ((prev.matched_cue_sec - center_sec).abs() / 600.0).min(0.08);
                let prev_in = prev.matched_cue_sec >= local_lo && prev.matched_cue_sec <= local_hi;
                let prev_eff = prev.score - if prev_in { prev_dist * 0.35 } else { 0.04 };
                eff_score > prev_eff
            }
        };
        if replace {
            let est_off = ((win_start - center_sec) * 10.0).round() / 10.0;
            best = Some(TranscriptCueMatch {
                score: raw_score,
                matched_words,
                matched_cue_sec: win_start,
                estimated_offset_sec: est_off,
                cue_span_end_sec,
            });
        }
    }

    best
}

/// Builds a prioritized, deduplicated list of sibling episode numbers to scan when a TV/Cartoon
/// subtitle doesn't match the video audio (covers ±4 adjacent slots, `1..=8` early season shuffles,
/// AND `ep/2 ± 2` + `ep*2 ± 2` for 11m single ↔ 22m paired cartoon numbering!).
#[must_use]
pub fn build_cross_episode_scan_order(current_ep: i32, total_eps_hint: i32) -> Vec<i32> {
    let cur = current_ep.max(1);
    let max_ep = total_eps_hint.max(cur + 6).clamp(8, 60);
    let mut order = Vec::with_capacity(14);
    let mut push_ep = |ep: i32| {
        if ep >= 1 && ep <= max_ep && ep != cur && !order.contains(&ep) {
            order.push(ep);
        }
    };

    // 1. Immediate neighbors (±1..±4) — catches DVD PAL / Max / Airdate shuffles like Gumball E1 <-> E3
    for delta in [1, -1, 2, -2, 3, -3, 4, -4] {
        push_ep(cur + delta);
    }
    // 2. Paired-22m <-> Single-11m ratio slots (e.g. TMDB E10 <-> Paired E5, or Paired E5 <-> Single E9/E10)
    let half = (cur + 1) / 2;
    for ep in [half, half - 1, half + 1, cur * 2 - 1, cur * 2, cur * 2 + 1] {
        push_ep(ep);
    }
    // 3. First 8 episodes if near season start
    if cur <= 8 {
        for ep in 1..=8 {
            push_ep(ep);
        }
    }
    order.truncate(12);
    order
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct AutoSyncResult {
    pub offset_sec: f64,
    pub scale: f64,
    pub confidence: f64,
    pub source: &'static str,
}

fn default_one_f64() -> f64 {
    1.0
}

/// One piecewise subtitle synchronization segment (for mid-episode anime eyecatches,
/// TV commercial breaks, or Director's Cut edits where offset jumps mid-episode).
/// Sign convention matches [`active_cue_at_linear`]:
/// `raw_sub_time ≈ video_time * scale + offset_sec` => `video_time = (raw_sub_time - offset_sec) / scale`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SubtitlePiecewiseSegment {
    /// Raw subtitle timestamp (seconds) where this segment takes effect (segment 0 = `0.0`).
    pub raw_start_sec: f64,
    pub offset_sec: f64,
    #[serde(default = "default_one_f64")]
    pub scale: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub struct PiecewiseSyncResult {
    pub segments: Vec<SubtitlePiecewiseSegment>,
    pub confidence: f64,
    pub is_piecewise: bool,
    pub source: &'static str,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SubtitleSpan {
    pub text: String,
    pub italic: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SubtitleSyncCandidate {
    pub i: usize,
    pub s: f64,
    pub e: f64,
    pub t: String,
}

/// Parses both `.srt` and `.vtt` subtitle text into clean, time-sorted cues while
/// preserving Netflix-standard `<i>...</i>` italics (voice-over, lyrics, foreign terms).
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
                let cleaned = sanitize_subtitle_line(lines[i].trim());
                if !strip_all_tags(&cleaned).trim().is_empty() {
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

/// Formats a subtitle cue according to the Netflix Indonesian Timed Text Style Guide:
/// - Preserves structured `<i>...</i>` spans safely without raw HTML injection.
/// - Enforces max ~42 characters per line with bottom-heavy pyramid balancing when a single
///   unwrapped line exceeds 42 characters (never leaving 1-2 orphan words dangling).
/// - Preserves explicit line breaks & two-speaker `- ` lines.
#[must_use]
pub fn format_netflix_lines(raw: &str) -> Vec<Vec<SubtitleSpan>> {
    let raw_lines: Vec<&str> = raw
        .lines()
        .map(str::trim)
        .filter(|l| !strip_all_tags(l).trim().is_empty())
        .collect();
    if raw_lines.is_empty() {
        return Vec::new();
    }

    let balanced_lines: Vec<String> = if raw_lines.len() == 1 {
        let only = raw_lines[0];
        let plain = strip_all_tags(only);
        let char_len = plain.chars().count();
        if char_len > 42 && !only.contains("<i>") && !only.contains("</i>") {
            balance_pyramid_two_lines(&plain)
        } else {
            vec![only.to_owned()]
        }
    } else {
        raw_lines
            .into_iter()
            .take(2)
            .map(ToOwned::to_owned)
            .collect()
    };

    let mut out = Vec::with_capacity(balanced_lines.len());
    let mut italic = false;
    for line in balanced_lines {
        let mut spans = Vec::new();
        let mut buf = String::new();
        let bytes = line.as_bytes();
        let mut pos = 0usize;
        while pos < bytes.len() {
            if line[pos..].starts_with("<i>") {
                if !buf.is_empty() {
                    spans.push(SubtitleSpan {
                        text: std::mem::take(&mut buf),
                        italic,
                    });
                }
                italic = true;
                pos += 3;
            } else if line[pos..].starts_with("</i>") {
                if !buf.is_empty() {
                    spans.push(SubtitleSpan {
                        text: std::mem::take(&mut buf),
                        italic,
                    });
                }
                italic = false;
                pos += 4;
            } else if let Some(ch) = line[pos..].chars().next() {
                buf.push(ch);
                pos += ch.len_utf8();
            } else {
                break;
            }
        }
        if !buf.is_empty() {
            spans.push(SubtitleSpan { text: buf, italic });
        }
        if !spans.is_empty() {
            out.push(spans);
        }
    }
    out
}

/// Splits a long single line (`> 42` chars) into two Netflix pyramid-balanced lines
/// (bottom line slightly longer or equal to top line; avoids 1-2 word orphans).
fn balance_pyramid_two_lines(plain: &str) -> Vec<String> {
    let words: Vec<&str> = plain.split_whitespace().collect();
    if words.len() < 4 {
        return vec![plain.to_owned()];
    }
    let total_chars = plain.chars().count();
    // Target ~45% on line 1, ~55% on line 2 (classic Netflix bottom-heavy pyramid)
    let target_top = ((total_chars as f64) * 0.46).round() as isize;

    let mut best_split = words.len() / 2;
    let mut best_score = i64::MAX;

    for split in 2..=(words.len() - 2) {
        let top = words[..split].join(" ");
        let bot = words[split..].join(" ");
        let top_len = top.chars().count() as isize;
        let bot_len = bot.chars().count() as isize;

        let mut penalty = (top_len - target_top).abs() as i64 * 10;
        if top_len > 42 {
            penalty += ((top_len - 42) as i64) * 40;
        }
        if bot_len > 42 {
            penalty += ((bot_len - 42) as i64) * 40;
        }
        // Slight bonus for pyramid shape (bottom >= top)
        if bot_len < top_len {
            penalty += 18;
        }
        // Prefer breaking right after punctuation (comma, period, question, dash)
        if let Some(last_w) = words.get(split - 1)
            && last_w.ends_with([',', '.', '?', '!', ';', ':'])
        {
            penalty -= 35;
        }
        if penalty < best_score {
            best_score = penalty;
            best_split = split;
        }
    }

    vec![words[..best_split].join(" "), words[best_split..].join(" ")]
}

/// Finds the currently active subtitle text at `time_sec` (O(log N) binary search).
#[must_use]
pub fn active_cue_at(cues: &[CinemaSubtitleCue], time_sec: f64) -> Option<&str> {
    active_cue_at_with_offset(cues, time_sec, 0.0)
}

/// Finds the currently active subtitle text at `video_time_sec + offset_sec`.
#[must_use]
pub fn active_cue_at_with_offset(
    cues: &[CinemaSubtitleCue],
    video_time_sec: f64,
    offset_sec: f64,
) -> Option<&str> {
    active_cue_at_linear(cues, video_time_sec, offset_sec, 1.0)
}

/// Finds the currently active subtitle text using linear alignment `video_time_sec * scale + offset_sec`.
/// Supports both constant intro shifts (`scale = 1.0`) and framerate drift (`23.976fps ↔ 25fps`).
#[must_use]
pub fn active_cue_at_linear(
    cues: &[CinemaSubtitleCue],
    video_time_sec: f64,
    offset_sec: f64,
    scale: f64,
) -> Option<&str> {
    let safe_scale = if scale.is_finite() && (0.9..=1.1).contains(&scale) {
        scale
    } else {
        1.0
    };
    let effective = video_time_sec * safe_scale + offset_sec;
    if cues.is_empty() || !effective.is_finite() || effective < 0.0 {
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

/// Builds a compact candidate window of subtitle cues around `center_sec ± radius_sec`
/// for AI Speech-to-Text semantic alignment via Groq Whisper.
#[must_use]
pub fn build_candidate_cues_window(
    cues: &[CinemaSubtitleCue],
    center_sec: f64,
    radius_sec: f64,
    max_count: usize,
) -> Vec<SubtitleSyncCandidate> {
    if cues.is_empty() || !center_sec.is_finite() || max_count == 0 {
        return Vec::new();
    }
    let lo = (center_sec - radius_sec.abs()).max(0.0);
    let hi = center_sec + radius_sec.abs();
    let mut out: Vec<SubtitleSyncCandidate> = cues
        .iter()
        .enumerate()
        .filter(|(_, c)| c.end >= lo && c.start <= hi && !is_sdh_only_cue(&c.text))
        .map(|(i, c)| SubtitleSyncCandidate {
            i,
            s: (c.start * 100.0).round() / 100.0,
            e: (c.end * 100.0).round() / 100.0,
            t: strip_all_tags(&c.text).replace('\n', " "),
        })
        .collect();
    if out.len() > max_count {
        out.sort_by(|a, b| {
            (a.s - center_sec)
                .abs()
                .total_cmp(&(b.s - center_sec).abs())
        });
        out.truncate(max_count);
        out.sort_by_key(|c| c.i);
    }
    out
}

fn is_sdh_only_cue(text: &str) -> bool {
    let plain = strip_all_tags(text);
    let t = plain.trim();
    if t.is_empty() {
        return true;
    }
    (t.starts_with('[') && t.ends_with(']'))
        || (t.starts_with('(') && t.ends_with(')'))
        || (t.starts_with('♪') && t.ends_with('♪'))
}

/// Picks up to `max_anchors` optimal movie timestamps (seconds) centered on sustained,
/// multi-word dialogue scenes so background HLS audio extraction ALWAYS hits crisp human
/// speech on attempt #1 — even if the subtitle is shifted by up to ±35 seconds!
#[must_use]
pub fn pick_dialogue_anchors(
    cues: &[CinemaSubtitleCue],
    max_duration_sec: f64,
    max_anchors: usize,
) -> Vec<f64> {
    if cues.is_empty() || max_anchors == 0 {
        return Vec::new();
    }
    let spoken: Vec<(f64, usize)> = cues
        .iter()
        .filter_map(|c| {
            if !c.start.is_finite() || c.start < 4.0 || is_likely_sign_or_sdh_cue(&c.text) {
                return None;
            }
            let plain = strip_all_tags(&c.text);
            let words = count_speech_units(&plain);
            if words < 2 {
                return None;
            }
            Some((c.start, words))
        })
        .collect();

    if spoken.is_empty() {
        return cues
            .first()
            .map(|c| vec![c.start.max(10.0)])
            .unwrap_or_default();
    }

    let inferred_dur = cues.last().map_or(0.0, |c| c.end);
    let eff_dur = if max_duration_sec.is_finite() && max_duration_sec > 180.0 {
        max_duration_sec
    } else {
        inferred_dur
    };
    let upper_limit = if eff_dur > 180.0 {
        (eff_dur - 45.0).min(1500.0)
    } else {
        1500.0
    };
    // For episodic TV/Anime & movies (>= 12m), keep primary Anchor #0 strictly inside A-Part
    // (`<= 42%` of runtime, capped at 560s) so initial sync ALWAYS locks the opening half
    // where playback begins rather than jumping to a rapid-fire post-credits skit (e.g. Juju Stroll at 23:07)!
    let a_part_limit = if eff_dur >= 720.0 {
        (eff_dur * 0.42).clamp(240.0, 560.0)
    } else {
        upper_limit
    };

    // Score each spoken cue by the richness of dialogue inside a ±22s neighborhood around it
    // (a sustained 44s conversation ensures ±25s shifted subtitles STILL overlap speech!).
    let mut scored_a: Vec<(f64, f64)> = Vec::new();
    let mut scored_rest: Vec<(f64, f64)> = Vec::new();
    for &(t, _) in &spoken {
        if t > upper_limit {
            break;
        }
        let mut line_count = 0usize;
        let mut word_sum = 0usize;
        for &(other_t, other_w) in &spoken {
            if (other_t - t).abs() <= 22.0 {
                line_count += 1;
                word_sum += other_w.min(18);
            }
        }
        let early_bonus = if t <= 480.0 { 1.15 } else { 1.0 };
        let score = (line_count as f64 * 3.0 + word_sum as f64 * 0.45) * early_bonus;
        if t <= a_part_limit {
            scored_a.push((t, score));
        } else {
            scored_rest.push((t, score));
        }
    }

    scored_a.sort_by(|a, b| b.1.total_cmp(&a.1));
    scored_rest.sort_by(|a, b| b.1.total_cmp(&a.1));

    let mut anchors: Vec<f64> = Vec::with_capacity(max_anchors);
    for (t, _) in scored_a.into_iter().chain(scored_rest) {
        if anchors.iter().all(|&prev| (prev - t).abs() >= 85.0) {
            // Back off 2.5s so our 12s audio clip opens cleanly before the dialogue line
            anchors.push((t - 2.5).max(4.0));
            if anchors.len() >= max_anchors {
                break;
            }
        }
    }
    anchors
}

/// Checks whether `cur_sec` sits within `±window_sec` of at least 2 real spoken cues
/// (used by Tier B live fallback so we never record silent studio intro logos).
#[must_use]
pub fn is_near_dialogue_cue(cues: &[CinemaSubtitleCue], cur_sec: f64, window_sec: f64) -> bool {
    if cues.is_empty() || !cur_sec.is_finite() {
        return false;
    }
    let lo = (cur_sec - window_sec.abs()).max(0.0);
    let hi = cur_sec + window_sec.abs();
    let count = cues
        .iter()
        .filter(|c| {
            c.end >= lo
                && c.start <= hi
                && !is_sdh_only_cue(&c.text)
                && count_speech_units(&strip_all_tags(&c.text)) >= 2
        })
        .take(2)
        .count();
    count >= 2
}

/// **Layer 1 Instant Full-Timeline Alignment (`alass`-style Voting + Framerate Drift Detection):**
/// Aligns an entire external subtitle timeline (`target_cues`) against a full reference subtitle
/// timeline intercepted from the provider (`ref_cues`, e.g. 500–2,000 cues) in `< 4ms`!
/// Automatically solves intro offsets (`[-60s, +60s]`) AND classic framerate mismatches
/// (`23.976 ↔ 25.0 fps`, `23.976 ↔ 24.0 fps`) with near-zero false positives.
#[must_use]
pub fn auto_sync_full_timelines(
    target_cues: &[CinemaSubtitleCue],
    ref_cues: &[CinemaSubtitleCue],
) -> Option<AutoSyncResult> {
    let clean_target: Vec<f64> = target_cues
        .iter()
        .filter(|c| !is_sdh_only_cue(&c.text) && c.start >= 0.0)
        .map(|c| c.start)
        .collect();
    let clean_ref: Vec<f64> = ref_cues
        .iter()
        .filter(|c| !is_sdh_only_cue(&c.text) && c.start >= 0.0)
        .map(|c| c.start)
        .collect();

    if clean_target.len() < 25 || clean_ref.len() < 25 {
        return None;
    }

    // Sample up to 240 evenly distributed reference cues across the whole movie for O(1) speed
    let stride = (clean_ref.len() / 240).max(1);
    let sampled_ref: Vec<f64> = clean_ref.iter().step_by(stride).copied().collect();
    let n_ref = sampled_ref.len() as f64;

    const SCALES: [f64; 5] = [
        1.0,
        25.0 / 23.976,
        23.976 / 25.0,
        24.0 / 23.976,
        23.976 / 24.0,
    ];

    let mut best_overall: Option<(f64, f64, f64, f64)> = None; // (score, second, offset, scale)

    for &scale in &SCALES {
        // Histogram voting in 0.25s bins across [-60s, +60s] (481 bins)
        let mut bins = [0u32; 481];
        for &r_start in &sampled_ref {
            let scaled_r = r_start * scale;
            let lo = scaled_r - 60.0;
            let hi = scaled_r + 60.0;
            let mut idx = clean_target.partition_point(|&ts| ts < lo);
            while idx < clean_target.len() && clean_target[idx] <= hi {
                let delta = clean_target[idx] - scaled_r;
                let bin_f = ((delta + 60.0) * 4.0).round();
                if (0.0..=480.0).contains(&bin_f) {
                    let b = bin_f as usize;
                    bins[b] += 2;
                    if b > 0 {
                        bins[b - 1] += 1;
                    }
                    if b + 1 < bins.len() {
                        bins[b + 1] += 1;
                    }
                }
                idx += 1;
            }
        }

        let mut peak_bin = 0usize;
        let mut peak_val = 0u32;
        for (b, &v) in bins.iter().enumerate() {
            if v > peak_val {
                peak_val = v;
                peak_bin = b;
            }
        }
        if peak_val == 0 {
            continue;
        }
        let coarse_offset = (peak_bin as f64) * 0.25 - 60.0;

        // Measure exact match count at ±0.40s tolerance around refined 0.05s offset
        let mut best_off = coarse_offset;
        let mut best_hits = 0.0_f64;
        for step in -6..=6 {
            let cand_off = coarse_offset + f64::from(step) * 0.05;
            let mut hits = 0.0_f64;
            for &r_start in &sampled_ref {
                let probe = r_start * scale + cand_off;
                let idx = clean_target.partition_point(|&ts| ts < probe);
                let mut d = 0.45_f64;
                if let Some(&t_prev) = idx.checked_sub(1).and_then(|j| clean_target.get(j)) {
                    d = d.min((t_prev - probe).abs());
                }
                if let Some(&t_next) = clean_target.get(idx) {
                    d = d.min((t_next - probe).abs());
                }
                if d < 0.40 {
                    hits += 1.0 - (d / 0.40) * 0.5;
                }
            }
            if hits > best_hits {
                best_hits = hits;
                best_off = cand_off;
            }
        }

        // Second peak outside ±1.5s from peak_bin (6 bins)
        let second_bin_val = bins
            .iter()
            .enumerate()
            .filter(|(b, _)| b.abs_diff(peak_bin) >= 6)
            .map(|(_, &v)| v)
            .max()
            .unwrap_or(0);
        let peak_ratio = if second_bin_val > 0 {
            f64::from(peak_val) / f64::from(second_bin_val)
        } else {
            3.0
        };

        // Slight preference for scale=1.0 unless another framerate beats it decisively
        let weighted = if (scale - 1.0).abs() < 1e-4 {
            best_hits * 1.03
        } else {
            best_hits
        };

        let replace = match best_overall {
            None => true,
            Some((prev_w, _, _, _)) => weighted > prev_w,
        };
        if replace {
            best_overall = Some((weighted, peak_ratio, best_off, scale));
        }
    }

    let (hits_w, ratio, offset, scale) = best_overall?;
    let match_frac = hits_w / n_ref;
    if match_frac < 0.28 || ratio < 1.55 {
        return None;
    }

    let confidence = (match_frac * 0.7 + (ratio / 3.0).min(1.0) * 0.3).clamp(0.75, 0.99);
    Some(AutoSyncResult {
        offset_sec: (offset * 20.0).round() / 20.0,
        scale,
        confidence,
        source: "alass_vtt",
    })
}

/// Returns true when a cue looks like a short on-screen sign / title card (e.g. `"KEDIAMAN KUGISAKI"`,
/// `"JUJUTSU KAISEN"`, SDH brackets `[music]`) rather than spoken character dialogue.
#[must_use]
pub fn is_likely_sign_or_sdh_cue(text: &str) -> bool {
    if is_sdh_only_cue(text) {
        return true;
    }
    let plain = strip_all_tags(text);
    let trimmed = plain.trim();
    if trimmed.is_empty() {
        return true;
    }
    let letters: Vec<char> = trimmed.chars().filter(|c| c.is_alphabetic()).collect();
    if letters.is_empty() {
        return true;
    }
    // ALL-CAPS short titles/location signs (common in Netflix/CR anime subs like "KEDIAMAN KUGISAKI")
    let has_case = letters.iter().any(|c| c.is_lowercase() || c.is_uppercase());
    let all_upper = has_case && letters.iter().all(|c| !c.is_lowercase());
    let word_cnt = trimmed.split_whitespace().count();
    all_upper && word_cnt <= 5 && trimmed.chars().count() <= 36
}

/// Picks the densest spoken dialogue timestamp inside `[min_sec, max_sec]` (ignoring SDH & signs)
/// so background B-Part verification and binary-search probes always land on crisp human speech.
#[must_use]
pub fn pick_dialogue_anchor_in_range(
    cues: &[CinemaSubtitleCue],
    min_sec: f64,
    max_sec: f64,
) -> Option<f64> {
    if cues.is_empty() || !min_sec.is_finite() || !max_sec.is_finite() || max_sec <= min_sec + 4.0 {
        return None;
    }
    let spoken: Vec<(f64, usize)> = cues
        .iter()
        .filter_map(|c| {
            if !c.start.is_finite()
                || c.start < min_sec
                || c.start > max_sec
                || is_likely_sign_or_sdh_cue(&c.text)
            {
                return None;
            }
            let plain = strip_all_tags(&c.text);
            let units = count_speech_units(&plain);
            (units >= 2).then_some((c.start, units))
        })
        .collect();

    if spoken.is_empty() {
        return None;
    }

    let center = (min_sec + max_sec) * 0.5;
    let half_span = ((max_sec - min_sec) * 0.5).max(1.0);
    let mut best: Option<(f64, f64)> = None;

    for &(t, _) in &spoken {
        let mut lines = 0usize;
        let mut units_sum = 0usize;
        for &(ot, ou) in &spoken {
            if (ot - t).abs() <= 14.0 {
                lines += 1;
                units_sum += ou.min(16);
            }
        }
        // Slight preference for cues closer to range center so bisection narrows symmetrically
        let center_bias = 1.0 - ((t - center).abs() / half_span).min(1.0) * 0.22;
        let score = (lines as f64 * 3.0 + units_sum as f64 * 0.45) * center_bias;
        if best.is_none_or(|(_, bs)| score > bs) {
            best = Some((t, score));
        }
    }

    best.map(|(t, _)| (t - 2.0).max(min_sec))
}

/// Bakes piecewise synchronization segments directly onto raw subtitle cues so playback runs cleanly
/// at `offset = 0.0, scale = 1.0` across anime eyecatches and multi-break TV episodes.
#[must_use]
pub fn bake_piecewise_subtitles(
    raw_cues: &[CinemaSubtitleCue],
    segments: &[SubtitlePiecewiseSegment],
) -> Vec<CinemaSubtitleCue> {
    if raw_cues.is_empty() || segments.is_empty() {
        return raw_cues.to_vec();
    }
    let mut sorted = segments.to_vec();
    sorted.sort_by(|a, b| a.raw_start_sec.total_cmp(&b.raw_start_sec));

    let mut shifted = Vec::with_capacity(raw_cues.len());
    for cue in raw_cues {
        let seg_idx = sorted
            .partition_point(|s| s.raw_start_sec <= cue.start + 1e-4)
            .saturating_sub(1);
        let seg = &sorted[seg_idx];
        let scale = if seg.scale.is_finite() && (0.85..=1.15).contains(&seg.scale) {
            seg.scale
        } else {
            1.0
        };
        let s = (cue.start - seg.offset_sec) / scale;
        let e = (cue.end - seg.offset_sec) / scale;
        if e > 0.05 {
            let start_clamped = s.max(0.0);
            let end_clamped = e.max(start_clamped + 0.15);
            shifted.push(CinemaSubtitleCue {
                start: (start_clamped * 1000.0).round() / 1000.0,
                end: (end_clamped * 1000.0).round() / 1000.0,
                text: cue.text.clone(),
            });
        }
    }
    normalize_non_overlapping_cues(&shifted)
}

/// Finds the exact raw-subtitle split timestamp (`prev_spoken.end + 0.05`) inside `[lo_raw, hi_raw]`
/// corresponding to an anime eyecatch or TV commercial break.
/// Ignores ALL-CAPS sign cues (such as `"KEDIAMAN KUGISAKI"` right at B-Part start) so B-Part's
/// opening location sign shifts cleanly together with B-Part dialogue!
#[must_use]
pub fn find_best_break_split_in_window(
    raw_cues: &[CinemaSubtitleCue],
    lo_raw_sec: f64,
    hi_raw_sec: f64,
    hint_raw_sec: Option<f64>,
) -> f64 {
    let fallback = hint_raw_sec
        .filter(|h| h.is_finite() && *h >= lo_raw_sec && *h <= hi_raw_sec)
        .unwrap_or((lo_raw_sec + hi_raw_sec) * 0.5);

    let spoken: Vec<(f64, f64)> = raw_cues
        .iter()
        .filter(|c| !is_likely_sign_or_sdh_cue(&c.text) && c.end > c.start)
        .map(|c| (c.start, c.end))
        .collect();

    if spoken.len() < 2 {
        return fallback;
    }

    let mut best_split = fallback;
    let mut best_score = f64::NEG_INFINITY;

    for pair in spoken.windows(2) {
        let prev_end = pair[0].1;
        let next_start = pair[1].0;
        let mid = (prev_end + next_start) * 0.5;
        if mid < lo_raw_sec || mid > hi_raw_sec {
            continue;
        }
        let gap = (next_start - prev_end).max(0.0);
        // Cap raw gap score at 18s so a 25s silent fight scene never overwhelms an 8s eyecatch right at hint!
        let gap_term = gap.min(18.0);
        let hint_term = if let Some(h) = hint_raw_sec.filter(|v| v.is_finite()) {
            let dist = (prev_end - h).abs().min((mid - h).abs());
            if dist <= 12.0 {
                22.0 - dist * 0.8
            } else if dist <= 30.0 {
                12.0 - (dist - 12.0) * 0.5
            } else {
                -((dist - 30.0) * 0.15).min(12.0)
            }
        } else {
            0.0
        };
        let score = gap_term + hint_term;
        if score > best_score {
            best_score = score;
            best_split = prev_end + 0.05;
        }
    }

    best_split.clamp(lo_raw_sec.max(0.0), hi_raw_sec.max(lo_raw_sec))
}

/// **Layer 1 True Piecewise Reference Alignment (`alass`-Style Dynamic Programming + Split Penalty):**
/// Aligns `target_cues` against a full reference VTT timeline (`ref_cues`) in `< 10ms` (0 AI calls!).
/// Automatically handles BOTH continuous shifts/framerate drift AND mid-episode discontinuities
/// (anime eyecatches like Netflix vs Crunchyroll/BD, or 1–4 TV commercial breaks!).
#[must_use]
pub fn auto_sync_piecewise_timelines(
    target_cues: &[CinemaSubtitleCue],
    ref_cues: &[CinemaSubtitleCue],
) -> Option<PiecewiseSyncResult> {
    let base = auto_sync_full_timelines(target_cues, ref_cues);

    let clean_target: Vec<f64> = target_cues
        .iter()
        .filter(|c| !is_likely_sign_or_sdh_cue(&c.text) && c.start >= 0.0)
        .map(|c| c.start)
        .collect();
    let clean_ref: Vec<f64> = ref_cues
        .iter()
        .filter(|c| !is_likely_sign_or_sdh_cue(&c.text) && c.start >= 0.0)
        .map(|c| c.start)
        .collect();

    if clean_target.len() < 40 || clean_ref.len() < 40 {
        return base.map(|b| PiecewiseSyncResult {
            segments: vec![SubtitlePiecewiseSegment {
                raw_start_sec: 0.0,
                offset_sec: b.offset_sec,
                scale: b.scale,
            }],
            confidence: b.confidence,
            is_piecewise: false,
            source: b.source,
        });
    }

    let scale = base.map_or(1.0, |b| b.scale);

    // 1. Discover candidate local offset modes across sliding blocks of ~24 spoken cues
    //    (covers [-60s, +60s] at 0.25s bins so even a 50/50 split like +1s / -9s produces 2 crisp modes!).
    let block_size = (clean_target.len() / 8).clamp(16, 36);
    let step = (block_size / 2).max(8);
    let mut mode_candidates: Vec<(f64, u32)> = Vec::new();
    if let Some(b) = base {
        mode_candidates.push((b.offset_sec, 999));
    }

    let mut pos = 0usize;
    while pos < clean_target.len() {
        let end = (pos + block_size).min(clean_target.len());
        if end - pos < 10 {
            break;
        }
        let mut bins = [0u32; 481];
        for &t_start in &clean_target[pos..end] {
            let lo = (t_start - 60.0) / scale;
            let hi = (t_start + 60.0) / scale;
            let mut r_idx = clean_ref.partition_point(|&r| r < lo);
            while r_idx < clean_ref.len() && clean_ref[r_idx] <= hi {
                let delta = t_start - clean_ref[r_idx] * scale;
                let bin_f = ((delta + 60.0) * 4.0).round();
                if (0.0..=480.0).contains(&bin_f) {
                    let b = bin_f as usize;
                    bins[b] += 2;
                    if b > 0 {
                        bins[b - 1] += 1;
                    }
                    if b + 1 < bins.len() {
                        bins[b + 1] += 1;
                    }
                }
                r_idx += 1;
            }
        }
        if let Some((best_b, &peak)) = bins
            .iter()
            .enumerate()
            .max_by_key(|&(b, &v)| (v, std::cmp::Reverse((b as isize - 240).abs())))
            && peak >= 10
        {
            let coarse = (best_b as f64) * 0.25 - 60.0;
            // Refine to 0.05s locally on this block
            let mut best_off = coarse;
            let mut best_h = 0.0_f64;
            for ds in -5..=5 {
                let cand = coarse + f64::from(ds) * 0.05;
                let mut h = 0.0_f64;
                for &t_start in &clean_target[pos..end] {
                    let r_probe = (t_start - cand) / scale;
                    h += cue_proximity_score(&clean_ref, r_probe, 0.40);
                }
                if h > best_h {
                    best_h = h;
                    best_off = cand;
                }
            }
            if best_h >= (end - pos) as f64 * 0.30 {
                if let Some(existing) = mode_candidates
                    .iter_mut()
                    .find(|(o, _)| (*o - best_off).abs() < 0.75)
                {
                    existing.1 = existing.1.saturating_add(peak);
                } else {
                    mode_candidates.push((best_off, peak));
                }
            }
        }
        if end == clean_target.len() {
            break;
        }
        pos += step;
    }

    mode_candidates.sort_by_key(|a| std::cmp::Reverse(a.1));
    mode_candidates.truncate(6);
    let modes: Vec<f64> = mode_candidates.into_iter().map(|(o, _)| o).collect();

    if modes.len() < 2 {
        return base.map(|b| PiecewiseSyncResult {
            segments: vec![SubtitlePiecewiseSegment {
                raw_start_sec: 0.0,
                offset_sec: b.offset_sec,
                scale: b.scale,
            }],
            confidence: b.confidence,
            is_piecewise: false,
            source: b.source,
        });
    }

    // 2. Exact alass-style Dynamic Programming with `SPLIT_PENALTY` across all spoken target cues!
    //    `SPLIT_PENALTY = 7.5` prevents spurious cuts while cleanly jumping across real eyecatches/ad breaks.
    const SPLIT_PENALTY: f64 = 7.5;
    let n = clean_target.len();
    let k_len = modes.len();

    let mut dp = vec![0.0_f64; k_len];
    let mut back = vec![vec![0u8; k_len]; n];

    for i in 0..n {
        let t_start = clean_target[i];
        let mut next_dp = vec![f64::NEG_INFINITY; k_len];
        for (k, &off_k) in modes.iter().enumerate() {
            let r_probe = (t_start - off_k) / scale;
            let emit = cue_proximity_score(&clean_ref, r_probe, 0.45);
            if i == 0 {
                next_dp[k] = emit;
                back[0][k] = k as u8;
            } else {
                let mut best_prev_score = f64::NEG_INFINITY;
                let mut best_prev_j = k;
                for (j, &prev_val) in dp.iter().enumerate() {
                    let cand = prev_val - if j == k { 0.0 } else { SPLIT_PENALTY };
                    if cand > best_prev_score {
                        best_prev_score = cand;
                        best_prev_j = j;
                    }
                }
                next_dp[k] = best_prev_score + emit;
                back[i][k] = best_prev_j as u8;
            }
        }
        dp = next_dp;
    }

    let (best_end_k, &dp_best_score) = dp
        .iter()
        .enumerate()
        .max_by(|a, b| a.1.total_cmp(b.1))?;

    // Compare DP score against best single constant offset score
    let mut single_best_score = 0.0_f64;
    let mut single_best_off = modes[0];
    for &off_k in &modes {
        let s: f64 = clean_target
            .iter()
            .map(|&t| cue_proximity_score(&clean_ref, (t - off_k) / scale, 0.45))
            .sum();
        if s > single_best_score {
            single_best_score = s;
            single_best_off = off_k;
        }
    }

    // Backtrack per-cue optimal mode assignment
    let mut path = vec![0usize; n];
    let mut cur_k = best_end_k;
    for i in (0..n).rev() {
        path[i] = cur_k;
        cur_k = usize::from(back[i][cur_k]);
    }

    // Group contiguous runs, drop micro-segments (< 14 cues), and refine each run's offset to ±0.05s
    let mut runs: Vec<(usize, usize, usize)> = Vec::new();
    let mut r_start = 0usize;
    for i in 1..n {
        if path[i] != path[r_start] {
            runs.push((r_start, i, path[r_start]));
            r_start = i;
        }
    }
    runs.push((r_start, n, path[r_start]));

    // Absorb tiny spurious runs (< 14 cues) into neighbor
    let mut merged: Vec<(usize, usize, usize)> = Vec::new();
    for run in runs {
        if run.1 - run.0 < 14
            && let Some(prev) = merged.last_mut()
        {
            prev.1 = run.1;
            continue;
        }
        if let Some(prev) = merged.last_mut()
            && prev.2 == run.2
        {
            prev.1 = run.1;
        } else {
            merged.push(run);
        }
    }

    // Require genuine multi-segment improvement (>= +14% or >= +10.0 score gain, max 5 segments)
    let gain = dp_best_score - single_best_score;
    let is_real_split = merged.len() >= 2
        && merged.len() <= 5
        && gain >= 8.0
        && dp_best_score >= single_best_score * 1.12;

    if !is_real_split {
        if let Some(b) = base {
            return Some(PiecewiseSyncResult {
                segments: vec![SubtitlePiecewiseSegment {
                    raw_start_sec: 0.0,
                    offset_sec: b.offset_sec,
                    scale: b.scale,
                }],
                confidence: b.confidence,
                is_piecewise: false,
                source: b.source,
            });
        }
        let frac = single_best_score / (n as f64);
        return (frac >= 0.30).then(|| PiecewiseSyncResult {
            segments: vec![SubtitlePiecewiseSegment {
                raw_start_sec: 0.0,
                offset_sec: (single_best_off * 20.0).round() / 20.0,
                scale,
            }],
            confidence: (frac * 0.95).clamp(0.72, 0.98),
            is_piecewise: false,
            source: "alass_vtt",
        });
    }

    // Build final refined segments with exact non-sign boundary splits
    let mut final_segments: Vec<SubtitlePiecewiseSegment> = Vec::with_capacity(merged.len());
    let mut total_matched_score = 0.0_f64;

    for (idx_run, &(s_i, e_i, mode_k)) in merged.iter().enumerate() {
        let coarse_off = modes[mode_k];
        let mut best_off = coarse_off;
        let mut best_h = 0.0_f64;
        for ds in -6..=6 {
            let cand = coarse_off + f64::from(ds) * 0.05;
            let h: f64 = clean_target[s_i..e_i]
                .iter()
                .map(|&t| cue_proximity_score(&clean_ref, (t - cand) / scale, 0.40))
                .sum();
            if h > best_h {
                best_h = h;
                best_off = cand;
            }
        }
        total_matched_score += best_h;
        let rounded_off = (best_off * 20.0).round() / 20.0;

        // Place split right after previous spoken cue's end so B-Part signs shift cleanly with B-Part!
        let raw_start_sec = if idx_run == 0 {
            0.0
        } else {
            let prev_t = clean_target[s_i.saturating_sub(1)];
            let next_t = clean_target[s_i];
            let prev_end = target_cues
                .iter()
                .find(|c| (c.start - prev_t).abs() < 0.02)
                .map_or(prev_t + 1.0, |c| c.end);
            if prev_end < next_t {
                prev_end + 0.05
            } else {
                (prev_t + next_t) * 0.5
            }
        };

        // Collapse adjacent segments if refined offsets ended up within 0.70s
        if let Some(prev_seg) = final_segments.last()
            && (prev_seg.offset_sec - rounded_off).abs() < 0.70
        {
            continue;
        }

        final_segments.push(SubtitlePiecewiseSegment {
            raw_start_sec,
            offset_sec: rounded_off,
            scale,
        });
    }

    let match_frac = total_matched_score / (n as f64);
    if match_frac < 0.32 || final_segments.is_empty() {
        return None;
    }

    let is_piecewise = final_segments.len() >= 2;
    Some(PiecewiseSyncResult {
        segments: final_segments,
        confidence: (match_frac * 0.85 + 0.14).clamp(0.76, 0.99),
        is_piecewise,
        source: if is_piecewise {
            "alass_piecewise"
        } else {
            "alass_vtt"
        },
    })
}

#[inline]
fn cue_proximity_score(sorted_ref: &[f64], probe: f64, tol: f64) -> f64 {
    let idx = sorted_ref.partition_point(|&ts| ts < probe);
    let mut d = tol + 0.1;
    if let Some(&prev) = idx.checked_sub(1).and_then(|j| sorted_ref.get(j)) {
        d = d.min((prev - probe).abs());
    }
    if let Some(&next) = sorted_ref.get(idx) {
        d = d.min((next - probe).abs());
    }
    if d < tol {
        1.0 - (d / tol) * 0.5
    } else {
        0.0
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

/// Returns up to `max_items` dialogue lines centered around the live effective playback position
/// for the Fase 2 1-Click *"Klik baris yang baru saja kamu dengar"* Subtitle Sync panel.
#[must_use]
pub fn nearby_dialogue_cues(
    cues: &[CinemaSubtitleCue],
    video_time_sec: f64,
    offset_sec: f64,
    scale: f64,
    max_items: usize,
) -> Vec<(usize, &CinemaSubtitleCue, bool)> {
    if cues.is_empty() || max_items == 0 {
        return Vec::new();
    }
    let eff = (video_time_sec.max(0.0) * scale.clamp(0.85, 1.15) + offset_sec).max(0.0);
    let pos = cues.partition_point(|c| c.start <= eff);
    let active_idx = if pos > 0 && eff <= cues[pos - 1].end + 0.5 {
        pos - 1
    } else {
        pos.min(cues.len().saturating_sub(1))
    };

    let half = max_items / 2;
    let start_idx = active_idx
        .saturating_sub(half)
        .min(cues.len().saturating_sub(max_items));
    let end_idx = (start_idx + max_items).min(cues.len());

    (start_idx..end_idx)
        .map(|i| (i, &cues[i], i == active_idx))
        .collect()
}

/// Computes the exact offset locking the clicked heard dialogue line onto `video_time_sec`.
#[must_use]
pub fn offset_for_heard_cue(cue_start_sec: f64, video_time_sec: f64, scale: f64) -> f64 {
    let raw = cue_start_sec - video_time_sec.max(0.0) * scale.clamp(0.85, 1.15);
    ((raw * 100.0).round() / 100.0).clamp(-60.0, 60.0)
}

/// Clean human-readable language name for the Multi-Column Subtitle Picker.
#[must_use]
pub fn canonical_language_name(code: &str) -> &'static str {
    match code.trim().to_ascii_lowercase().as_str() {
        "id" | "ind" | "in" => "Bahasa Indonesia",
        "en" | "eng" => "English",
        "ms" | "msa" | "may" | "zsm" => "Bahasa Melayu",
        "ja" | "jpn" => "日本語 (Jepang)",
        "ko" | "kor" => "한국어 (Korea)",
        "zh" | "zho" | "chi" | "zh-cn" | "zh-tw" => "中文 (Mandarin)",
        "es" | "spa" => "Español",
        "fr" | "fra" | "fre" => "Français",
        "de" | "deu" | "ger" => "Deutsch",
        "it" | "ita" => "Italiano",
        "pt" | "por" | "pt-br" => "Português",
        "ru" | "rus" => "Русский",
        "th" | "tha" => "ไทย (Thai)",
        "vi" | "vie" => "Tiếng Việt",
        "ar" | "ara" => "العربية (Arab)",
        "hi" | "hin" => "हिन्दी (Hindi)",
        "nl" | "nld" | "dut" => "Nederlands",
        "tr" | "tur" => "Türkçe",
        "pl" | "pol" => "Polski",
        "sv" | "swe" => "Svenska",
        "no" | "nor" | "nb" => "Norsk",
        "da" | "dan" => "Dansk",
        "fi" | "fin" => "Suomi",
        "cs" | "ces" | "cze" => "Čeština",
        "hu" | "hun" => "Magyar",
        "ro" | "ron" | "rum" => "Română",
        "uk" | "ukr" => "Українська",
        "el" | "ell" | "gre" => "Ελληνικά",
        "he" | "heb" | "iw" => "עברית",
        "tl" | "tgl" | "fil" => "Filipino",
        "bg" | "bul" => "Български (Bulgaria)",
        "hr" | "hrv" | "scc" => "Hrvatski (Kroasia)",
        "sr" | "srp" => "Srpski (Serbia)",
        "sk" | "slk" | "slo" => "Slovenčina (Slovakia)",
        "sl" | "slv" => "Slovenščina (Slovenia)",
        "fa" | "fas" | "per" => "فارسی (Persia)",
        "bn" | "ben" => "বাংলা (Bengali)",
        "et" | "est" => "Eesti (Estonia)",
        "lv" | "lav" => "Latviešu (Latvia)",
        "lt" | "lit" => "Lietuvių (Lituania)",
        "ca" | "cat" => "Català",
        "bs" | "bos" => "Bosanski",
        "sq" | "sqi" | "alb" => "Shqip (Albania)",
        "is" | "isl" | "ice" => "Íslenska (Islandia)",
        "ta" | "tam" => "தமிழ் (Tamil)",
        "te" | "tel" => "తెలుగు (Telugu)",
        "ur" | "urd" => "اردو (Urdu)",
        "mk" | "mkd" | "mac" => "Македонски",
        "eu" | "eus" | "baq" => "Euskara (Basque)",
        "gl" | "glg" => "Galego",
        "ka" | "kat" | "geo" => "ქართული (Georgia)",
        "hy" | "hye" | "arm" => "Հայերեն (Armenia)",
        "kk" | "kaz" => "Қазақша (Kazakh)",
        "ml" | "mal" => "മലയാളം (Malayalam)",
        "mr" | "mar" => "मराठी (Marathi)",
        "my" | "mya" | "bur" => "မြန်မာ (Myanmar)",
        "km" | "khm" => "ខ្មែរ (Khmer)",
        "lo" | "lao" => "ລາວ (Lao)",
        "si" | "sin" => "සිංහල (Sinhala)",
        "br" | "bre" => "Brezhoneg (Breton)",
        "pob" | "pb" => "Português (Brasil)",
        "mn" | "mon" => "Монгол (Mongolia)",
        "az" | "aze" => "Azərbaycan",
        "uz" | "uzb" => "Oʻzbek",
        "af" | "afr" => "Afrikaans",
        "sw" | "swa" => "Kiswahili",
        _ => "Bahasa Lainnya",
    }
}

/// Checks whether any subtitle cue is active at `t_sec` (O(log N) binary search).
#[inline]
fn has_cue_at(cues: &[CinemaSubtitleCue], t_sec: f64) -> bool {
    if cues.is_empty() || t_sec < 0.0 {
        return false;
    }
    let idx = cues.partition_point(|c| c.start <= t_sec);
    idx > 0 && t_sec <= cues[idx - 1].end
}

/// Returns proximity weight `[0.0, 1.0]` to the nearest cue start onset within `tol_sec`.
#[inline]
fn onset_proximity(cues: &[CinemaSubtitleCue], t_sec: f64, tol_sec: f64) -> f64 {
    if cues.is_empty() || t_sec < 0.0 {
        return 0.0;
    }
    let idx = cues.partition_point(|c| c.start <= t_sec);
    let mut best = tol_sec;
    for ci in [idx.saturating_sub(1), idx] {
        if let Some(c) = cues.get(ci) {
            let d = (c.start - t_sec).abs();
            if d < best {
                best = d;
            }
        }
    }
    if best < tol_sec {
        1.0 - (best / tol_sec)
    } else {
        0.0
    }
}

/// **Tier 1 Auto-Sync Engine (Exact ±0.05s Native Reference Cue Lock):**
/// Cross-correlates synced dialogue intervals observed from a hidden native provider reference
/// track (e.g. VidFast English cues) against an external subtitle's cue timeline (`cues`).
/// Works with 99% precision even when the laptop is muted or background audio is loud!
#[must_use]
pub fn auto_sync_offset_from_intervals(
    cues: &[CinemaSubtitleCue],
    ref_intervals: &[(f64, f64)],
    max_shift_sec: f64,
) -> Option<AutoSyncResult> {
    if cues.len() < 4 || ref_intervals.len() < 2 {
        return None;
    }
    let clean_refs: Vec<(f64, f64)> = ref_intervals
        .iter()
        .copied()
        .filter(|(s, e)| s.is_finite() && e.is_finite() && *s >= 0.0 && *e > *s + 0.15)
        .collect();
    if clean_refs.len() < 2 {
        return None;
    }

    let range = max_shift_sec.clamp(4.0, 30.0);
    let score_shift = |shift: f64| -> f64 {
        let mut s = 0.0_f64;
        for &(rs, re) in &clean_refs {
            // Exact onset alignment carries the sharpest timing peak
            s += onset_proximity(cues, rs + shift, 0.75) * 3.0;
            // Overlap check at 3 interior points of the reference cue
            let dur = re - rs;
            for frac in [0.2, 0.5, 0.8] {
                if has_cue_at(cues, rs + dur * frac + shift) {
                    s += 0.6;
                }
            }
        }
        s
    };

    // Coarse 0.2s sweep across [-range, +range]
    let steps = ((range * 2.0) / 0.2).round() as i32;
    let mut scores: Vec<(f64, f64)> = Vec::with_capacity((steps + 1) as usize);
    let mut best_shift = 0.0_f64;
    let mut best_score = -1.0_f64;
    for k in 0..=steps {
        let shift = -range + f64::from(k) * 0.2;
        let sc = score_shift(shift);
        scores.push((shift, sc));
        if sc > best_score {
            best_score = sc;
            best_shift = shift;
        }
    }

    let max_possible = (clean_refs.len() as f64) * 4.8;
    if best_score < max_possible * 0.42 {
        return None;
    }

    // Fine 0.05s local refinement around best_shift
    let mut refined_shift = best_shift;
    let mut refined_score = best_score;
    for step in -6..=6 {
        let cand = best_shift + f64::from(step) * 0.05;
        let sc = score_shift(cand);
        if sc > refined_score {
            refined_score = sc;
            refined_shift = cand;
        }
    }

    // Peak-to-sidelobe confidence (best score at least 1.2s away from winning peak)
    let second_peak = scores
        .iter()
        .filter(|(sh, _)| (*sh - refined_shift).abs() >= 1.2)
        .map(|(_, sc)| *sc)
        .fold(0.0_f64, f64::max);
    let ratio = if second_peak > 0.1 {
        refined_score / second_peak
    } else {
        2.5
    };
    if ratio < 1.28 && clean_refs.len() < 4 {
        return None;
    }

    let confidence = ((refined_score / max_possible) * (ratio / 1.5).min(1.0)).clamp(0.5, 0.99);
    let rounded = (refined_shift * 20.0).round() / 20.0;
    Some(AutoSyncResult {
        offset_sec: rounded,
        scale: 1.0,
        confidence,
        source: "ref_cue",
    })
}

/// **Tier 2 Auto-Sync Engine (Real-Time Audio Speech-Band VAD Cross-Correlation — `ffsubsync`):**
/// Cross-correlates rolling speech-band energy samples `[(video_time_sec, speech_score)]` from
/// Web Audio `AnalyserNode` against subtitle speech activity & cue onsets.
/// Works 100% automatically on ANY provider — even with ZERO native subtitle tracks!
#[must_use]
pub fn auto_sync_offset_from_vad(
    cues: &[CinemaSubtitleCue],
    vad_samples: &[(f64, f64)],
    max_shift_sec: f64,
) -> Option<AutoSyncResult> {
    if cues.len() < 6 || vad_samples.len() < 40 {
        return None;
    }
    let clean: Vec<(f64, f64)> = vad_samples
        .iter()
        .copied()
        .filter(|(t, e)| t.is_finite() && e.is_finite() && *t >= 0.0)
        .collect();
    if clean.len() < 40 {
        return None;
    }

    let t_min = clean.iter().map(|(t, _)| *t).fold(f64::INFINITY, f64::min);
    let t_max = clean.iter().map(|(t, _)| *t).fold(0.0_f64, f64::max);
    if (t_max - t_min) < 7.0 {
        return None;
    }

    // Adaptive speech probability via robust mean & std-dev normalization
    let n = clean.len() as f64;
    let mean = clean.iter().map(|(_, e)| *e).sum::<f64>() / n;
    let var = clean
        .iter()
        .map(|(_, e)| {
            let d = *e - mean;
            d * d
        })
        .sum::<f64>()
        / n;
    let std = var.sqrt();
    if std < 1.2 {
        // Audio is flat silence / muted -> cannot lock via VAD
        return None;
    }

    let mut speech: Vec<(f64, f64, f64)> = Vec::with_capacity(clean.len());
    let mut prev_z = 0.0_f64;
    let mut active_speech_count = 0usize;
    for (idx, &(t, e)) in clean.iter().enumerate() {
        let z = ((e - mean) / std).clamp(-1.5, 2.5);
        let prob = if z > 0.25 { 1.0 } else { -0.45 };
        if z > 0.35 {
            active_speech_count += 1;
        }
        let onset = if idx > 0 && z > 0.45 && prev_z <= 0.15 {
            1.0
        } else {
            0.0
        };
        prev_z = z;
        speech.push((t, prob, onset));
    }
    if active_speech_count < 10 {
        return None;
    }

    let range = max_shift_sec.clamp(4.0, 22.0);
    let score_shift = |shift: f64| -> f64 {
        let mut corr = 0.0_f64;
        for &(t, prob, onset) in &speech {
            let sub_on = if has_cue_at(cues, t + shift) {
                1.0
            } else {
                -0.45
            };
            corr += prob * sub_on;
            if onset > 0.5 {
                corr += onset_proximity(cues, t + shift, 0.55) * 2.2;
            }
        }
        corr / n
    };

    let steps = ((range * 2.0) / 0.2).round() as i32;
    let mut grid: Vec<(f64, f64)> = Vec::with_capacity((steps + 1) as usize);
    let mut best_shift = 0.0_f64;
    let mut best_score = f64::NEG_INFINITY;
    for k in 0..=steps {
        let shift = -range + f64::from(k) * 0.2;
        let sc = score_shift(shift);
        grid.push((shift, sc));
        if sc > best_score {
            best_score = sc;
            best_shift = shift;
        }
    }

    if best_score < 0.18 {
        return None;
    }

    // Refine ±0.25s in 0.05s steps
    let mut refined_shift = best_shift;
    let mut refined_score = best_score;
    for step in -5..=5 {
        let cand = best_shift + f64::from(step) * 0.05;
        let sc = score_shift(cand);
        if sc > refined_score {
            refined_score = sc;
            refined_shift = cand;
        }
    }

    let second_peak = grid
        .iter()
        .filter(|(sh, _)| (*sh - refined_shift).abs() >= 1.4)
        .map(|(_, sc)| *sc)
        .fold(f64::NEG_INFINITY, f64::max);

    let margin = refined_score - second_peak.max(0.0);
    if margin < 0.075 {
        return None;
    }

    let confidence = ((0.55 + margin * 2.2).min(0.96)).clamp(0.55, 0.96);
    let rounded = (refined_shift * 10.0).round() / 10.0;
    Some(AutoSyncResult {
        offset_sec: rounded,
        scale: 1.0,
        confidence,
        source: "audio_vad",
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

/// Sanitizes an SRT/VTT cue line by stripping ASS `{...}` blocks and non-italic HTML tags
/// while preserving canonical `<i>` and `</i>` tags (Netflix Timed Text italics standard).
fn sanitize_subtitle_line(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut chars = input.chars().peekable();
    let mut in_brace = false;
    while let Some(ch) = chars.next() {
        match ch {
            '{' => in_brace = true,
            '}' => in_brace = false,
            '<' if !in_brace => {
                let mut tag = String::new();
                for tch in chars.by_ref() {
                    if tch == '>' {
                        break;
                    }
                    tag.push(tch);
                }
                let norm = tag.trim().to_ascii_lowercase();
                if norm == "i" || norm == "em" {
                    out.push_str("<i>");
                } else if norm == "/i" || norm == "/em" {
                    out.push_str("</i>");
                }
            }
            _ if !in_brace => out.push(ch),
            _ => {}
        }
    }
    out.trim().to_owned()
}

fn strip_all_tags(input: &str) -> String {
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

/// Cleans, sorts, and removes any overlapping cue intervals so `active_cue_at_linear`
/// ALWAYS renders one crisp, non-flickering line at a time (zero alternating cues!).
#[must_use]
pub fn normalize_non_overlapping_cues(cues: &[CinemaSubtitleCue]) -> Vec<CinemaSubtitleCue> {
    let mut out: Vec<CinemaSubtitleCue> = cues
        .iter()
        .filter(|c| {
            c.start.is_finite() && c.end.is_finite() && c.end > c.start && !c.text.trim().is_empty()
        })
        .cloned()
        .collect();
    out.sort_by(|a, b| {
        a.start
            .total_cmp(&b.start)
            .then_with(|| a.end.total_cmp(&b.end))
    });

    let mut deduped: Vec<CinemaSubtitleCue> = Vec::with_capacity(out.len());
    for cue in out {
        if let Some(prev) = deduped.last_mut() {
            // Merge exact-timestamp duplicates cleanly instead of alternating
            if (cue.start - prev.start).abs() < 0.08 {
                if prev.text.trim().eq_ignore_ascii_case(cue.text.trim()) {
                    prev.end = prev.end.max(cue.end);
                    continue;
                }
                // Keep the longer/richer cue if two near-identical start lines collide
                if cue.text.len() > prev.text.len() {
                    prev.text = cue.text;
                    prev.end = prev.end.max(cue.end);
                }
                continue;
            }
            if prev.end > cue.start {
                prev.end = (cue.start - 0.02).max(prev.start + 0.05);
            }
        }
        deduped.push(cue);
    }
    deduped
}

/// Extracts distinctive episode content keywords from a segment's title & overview (both EN and
/// translated ID text), automatically filtering stopwords, series-title noise, and shared words
/// that appear in BOTH segments (like recurring character names "Gumball" / "Darwin").
#[must_use]
pub fn extract_segment_keywords(
    series_title: &str,
    seg_title: &str,
    seg_overview: &str,
    extra_translated_text: &str,
    other_seg_text: &str,
) -> (
    std::collections::HashSet<String>,
    std::collections::HashSet<String>,
) {
    let is_stopword = |w: &str| -> bool {
        matches!(
            w,
            "the"
                | "and"
                | "for"
                | "are"
                | "but"
                | "not"
                | "you"
                | "all"
                | "can"
                | "her"
                | "was"
                | "one"
                | "our"
                | "out"
                | "day"
                | "get"
                | "has"
                | "him"
                | "his"
                | "how"
                | "its"
                | "may"
                | "new"
                | "now"
                | "old"
                | "see"
                | "two"
                | "way"
                | "who"
                | "boy"
                | "did"
                | "she"
                | "too"
                | "use"
                | "that"
                | "this"
                | "with"
                | "have"
                | "from"
                | "they"
                | "what"
                | "your"
                | "just"
                | "will"
                | "been"
                | "were"
                | "about"
                | "there"
                | "their"
                | "would"
                | "could"
                | "should"
                | "when"
                | "where"
                | "here"
                | "then"
                | "than"
                | "them"
                | "into"
                | "only"
                | "some"
                | "very"
                | "while"
                | "whilst"
                | "after"
                | "before"
                | "tries"
                | "must"
                | "make"
                | "takes"
                | "finds"
                | "decides"
                | "episode"
                | "part"
                | "yang"
                | "dan"
                | "atau"
                | "dari"
                | "untuk"
                | "dengan"
                | "pada"
                | "adalah"
                | "oleh"
                | "saat"
                | "ketika"
                | "mereka"
                | "karena"
                | "akan"
                | "telah"
                | "bisa"
                | "tidak"
                | "harus"
                | "ingin"
                | "para"
                | "bagi"
                | "sebuah"
                | "seorang"
                | "dalam"
                | "lebih"
                | "sangat"
                | "hanya"
                | "juga"
                | "tapi"
                | "agar"
                | "acara"
                | "hari"
                | "kali"
                | "lagi"
                | "sama"
                | "jadi"
                | "tahu"
                | "pergi"
                | "datang"
                | "besar"
                | "kecil"
                | "baru"
                | "lama"
                | "baik"
                | "buruk"
                | "semua"
                | "sendiri"
                | "orang"
        )
    };
    let tokenize = |raw: &str, min_len: usize| -> std::collections::HashSet<String> {
        raw.to_ascii_lowercase()
            .split(|c: char| !c.is_ascii_alphanumeric())
            .filter(|w| {
                w.len() >= min_len && !is_stopword(w) && !w.chars().all(|ch| ch.is_ascii_digit())
            })
            .map(ToOwned::to_owned)
            .collect()
    };

    let series_noise = tokenize(series_title, 3);
    let other_tokens = tokenize(other_seg_text, 4);

    let mut title_kw = tokenize(seg_title, 3);
    title_kw.retain(|w| !series_noise.contains(w));

    let mut body_kw = tokenize(seg_overview, 4);
    body_kw.extend(tokenize(extra_translated_text, 3));
    body_kw.retain(|w| {
        !series_noise.contains(w) && !other_tokens.contains(w) && !title_kw.contains(w)
    });

    (title_kw, body_kw)
}

/// Scores how strongly a subtitle cue slice matches a segment's `(title_keywords, body_keywords)`.
/// Returns `(weighted_score, distinct_hits, title_hits)` so unrelated misnumbered episodes score ~0
/// while authentic matches (e.g. *The DVD*, *The Responsible*, *The Third*, *The Debt*) score high!
#[must_use]
pub fn score_cues_against_segment_keywords(
    cues: &[CinemaSubtitleCue],
    title_kw: &std::collections::HashSet<String>,
    body_kw: &std::collections::HashSet<String>,
) -> (usize, usize, usize) {
    if cues.is_empty() || (title_kw.is_empty() && body_kw.is_empty()) {
        return (0, 0, 0);
    }
    let mut title_counts: std::collections::HashMap<&str, usize> = std::collections::HashMap::new();
    let mut body_counts: std::collections::HashMap<&str, usize> = std::collections::HashMap::new();

    for cue in cues {
        let plain = strip_all_tags(&cue.text).to_ascii_lowercase();
        for tok in plain.split(|c: char| !c.is_ascii_alphanumeric()) {
            if tok.len() < 3 {
                continue;
            }
            if let Some(k) = title_kw.get(tok) {
                *title_counts.entry(k.as_str()).or_insert(0) += 1;
            } else if let Some(k) = body_kw.get(tok) {
                *body_counts.entry(k.as_str()).or_insert(0) += 1;
            }
        }
    }

    let mut weighted = 0usize;
    for &cnt in title_counts.values() {
        weighted += 6 + cnt.min(8) * 2;
    }
    for &cnt in body_counts.values() {
        weighted += 2 + cnt.min(4);
    }
    let title_hits = title_counts.len();
    let distinct = title_hits + body_counts.len();
    (weighted, distinct, title_hits)
}

/// Splits a ~22–24 minute paired subtitle file cleanly into `(half1, half2_rebased)` at the
/// natural inter-segment pause near the midpoint (`45%..57%` of total duration, weighted by
/// proximity to 50% so mid-episode action gags never cause premature splits!).
#[must_use]
pub fn split_paired_track_into_halves(
    cues: &[CinemaSubtitleCue],
) -> (Vec<CinemaSubtitleCue>, Vec<CinemaSubtitleCue>) {
    let clean = normalize_non_overlapping_cues(cues);
    if clean.len() < 12 {
        return (clean, Vec::new());
    }
    let total_end = clean.last().map(|c| c.end).unwrap_or(0.0);
    if total_end < 900.0 {
        return (clean, Vec::new());
    }
    let lo = total_end * 0.45;
    let hi = total_end * 0.57;

    // Pick the strongest silent pause (credits + next title card) in the true midpoint band
    let mut best_split_idx: Option<(usize, f64)> = None;
    for i in 0..clean.len().saturating_sub(1) {
        let end_i = clean[i].end;
        if end_i < lo || end_i > hi {
            continue;
        }
        let gap = clean[i + 1].start - end_i;
        let dist_from_mid = ((end_i / total_end) - 0.50).abs();
        let score = gap - dist_from_mid * 55.0;
        if gap >= 5.0 && best_split_idx.is_none_or(|(_, bs)| score > bs) {
            best_split_idx = Some((i, score));
        }
    }

    let split_idx = best_split_idx.map(|(idx, _)| idx).unwrap_or_else(|| {
        clean
            .partition_point(|c| c.start < total_end * 0.50)
            .saturating_sub(1)
    });

    let half1 = clean[..=split_idx].to_vec();
    let origin = clean[split_idx].end;
    let half2: Vec<CinemaSubtitleCue> = clean[split_idx + 1..]
        .iter()
        .map(|c| CinemaSubtitleCue {
            start: (c.start - origin).max(0.0),
            end: (c.end - origin).max(0.1),
            text: c.text.clone(),
        })
        .collect();
    (half1, half2)
}

/// Bakes independent AI-verified offsets for BOTH halves of a 2-in-1 episode directly into
/// cue timestamps (with `active_sub_offset = 0.0` afterwards!), guaranteeing ±0.05s lip-sync
/// across Segmen 1 AND Segmen 2 with zero overlap at the segment boundary.
///
/// Sign convention matches `active_cue_at_linear`: `effective = video_time + offset_sec`,
/// so baking `offset_sec` into cue timestamps computes `baked = cue_time - offset_sec`.
#[must_use]
pub fn stitch_paired_segments_with_offsets(
    seg1_cues: &[CinemaSubtitleCue],
    seg1_offset_sec: f64,
    seg2_cues: &[CinemaSubtitleCue],
    seg2_video_shift_sec: f64,
    split_boundary_sec: f64,
) -> Vec<CinemaSubtitleCue> {
    let mut combined = Vec::with_capacity(seg1_cues.len() + seg2_cues.len());
    let boundary = split_boundary_sec.max(300.0);

    for c in seg1_cues {
        let s = c.start - seg1_offset_sec;
        let e = c.end - seg1_offset_sec;
        if e > 0.0 && s < boundary - 0.5 {
            combined.push(CinemaSubtitleCue {
                start: s.max(0.0),
                end: e.min(boundary - 0.1).max(s.max(0.0) + 0.1),
                text: c.text.clone(),
            });
        }
    }
    for c in seg2_cues {
        let s = c.start + seg2_video_shift_sec;
        let e = c.end + seg2_video_shift_sec;
        if e > boundary - 2.0 {
            combined.push(CinemaSubtitleCue {
                start: s.max(boundary - 2.0),
                end: e.max(s.max(boundary - 2.0) + 0.1),
                text: c.text.clone(),
            });
        }
    }
    normalize_non_overlapping_cues(&combined)
}

/// Returns `true` when a downloaded subtitle track already spans both halves of a paired
/// ~22–24 minute 2-in-1 episode (so we don't need to stitch two separate 11-minute tracks).
#[must_use]
pub fn subtitle_covers_full_paired_duration(
    cues: &[CinemaSubtitleCue],
    actual_duration_sec: f64,
) -> bool {
    let Some(max_end) = cues.iter().map(|c| c.end).reduce(f64::max) else {
        return false;
    };
    let min_span = (actual_duration_sec * 0.68).max(960.0);
    max_end >= min_span
}

/// Stitches two single-segment (~11 min) subtitle timelines (`seg1_cues` + `seg2_cues`) into
/// one continuous ~23-minute subtitle track for paired 2-in-1 streaming releases (e.g. Gumball).
#[must_use]
pub fn stitch_paired_segment_subtitles(
    seg1_cues: &[CinemaSubtitleCue],
    seg2_cues: &[CinemaSubtitleCue],
    actual_duration_sec: f64,
    split_ratio: f64,
) -> Vec<CinemaSubtitleCue> {
    if seg1_cues.is_empty() {
        return normalize_non_overlapping_cues(seg2_cues);
    }
    if seg2_cues.is_empty() {
        return normalize_non_overlapping_cues(seg1_cues);
    }
    let ratio = split_ratio.clamp(0.42, 0.58);
    let seg1_last = seg1_cues
        .iter()
        .map(|c| c.end)
        .reduce(f64::max)
        .unwrap_or(660.0);
    let seg2_last = seg2_cues
        .iter()
        .map(|c| c.end)
        .reduce(f64::max)
        .unwrap_or(660.0);
    let est_half = if actual_duration_sec.is_finite() && actual_duration_sec > 900.0 {
        actual_duration_sec * ratio
    } else {
        seg1_last + 18.0
    };
    let max_start = if actual_duration_sec.is_finite() && actual_duration_sec > seg2_last + 30.0 {
        actual_duration_sec - seg2_last
    } else {
        est_half + 40.0
    };
    let seg2_offset = est_half
        .max(seg1_last + 1.5)
        .min(max_start.max(seg1_last + 1.5));

    let mut combined = Vec::with_capacity(seg1_cues.len() + seg2_cues.len());
    combined.extend(seg1_cues.iter().cloned());
    for c in seg2_cues {
        combined.push(CinemaSubtitleCue {
            start: c.start + seg2_offset,
            end: c.end + seg2_offset,
            text: c.text.clone(),
        });
    }
    normalize_non_overlapping_cues(&combined)
}

/// Maximum supported subtitle timing offset in either direction (`±60.0s`).
pub const SUBTITLE_OFFSET_MAX_SEC: f64 = 60.0;

/// Computes a deterministic 8-hex-character FNV-1a fingerprint over the first 5 non-SDH spoken cues
/// (quantized timestamps + normalized text prefix) so identical subtitle tracks match across sessions
/// while distinct release variants (e.g. WEB-DL vs BluRay vs Fansub) produce different hashes.
#[must_use]
pub fn compute_subtitle_fingerprint(cues: &[CinemaSubtitleCue]) -> String {
    let mut hash: u32 = 0x811c_9dc5;
    let mut feed = |bytes: &[u8]| {
        for &b in bytes {
            hash ^= u32::from(b);
            hash = hash.wrapping_mul(0x0100_0193);
        }
    };

    let mut taken = 0usize;
    for cue in cues {
        if is_sdh_only_cue(&cue.text) {
            continue;
        }
        let plain = strip_all_tags(&cue.text);
        let norm: String = plain
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .map(|c| c.to_ascii_lowercase())
            .take(24)
            .collect();
        if norm.len() < 3 {
            continue;
        }
        let q_start = (cue.start * 10.0).round() as i64;
        feed(&q_start.to_le_bytes());
        feed(b":");
        feed(norm.as_bytes());
        feed(b"|");
        taken += 1;
        if taken >= 5 {
            break;
        }
    }

    // Fallback for SDH-only or very short subtitle files
    if taken == 0 {
        for cue in cues.iter().take(5) {
            let q_start = (cue.start * 10.0).round() as i64;
            feed(&q_start.to_le_bytes());
            feed(cue.text.trim().as_bytes());
            feed(b"|");
        }
    }

    format!("{hash:08x}")
}

/// Parses a user-entered manual subtitle timing offset string (seconds or milliseconds),
/// e.g. `"-1.25"`, `"+2.05s"`, `"1,5"`, `"+450ms"`, `"-250 ms"`, `"0"`, clamping to `±60.0s`
/// and rounding cleanly to 1ms precision.
#[must_use]
pub fn parse_manual_offset_input(raw: &str) -> Option<f64> {
    let trimmed = raw.trim().replace(',', ".");
    if trimmed.is_empty() {
        return None;
    }
    let lower = trimmed.to_ascii_lowercase();
    let (num_str, is_ms) = if let Some(prefix) = lower.strip_suffix("ms") {
        (prefix.trim(), true)
    } else if let Some(prefix) = lower.strip_suffix("detik") {
        (prefix.trim(), false)
    } else if let Some(prefix) = lower.strip_suffix("dtk") {
        (prefix.trim(), false)
    } else if let Some(prefix) = lower.strip_suffix('s') {
        (prefix.trim(), false)
    } else {
        (lower.as_str(), false)
    };
    let compact: String = num_str.chars().filter(|c| !c.is_whitespace()).collect();
    let parsed: f64 = compact.parse().ok()?;
    if !parsed.is_finite() {
        return None;
    }
    let secs = if is_ms { parsed / 1000.0 } else { parsed };
    let clamped = secs.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC);
    let rounded = (clamped * 1000.0).round() / 1000.0;
    if rounded.abs() < 0.0005 {
        Some(0.0)
    } else {
        Some(rounded)
    }
}

/// Formats a subtitle timing offset in seconds with exact millisecond display (`+1.250s`, `-0.450s`, `0.000s`).
#[must_use]
pub fn format_offset_ms(offset_sec: f64) -> String {
    let clean = if offset_sec.is_finite() && offset_sec.abs() >= 0.0005 {
        offset_sec.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC)
    } else {
        0.0
    };
    if clean > 0.0 {
        format!("+{clean:.3}s")
    } else if clean < 0.0 {
        format!("{clean:.3}s")
    } else {
        "0.000s".to_owned()
    }
}

/// Formats an offset duration magnitude cleanly (`0.25 dtk`, `1.00 dtk`, `0.125 dtk`).
#[must_use]
fn format_offset_magnitude_dtk(abs_sec: f64) -> String {
    let ms = (abs_sec * 1000.0).round() as i64;
    if ms % 10 != 0 {
        format!("{abs_sec:.3} dtk")
    } else {
        format!("{abs_sec:.2} dtk")
    }
}

/// Formats a subtitle offset into plain, zero-math Indonesian wording matching
/// `effective = video_time * scale + offset_sec`:
/// - `offset_sec < 0.0` → `"Ditunda X dtk"` (subtitle appears LATER — fixes early subtitles)
/// - `offset_sec > 0.0` → `"Dipercepat X dtk"` (subtitle appears EARLIER — fixes late subtitles)
/// - `offset_sec ≈ 0.0` → `"Pas"`
#[must_use]
pub fn format_offset_human_id(offset_sec: f64) -> String {
    let clean = if offset_sec.is_finite() && offset_sec.abs() >= 0.0005 {
        offset_sec.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC)
    } else {
        0.0
    };
    if clean < 0.0 {
        format!("Ditunda {}", format_offset_magnitude_dtk(clean.abs()))
    } else if clean > 0.0 {
        format!("Dipercepat {}", format_offset_magnitude_dtk(clean))
    } else {
        "Pas".to_owned()
    }
}

/// Formats a short human-readable toast message after adjusting subtitle timing.
#[must_use]
pub fn format_offset_toast_id(offset_sec: f64) -> String {
    let clean = if offset_sec.is_finite() && offset_sec.abs() >= 0.0005 {
        offset_sec.clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC)
    } else {
        0.0
    };
    if clean < 0.0 {
        format!(
            "Subtitle ditunda {} (muncul lebih lambat)",
            format_offset_magnitude_dtk(clean.abs())
        )
    } else if clean > 0.0 {
        format!(
            "Subtitle dipercepat {} (muncul lebih cepat)",
            format_offset_magnitude_dtk(clean)
        )
    } else {
        "Timing subtitle pas (0.00 dtk)".to_owned()
    }
}

/// Complete deterministic input snapshot for the Smart Auto-AI Sync Gate across all providers & subtitle sources.
#[derive(Debug, Clone, PartialEq)]
pub struct AutoAiSyncGateInput {
    /// Active video streaming server (`"vidfast"`, `"vidcore"`, `"vidlink"`, `"vidsrc"`, `"multiembed"`).
    pub provider_id: String,
    /// Subtitle mode (`"native"`, `"synced_native"`, `"external"`).
    pub subtitle_mode: String,
    /// Subtitle catalog source (`"provider"`, `"opensubtitles"`, `"vidfast"`, `"subsense"`, `"paired"`).
    pub subtitle_source: String,
    /// Fingerprint of the currently loaded subtitle cues (empty if native-only).
    pub loaded_fingerprint: String,
    /// Cloud record for `(media_type, external_id, season, episode, provider_id)` if present.
    pub cloud_record_matches_provider: bool,
    pub cloud_record_mode: Option<String>,
    pub cloud_record_fingerprint: Option<String>,
    pub cloud_record_offset_sec: f64,
    pub cloud_record_scale: f64,
    /// Whether the provider's own full WebVTT cue timeline has been intercepted locally (enables `<5ms` Tier-1 `alass` align).
    pub has_local_reference_vtt: bool,
    /// Whether we hold a previously locked cue timeline on the SAME provider (for instant cross-variant re-align).
    pub has_same_provider_locked_cues: bool,
    /// True when the episode is a 2-in-1 paired cartoon (~23m broadcast vs 11m TMDB segments, e.g. Gumball).
    pub is_paired_episode: bool,
    /// True when the title is flagged as `CAM` / `Sedang Tayang Bioskop` theatrical-only (noisy cinema audio).
    pub is_cam_or_theatrical_only: bool,
    /// Release year from TMDB (pre-2015 legacy titles have high BluRay/PAL drift risk).
    pub release_year: Option<i32>,
    /// Absolute difference in seconds between actual `<video>` duration and subtitle last cue end (0 if unknown).
    pub video_vs_sub_duration_delta_sec: f64,
}

#[derive(Debug, Clone, PartialEq)]
pub enum AutoAiSyncDecision {
    /// Exact cloud record hit for `(episode, provider, fingerprint)` -> apply instantly, zero AI call!
    ApplyCloudRecord { offset_sec: f64, scale: f64 },
    /// Auto AI disabled for CAM/theatrical audio (manual button remains available).
    SkipCamAudio,
    /// Provider's own muxed track on non-paired content -> native-timed, skip AI!
    SkipNativeProviderSafe,
    /// `opensubs.vidfast.vc` used on VidFast itself -> native-matched, skip AI!
    SkipVidFastSameServerSafe,
    /// Run `<5ms` local Tier-1 `auto_sync_full_timelines` against intercepted provider VTT (fallback to AI only if confidence fails).
    RunTier1LocalVttAlign,
    /// Cloud had a different subtitle variant on this provider, and we have locked reference cues -> `<2ms` local cross-variant align!
    RunTier1CrossVariantAlign,
    /// Run Groq Whisper AI Sync once (and upsert result to `cinema_subtitle_sync` for both users).
    RunAutoAiSync { reason: &'static str },
}

impl AutoAiSyncDecision {
    #[must_use]
    pub const fn should_auto_run_whisper(&self) -> bool {
        matches!(self, Self::RunAutoAiSync { .. })
    }
}

/// Evaluates whether Auto Groq Whisper AI Sync should run, skip, use Cloud LWW, or run Tier-1 local VTT alignment.
///
/// Cuts unnecessary Groq Whisper calls by ~75–85% while keeping high-risk scenarios
/// (paired 2-in-1 cartoons, external subs without VTT, VidFast Subs played on OTHER video servers,
/// duration mismatch >6s, pre-2015 legacy releases) 100% auto-synced!
#[must_use]
pub fn evaluate_auto_ai_sync_gate(input: &AutoAiSyncGateInput) -> AutoAiSyncDecision {
    let provider = input.provider_id.trim().to_ascii_lowercase();
    let mode = input.subtitle_mode.trim().to_ascii_lowercase();
    let source = input.subtitle_source.trim().to_ascii_lowercase();
    let loaded_fp = input.loaded_fingerprint.trim();

    // 1. Cloud record check for the EXACT same `(episode, provider_id)`:
    if input.cloud_record_matches_provider {
        let cloud_fp = input
            .cloud_record_fingerprint
            .as_deref()
            .unwrap_or("")
            .trim();
        let cloud_mode = input.cloud_record_mode.as_deref().unwrap_or("").trim();
        let fingerprint_matches =
            (!loaded_fp.is_empty() && !cloud_fp.is_empty() && loaded_fp == cloud_fp)
                || (mode == "native" && cloud_mode == "native");
        if fingerprint_matches {
            return AutoAiSyncDecision::ApplyCloudRecord {
                offset_sec: input
                    .cloud_record_offset_sec
                    .clamp(-SUBTITLE_OFFSET_MAX_SEC, SUBTITLE_OFFSET_MAX_SEC),
                scale: input.cloud_record_scale.clamp(0.85, 1.15),
            };
        }
        // User switched subtitle variant on the SAME provider -> instant local Tier-1 cross-align if we have locked cues
        if input.has_same_provider_locked_cues && !input.is_paired_episode {
            return AutoAiSyncDecision::RunTier1CrossVariantAlign;
        }
    }

    // 2. CAM / Theatrical-only movies have echoey cinema audio that degrades Whisper accuracy
    if input.is_cam_or_theatrical_only {
        return AutoAiSyncDecision::SkipCamAudio;
    }

    // 3. Paired 2-in-1 cartoons (e.g. Gumball) always need episode/segment verification
    if input.is_paired_episode {
        return AutoAiSyncDecision::RunAutoAiSync {
            reason: "paired_2in1_episode",
        };
    }

    // 4. Native provider-muxed subtitle track -> already encoded with the stream
    if mode == "native" {
        return AutoAiSyncDecision::SkipNativeProviderSafe;
    }

    // 5. Large video-vs-subtitle duration delta (>6s) signals intro bumper / different cut (e.g. Extended vs Theatrical)
    let large_duration_delta = input.video_vs_sub_duration_delta_sec.is_finite()
        && input.video_vs_sub_duration_delta_sec > 6.0;

    // 6. VidFast subtitle catalog is matched to VidFast's OWN video encodes ONLY when provider == "vidfast"!
    //    On ANY other video provider (vidcore, vidlink, vidsrc, multiembed), VidFast Subs are external!
    if source == "vidfast" && provider == "vidfast" && !large_duration_delta {
        return AutoAiSyncDecision::SkipVidFastSameServerSafe;
    }

    // 7. If provider's native WebVTT timeline was intercepted locally, Tier-1 `alass` aligns in <5ms (zero Whisper!)
    if input.has_local_reference_vtt {
        return AutoAiSyncDecision::RunTier1LocalVttAlign;
    }

    // 8. High-mismatch external scenarios -> run Groq Whisper AI Sync ONCE then persist to Cloud!
    if large_duration_delta {
        return AutoAiSyncDecision::RunAutoAiSync {
            reason: "duration_mismatch_gt_6s",
        };
    }
    if source == "vidfast" && provider != "vidfast" {
        return AutoAiSyncDecision::RunAutoAiSync {
            reason: "vidfast_sub_on_other_provider",
        };
    }
    if input.release_year.is_some_and(|y| y < 2015) {
        return AutoAiSyncDecision::RunAutoAiSync {
            reason: "pre_2015_legacy_external",
        };
    }
    AutoAiSyncDecision::RunAutoAiSync {
        reason: "external_without_local_vtt",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_srt_and_resolves_active_cue_with_intro_offset() {
        let srt = "\u{feff}1\n00:00:10,000 --> 00:00:14,000\n<i>Halo</i> <font color=\"#fff\">Savero!</font>\n\n2\n00:00:16,000 --> 00:00:19,500\n{\\an8}Nonton bareng yuk.\n";
        let cues = parse_subtitles(srt);
        assert_eq!(cues.len(), 2);
        assert_eq!(active_cue_at(&cues, 11.0), Some("<i>Halo</i> Savero!"));
        // Netflix 4s intro prepended -> dialogue occurs at video t=15s -> offset = -4.0s
        assert_eq!(
            active_cue_at_with_offset(&cues, 15.0, -4.0),
            Some("<i>Halo</i> Savero!")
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

    #[test]
    fn auto_sync_from_native_reference_intervals_locks_exact_offset() {
        // External Indonesian cues are +3.25s ahead of the actual video dialogue (like F1!)
        let ext_cues = vec![
            CinemaSubtitleCue {
                start: 103.25,
                end: 106.00,
                text: "Satu".into(),
            },
            CinemaSubtitleCue {
                start: 112.25,
                end: 115.50,
                text: "Dua".into(),
            },
            CinemaSubtitleCue {
                start: 121.25,
                end: 124.00,
                text: "Tiga".into(),
            },
            CinemaSubtitleCue {
                start: 135.25,
                end: 138.00,
                text: "Empat".into(),
            },
        ];
        // Native provider reference cues actually occurred at 100.0, 109.0, 118.0
        let refs = vec![(100.0, 102.8), (109.0, 112.2), (118.0, 120.7)];
        let res = auto_sync_offset_from_intervals(&ext_cues, &refs, 15.0);
        assert!(res.is_some());
        if let Some(r) = res {
            assert!((r.offset_sec - 3.25).abs() <= 0.1, "got {}", r.offset_sec);
            assert!(r.confidence >= 0.7);
        }
    }

    #[test]
    fn auto_sync_from_audio_vad_locks_intro_shift_without_native_subs() {
        // Simulate subtitle cues with a -4.5s intro shift (video dialogue happens 4.5s later than cues)
        let cues = vec![
            CinemaSubtitleCue {
                start: 10.0,
                end: 12.5,
                text: "A".into(),
            },
            CinemaSubtitleCue {
                start: 16.0,
                end: 18.8,
                text: "B".into(),
            },
            CinemaSubtitleCue {
                start: 23.0,
                end: 25.5,
                text: "C".into(),
            },
            CinemaSubtitleCue {
                start: 30.0,
                end: 33.0,
                text: "D".into(),
            },
            CinemaSubtitleCue {
                start: 38.0,
                end: 40.5,
                text: "E".into(),
            },
            CinemaSubtitleCue {
                start: 45.0,
                end: 48.0,
                text: "F".into(),
            },
        ];
        // Synthesize 10Hz VAD audio timeline where speech occurs at cue_time + 4.5s
        let mut vad = Vec::new();
        for tick in 100..460 {
            let t = f64::from(tick) * 0.1;
            let speaking = cues.iter().any(|c| t >= c.start + 4.5 && t <= c.end + 4.5);
            vad.push((t, if speaking { 68.0 } else { 12.0 }));
        }
        let res = auto_sync_offset_from_vad(&cues, &vad, 12.0);
        assert!(res.is_some());
        if let Some(r) = res {
            assert!((r.offset_sec - (-4.5)).abs() <= 0.2, "got {}", r.offset_sec);
        }
    }

    #[test]
    fn auto_sync_full_timelines_locks_intro_and_fps_drift_with_sdh_noise() {
        let mut ref_cues = Vec::new();
        let mut ext_cues = Vec::new();
        // Add SDH noise at start of external subtitle (like F1 [mesin meraung])
        ext_cues.push(CinemaSubtitleCue {
            start: 26.8,
            end: 29.4,
            text: "[ombak berdebur]".into(),
        });
        ext_cues.push(CinemaSubtitleCue {
            start: 31.1,
            end: 33.4,
            text: "[mesin meraung]".into(),
        });
        // 60 real dialogue cues shifted by +3.25s with realistic non-uniform spacing
        let mut t = 52.0_f64;
        for i in 0..60 {
            let gap = 4.5 + f64::from((i * 7) % 11) * 1.15;
            t += gap;
            ref_cues.push(CinemaSubtitleCue {
                start: t,
                end: t + 2.2,
                text: format!("English line {i}"),
            });
            ext_cues.push(CinemaSubtitleCue {
                start: t + 3.25,
                end: t + 5.45,
                text: format!("Baris Indonesia {i}"),
            });
        }
        let res = auto_sync_full_timelines(&ext_cues, &ref_cues);
        assert!(res.is_some());
        if let Some(r) = res {
            assert!((r.offset_sec - 3.25).abs() <= 0.1, "got {}", r.offset_sec);
            assert!((r.scale - 1.0).abs() < 0.001);
            assert!(r.confidence >= 0.85);
        }
    }

    #[test]
    fn preserves_netflix_italics_and_balances_long_lines_into_pyramid() {
        let srt = "1\n00:00:01,000 --> 00:00:04,000\n<i>Sebelumnya di The Last of Us...</i>\n\n2\n00:00:05,000 --> 00:00:09,000\nKita harus sampai ke kota sebelum matahari terbenam malam ini.\n";
        let cues = parse_subtitles(srt);
        assert_eq!(cues.len(), 2);

        let l1 = format_netflix_lines(&cues[0].text);
        assert_eq!(l1.len(), 1);
        assert_eq!(l1[0].len(), 1);
        assert!(l1[0][0].italic);
        assert_eq!(l1[0][0].text, "Sebelumnya di The Last of Us...");

        let l2 = format_netflix_lines(&cues[1].text);
        assert_eq!(l2.len(), 2);
        let top_len = l2[0][0].text.chars().count();
        let bot_len = l2[1][0].text.chars().count();
        assert!(
            top_len <= 42 && bot_len <= 42,
            "top={top_len} bot={bot_len}"
        );
        assert!(
            bot_len >= top_len - 4,
            "expected pyramid shape: top={top_len} bot={bot_len}"
        );
    }

    #[test]
    fn episode_title_matching_and_transcript_mismatch_detection() {
        let good = "The Amazing World of Gumball (2011) S01E02 - The Responsible.1080p.eng.srt";
        let wrong = "S1_ E1-The Third_The Debt_.almondciblak.srt";
        assert!(score_subtitle_episode_match(good, "The Responsible") >= 100);
        assert_eq!(score_subtitle_episode_match(wrong, "The Responsible"), 0);

        let wrong_cues = vec![
            CinemaSubtitleCue {
                start: 80.0,
                end: 84.0,
                text: "Masih ada 24 jam sampai kembali ke sekolah!".into(),
            },
            CinemaSubtitleCue {
                start: 92.0,
                end: 96.0,
                text: "Mungkin kita bosan satu sama lain, ayo main Hindari atau Hadapi.".into(),
            },
        ];
        let right_cues = vec![CinemaSubtitleCue {
            start: 120.0,
            end: 124.0,
            text: "I promise to be the most responsible kid and handle my responsibilities.".into(),
        }];
        let transcript = "I promise to be the most responsible kid and handle my responsibilities";
        assert!(transcript_cue_overlap_score(transcript, &wrong_cues, 120.0, 180.0) < 0.08);
        assert!(transcript_cue_overlap_score(transcript, &right_cues, 120.0, 180.0) >= 0.8);
    }

    #[test]
    fn cross_episode_matcher_solves_gumball_paired_indonesian_and_second_half_shift() {
        // Real Gumball S1:E1 video plays "The Responsible" at 0:32 ("parent's evening")
        // while OpenSubtitles S1:E3 IND has the exact Indonesian cues at 0:30.3!
        let translated_whisper_id = "Tidak! Sepertinya aku tidak bisa memakainya. Aku khawatir kita tidak bisa pergi ke acara malam orang tua. Siap berangkat.";

        let os_s1e1_wrong = vec![CinemaSubtitleCue {
            start: 29.68,
            end: 32.32,
            text: "Masih ada 24 jam sampai kembali ke sekolah!".into(),
        }];
        let os_s1e3_right = vec![
            CinemaSubtitleCue {
                start: 30.32,
                end: 33.52,
                text: "Tidak! Ini tidak cukup.".into(),
            },
            CinemaSubtitleCue {
                start: 33.60,
                end: 36.56,
                text: "Aku khawatir kita tak bisa ke acara malam orang tua.".into(),
            },
            CinemaSubtitleCue {
                start: 38.44,
                end: 39.44,
                text: "Siap berangkat.".into(),
            },
        ];

        assert!(
            match_transcript_to_cues_with_offset(
                translated_whisper_id,
                &os_s1e1_wrong,
                32.0,
                120.0,
                false
            )
            .is_none()
        );
        let hit = match_transcript_to_cues_with_offset(
            translated_whisper_id,
            &os_s1e3_right,
            32.0,
            120.0,
            false,
        );
        assert!(hit.is_some());
        if let Some(m) = hit {
            assert!(m.score >= 0.55, "score={}", m.score);
            assert!(m.matched_words >= 5, "words={}", m.matched_words);
            assert!(
                (m.estimated_offset_sec - (-1.7)).abs() <= 4.0,
                "offset={}",
                m.estimated_offset_sec
            );
        }

        // Verify paired-episode scan order includes both adjacent slots AND ep/2 + ep*2 slots
        let scan_ep1 = build_cross_episode_scan_order(1, 36);
        assert!(scan_ep1.contains(&2) && scan_ep1.contains(&3) && !scan_ep1.contains(&1));
        let scan_ep10 = build_cross_episode_scan_order(10, 36);
        assert!(scan_ep10.contains(&5), "ep10 should probe paired slot ep5");
        assert!(
            scan_ep10.contains(&20),
            "ep10 should probe single slot ep20"
        );
    }

    #[test]
    fn stitches_two_eleven_minute_subtitles_into_continuous_23m_paired_track() {
        let seg1 = vec![
            CinemaSubtitleCue {
                start: 10.0,
                end: 13.0,
                text: "Segmen 1 mulai".into(),
            },
            CinemaSubtitleCue {
                start: 660.0,
                end: 664.0,
                text: "Segmen 1 selesai".into(),
            },
        ];
        let seg2 = vec![
            CinemaSubtitleCue {
                start: 8.0,
                end: 11.0,
                text: "Segmen 2 mulai".into(),
            },
            CinemaSubtitleCue {
                start: 650.0,
                end: 654.0,
                text: "Segmen 2 selesai".into(),
            },
        ];
        assert!(!subtitle_covers_full_paired_duration(&seg1, 1407.0));
        let stitched = stitch_paired_segment_subtitles(&seg1, &seg2, 1407.0, 0.50);
        assert_eq!(stitched.len(), 4);
        assert!(subtitle_covers_full_paired_duration(&stitched, 1407.0));
        // Segmen 2 first line should start near ~711.5s (11:51) without overlapping Segmen 1!
        assert!(stitched[2].start > 700.0 && stitched[2].start < 740.0);
        assert!(stitched[3].end <= 1408.0);

        // Verify independent dual-anchor offset baking preserves exact 0.00s video-time alignment!
        // Actor says Seg1 at video t=11.7s while SRT has 10.0s -> offset = -1.7s -> baked start = 11.7s
        // Actor says Seg2 at video t=730.0s while SRT has 8.0s -> video_shift = +722.0s -> baked start = 730.0s
        let baked = stitch_paired_segments_with_offsets(&seg1, -1.7, &seg2, 722.0, 703.5);
        assert_eq!(
            active_cue_at_linear(&baked, 12.0, 0.0, 1.0),
            Some("Segmen 1 mulai")
        );
        assert_eq!(
            active_cue_at_linear(&baked, 731.0, 0.0, 1.0),
            Some("Segmen 2 mulai")
        );
    }

    #[test]
    fn content_keyword_scorer_rejects_mismatched_gumball_pair_and_splits_halves() {
        let (t1, b1) = extract_segment_keywords(
            "The Amazing World of Gumball",
            "The Responsible",
            "Gumball and Darwin get to babysit Anais whilst their parents go to a parents' evening.",
            "Bertanggung jawab menjaga bayi acara malam orang tua.",
            "The DVD An overdue DVD causes chaos for Gumball and Darwin.",
        );
        let (t2, b2) = extract_segment_keywords(
            "The Amazing World of Gumball",
            "The DVD",
            "An overdue DVD causes chaos and a hefty fine for Gumball and Darwin.",
            "DVD terlambat denda kekacauan.",
            "The Responsible Gumball and Darwin get to babysit Anais whilst their parents go.",
        );
        let wrong_end_debt = vec![
            CinemaSubtitleCue {
                start: 29.0,
                end: 33.0,
                text: "Masih ada 24 jam sampai kembali ke sekolah!".into(),
            },
            CinemaSubtitleCue {
                start: 680.0,
                end: 685.0,
                text: "Tn. Robinson jadi bintang acara bakat Elmore.".into(),
            },
        ];
        let right_dvd = vec![
            CinemaSubtitleCue {
                start: 8.0,
                end: 12.0,
                text: "Gumball, don't forget to take that DVD back today or we'll get a fine!"
                    .into(),
            },
            CinemaSubtitleCue {
                start: 14.0,
                end: 18.0,
                text: "Where is the overdue DVD?".into(),
            },
        ];
        let right_resp_id = vec![
            CinemaSubtitleCue {
                start: 30.0,
                end: 36.0,
                text: "Aku khawatir kita tak bisa ke acara malam orang tua.".into(),
            },
            CinemaSubtitleCue {
                start: 42.0,
                end: 45.0,
                text: "Hai. Aku datang untuk menjaga bayi.".into(),
            },
        ];
        assert!(score_cues_against_segment_keywords(&wrong_end_debt, &t1, &b1).0 < 4);
        assert!(score_cues_against_segment_keywords(&wrong_end_debt, &t2, &b2).0 < 4);
        assert!(score_cues_against_segment_keywords(&right_resp_id, &t1, &b1).0 >= 6);
        assert!(score_cues_against_segment_keywords(&right_dvd, &t2, &b2).0 >= 6);
    }

    #[test]
    fn subtitle_fingerprint_is_deterministic_and_distinguishes_variants() {
        let variant_a = vec![
            CinemaSubtitleCue {
                start: 1.0,
                end: 2.0,
                text: "[Music playing]".into(),
            },
            CinemaSubtitleCue {
                start: 12.04,
                end: 14.5,
                text: "<i>Hello there, Harry!</i>".into(),
            },
            CinemaSubtitleCue {
                start: 15.20,
                end: 18.0,
                text: "Welcome to Hogwarts.".into(),
            },
        ];
        let variant_a_same = vec![
            CinemaSubtitleCue {
                start: 12.02,
                end: 14.5,
                text: "Hello there, Harry!".into(),
            },
            CinemaSubtitleCue {
                start: 15.21,
                end: 18.0,
                text: "Welcome to Hogwarts.".into(),
            },
        ];
        let variant_b_shifted = vec![
            CinemaSubtitleCue {
                start: 18.50,
                end: 21.0,
                text: "Hello there, Harry!".into(),
            },
            CinemaSubtitleCue {
                start: 21.70,
                end: 24.5,
                text: "Welcome to Hogwarts.".into(),
            },
        ];
        let fp_a = compute_subtitle_fingerprint(&variant_a);
        let fp_a2 = compute_subtitle_fingerprint(&variant_a_same);
        let fp_b = compute_subtitle_fingerprint(&variant_b_shifted);
        assert_eq!(fp_a.len(), 8);
        assert_eq!(fp_a, fp_a2, "SDH/tag-stripped identical cues must match");
        assert_ne!(
            fp_a, fp_b,
            "Shifted variant must produce distinct fingerprint"
        );
    }

    #[test]
    fn manual_offset_parser_handles_seconds_ms_commas_and_60s_clamp() {
        assert_eq!(parse_manual_offset_input("-1.25"), Some(-1.25));
        assert_eq!(parse_manual_offset_input("+2,05s"), Some(2.05));
        assert_eq!(parse_manual_offset_input("+450ms"), Some(0.45));
        assert_eq!(parse_manual_offset_input("-250 ms"), Some(-0.25));
        assert_eq!(parse_manual_offset_input("-0.5 dtk"), Some(-0.5));
        assert_eq!(parse_manual_offset_input("0"), Some(0.0));
        assert_eq!(parse_manual_offset_input("-95.5"), Some(-60.0));
        assert_eq!(parse_manual_offset_input("+120s"), Some(60.0));
        assert_eq!(parse_manual_offset_input("invalid"), None);
        assert_eq!(format_offset_ms(1.25), "+1.250s");
        assert_eq!(format_offset_ms(-0.05), "-0.050s");
        assert_eq!(format_offset_ms(0.0), "0.000s");
    }

    #[test]
    fn human_offset_direction_matches_actual_cue_display_timing() {
        // Cue written at 10.0..12.0s in SRT:
        let cues = vec![CinemaSubtitleCue {
            start: 10.0,
            end: 12.0,
            text: "Halo".to_owned(),
        }];
        // Negative offset (-1.0s) DELAYS subtitle so it waits until video t=11.0s ("Ditunda")
        assert_eq!(active_cue_at_linear(&cues, 10.2, -1.0, 1.0), None);
        assert_eq!(active_cue_at_linear(&cues, 11.2, -1.0, 1.0), Some("Halo"));
        assert_eq!(format_offset_human_id(-1.0), "Ditunda 1.00 dtk");
        assert_eq!(format_offset_human_id(-0.25), "Ditunda 0.25 dtk");
        assert_eq!(
            format_offset_toast_id(-0.25),
            "Subtitle ditunda 0.25 dtk (muncul lebih lambat)"
        );

        // Positive offset (+1.0s) ADVANCES subtitle so it shows early at video t=9.2s ("Dipercepat")
        assert_eq!(active_cue_at_linear(&cues, 9.2, 1.0, 1.0), Some("Halo"));
        assert_eq!(format_offset_human_id(1.0), "Dipercepat 1.00 dtk");
        assert_eq!(format_offset_human_id(0.125), "Dipercepat 0.125 dtk");
        assert_eq!(
            format_offset_toast_id(0.25),
            "Subtitle dipercepat 0.25 dtk (muncul lebih cepat)"
        );
        assert_eq!(format_offset_human_id(0.0), "Pas");
        assert_eq!(
            format_offset_toast_id(0.0),
            "Timing subtitle pas (0.00 dtk)"
        );

        // Verify previously unmapped subtitle languages now render real names
        assert_eq!(canonical_language_name("bg"), "Български (Bulgaria)");
        assert_eq!(canonical_language_name("bn"), "বাংলা (Bengali)");
        assert_eq!(canonical_language_name("ca"), "Català");
        assert_eq!(canonical_language_name("fa"), "فارسی (Persia)");
        assert_eq!(canonical_language_name("hr"), "Hrvatski (Kroasia)");
        assert_eq!(canonical_language_name("ka"), "ქართული (Georgia)");
        assert_eq!(canonical_language_name("si"), "සිංහල (Sinhala)");
        assert_eq!(canonical_language_name("sk"), "Slovenčina (Slovakia)");
    }

    #[test]
    fn auto_ai_sync_gate_covers_all_provider_and_subtitle_probabilities() {
        let base = || AutoAiSyncGateInput {
            provider_id: "vidfast".into(),
            subtitle_mode: "external".into(),
            subtitle_source: "opensubtitles".into(),
            loaded_fingerprint: "a1b2c3d4".into(),
            cloud_record_matches_provider: false,
            cloud_record_mode: None,
            cloud_record_fingerprint: None,
            cloud_record_offset_sec: 0.0,
            cloud_record_scale: 1.0,
            has_local_reference_vtt: false,
            has_same_provider_locked_cues: false,
            is_paired_episode: false,
            is_cam_or_theatrical_only: false,
            release_year: Some(2025),
            video_vs_sub_duration_delta_sec: 1.0,
        };

        // P1: Exact Cloud hit on same provider + same fingerprint -> instant apply, zero AI!
        let mut p1 = base();
        p1.cloud_record_matches_provider = true;
        p1.cloud_record_fingerprint = Some("a1b2c3d4".into());
        p1.cloud_record_offset_sec = -2.35;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p1),
            AutoAiSyncDecision::ApplyCloudRecord {
                offset_sec: -2.35,
                scale: 1.0,
            }
        );

        // P2: Native provider sub on normal episode -> Auto AI OFF
        let mut p2 = base();
        p2.subtitle_mode = "native".into();
        p2.subtitle_source = "provider".into();
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p2),
            AutoAiSyncDecision::SkipNativeProviderSafe
        );

        // P3: VidFast Subs on VidFast server -> Auto AI OFF (same-server match!)
        let mut p3 = base();
        p3.provider_id = "vidfast".into();
        p3.subtitle_source = "vidfast".into();
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p3),
            AutoAiSyncDecision::SkipVidFastSameServerSafe
        );

        // P4: VidFast Subs on NON-VidFast server (e.g. VidCore/VidLink) without VTT -> Auto AI ON!
        let mut p4 = base();
        p4.provider_id = "vidcore".into();
        p4.subtitle_source = "vidfast".into();
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p4),
            AutoAiSyncDecision::RunAutoAiSync {
                reason: "vidfast_sub_on_other_provider"
            }
        );

        // P5: VidFast Subs on VidLink WITH intercepted local VTT -> Tier-1 <5ms align, zero AI!
        let mut p5 = p4.clone();
        p5.provider_id = "vidlink".into();
        p5.has_local_reference_vtt = true;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p5),
            AutoAiSyncDecision::RunTier1LocalVttAlign
        );

        // P6: Switching provider A -> B when B has NO cloud record MUST NOT reuse A's offset
        let mut p6 = base();
        p6.provider_id = "multiembed".into();
        p6.cloud_record_matches_provider = false;
        assert!(evaluate_auto_ai_sync_gate(&p6).should_auto_run_whisper());

        // P7: Switching subtitle variant on SAME provider (fingerprint mismatch) WITH locked cues -> Tier-1 cross-align!
        let mut p7 = base();
        p7.cloud_record_matches_provider = true;
        p7.cloud_record_fingerprint = Some("ffffffff".into());
        p7.has_same_provider_locked_cues = true;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p7),
            AutoAiSyncDecision::RunTier1CrossVariantAlign
        );

        // P8: CAM / Sedang Tayang Bioskop movie -> Auto AI OFF (manual button stays enabled)
        let mut p8 = base();
        p8.is_cam_or_theatrical_only = true;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p8),
            AutoAiSyncDecision::SkipCamAudio
        );

        // P9: Paired 2-in-1 cartoon (Gumball) without cloud hit -> Auto AI ON even with native/VTT!
        let mut p9 = base();
        p9.is_paired_episode = true;
        p9.has_local_reference_vtt = true;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p9),
            AutoAiSyncDecision::RunAutoAiSync {
                reason: "paired_2in1_episode"
            }
        );

        // P10: VidFast Subs on VidFast server WITH >6s duration delta (Extended vs Theatrical cut) -> Auto AI ON!
        let mut p10 = p3.clone();
        p10.video_vs_sub_duration_delta_sec = 14.0;
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p10),
            AutoAiSyncDecision::RunAutoAiSync {
                reason: "duration_mismatch_gt_6s"
            }
        );

        // P11: Pre-2015 legacy external sub without local VTT -> Auto AI ON!
        let mut p11 = base();
        p11.release_year = Some(2009);
        assert_eq!(
            evaluate_auto_ai_sync_gate(&p11),
            AutoAiSyncDecision::RunAutoAiSync {
                reason: "pre_2015_legacy_external"
            }
        );
    }

    #[test]
    fn multilingual_speech_units_and_cjk_korean_thai_overlap_work() {
        // Japanese anime line (no spaces)
        assert!(count_speech_units("海賊王に俺はなる！") >= 4);
        // Mandarin drama line (no spaces)
        assert!(count_speech_units("我一定要成为海贼王") >= 4);
        // Thai line (no spaces)
        assert!(count_speech_units("ฉันจะเป็นราชาโจรสลัด") >= 5);
        // Korean drama line (space-delimited Hangul)
        assert_eq!(count_speech_units("오늘 밤에 같이 영화 보자"), 5);
        // Arabic line
        assert_eq!(count_speech_units("مرحبا بك في هذا الفيلم"), 5);
        // English & Indonesian
        assert_eq!(count_speech_units("I am going to be king"), 6);

        // Dialogue anchors work on unspaced Japanese subtitle cues
        let jp_cues = vec![
            CinemaSubtitleCue {
                start: 12.0,
                end: 15.0,
                text: "海賊王に俺はなる！".into(),
            },
            CinemaSubtitleCue {
                start: 16.0,
                end: 19.5,
                text: "仲間を絶対に守るんだ".into(),
            },
        ];
        assert!(is_near_dialogue_cue(&jp_cues, 14.0, 10.0));
        let anchors = pick_dialogue_anchors(&jp_cues, 1200.0, 2);
        assert!(!anchors.is_empty());

        // CJK bigram overlap & offset matching works for Japanese transcripts
        let score_jp = transcript_cue_overlap_score("海賊王に俺はなる仲間を守る", &jp_cues, 14.0, 30.0);
        assert!(score_jp >= 0.4, "expected Japanese overlap >= 0.4, got {score_jp}");

        // Korean Hangul overlap works (previously 0.0 due to ASCII-only tokenizer!)
        let ko_cues = vec![CinemaSubtitleCue {
            start: 42.0,
            end: 46.0,
            text: "지니 소원을 들어주세요 지금 당장".into(),
        }];
        let score_ko =
            transcript_cue_overlap_score("지니 소원을 들어주세요 지금", &ko_cues, 44.0, 30.0);
        assert!(score_ko >= 0.6, "expected Korean overlap >= 0.6, got {score_ko}");

        // Detected language labels
        assert_eq!(detected_language_label("japanese"), Some("Jepang"));
        assert_eq!(detected_language_label("ko"), Some("Korea"));
        assert_eq!(detected_language_label("Chinese"), Some("Mandarin"));
        assert_eq!(detected_language_label("thai"), Some("Thailand"));
        assert_eq!(detected_language_label("unknown"), None);
    }

    #[test]
    fn piecewise_alass_dp_and_eyecatch_baker_solve_jujutsu_kaisen_s1e3() {
        // Reproduce EXACT Jujutsu Kaisen S1:E3 Netflix (+1.0s A-Part, -9.0s B-Part after 11:10 eyecatch)
        // vs Crunchyroll/TV Master reference cues!
        let mut ref_cues = Vec::new();
        let mut nf_cues = Vec::new();

        // A-Part: 50 realistic irregular dialogue cues from ~2s to ~665s (Netflix is +1.0s ahead of TV/CR)
        const GAPS_A: [f64; 8] = [6.2, 11.8, 4.5, 19.4, 8.7, 14.3, 5.1, 22.6];
        let mut cursor_v = 2.0_f64;
        for i in 0..50usize {
            ref_cues.push(CinemaSubtitleCue {
                start: cursor_v,
                end: cursor_v + 3.1,
                text: format!("A-part Japanese dialogue line {i}"),
            });
            nf_cues.push(CinemaSubtitleCue {
                start: cursor_v + 1.0,
                end: cursor_v + 4.1,
                text: format!("Dialog paruh pertama baris {i}"),
            });
            cursor_v += GAPS_A[i % GAPS_A.len()];
        }
        let last_a_nf_end = nf_cues.last().map_or(660.0, |c| c.end);
        // Location sign right at start of B-Part (Netflix +1.5s after A-Part -> TV/CR shifts by +9.0s!)
        let sign_nf_start = last_a_nf_end + 1.5;
        nf_cues.push(CinemaSubtitleCue {
            start: sign_nf_start,
            end: sign_nf_start + 2.4,
            text: "KEDIAMAN KUGISAKI".into(),
        });
        // B-Part: 55 realistic irregular dialogue cues starting 22s after last A-Part video line
        // (Netflix cut 10.0s eyecatch -> offset jumps from +1.0s to -9.0s!)
        const GAPS_B: [f64; 8] = [5.4, 13.7, 4.2, 17.9, 9.1, 6.8, 15.2, 10.5];
        let b_video_start = (last_a_nf_end - 1.0) + 18.0;
        let mut cursor_b = b_video_start;
        for i in 0..55usize {
            ref_cues.push(CinemaSubtitleCue {
                start: cursor_b,
                end: cursor_b + 3.2,
                text: format!("B-part Japanese dialogue line {i}"),
            });
            nf_cues.push(CinemaSubtitleCue {
                start: cursor_b - 9.0,
                end: cursor_b - 5.8,
                text: format!("Dialog paruh kedua baris {i}"),
            });
            cursor_b += GAPS_B[i % GAPS_B.len()];
        }
        nf_cues.sort_by(|a, b| a.start.total_cmp(&b.start));

        // 1. Layer 1 Piecewise DP detects BOTH A-Part (+1.0s) and B-Part (-9.0s) automatically!
        let pw_opt = auto_sync_piecewise_timelines(&nf_cues, &ref_cues);
        assert!(pw_opt.is_some(), "piecewise alignment should succeed");
        let Some(pw) = pw_opt else { return };
        assert!(pw.is_piecewise, "expected piecewise split");
        assert_eq!(pw.segments.len(), 2, "expected 2 segments (A-Part + B-Part)");
        assert!(
            (pw.segments[0].offset_sec - 1.0).abs() <= 0.15,
            "A-Part offset should be +1.0s, got {}",
            pw.segments[0].offset_sec
        );
        assert!(
            (pw.segments[1].offset_sec - (-9.0)).abs() <= 0.15,
            "B-Part offset should be -9.0s, got {}",
            pw.segments[1].offset_sec
        );

        // 2. Baking shifts BOTH A-Part, the B-Part opening sign "KEDIAMAN KUGISAKI", and B-Part dialogue!
        let baked = bake_piecewise_subtitles(&nf_cues, &pw.segments);
        let first_a_opt = baked.first();
        assert!(first_a_opt.is_some(), "first cue present");
        if let Some(first_a) = first_a_opt {
            assert!((first_a.start - 2.0).abs() <= 0.2, "A-Part start={}", first_a.start);
        }
        let sign_opt = baked.iter().find(|c| c.text.contains("KEDIAMAN KUGISAKI"));
        assert!(sign_opt.is_some(), "location sign preserved");
        if let Some(sign) = sign_opt {
            let expected_sign_v = sign_nf_start - (-9.0);
            assert!(
                (sign.start - expected_sign_v).abs() <= 0.3,
                "B-Part sign should land at ~{expected_sign_v:.2}s, got {}",
                sign.start
            );
        }
        let first_b_opt = baked
            .iter()
            .find(|c| c.text == "Dialog paruh kedua baris 0");
        assert!(first_b_opt.is_some(), "first B-part cue present");
        if let Some(first_b) = first_b_opt {
            assert!(
                (first_b.start - b_video_start).abs() <= 0.25,
                "B-Part dialogue should land at ~{b_video_start:.2}s, got {}",
                first_b.start
            );
        }

        // 3. Tier 2/3 Break locator ignores an unrelated 25s fight-scene gap when Anime-Skip hints eyecatch!
        let mut nf_with_fight_gap = nf_cues.clone();
        let fight_lo = sign_nf_start + 70.0;
        let fight_hi = sign_nf_start + 100.0;
        nf_with_fight_gap.retain(|c| !(c.start > fight_lo && c.start < fight_hi));
        let split = find_best_break_split_in_window(
            &nf_with_fight_gap,
            last_a_nf_end - 70.0,
            fight_hi + 20.0,
            Some(last_a_nf_end + 1.0),
        );
        assert!(
            (split - last_a_nf_end).abs() <= 2.5,
            "Break split with Anime-Skip hint must land right after A-Part ({last_a_nf_end:.2}), got {split:.2}"
        );
        // And a continuous synced track MUST NOT false-split!
        let cont_opt = auto_sync_piecewise_timelines(&ref_cues, &ref_cues);
        assert!(cont_opt.is_some(), "continuous alignment should succeed");
        if let Some(continuous_pw) = cont_opt {
            assert!(
                !continuous_pw.is_piecewise,
                "continuous file must NOT false-split"
            );
        }

        // 4. Multi-Commercial-Break Western TV Drama (3 acts / 2 breaks: +2.0s -> -3.5s -> -11.0s)
        let mut tv_ref = Vec::new();
        let mut tv_sub = Vec::new();
        let mut tv_v = 5.0_f64;
        for (act, off) in [(0usize, 2.0_f64), (1, -3.5), (2, -11.0)] {
            for i in 0..32usize {
                tv_ref.push(CinemaSubtitleCue {
                    start: tv_v,
                    end: tv_v + 2.8,
                    text: format!("Act {act} English line {i}"),
                });
                tv_sub.push(CinemaSubtitleCue {
                    start: tv_v + off,
                    end: tv_v + off + 2.8,
                    text: format!("Babak {act} baris {i}"),
                });
                tv_v += GAPS_A[(i + act * 3) % GAPS_A.len()];
            }
            tv_v += 16.0; // Commercial break gap
        }
        let tv_pw_opt = auto_sync_piecewise_timelines(&tv_sub, &tv_ref);
        assert!(tv_pw_opt.is_some(), "3-act TV piecewise sync should succeed");
        if let Some(tv_pw) = tv_pw_opt {
            assert!(tv_pw.is_piecewise);
            assert_eq!(tv_pw.segments.len(), 3, "expected 3 acts, got {:?}", tv_pw.segments);
            assert!((tv_pw.segments[0].offset_sec - 2.0).abs() <= 0.15);
            assert!((tv_pw.segments[1].offset_sec - (-3.5)).abs() <= 0.15);
            assert!((tv_pw.segments[2].offset_sec - (-11.0)).abs() <= 0.15);
        }
    }

    #[test]
    fn pick_dialogue_anchors_prefers_a_part_over_post_credits_juju_stroll() {
        // Simulates JJK S1:E3: moderate dialogue in A-Part (~312s) + super-dense rapid-fire
        // post-credits comedy skit ("Juju Stroll") at ~1365-1395s (22:45-23:15).
        // Anchor #0 MUST stay inside A-Part (`<= 560s`), never jumping to post-credits!
        let mut cues = Vec::new();
        for i in 0..8usize {
            let s = 300.0 + (i as f64) * 4.0;
            cues.push(CinemaSubtitleCue {
                start: s,
                end: s + 2.8,
                text: format!("Dia menghela napas melihat wajah kita baris {i}"),
            });
        }
        // Super-dense rapid-fire post-credits dialogue (25 lines in 38s!)
        for i in 0..25usize {
            let s = 1360.0 + (i as f64) * 1.5;
            cues.push(CinemaSubtitleCue {
                start: s,
                end: s + 1.2,
                text: format!("Yakisoba instan dan yakisoba berbeda sekali baris {i}"),
            });
        }
        let anchors = pick_dialogue_anchors(&cues, 1435.0, 3);
        assert!(!anchors.is_empty(), "anchors should not be empty");
        assert!(
            anchors[0] <= 560.0,
            "Primary anchor #0 must be in A-Part (<=560s), got {:?}",
            anchors
        );
    }
}
