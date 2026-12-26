//! Shared HTTP/2 connection pool & TLS session cache across every backend client.
//! Eliminates duplicate `reqwest::Client` pools, minimizes rustls memory overhead,
//! and keeps hot TCP/HTTP2 sockets warm for instant TMDB/Supabase/YTM responses.

use reqwest::Client;
use std::sync::OnceLock;
use std::time::Duration;

static SHARED_CLIENT: OnceLock<Client> = OnceLock::new();
static PROBE_CLIENT: OnceLock<Client> = OnceLock::new();

/// Primary shared HTTP/2 client (25s default timeout, `tcp_nodelay`, 90s keep-alive pool).
#[must_use]
pub fn shared_http_client() -> Client {
    SHARED_CLIENT
        .get_or_init(|| {
            Client::builder()
                .timeout(Duration::from_secs(25))
                .connect_timeout(Duration::from_secs(8))
                .pool_idle_timeout(Duration::from_secs(90))
                .pool_max_idle_per_host(8)
                .tcp_nodelay(true)
                .user_agent("SaveroSoffieDesktop/0.1.16")
                .build()
                .unwrap_or_else(|_| Client::new())
        })
        .clone()
}

/// Low-latency provider ping probe client (3.2s hard timeout).
#[must_use]
pub fn shared_probe_client() -> Client {
    PROBE_CLIENT
        .get_or_init(|| {
            Client::builder()
                .timeout(Duration::from_millis(3200))
                .connect_timeout(Duration::from_millis(2400))
                .pool_idle_timeout(Duration::from_secs(30))
                .pool_max_idle_per_host(4)
                .tcp_nodelay(true)
                .user_agent("SaveroSoffieDesktop/0.1.16")
                .build()
                .unwrap_or_else(|_| Client::new())
        })
        .clone()
}
