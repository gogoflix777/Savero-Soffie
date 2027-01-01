import { supabase } from './supabase';

export type WorkShiftCode = 'pagi' | 'siang' | 'malam' | 'lepas_jaga' | 'libur' | 'lainnya';

export interface SoffieWorkShift {
  id: string;
  profile: 'Soffie';
  shift_date: string;
  shift_code: WorkShiftCode;
  start_time: string | null;
  end_time: string | null;
  rest_until: string | null;
  rotation_label: string | null;
  notes: string | null;
  source: string;
}

export interface MimoImportResponse {
  ok?: boolean;
  reply?: string;
  shiftsImported?: SoffieWorkShift[];
  error?: string;
}

export async function loadSoffieWorkShifts(): Promise<SoffieWorkShift[]> {
  if (!supabase) return [];
  const d = new Date();
  d.setDate(d.getDate() - 4);
  const fromDate = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  const { data, error } = await supabase
    .from('work_shifts')
    .select('id,profile,shift_date,shift_code,start_time,end_time,rest_until,rotation_label,notes,source')
    .eq('profile', 'Soffie')
    .gte('shift_date', fromDate)
    .order('shift_date', { ascending: true })
    .limit(45);

  if (error) throw new Error(`Gagal memuat jadwal shift Soffie: ${error.message}`);
  return (data ?? []) as SoffieWorkShift[];
}

export async function deleteSoffieWorkShift(id: string): Promise<void> {
  if (!supabase) return;
  const { error } = await supabase.from('work_shifts').delete().eq('id', id).eq('profile', 'Soffie');
  if (error) throw new Error(error.message);
}

function fileToBase64(file: File): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const result = typeof reader.result === 'string' ? reader.result : '';
      resolve(result.includes(',') ? result.split(',').pop() ?? '' : result);
    };
    reader.onerror = () => reject(new Error('Gagal membaca file.'));
    reader.readAsDataURL(file);
  });
}

export async function importSoffieScheduleViaMimo(input: {
  file?: File;
  textSchedule?: string;
}): Promise<MimoImportResponse> {
  if (!supabase) throw new Error('Supabase belum terhubung.');
  const { data: sessionData } = await supabase.auth.getSession();
  const token = sessionData.session?.access_token;
  if (!token) throw new Error('Silakan masuk akun pasangan terlebih dahulu.');

  let attachment: Record<string, unknown> | null = null;
  if (input.file) {
    const ext = input.file.name.split('.').pop()?.toLowerCase() ?? '';
    if (ext === 'txt' || input.file.type === 'text/plain') {
      attachment = {
        kind: 'text',
        fileName: input.file.name,
        mimeType: 'text/plain',
        textContent: await input.file.text()
      };
    } else {
      const kind = input.file.type.startsWith('image/') || ['jpg', 'jpeg', 'png', 'webp', 'heic'].includes(ext)
        ? 'image'
        : ext === 'pdf' || input.file.type === 'application/pdf'
        ? 'pdf'
        : ['xlsx', 'xls', 'csv', 'tsv', 'ods'].includes(ext)
        ? 'excel'
        : ext === 'docx'
        ? 'docx'
        : 'text';
      attachment = {
        kind,
        fileName: input.file.name,
        mimeType: input.file.type || 'application/octet-stream',
        base64Data: await fileToBase64(input.file)
      };
    }
  } else if (input.textSchedule?.trim()) {
    attachment = {
      kind: 'text',
      fileName: 'jadwal-soffie.txt',
      mimeType: 'text/plain',
      textContent: input.textSchedule.trim()
    };
  }

  const supabaseUrl = import.meta.env.VITE_SUPABASE_URL as string;
  const anonKey = (import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || import.meta.env.VITE_SUPABASE_ANON_KEY) as string;

  const res = await fetch(`${supabaseUrl}/functions/v1/mimo-agent`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: `Bearer ${token}`,
      apikey: anonKey
    },
    body: JSON.stringify({
      threadId: 'mimo_soffie',
      senderProfile: 'Soffie',
      prompt: 'Ekstrak dan simpan HANYA jadwal shift milik Soffie dari lampiran ini ke roster shift Soffie.',
      locale: 'id',
      forceScheduleImport: true,
      skipPersist: true,
      attachment
    })
  });

  const payload = (await res.json()) as MimoImportResponse;
  if (!res.ok || payload.error) {
    throw new Error(payload.error || `Gagal impor jadwal (HTTP ${res.status})`);
  }
  return payload;
}
