//! Pure Rust YouTube Music InnerTube Client, Official MV Resolver, LRCLIB Synced Lyrics,
//! AND Local Loopback HTTP Proxy (`127.0.0.1:<port>`) for zero-CORS audio streaming + static assets!

use crate::error::{BackendError, BackendResult};
use reqwest::Client;
use savero_core::models::{LyricLine, MusicTrack, SyncedLyricsResult};
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::RwLock;

struct StreamClientSpec {
    client_name: &'static str,
    client_id: &'static str,
    client_version: &'static str,
    user_agent: &'static str,
    os_name: &'static str,
    os_version: &'static str,
    device_make: &'static str,
    device_model: &'static str,
}

const STREAM_CLIENTS: [StreamClientSpec; 3] = [
    StreamClientSpec {
        client_name: "IOS_PRODUCER",
        client_id: "92",
        client_version: "0.147.945",
        user_agent: "com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        os_name: "iPhone",
        os_version: "18.3.2.22D82",
        device_make: "Apple",
        device_model: "iPhone16,2",
    },
    StreamClientSpec {
        client_name: "IOS",
        client_id: "5",
        client_version: "20.11.6",
        user_agent: "com.google.ios.youtube/20.11.6 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)",
        os_name: "iPhone",
        os_version: "18.3.2.22D82",
        device_make: "Apple",
        device_model: "iPhone16,2",
    },
    StreamClientSpec {
        client_name: "ANDROID",
        client_id: "3",
        client_version: "20.10.38",
        user_agent: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
        os_name: "Android",
        os_version: "14",
        device_make: "Google",
        device_model: "Pixel 8",
    },
];

#[derive(Debug, Clone)]
pub struct ResolvedAudio {
    pub url: String,
    pub user_agent: String,
    pub mime_type: String,
    pub resolved_at: Instant,
}

#[derive(Clone)]
pub struct YouTubeMusicClient {
    http: Client,
    stream_cache: Arc<RwLock<HashMap<String, ResolvedAudio>>>,
}

impl Default for YouTubeMusicClient {
    fn default() -> Self {
        Self::new()
    }
}

impl YouTubeMusicClient {
    #[must_use]
    pub fn new() -> Self {
        Self {
            http: crate::http_pool::shared_http_client(),
            stream_cache: Arc::new(RwLock::new(HashMap::new())),
        }
    }

