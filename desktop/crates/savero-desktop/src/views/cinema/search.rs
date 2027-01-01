use super::*;

const POPULAR_SEARCH_TERMS: [&str; 10] = [
    "Spider-Man",
    "Jujutsu Kaisen",
    "Stranger Things",
    "Interstellar",
    "The Amazing World of Gumball",
    "One Piece",
    "The Last of Us",
    "Spirited Away",
    "Dune",
    "Harry Potter",
];

fn levenshtein_distance(a: &str, b: &str) -> usize {
    let ac: Vec<char> = a.chars().collect();
    let bc: Vec<char> = b.chars().collect();
    let (m, n) = (ac.len(), bc.len());
    let mut dp = vec![vec![0usize; n + 1]; m + 1];
    for (i, row) in dp.iter_mut().enumerate().take(m + 1) {
        row[0] = i;
    }
    for (j, cell) in dp[0].iter_mut().enumerate().take(n + 1) {
        *cell = j;
    }
    for i in 1..=m {
        for j in 1..=n {
            let cost = usize::from(ac[i - 1] != bc[j - 1]);
            dp[i][j] = (dp[i - 1][j] + 1)
                .min(dp[i][j - 1] + 1)
                .min(dp[i - 1][j - 1] + cost);
        }
    }
    dp[m][n]
}

fn suggest_spelling_correction(query: &str, recent: &[String]) -> Option<String> {
    let q = query.trim();
    if q.chars().count() < 3 {
        return None;
    }
    let norm = q.to_ascii_lowercase();
    let max_dist = (norm.len() / 4).max(2);
    let mut best: Option<(usize, String)> = None;
    for cand in recent
        .iter()
        .map(String::as_str)
        .chain(POPULAR_SEARCH_TERMS.iter().copied())
    {
        let cl = cand.trim().to_ascii_lowercase();
        if cl.is_empty() || cl == norm {
            continue;
        }
        let d = levenshtein_distance(&norm, &cl);
        let max_len = norm.len().max(cl.len()).max(1);
        if d <= max_dist
            && (d as f64 / max_len as f64) <= 0.36
            && best.as_ref().is_none_or(|(bd, _)| d < *bd)
        {
            best = Some((d, cand.to_owned()));
        }
    }
    best.map(|(_, s)| s)
}

pub(super) fn person_initials(name: &str) -> String {
    let mut out = String::with_capacity(2);
    for part in name.split_whitespace().take(2) {
        if let Some(ch) = part.chars().next() {
            out.push(ch.to_ascii_uppercase());
        }
    }
    if out.is_empty() { "?".to_owned() } else { out }
}

