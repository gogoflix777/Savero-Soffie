//! Supabase GoTrue Auth (Email/Password + Google OAuth Loopback PKCE + Auto-Refresh).

use crate::error::{BackendError, BackendResult};
use crate::storage;
use base64::Engine;
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use chrono::Utc;
use rand::RngCore;
use reqwest::Client;
use savero_core::config::AppConfig;
use savero_core::models::{AuthSession, CoupleProfile};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpListener;
use tokio::sync::oneshot;

#[derive(Debug, Deserialize)]
struct TokenResponse {
    access_token: String,
    refresh_token: String,
    expires_in: Option<i64>,
    expires_at: Option<i64>,
    user: TokenUser,
}

#[derive(Debug, Deserialize)]
struct TokenUser {
    id: String,
    email: Option<String>,
}

#[derive(Debug, Deserialize)]
struct AuthErrorPayload {
    error_description: Option<String>,
    msg: Option<String>,
    message: Option<String>,
}

#[derive(Debug, Deserialize)]
struct CoupleProfileRow {
    profile_name: String,
}

enum OAuthCallbackResult {
    PkceCode(String),
    ImplicitTokens {
        access_token: String,
        refresh_token: String,
        expires_in: i64,
    },
}

#[derive(Clone)]
pub struct AuthClient {
    http: Client,
    config: AppConfig,
}

impl AuthClient {
    #[must_use]
    pub fn new(config: AppConfig) -> Self {
        Self {
            http: crate::http_pool::shared_http_client(),
            config,
        }
    }

    pub async fn sign_in_email(&self, email: &str, password: &str) -> BackendResult<AuthSession> {
        if !self.config.is_supabase_configured() {
            return Err(BackendError::NotConfigured);
        }
        let url = format!(
            "{}/auth/v1/token?grant_type=password",
            self.config.supabase_url
        );
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Content-Type", "application/json")
            .json(&serde_json::json!({
                "email": email.trim(),
                "password": password,
            }))
            .send()
            .await?;

        let session = parse_token_response(resp).await?;
        let _ = storage::save_session(&session);
        Ok(session)
    }

    /// Launches Google OAuth via native OS browser (`ShellExecuteW` on Windows — zero `cmd.exe`,
    /// preserves every `&` query parameter verbatim) and captures callback on local loopback port.
    /// Supports both PKCE (`?code=`) and Implicit (`#access_token=`) callbacks plus cancellation.
    pub async fn sign_in_google_oauth(
        &self,
        cancel_rx: oneshot::Receiver<()>,
    ) -> BackendResult<AuthSession> {
        if !self.config.is_supabase_configured() {
            return Err(BackendError::NotConfigured);
        }

        // Prefer port 3000 (`http://localhost:3000/auth-callback` is pre-whitelisted in Supabase),
        // falling back seamlessly to an ephemeral loopback port if 3000 is busy.
        let (listener, redirect_uri) = match TcpListener::bind("127.0.0.1:3000").await {
            Ok(l) => (l, "http://localhost:3000/auth-callback".to_owned()),
            Err(_) => {
                let l = TcpListener::bind("127.0.0.1:0").await?;
                let port = l.local_addr()?.port();
                (l, format!("http://127.0.0.1:{port}/auth-callback"))
            }
        };

        let mut verifier_bytes = [0u8; 32];
        rand::rng().fill_bytes(&mut verifier_bytes);
        let code_verifier = URL_SAFE_NO_PAD.encode(verifier_bytes);
        let challenge_hash = Sha256::digest(code_verifier.as_bytes());
        let code_challenge = URL_SAFE_NO_PAD.encode(challenge_hash);

        let auth_url = format!(
            "{}/auth/v1/authorize?provider=google&redirect_to={}&code_challenge={}&code_challenge_method=s256",
            self.config.supabase_url,
            urlencoding::encode(&redirect_uri),
            urlencoding::encode(&code_challenge),
        );

        open_system_browser(&auth_url)?;

        // Pre-warm the shared TLS/TCP socket to Supabase while the user completes Google OAuth
        // in their browser so PKCE token exchange finishes in ~200ms even on high-latency VPN/WARP.
        let warm_http = self.http.clone();
        let warm_url = format!("{}/auth/v1/health", self.config.supabase_url);
        let warm_key = self.config.supabase_anon_key.clone();
        tokio::spawn(async move {
            let _ = warm_http
                .get(&warm_url)
                .header("apikey", &warm_key)
                .send()
                .await;
        });

        let callback = tokio::select! {
            _ = cancel_rx => {
                return Err(BackendError::Auth("login google dibatalkan".into()));
            }
            res = tokio::time::timeout(
                std::time::Duration::from_secs(180),
                wait_for_oauth_callback(&listener),
            ) => {
                res.map_err(|_| BackendError::Auth("waktu login google habis (tidak ada callback dari browser)".into()))??
            }
        };

        let session = match callback {
            OAuthCallbackResult::PkceCode(auth_code) => {
                let token_url =
                    format!("{}/auth/v1/token?grant_type=pkce", self.config.supabase_url);
                let payload = serde_json::json!({
                    "auth_code": auth_code,
                    "code_verifier": code_verifier,
                });
                let resp = match self
                    .http
                    .post(&token_url)
                    .header("apikey", &self.config.supabase_anon_key)
                    .header("Content-Type", "application/json")
                    .json(&payload)
                    .send()
                    .await
                {
                    Ok(r) => r,
                    Err(first_err) if first_err.is_connect() || first_err.is_timeout() => {
                        tokio::time::sleep(std::time::Duration::from_millis(600)).await;
                        self.http
                            .post(&token_url)
                            .header("apikey", &self.config.supabase_anon_key)
                            .header("Content-Type", "application/json")
                            .json(&payload)
                            .send()
                            .await?
                    }
                    Err(e) => return Err(e.into()),
                };
                parse_token_response(resp).await?
            }
            OAuthCallbackResult::ImplicitTokens {
                access_token,
                refresh_token,
                expires_in,
            } => {
                let user = self.fetch_user_info(&access_token).await?;
                AuthSession {
                    access_token,
                    refresh_token,
                    expires_at: Utc::now().timestamp() + expires_in.max(300),
                    user_id: user.id,
                    email: user.email.unwrap_or_default(),
                }
            }
        };

        let _ = storage::save_session(&session);
        Ok(session)
    }

