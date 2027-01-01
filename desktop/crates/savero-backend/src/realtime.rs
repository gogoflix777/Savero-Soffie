//! Pure Rust Supabase Realtime Phoenix Channels v2 WebSocket Client.
//! Subscribes to `postgres_changes` AND shares the exact `couple-ephemeral-chat`
//! broadcast channel with iOS (`RealtimeCoordinator.swift`) for Chat, Instant,
//! Listen Together Jam, and Watch Together Cinema sync!

use futures_util::{SinkExt, StreamExt};
use savero_core::config::AppConfig;
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicU64, Ordering};
use tokio::sync::{broadcast, mpsc};
use tokio_tungstenite::tungstenite::Message;

const EPHEMERAL_TOPIC: &str = "realtime:couple-ephemeral-chat";
const DB_CHANGES_TOPIC: &str = "realtime:savero-desktop-sync";
const REALTIME_TABLES: [&str; 9] = [
    "chat_messages",
    "call_sessions",
    "cinema_watch_progress",
    "cinema_watch_sessions",
    "cinema_comments",
    "cinema_danmaku_messages",
    "music_listening_state",
    "daily_checkins",
    "profile_theme_preferences",
];

#[derive(Debug, Clone)]
pub enum RealtimeEvent {
    Connected,
    Disconnected,
    TableChanged {
        table: String,
    },
    Broadcast {
        event: String,
        payload: serde_json::Value,
    },
}

#[derive(Debug, Clone)]
pub struct RealtimeHandle {
    events_tx: broadcast::Sender<RealtimeEvent>,
    outbound_tx: mpsc::Sender<(String, serde_json::Value)>,
}

impl RealtimeHandle {
    #[must_use]
    pub fn subscribe(&self) -> broadcast::Receiver<RealtimeEvent> {
        self.events_tx.subscribe()
    }

    pub fn send_broadcast(&self, event: impl Into<String>, payload: serde_json::Value) {
        let _ = self.outbound_tx.try_send((event.into(), payload));
    }
}

#[derive(Debug, Serialize, Deserialize)]
struct PhoenixFrame {
    topic: String,
    event: String,
    payload: serde_json::Value,
    #[serde(rename = "ref")]
    msg_ref: Option<String>,
}

/// Spawns the background resilient Realtime WebSocket task and returns a handle.
#[must_use]
pub fn spawn_realtime(config: AppConfig, access_token: String) -> RealtimeHandle {
    let (events_tx, _) = broadcast::channel(128);
    let (outbound_tx, mut outbound_rx) = mpsc::channel::<(String, serde_json::Value)>(64);

    let tx_clone = events_tx.clone();
    tokio::spawn(async move {
        let seq = AtomicU64::new(1);
        let mut backoff_secs = 2u64;

        loop {
            let ws_url = config.realtime_ws_url();
            match tokio_tungstenite::connect_async(&ws_url).await {
                Ok((ws_stream, _)) => {
                    backoff_secs = 2;
                    let (mut write, mut read) = ws_stream.split();

                    // Join 1: Broadcast channel `couple-ephemeral-chat` (exact iOS parity!)
                    let join_broadcast = make_join_frame(
                        EPHEMERAL_TOPIC,
                        &access_token,
                        serde_json::json!({
                            "broadcast": { "ack": false, "self": false },
                            "presence": { "key": "" },
                            "postgres_changes": [],
                        }),
                        seq.fetch_add(1, Ordering::Relaxed),
                    );
                    let _ = write.send(Message::Text(join_broadcast.into())).await;

                    // Join 2: Postgres changes across all couple domains
                    let pg_filters: Vec<serde_json::Value> = REALTIME_TABLES
                        .iter()
                        .map(|t| {
                            serde_json::json!({
                                "event": "*",
                                "schema": "public",
                                "table": t,
                            })
                        })
                        .collect();
                    let join_db = make_join_frame(
                        DB_CHANGES_TOPIC,
                        &access_token,
                        serde_json::json!({
                            "broadcast": { "ack": false, "self": false },
                            "presence": { "key": "" },
                            "postgres_changes": pg_filters,
                        }),
                        seq.fetch_add(1, Ordering::Relaxed),
                    );
                    let _ = write.send(Message::Text(join_db.into())).await;

                    let _ = tx_clone.send(RealtimeEvent::Connected);
                    let mut hb = tokio::time::interval(std::time::Duration::from_secs(25));

                    loop {
                        tokio::select! {
                            _ = hb.tick() => {
                                let frame = PhoenixFrame {
                                    topic: "phoenix".to_owned(),
                                    event: "heartbeat".to_owned(),
                                    payload: serde_json::json!({}),
                                    msg_ref: Some(seq.fetch_add(1, Ordering::Relaxed).to_string()),
                                };
                                if let Ok(txt) = serde_json::to_string(&frame)
                                    && write.send(Message::Text(txt.into())).await.is_err()
                                {
                                    break;
                                }
                            }
                            Some((ev_name, payload)) = outbound_rx.recv() => {
                                let frame = PhoenixFrame {
                                    topic: EPHEMERAL_TOPIC.to_owned(),
                                    event: "broadcast".to_owned(),
                                    payload: serde_json::json!({
                                        "type": "broadcast",
                                        "event": ev_name,
                                        "payload": payload,
                                    }),
                                    msg_ref: Some(seq.fetch_add(1, Ordering::Relaxed).to_string()),
                                };
                                if let Ok(txt) = serde_json::to_string(&frame)
                                    && write.send(Message::Text(txt.into())).await.is_err()
                                {
                                    break;
                                }
                            }
                            maybe_msg = read.next() => {
                                match maybe_msg {
                                    Some(Ok(Message::Text(txt))) => {
                                        if let Some(ev) = parse_incoming_phoenix(&txt) {
                                            let _ = tx_clone.send(ev);
                                        }
                                    }
                                    Some(Ok(Message::Ping(p))) => {
                                        let _ = write.send(Message::Pong(p)).await;
                                    }
                                    Some(Ok(Message::Close(_))) | Some(Err(_)) | None => {
                                        break;
                                    }
                                    _ => {}
                                }
                            }
                        }
                    }

                    let _ = tx_clone.send(RealtimeEvent::Disconnected);
                }
                Err(_) => {
                    let _ = tx_clone.send(RealtimeEvent::Disconnected);
                }
            }

            tokio::time::sleep(std::time::Duration::from_secs(backoff_secs)).await;
            backoff_secs = (backoff_secs * 2).min(30);
        }
    });

    RealtimeHandle {
        events_tx,
        outbound_tx,
    }
}

