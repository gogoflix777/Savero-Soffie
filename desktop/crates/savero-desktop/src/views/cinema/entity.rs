use super::*;

/// Dedicated Apple TV × Netflix Entity Discovery Page supporting:
/// - **Actor** (`/person/{id}` -> filmography prioritizing Acting credits)
/// - **Director / Creator** (`/person/{id}` -> filmography prioritizing Directing/Creator credits)
/// - **Production Studio** (`/company/{id}` + `discover/movie?with_companies` + `discover/tv?with_companies`)
/// - **TV Network / Platform** (`/network/{id}` + `discover/tv?with_networks`)
#[component]
pub(super) fn CinemaEntityPageView(route: CinemaEntityRoute) -> Element {
    let mut state = use_context::<AppState>();
    let mut loading = use_signal(|| true);
    let mut person_detail = use_signal(|| None::<CinemaPersonDetail>);
    let mut org_detail = use_signal(|| None::<CinemaOrgDetail>);
    let mut bio_expanded = use_signal(|| false);
    let mut active_filter = use_signal(|| "all".to_owned());

    let route_key = format!("{route:?}");
    let route_fetch = route.clone();

    use_effect(use_reactive!(|(route_key,)| {
        let _ = route_key;
        let r = route_fetch.clone();
        loading.set(true);
        person_detail.set(None);
        org_detail.set(None);
        bio_expanded.set(false);
        match &r {
            CinemaEntityRoute::Person {
                prefer_directing: true,
                ..
            } => active_filter.set("directing".to_owned()),
            CinemaEntityRoute::Person {
                prefer_directing: false,
                ..
            } => active_filter.set("acting".to_owned()),
            CinemaEntityRoute::Studio { .. } => active_filter.set("all".to_owned()),
            CinemaEntityRoute::Network { .. } => active_filter.set("tv".to_owned()),
        }
        let tmdb = (state.tmdb)();
        spawn(async move {
            match r {
                CinemaEntityRoute::Person { id, .. } => {
                    if let Ok(det) = tmdb.fetch_person_detail(id).await {
                        let mut enrich_pool = det.known_for.clone();
                        enrich_pool.extend(det.acting_credits.iter().take(12).cloned());
                        enrich_pool.extend(det.directing_credits.iter().take(12).cloned());
                        person_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 18).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
                CinemaEntityRoute::Studio { id, .. } => {
                    if let Ok(det) = tmdb.fetch_studio_detail(id).await {
                        let mut enrich_pool =
                            det.movies.iter().take(12).cloned().collect::<Vec<_>>();
                        enrich_pool.extend(det.tv_shows.iter().take(12).cloned());
                        org_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 18).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
                CinemaEntityRoute::Network { id, .. } => {
                    if let Ok(det) = tmdb.fetch_network_detail(id).await {
                        let enrich_pool = det.tv_shows.iter().take(16).cloned().collect::<Vec<_>>();
                        org_detail.set(Some(det));
                        let enriched = tmdb.enrich_catalog_artworks(&enrich_pool, 16).await;
                        if !enriched.is_empty() {
                            state.card_artworks.write().extend(enriched);
                        }
                    }
                }
            }
            loading.set(false);
        });
    }));

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };
    let toggle_my_list = move |item: CinemaCatalogItem| {
        let Some(supa) = (state.supabase)() else {
            return;
        };
        let exists = state
            .my_list
            .peek()
            .iter()
            .any(|m| m.tmdb_id == item.tmdb_id && m.media_type == item.media_type);
        spawn(async move {
            let res = if exists {
                supa.remove_cinema_my_list_item(item.media_type, item.tmdb_id)
                    .await
            } else {
                supa.save_cinema_my_list_item(&item).await
            };
            if res.is_ok() {
                if let Ok(list) = supa.load_cinema_my_list().await {
                    state.my_list.set(list);
                }
                state.show_toast(if exists {
                    "Dihapus dari My List"
                } else {
                    "Ditambahkan ke My List"
                });
            }
        });
    };

    let (kind_badge, fallback_name, kind_icon) = match &route {
        CinemaEntityRoute::Person {
            name,
            prefer_directing: true,
            ..
        } => ("Sutradara / Kreator", name.as_str(), ICON_PERSON),
        CinemaEntityRoute::Person { name, .. } => ("Aktor / Pemeran", name.as_str(), ICON_PERSON),
        CinemaEntityRoute::Studio { name, .. } => ("Studio Produksi", name.as_str(), ICON_STUDIO),
        CinemaEntityRoute::Network { name, .. } => {
            ("Network / Saluran TV", name.as_str(), ICON_NETWORK)
        }
    };

    rsx! {
        div { class: "atv-cinema-shell",
            div { class: "entity-page-scroll stage-fade",
                div { class: "entity-page-inner",
                    header { class: "entity-topbar",
                        button {
                            class: "cw-back-pill",
                            onclick: move |_| state.pop_cinema_entity(),
                            SvgIcon { path: ICON_BACK, size: 15 }
                            span { "Kembali" }
                        }
                        span { class: "entity-kind-pill",
                            SvgIcon { path: kind_icon, size: 13 }
                            span { "{kind_badge}" }
                        }
                    }

                    if loading() && person_detail().is_none() && org_detail().is_none() {
                        div { class: "entity-hero-card",
                            div { class: "skel-block", style: "width:128px;height:128px;border-radius:50%;flex-shrink:0;" }
                            div { style: "flex:1;display:flex;flex-direction:column;gap:10px;",
                                div { class: "skel-block", style: "width:260px;height:28px;border-radius:8px;" }
                                div { class: "skel-block", style: "width:180px;height:14px;border-radius:6px;" }
                                div { class: "skel-block", style: "width:82%;height:14px;border-radius:6px;" }
                            }
                        }
                        div { class: "atv-grid-16x9",
                            for i in 0..8 {
                                div { key: "eskel-{i}", class: "skel-block", style: "aspect-ratio:16/9;border-radius:12px;" }
                            }
                        }
                    } else if let Some(person) = person_detail() {
                        div { class: "entity-hero-card",
                            div { class: "entity-portrait",
                                if let Some(p) = &person.profile_url {
                                    img { src: "{p}", alt: "{person.name}" }
                                } else {
                                    SvgIcon { path: ICON_PERSON, size: 42 }
                                }
                            }
                            div { class: "entity-hero-copy",
                                h1 { class: "entity-title", "{person.name}" }
                                div { class: "entity-meta-row tnum",
                                    span { class: "entity-meta-strong", "{person.known_for_department}" }
                                    if let Some(bd) = &person.birthday {
                                        span { "Lahir {bd}" }
                                    }
                                    if let Some(pb) = &person.place_of_birth {
                                        span { "{pb}" }
                                    }
                                    {
                                        let total_credits = person.acting_credits.len() + person.directing_credits.len();
                                        rsx! { span { "{total_credits} kredit" } }
                                    }
                                }
                                if !person.biography.is_empty() {
                                    p {
                                        class: if bio_expanded() { "entity-bio" } else { "entity-bio clamp-3" },
                                        "{person.biography}"
                                    }
                                    if person.biography.chars().count() > 220 {
                                        button {
                                            class: "cw-synopsis-more",
                                            onclick: move |_| bio_expanded.set(!bio_expanded()),
                                            if bio_expanded() { "Ringkas" } else { "Baca biografi lengkap" }
                                        }
                                    }
                                }
                            }
                        }

                        div { class: "entity-filter-tabs",
                            if !person.directing_credits.is_empty() {
                                button {
                                    class: if active_filter() == "directing" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                    onclick: move |_| active_filter.set("directing".to_owned()),
                                    "Disutradarai / Diciptakan ({person.directing_credits.len()})"
                                }
                            }
                            if !person.acting_credits.is_empty() {
                                button {
                                    class: if active_filter() == "acting" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                    onclick: move |_| active_filter.set("acting".to_owned()),
                                    "Pemeran ({person.acting_credits.len()})"
                                }
                            }
                            button {
                                class: if active_filter() == "movies" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                onclick: move |_| active_filter.set("movies".to_owned()),
                                "Film"
                            }
                            button {
                                class: if active_filter() == "tv" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                onclick: move |_| active_filter.set("tv".to_owned()),
                                "Serial"
                            }
                        }

                        {
                            let list: Vec<CinemaCatalogItem> = match active_filter().as_str() {
                                "directing" => person.directing_credits.clone(),
                                "movies" => {
                                    let mut all = if !person.directing_credits.is_empty()
                                        && matches!(route, CinemaEntityRoute::Person { prefer_directing: true, .. })
                                    {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    };
                                    all.retain(|x| x.media_type == CinemaMediaType::Movie);
                                    all
                                }
                                "tv" => {
                                    let mut all = if !person.directing_credits.is_empty()
                                        && matches!(route, CinemaEntityRoute::Person { prefer_directing: true, .. })
                                    {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    };
                                    all.retain(|x| x.media_type != CinemaMediaType::Movie);
                                    all
                                }
                                _ => {
                                    if person.acting_credits.is_empty() {
                                        person.directing_credits.clone()
                                    } else {
                                        person.acting_credits.clone()
                                    }
                                }
                            };
                            rsx! {
                                if list.is_empty() {
                                    div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                        "Belum ada judul di kategori ini."
                                    }
                                } else {
                                    div { class: "atv-grid-16x9",
                                        for item in list {
                                            TitledBackdropCard {
                                                key: "ep-{item.media_type.as_str()}-{item.tmdb_id}",
                                                rail_id: "entity-person",
                                                item,
                                                on_select: open_detail,
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if let Some(org) = org_detail() {
                        div { class: "entity-hero-card org",
                            div { class: "entity-org-logo-box",
                                if let Some(lg) = &org.logo_url {
                                    img { class: "entity-org-logo", src: "{lg}", alt: "{org.name}" }
                                } else {
                                    SvgIcon { path: if org.is_network { ICON_NETWORK } else { ICON_STUDIO }, size: 36 }
                                }
                            }
                            div { class: "entity-hero-copy",
                                h1 { class: "entity-title", "{org.name}" }
                                div { class: "entity-meta-row tnum",
                                    span { class: "entity-meta-strong",
                                        if org.is_network { "Saluran & Platform Penayang (Network)" } else { "Rumah Produksi (Studio)" }
                                    }
                                    if let Some(hq) = &org.headquarters {
                                        span { "{hq}" }
                                    }
                                    if let Some(oc) = &org.origin_country {
                                        span { "{oc}" }
                                    }
                                }
                                if !org.description.is_empty() {
                                    p { class: "entity-bio clamp-3", "{org.description}" }
                                }
                            }
                        }

                        if !org.is_network {
                            {
                                let total_org = org.movies.len() + org.tv_shows.len();
                                rsx! {
                                    div { class: "entity-filter-tabs",
                                        button {
                                            class: if active_filter() == "all" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("all".to_owned()),
                                            "Semua ({total_org})"
                                        }
                                        button {
                                            class: if active_filter() == "movies" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("movies".to_owned()),
                                            "Film ({org.movies.len()})"
                                        }
                                        button {
                                            class: if active_filter() == "tv" { "atv-cat-pill active" } else { "atv-cat-pill" },
                                            onclick: move |_| active_filter.set("tv".to_owned()),
                                            "Serial ({org.tv_shows.len()})"
                                        }
                                    }
                                }
                            }
                        }

                        {
                            let list: Vec<CinemaCatalogItem> = if org.is_network || active_filter() == "tv" {
                                org.tv_shows.clone()
                            } else if active_filter() == "movies" {
                                org.movies.clone()
                            } else {
                                let mut mixed = Vec::with_capacity(org.movies.len() + org.tv_shows.len());
                                for idx in 0..org.movies.len().max(org.tv_shows.len()) {
                                    if let Some(m) = org.movies.get(idx) { mixed.push(m.clone()); }
                                    if let Some(t) = org.tv_shows.get(idx) { mixed.push(t.clone()); }
                                }
                                mixed
                            };
                            rsx! {
                                if list.is_empty() {
                                    div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                                        "Belum ada katalog tersedia untuk {org.name}."
                                    }
                                } else {
                                    div { class: "atv-grid-16x9",
                                        for item in list {
                                            TitledBackdropCard {
                                                key: "eo-{item.media_type.as_str()}-{item.tmdb_id}",
                                                rail_id: "entity-org",
                                                item,
                                                on_select: open_detail,
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else {
                        div { style: "padding:40px 0;color:var(--muted-ink);font-size:13.5px;",
                            "Gagal memuat detail untuk {fallback_name}."
                        }
                    }
                }
            }

            // Keep Continuous Hover Portal & Preview Modal active inside Entity Pages too!
            CinemaContinuousPortal {
                on_toggle_list: toggle_my_list,
            }
        }
    }
}