    pub async fn search_songs(&self, query: &str) -> BackendResult<Vec<MusicTrack>> {
        let trimmed = query.trim();
        if trimmed.is_empty() {
            return Ok(Vec::new());
        }
        let body = serde_json::json!({
            "context": web_remix_context(),
            "query": trimmed,
            "params": "EgWKAQIIAWoKEAMQBBAJEAoQBQ==",
        });
        let resp = self
            .http
            .post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
            .header("Content-Type", "application/json")
            .header("Origin", "https://music.youtube.com")
            .header("Referer", "https://music.youtube.com/")
            .header(
                "User-Agent",
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36",
            )
            .json(&body)
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(BackendError::Media(format!(
                "YTM search HTTP {}",
                resp.status().as_u16()
            )));
        }
        let json: Value = resp.json().await?;
        let mut tracks = Vec::new();
        collect_ytm_tracks(&json, &mut tracks);
        tracks.truncate(30);
        Ok(tracks)
    }

    /// Resolves a direct audio stream URL via verified InnerTube clients (`IOS_PRODUCER` -> `IOS` -> `ANDROID`).
    pub async fn resolve_audio_stream(&self, video_id: &str) -> BackendResult<ResolvedAudio> {
        {
            let guard = self.stream_cache.read().await;
            if let Some(hit) = guard.get(video_id)
                && hit.resolved_at.elapsed() < Duration::from_secs(5400)
            {
                return Ok(hit.clone());
            }
        }

        for spec in &STREAM_CLIENTS {
            let body = serde_json::json!({
                "videoId": video_id,
                "contentCheckOk": true,
                "racyCheckOk": true,
                "context": {
                    "client": {
                        "clientName": spec.client_name,
                        "clientVersion": spec.client_version,
                        "osName": spec.os_name,
                        "osVersion": spec.os_version,
                        "deviceMake": spec.device_make,
                        "deviceModel": spec.device_model,
                        "hl": "id",
                        "gl": "ID",
                    }
                }
            });
            let Ok(resp) = self
                .http
                .post("https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
                .header("Content-Type", "application/json")
                .header("User-Agent", spec.user_agent)
                .header("X-YouTube-Client-Name", spec.client_id)
                .header("X-YouTube-Client-Version", spec.client_version)
                .json(&body)
                .send()
                .await
            else {
                continue;
            };
            if !resp.status().is_success() {
                continue;
            }
            let Ok(json) = resp.json::<Value>().await else {
                continue;
            };
            if let Some(found) = extract_best_audio_stream(&json, spec.user_agent) {
                let mut guard = self.stream_cache.write().await;
                guard.insert(video_id.to_owned(), found.clone());
                return Ok(found);
            }
        }

        Err(BackendError::Media(format!(
            "tidak dapat memuat stream audio untuk {video_id}"
        )))
    }

    /// Resolves the true official Music Video counterpart video ID (exact YTM 1:1 counterpart first).
    pub async fn resolve_official_mv_id(&self, track: &MusicTrack) -> Option<String> {
        let vid = track.video_id();
        if !vid.is_empty() && !vid.starts_with("itunes-") {
            let next_body = serde_json::json!({
                "context": web_remix_context(),
                "videoId": vid,
                "playlistId": format!("RDAMVM{vid}"),
                "isAudioOnly": false,
            });
            if let Ok(resp) = self
                .http
                .post("https://music.youtube.com/youtubei/v1/next?prettyPrint=false")
                .header("Content-Type", "application/json")
                .header("Origin", "https://music.youtube.com")
                .json(&next_body)
                .send()
                .await
                && let Ok(json) = resp.json::<Value>().await
                && let Some(omv) = extract_mv_counterpart(&json, vid)
            {
                return Some(omv);
            }
        }

        // Fallback: YTM Videos search
        let q = format!("{} {} official music video", track.title, track.artist);
        let body = serde_json::json!({
            "context": web_remix_context(),
            "query": q,
            "params": "EgWKAQIQAWoKEAMQBBAJEAoQBQ==",
        });
        if let Ok(resp) = self
            .http
            .post("https://music.youtube.com/youtubei/v1/search?prettyPrint=false")
            .header("Content-Type", "application/json")
            .header("Origin", "https://music.youtube.com")
            .json(&body)
            .send()
            .await
            && let Ok(json) = resp.json::<Value>().await
        {
            let mut found = Vec::new();
            collect_ytm_tracks(&json, &mut found);
            for item in found {
                let low = item.title.to_ascii_lowercase();
                if low.contains("karaoke") || low.contains("cover") || low.contains("lyric") {
                    continue;
                }
                if let Some(id) = item.youtube_video_id {
                    return Some(id);
                }
            }
        }
        Some(vid.to_owned())
    }

    /// Fetches synced lyrics from LRCLIB (free, zero API key).
    pub async fn fetch_synced_lyrics(
        &self,
        title: &str,
        artist: &str,
        duration_sec: f64,
    ) -> Option<SyncedLyricsResult> {
        let mut url = format!(
            "https://lrclib.net/api/get?track_name={}&artist_name={}",
            urlencoding::encode(title),
            urlencoding::encode(artist)
        );
        if duration_sec > 10.0 {
            url.push_str(&format!("&duration={}", duration_sec.round() as u64));
        }
        if let Ok(resp) = self
            .http
            .get(&url)
            .header("User-Agent", "SaveroSoffieDesktop/0.1")
            .send()
            .await
            && resp.status().is_success()
            && let Ok(json) = resp.json::<Value>().await
            && let Some(parsed) = parse_lrclib_entry(&json)
        {
            return Some(parsed);
        }

        let search_url = format!(
            "https://lrclib.net/api/search?q={}",
            urlencoding::encode(&format!("{title} {artist}"))
        );
        let resp = self
            .http
            .get(&search_url)
            .header("User-Agent", "SaveroSoffieDesktop/0.1")
            .send()
            .await
            .ok()?;
        let arr: Vec<Value> = resp.json().await.ok()?;
        for entry in arr {
            if let Some(parsed) = parse_lrclib_entry(&entry)
                && parsed.is_synced
            {
                return Some(parsed);
            }
        }
        None
    }
}

/// Spawns the local loopback HTTP server serving:
/// - `GET /audio/{video_id}`: CORS-free proxied YouTube Music audio with Range seeking
/// - `GET /asset/{path}`: Local bundled chibis, platform logos, and `livekit-client.umd.min.js`
/// - `POST/GET /hls/*`: Tier 3 canary-verified parallel HLS segment prefetcher & RAM cache
pub async fn spawn_local_media_server(
    ytm: YouTubeMusicClient,
    assets_root: PathBuf,
) -> BackendResult<u16> {
    let listener = TcpListener::bind("127.0.0.1:0").await?;
    let port = listener.local_addr()?.port();
    let http = crate::http_pool::shared_http_client();
    let asset_cache: Arc<RwLock<HashMap<String, Arc<[u8]>>>> =
        Arc::new(RwLock::new(HashMap::new()));
    let hls_prefetch = crate::hls_prefetch::HlsPrefetcher::new();

    tokio::spawn(async move {
        loop {
            let Ok((mut stream, _)) = listener.accept().await else {
                continue;
            };
            let _ = stream.set_nodelay(true);
            let ytm = ytm.clone();
            let http = http.clone();
            let assets = assets_root.clone();
            let cache = asset_cache.clone();
            let hls = hls_prefetch.clone();
            tokio::spawn(async move {
                let _ = handle_local_http(&mut stream, &ytm, &http, &assets, &cache, &hls).await;
            });
        }
    });

    Ok(port)
}

struct ParsedLocalHttpRequest {
    method: String,
    path_raw: String,
    range_header: Option<String>,
    req_headers_header: Option<String>,
    body: Vec<u8>,
}

