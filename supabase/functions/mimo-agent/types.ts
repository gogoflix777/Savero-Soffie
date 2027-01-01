import type { SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';

export interface AttachmentInput {
  kind?: string; // 'image' | 'pdf' | 'excel' | 'csv' | 'docx' | 'text'
  mimeType?: string;
  fileName?: string;
  base64Data?: string;
  storagePath?: string;
  textContent?: string;
}

export interface AgentRequestBody {
  action?: 'chat' | 'resolve_otw_context' | 'resolve_venue_detail' | 'extract_flo_history' | 'cinema_direct';
  threadId?: string;
  senderProfile?: 'Savero' | 'Soffie';
  partnerDisplayName?: string;
  prompt?: string;
  locale?: string;
  attachment?: AttachmentInput | null;
  forceScheduleImport?: boolean;
  dryRun?: boolean;
  skipPersist?: boolean;
  voiceCall?: boolean;
  stream?: boolean;
  scheduleOwner?: 'Soffie' | 'Savero' | 'Berdua' | null;
  scheduleCategory?: string | null;
  enableReminders?: boolean;
  reminderLeadMinutes?: number | null;
  pendingOtwContext?: string | null;
  senderLat?: number | null;
  senderLng?: number | null;
  senderSpeedMps?: number | null;
  venueLat?: number | null;
  venueLng?: number | null;
}

export interface CinemaTheaterShowtime {
  theater: string;
  times: string[];
  price?: string | null;
}

export interface CinemaCardMovie {
  title: string;
  posterUrl?: string | null;
  tixUrl?: string | null;
  ageRating?: string | null;
  genreDuration?: string | null;
  price?: string | null;
  details: string;
  inWatchlist: boolean;
  showtimes: CinemaTheaterShowtime[];
}

export interface ChatRichCard {
  kind: string;
  kickerLeft: string;
  kickerRight?: string | null;
  title: string;
  subtitle: string;
  actionLabel?: string | null;
  actionTarget?: string | null;
  actionURL?: string | null;
  cinemaMovies?: CinemaCardMovie[] | null;
}

export interface NormalizedShift {
  profile: 'Soffie';
  shift_date: string;
  shift_code: 'pagi' | 'siang' | 'malam' | 'lepas_jaga' | 'libur' | 'lainnya';
  start_time: string | null;
  end_time: string | null;
  rest_until: string | null;
  rotation_label: string | null;
  notes: string | null;
  source: string;
}

export interface TokenAccumulator {
  inputTokens: number;
  outputTokens: number;
  cachedTokens: number;
}

export interface ParsedAttachmentResult {
  geminiParts: Array<Record<string, unknown>>;
  groqParts: Array<{ type: 'text'; text: string } | { type: 'image_url'; image_url: { url: string } }>;
  sourceTag: string;
  needsFlashModel: boolean;
  hasImage: boolean;
  unreadablePdf?: boolean;
}

export interface ToolContext {
  client: SupabaseClient;
  geminiApiKey: string | undefined;
  googleMapsApiKey: string | undefined;
  senderProfile: 'Savero' | 'Soffie';
  partnerDisplayName: string;
  todayYMD: string;
  attachmentSourceTag: string;
  dryRun: boolean;
  enableReminders: boolean;
  reminderLeadMinutes: number;
  tokens: TokenAccumulator;
  geminiTokens: TokenAccumulator;
  bestCard: ChatRichCard | null;
  shiftsImported: NormalizedShift[];
  toolsUsed: string[];
}