    async fn fetch_user_info(&self, access_token: &str) -> BackendResult<TokenUser> {
        let url = format!("{}/auth/v1/user", self.config.supabase_url);
        let resp = self
            .http
            .get(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {access_token}"))
            .send()
            .await?;
        if !resp.status().is_success() {
            return Err(BackendError::ApiStatus {
                status: resp.status().as_u16(),
                body: resp.text().await.unwrap_or_default(),
            });
        }
        Ok(resp.json().await?)
    }

    pub async fn refresh_session(&self, refresh_token: &str) -> BackendResult<AuthSession> {
        if !self.config.is_supabase_configured() {
            return Err(BackendError::NotConfigured);
        }
        let url = format!(
            "{}/auth/v1/token?grant_type=refresh_token",
            self.config.supabase_url
        );
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Content-Type", "application/json")
            .json(&serde_json::json!({ "refresh_token": refresh_token }))
            .send()
            .await?;

        let session = parse_token_response(resp).await?;
        let _ = storage::save_session(&session);
        Ok(session)
    }

    /// Ensures the stored session is still valid, refreshing automatically if expiring soon.
    pub async fn ensure_valid_session(&self, current: AuthSession) -> BackendResult<AuthSession> {
        let now = Utc::now().timestamp();
        if current.expires_at > now + 90 {
            return Ok(current);
        }
        self.refresh_session(&current.refresh_token).await
    }

    pub async fn fetch_bound_profile(
        &self,
        session: &AuthSession,
    ) -> BackendResult<Option<CoupleProfile>> {
        let url = format!(
            "{}/rest/v1/couple_profiles?select=profile_name&user_id=eq.{}&limit=1",
            self.config.supabase_url,
            urlencoding::encode(&session.user_id)
        );
        let resp = self
            .http
            .get(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", session.access_token))
            .send()
            .await?;
        if !resp.status().is_success() {
            let status = resp.status().as_u16();
            let body = resp.text().await.unwrap_or_default();
            return Err(BackendError::ApiStatus { status, body });
        }
        let rows: Vec<CoupleProfileRow> = resp.json().await?;
        Ok(rows
            .first()
            .and_then(|r| CoupleProfile::from_db(&r.profile_name)))
    }

    pub async fn claim_profile(
        &self,
        session: &AuthSession,
        profile: CoupleProfile,
    ) -> BackendResult<CoupleProfile> {
        let url = format!("{}/rest/v1/couple_profiles", self.config.supabase_url);
        let resp = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {}", session.access_token))
            .header(
                "Prefer",
                "resolution=merge-duplicates,return=representation",
            )
            .json(&serde_json::json!({
                "user_id": session.user_id,
                "profile_name": profile.as_str(),
            }))
            .send()
            .await?;
        if !resp.status().is_success() {
            let status = resp.status().as_u16();
            let body = resp.text().await.unwrap_or_default();
            return Err(BackendError::ApiStatus { status, body });
        }
        Ok(profile)
    }

    pub async fn sign_out(&self, access_token: &str) {
        let url = format!("{}/auth/v1/logout", self.config.supabase_url);
        let _ = self
            .http
            .post(&url)
            .header("apikey", &self.config.supabase_anon_key)
            .header("Authorization", format!("Bearer {access_token}"))
            .send()
            .await;
        storage::clear_session();
    }
}

async fn parse_token_response(resp: reqwest::Response) -> BackendResult<AuthSession> {
    let status = resp.status();
    if !status.is_success() {
        let text = resp.text().await.unwrap_or_default();
        if let Ok(err) = serde_json::from_str::<AuthErrorPayload>(&text) {
            let detail = err
                .error_description
                .or(err.msg)
                .or(err.message)
                .unwrap_or(text);
            return Err(BackendError::Auth(detail));
        }
        return Err(BackendError::ApiStatus {
            status: status.as_u16(),
            body: text,
        });
    }
    let tok: TokenResponse = resp.json().await?;
    let now = Utc::now().timestamp();
    let expires_at = tok
        .expires_at
        .unwrap_or_else(|| now + tok.expires_in.unwrap_or(3600));
    Ok(AuthSession {
        access_token: tok.access_token,
        refresh_token: tok.refresh_token,
        expires_at,
        user_id: tok.user.id,
        email: tok.user.email.unwrap_or_default(),
    })
}

/// Loops cleanly across loopback HTTP requests (ignoring `/favicon.ico` & browser pre-connects),
/// handling both PKCE `?code=...` and Implicit `#access_token=...` via a lightweight HTML bridge.
async fn wait_for_oauth_callback(listener: &TcpListener) -> BackendResult<OAuthCallbackResult> {
    loop {
        let (mut stream, _) = listener.accept().await?;
        let mut buf = vec![0u8; 8192];
        let n = stream.read(&mut buf).await.unwrap_or(0);
        if n == 0 {
            continue;
        }
        let req = String::from_utf8_lossy(&buf[..n]);
        let first_line = req.lines().next().unwrap_or_default();
        let mut parts = first_line.split_whitespace();
        let method = parts.next().unwrap_or("GET");
        let path_and_query = parts.next().unwrap_or("/");

        if path_and_query.starts_with("/favicon") {
            let _ = stream
                .write_all(b"HTTP/1.1 204 No Content\r\nConnection: close\r\n\r\n")
                .await;
            continue;
        }

        // Implicit fragment relay posted by callback HTML when Supabase returns `#access_token=...`
        if method.eq_ignore_ascii_case("POST") && path_and_query.starts_with("/auth-fragment") {
            let mut full_req = buf[..n].to_vec();
            let header_end = full_req
                .windows(4)
                .position(|w| w == b"\r\n\r\n")
                .map(|p| p + 4);
            if let Some(h_end) = header_end {
                let headers_str = String::from_utf8_lossy(&full_req[..h_end]);
                let content_len: usize = headers_str
                    .lines()
                    .find_map(|line| {
                        let (k, v) = line.split_once(':')?;
                        if k.trim().eq_ignore_ascii_case("content-length") {
                            v.trim().parse::<usize>().ok()
                        } else {
                            None
                        }
                    })
                    .unwrap_or(0)
                    .min(16_384);
                while full_req.len().saturating_sub(h_end) < content_len {
                    let mut chunk = [0u8; 2048];
                    match tokio::time::timeout(
                        std::time::Duration::from_secs(2),
                        stream.read(&mut chunk),
                    )
                    .await
                    {
                        Ok(Ok(0)) | Err(_) | Ok(Err(_)) => break,
                        Ok(Ok(m)) => full_req.extend_from_slice(&chunk[..m]),
                    }
                }
            }
            let full_str = String::from_utf8_lossy(&full_req);
            let body = full_str
                .split_once("\r\n\r\n")
                .map(|(_, b)| b)
                .unwrap_or("");
            let _ = stream
                .write_all(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK")
                .await;
            let _ = stream.shutdown().await;

            let fake = format!("http://localhost/?{}", body.trim().trim_start_matches('#'));
            if let Ok(parsed) = url::Url::parse(&fake) {
                let mut access = String::new();
                let mut refresh = String::new();
                let mut exp = 3600i64;
                let mut frag_err = None;
                for (k, v) in parsed.query_pairs() {
                    match k.as_ref() {
                        "access_token" => access = v.into_owned(),
                        "refresh_token" => refresh = v.into_owned(),
                        "expires_in" => exp = v.parse().unwrap_or(3600),
                        "error_description" | "error" if !v.is_empty() => {
                            frag_err = Some(v.into_owned());
                        }
                        _ => {}
                    }
                }
                if let Some(err) = frag_err {
                    return Err(BackendError::Auth(err));
                }
                if !access.is_empty() && !refresh.is_empty() {
                    return Ok(OAuthCallbackResult::ImplicitTokens {
                        access_token: access,
                        refresh_token: refresh,
                        expires_in: exp,
                    });
                }
            }
            continue;
        }

        let full = format!("http://localhost{path_and_query}");
        let mut found_code = None;
        let mut found_err = None;
        if let Ok(parsed) = url::Url::parse(&full) {
            for (k, v) in parsed.query_pairs() {
                if k == "code" && !v.is_empty() {
                    found_code = Some(v.into_owned());
                } else if (k == "error_description" || k == "error") && !v.is_empty() {
                    found_err = Some(v.into_owned());
                }
            }
        }

        if let Some(code) = found_code {
            let html = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\
                <!doctype html><html><body style='font-family:Segoe UI,sans-serif;background:#141312;color:#f5f4f2;display:flex;height:100vh;align-items:center;justify-content:center;margin:0'>\
                <div style='text-align:center;max-width:360px'><h2 style='margin-bottom:8px'>Login berhasil</h2>\
                <p style='color:#aca8a3;font-size:14px'>Kembali ke aplikasi Savero &amp; Soffie Desktop. Tab ini dapat ditutup.</p>\
                <script>setTimeout(function(){window.close();},1200);</script></div></body></html>";
            let _ = stream.write_all(html.as_bytes()).await;
            let _ = stream.shutdown().await;
            return Ok(OAuthCallbackResult::PkceCode(code));
        }

        if let Some(err) = found_err {
            let html = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\
                <!doctype html><html><body style='font-family:Segoe UI,sans-serif;background:#141312;color:#f5f4f2;display:flex;height:100vh;align-items:center;justify-content:center;margin:0'>\
                <div style='text-align:center'><h2>Login dibatalkan</h2><p style='color:#aca8a3'>{err}</p></div></body></html>"
            );
            let _ = stream.write_all(html.as_bytes()).await;
            let _ = stream.shutdown().await;
            return Err(BackendError::Auth(err));
        }

        // No `?code=` query param — could be implicit `#access_token=...` hash fragment!
        let bridge_html = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n\
            <!doctype html><html><body style='font-family:Segoe UI,sans-serif;background:#141312;color:#f5f4f2;display:flex;height:100vh;align-items:center;justify-content:center;margin:0'>\
            <div style='text-align:center' id='msg'><h2>Menyelesaikan login...</h2><p style='color:#aca8a3;font-size:14px'>Mengirim sesi ke Savero &amp; Soffie Desktop.</p></div>\
            <script>\
            if (window.location.hash && window.location.hash.length > 2) {\
              fetch('/auth-fragment', { method: 'POST', body: window.location.hash.slice(1) })\
                .then(function(){ document.getElementById('msg').innerHTML='<h2>Login berhasil</h2><p style=\"color:#aca8a3;font-size:14px\">Kembali ke aplikasi Savero &amp; Soffie Desktop.</p>'; setTimeout(function(){window.close();},1000); });\
            }\
            </script></body></html>";
        let _ = stream.write_all(bridge_html.as_bytes()).await;
        let _ = stream.shutdown().await;
    }
}

/// Opens a URL in the user's default browser using native Win32 `ShellExecuteW`
/// — avoids `cmd.exe` shell parsing completely so `&` query parameters are never mangled
/// and zero black console windows ever pop up.
#[cfg(windows)]
#[allow(unsafe_code)]
fn open_system_browser(url: &str) -> BackendResult<()> {
    use std::ffi::OsStr;
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::UI::Shell::ShellExecuteW;
    use windows_sys::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

    let verb: Vec<u16> = OsStr::new("open").encode_wide().chain(Some(0)).collect();
    let target: Vec<u16> = OsStr::new(url).encode_wide().chain(Some(0)).collect();
    // SAFETY: `verb` and `target` are valid NUL-terminated UTF-16 buffers that outlive `ShellExecuteW`.
    let res = unsafe {
        ShellExecuteW(
            std::ptr::null_mut(),
            verb.as_ptr(),
            target.as_ptr(),
            std::ptr::null(),
            std::ptr::null(),
            SW_SHOWNORMAL,
        )
    };
    if (res as isize) <= 32 {
        return Err(BackendError::Auth(
            "gagal membuka browser untuk login google".into(),
        ));
    }
    Ok(())
}

#[cfg(not(windows))]
fn open_system_browser(_url: &str) -> BackendResult<()> {
    Ok(())
}