async fn read_local_http_request(
    stream: &mut tokio::net::TcpStream,
) -> BackendResult<Option<ParsedLocalHttpRequest>> {
    const MAX_HEADER_BYTES: usize = 16 * 1024;
    const MAX_BODY_BYTES: usize = 2 * 1024 * 1024;

    let mut raw = Vec::with_capacity(4096);
    let mut chunk = [0u8; 4096];
    let header_end = loop {
        let n = stream.read(&mut chunk).await?;
        if n == 0 {
            if raw.is_empty() {
                return Ok(None);
            }
            break raw.len();
        }
        raw.extend_from_slice(&chunk[..n]);
        if let Some(pos) = raw.windows(4).position(|w| w == b"\r\n\r\n") {
            break pos + 4;
        }
        if raw.len() >= MAX_HEADER_BYTES {
            break raw.len();
        }
    };

    let header_text = String::from_utf8_lossy(&raw[..header_end]);
    let mut lines = header_text.lines();
    let first = lines.next().unwrap_or_default();
    let mut parts = first.split_whitespace();
    let method = parts.next().unwrap_or("GET").to_ascii_uppercase();
    let path_raw = parts.next().unwrap_or("/").to_owned();

    let mut range_header: Option<String> = None;
    let mut req_headers_header: Option<String> = None;
    let mut content_length: usize = 0;

    for line in lines {
        if let Some((k, v)) = line.split_once(':') {
            let key = k.trim();
            let val = v.trim();
            if key.eq_ignore_ascii_case("range") {
                range_header = Some(val.to_owned());
            } else if key.eq_ignore_ascii_case("access-control-request-headers") {
                req_headers_header = Some(val.to_owned());
            } else if key.eq_ignore_ascii_case("content-length")
                && let Ok(cl) = val.parse::<usize>()
            {
                content_length = cl.min(MAX_BODY_BYTES);
            }
        }
    }

    let mut body = if header_end < raw.len() {
        raw[header_end..].to_vec()
    } else {
        Vec::new()
    };

    while body.len() < content_length {
        let remaining = content_length - body.len();
        let to_read = remaining.min(chunk.len());
        let n = stream.read(&mut chunk[..to_read]).await?;
        if n == 0 {
            break;
        }
        body.extend_from_slice(&chunk[..n]);
    }
    if body.len() > content_length && content_length > 0 {
        body.truncate(content_length);
    }

    Ok(Some(ParsedLocalHttpRequest {
        method,
        path_raw,
        range_header,
        req_headers_header,
        body,
    }))
}

fn parse_query_u64(query: &str, key: &str) -> Option<u64> {
    for pair in query.split('&') {
        if let Some((k, v)) = pair.split_once('=')
            && k == key
        {
            return v.parse::<u64>().ok();
        }
    }
    None
}

async fn write_local_json(
    stream: &mut tokio::net::TcpStream,
    status: &str,
    json: &str,
) {
    let hdr = format!(
        "HTTP/1.1 {status}\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Expose-Headers: X-Savero-Cache, X-Savero-Fallback\r\nConnection: close\r\n\r\n",
        json.len()
    );
    let _ = stream.write_all(hdr.as_bytes()).await;
    let _ = stream.write_all(json.as_bytes()).await;
}

