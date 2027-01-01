import type { SupabaseClient } from 'https://esm.sh/@supabase/supabase-js@2';
import * as XLSX from 'npm:xlsx@0.18.5';
import { inflateSync, unzipSync } from 'npm:fflate@0.8.2';
import type { AttachmentInput, NormalizedShift, ParsedAttachmentResult } from './types.ts';

export function uint8ToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    const slice = bytes.subarray(i, Math.min(i + chunk, bytes.length));
    binary += String.fromCharCode(...slice);
  }
  return btoa(binary);
}

export function base64ToUint8(b64: string): Uint8Array {
  const cleaned = b64.includes(',') ? b64.split(',').pop() ?? '' : b64;
  const bin = atob(cleaned);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function extractSpreadsheetMarkdown(bytes: Uint8Array, fileName: string): string {
  const wb = XLSX.read(bytes, { type: 'array', cellDates: false });
  const chunks: string[] = [`[SPREADSHEET FILE: ${fileName}]`];
  for (const sheetName of wb.SheetNames.slice(0, 8)) {
    const ws = wb.Sheets[sheetName];
    if (!ws) continue;
    const rows = XLSX.utils.sheet_to_json<unknown[]>(ws, { header: 1, raw: false, defval: '' });
    const cleaned = rows
      .map((row) => (Array.isArray(row) ? row.map((cell) => String(cell ?? '').replace(/\s+/g, ' ').trim()) : []))
      .filter((row) => row.some((cell) => cell.length > 0));
    if (cleaned.length === 0) continue;

    chunks.push(`\n### Sheet: ${sheetName}`);
    for (const r of cleaned.slice(0, 140)) {
      let lastNonEmpty = r.length - 1;
      while (lastNonEmpty > 0 && r[lastNonEmpty] === '') lastNonEmpty--;
      chunks.push('| ' + r.slice(0, lastNonEmpty + 1).join(' | ') + ' |');
    }
  }
  return chunks.join('\n').slice(0, 20000);
}

function extractDocxMarkdown(bytes: Uint8Array, fileName: string): string {
  const files = unzipSync(bytes);
  const docXmlBytes = files['word/document.xml'];
  if (!docXmlBytes) return `[DOCX FILE: ${fileName} — could not locate word/document.xml]`;
  const xml = new TextDecoder('utf-8').decode(docXmlBytes);
  const decodeEntities = (s: string) =>
    s
      .replace(/&amp;/g, '&')
      .replace(/&lt;/g, '<')
      .replace(/&gt;/g, '>')
      .replace(/&quot;/g, '"')
      .replace(/&apos;/g, "'");

  const lines: string[] = [`[WORD DOCX FILE: ${fileName}]`];
  const trMatches = xml.match(/<w:tr[\s\S]*?<\/w:tr>/g);
  if (trMatches && trMatches.length > 0) {
    for (const tr of trMatches.slice(0, 150)) {
      const cells = (tr.match(/<w:tc[\s\S]*?<\/w:tc>/g) ?? []).map((tc) => {
        const texts = (tc.match(/<w:t[^>]*>([\s\S]*?)<\/w:t>/g) ?? []).map((t) =>
          decodeEntities(t.replace(/<[^>]+>/g, ''))
        );
        return texts.join('').replace(/\s+/g, ' ').trim();
      });
      if (cells.some((c) => c.length > 0)) {
        lines.push('| ' + cells.join(' | ') + ' |');
      }
    }
  }

  const pMatches = xml.match(/<w:p[\s\S]*?<\/w:p>/g) ?? [];
  const headerLines: string[] = [];
  for (const p of pMatches.slice(0, 180)) {
    const texts = (p.match(/<w:t[^>]*>([\s\S]*?)<\/w:t>/g) ?? []).map((t) =>
      decodeEntities(t.replace(/<[^>]+>/g, ''))
    );
    const joined = texts.join('').replace(/\s+/g, ' ').trim();
    if (joined.length > 0) headerLines.push(joined);
  }
  if (headerLines.length > 0) {
    lines.push('\n[Paragraphs / Headers]');
    lines.push(...headerLines.slice(0, 80));
  }
  return lines.join('\n').slice(0, 20000);
}

function extractPdfTextLocally(bytes: Uint8Array, fileName: string): string | null {
  const latin1 = new TextDecoder('latin1').decode(bytes);
  const extractedChunks: string[] = [];

  const pullPdfStrings = (content: string) => {
    const matches = content.match(/\(([^()\\]*(?:\\.[^()\\]*)*)\)\s*(?:Tj|'|")/g) ?? [];
    for (const m of matches) {
      const inner = m.slice(1, m.lastIndexOf(')'))
        .replace(/\\n/g, '\n')
        .replace(/\\r/g, ' ')
        .replace(/\\t/g, ' ')
        .replace(/\\\(/g, '(')
        .replace(/\\\)/g, ')')
        .replace(/\\\\/g, '\\')
        .trim();
      if (inner.length > 0 && /[A-Za-z0-9]/.test(inner)) {
        extractedChunks.push(inner);
      }
    }
    const tjArrays = content.match(/\[([^\]]+)\]\s*TJ/g) ?? [];
    for (const arr of tjArrays) {
      const strs = arr.match(/\(([^()\\]*(?:\\.[^()\\]*)*)\)/g) ?? [];
      const joined = strs
        .map((s) => s.slice(1, -1).replace(/\\\(/g, '(').replace(/\\\)/g, ')').replace(/\\\\/g, '\\'))
        .join('')
        .trim();
      if (joined.length > 0 && /[A-Za-z0-9]/.test(joined)) {
        extractedChunks.push(joined);
      }
    }
  };

  // Scan uncompressed streams first, then FlateDecode streams via fflate
  const streamRegex = /stream\r?\n([\s\S]*?)\r?\nendstream/g;
  let match: RegExpExecArray | null;
  let scanned = 0;
  while ((match = streamRegex.exec(latin1)) !== null && scanned < 45) {
    scanned++;
    const rawSlice = match[1];
    if (rawSlice.includes('Tj') || rawSlice.includes('TJ')) {
      pullPdfStrings(rawSlice);
      continue;
    }
    // Attempt FlateDecode inflation
    try {
      const streamBytes = new Uint8Array(rawSlice.length);
      for (let i = 0; i < rawSlice.length; i++) streamBytes[i] = rawSlice.charCodeAt(i) & 0xff;
      const inflated = inflateSync(streamBytes);
      const decoded = new TextDecoder('latin1').decode(inflated);
      if (decoded.includes('Tj') || decoded.includes('TJ')) {
        pullPdfStrings(decoded);
      }
    } catch {
      // Not a zlib stream or non-text image stream; skip cleanly
    }
  }

  const joined = extractedChunks.join(' ').replace(/\s+/g, ' ').trim();
  if (joined.length < 30) return null;
  return `[PDF TEXT EXTRACTED LOCALLY: ${fileName}]\n${joined.slice(0, 18000)}`;
}

export async function resolveAttachmentForGemini(
  client: SupabaseClient,
  att: AttachmentInput
): Promise<ParsedAttachmentResult | null> {
  const fileName = (att.fileName ?? '').trim();
  const ext = fileName.includes('.') ? fileName.split('.').pop()!.toLowerCase() : '';
  const mime = (att.mimeType ?? '').toLowerCase();
  const kind = (att.kind ?? '').toLowerCase();

  if (att.textContent && att.textContent.trim().length > 0) {
    const txt = `[ATTACHED TEXT SCHEDULE${fileName ? `: ${fileName}` : ''}]\n${att.textContent.slice(0, 18000)}`;
    return {
      geminiParts: [{ text: txt }],
      groqParts: [{ type: 'text', text: txt }],
      sourceTag: 'mimo_text',
      needsFlashModel: true,
      hasImage: false
    };
  }

  let bytes: Uint8Array | null = null;
  if (att.base64Data && att.base64Data.length > 0) {
    bytes = base64ToUint8(att.base64Data);
  } else if (att.storagePath && att.storagePath.length > 0) {
    const { data: blob, error } = await client.storage.from('chat-attachments').download(att.storagePath);
    if (!error && blob) {
      bytes = new Uint8Array(await blob.arrayBuffer());
    }
  }
  if (!bytes || bytes.length === 0) return null;
  if (bytes.length > 15 * 1024 * 1024) {
    throw new Error('Ukuran lampiran melebihi batas 15 MB.');
  }

  if (kind === 'image' || mime.startsWith('image/') || ['jpg', 'jpeg', 'png', 'webp', 'heic'].includes(ext)) {
    const effectiveMime = mime.startsWith('image/') ? mime : ext === 'png' ? 'image/png' : 'image/jpeg';
    const cleanB64 = att.base64Data
      ? (att.base64Data.includes(',') ? att.base64Data.split(',').pop()! : att.base64Data)
      : uint8ToBase64(bytes);
    const imgInstruction =
      `[LAMPIRAN GAMBAR${fileName ? `: ${fileName}` : ''}] ` +
      'Jika gambar ini adalah foto jadwal shift / dinas / stase (termasuk foto miring 90/180/270 derajat atau tulisan tangan), ' +
      'baca orientasinya dengan teliti lalu panggil tool `shift_manage` dengan action `import_soffie_schedule` HANYA untuk baris milik Soffie (abaikan nama mahasiswa/perawat lain!).';
    return {
      geminiParts: [
        { inlineData: { mimeType: effectiveMime, data: cleanB64 } },
        { text: imgInstruction }
      ],
      groqParts: [
        { type: 'image_url', image_url: { url: `data:${effectiveMime};base64,${cleanB64}` } },
        { type: 'text', text: imgInstruction }
      ],
      sourceTag: 'mimo_vision',
      needsFlashModel: true,
      hasImage: true
    };
  }

  if (kind === 'pdf' || mime === 'application/pdf' || ext === 'pdf') {
    const localPdfText = extractPdfTextLocally(bytes, fileName || 'dokumen.pdf');
    if (localPdfText) {
      const pdfInstruction =
        localPdfText +
        '\n\n[INSTRUKSI] Periksa isi teks PDF di atas. Jika berisi jadwal shift / stase / praktik klinik, panggil `shift_manage` (action `import_soffie_schedule`) HANYA untuk baris Soffie dan abaikan nama orang lain.';
      return {
        geminiParts: [{ text: pdfInstruction }],
        groqParts: [{ type: 'text', text: pdfInstruction }],
        sourceTag: 'mimo_pdf',
        needsFlashModel: true,
        hasImage: false
      };
    }
    return {
      geminiParts: [],
      groqParts: [],
      sourceTag: 'mimo_pdf',
      needsFlashModel: true,
      hasImage: false,
      unreadablePdf: true
    };
  }

  if (
    kind === 'excel' ||
    kind === 'csv' ||
    mime.includes('spreadsheet') ||
    mime.includes('excel') ||
    mime === 'text/csv' ||
    mime === 'text/tab-separated-values' ||
    ['xlsx', 'xls', 'csv', 'tsv', 'ods'].includes(ext)
  ) {
    const md = extractSpreadsheetMarkdown(bytes, fileName || `jadwal.${ext || 'xlsx'}`);
    const excelInstruction =
      md +
      '\n\n[INSTRUKSI] Jika tabel di atas adalah jadwal shift / dinas, ekstrak HANYA baris milik Soffie lalu panggil `shift_manage` dengan action `import_soffie_schedule`.';
    return {
      geminiParts: [{ text: excelInstruction }],
      groqParts: [{ type: 'text', text: excelInstruction }],
      sourceTag: 'mimo_excel',
      needsFlashModel: true,
      hasImage: false
    };
  }

  if (kind === 'docx' || mime.includes('wordprocessingml') || ext === 'docx') {
    const md = extractDocxMarkdown(bytes, fileName || 'jadwal.docx');
    const docxInstruction =
      md +
      '\n\n[INSTRUKSI] Jika dokumen di atas berisi jadwal shift / dinas, ekstrak HANYA baris milik Soffie lalu panggil `shift_manage` dengan action `import_soffie_schedule`.';
    return {
      geminiParts: [{ text: docxInstruction }],
      groqParts: [{ type: 'text', text: docxInstruction }],
      sourceTag: 'mimo_docx',
      needsFlashModel: true,
      hasImage: false
    };
  }

  const decoded = new TextDecoder('utf-8', { fatal: false }).decode(bytes).slice(0, 18000);
  const txtInstruction =
    `[LAMPIRAN TEKS: ${fileName || 'jadwal.txt'}]\n${decoded}\n\n` +
    '[INSTRUKSI] Jika teks di atas berisi jadwal shift / dinas, ekstrak HANYA milik Soffie lalu panggil `shift_manage` dengan action `import_soffie_schedule`.';
  return {
    geminiParts: [{ text: txtInstruction }],
    groqParts: [{ type: 'text', text: txtInstruction }],
    sourceTag: 'mimo_text',
    needsFlashModel: true,
    hasImage: false
  };
}

export function isSoffieIdentity(name: string | undefined | null, partnerNickname?: string): boolean {
  if (!name) return true;
  const n = name.toLowerCase().trim();
  if (!n) return true;
  const allowed = ['soffie', 'sofi', 'sofie', 'soffi', 'fie', 'sayang', 'pacar', 'ayank', 'ayang', 'bebe'];
  if (partnerNickname && partnerNickname.trim().length >= 2) {
    allowed.push(partnerNickname.toLowerCase().trim());
  }
  return allowed.some((tok) => n.includes(tok));
}

export function normalizeShiftEntry(
  raw: Record<string, unknown>,
  defaultRotation: string | null,
  defaultNotes: string | null,
  sourceTag: string
): NormalizedShift | null {
  const dateStr = typeof raw.shift_date === 'string' ? raw.shift_date.trim() : '';
  if (!/^\d{4}-\d{2}-\d{2}$/.test(dateStr)) return null;

  const rawCode = String(raw.shift_code ?? raw.code ?? '').toLowerCase().trim();
  let code: NormalizedShift['shift_code'] = 'lainnya';
  let defStart: string | null = null;
  let defEnd: string | null = null;
  let defRest: string | null = null;

  if (['p', 'pg', 'pagi', 'morning', 'dinas pagi', 'd', 'dinas', 'mid', 'middle'].includes(rawCode) || rawCode.startsWith('pagi')) {
    code = 'pagi';
    defStart = '07:00';
    defEnd = '14:00';
  } else if (['s', 'sg', 'siang', 'sore', 'afternoon', 'dinas siang', 'dinas sore'].includes(rawCode) || rawCode.startsWith('siang') || rawCode.startsWith('sore')) {
    code = 'siang';
    defStart = '14:00';
    defEnd = '21:00';
  } else if (['m', 'ml', 'malam', 'night', 'jaga malam', 'dinas malam'].includes(rawCode) || rawCode.startsWith('malam')) {
    code = 'malam';
    defStart = '21:00';
    defEnd = '07:00';
    defRest = '15:00';
  } else if (['lj', 'lm', 'lepas_jaga', 'lepas jaga', 'lepas malam', 'lepas', 'istirahat'].includes(rawCode) || rawCode.includes('lepas')) {
    code = 'lepas_jaga';
    defRest = '15:00';
  } else if (['l', 'lb', 'libur', 'off', 'cuti', 'x', '-', 'free'].includes(rawCode) || rawCode.startsWith('libur')) {
    code = 'libur';
  }

  const startTime = typeof raw.start_time === 'string' && raw.start_time.trim() ? raw.start_time.trim() : defStart;
  const endTime = typeof raw.end_time === 'string' && raw.end_time.trim() ? raw.end_time.trim() : defEnd;
  const restUntil = typeof raw.rest_until === 'string' && raw.rest_until.trim() ? raw.rest_until.trim() : defRest;
  const rotation = typeof raw.rotation_label === 'string' && raw.rotation_label.trim() ? raw.rotation_label.trim().slice(0, 120) : defaultRotation;
  const notes = typeof raw.notes === 'string' && raw.notes.trim() ? raw.notes.trim().slice(0, 240) : defaultNotes;

  return {
    profile: 'Soffie',
    shift_date: dateStr,
    shift_code: code,
    start_time: startTime,
    end_time: endTime,
    rest_until: restUntil,
    rotation_label: rotation,
    notes,
    source: sourceTag
  };
}
