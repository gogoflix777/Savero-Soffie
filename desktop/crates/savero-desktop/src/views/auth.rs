//! Calm macOS Split Auth (Email/Password + Google OAuth Loopback PKCE + Profile Claim).

use crate::icons::{ICON_CHECK, ICON_CLOSE, ICON_MAXIMIZE, ICON_MINIMIZE, SvgIcon};
use crate::state::AppState;
use dioxus::prelude::*;
use savero_backend::auth::AuthClient;
use savero_core::models::CoupleProfile;
use tokio::sync::oneshot;

#[component]
pub fn AuthView() -> Element {
    let mut state = use_context::<AppState>();
    let mut email = use_signal(String::new);
    let mut password = use_signal(String::new);
    let mut email_busy = use_signal(|| false);
    let mut google_busy = use_signal(|| false);
    let mut claim_busy = use_signal(|| false);
    let mut google_cancel = use_signal(|| Option::<oneshot::Sender<()>>::None);
    let mut error_msg = use_signal(|| Option::<String>::None);

    let cfg = (state.config)();
    let needs_claim = (state.needs_profile_claim)();

    let mut handle_email_login = move |_| {
        let em = email().trim().to_owned();
        let pw = password();
        if em.is_empty() || pw.is_empty() {
            error_msg.set(Some("Masukkan email dan kata sandi akun kamu.".to_owned()));
            return;
        }
        email_busy.set(true);
        error_msg.set(None);
        let cfg_now = (state.config)();
        spawn(async move {
            let auth = AuthClient::new(cfg_now);
            match auth.sign_in_email(&em, &pw).await {
                Ok(sess) => state.hydrate_after_auth(sess),
                Err(e) => error_msg.set(Some(format!("Login gagal: {e}"))),
            }
            email_busy.set(false);
        });
    };

    let handle_google_login = move |_| {
        if google_busy() {
            return;
        }
        google_busy.set(true);
        error_msg.set(None);
        let (tx, rx) = oneshot::channel::<()>();
        google_cancel.set(Some(tx));
        let cfg_now = (state.config)();
        spawn(async move {
            let auth = AuthClient::new(cfg_now);
            match auth.sign_in_google_oauth(rx).await {
                Ok(sess) => state.hydrate_after_auth(sess),
                Err(e) => error_msg.set(Some(format!("Login Google: {e}"))),
            }
            google_cancel.set(None);
            google_busy.set(false);
        });
    };

    let cancel_google_login = move |_| {
        if let Some(tx) = google_cancel.write().take() {
            let _ = tx.send(());
        }
        google_busy.set(false);
    };

    let mut handle_claim = move |prof: CoupleProfile| {
        let Some(sess) = (state.session)() else {
            return;
        };
        claim_busy.set(true);
        let cfg_now = (state.config)();
        spawn(async move {
            let auth = AuthClient::new(cfg_now);
            match auth.claim_profile(&sess, prof).await {
                Ok(bound) => {
                    state.profile.set(Some(bound));
                    state.needs_profile_claim.set(false);
                    if let Some(supa) = (state.supabase)() {
                        state.start_realtime_and_load_all(supa, bound).await;
                    }
                }
                Err(e) => error_msg.set(Some(format!("Gagal memilih profil: {e}"))),
            }
            claim_busy.set(false);
        });
    };

    rsx! {
        header {
            class: "mac-titlebar",
            onmousedown: move |_| dioxus_desktop::window().drag(),
            div { class: "mac-titlebar-left",
                img {
                    class: "titlebar-logo",
                    src: "{state.asset_url(\"logo-couple-3d.png\")}",
                }
                span { class: "mac-titlebar-brand", "Savero & Soffie" }
            }
            div { class: "win-controls",
                button {
                    class: "win-btn",
                    title: "Perkecil",
                    onclick: move |_| dioxus_desktop::window().set_minimized(true),
                    SvgIcon { path: ICON_MINIMIZE, size: 14 }
                }
                button {
                    class: "win-btn",
                    title: "Perbesar",
                    onclick: move |_| {
                        let w = dioxus_desktop::window();
                        w.set_maximized(!w.is_maximized());
                    },
                    SvgIcon { path: ICON_MAXIMIZE, size: 13 }
                }
                button {
                    class: "win-btn close",
                    title: "Tutup",
                    onclick: move |_| dioxus_desktop::window().close(),
                    SvgIcon { path: ICON_CLOSE, size: 14 }
                }
            }
        }

        div { class: "auth-screen",
            // Left Quiet Editorial Brand Card
            div { class: "auth-hero",
                div { style: "display:flex;align-items:center;gap:12px;",
                    img {
                        src: "{state.asset_url(\"logo-couple-3d.png\")}",
                        style: "width:40px;height:40px;border-radius:10px;object-fit:cover;flex-shrink:0;",
                    }
                    span { style: "font-weight:600;font-size:15px;", "Savero & Soffie" }
                }

                div { style: "display:flex;flex-direction:column;gap:14px;max-width:400px;",
                    h1 {
                        style: "font-family:var(--font-display);font-size:32px;font-weight:600;letter-spacing:-0.03em;line-height:1.14;",
                        "Satu ruang bersama di layar laptop"
                    }
                    p { style: "color:var(--secondary-ink);font-size:14px;line-height:1.6;",
                        "Pesan langsung, Mimo AI, musik bersama bergaya Spotify Desktop, dan bioskop layar lebar tersinkron otomatis dengan iPhone."
                    }
                    div { style: "display:flex;align-items:center;gap:12px;margin-top:8px;",
                        div { style: "display:flex;align-items:center;",
                            img {
                                src: "{state.asset_url(\"chibis/savero-head-bahagia.png\")}",
                                style: "width:46px;height:46px;border-radius:50%;background:var(--canvas);border:2px solid var(--surface);object-fit:cover;",
                            }
                            img {
                                src: "{state.asset_url(\"chibis/soffie-head-bahagia.png\")}",
                                style: "width:46px;height:46px;border-radius:50%;background:var(--canvas);border:2px solid var(--surface);object-fit:cover;margin-left:-14px;",
                            }
                        }
                        span { style: "font-size:12px;color:var(--muted-ink);",
                            "Terkunci privat lewat akun pasangan"
                        }
                    }
                }

                div { style: "font-size:12px;color:var(--muted-ink);",
                    "Savero & Soffie Desktop v{cfg.app_version}"
                }
            }

            // Right Form Pane
            div { class: "auth-form-pane",
                if needs_claim {
                    div { class: "auth-card anim-enter",
                        div { style: "display:flex;flex-direction:column;gap:4px;",
                            h2 { style: "font-size:22px;font-weight:600;letter-spacing:-0.02em;",
                                "Pilih profil kamu"
                            }
                            p { style: "font-size:13px;color:var(--secondary-ink);",
                                "Akun ini belum terikat ke profil pasangan."
                            }
                        }
                        div { style: "display:grid;grid-template-columns:1fr 1fr;gap:12px;",
                            for prof in [CoupleProfile::Savero, CoupleProfile::Soffie] {
                                button {
                                    class: "panel-card",
                                    style: "align-items:center;text-align:center;cursor:pointer;gap:10px;",
                                    disabled: claim_busy(),
                                    onclick: move |_| handle_claim(prof),
                                    img {
                                        src: state.chibi_url(prof, "bahagia"),
                                        style: "width:60px;height:60px;border-radius:50%;object-fit:cover;",
                                    }
                                    span { style: "font-weight:600;font-size:15px;", "{prof.as_str()}" }
                                    span { style: "font-size:12px;color:var(--muted-ink);", "{prof.role_subtitle()}" }
                                }
                            }
                        }
                    }
                } else {
                    div { class: "auth-card anim-enter",
                        div { style: "display:flex;flex-direction:column;gap:4px;",
                            h2 { style: "font-size:22px;font-weight:600;letter-spacing:-0.02em;",
                                "Masuk ke akun"
                            }
                            p { style: "font-size:13px;color:var(--secondary-ink);",
                                "Gunakan akun Savero atau Soffie yang sama dengan iPhone."
                            }
                        }

                        if !cfg.is_supabase_configured() {
                            div {
                                style: "padding:12px;border-radius:10px;background:color-mix(in srgb,var(--sem-warning) 14%,transparent);border:1px solid var(--sem-warning);font-size:12px;",
                                "Supabase belum terkonfigurasi di lingkungan lokal."
                            }
                        }

                        if let Some(err) = error_msg() {
                            div {
                                style: "padding:10px 12px;border-radius:10px;background:color-mix(in srgb,var(--sem-danger) 14%,transparent);border:1px solid var(--sem-danger);font-size:12px;color:var(--ink);",
                                "{err}"
                            }
                        }

                        div { class: "field-group",
                            label { class: "field-label", "Email" }
                            input {
                                class: "text-input",
                                r#type: "email",
                                placeholder: "nama@email.com",
                                value: "{email}",
                                oninput: move |ev| email.set(ev.value()),
                            }
                        }

                        div { class: "field-group",
                            label { class: "field-label", "Kata sandi" }
                            input {
                                class: "text-input",
                                r#type: "password",
                                placeholder: "Kata sandi akun",
                                value: "{password}",
                                oninput: move |ev| password.set(ev.value()),
                                onkeydown: move |ev| {
                                    if ev.key() == Key::Enter {
                                        handle_email_login(());
                                    }
                                },
                            }
                        }

                        button {
                            class: "btn-primary",
                            style: "height:40px;width:100%;",
                            disabled: email_busy() || google_busy(),
                            onclick: move |_| handle_email_login(()),
                            if email_busy() {
                                div { class: "spinner" }
                                "Memproses..."
                            } else {
                                SvgIcon { path: ICON_CHECK, size: 16 }
                                "Masuk"
                            }
                        }

                        div { style: "display:flex;align-items:center;gap:12px;color:var(--muted-ink);font-size:12px;",
                            div { style: "flex:1;height:1px;background:var(--separator);" }
                            "atau"
                            div { style: "flex:1;height:1px;background:var(--separator);" }
                        }

                        if google_busy() {
                            div { style: "display:flex;gap:8px;",
                                button {
                                    class: "btn-secondary",
                                    style: "flex:1;height:40px;",
                                    disabled: true,
                                    div { class: "spinner" }
                                    "Menunggu browser..."
                                }
                                button {
                                    class: "btn-secondary",
                                    style: "height:40px;",
                                    onclick: cancel_google_login,
                                    "Batal"
                                }
                            }
                        } else {
                            button {
                                class: "btn-secondary",
                                style: "height:40px;width:100%;",
                                disabled: email_busy(),
                                onclick: handle_google_login,
                                "Masuk dengan Google"
                            }
                        }
                    }
                }
            }
        }
    }
}