async fn handle_local_http(
    stream: &mut tokio::net::TcpStream,
    ytm: &YouTubeMusicClient,
    http: &Client,
    assets_root: &Path,
    asset_cache: &RwLock<HashMap<String, Arc<[u8]>>>,
    hls_prefetch: &crate::hls_prefetch::HlsPrefetcher,
) -> BackendResult<()> {
    let Some(req) = read_local_http_request(stream).await? else {
        return Ok(());
    };
    let path_raw = req.path_raw.as_str();
    let (path_only, query_str) = path_raw.split_once('?').unwrap_or((path_raw, ""));
    let range_header = req.range_header;

    if req.method == "OPTIONS" {
        let allow_hdrs = req
            .req_headers_header
            .as_deref()
            .filter(|s| !s.is_empty())
            .unwrap_or("Content-Type, Range");
        let resp = format!(
            "HTTP/1.1 204 No Content\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, POST, OPTIONS\r\nAccess-Control-Allow-Headers: {allow_hdrs}\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Max-Age: 86400\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        );
        let _ = stream.write_all(resp.as_bytes()).await;
        return Ok(());
    }

    if path_only == "/hls/register" && req.method == "POST" {
        match serde_json::from_slice::<crate::hls_prefetch::RegisterPlaylistRequest>(&req.body) {
            Ok(payload) => match hls_prefetch.register_playlist(payload).await {
                Ok(res) => {
                    let body = serde_json::to_string(&res).unwrap_or_else(|_| "{}".to_owned());
                    write_local_json(stream, "200 OK", &body).await;
                }
                Err(msg) => {
                    let body = serde_json::json!({ "error": msg }).to_string();
                    write_local_json(stream, "400 Bad Request", &body).await;
                }
            },
            Err(_) => {
                write_local_json(stream, "400 Bad Request", r#"{"error":"invalid json"}"#).await;
            }
        }
        return Ok(());
    }

    if path_only == "/hls/status" && req.method == "GET" {
        let sid = parse_query_u64(query_str, "sid").unwrap_or(0);
        let st = hls_prefetch.session_status(sid).await;
        let body = serde_json::to_string(&st).unwrap_or_else(|_| "{}".to_owned());
        write_local_json(stream, "200 OK", &body).await;
        return Ok(());
    }

    if path_only == "/hls/seg" && req.method == "GET" {
        let sid = parse_query_u64(query_str, "sid").unwrap_or(0);
        let idx = parse_query_u64(query_str, "idx").unwrap_or(u64::MAX) as usize;
        match hls_prefetch.get_segment(sid, idx).await {
            Ok(seg) => {
                let hdr = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: {}\r\nContent-Length: {}\r\nCache-Control: private, max-age=120\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Expose-Headers: Content-Length, X-Savero-Cache\r\nX-Savero-Cache: {}\r\nConnection: close\r\n\r\n",
                    seg.content_type,
                    seg.bytes.len(),
                    seg.cache_state
                );
                let _ = stream.write_all(hdr.as_bytes()).await;
                let _ = stream.write_all(&seg.bytes).await;
            }
            Err(_) => {
                let hdr = "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Private-Network: true\r\nAccess-Control-Expose-Headers: X-Savero-Fallback\r\nX-Savero-Fallback: 1\r\nConnection: close\r\n\r\n";
                let _ = stream.write_all(hdr.as_bytes()).await;
            }
        }
        return Ok(());
    }

    if path_only == "/hls/prewarm" && req.method == "POST" {
        match serde_json::from_slice::<crate::hls_prefetch::PrewarmRequest>(&req.body) {
            Ok(payload) => {
                let scheduled = hls_prefetch.prewarm_segments(payload).await;
                let body = serde_json::json!({ "scheduled": scheduled }).to_string();
                write_local_json(stream, "200 OK", &body).await;
            }
            Err(_) => {
                write_local_json(stream, "400 Bad Request", r#"{"error":"invalid json"}"#).await;
            }
        }
        return Ok(());
    }

    if path_only == "/hls/clear" && req.method == "POST" {
        hls_prefetch.clear().await;
        write_local_json(stream, "200 OK", r#"{"cleared":true}"#).await;
        return Ok(());
    }

    if path_only == "/yt-trailer-pool" {
        let html = r#"<!doctype html><html><head><meta charset="utf-8"><meta name="referrer" content="strict-origin-when-cross-origin">
<link rel="preconnect" href="https://www.youtube-nocookie.com" crossorigin>
<link rel="preconnect" href="https://www.youtube.com" crossorigin>
<link rel="preconnect" href="https://i.ytimg.com" crossorigin>
<link rel="preconnect" href="https://s.ytimg.com" crossorigin>
<style>
html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:transparent;}
#yt-wrap,#yt-fallback{position:fixed;inset:0;width:100%;height:100%;border:0;pointer-events:none;opacity:0;transition:opacity 320ms cubic-bezier(0.22,1,0.36,1);}
#yt-wrap.ready,#yt-fallback.ready{opacity:1;}
#yt-wrap iframe{width:100%;height:100%;border:0;pointer-events:none;}
</style></head><body>
<div id="yt-wrap"><div id="yt-player"></div></div>
<iframe id="yt-fallback" style="display:none;" referrerpolicy="strict-origin-when-cross-origin" allow="autoplay; encrypted-media"></iframe>
<script>
var player=null,apiReady=false,currentVid='',pendingLoad=null,revealedVid='',fbTimer=null,usingFallback=false;
var wrap=document.getElementById('yt-wrap'),fb=document.getElementById('yt-fallback');
function notifyReady(vid){
  if(!vid||vid!==currentVid||revealedVid===vid)return;
  revealedVid=vid;
  if(fbTimer){clearTimeout(fbTimer);fbTimer=null;}
  if(usingFallback){fb.classList.add('ready');}else{wrap.classList.add('ready');}
  try{window.parent.postMessage({__saveroTrailerReady:true,vid:vid},'*');}catch(_){}
}
function hideStage(){
  revealedVid='';
  wrap.classList.remove('ready');
  fb.classList.remove('ready');
}
function armFallback(vid,muted,start){
  if(fbTimer){clearTimeout(fbTimer);fbTimer=null;}
  fbTimer=setTimeout(function(){
    if(!vid||vid!==currentVid||revealedVid===vid)return;
    usingFallback=true;
    wrap.style.display='none';
    fb.style.display='block';
    fb.classList.remove('ready');
    var m=muted?1:0,s=Math.max(0,start|0);
    fb.src='https://www.youtube-nocookie.com/embed/'+encodeURIComponent(vid)+'?autoplay=1&mute='+m+'&controls=0&modestbranding=1&rel=0&iv_load_policy=3&loop=1&playlist='+encodeURIComponent(vid)+'&playsinline=1&disablekb=1&fs=0&cc_load_policy=0&enablejsapi=1&start='+s;
  },1850);
}
function loadNow(req){
  if(!req||!req.vid)return;
  var vid=String(req.vid).replace(/[^A-Za-z0-9_-]/g,'').slice(0,20);
  if(!vid)return;
  var muted=req.muted!==false;
  var start=Math.max(0,req.start|0);
  if(currentVid===vid&&revealedVid===vid&&!usingFallback){
    try{
      if(player){
        if(muted)player.mute();else player.unMute();
        player.playVideo();
      }
    }catch(_){}
    try{window.parent.postMessage({__saveroTrailerReady:true,vid:vid},'*');}catch(_){}
    return;
  }
  currentVid=vid;
  hideStage();
  if(player&&apiReady){
    usingFallback=false;
    fb.style.display='none';
    fb.src='about:blank';
    wrap.style.display='block';
    try{
      if(muted)player.mute();else player.unMute();
      player.loadVideoById({videoId:vid,startSeconds:start});
      armFallback(vid,muted,start);
      return;
    }catch(_){}
  }
  pendingLoad={vid:vid,muted:muted,start:start};
  armFallback(vid,muted,start);
}
window.onYouTubeIframeAPIReady=function(){
  try{
    player=new YT.Player('yt-player',{
      host:'https://www.youtube-nocookie.com',
      width:'100%',
      height:'100%',
      playerVars:{autoplay:0,mute:1,controls:0,modestbranding:1,rel:0,iv_load_policy:3,playsinline:1,disablekb:1,fs:0,cc_load_policy:0,enablejsapi:1,origin:location.origin},
      events:{
        onReady:function(){
          apiReady=true;
          if(pendingLoad){var r=pendingLoad;pendingLoad=null;loadNow(r);}
        },
        onStateChange:function(ev){
          if(ev.data===1&&currentVid){notifyReady(currentVid);}
          else if(ev.data===0&&currentVid&&player){try{player.seekTo(0,true);player.playVideo();}catch(_){}}
        },
        onError:function(){
          if(currentVid&&!usingFallback){armFallback(currentVid,true,0);}
        }
      }
    });
  }catch(_){}
};
(function(){var s=document.createElement('script');s.src='https://www.youtube.com/iframe_api';s.async=true;document.head.appendChild(s);})();
window.addEventListener('message',function(e){
  var d=e.data;if(!d)return;
  if(d.__saveroYtPlaying){if(currentVid)notifyReady(currentVid);return;}
  if(d.saveroYtLoad){loadNow(d.saveroYtLoad);return;}
  if(d.saveroYt==='stopVideo'){
    currentVid='';pendingLoad=null;if(fbTimer){clearTimeout(fbTimer);fbTimer=null;}
    hideStage();
    try{if(player&&apiReady){player.mute();player.stopVideo();}}catch(_){}
    if(usingFallback){fb.src='about:blank';fb.style.display='none';wrap.style.display='block';usingFallback=false;}
    return;
  }
  if(d.saveroYt==='mute'||d.saveroYt==='unMute'||d.saveroYt==='pauseVideo'||d.saveroYt==='playVideo'){
    if(usingFallback&&fb.contentWindow){
      try{fb.contentWindow.postMessage(JSON.stringify({event:'command',func:d.saveroYt,args:[]}),'*');}catch(_){}
      try{fb.contentWindow.postMessage({__saveroYtCmd:d.saveroYt},'*');}catch(_){}
    }else if(player&&apiReady){
      try{
        if(d.saveroYt==='mute')player.mute();
        else if(d.saveroYt==='unMute'){player.unMute();player.setVolume(85);}
        else if(d.saveroYt==='pauseVideo')player.pauseVideo();
        else if(d.saveroYt==='playVideo')player.playVideo();
      }catch(_){}
    }
  }
});
</script></body></html>"#;
        let header = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
            html.len()
        );
        let _ = stream.write_all(header.as_bytes()).await;
        let _ = stream.write_all(html.as_bytes()).await;
        return Ok(());
    }

    if let Some(vid_raw) = path_only.strip_prefix("/yt-trailer/") {
        let vid = vid_raw.trim_matches('/');
        let valid_id = !vid.is_empty()
            && vid.len() <= 20
            && vid
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_');
        if !valid_id {
            let _ = stream
                .write_all(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
                .await;
            return Ok(());
        }
        let query = path_raw.split_once('?').map(|(_, q)| q).unwrap_or("");
        let mut muted = "1";
        let mut start = "0";
        for pair in query.split('&') {
            if let Some((k, v)) = pair.split_once('=') {
                if k == "mute" && (v == "0" || v == "1") {
                    muted = v;
                } else if k == "start" && v.bytes().all(|b| b.is_ascii_digit()) && !v.is_empty() {
                    start = v;
                }
            }
        }
        let html = format!(
            "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"referrer\" content=\"strict-origin-when-cross-origin\"><link rel=\"preconnect\" href=\"https://www.youtube-nocookie.com\" crossorigin><link rel=\"preconnect\" href=\"https://i.ytimg.com\" crossorigin><style>html,body{{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:transparent;}}#yt{{position:fixed;inset:0;width:100%;height:100%;border:0;pointer-events:none;opacity:0;transition:opacity 360ms cubic-bezier(0.22,1,0.36,1);}}#yt.ready{{opacity:1;}}</style></head><body><iframe id=\"yt\" src=\"https://www.youtube-nocookie.com/embed/{vid}?autoplay=1&mute={muted}&controls=0&modestbranding=1&rel=0&iv_load_policy=3&loop=1&playlist={vid}&playsinline=1&disablekb=1&fs=0&cc_load_policy=0&enablejsapi=1&start={start}\" referrerpolicy=\"strict-origin-when-cross-origin\" allow=\"autoplay; encrypted-media\"></iframe><script>var f=document.getElementById('yt'),revealed=false;function reveal(){{if(revealed)return;revealed=true;f.classList.add('ready');try{{window.parent.postMessage({{__saveroTrailerReady:true,vid:'{vid}'}},'*');}}catch(_){{}}}}window.addEventListener('message',function(e){{var d=e.data;if(!d)return;if(d.__saveroYtPlaying){{reveal();return;}}if(!f.contentWindow)return;if(d.saveroYt==='mute'||d.saveroYt==='unMute'||d.saveroYt==='pauseVideo'||d.saveroYt==='playVideo'){{try{{f.contentWindow.postMessage(JSON.stringify({{event:'command',func:d.saveroYt,args:[]}}),'*');}}catch(_){{}}try{{f.contentWindow.postMessage({{__saveroYtCmd:d.saveroYt}},'*');}}catch(_){{}}}}}});</script></body></html>"
        );
        let header = format!(
            "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nCache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
            html.len()
        );
        let _ = stream.write_all(header.as_bytes()).await;
        let _ = stream.write_all(html.as_bytes()).await;
        return Ok(());
    }

    if let Some(rel) = path_only.strip_prefix("/asset/") {
        let clean_rel = rel.trim_start_matches('/');
        if clean_rel.contains("..") {
            let _ = stream
                .write_all(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\n\r\n")
                .await;
            return Ok(());
        }
        let cached = { asset_cache.read().await.get(clean_rel).cloned() };
        let bytes_opt: Option<Arc<[u8]>> = if let Some(hit) = cached {
            Some(hit)
        } else {
            let target = assets_root.join(clean_rel);
            match tokio::fs::read(&target).await {
                Ok(raw) => {
                    let arc: Arc<[u8]> = Arc::from(raw);
                    // Cache small bundled assets (chibis, platform SVGs, logos) in RAM for 0-disk I/O
                    if arc.len() <= 512 * 1024 {
                        let mut guard = asset_cache.write().await;
                        if guard.len() < 64 {
                            guard.insert(clean_rel.to_owned(), arc.clone());
                        }
                    }
                    Some(arc)
                }
                Err(_) => embedded_platform_asset(clean_rel).map(Arc::from),
            }
        };
        if let Some(bytes) = bytes_opt {
            let mime = guess_mime(clean_rel);
            let header = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: {mime}\r\nContent-Length: {}\r\nCache-Control: public, max-age=31536000, immutable\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n",
                bytes.len()
            );
            let _ = stream.write_all(header.as_bytes()).await;
            let _ = stream.write_all(&bytes).await;
        } else {
            let _ = stream
                .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")
                .await;
        }
        return Ok(());
    }

    if let Some(vid) = path_only.strip_prefix("/audio/") {
        let video_id = vid.trim();
        let Ok(resolved) = ytm.resolve_audio_stream(video_id).await else {
            let _ = stream
                .write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
                .await;
            return Ok(());
        };
        let mut req = http
            .get(&resolved.url)
            .header("User-Agent", &resolved.user_agent);
        if let Some(r) = &range_header {
            req = req.header("Range", r);
        }
        let Ok(mut upstream) = req.send().await else {
            let _ = stream
                .write_all(b"HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\n\r\n")
                .await;
            return Ok(());
        };
        let status = upstream.status();
        let status_line = if status.as_u16() == 206 {
            "HTTP/1.1 206 Partial Content"
        } else {
            "HTTP/1.1 200 OK"
        };
        let ct = upstream
            .headers()
            .get("content-type")
            .and_then(|v| v.to_str().ok())
            .unwrap_or(&resolved.mime_type);
        let mut resp_hdr = format!(
            "{status_line}\r\nContent-Type: {ct}\r\nAccept-Ranges: bytes\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n"
        );
        if let Some(cl) = upstream
            .headers()
            .get("content-length")
            .and_then(|v| v.to_str().ok())
        {
            resp_hdr.push_str(&format!("Content-Length: {cl}\r\n"));
        }
        if let Some(cr) = upstream
            .headers()
            .get("content-range")
            .and_then(|v| v.to_str().ok())
        {
            resp_hdr.push_str(&format!("Content-Range: {cr}\r\n"));
        }
        resp_hdr.push_str("\r\n");
        let _ = stream.write_all(resp_hdr.as_bytes()).await;

        while let Ok(Some(chunk)) = upstream.chunk().await {
            if stream.write_all(&chunk).await.is_err() {
                break;
            }
        }
        return Ok(());
    }

    let _ = stream
        .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")
        .await;
    Ok(())
}

fn embedded_platform_asset(rel: &str) -> Option<&'static [u8]> {
    match rel {
        "platforms/platform-netflix.svg" => Some(include_bytes!(
            "../../../assets/platforms/platform-netflix.svg"
        )),
        "platforms/platform-crunchyroll.svg" => Some(include_bytes!(
            "../../../assets/platforms/platform-crunchyroll.svg"
        )),
        "platforms/platform-prime.png" => Some(include_bytes!(
            "../../../assets/platforms/platform-prime.png"
        )),
        "platforms/platform-disney-dark.png" => Some(include_bytes!(
            "../../../assets/platforms/platform-disney-dark.png"
        )),
        "platforms/platform-disney-light.png" => Some(include_bytes!(
            "../../../assets/platforms/platform-disney-light.png"
        )),
        "platforms/platform-appletv-tpl.png" => Some(include_bytes!(
            "../../../assets/platforms/platform-appletv-tpl.png"
        )),
        "platforms/platform-max-tpl.png" => Some(include_bytes!(
            "../../../assets/platforms/platform-max-tpl.png"
        )),
        "platforms/platform-viu.png" => {
            Some(include_bytes!("../../../assets/platforms/platform-viu.png"))
        }
        "themes/hogwarts/classic.svg" => Some(include_bytes!(
            "../../../assets/themes/hogwarts/classic.svg"
        )),
        "themes/hogwarts/gryffindor.svg" => Some(include_bytes!(
            "../../../assets/themes/hogwarts/gryffindor.svg"
        )),
        "themes/hogwarts/slytherin.svg" => Some(include_bytes!(
            "../../../assets/themes/hogwarts/slytherin.svg"
        )),
        "themes/hogwarts/ravenclaw.svg" => Some(include_bytes!(
            "../../../assets/themes/hogwarts/ravenclaw.svg"
        )),
        "themes/hogwarts/hufflepuff.svg" => Some(include_bytes!(
            "../../../assets/themes/hogwarts/hufflepuff.svg"
        )),
        _ => None,
    }
}

fn guess_mime(path: &str) -> &'static str {
    let lower = path.to_ascii_lowercase();
    if lower.ends_with(".png") {
        "image/png"
    } else if lower.ends_with(".svg") {
        "image/svg+xml"
    } else if lower.ends_with(".jpg") || lower.ends_with(".jpeg") {
        "image/jpeg"
    } else if lower.ends_with(".ico") {
        "image/x-icon"
    } else if lower.ends_with(".js") {
        "application/javascript; charset=utf-8"
    } else if lower.ends_with(".css") {
        "text/css; charset=utf-8"
    } else {
        "application/octet-stream"
    }
}

