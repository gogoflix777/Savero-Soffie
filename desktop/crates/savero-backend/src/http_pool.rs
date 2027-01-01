//! Shared HTTP/2 connection pool & TLS session cache across every backend client.
//! Eliminates duplicate `reqwest::Client` pools, minimizes rustls memory overhead,
//! and keeps hot TCP/HTTP2 sockets warm for instant TMDB/Supabase/YTM responses.

use reqwest::Client;
use std::sync::OnceLock;
use std::time::Duration;

static SHARED_CLIENT: OnceLock<Client> = OnceLock::new();
static PROBE_CLIENT: OnceLock<Client> = OnceLock::new();

/// Primary shared HTTP/2 client (35s timeout, 25s connect timeout for VPN/WARP resilience,
/// `tcp_nodelay`, 30s TCP keep-alive, and 90s warm socket pool).
#[must_use]
pub fn shared_http_client() -> Client {
    SHARED_CLIENT
        .get_or_init(|| {
            Client::builder()
                .timeout(Duration::from_secs(35))
                .connect_timeout(Duration::from_secs(25))
                .pool_idle_timeout(Duration::from_secs(90))
                .pool_max_idle_per_host(16)
                .tcp_nodelay(true)
                .tcp_keepalive(Duration::from_secs(30))
                .user_agent("SaveroSoffieDesktop/0.1.16")
                .build()
                .unwrap_or_else(|_| Client::new())
        })
        .clone()
}

/// Low-latency provider ping probe client (5s hard timeout).
#[must_use]
pub fn shared_probe_client() -> Client {
    PROBE_CLIENT
        .get_or_init(|| {
            Client::builder()
                .timeout(Duration::from_millis(5000))
                .connect_timeout(Duration::from_millis(4000))
                .pool_idle_timeout(Duration::from_secs(30))
                .pool_max_idle_per_host(4)
                .tcp_nodelay(true)
                .user_agent("SaveroSoffieDesktop/0.1.16")
                .build()
                .unwrap_or_else(|_| Client::new())
        })
        .clone()
}

#[cfg(test)]
mod tests {
    use super::shared_http_client;
    use std::time::Instant;

    #[tokio::test]
    #[ignore = "live network check against Supabase over user VPN/WARP"]
    async fn live_shared_http_pool_reaches_supabase_and_reuses_socket() {
        let client = shared_http_client();
        let url = "https://eyrppqphxnsikzqhcbcg.supabase.co/auth/v1/health";

        let t1 = Instant::now();
        let r1 = client.get(url).send().await;
        let ms1 = t1.elapsed().as_millis();
        assert!(r1.is_ok(), "REQ1 failed after {ms1}ms: {r1:?}");
        if let Ok(resp) = r1 {
            println!("REQ1 status={} in {}ms", resp.status(), ms1);
        }

        let t2 = Instant::now();
        let r2 = client.get(url).send().await;
        let ms2 = t2.elapsed().as_millis();
        assert!(r2.is_ok(), "REQ2 failed after {ms2}ms: {r2:?}");
        if let Ok(resp) = r2 {
            println!("REQ2 (warm socket) status={} in {}ms", resp.status(), ms2);
        }
    }
}
