import Foundation
import Supabase

// MARK: - Mimo OS Backend Extension (Chat, Nicknames, Find My Live, Known Places, Gallery Memories, Shifts, Reminders, Core Memory)

private struct ChatMessageInsert: Encodable, Sendable {
    let thread_id: String
    let sender_role: String
    let body: String
    let thought_summary: String?
    let card_json: ChatRichCard?
    let message_kind: String
    let reply_to_id: String?
    let reply_preview_sender: String?
    let reply_preview_body: String?
    let attachment_path: String?
    let attachment_name: String?
    let attachment_mime: String?
    let attachment_size: Int?
    let attachment_duration: Double?
    let thumb_path: String?
    let thumb_hash: String?
    let event_json: ChatEventPayload?
    let poll_json: ChatPollPayload?
    let expires_at: String?
}

private struct ChatReadReceiptUpdate: Encodable, Sendable {
    let read_at: String
}

private struct ChatReactionsUpdate: Encodable, Sendable {
    let reactions: [String: String]
}

private struct ChatPinUpdate: Encodable, Sendable {
    let is_pinned: Bool
    let pinned_at: String?
}

private struct ChatStarredUpdate: Encodable, Sendable {
    let starred_by: [String]
}

private struct ChatDeletedForUpdate: Encodable, Sendable {
    let deleted_for: [String]
}

private struct ChatDeleteEveryoneUpdate: Encodable, Sendable {
    let deleted_for_everyone: Bool
    let body: String
    let is_pinned: Bool
    let attachment_path: String?
    let attachment_name: String?
}

private struct ChatEventUpdate: Encodable, Sendable {
    let event_json: ChatEventPayload
}

private struct ChatPollUpdate: Encodable, Sendable {
    let poll_json: ChatPollPayload
}

private struct PartnerNicknameUpsert: Encodable, Sendable {
    let owner_profile: String
    let partner_display_name: String
    let updated_at: String
}

private struct KnownPlaceInsert: Encodable, Sendable {
    let owner_scope: String
    let label: String
    let aliases: [String]
    let lat: Double
    let lng: Double
    let radius_m: Int
    let icon_name: String
    let category: String
}

private struct FogCellVisitParams: Encodable, Sendable {
    let p_lat: Double
    let p_lng: Double
    let p_profile: String
    let p_together: Bool
    let p_area_name: String?
}

private struct AppPhotoLookupRow: Decodable, Sendable {
    let photo_key: String
    let storage_path: String
}

private struct AppPhotoUpsertRow: Encodable, Sendable {
    let photo_key: String
    let title: String
    let category: String
    let storage_path: String
}

private struct OtwTripInsertRow: Encodable, Sendable {
    let id: UUID
    let profile: String
    let origin_label: String
    let origin_lat: Double
    let origin_lng: Double
    let destination_label: String
    let destination_lat: Double
    let destination_lng: Double
    let travel_mode: String
    let status: String
    let started_at: String
    let planned_eta_minutes: Int?
    let route_points: [OtwRoutePoint]
    let updated_at: String
}

private struct OtwTripUpdateRow: Encodable, Sendable {
    let status: String
    let ended_at: String?
    let duration_seconds: Int
    let distance_meters: Int
    let route_points: [OtwRoutePoint]
    let updated_at: String
}

private struct GalleryMemoryInsert: Encodable, Sendable {
    let photo_path: String
    let thumb_path: String?
    let thumb_hash: String?
    let caption: String
    let location_label: String?
    let saved_by: String
}

private struct WorkShiftUpsert: Encodable, Sendable {
    let profile: String
    let shift_date: String
    let shift_code: String
    let start_time: String?
    let end_time: String?
    let rest_until: String?
    let rotation_label: String?
    let notes: String?
    let source: String
}

private struct ReminderInsert: Encodable, Sendable {
    let title: String
    let fire_at: String
    let target_profile: String
    let repeat_rule: String
    let created_by: String
}

private struct CoreMemoryUpdate: Encodable, Sendable {
    let frozen_core_md: String
    let updated_at: String
}

private struct CoupleNoteUpsert: Encodable, Sendable {
    let profile: String
    let note_text: String
    let music_title: String?
    let music_artist: String?
    let music_artwork_url: String?
    let music_preview_url: String?
    let music_video_id: String?
    let music_start_seconds: Double?
    let expires_at: String
    let updated_at: String
}

private struct CoupleMusicTrackUpsert: Encodable, Sendable {
    let playlist_name: String
    let youtube_video_id: String
    let title: String
    let artist: String
    let album: String?
    let duration_seconds: Double
    let artwork_url: String?
    let added_by: String
    let is_favorite: Bool
}

private struct MimoTokenUsageUpsert: Encodable, Sendable {
    let usage_date: String
    let input_tokens: Int
    let output_tokens: Int
    let cached_tokens: Int
    let daily_limit: Int
    let requests_count: Int
    let updated_at: String
}

extension SupabaseService {
    // MARK: - Chat Messages (Text + Rich Cards ONLY)

    private static let chatSelectCols = "id,thread_id,sender_role,body,thought_summary,card_json,created_at,message_kind,delivered_at,read_at,reply_to_id,reply_preview_sender,reply_preview_body,reactions,is_pinned,pinned_at,starred_by,deleted_for,deleted_for_everyone,attachment_path,attachment_name,attachment_mime,attachment_size,attachment_duration,thumb_path,thumb_hash,event_json,poll_json,expires_at,saved_gallery_id"

    func loadChatMessages(threadId: String, limit: Int = 30, beforeCreatedAt: String? = nil) async throws -> [ChatMessageRecord] {
        let client = try requireClient()
        var query = client
            .from("chat_messages")
            .select(Self.chatSelectCols)
            .eq("thread_id", value: threadId)
        if let before = beforeCreatedAt, !before.isEmpty {
            query = query.lt("created_at", value: before)
        }
        var rows: [ChatMessageRecord] = try await query
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
        rows.reverse()

        // Batch sign voice/document/photo/thumb attachment URLs (1 HTTP request)
        let now = Date()
        var pathsToSign: [String] = []
        var seen = Set<String>()
        func enqueue(_ path: String?) {
            guard let path, !path.isEmpty else { return }
            if path.hasPrefix("https://") || path.hasPrefix("http://") { return }
            let key = "ca:\(path)"
            if let cached = signedURLCache[key], cached.expiresAt > now { return }
            if seen.insert(path).inserted { pathsToSign.append(path) }
        }
        for r in rows {
            enqueue(r.attachmentPath)
            enqueue(r.thumbPath)
        }
        if !pathsToSign.isEmpty,
           let signed = try? await client.storage.from("chat-attachments").createSignedURLs(paths: pathsToSign, expiresIn: 3600) {
            let expiry = Date().addingTimeInterval(50 * 60)
            for item in signed {
                if case let .success(path, url) = item {
                    signedURLCache["ca:\(path)"] = (url, expiry)
                }
            }
        }
        for idx in rows.indices {
            if let path = rows[idx].attachmentPath {
                if path.hasPrefix("https://") || path.hasPrefix("http://") {
                    rows[idx].attachmentURL = URL(string: path)
                } else if let cached = signedURLCache["ca:\(path)"], cached.expiresAt > now {
                    rows[idx].attachmentURL = cached.url
                }
            }
            if let tPath = rows[idx].thumbPath {
                if tPath.hasPrefix("https://") || tPath.hasPrefix("http://") {
                    rows[idx].thumbURL = URL(string: tPath)
                } else if let cached = signedURLCache["ca:\(tPath)"], cached.expiresAt > now {
                    rows[idx].thumbURL = cached.url
                }
            }
        }
        return rows
    }