fn web_remix_context() -> Value {
    serde_json::json!({
        "client": {
            "clientName": "WEB_REMIX",
            "clientVersion": "1.20260707.12.00",
            "hl": "id",
            "gl": "ID",
        }
    })
}

fn extract_best_audio_stream(json: &Value, ua: &str) -> Option<ResolvedAudio> {
    let adaptive = json
        .get("streamingData")?
        .get("adaptiveFormats")?
        .as_array()?;
    let mut best: Option<(i64, String, String)> = None;
    for fmt in adaptive {
        let Some(url) = fmt.get("url").and_then(|u| u.as_str()) else {
            continue;
        };
        let mime = fmt
            .get("mimeType")
            .and_then(|m| m.as_str())
            .unwrap_or("audio/mp4");
        if !mime.starts_with("audio/") {
            continue;
        }
        let itag = fmt.get("itag").and_then(|i| i.as_i64()).unwrap_or(0);
        let bitrate = fmt.get("bitrate").and_then(|b| b.as_i64()).unwrap_or(0);
        // Prefer audio/mp4 (itag 140/141) so WebView2 plays universally without Opus container quirks
        let score = if itag == 140 || mime.starts_with("audio/mp4") {
            bitrate + 1_000_000
        } else {
            bitrate
        };
        if best.as_ref().is_none_or(|b| score > b.0) {
            let clean_mime = mime.split(';').next().unwrap_or("audio/mp4").to_owned();
            best = Some((score, url.to_owned(), clean_mime));
        }
    }
    best.map(|(_, url, mime_type)| ResolvedAudio {
        url,
        user_agent: ua.to_owned(),
        mime_type,
        resolved_at: Instant::now(),
    })
}