/// GogoFlix-Grade Full-Canvas Search Experience (Unslopped Apple/macOS Craft):
/// - Accessible from ANY screen including Laman Player (Back `<` returns straight to your movie!)
/// - Multi-type TMDB search: Movies, Series, Anime & People (real portraits!)
/// - Filter pills with live counts + Sort (`Relevansi` / `Terbaru` / `Rating Tertinggi`)
/// - Recent Searches + Popular Quick Picks + Levenshtein `"Mungkin maksudmu..."` typo recovery!
#[component]
pub(super) fn CinemaFullSearchView() -> Element {
    let mut state = use_context::<AppState>();
    let mut search_res = use_signal(CinemaMultiSearchResult::default);
    let mut searching = use_signal(|| false);
    let mut filter_kind = use_signal(|| "all".to_owned());
    let mut sort_by = use_signal(|| "default".to_owned());
    let mut search_seq = use_signal(|| 0u64);

    let query_now = (state.cinema_search_query)();
    let query_eff = query_now.clone();
    let recent_list = (state.cinema_recent_searches)();

    // Auto-run debounced search whenever `cinema_search_query` changes (e.g. from topbar or Back/Forward!)
    use_effect(use_reactive!(|(query_eff,)| {
        let trimmed = query_eff.trim().to_owned();
        let seq = search_seq.peek().wrapping_add(1);
        search_seq.set(seq);
        if trimmed.len() < 2 {
            search_res.set(CinemaMultiSearchResult::default());
            searching.set(false);
            return;
        }
        searching.set(true);
        let tmdb = (state.tmdb)();
        spawn(async move {
            tokio::time::sleep(std::time::Duration::from_millis(240)).await;
            if *search_seq.peek() != seq {
                return;
            }
            if let Ok(found) = tmdb.search_multi_rich(&trimmed).await {
                if *search_seq.peek() != seq {
                    return;
                }
                let enriched = tmdb.enrich_catalog_artworks(&found.items, 12).await;
                if !enriched.is_empty() {
                    state.card_artworks.write().extend(enriched);
                }
                if *search_seq.peek() == seq {
                    search_res.set(found);
                }
            }
            if *search_seq.peek() == seq {
                searching.set(false);
            }
        });
    }));

    let open_detail = move |item: CinemaCatalogItem| {
        state.open_cinema_detail(item);
    };

    let data = search_res();
    let movies_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Movie)
        .count();
    let tv_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Tv)
        .count();
    let anime_cnt = data
        .items
        .iter()
        .filter(|x| x.media_type == CinemaMediaType::Anime)
        .count();
    let people_cnt = data.people.len();
    let all_cnt = data.items.len();

    let mut filtered_items: Vec<CinemaCatalogItem> = match filter_kind().as_str() {
        "movie" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Movie)
            .cloned()
            .collect(),
        "tv" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Tv)
            .cloned()
            .collect(),
        "anime" => data
            .items
            .iter()
            .filter(|x| x.media_type == CinemaMediaType::Anime)
            .cloned()
            .collect(),
        "person" => Vec::new(),
        _ => data.items.clone(),
    };

    match sort_by().as_str() {
        "newest" => {
            filtered_items.sort_by_key(|a| std::cmp::Reverse(a.release_year.unwrap_or(0)));
        }
        "top_rated" => filtered_items.sort_by(|a, b| b.vote_average.total_cmp(&a.vote_average)),
        _ => {}
    }

    let has_query = query_now.trim().len() >= 2;
    let did_you_mean = if has_query && !searching() && all_cnt == 0 && people_cnt == 0 {
        suggest_spelling_correction(&query_now, &recent_list)
    } else {
        None
    };

    rsx! {
        div { class: "atv-search-page stage-fade",
            div { class: "atv-search-header",
                div { class: "atv-search-pill-lg",
                    SvgIcon { path: ICON_SEARCH, size: 18 }
                    input {
                        autofocus: true,
                        placeholder: "Cari film, serial, anime, atau nama aktor & sutradara...",
                        value: "{query_now}",
                        oninput: move |ev| {
                            state.cinema_search_query.set(ev.value());
                        },
                        onkeydown: move |ev| {
                            if ev.key() == Key::Enter {
                                let q = state.cinema_search_query.peek().clone();
                                state.record_recent_search(&q);
                            } else if ev.key() == Key::Escape {
                                if state.can_nav_back() {
                                    state.nav_back();
                                } else {
                                    state.cinema_search_open.set(false);
                                }
                            }
                        },
                    }
                    if searching() {
                        div { class: "spinner", style: "width:16px;height:16px;" }
                    } else if !query_now.is_empty() {
                        button {
                            class: "atv-circle-btn",
                            title: "Bersihkan pencarian",
                            onclick: move |_| {
                                state.cinema_search_query.set(String::new());
                                search_res.set(CinemaMultiSearchResult::default());
                            },
                            SvgIcon { path: ICON_CLOSE, size: 14 }
                        }
                    }
                }
            }

            if has_query {
                div { class: "gf-search-toolbar",
                    div { class: "gf-search-filters",
                        for (fkey, flbl, fcnt) in [
                            ("all", "Semua", all_cnt),
                            ("movie", "Film", movies_cnt),
                            ("tv", "Serial", tv_cnt),
                            ("anime", "Anime", anime_cnt),
                            ("person", "Tokoh", people_cnt),
                        ] {
                            button {
                                key: "sf-{fkey}",
                                class: if filter_kind() == fkey { "atv-cat-pill active tnum" } else { "atv-cat-pill tnum" },
                                onclick: move |_| filter_kind.set(fkey.to_owned()),
                                "{flbl}"
                                span { class: "gf-pill-count", "{fcnt}" }
                            }
                        }
                    }
                    if filter_kind() != "person" {
                        div { class: "gf-search-sort",
                            span { class: "cw-order-label", "Urutkan" }
                            select {
                                class: "cw-order-select",
                                value: "{sort_by()}",
                                onchange: move |ev| sort_by.set(ev.value()),
                                option { value: "default", "Relevansi" }
                                option { value: "newest", "Terbaru" }
                                option { value: "top_rated", "Rating Tertinggi" }
                            }
                        }
                    }
                }
            }

            if let Some(sug) = did_you_mean {
                {
                    let sug_click = sug.clone();
                    rsx! {
                        div { class: "gf-dym-banner",
                            span { "Mungkin maksudmu " }
                            button {
                                class: "gf-dym-btn",
                                onclick: move |_| {
                                    state.record_recent_search(&sug_click);
                                    state.cinema_search_query.set(sug_click.clone());
                                },
                                "\"{sug}\""
                            }
                            span { "?" }
                        }
                    }
                }
            }

            if !has_query {
                div { class: "gf-search-empty-grid",
                    if !recent_list.is_empty() {
                        div { class: "gf-search-block",
                            div { class: "gf-search-block-head",
                                span { class: "gf-search-block-title", "Pencarian Terakhir" }
                                button {
                                    class: "cw-synopsis-more",
                                    onclick: move |_| state.cinema_recent_searches.write().clear(),
                                    "Bersihkan"
                                }
                            }
                            div { class: "gf-chip-wrap",
                                for term in recent_list.iter().cloned() {
                                    {
                                        let tc = term.clone();
                                        rsx! {
                                            button {
                                                key: "rec-{term}",
                                                class: "gf-term-chip",
                                                onclick: move |_| state.cinema_search_query.set(tc.clone()),
                                                "{term}"
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    div { class: "gf-search-block",
                        span { class: "gf-search-block-title", "Populer Dicari" }
                        div { class: "gf-chip-wrap",
                            for term in POPULAR_SEARCH_TERMS {
                                button {
                                    key: "pop-{term}",
                                    class: "gf-term-chip",
                                    onclick: move |_| {
                                        state.record_recent_search(term);
                                        state.cinema_search_query.set(term.to_owned());
                                    },
                                    "{term}"
                                }
                            }
                        }
                    }
                }
            } else if searching() && all_cnt == 0 && people_cnt == 0 {
                div { class: "atv-grid-16x9",
                    for si in 0..8 {
                        div { key: "sskel-{si}", class: "skel-block", style: "aspect-ratio:16/9;border-radius:12px;" }
                    }
                }
            } else {
                // People Portrait Strip (shown in `Semua` when people matched, or full grid in `Tokoh`)
                if !data.people.is_empty() && (filter_kind() == "all" || filter_kind() == "person") {
                    div { class: "gf-people-section",
                        div { class: "gf-search-block-head",
                            span { class: "gf-search-block-title", "Aktor & Sutradara" }
                            if filter_kind() == "all" && data.people.len() > 6 {
                                button {
                                    class: "cw-synopsis-more",
                                    onclick: move |_| filter_kind.set("person".to_owned()),
                                    "Lihat semua ({data.people.len()})"
                                }
                            }
                        }
                        div {
                            class: if filter_kind() == "person" { "gf-people-grid" } else { "gf-people-rail" },
                            for p in data.people.iter().take(if filter_kind() == "person" { 24 } else { 10 }) {
                                {
                                    let pid = p.id;
                                    let pname = p.name.clone();
                                    let is_dir = p.known_for_department.eq_ignore_ascii_case("Directing");
                                    let init = person_initials(&p.name);
                                    rsx! {
                                        button {
                                            key: "sp-{pid}",
                                            class: "gf-person-card",
                                            onclick: move |_| state.open_cinema_entity(CinemaEntityRoute::Person {
                                                id: pid,
                                                name: pname.clone(),
                                                prefer_directing: is_dir,
                                            }),
                                            div { class: "gf-person-avatar",
                                                if let Some(pu) = &p.profile_url {
                                                    img { src: "{pu}", alt: "{p.name}", loading: "lazy" }
                                                } else {
                                                    span { class: "gf-person-init", "{init}" }
                                                }
                                            }
                                            span { class: "gf-person-name truncate", "{p.name}" }
                                            span { class: "gf-person-dept truncate",
                                                if is_dir { "Sutradara" } else { "Pemeran" }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if filter_kind() != "person" {
                    if filtered_items.is_empty() && !searching() {
                        div { style: "padding:24px 0;color:var(--muted-ink);font-size:13px;",
                            "Tidak ditemukan tayangan untuk \"{query_now.trim()}\"."
                        }
                    } else if !filtered_items.is_empty() {
                        div { class: "atv-grid-16x9",
                            for item in filtered_items {
                                TitledBackdropCard {
                                    key: "sr-{item.media_type.as_str()}-{item.tmdb_id}",
                                    rail_id: "search",
                                    item,
                                    on_select: open_detail,
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
