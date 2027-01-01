//! Parallel multi-connection HLS segment prefetcher & bounded RAM ring cache (Tier 3).
//!
//! Browsers' `hls.js` downloads `.ts`/`.m4s` media segments sequentially (1 at a time),
//! which stalls on free offshore proxies that throttle throughput *per TCP/HTTP stream*.
//! This module runs inside Savero-Soffie's local loopback HTTP server (`127.0.0.1:{port}`):
//!
//! 1. **Canary-Verified Safety:** Upon playlist registration, fetches segment `1` (or `0`)
//!    in the background and validates HTTP `200` + non-HTML payload before marking the
//!    session `verified`. If an upstream CDN blocks non-browser TLS/cookies (`403`/HTML),
//!    the session is marked `failed` and the iframe never redirects a single segment.
//! 2. **Parallel Lookahead Prefetch (`3×`):** Whenever segment `idx` is requested (or after
//!    canary verification), spawns up to 3 concurrent upstream fetches (`idx+1..=idx+3`)
//!    using HTTP/2 Keep-Alive + in-flight deduplication (`tokio::sync::watch`).
//! 3. **Pinned Skip-Intro Pre-Warm:** Up to 4 segments around `intro.end_sec` can be
//!    pre-warmed and pinned against LRU eviction until consumed or cleared.
//! 4. **Strict RAM Budget:** Hard-capped at `36 MiB` globally with oldest-unpinned LRU
//!    eviction and instant `clear()` on episode switch.

use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::net::IpAddr;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant};
use tokio::sync::{RwLock, Semaphore, watch};
use url::Url;