fn extract_mv_counterpart(root: &Value, source_vid: &str) -> Option<String> {
    if let Some(obj) = root.as_object() {
        if let Some(wrapper) = obj.get("playlistPanelVideoWrapperRenderer") {
            let primary = wrapper
                .get("primaryRenderer")
                .and_then(|p| p.get("playlistPanelVideoRenderer"));
            if primary
                .and_then(|p| p.get("videoId"))
                .and_then(|v| v.as_str())
                == Some(source_vid)
                && let Some(counterparts) = wrapper.get("counterpart").and_then(|c| c.as_array())
            {
                for cp in counterparts {
                    if let Some(cp_id) = cp
                        .get("counterpartRenderer")
                        .and_then(|r| r.get("playlistPanelVideoRenderer"))
                        .and_then(|r| r.get("videoId"))
                        .and_then(|v| v.as_str())
                        && !cp_id.is_empty()
                    {
                        return Some(cp_id.to_owned());
                    }
                }
            }
        }
        for v in obj.values() {
            if let Some(found) = extract_mv_counterpart(v, source_vid) {
                return Some(found);
            }
        }
    } else if let Some(arr) = root.as_array() {
        for el in arr {
            if let Some(found) = extract_mv_counterpart(el, source_vid) {
                return Some(found);
            }
        }
    }
    None
}