    func sendChatMessage(
        threadId: String,
        senderRole: String,
        body: String,
        thoughtSummary: String? = nil,
        card: ChatRichCard? = nil,
        kind: String = "text",
        replyTo: ChatMessageRecord? = nil,
        attachmentPath: String? = nil,
        attachmentName: String? = nil,
        attachmentMime: String? = nil,
        attachmentSize: Int? = nil,
        attachmentDuration: Double? = nil,
        thumbPath: String? = nil,
        thumbHash: String? = nil,
        eventPayload: ChatEventPayload? = nil,
        pollPayload: ChatPollPayload? = nil,
        expiresAt: String? = nil
    ) async throws -> ChatMessageRecord {
        let client = try requireClient()
        let payload = ChatMessageInsert(
            thread_id: threadId,
            sender_role: senderRole,
            body: body,
            thought_summary: thoughtSummary,
            card_json: card,
            message_kind: kind,
            reply_to_id: replyTo?.id,
            reply_preview_sender: replyTo?.senderRole,
            reply_preview_body: replyTo?.previewSnippet,
            attachment_path: attachmentPath,
            attachment_name: attachmentName,
            attachment_mime: attachmentMime,
            attachment_size: attachmentSize,
            attachment_duration: attachmentDuration,
            thumb_path: thumbPath,
            thumb_hash: thumbHash,
            event_json: eventPayload,
            poll_json: pollPayload,
            expires_at: expiresAt
        )
        var inserted: ChatMessageRecord = try await client
            .from("chat_messages")
            .insert(payload)
            .select(Self.chatSelectCols)
            .single()
            .execute()
            .value
        var toSign: [String] = []
        if let p = inserted.attachmentPath, !p.isEmpty {
            if p.hasPrefix("https://") || p.hasPrefix("http://") {
                inserted.attachmentURL = URL(string: p)
            } else {
                toSign.append(p)
            }
        }
        if let t = inserted.thumbPath, !t.isEmpty {
            if t.hasPrefix("https://") || t.hasPrefix("http://") {
                inserted.thumbURL = URL(string: t)
            } else {
                toSign.append(t)
            }
        }
        if !toSign.isEmpty,
           let results = try? await client.storage.from("chat-attachments").createSignedURLs(paths: toSign, expiresIn: 3600) {
            let expiry = Date().addingTimeInterval(50 * 60)
            for res in results {
                if case let .success(path, url) = res {
                    signedURLCache["ca:\(path)"] = (url, expiry)
                    if path == inserted.attachmentPath { inserted.attachmentURL = url }
                    if path == inserted.thumbPath { inserted.thumbURL = url }
                }
            }
        }
        return inserted
    }

    func uploadChatAttachment(data: Data, fileExtension: String, contentType: String) async throws -> String {
        let client = try requireClient()
        let ext = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        let path = "\(JakartaDate.todayString())/\(UUID().uuidString.lowercased()).\(ext.isEmpty ? "bin" : ext)"
        try await client.storage
            .from("chat-attachments")
            .upload(path, data: data, options: FileOptions(cacheControl: "31536000", contentType: contentType, upsert: true))
        return path
    }

    func markIncomingMessagesRead(threadId: String, myProfile: CoupleProfile) async throws {
        let client = try requireClient()
        let nowIso = ISO8601Cache.nowString()
        try await client
            .from("chat_messages")
            .update(ChatReadReceiptUpdate(read_at: nowIso))
            .eq("thread_id", value: threadId)
            .neq("sender_role", value: myProfile.rawValue)
            .is("read_at", value: nil)
            .execute()
    }