const DEFAULT_BROWSER_UA: &str = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0";
const MAX_CACHE_BYTES: usize = 48 * 1024 * 1024;
const MAX_SEGMENT_BYTES: usize = 20 * 1024 * 1024;
const MAX_SESSIONS: usize = 6;
const MAX_SEGMENTS_PER_PLAYLIST: usize = 4096;
const PREFETCH_AHEAD: usize = 3;
const MAX_BG_PREFETCHES: usize = 3;
const MAX_PINNED_SEGMENTS: usize = 4;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RegisterPlaylistRequest {
    pub segments: Vec<String>,
    #[serde(default)]
    pub origin: String,
    #[serde(default)]
    pub referer: String,
    #[serde(default)]
    pub user_agent: String,
    #[serde(default)]
    pub canary_idx: Option<usize>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RegisterPlaylistResponse {
    pub sid: u64,
    pub count: usize,
    pub verified: bool,
    pub failed: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SessionStatusResponse {
    pub sid: u64,
    pub exists: bool,
    pub verified: bool,
    pub failed: bool,
    pub cached_segments: usize,
    pub cache_bytes: usize,
    pub hits: u64,
    pub misses: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub last_error: Option<String>,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PrewarmRequest {
    pub sid: u64,
    pub indices: Vec<usize>,
}

#[derive(Debug, Clone)]
pub struct CachedSegment {
    pub bytes: Arc<[u8]>,
    pub content_type: String,
    pub pinned: bool,
    pub last_touch: u64,
}

#[derive(Debug, Clone)]
pub struct ServedSegment {
    pub bytes: Arc<[u8]>,
    pub content_type: String,
    pub cache_state: &'static str,
}

struct PlaylistSession {
    sid: u64,
    fingerprint: String,
    segments: Vec<String>,
    origin: String,
    referer: String,
    user_agent: String,
    verified: AtomicBool,
    failed: AtomicBool,
    last_error: std::sync::Mutex<Option<String>>,
    last_demand_idx: AtomicU64,
    lookahead_gen: AtomicU64,
    cancel_tx: watch::Sender<u64>,
    created_at: Instant,
}

type InFlightResult = Result<(Arc<[u8]>, String), String>;
type InFlightMap = HashMap<(u64, usize), watch::Receiver<Option<InFlightResult>>>;

struct CacheStore {
    entries: HashMap<(u64, usize), CachedSegment>,
    total_bytes: usize,
    touch_seq: u64,
}

impl CacheStore {
    fn new() -> Self {
        Self {
            entries: HashMap::new(),
            total_bytes: 0,
            touch_seq: 0,
        }
    }

    fn next_touch(&mut self) -> u64 {
        self.touch_seq = self.touch_seq.wrapping_add(1);
        self.touch_seq
    }

    fn get_and_touch(&mut self, key: (u64, usize)) -> Option<(Arc<[u8]>, String)> {
        let touch = self.next_touch();
        let entry = self.entries.get_mut(&key)?;
        entry.last_touch = touch;
        // Once a pinned Skip-Intro segment is actually served, let normal LRU manage it.
        entry.pinned = false;
        Some((Arc::clone(&entry.bytes), entry.content_type.clone()))
    }

    fn contains(&self, key: (u64, usize)) -> bool {
        self.entries.contains_key(&key)
    }

    fn insert(
        &mut self,
        key: (u64, usize),
        bytes: Arc<[u8]>,
        content_type: String,
        pinned: bool,
        max_bytes: usize,
    ) {
        let seg_len = bytes.len();
        if seg_len == 0 || seg_len > max_bytes {
            return;
        }
        if let Some(prev) = self.entries.remove(&key) {
            self.total_bytes = self.total_bytes.saturating_sub(prev.bytes.len());
        }

        // Enforce pinned cap so Skip-Intro pins never lock the whole cache.
        if pinned {
            let mut pinned_keys: Vec<((u64, usize), u64)> = self
                .entries
                .iter()
                .filter(|(_, v)| v.pinned)
                .map(|(k, v)| (*k, v.last_touch))
                .collect();
            if pinned_keys.len() >= MAX_PINNED_SEGMENTS {
                pinned_keys.sort_by_key(|(_, ts)| *ts);
                let to_unpin = pinned_keys.len() - MAX_PINNED_SEGMENTS + 1;
                for (k, _) in pinned_keys.into_iter().take(to_unpin) {
                    if let Some(e) = self.entries.get_mut(&k) {
                        e.pinned = false;
                    }
                }
            }
        }

        while self.total_bytes.saturating_add(seg_len) > max_bytes && !self.entries.is_empty() {
            // Prefer evicting oldest unpinned segment first; fall back to oldest pinned only if needed.
            let victim = self
                .entries
                .iter()
                .filter(|(_, v)| !v.pinned)
                .min_by_key(|(_, v)| v.last_touch)
                .or_else(|| self.entries.iter().min_by_key(|(_, v)| v.last_touch))
                .map(|(k, _)| *k);
            let Some(victim_key) = victim else {
                break;
            };
            if let Some(removed) = self.entries.remove(&victim_key) {
                self.total_bytes = self.total_bytes.saturating_sub(removed.bytes.len());
            } else {
                break;
            }
        }

        let touch = self.next_touch();
        self.entries.insert(
            key,
            CachedSegment {
                bytes,
                content_type,
                pinned,
                last_touch: touch,
            },
        );
        self.total_bytes = self.total_bytes.saturating_add(seg_len);
    }

    fn remove_session(&mut self, sid: u64) {
        self.entries.retain(|(s, _), v| {
            if *s == sid {
                self.total_bytes = self.total_bytes.saturating_sub(v.bytes.len());
                false
            } else {
                true
            }
        });
    }

    fn clear(&mut self) {
        self.entries.clear();
        self.total_bytes = 0;
    }
}

/// Thread-safe parallel HLS segment prefetcher shared across local HTTP connections.
#[derive(Clone)]
pub struct HlsPrefetcher {
    http: Client,
    sessions: Arc<RwLock<HashMap<u64, Arc<PlaylistSession>>>>,
    cache: Arc<RwLock<CacheStore>>,
    in_flight: Arc<RwLock<InFlightMap>>,
    /// Concurrency budget ONLY for background lookahead/prewarm; urgent foreground demand
    /// segments bypass this semaphore so seeks/Skip Intro NEVER queue behind old prefetches!
    bg_sem: Arc<Semaphore>,
    next_sid: Arc<AtomicU64>,
    hits: Arc<AtomicU64>,
    misses: Arc<AtomicU64>,
    max_cache_bytes: usize,
    allow_loopback_upstream: bool,
}

impl Default for HlsPrefetcher {
    fn default() -> Self {
        Self::new()
    }
}

impl HlsPrefetcher {
    /// Creates a production prefetcher with browser-matching UA, HTTP/2 Keep-Alive, and 48 MiB RAM cap.
    #[must_use]
    pub fn new() -> Self {
        let http = Client::builder()
            .timeout(Duration::from_secs(32))
            .connect_timeout(Duration::from_secs(15))
            .pool_idle_timeout(Duration::from_secs(90))
            .pool_max_idle_per_host(12)
            .tcp_nodelay(true)
            .tcp_keepalive(Duration::from_secs(20))
            .user_agent(DEFAULT_BROWSER_UA)
            .build()
            .unwrap_or_else(|_| Client::new());

        Self {
            http,
            sessions: Arc::new(RwLock::new(HashMap::new())),
            cache: Arc::new(RwLock::new(CacheStore::new())),
            in_flight: Arc::new(RwLock::new(HashMap::new())),
            bg_sem: Arc::new(Semaphore::new(MAX_BG_PREFETCHES)),
            next_sid: Arc::new(AtomicU64::new(1)),
            hits: Arc::new(AtomicU64::new(0)),
            misses: Arc::new(AtomicU64::new(0)),
            max_cache_bytes: MAX_CACHE_BYTES,
            allow_loopback_upstream: false,
        }
    }

    #[cfg(test)]
    fn new_for_test(max_cache_bytes: usize) -> Self {
        let mut p = Self::new();
        p.max_cache_bytes = max_cache_bytes;
        p.allow_loopback_upstream = true;
        p
    }

    /// Registers an HLS media playlist's segment URLs and launches a non-blocking canary check
    /// plus initial parallel lookahead warm-up.
    pub async fn register_playlist(
        &self,
        req: RegisterPlaylistRequest,
    ) -> Result<RegisterPlaylistResponse, String> {
        if req.segments.is_empty() {
            return Err("empty segment list".to_owned());
        }
        if req.segments.len() > MAX_SEGMENTS_PER_PLAYLIST {
            return Err("playlist exceeds max segment limit".to_owned());
        }

        let mut clean_segments = Vec::with_capacity(req.segments.len());
        for raw in &req.segments {
            let trimmed = raw.trim();
            if !is_safe_upstream_url(trimmed, self.allow_loopback_upstream) {
                return Err("unsafe or invalid segment url".to_owned());
            }
            clean_segments.push(trimmed.to_owned());
        }

        let fp = playlist_fingerprint(&clean_segments);

        // Reuse existing session if the exact same variant playlist is re-registered.
        {
            let guard = self.sessions.read().await;
            if let Some(existing) = guard.values().find(|s| s.fingerprint == fp) {
                return Ok(RegisterPlaylistResponse {
                    sid: existing.sid,
                    count: existing.segments.len(),
                    verified: existing.verified.load(Ordering::Acquire),
                    failed: existing.failed.load(Ordering::Acquire),
                });
            }
        }

        let sid = self.next_sid.fetch_add(1, Ordering::Relaxed);
        let ua = if req.user_agent.trim().is_empty() {
            DEFAULT_BROWSER_UA.to_owned()
        } else {
            req.user_agent.trim().chars().take(240).collect()
        };
        let (cancel_tx, _) = watch::channel(0u64);
        let session = Arc::new(PlaylistSession {
            sid,
            fingerprint: fp,
            segments: clean_segments,
            origin: req.origin.trim().chars().take(200).collect(),
            referer: req.referer.trim().chars().take(400).collect(),
            user_agent: ua,
            verified: AtomicBool::new(false),
            failed: AtomicBool::new(false),
            last_error: std::sync::Mutex::new(None),
            last_demand_idx: AtomicU64::new(u64::MAX),
            lookahead_gen: AtomicU64::new(0),
            cancel_tx,
            created_at: Instant::now(),
        });

        let evicted_sids: Vec<u64> = {
            let mut guard = self.sessions.write().await;
            let mut evicted = Vec::new();
            while guard.len() >= MAX_SESSIONS {
                if let Some((&old_sid, _)) = guard.iter().min_by_key(|(_, s)| s.created_at) {
                    guard.remove(&old_sid);
                    evicted.push(old_sid);
                } else {
                    break;
                }
            }
            guard.insert(sid, Arc::clone(&session));
            evicted
        };

        if !evicted_sids.is_empty() {
            let mut cguard = self.cache.write().await;
            for old_sid in evicted_sids {
                cguard.remove_session(old_sid);
            }
        }

        // Launch non-blocking canary check on segment 1 (or 0 if 1-segment list) so segment 0
        // can stream directly in the browser with 0ms risk while Rust proves upstream access
        // (flips `verified = true` on the VERY FIRST valid media chunk in ~0.5-1s!) and warms ahead.
        let canary_idx = req
            .canary_idx
            .unwrap_or_else(|| usize::from(session.segments.len() > 1))
            .min(session.segments.len().saturating_sub(1));
        let me = self.clone();
        let sess_for_canary = Arc::clone(&session);
        tokio::spawn(async move {
            let mut last_err = None;
            for attempt in 0..2 {
                match me
                    .fetch_and_cache(Arc::clone(&sess_for_canary), canary_idx, false, true, true, None)
                    .await
                {
                    Ok(_) => {
                        sess_for_canary.verified.store(true, Ordering::Release);
                        me.schedule_lookahead(sess_for_canary, canary_idx);
                        return;
                    }
                    Err(err) => {
                        let is_hard_block = err.contains("status 401")
                            || err.contains("status 403")
                            || err.contains("status 404")
                            || err.contains("html challenge");
                        last_err = Some(err);
                        if is_hard_block || attempt == 1 {
                            break;
                        }
                        tokio::time::sleep(Duration::from_millis(350)).await;
                    }
                }
            }
            if let Ok(mut g) = sess_for_canary.last_error.lock() {
                *g = last_err;
            }
            sess_for_canary.failed.store(true, Ordering::Release);
        });

        Ok(RegisterPlaylistResponse {
            sid,
            count: session.segments.len(),
            verified: false,
            failed: false,
        })
    }

    /// Returns lightweight readiness & cache stats for a playlist session.
    pub async fn session_status(&self, sid: u64) -> SessionStatusResponse {
        let sess = { self.sessions.read().await.get(&sid).cloned() };
        let (cached_segments, cache_bytes) = {
            let cguard = self.cache.read().await;
            let count = cguard.entries.keys().filter(|(s, _)| *s == sid).count();
            (count, cguard.total_bytes)
        };
        match sess {
            Some(s) => SessionStatusResponse {
                sid,
                exists: true,
                verified: s.verified.load(Ordering::Acquire),
                failed: s.failed.load(Ordering::Acquire),
                cached_segments,
                cache_bytes,
                hits: self.hits.load(Ordering::Relaxed),
                misses: self.misses.load(Ordering::Relaxed),
                last_error: s.last_error.lock().ok().and_then(|g| g.clone()),
            },
            None => SessionStatusResponse {
                sid,
                exists: false,
                verified: false,
                failed: true,
                cached_segments: 0,
                cache_bytes,
                hits: self.hits.load(Ordering::Relaxed),
                misses: self.misses.load(Ordering::Relaxed),
                last_error: None,
            },
        }
    }

    /// Serves segment `idx` from RAM cache (<1ms hit), joins an in-flight prefetch,
    /// or fetches upstream immediately, then triggers 3× parallel lookahead prefetching.
    pub async fn get_segment(&self, sid: u64, idx: usize) -> Result<ServedSegment, String> {
        let session = {
            self.sessions
                .read()
                .await
                .get(&sid)
                .cloned()
                .ok_or_else(|| "unknown session".to_owned())?
        };
        if idx >= session.segments.len() {
            return Err("segment index out of bounds".to_owned());
        }
        if session.failed.load(Ordering::Acquire) {
            return Err("session marked failed".to_owned());
        }

        // Detect seek jumps (> 4 segments away from last demand): immediately abort obsolete
        // background lookahead downloads so 100% of bandwidth focuses on the new playhead!
        let prev_demand = session.last_demand_idx.swap(idx as u64, Ordering::AcqRel);
        if prev_demand != u64::MAX && (prev_demand as usize).abs_diff(idx) > 4 {
            let next_gen = session.lookahead_gen.fetch_add(1, Ordering::AcqRel) + 1;
            let _ = session.cancel_tx.send(next_gen);
        }

        // 1. Instant RAM cache hit
        let cached = { self.cache.write().await.get_and_touch((sid, idx)) };
        if let Some((bytes, content_type)) = cached {
            self.hits.fetch_add(1, Ordering::Relaxed);
            self.schedule_lookahead(session, idx);
            return Ok(ServedSegment {
                bytes,
                content_type,
                cache_state: "hit",
            });
        }

        // 2. Join already in-flight prefetch if one is running
        let existing_rx = { self.in_flight.read().await.get(&(sid, idx)).cloned() };
        if let Some(mut rx) = existing_rx {
            self.hits.fetch_add(1, Ordering::Relaxed);
            let awaited = wait_for_inflight(&mut rx).await;
            if let Ok((bytes, content_type)) = awaited {
                // Touch/unpin on delivery
                let _ = self.cache.write().await.get_and_touch((sid, idx));
                self.schedule_lookahead(session, idx);
                return Ok(ServedSegment {
                    bytes,
                    content_type,
                    cache_state: "wait",
                });
            }
        }

        // 3. Urgent foreground demand cache miss: bypasses background semaphore for 0ms queue delay,
        // and simultaneously kicks off parallel lookahead for `idx+1..=idx+3`!
        self.misses.fetch_add(1, Ordering::Relaxed);
        if session.verified.load(Ordering::Acquire) {
            self.schedule_lookahead(Arc::clone(&session), idx);
        }
        match self
            .fetch_and_cache(Arc::clone(&session), idx, false, false, true, None)
            .await
        {
            Ok((bytes, content_type)) => {
                session.verified.store(true, Ordering::Release);
                self.schedule_lookahead(session, idx);
                Ok(ServedSegment {
                    bytes,
                    content_type,
                    cache_state: "miss",
                })
            }
            Err(err) => {
                if let Ok(mut g) = session.last_error.lock() {
                    *g = Some(err.clone());
                }
                Err(err)
            }
        }
    }

    /// Pre-warms up to 4 specific segment indices (e.g. Skip Intro target `intro.end_sec`)
    /// in parallel and pins them against normal LRU eviction until served or cleared.
    pub async fn prewarm_segments(&self, req: PrewarmRequest) -> usize {
        let Some(session) = ({ self.sessions.read().await.get(&req.sid).cloned() }) else {
            return 0;
        };
        if session.failed.load(Ordering::Acquire) {
            return 0;
        }
        let mut seen = HashSet::new();
        let mut scheduled = 0usize;
        for idx in req.indices.into_iter().take(MAX_PINNED_SEGMENTS) {
            if idx >= session.segments.len() || !seen.insert(idx) {
                continue;
            }
            let already_cached = { self.cache.read().await.contains((session.sid, idx)) };
            if already_cached {
                if let Some(entry) = self.cache.write().await.entries.get_mut(&(session.sid, idx)) {
                    entry.pinned = true;
                }
                scheduled += 1;
                continue;
            }
            let me = self.clone();
            let sess = Arc::clone(&session);
            tokio::spawn(async move {
                // Skip Intro pre-warm is NEVER cancelled by minor playhead seeks, only by `clear()`
                let _ = me.fetch_and_cache(sess, idx, true, false, false, None).await;
            });
            scheduled += 1;
        }
        scheduled
    }

    /// Clears all sessions and cached segment memory (called on episode change / player close).
    pub async fn clear(&self) {
        self.sessions.write().await.clear();
        self.cache.write().await.clear();
        self.in_flight.write().await.clear();
    }

    fn schedule_lookahead(&self, session: Arc<PlaylistSession>, current_idx: usize) {
        if session.failed.load(Ordering::Acquire) {
            return;
        }
        let max_idx = session.segments.len();
        let my_gen = session.lookahead_gen.load(Ordering::Acquire);
        for offset in 1..=PREFETCH_AHEAD {
            let next_idx = current_idx + offset;
            if next_idx >= max_idx {
                break;
            }
            let me = self.clone();
            let sess = Arc::clone(&session);
            let cancel_rx = session.cancel_tx.subscribe();
            tokio::spawn(async move {
                let already = {
                    let cached = me.cache.read().await.contains((sess.sid, next_idx));
                    let flying = me.in_flight.read().await.contains_key(&(sess.sid, next_idx));
                    cached || flying
                };
                if !already {
                    let _ = me
                        .fetch_and_cache(sess, next_idx, false, false, false, Some((my_gen, cancel_rx)))
                        .await;
                }
            });
        }
    }

    async fn fetch_and_cache(
        &self,
        session: Arc<PlaylistSession>,
        idx: usize,
        pinned: bool,
        early_verify: bool,
        urgent_demand: bool,
        cancel_guard: Option<(u64, watch::Receiver<u64>)>,
    ) -> InFlightResult {
        let key = (session.sid, idx);
        let url = session
            .segments
            .get(idx)
            .cloned()
            .ok_or_else(|| "index out of bounds".to_owned())?;

        // Atomically check cache & register in-flight waiter without holding any lock across `.await`.
        if let Some(hit) = self.cache.read().await.entries.get(&key) {
            return Ok((Arc::clone(&hit.bytes), hit.content_type.clone()));
        }

        let tx = {
            let mut guard = self.in_flight.write().await;
            if let Some(mut rx) = guard.get(&key).cloned() {
                drop(guard);
                return wait_for_inflight(&mut rx).await;
            }
            let (tx, rx) = watch::channel(None);
            guard.insert(key, rx);
            tx
        };

        let result = self
            .download_segment(
                Arc::clone(&session),
                idx,
                &url,
                early_verify,
                urgent_demand,
                cancel_guard,
            )
            .await;

        if let Ok((ref bytes, ref ct)) = result {
            let mut cguard = self.cache.write().await;
            cguard.insert(
                key,
                Arc::clone(bytes),
                ct.clone(),
                pinned,
                self.max_cache_bytes,
            );
        }

        let _ = tx.send(Some(result.clone()));
        self.in_flight.write().await.remove(&key);
        result
    }

    async fn download_segment(
        &self,
        session: Arc<PlaylistSession>,
        idx: usize,
        url: &str,
        early_verify: bool,
        urgent_demand: bool,
        mut cancel_guard: Option<(u64, watch::Receiver<u64>)>,
    ) -> InFlightResult {
        let _bg_permit = if urgent_demand {
            None
        } else {
            let permit = if let Some((my_gen, ref mut rx)) = cancel_guard {
                tokio::select! {
                    biased;
                    _ = rx.wait_for(|&g| g != my_gen) => {
                        return Err("cancelled by newer seek".to_owned());
                    }
                    p = self.bg_sem.acquire() => {
                        p.map_err(|_| "prefetch semaphore closed".to_owned())?
                    }
                }
            } else {
                self.bg_sem
                    .acquire()
                    .await
                    .map_err(|_| "prefetch semaphore closed".to_owned())?
            };
            Some(permit)
        };

        let mut req = self
            .http
            .get(url)
            .header("User-Agent", &session.user_agent)
            .header("Accept", "*/*");
        if !session.origin.is_empty() {
            req = req.header("Origin", &session.origin);
        }
        if !session.referer.is_empty() {
            req = req.header("Referer", &session.referer);
        }

        let mut resp = if let Some((my_gen, ref mut rx)) = cancel_guard {
            tokio::select! {
                biased;
                _ = rx.wait_for(|&g| g != my_gen) => {
                    return Err("cancelled by newer seek".to_owned());
                }
                r = req.send() => r.map_err(|e| format!("upstream request failed: {e}"))?
            }
        } else {
            req.send()
                .await
                .map_err(|e| format!("upstream request failed: {e}"))?
        };

        let status = resp.status();
        if !status.is_success() {
            return Err(format!("upstream status {}", status.as_u16()));
        }
        if let Some(cl) = resp.content_length()
            && cl as usize > MAX_SEGMENT_BYTES
        {
            return Err("segment exceeds size limit".to_owned());
        }

        let content_type = resp
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok())
            .unwrap_or("video/mp2t")
            .to_owned();

        let cap = resp
            .content_length()
            .map(|c| (c as usize).min(MAX_SEGMENT_BYTES))
            .unwrap_or(256 * 1024);
        let mut buf = Vec::with_capacity(cap);
        let mut checked_header = false;

        loop {
            let next_chunk = if let Some((my_gen, ref mut rx)) = cancel_guard {
                tokio::select! {
                    biased;
                    _ = rx.wait_for(|&g| g != my_gen) => {
                        return Err("cancelled by newer seek".to_owned());
                    }
                    c = resp.chunk() => c.map_err(|e| format!("upstream read failed: {e}"))?
                }
            } else {
                resp.chunk()
                    .await
                    .map_err(|e| format!("upstream read failed: {e}"))?
            };
            let Some(chunk) = next_chunk else {
                break;
            };
            if buf.len().saturating_add(chunk.len()) > MAX_SEGMENT_BYTES {
                return Err("segment exceeds size limit".to_owned());
            }
            buf.extend_from_slice(&chunk);
            if !checked_header && buf.len() >= 192 {
                checked_header = true;
                if looks_like_html_challenge(&buf, &content_type) {
                    return Err("upstream returned html challenge".to_owned());
                }
                // First valid media bytes arrived (~0.5-1s)! Verify session & launch parallel
                // lookahead IMMEDIATELY without waiting 6s for the full 4.5MB segment to finish!
                if early_verify && !session.verified.swap(true, Ordering::AcqRel) {
                    self.schedule_lookahead(Arc::clone(&session), idx);
                }
            }
        }

        if buf.len() < 188 {
            return Err(format!("unexpected segment size {}", buf.len()));
        }
        if !checked_header && looks_like_html_challenge(&buf, &content_type) {
            return Err("upstream returned html challenge".to_owned());
        }

        let arc: Arc<[u8]> = Arc::from(buf);
        Ok((arc, content_type))
    }
}

async fn wait_for_inflight(rx: &mut watch::Receiver<Option<InFlightResult>>) -> InFlightResult {
    loop {
        if let Some(res) = rx.borrow().clone() {
            return res;
        }
        if rx.changed().await.is_err() {
            return Err("in-flight task dropped".to_owned());
        }
    }
}

fn playlist_fingerprint(segments: &[String]) -> String {
    let first = segments.first().map(String::as_str).unwrap_or("");
    let mid = segments
        .get(segments.len() / 2)
        .map(String::as_str)
        .unwrap_or("");
    let last = segments.last().map(String::as_str).unwrap_or("");
    format!("{}|{}|{}|{}", segments.len(), first, mid, last)
}

/// Validates that a segment URL is public `http`/`https` (prevents SSRF to loopback/private LAN).
#[must_use]
pub fn is_safe_upstream_url(raw: &str, allow_loopback: bool) -> bool {
    let Ok(parsed) = Url::parse(raw) else {
        return false;
    };
    if parsed.scheme() != "https" && parsed.scheme() != "http" {
        return false;
    }
    let Some(host) = parsed.host_str() else {
        return false;
    };
    if allow_loopback {
        return true;
    }
    let lower = host.to_ascii_lowercase();
    if lower == "localhost" || lower.ends_with(".local") {
        return false;
    }
    if let Ok(ip) = lower.parse::<IpAddr>() {
        return match ip {
            IpAddr::V4(v4) => {
                !v4.is_loopback() && !v4.is_private() && !v4.is_link_local() && !v4.is_unspecified()
            }
            IpAddr::V6(v6) => !v6.is_loopback() && !v6.is_unspecified(),
        };
    }
    true
}

/// Rejects HTML error/Cloudflare challenge pages while allowing disguised-MIME video chunks
/// (some free HLS proxies serve MPEG-TS bytes under `image/png` or `application/octet-stream`).
#[must_use]
pub fn looks_like_html_challenge(bytes: &[u8], content_type: &str) -> bool {
    let ct_lower = content_type.to_ascii_lowercase();
    let sample_len = bytes.len().min(256);
    let prefix = String::from_utf8_lossy(&bytes[..sample_len])
        .trim_start()
        .to_ascii_lowercase();
    let html_body = prefix.starts_with("<!doctype html")
        || prefix.starts_with("<html")
        || prefix.starts_with("<head")
        || prefix.contains("<title>just a moment")
        || prefix.contains("cloudflare");
    if html_body {
        return true;
    }
    // Plain text/html response that is not MPEG-TS (`0x47` sync byte) or fMP4 (`ftyp`/`styp`/`moof`)
    if ct_lower.contains("text/html") {
        let is_ts = bytes.first() == Some(&0x47) && bytes.get(188) == Some(&0x47);
        let is_mp4 = bytes.len() >= 8
            && matches!(&bytes[4..8], b"ftyp" | b"styp" | b"moof" | b"sidx" | b"mdat");
        return !is_ts && !is_mp4;
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::AtomicUsize;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn ssrf_guard_blocks_loopback_and_private_ips() {
        assert!(!is_safe_upstream_url("http://127.0.0.1:8080/seg.ts", false));
        assert!(!is_safe_upstream_url("http://localhost/seg.ts", false));
        assert!(!is_safe_upstream_url("http://192.168.1.5/seg.ts", false));
        assert!(!is_safe_upstream_url("file:///etc/passwd", false));
        assert!(is_safe_upstream_url("https://cdn.example.com/seg01.ts", false));
    }

    #[test]
    fn html_challenge_detector_allows_disguised_mpegts_and_blocks_cloudflare() {
        let mut ts = vec![0u8; 512];
        ts[0] = 0x47;
        ts[188] = 0x47;
        assert!(!looks_like_html_challenge(&ts, "image/png"));
        assert!(!looks_like_html_challenge(&ts, "text/html"));

        let cf = b"<!DOCTYPE html><html><head><title>Just a moment...</title></head><body>blocked</body></html>".repeat(4);
        assert!(looks_like_html_challenge(&cf, "text/html; charset=utf-8"));
        assert!(looks_like_html_challenge(&cf, "application/octet-stream"));
    }

    #[test]
    fn lru_eviction_preserves_pinned_skip_intro_segments() {
        let mut store = CacheStore::new();
        let make = |fill: u8| -> Arc<[u8]> { Arc::from(vec![fill; 1024]) };

        // Pin segment 10 (Skip Intro target), then fill cache beyond 3 KiB cap with regular segments.
        store.insert((1, 10), make(10), "video/mp2t".into(), true, 3072);
        store.insert((1, 0), make(0), "video/mp2t".into(), false, 3072);
        store.insert((1, 1), make(1), "video/mp2t".into(), false, 3072);
        store.insert((1, 2), make(2), "video/mp2t".into(), false, 3072);

        assert!(store.contains((1, 10)), "pinned segment must survive LRU eviction");
        assert!(!store.contains((1, 0)), "oldest unpinned segment should be evicted");
        assert!(store.total_bytes <= 3072);
    }

    #[tokio::test]
    async fn parallel_prefetch_canary_dedup_and_skip_prewarm() {
        let listener = TcpListener::bind("127.0.0.1:0").await.expect("bind mock cdn");
        let port = listener.local_addr().expect("addr").port();
        let req_count = Arc::new(AtomicUsize::new(0));
        let req_count_srv = Arc::clone(&req_count);

        tokio::spawn(async move {
            loop {
                let Ok((mut sock, _)) = listener.accept().await else {
                    break;
                };
                let counter = Arc::clone(&req_count_srv);
                tokio::spawn(async move {
                    let mut buf = [0u8; 1024];
                    let n = sock.read(&mut buf).await.unwrap_or(0);
                    let line = String::from_utf8_lossy(&buf[..n]);
                    let path = line
                        .lines()
                        .next()
                        .and_then(|l| l.split_whitespace().nth(1))
                        .unwrap_or("/");
                    counter.fetch_add(1, Ordering::Relaxed);
                    // Simulate mild 35ms upstream latency
                    tokio::time::sleep(Duration::from_millis(35)).await;
                    let idx_byte = path
                        .trim_start_matches("/seg_")
                        .trim_end_matches(".ts")
                        .parse::<u8>()
                        .unwrap_or(0);
                    let mut body = vec![idx_byte; 2048];
                    body[0] = 0x47;
                    body[188] = 0x47;
                    let hdr = format!(
                        "HTTP/1.1 200 OK\r\nContent-Type: video/mp2t\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                        body.len()
                    );
                    let _ = sock.write_all(hdr.as_bytes()).await;
                    let _ = sock.write_all(&body).await;
                });
            }
        });

        let segments: Vec<String> = (0..12)
            .map(|i| format!("http://127.0.0.1:{port}/seg_{i}.ts"))
            .collect();
        let prefetcher = HlsPrefetcher::new_for_test(1024 * 1024);

        let reg = prefetcher
            .register_playlist(RegisterPlaylistRequest {
                segments,
                origin: "https://player.example.com".into(),
                referer: "https://player.example.com/embed".into(),
                user_agent: String::new(),
                canary_idx: Some(1),
            })
            .await
            .expect("register");

        // Wait briefly for canary (seg 1) + lookahead (segs 2, 3, 4) to finish in parallel
        tokio::time::sleep(Duration::from_millis(220)).await;
        let st = prefetcher.session_status(reg.sid).await;
        assert!(st.verified, "canary must verify session");
        assert!(!st.failed);
        assert!(st.cached_segments >= 3, "lookahead should pre-cache segments 1..4");

        // Serving seg 2 must be an instant RAM cache hit!
        let seg2 = prefetcher.get_segment(reg.sid, 2).await.expect("get seg 2");
        assert_eq!(seg2.cache_state, "hit");
        assert_eq!(seg2.bytes[5], 2);

        // Pre-warm Skip Intro target segments (9, 10)
        let scheduled = prefetcher
            .prewarm_segments(PrewarmRequest {
                sid: reg.sid,
                indices: vec![9, 10],
            })
            .await;
        assert_eq!(scheduled, 2);
        tokio::time::sleep(Duration::from_millis(140)).await;

        let seg9 = prefetcher.get_segment(reg.sid, 9).await.expect("get seg 9");
        assert_eq!(seg9.cache_state, "hit", "Skip Intro target must be hot in RAM");
        assert_eq!(seg9.bytes[5], 9);

        let total_upstream = req_count.load(Ordering::Relaxed);
        assert!(total_upstream >= 5);

        prefetcher.clear().await;
        let after = prefetcher.session_status(reg.sid).await;
        assert!(!after.exists);
        assert_eq!(after.cache_bytes, 0);
    }
}