fn collect_ytm_tracks(node: &Value, out: &mut Vec<MusicTrack>) {
    if let Some(obj) = node.as_object() {
        if let Some(item) = obj.get("musicResponsiveListItemRenderer")
            && let Some(track) = parse_ytm_list_item(item)
            && !out.iter().any(|t| t.id == track.id)
        {
            out.push(track);
        }
        for v in obj.values() {
            collect_ytm_tracks(v, out);
        }
    } else if let Some(arr) = node.as_array() {
        for el in arr {
            collect_ytm_tracks(el, out);
        }
    }
}

fn parse_ytm_list_item(item: &Value) -> Option<MusicTrack> {
    let vid = item
        .get("playlistItemData")
        .and_then(|p| p.get("videoId"))
        .and_then(|v| v.as_str())
        .or_else(|| {
            item.get("overlay")?
                .get("musicItemThumbnailOverlayRenderer")?
                .get("content")?
                .get("musicPlayButtonRenderer")?
                .get("playNavigationEndpoint")?
                .get("watchEndpoint")?
                .get("videoId")?
                .as_str()
        })?
        .to_owned();

    let cols = item.get("flexColumns")?.as_array()?;
    let title = extract_runs_text(cols.first()?)?;
    let meta_runs = cols
        .get(1)
        .and_then(|c| {
            c.get("musicResponsiveListItemFlexColumnRenderer")?
                .get("text")?
                .get("runs")?
                .as_array()
        })
        .cloned()
        .unwrap_or_default();

    let mut artist = String::new();
    let mut duration_sec = 0.0;
    for r in &meta_runs {
        let txt = r.get("text").and_then(|t| t.as_str()).unwrap_or("").trim();
        if txt.is_empty() || txt == "•" || txt == "·" || txt.eq_ignore_ascii_case("song") {
            continue;
        }
        if let Some(sec) = parse_mm_ss(txt) {
            duration_sec = sec;
        } else if artist.is_empty() {
            artist = txt.to_owned();
        }
    }
    if artist.is_empty() {
        artist = "Unknown Artist".to_owned();
    }

    let artwork = item
        .get("thumbnail")
        .and_then(|t| t.get("musicThumbnailRenderer"))
        .and_then(|r| r.get("thumbnail"))
        .and_then(|t| t.get("thumbnails"))
        .and_then(|arr| arr.as_array())
        .and_then(|arr| arr.last())
        .and_then(|t| t.get("url"))
        .and_then(|u| u.as_str())
        .map(|u| {
            u.replace("w60-h60", "w544-h544")
                .replace("w120-h120", "w544-h544")
        });

    Some(MusicTrack {
        id: vid.clone(),
        youtube_video_id: Some(vid),
        title,
        artist,
        album: None,
        duration_seconds: duration_sec,
        artwork_url: artwork,
    })
}