    func updateMessageReactions(messageId: String, reactions: [String: String]) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatReactionsUpdate(reactions: reactions))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessagePinned(messageId: String, isPinned: Bool) async throws {
        let client = try requireClient()
        let ts = isPinned ? ISO8601Cache.nowString() : nil
        try await client
            .from("chat_messages")
            .update(ChatPinUpdate(is_pinned: isPinned, pinned_at: ts))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessageStarred(messageId: String, starredBy: [String]) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatStarredUpdate(starred_by: starredBy))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessageDeletedFor(messageId: String, deletedFor: [String]) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatDeletedForUpdate(deleted_for: deletedFor))
            .eq("id", value: messageId)
            .execute()
    }

    func markMessageDeletedForEveryone(messageId: String) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatDeleteEveryoneUpdate(
                deleted_for_everyone: true,
                body: "",
                is_pinned: false,
                attachment_path: nil,
                attachment_name: nil
            ))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessageEvent(messageId: String, event: ChatEventPayload) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatEventUpdate(event_json: event))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessagePoll(messageId: String, poll: ChatPollPayload) async throws {
        let client = try requireClient()
        try await client
            .from("chat_messages")
            .update(ChatPollUpdate(poll_json: poll))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessageCard(messageId: String, card: ChatRichCard) async throws {
        let client = try requireClient()
        struct ChatCardUpdate: Encodable, Sendable {
            let card_json: ChatRichCard
        }
        try await client
            .from("chat_messages")
            .update(ChatCardUpdate(card_json: card))
            .eq("id", value: messageId)
            .execute()
    }

    func updateMessageSavedGallery(messageId: String, galleryId: String?) async throws {
        let client = try requireClient()
        struct ChatSavedGalleryUpdate: Encodable, Sendable {
            let saved_gallery_id: String?
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                if let saved_gallery_id {
                    try c.encode(saved_gallery_id, forKey: .saved_gallery_id)
                } else {
                    try c.encodeNil(forKey: .saved_gallery_id)
                }
            }
            enum CodingKeys: String, CodingKey { case saved_gallery_id }
        }
        try await client
            .from("chat_messages")
            .update(ChatSavedGalleryUpdate(saved_gallery_id: galleryId))
            .eq("id", value: messageId)
            .execute()
    }

    func deleteChatAttachment(path: String, thumbPath: String? = nil) async {
        guard let client = try? requireClient() else { return }
        let paths = [path, thumbPath].compactMap { $0 }.filter { !$0.isEmpty }
        guard !paths.isEmpty else { return }
        _ = try? await client.storage.from("chat-attachments").remove(paths: paths)
        for p in paths { signedURLCache.removeValue(forKey: "ca:\(p)") }
    }

    func deleteGalleryMemory(id: String, photoPath: String?, thumbPath: String? = nil) async throws {
        let client = try requireClient()
        try await client
            .from("couple_gallery_memories")
            .delete()
            .eq("id", value: id)
            .execute()
        let paths = [photoPath, thumbPath].compactMap { $0 }.filter { !$0.isEmpty }
        if !paths.isEmpty {
            _ = try? await client.storage.from("couple-memories").remove(paths: paths)
            for p in paths { signedURLCache.removeValue(forKey: "cm:\(p)") }
        }
    }

    func triggerExpiredChatPhotoCleanup() async {
        struct EmptyBody: Encodable, Sendable {}
        _ = try? await EdgeFunctionClient.shared.postRaw(
            slug: "cleanup-expired-chat-photos",
            body: EmptyBody(),
            timeout: 12
        )
    }

    // MARK: - Partner Custom Nicknames

    func loadPartnerNicknames() async throws -> [CoupleProfile: String] {
        let client = try requireClient()
        let rows: [PartnerNicknameRow] = try await client
            .from("partner_nicknames")
            .select("owner_profile,partner_display_name,updated_at")
            .execute()
            .value
        var map: [CoupleProfile: String] = [:]
        for row in rows {
            if let owner = CoupleProfile(rawValue: row.ownerProfile) {
                map[owner] = row.partnerDisplayName
            }
        }
        return map
    }

    func savePartnerNickname(owner: CoupleProfile, partnerDisplayName: String) async throws {
        let client = try requireClient()
        let clean = partnerDisplayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        let row = PartnerNicknameUpsert(
            owner_profile: owner.rawValue,
            partner_display_name: String(clean.prefix(40)),
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("partner_nicknames")
            .upsert(row, onConflict: "owner_profile")
            .execute()
    }

    // MARK: - Find My Live Locations & Known Places

    func loadLiveLocations() async throws -> [CoupleProfile: LiveLocationRecord] {
        let client = try requireClient()
        let rows: [LiveLocationRecord] = try await client
            .from("live_locations")
            .select()
            .execute()
            .value
        var map: [CoupleProfile: LiveLocationRecord] = [:]
        for row in rows {
            if let p = CoupleProfile(rawValue: row.profile) {
                map[p] = row
            }
        }
        return map
    }

    func upsertLiveLocation(_ record: LiveLocationRecord) async throws {
        let client = try requireClient()
        try await client
            .from("live_locations")
            .upsert(record, onConflict: "profile")
            .execute()
    }

    func clearLiveDestination(for profile: CoupleProfile) async throws {
        struct ClearDestinationPayload: Encodable, Sendable {
            let updatedAt: String
            enum CodingKeys: String, CodingKey {
                case destinationLabel = "destination_label"
                case destinationLat = "destination_lat"
                case destinationLng = "destination_lng"
                case etaMinutes = "eta_minutes"
                case updatedAt = "updated_at"
            }
            func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeNil(forKey: .destinationLabel)
                try c.encodeNil(forKey: .destinationLat)
                try c.encodeNil(forKey: .destinationLng)
                try c.encodeNil(forKey: .etaMinutes)
                try c.encode(updatedAt, forKey: .updatedAt)
            }
        }
        let client = try requireClient()
        let payload = ClearDestinationPayload(updatedAt: ISO8601Cache.nowString())
        try await client
            .from("live_locations")
            .update(payload)
            .eq("profile", value: profile.rawValue)
            .execute()
    }

    func loadKnownPlaces() async throws -> [KnownPlace] {
        let client = try requireClient()
        return try await client
            .from("known_places")
            .select()
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    func addKnownPlace(
        ownerScope: String,
        label: String,
        aliases: [String],
        lat: Double,
        lng: Double,
        radiusM: Int = 100,
        iconName: String = "mappin.circle.fill",
        category: String = "lainnya"
    ) async throws -> KnownPlace {
        let client = try requireClient()
        let row = KnownPlaceInsert(
            owner_scope: ownerScope,
            label: label,
            aliases: aliases,
            lat: lat,
            lng: lng,
            radius_m: radiusM,
            icon_name: iconName,
            category: category
        )
        return try await client
            .from("known_places")
            .insert(row)
            .select()
            .single()
            .execute()
            .value
    }

    func deleteKnownPlace(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("known_places")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - Zenly Fog-of-War & Heatmap Visited Cells

    func loadVisitedFogCells() async throws -> [VisitedFogCell] {
        let client = try requireClient()
        return try await client
            .from("visited_fog_cells")
            .select("cell_key,lat,lng,visit_count,visited_together,visited_by,area_name,first_visited_at,last_visited_at")
            .order("last_visited_at", ascending: false)
            .limit(2000)
            .execute()
            .value
    }

    func recordFogCellVisit(
        lat: Double,
        lng: Double,
        profile: CoupleProfile,
        together: Bool,
        areaName: String?
    ) async throws -> VisitedFogCell {
        let client = try requireClient()
        return try await client
            .rpc(
                "record_fog_cell_visit",
                params: FogCellVisitParams(
                    p_lat: lat,
                    p_lng: lng,
                    p_profile: profile.rawValue,
                    p_together: together,
                    p_area_name: areaName
                )
            )
            .single()
            .execute()
            .value
    }

    // MARK: - Cross-Platform Memory Pin Photos (`managed://pin-photo:...` matching Web `app-photos`!)

    func uploadMemoryPinPhoto(
        pinId: String,
        jpegData: Data,
        index: Int
    ) async throws -> (managedRef: String, signedURL: URL?) {
        let client = try requireClient()
        let uniqueSuffix = UUID().uuidString.lowercased().prefix(8)
        let photoKey = "pin-photo:\(pinId):\(index)-\(uniqueSuffix)"
        let storagePath = "memory-pins/\(pinId)/\(UUID().uuidString.lowercased()).jpg"

        let optimizedData = await Task.detached(priority: .userInitiated) {
            MediaCompressionEngine.preparePhoto(from: jpegData, profile: .standard)?.fullJPEG ?? jpegData
        }.value

        try await client.storage
            .from("app-photos")
            .upload(storagePath, data: optimizedData, options: FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: true))

        let meta = AppPhotoUpsertRow(
            photo_key: photoKey,
            title: "Foto pin \(pinId)",
            category: "Peta Kenangan",
            storage_path: storagePath
        )
        try await client
            .from("app_photos")
            .upsert(meta, onConflict: "photo_key")
            .execute()

        let signed = try? await client.storage
            .from("app-photos")
            .createSignedURL(path: storagePath, expiresIn: 3600)
        if let signed {
            signedURLCache["ap:\(photoKey)"] = (signed, Date().addingTimeInterval(50 * 60))
            RemoteImageCache.shared.warmCache(fullData: optimizedData, fullURL: signed)
        }
        return ("managed://\(photoKey)", signed)
    }

    // MARK: - Partner OTW Live Route Trail & Trip History

    func loadOtwTripHistory(limit: Int = 40) async throws -> [OtwTripRecord] {
        let client = try requireClient()
        return try await client
            .from("otw_trip_history")
            .select()
            .order("started_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func createOtwTrip(
        id: UUID,
        profile: CoupleProfile,
        originLabel: String,
        originLat: Double,
        originLng: Double,
        destinationLabel: String,
        destinationLat: Double,
        destinationLng: Double,
        travelMode: String,
        plannedEtaMinutes: Int?,
        initialPoints: [OtwRoutePoint]
    ) async throws {
        let client = try requireClient()
        let now = ISO8601Cache.nowString()
        let row = OtwTripInsertRow(
            id: id,
            profile: profile.rawValue,
            origin_label: originLabel,
            origin_lat: originLat,
            origin_lng: originLng,
            destination_label: destinationLabel,
            destination_lat: destinationLat,
            destination_lng: destinationLng,
            travel_mode: travelMode,
            status: "active",
            started_at: now,
            planned_eta_minutes: plannedEtaMinutes,
            route_points: initialPoints,
            updated_at: now
        )
        try await client
            .from("otw_trip_history")
            .insert(row)
            .execute()
    }

    func updateOtwTrip(
        id: UUID,
        status: String,
        endedAt: String?,
        durationSeconds: Int,
        distanceMeters: Int,
        routePoints: [OtwRoutePoint]
    ) async throws {
        let client = try requireClient()
        let row = OtwTripUpdateRow(
            status: status,
            ended_at: endedAt,
            duration_seconds: max(0, durationSeconds),
            distance_meters: max(0, distanceMeters),
            route_points: routePoints,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("otw_trip_history")
            .update(row)
            .eq("id", value: id.uuidString)
            .execute()
    }

    func deleteOtwTrip(id: UUID) async throws {
        let client = try requireClient()
        try await client
            .from("otw_trip_history")
            .delete()
            .eq("id", value: id.uuidString)
            .execute()
    }

    func resolveManagedPinPhotos(for pins: [MemoryPin]) async -> [String: URL] {
        var resolved: [String: URL] = [:]
        var neededKeys: [String] = []
        let now = Date()

        for pin in pins {
            for raw in pin.photos {
                if raw.hasPrefix("http://") || raw.hasPrefix("https://"), let u = URL(string: raw) {
                    resolved[raw] = u
                } else if raw.hasPrefix("managed://") {
                    let key = String(raw.dropFirst("managed://".count))
                    if let cached = signedURLCache["ap:\(key)"], cached.expiresAt > now {
                        resolved[raw] = cached.url
                    } else if !neededKeys.contains(key) {
                        neededKeys.append(key)
                    }
                }
            }
        }

        guard !neededKeys.isEmpty, let client = try? requireClient() else { return resolved }

        if let rows: [AppPhotoLookupRow] = try? await client
            .from("app_photos")
            .select("photo_key,storage_path")
            .in("photo_key", values: neededKeys)
            .execute()
            .value, !rows.isEmpty {
            let paths = rows.map(\.storage_path)
            if let signedList = try? await client.storage.from("app-photos").createSignedURLs(paths: paths, expiresIn: 3600) {
                var byPath: [String: URL] = [:]
                for item in signedList {
                    if case let .success(p, u) = item { byPath[p] = u }
                }
                let expiry = Date().addingTimeInterval(50 * 60)
                for row in rows {
                    if let u = byPath[row.storage_path] {
                        signedURLCache["ap:\(row.photo_key)"] = (u, expiry)
                        resolved["managed://\(row.photo_key)"] = u
                    }
                }
            }
        }
        return resolved
    }

    // MARK: - Promoted Chat Gallery Memories (ONLY uploaded when user Holds -> Simpan sebagai Memori)

    func loadGalleryMemories() async throws -> [GalleryMemoryItem] {
        let client = try requireClient()
        var items: [GalleryMemoryItem] = try await client
            .from("couple_gallery_memories")
            .select("id,photo_path,thumb_path,thumb_hash,caption,location_label,ai_story,saved_by,created_at")
            .order("created_at", ascending: false)
            .limit(120)
            .execute()
            .value

        let now = Date()
        var pathsToSign: [String] = []
        var seen = Set<String>()
        func enqueue(_ path: String?) {
            guard let path, !path.isEmpty else { return }
            let cacheKey = "cm:\(path)"
            if let cached = signedURLCache[cacheKey], cached.expiresAt > now { return }
            if seen.insert(path).inserted { pathsToSign.append(path) }
        }
        for item in items {
            enqueue(item.photoPath)
            enqueue(item.thumbPath)
        }
        let batchSize = 100
        for start in stride(from: 0, to: pathsToSign.count, by: batchSize) {
            let end = min(start + batchSize, pathsToSign.count)
            let batch = Array(pathsToSign[start..<end])
            if let results = try? await client.storage.from("couple-memories").createSignedURLs(paths: batch, expiresIn: 3600) {
                let expiry = Date().addingTimeInterval(50 * 60)
                for res in results {
                    if case let .success(path, signedURL) = res {
                        signedURLCache["cm:\(path)"] = (signedURL, expiry)
                    }
                }
            }
        }
        for idx in items.indices {
            if let cached = signedURLCache["cm:\(items[idx].photoPath)"], cached.expiresAt > now {
                items[idx].photoURL = cached.url
            }
            if let tPath = items[idx].thumbPath,
               let cached = signedURLCache["cm:\(tPath)"], cached.expiresAt > now {
                items[idx].thumbURL = cached.url
            }
        }
        return items
    }

    func promoteChatPhotoToGallery(
        jpegData: Data,
        caption: String,
        locationLabel: String?,
        savedBy: CoupleProfile
    ) async throws -> GalleryMemoryItem {
        let client = try requireClient()
        let bundle = await Task.detached(priority: .userInitiated) {
            MediaCompressionEngine.preparePhoto(from: jpegData, profile: .standard)
        }.value

        let baseId = UUID().uuidString.lowercased()
        let today = JakartaDate.todayString()
        let filename = "\(today)/\(baseId).jpg"
        let thumbFilename = bundle != nil ? "\(today)/\(baseId)_thumb.jpg" : nil
        let fullData = bundle?.fullJPEG ?? jpegData
        let opts = FileOptions(cacheControl: "31536000", contentType: "image/jpeg", upsert: true)

        try await client.storage
            .from("couple-memories")
            .upload(filename, data: fullData, options: opts)
        if let tPath = thumbFilename, let tData = bundle?.thumbJPEG {
            _ = try? await client.storage
                .from("couple-memories")
                .upload(tPath, data: tData, options: opts)
        }

        let row = GalleryMemoryInsert(
            photo_path: filename,
            thumb_path: thumbFilename,
            thumb_hash: bundle?.thumbHash,
            caption: caption,
            location_label: locationLabel,
            saved_by: savedBy.rawValue
        )
        var inserted: GalleryMemoryItem = try await client
            .from("couple_gallery_memories")
            .insert(row)
            .select("id,photo_path,thumb_path,thumb_hash,caption,location_label,ai_story,saved_by,created_at")
            .single()
            .execute()
            .value

        var toSign = [filename]
        if let t = thumbFilename { toSign.append(t) }
        if let results = try? await client.storage.from("couple-memories").createSignedURLs(paths: toSign, expiresIn: 3600) {
            let expiry = Date().addingTimeInterval(50 * 60)
            for res in results {
                if case let .success(path, signed) = res {
                    signedURLCache["cm:\(path)"] = (signed, expiry)
                    if path == filename { inserted.photoURL = signed }
                    if path == thumbFilename { inserted.thumbURL = signed }
                }
            }
        }
        RemoteImageCache.shared.warmCache(
            fullData: fullData,
            fullURL: inserted.photoURL,
            thumbData: bundle?.thumbJPEG,
            thumbURL: inserted.thumbURL
        )
        return inserted
    }

    // MARK: - Work Shifts, Reminders & Hermes Core Memory

    func loadWorkShifts() async throws -> [WorkShiftRecord] {
        let client = try requireClient()
        let fromDate = JakartaDate.offsetDays(-365, from: JakartaDate.todayString())
        return try await client
            .from("work_shifts")
            .select("id,profile,shift_date,shift_code,start_time,end_time,rest_until,rotation_label,notes,source")
            .gte("shift_date", value: fromDate)
            .order("shift_date", ascending: true)
            .limit(300)
            .execute()
            .value
    }

    func saveWorkShift(
        profile: CoupleProfile,
        shiftDate: String,
        shiftCode: String,
        startTime: String?,
        endTime: String?,
        notes: String?,
        rotationLabel: String? = nil
    ) async throws -> WorkShiftRecord {
        let client = try requireClient()
        let row = WorkShiftUpsert(
            profile: profile.rawValue,
            shift_date: shiftDate,
            shift_code: shiftCode,
            start_time: startTime,
            end_time: endTime,
            rest_until: shiftCode == "malam" ? "15:00" : nil,
            rotation_label: rotationLabel,
            notes: notes,
            source: "manual"
        )
        return try await client
            .from("work_shifts")
            .upsert(row, onConflict: "profile,shift_date")
            .select("id,profile,shift_date,shift_code,start_time,end_time,rest_until,rotation_label,notes,source")
            .single()
            .execute()
            .value
    }

    func deleteWorkShift(profile: CoupleProfile, shiftDate: String) async throws {
        let client = try requireClient()
        try await client
            .from("work_shifts")
            .delete()
            .eq("profile", value: profile.rawValue)
            .eq("shift_date", value: shiftDate)
            .execute()
    }

    func loadReminders() async throws -> [CoupleReminderItem] {
        let client = try requireClient()
        return try await client
            .from("couple_reminders")
            .select("id,title,fire_at,target_profile,repeat_rule,created_by,is_done")
            .eq("is_done", value: false)
            .order("fire_at", ascending: true)
            .limit(40)
            .execute()
            .value
    }

    func addReminder(title: String, fireAt: Date, targetProfile: String = "Berdua", createdBy: String) async throws -> CoupleReminderItem {
        let client = try requireClient()
        let row = ReminderInsert(
            title: title,
            fire_at: ISO8601Cache.string(from: fireAt),
            target_profile: targetProfile,
            repeat_rule: "once",
            created_by: createdBy
        )
        return try await client
            .from("couple_reminders")
            .insert(row)
            .select("id,title,fire_at,target_profile,repeat_rule,created_by,is_done")
            .single()
            .execute()
            .value
    }

    func markReminderDone(id: String, isDone: Bool = true) async throws {
        let client = try requireClient()
        try await client
            .from("couple_reminders")
            .update(["is_done": isDone])
            .eq("id", value: id)
            .execute()
    }

    func deleteReminder(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("couple_reminders")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    func loadMimoCoreMemory() async throws -> MimoCoreMemoryRecord? {
        let client = try requireClient()
        let rows: [MimoCoreMemoryRecord] = try await client
            .from("couple_memory_core")
            .select("id,frozen_core_md,last_dream_at,last_dream_summary,updated_at")
            .eq("id", value: "main")
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func updateMimoCoreMemory(_ text: String) async throws {
        let client = try requireClient()
        let payload = CoreMemoryUpdate(
            frozen_core_md: String(text.prefix(1800)),
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("couple_memory_core")
            .update(payload)
            .eq("id", value: "main")
            .execute()
    }

    // MARK: - Instagram-Style 24h Couple Notes (+ Shared Music & Full Chorus Clip)

    func loadCoupleNotes() async throws -> [CoupleProfile: CoupleNoteRecord] {
        let client = try requireClient()
        let rows: [CoupleNoteRecord] = try await client
            .from("couple_notes")
            .select("profile,note_text,music_title,music_artist,music_artwork_url,music_preview_url,music_video_id,music_start_seconds,expires_at,updated_at")
            .execute()
            .value
        var map: [CoupleProfile: CoupleNoteRecord] = [:]
        for row in rows where row.hasContent {
            if let p = CoupleProfile(rawValue: row.profile) {
                map[p] = row
            }
        }
        return map
    }

    func saveCoupleNote(
        profile: CoupleProfile,
        text: String,
        music: ItunesMusicTrack?
    ) async throws -> CoupleNoteRecord {
        let client = try requireClient()
        let now = Date()
        let exp = now.addingTimeInterval(24 * 3600)
        let row = CoupleNoteUpsert(
            profile: profile.rawValue,
            note_text: String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
            music_title: music?.title,
            music_artist: music?.artist,
            music_artwork_url: music?.artworkUrl,
            music_preview_url: music?.previewUrl,
            music_video_id: music?.youtubeVideoId,
            music_start_seconds: music?.clipStartSeconds,
            expires_at: ISO8601Cache.string(from: exp),
            updated_at: ISO8601Cache.string(from: now)
        )
        return try await client
            .from("couple_notes")
            .upsert(row, onConflict: "profile")
            .select("profile,note_text,music_title,music_artist,music_artwork_url,music_preview_url,music_video_id,music_start_seconds,expires_at,updated_at")
            .single()
            .execute()
            .value
    }

    // MARK: - Shared Couple Music Library & Playlists (Real-Time Synced across Both iPhones)

    func loadCoupleMusicTracks() async throws -> [CoupleMusicTrackRow] {
        let client = try requireClient()
        return try await client
            .from("couple_music_tracks")
            .select("id,playlist_name,youtube_video_id,title,artist,album,duration_seconds,artwork_url,added_by,is_favorite,created_at")
            .order("created_at", ascending: false)
            .limit(300)
            .execute()
            .value
    }

    func saveCoupleMusicTrack(
        track: MusicTrack,
        playlistName: String,
        addedBy: CoupleProfile,
        isFavorite: Bool = false
    ) async throws -> CoupleMusicTrackRow {
        let client = try requireClient()
        let vid = track.youtubeVideoId ?? track.id
        let payload = CoupleMusicTrackUpsert(
            playlist_name: playlistName,
            youtube_video_id: vid,
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration_seconds: track.durationSeconds,
            artwork_url: track.artworkUrl,
            added_by: addedBy.rawValue,
            is_favorite: isFavorite
        )
        return try await client
            .from("couple_music_tracks")
            .upsert(payload, onConflict: "playlist_name,youtube_video_id")
            .select("id,playlist_name,youtube_video_id,title,artist,album,duration_seconds,artwork_url,added_by,is_favorite,created_at")
            .single()
            .execute()
            .value
    }

    func toggleFavoriteCoupleMusicTrack(id: String, isFavorite: Bool) async throws {
        let client = try requireClient()
        try await client
            .from("couple_music_tracks")
            .update(["is_favorite": isFavorite])
            .eq("id", value: id)
            .execute()
    }

    func deleteCoupleMusicTrack(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("couple_music_tracks")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    /// Batch upsert up to 100 imported tracks in ONE network call (zero banner spam!).
    func saveCoupleMusicTracksBatch(
        tracks: [MusicTrack],
        playlistName: String,
        addedBy: CoupleProfile,
        isFavorite: Bool = true
    ) async throws -> [CoupleMusicTrackRow] {
        guard !tracks.isEmpty else { return [] }
        let client = try requireClient()
        var seen = Set<String>()
        var payloads: [CoupleMusicTrackUpsert] = []
        for track in tracks {
            let vid = track.youtubeVideoId ?? track.id
            guard seen.insert(vid).inserted else { continue }
            payloads.append(CoupleMusicTrackUpsert(
                playlist_name: playlistName,
                youtube_video_id: vid,
                title: track.title,
                artist: track.artist,
                album: track.album,
                duration_seconds: track.durationSeconds,
                artwork_url: track.artworkUrl,
                added_by: addedBy.rawValue,
                is_favorite: isFavorite
            ))
        }
        guard !payloads.isEmpty else { return [] }
        return try await client
            .from("couple_music_tracks")
            .upsert(payloads, onConflict: "playlist_name,youtube_video_id")
            .select("id,playlist_name,youtube_video_id,title,artist,album,duration_seconds,artwork_url,added_by,is_favorite,created_at")
            .execute()
            .value
    }

    // MARK: - Music v1.5.0 Shared Partner Experience (Listening State, Play History, Song Notes, Followed Artists)

    func loadMusicListeningStates() async throws -> [MusicListeningStateRow] {
        let client = try requireClient()
        return try await client
            .from("music_listening_state")
            .select("profile,youtube_video_id,title,artist,album,artwork_url,duration_seconds,is_playing,is_in_jam,session_id,updated_at")
            .execute()
            .value
    }

    func upsertMusicListeningState(
        profile: CoupleProfile,
        track: MusicTrack,
        isPlaying: Bool,
        isInJam: Bool,
        sessionId: String?
    ) async throws {
        struct Payload: Encodable, Sendable {
            let profile: String
            let youtube_video_id: String
            let title: String
            let artist: String
            let album: String?
            let artwork_url: String?
            let duration_seconds: Double
            let is_playing: Bool
            let is_in_jam: Bool
            let session_id: String?
            let updated_at: String
        }
        let client = try requireClient()
        let p = Payload(
            profile: profile.rawValue,
            youtube_video_id: track.youtubeVideoId ?? track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            artwork_url: track.artworkUrl,
            duration_seconds: track.durationSeconds,
            is_playing: isPlaying,
            is_in_jam: isInJam,
            session_id: sessionId,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("music_listening_state")
            .upsert(p, onConflict: "profile")
            .execute()
    }

    func loadMusicPlayHistory(limit: Int = 120) async throws -> [MusicPlayHistoryRow] {
        let client = try requireClient()
        return try await client
            .from("music_play_history")
            .select("id,profile,youtube_video_id,title,artist,album,artwork_url,duration_seconds,played_at")
            .order("played_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func recordMusicPlayHistory(profile: CoupleProfile, track: MusicTrack) async throws -> MusicPlayHistoryRow {
        struct Payload: Encodable, Sendable {
            let profile: String
            let youtube_video_id: String
            let title: String
            let artist: String
            let album: String?
            let artwork_url: String?
            let duration_seconds: Double
        }
        let client = try requireClient()
        let p = Payload(
            profile: profile.rawValue,
            youtube_video_id: track.youtubeVideoId ?? track.id,
            title: track.title,
            artist: track.artist,
            album: track.album,
            artwork_url: track.artworkUrl,
            duration_seconds: track.durationSeconds
        )
        return try await client
            .from("music_play_history")
            .insert(p)
            .select("id,profile,youtube_video_id,title,artist,album,artwork_url,duration_seconds,played_at")
            .single()
            .execute()
            .value
    }

    func loadMusicSongNotes(videoId: String) async throws -> [MusicSongNoteRow] {
        let client = try requireClient()
        return try await client
            .from("music_song_notes")
            .select("id,youtube_video_id,song_title,song_artist,author_profile,body,lyric_excerpt,emoji,created_at")
            .eq("youtube_video_id", value: videoId)
            .order("created_at", ascending: true)
            .limit(80)
            .execute()
            .value
    }

    func loadRecentMusicSongNotes(limit: Int = 30) async throws -> [MusicSongNoteRow] {
        let client = try requireClient()
        return try await client
            .from("music_song_notes")
            .select("id,youtube_video_id,song_title,song_artist,author_profile,body,lyric_excerpt,emoji,created_at")
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func addMusicSongNote(
        track: MusicTrack,
        author: CoupleProfile,
        body: String,
        lyricExcerpt: String? = nil,
        emoji: String? = nil
    ) async throws -> MusicSongNoteRow {
        struct Payload: Encodable, Sendable {
            let youtube_video_id: String
            let song_title: String
            let song_artist: String
            let author_profile: String
            let body: String
            let lyric_excerpt: String?
            let emoji: String?
        }
        let client = try requireClient()
        let p = Payload(
            youtube_video_id: track.youtubeVideoId ?? track.id,
            song_title: track.title,
            song_artist: track.artist,
            author_profile: author.rawValue,
            body: body,
            lyric_excerpt: lyricExcerpt,
            emoji: emoji
        )
        return try await client
            .from("music_song_notes")
            .insert(p)
            .select("id,youtube_video_id,song_title,song_artist,author_profile,body,lyric_excerpt,emoji,created_at")
            .single()
            .execute()
            .value
    }

    func deleteMusicSongNote(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("music_song_notes")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    func loadFollowedArtists() async throws -> [MusicFollowedArtistRow] {
        let client = try requireClient()
        return try await client
            .from("music_followed_artists")
            .select("id,profile,artist_browse_id,name,artwork_url,monthly_listeners,created_at")
            .order("created_at", ascending: false)
            .limit(80)
            .execute()
            .value
    }

    func followArtist(
        profile: CoupleProfile,
        browseId: String,
        name: String,
        artworkUrl: String?,
        monthlyListeners: String?
    ) async throws -> MusicFollowedArtistRow {
        struct Payload: Encodable, Sendable {
            let profile: String
            let artist_browse_id: String
            let name: String
            let artwork_url: String?
            let monthly_listeners: String?
        }
        let client = try requireClient()
        let p = Payload(
            profile: profile.rawValue,
            artist_browse_id: browseId,
            name: name,
            artwork_url: artworkUrl,
            monthly_listeners: monthlyListeners
        )
        return try await client
            .from("music_followed_artists")
            .upsert(p, onConflict: "profile,artist_browse_id")
            .select("id,profile,artist_browse_id,name,artwork_url,monthly_listeners,created_at")
            .single()
            .execute()
            .value
    }

    func unfollowArtist(profile: CoupleProfile, browseId: String) async throws {
        let client = try requireClient()
        try await client
            .from("music_followed_artists")
            .delete()
            .eq("profile", value: profile.rawValue)
            .eq("artist_browse_id", value: browseId)
            .execute()
    }

    // MARK: - Music v1.6.0 / v1.7.0 Custom User Playlists (With Custom Gallery Cover Storage!) & Spotify-Style Taste Signals

    func loadCoupleMusicPlaylists() async throws -> [CoupleMusicPlaylistRow] {
        let client = try requireClient()
        var rows: [CoupleMusicPlaylistRow] = try await client
            .from("couple_music_playlists")
            .select("id,name,description,created_by,artwork_url,created_at")
            .order("created_at", ascending: false)
            .limit(60)
            .execute()
            .value

        // Resolve any uploaded Supabase Storage cover paths (`storage://couple-memories/...`) into live signed URLs!
        let prefix = "storage://couple-memories/"
        let storagePaths = Array(Set(rows.compactMap { row -> String? in
            guard let raw = row.artworkUrl, raw.hasPrefix(prefix) else { return nil }
            return String(raw.dropFirst(prefix.count))
        }))
        if !storagePaths.isEmpty,
           let signedList = try? await client.storage.from("couple-memories").createSignedURLs(paths: storagePaths, expiresIn: 7200) {
            var map: [String: String] = [:]
            for item in signedList {
                if case let .success(p, u) = item {
                    map[p] = u.absoluteString
                }
            }
            for i in rows.indices {
                if let raw = rows[i].artworkUrl, raw.hasPrefix(prefix) {
                    let path = String(raw.dropFirst(prefix.count))
                    if let signed = map[path] {
                        rows[i].artworkUrl = signed
                    }
                }
            }
        }
        return rows
    }

    func createCoupleMusicPlaylist(
        name: String,
        description: String? = nil,
        artworkUrl: String? = nil,
        createdBy: CoupleProfile
    ) async throws -> CoupleMusicPlaylistRow {
        struct Payload: Encodable, Sendable {
            let name: String
            let description: String?
            let artwork_url: String?
            let created_by: String
        }
        let client = try requireClient()
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return try await client
            .from("couple_music_playlists")
            .upsert(Payload(name: clean, description: description, artwork_url: artworkUrl, created_by: createdBy.rawValue), onConflict: "name")
            .select("id,name,description,created_by,artwork_url,created_at")
            .single()
            .execute()
            .value
    }

    func updateCoupleMusicPlaylistArtwork(name: String, artworkUrl: String) async throws {
        struct Patch: Encodable, Sendable {
            let artwork_url: String
        }
        let client = try requireClient()
        try await client
            .from("couple_music_playlists")
            .update(Patch(artwork_url: artworkUrl))
            .eq("name", value: name)
            .execute()
    }

    func uploadPlaylistCoverPhoto(jpegData: Data, playlistName: String) async throws -> (storageRef: String, signedURL: URL?) {
        let client = try requireClient()
        let safe = playlistName
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        let slug = safe.isEmpty ? "playlist" : String(safe.prefix(24))
        let path = "playlist-covers/\(slug)_\(Int(Date().timeIntervalSince1970)).jpg"
        let opts = FileOptions(cacheControl: "3600", contentType: "image/jpeg", upsert: true)
        try await client.storage.from("couple-memories").upload(path, data: jpegData, options: opts)
        let signed = try? await client.storage.from("couple-memories").createSignedURL(path: path, expiresIn: 7200)
        return ("storage://couple-memories/\(path)", signed)
    }

    func deleteCoupleMusicPlaylist(name: String) async throws {
        let client = try requireClient()
        try await client
            .from("couple_music_tracks")
            .delete()
            .eq("playlist_name", value: name)
            .execute()
        try await client
            .from("couple_music_playlists")
            .delete()
            .eq("name", value: name)
            .execute()
    }

    func loadMusicTasteSignals(limit: Int = 200) async throws -> [MusicTasteSignalRow] {
        let client = try requireClient()
        return try await client
            .from("music_taste_signals")
            .select("id,profile,youtube_video_id,title,artist,bpm,energy,event_type,weight,created_at")
            .order("created_at", ascending: false)
            .limit(limit)
            .execute()
            .value
    }

    func recordMusicTasteSignal(
        profile: CoupleProfile,
        track: MusicTrack,
        eventType: String,
        bpm: Double?,
        energy: Double?,
        weight: Double
    ) async throws {
        struct Payload: Encodable, Sendable {
            let profile: String
            let youtube_video_id: String
            let title: String
            let artist: String
            let bpm: Double?
            let energy: Double?
            let event_type: String
            let weight: Double
        }
        let client = try requireClient()
        let p = Payload(
            profile: profile.rawValue,
            youtube_video_id: track.youtubeVideoId ?? track.id,
            title: track.title,
            artist: track.artist,
            bpm: bpm,
            energy: energy,
            event_type: eventType,
            weight: weight
        )
        try await client
            .from("music_taste_signals")
            .insert(p)
            .execute()
    }

    func deleteCoupleNote(profile: CoupleProfile) async throws {
        let client = try requireClient()
        try await client
            .from("couple_notes")
            .delete()
            .eq("profile", value: profile.rawValue)
            .execute()
    }

    func loadLocationWatchAlerts() async throws -> [LocationWatchAlert] {
        let client = try requireClient()
        return try await client
            .from("location_watch_alerts")
            .select("id,watcher_profile,target_profile,event_type,place_label,lat,lng,radius_m,is_active,triggered_at,created_at")
            .eq("is_active", value: true)
            .order("created_at", ascending: false)
            .limit(20)
            .execute()
            .value
    }

    func createLocationWatchAlert(
        watcher: CoupleProfile,
        target: CoupleProfile,
        isDeparture: Bool,
        placeLabel: String,
        lat: Double,
        lng: Double,
        radiusM: Int = 180
    ) async throws -> LocationWatchAlert {
        struct InsertRow: Encodable, Sendable {
            let watcher_profile: String
            let target_profile: String
            let event_type: String
            let place_label: String
            let lat: Double
            let lng: Double
            let radius_m: Int
        }
        let client = try requireClient()
        let row = InsertRow(
            watcher_profile: watcher.rawValue,
            target_profile: target.rawValue,
            event_type: isDeparture ? "leave_current" : "arrive_place",
            place_label: placeLabel,
            lat: lat,
            lng: lng,
            radius_m: max(80, min(1000, radiusM))
        )
        return try await client
            .from("location_watch_alerts")
            .insert(row)
            .select("id,watcher_profile,target_profile,event_type,place_label,lat,lng,radius_m,is_active,triggered_at,created_at")
            .single()
            .execute()
            .value
    }

    func markLocationWatchTriggered(id: UUID) async throws {
        struct TriggerUpdate: Encodable, Sendable {
            let is_active: Bool
            let triggered_at: String
        }
        let client = try requireClient()
        try await client
            .from("location_watch_alerts")
            .update(TriggerUpdate(is_active: false, triggered_at: ISO8601Cache.nowString()))
            .eq("id", value: id.uuidString)
            .execute()
    }

    func deleteLocationWatchAlert(id: UUID) async throws {
        let client = try requireClient()
        try await client
            .from("location_watch_alerts")
            .delete()
            .eq("id", value: id.uuidString)
            .execute()
    }

    // MARK: - Mimo Daily Token Usage Monitor

    func loadTodayTokenUsage(dateYMD: String) async throws -> MimoTokenUsageRecord {
        let client = try requireClient()
        let rows: [MimoTokenUsageRecord] = try await client
            .from("mimo_token_usage")
            .select("usage_date,input_tokens,output_tokens,cached_tokens,daily_limit,requests_count,groq_input_tokens,groq_output_tokens,groq_cached_tokens,groq_requests_count,groq_daily_limit,gemini_input_tokens,gemini_output_tokens,gemini_cached_tokens,gemini_requests_count,gemini_daily_limit,updated_at")
            .eq("usage_date", value: dateYMD)
            .limit(1)
            .execute()
            .value
        return rows.first ?? MimoTokenUsageRecord.empty(for: dateYMD)
    }

    func upsertTokenUsage(_ record: MimoTokenUsageRecord) async throws {
        let client = try requireClient()
        let payload = MimoTokenUsageUpsert(
            usage_date: record.usageDate,
            input_tokens: record.inputTokens,
            output_tokens: record.outputTokens,
            cached_tokens: record.cachedTokens,
            daily_limit: record.dailyLimit,
            requests_count: record.requestsCount,
            updated_at: ISO8601Cache.nowString()
        )
        try await client
            .from("mimo_token_usage")
            .upsert(payload, onConflict: "usage_date")
            .execute()
    }

    // MARK: - STB Wireless OTA Sync Status Mirror (Savero Admin Lab)

    func loadOtaSyncStatuses() async throws -> [OtaDeviceSyncStatus] {
        let client = try requireClient()
        return try await client
            .from("ota_sync_status")
            .select("udid,device_name,profile,enabled,latest_cdn_version,latest_cdn_build,installed_version,installed_build,phase,progress_pct,status_message,human_error,raw_error,connection_mode,lockdownd_open,cert_expires_at,last_success_at,last_attempt_at,last_duration_sec,updated_at")
            .order("profile", ascending: true)
            .execute()
            .value
    }

    // MARK: - Synced Custom Stickers (couple-stickers bucket + public.custom_stickers)

    private static let customStickerCols = "id,pack_name,title,emoji,storage_path,public_url,mime_type,is_animated,is_favorite,sort_order,created_by,created_at"

    func loadCustomStickers() async throws -> [CustomStickerRecord] {
        let client = try requireClient()
        return try await client
            .from("custom_stickers")
            .select(Self.customStickerCols)
            .order("sort_order", ascending: false)
            .order("created_at", ascending: false)
            .limit(120)
            .execute()
            .value
    }

    func uploadCustomSticker(
        asset: PreparedStickerAsset,
        createdBy: CoupleProfile,
        emoji: String = "✨",
        isFavorite: Bool = false
    ) async throws -> CustomStickerRecord {
        struct InsertRow: Encodable, Sendable {
            let pack_name: String
            let title: String
            let emoji: String
            let storage_path: String
            let public_url: String
            let mime_type: String
            let is_animated: Bool
            let is_favorite: Bool
            let sort_order: Int
            let created_by: String
        }

        let client = try requireClient()
        let path = "\(createdBy.rawValue.lowercased())/\(UUID().uuidString.lowercased()).\(asset.fileExtension)"
        try await client.storage
            .from("couple-stickers")
            .upload(
                path,
                data: asset.data,
                options: FileOptions(cacheControl: "31536000", contentType: asset.mimeType, upsert: true)
            )
        let publicURL = try client.storage
            .from("couple-stickers")
            .getPublicURL(path: path)
            .absoluteString

        return try await client
            .from("custom_stickers")
            .insert(InsertRow(
                pack_name: asset.packName,
                title: asset.title,
                emoji: emoji,
                storage_path: path,
                public_url: publicURL,
                mime_type: asset.mimeType,
                is_animated: asset.isAnimated,
                is_favorite: isFavorite,
                sort_order: Int(Date().timeIntervalSince1970),
                created_by: createdBy.rawValue
            ))
            .select(Self.customStickerCols)
            .single()
            .execute()
            .value
    }

    /// Saves a GIPHY sticker URL directly into synced custom stickers/favorites (zero Storage upload needed!)
    func saveExternalUrlSticker(
        url: String,
        title: String,
        packName: String = "Favorit GIPHY",
        emoji: String = "⭐",
        isFavorite: Bool = true,
        createdBy: CoupleProfile
    ) async throws -> CustomStickerRecord {
        struct InsertRow: Encodable, Sendable {
            let pack_name: String
            let title: String
            let emoji: String
            let storage_path: String
            let public_url: String
            let mime_type: String
            let is_animated: Bool
            let is_favorite: Bool
            let sort_order: Int
            let created_by: String
        }
        let client = try requireClient()
        return try await client
            .from("custom_stickers")
            .insert(InsertRow(
                pack_name: packName,
                title: title.isEmpty ? "GIF" : String(title.prefix(36)),
                emoji: emoji,
                storage_path: "external:\(UUID().uuidString.lowercased())",
                public_url: url,
                mime_type: "image/gif",
                is_animated: true,
                is_favorite: isFavorite,
                sort_order: Int(Date().timeIntervalSince1970),
                created_by: createdBy.rawValue
            ))
            .select(Self.customStickerCols)
            .single()
            .execute()
            .value
    }

    func updateCustomSticker(
        id: String,
        title: String,
        packName: String,
        emoji: String,
        isFavorite: Bool,
        sortOrder: Int? = nil
    ) async throws -> CustomStickerRecord {
        struct UpdateRow: Encodable, Sendable {
            let title: String
            let pack_name: String
            let emoji: String
            let is_favorite: Bool
            let sort_order: Int?
        }
        let client = try requireClient()
        return try await client
            .from("custom_stickers")
            .update(UpdateRow(
                title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36)),
                pack_name: String(packName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32)),
                emoji: emoji.isEmpty ? "✨" : String(emoji.prefix(4)),
                is_favorite: isFavorite,
                sort_order: sortOrder
            ))
            .eq("id", value: id)
            .select(Self.customStickerCols)
            .single()
            .execute()
            .value
    }

    func deleteCustomSticker(_ sticker: CustomStickerRecord) async throws {
        let client = try requireClient()
        if !sticker.storagePath.hasPrefix("external:") {
            _ = try? await client.storage
                .from("couple-stickers")
                .remove(paths: [sticker.storagePath])
        }
        try await client
            .from("custom_stickers")
            .delete()
            .eq("id", value: sticker.id)
            .execute()
    }

    func sendStickerChatMessage(
        threadId: String,
        senderRole: String,
        stickerUrl: String,
        title: String,
        mimeType: String = "image/webp",
        replyTo: ChatMessageRecord? = nil
    ) async throws -> ChatMessageRecord {
        let client = try requireClient()
        let payload = ChatMessageInsert(
            thread_id: threadId,
            sender_role: senderRole,
            body: title.isEmpty ? "Stiker" : title,
            thought_summary: nil,
            card_json: nil,
            message_kind: "sticker",
            reply_to_id: replyTo?.id,
            reply_preview_sender: replyTo?.senderRole,
            reply_preview_body: replyTo?.previewSnippet,
            attachment_path: stickerUrl,
            attachment_name: title,
            attachment_mime: mimeType,
            attachment_size: nil,
            attachment_duration: nil,
            thumb_path: nil,
            thumb_hash: nil,
            event_json: nil,
            poll_json: nil,
            expires_at: nil
        )
        var saved: ChatMessageRecord = try await client
            .from("chat_messages")
            .insert(payload)
            .select("*")
            .single()
            .execute()
            .value
        saved.attachmentURL = URL(string: stickerUrl)
        return saved
    }

    // MARK: - Telegram-Style Customizable Slash Commands (Synced)

    func loadSlashCommands() async throws -> [ChatSlashCommandRecord] {
        let client = try requireClient()
        return try await client
            .from("chat_slash_commands")
            .select("id,command,title,description,icon_name,action_kind,message_template,target_route,send_push,created_by,updated_at")
            .order("command", ascending: true)
            .limit(60)
            .execute()
            .value
    }

    func upsertSlashCommand(
        command: String,
        title: String,
        description: String,
        iconName: String,
        actionKind: String,
        messageTemplate: String,
        targetRoute: String?,
        sendPush: Bool,
        createdBy: CoupleProfile
    ) async throws -> ChatSlashCommandRecord {
        struct UpsertRow: Encodable, Sendable {
            let command: String
            let title: String
            let description: String
            let icon_name: String
            let action_kind: String
            let message_template: String
            let target_route: String?
            let send_push: Bool
            let created_by: String
            let updated_at: String
        }
        let client = try requireClient()
        let cleanCmd = command.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }
        return try await client
            .from("chat_slash_commands")
            .upsert(
                UpsertRow(
                    command: String(cleanCmd.prefix(24)),
                    title: String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                    description: String(description.trimmingCharacters(in: .whitespacesAndNewlines).prefix(80)),
                    icon_name: iconName,
                    action_kind: actionKind,
                    message_template: String(messageTemplate.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400)),
                    target_route: targetRoute,
                    send_push: sendPush,
                    created_by: createdBy.rawValue,
                    updated_at: ISO8601Cache.nowString()
                ),
                onConflict: "command"
            )
            .select("id,command,title,description,icon_name,action_kind,message_template,target_route,send_push,created_by,updated_at")
            .single()
            .execute()
            .value
    }

    func deleteSlashCommand(id: String) async throws {
        let client = try requireClient()
        try await client
            .from("chat_slash_commands")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    // MARK: - 0-AI-Token Direct Live Semarang Cinema Showtimes (/bioskop)

    func fetchCinemaDirect(query: String, senderProfile: CoupleProfile) async throws -> CinemaDirectResponse {
        struct Req: Encodable, Sendable {
            let action: String
            let prompt: String
            let senderProfile: String
            let locale: String
        }
        return try await EdgeFunctionClient.shared.post(
            slug: "mimo-agent",
            body: Req(
                action: "cinema_direct",
                prompt: query,
                senderProfile: senderProfile.rawValue,
                locale: AppStrings.localeTag
            ),
            timeout: 18,
            errorDomain: "CinemaDirect"
        )
    }
}