fn make_join_frame(
    topic: &str,
    access_token: &str,
    config_obj: serde_json::Value,
    msg_ref: u64,
) -> String {
    let frame = PhoenixFrame {
        topic: topic.to_owned(),
        event: "phx_join".to_owned(),
        payload: serde_json::json!({
            "config": config_obj,
            "access_token": access_token,
        }),
        msg_ref: Some(msg_ref.to_string()),
    };
    serde_json::to_string(&frame).unwrap_or_default()
}

fn parse_incoming_phoenix(raw: &str) -> Option<RealtimeEvent> {
    let frame: PhoenixFrame = serde_json::from_str(raw).ok()?;
    match frame.event.as_str() {
        "postgres_changes" => {
            let table = frame
                .payload
                .get("data")
                .and_then(|d| d.get("table"))
                .and_then(|t| t.as_str())
                .unwrap_or("unknown")
                .to_owned();
            Some(RealtimeEvent::TableChanged { table })
        }
        "broadcast" => {
            let ev = frame
                .payload
                .get("event")
                .and_then(|e| e.as_str())
                .unwrap_or("")
                .to_owned();
            let inner = frame
                .payload
                .get("payload")
                .cloned()
                .unwrap_or(serde_json::Value::Null);
            if !ev.is_empty() {
                Some(RealtimeEvent::Broadcast {
                    event: ev,
                    payload: inner,
                })
            } else {
                None
            }
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_postgres_and_broadcast_frames() {
        let pg = r#"{"topic":"realtime:savero-desktop-sync","event":"postgres_changes","payload":{"data":{"table":"chat_messages","type":"INSERT"}},"ref":null}"#;
        assert!(matches!(
            parse_incoming_phoenix(pg),
            Some(RealtimeEvent::TableChanged { ref table }) if table == "chat_messages"
        ));

        let bc = r#"{"topic":"realtime:couple-ephemeral-chat","event":"broadcast","payload":{"event":"music_jam","payload":{"action":"play"}},"ref":null}"#;
        assert!(matches!(
            parse_incoming_phoenix(bc),
            Some(RealtimeEvent::Broadcast { ref event, ref payload })
                if event == "music_jam" && payload["action"] == "play"
        ));

        assert!(REALTIME_TABLES.contains(&"cinema_watch_sessions"));
        let wp = r#"{"topic":"realtime:savero-desktop-sync","event":"postgres_changes","payload":{"data":{"table":"cinema_watch_sessions","type":"UPDATE"}},"ref":null}"#;
        assert!(matches!(
            parse_incoming_phoenix(wp),
            Some(RealtimeEvent::TableChanged { ref table }) if table == "cinema_watch_sessions"
        ));
    }
}