fn extract_runs_text(col: &Value) -> Option<String> {
    let runs = col
        .get("musicResponsiveListItemFlexColumnRenderer")?
        .get("text")?
        .get("runs")?
        .as_array()?;
    let joined: String = runs
        .iter()
        .filter_map(|r| r.get("text").and_then(|t| t.as_str()))
        .collect();
    let trimmed = joined.trim();
    if trimmed.is_empty() {
        None
    } else {
        Some(trimmed.to_owned())
    }
}

fn parse_mm_ss(raw: &str) -> Option<f64> {
    let parts: Vec<&str> = raw.split(':').collect();
    match parts.as_slice() {
        [m, s] => Some(m.parse::<f64>().ok()? * 60.0 + s.parse::<f64>().ok()?),
        [h, m, s] => Some(
            h.parse::<f64>().ok()? * 3600.0
                + m.parse::<f64>().ok()? * 60.0
                + s.parse::<f64>().ok()?,
        ),
        _ => None,
    }
}

fn parse_lrclib_entry(entry: &Value) -> Option<SyncedLyricsResult> {
    if let Some(synced) = entry.get("syncedLyrics").and_then(|v| v.as_str())
        && !synced.trim().is_empty()
    {
        let mut lines = Vec::new();
        for (idx, raw) in synced.lines().enumerate() {
            if let Some((ms, text)) = parse_lrc_line(raw) {
                lines.push(LyricLine {
                    id: idx,
                    time_ms: ms,
                    text,
                });
            }
        }
        if !lines.is_empty() {
            return Some(SyncedLyricsResult {
                source_label: "LRCLIB Synced".to_owned(),
                is_synced: true,
                lines,
            });
        }
    }
    if let Some(plain) = entry.get("plainLyrics").and_then(|v| v.as_str())
        && !plain.trim().is_empty()
    {
        let lines: Vec<LyricLine> = plain
            .lines()
            .enumerate()
            .filter_map(|(idx, line)| {
                let t = line.trim();
                (!t.is_empty()).then(|| LyricLine {
                    id: idx,
                    time_ms: 0.0,
                    text: t.to_owned(),
                })
            })
            .collect();
        if !lines.is_empty() {
            return Some(SyncedLyricsResult {
                source_label: "LRCLIB".to_owned(),
                is_synced: false,
                lines,
            });
        }
    }
    None
}

fn parse_lrc_line(raw: &str) -> Option<(f64, String)> {
    let trimmed = raw.trim();
    if !trimmed.starts_with('[') {
        return None;
    }
    let close = trimmed.find(']')?;
    let ts = &trimmed[1..close];
    let body = trimmed[close + 1..].trim();
    if body.is_empty() {
        return None;
    }
    let (m_str, s_str) = ts.split_once(':')?;
    let m: f64 = m_str.parse().ok()?;
    let s: f64 = s_str.parse().ok()?;
    Some(((m * 60.0 + s) * 1000.0, body.to_owned()))
}
