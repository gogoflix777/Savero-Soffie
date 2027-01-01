import React, { useEffect, useRef, useState } from 'react';
import { Calendar, FileSpreadsheet, Loader2, Sparkles, Trash2, Upload } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import {
  deleteSoffieWorkShift,
  importSoffieScheduleViaMimo,
  loadSoffieWorkShifts,
  type SoffieWorkShift,
  type WorkShiftCode
} from '../../lib/workShifts';

const SHIFT_META: Record<WorkShiftCode, { label: string; short: string; cls: string }> = {
  pagi: {
    label: 'Pagi',
    short: 'P',
    cls: 'bg-sky-100 text-sky-800 border-sky-200 dark:bg-sky-500/20 dark:text-sky-200 dark:border-sky-400/25'
  },
  siang: {
    label: 'Siang',
    short: 'S',
    cls: 'bg-amber-100 text-amber-800 border-amber-200 dark:bg-amber-500/20 dark:text-amber-200 dark:border-amber-400/25'
  },
  malam: {
    label: 'Malam',
    short: 'M',
    cls: 'bg-indigo-100 text-indigo-800 border-indigo-200 dark:bg-indigo-500/20 dark:text-indigo-200 dark:border-indigo-400/25'
  },
  lepas_jaga: {
    label: 'Lepas Jaga',
    short: 'LJ',
    cls: 'bg-purple-100 text-purple-800 border-purple-200 dark:bg-purple-500/20 dark:text-purple-200 dark:border-purple-400/25'
  },
  libur: {
    label: 'Libur',
    short: 'L',
    cls: 'bg-emerald-100 text-emerald-800 border-emerald-200 dark:bg-emerald-500/20 dark:text-emerald-200 dark:border-emerald-400/25'
  },
  lainnya: {
    label: 'Lainnya',
    short: '•',
    cls: 'bg-stone-100 text-stone-700 border-stone-200 dark:bg-white/10 dark:text-rose-100 dark:border-white/15'
  }
};

function formatDateID(ymd: string): string {
  const [y, m, d] = ymd.split('-').map(Number);
  if (!y || !m || !d) return ymd;
  return new Date(y, m - 1, d).toLocaleDateString('id-ID', {
    weekday: 'short',
    day: 'numeric',
    month: 'short'
  });
}

export const SoffieShiftRosterCard: React.FC<{ canEdit: boolean }> = ({ canEdit }) => {
  const [shifts, setShifts] = useState<SoffieWorkShift[]>([]);
  const [loading, setLoading] = useState(true);
  const [importing, setImporting] = useState(false);
  const [showTextBox, setShowTextBox] = useState(false);
  const [textDraft, setTextDraft] = useState('');
  const [feedback, setFeedback] = useState<string | null>(null);
  const [errorMsg, setErrorMsg] = useState<string | null>(null);
  const fileInputRef = useRef<HTMLInputElement | null>(null);

  const refresh = async () => {
    try {
      const list = await loadSoffieWorkShifts();
      setShifts(list);
    } catch {
      // non-fatal
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => {
    void refresh();
    const client = supabase;
    if (!client) return;
    const ch = client
      .channel('soffie-work-shifts-web')
      .on(
        'postgres_changes',
        { event: '*', schema: 'public', table: 'work_shifts', filter: 'profile=eq.Soffie' },
        () => {
          void refresh();
        }
      )
      .subscribe();
    return () => {
      void client.removeChannel(ch);
    };
  }, []);

  const handleFileChange = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file) return;
    setImporting(true);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const res = await importSoffieScheduleViaMimo({ file });
      await refresh();
      const count = res.shiftsImported?.length ?? 0;
      setFeedback(
        count > 0
          ? `Mimo berhasil mengekstrak ${count} hari shift khusus Soffie dari ${file.name}.`
          : res.reply || 'Analisis jadwal selesai.'
      );
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Gagal membaca jadwal.');
    } finally {
      setImporting(false);
    }
  };

  const handleTextImport = async () => {
    if (!textDraft.trim()) return;
    setImporting(true);
    setErrorMsg(null);
    setFeedback(null);
    try {
      const res = await importSoffieScheduleViaMimo({ textSchedule: textDraft });
      await refresh();
      setTextDraft('');
      setShowTextBox(false);
      const count = res.shiftsImported?.length ?? 0;
      setFeedback(
        count > 0
          ? `Mimo menyimpan ${count} hari shift khusus Soffie.`
          : res.reply || 'Jadwal diproses.'
      );
    } catch (err) {
      setErrorMsg(err instanceof Error ? err.message : 'Gagal memproses teks jadwal.');
    } finally {
      setImporting(false);
    }
  };

  const latestRotation = shifts.find((s) => s.rotation_label)?.rotation_label;

  return (
    <div className="cycle-clay-card mb-4 rounded-2xl border border-[#7A1018]/15 bg-white/95 p-3.5 sm:p-4 shadow-xs dark:border-white/10 dark:bg-[#200508]/90">
      <div className="flex flex-wrap items-center justify-between gap-2 mb-2.5">
        <div className="min-w-0">
          <div className="flex items-center gap-1.5">
            <Calendar className="h-4 w-4 text-[#d9386a]" />
            <h2 className="font-sans-clean text-sm sm:text-base font-extrabold text-[#43252d] dark:text-rose-50">
              Jadwal Shift Soffie
            </h2>
          </div>
          {latestRotation && (
            <p className="mt-0.5 text-[11px] font-medium text-[#704b54] dark:text-rose-200/75 truncate">
              {latestRotation}
            </p>
          )}
        </div>

        <div className="flex items-center gap-1.5">
          <input
            ref={fileInputRef}
            type="file"
            accept="image/*,.pdf,.xlsx,.xls,.csv,.tsv,.docx,.txt"
            className="hidden"
            onChange={handleFileChange}
          />
          <button
            type="button"
            disabled={importing}
            onClick={() => fileInputRef.current?.click()}
            className="inline-flex items-center gap-1.5 rounded-xl bg-gradient-to-r from-[#FF5C77] to-[#d9386a] px-2.5 py-1.5 text-[11px] font-bold text-white shadow-xs transition hover:brightness-105 disabled:opacity-60"
          >
            {importing ? <Loader2 className="h-3.5 w-3.5 animate-spin" /> : <Upload className="h-3.5 w-3.5" />}
            <span>Import Foto / PDF / Excel</span>
          </button>
          <button
            type="button"
            disabled={importing}
            onClick={() => setShowTextBox((v) => !v)}
            className="inline-flex items-center gap-1 rounded-xl border border-[#7A1018]/15 bg-[#fbf8f5] px-2.5 py-1.5 text-[11px] font-bold text-[#5c2432] transition hover:bg-rose-50 dark:border-white/15 dark:bg-white/5 dark:text-rose-100"
          >
            <FileSpreadsheet className="h-3.5 w-3.5" />
            <span>Teks</span>
          </button>
        </div>
      </div>

      {showTextBox && (
        <div className="mb-3 rounded-xl border border-[#7A1018]/15 bg-[#fbf8f5] p-2.5 dark:border-white/10 dark:bg-black/25">
          <textarea
            value={textDraft}
            onChange={(e) => setTextDraft(e.target.value)}
            rows={3}
            placeholder="Tempel jadwal dari WA / tabel teks (boleh berisi banyak nama, Mimo otomatis hanya ambil baris Soffie)..."
            className="w-full resize-none rounded-lg border border-[#7A1018]/15 bg-white px-2.5 py-1.5 text-xs text-[#43252d] outline-none focus:border-[#d9386a] dark:border-white/10 dark:bg-[#190407] dark:text-rose-50"
          />
          <div className="mt-2 flex justify-end gap-1.5">
            <button
              type="button"
              onClick={() => setShowTextBox(false)}
              className="rounded-lg px-2.5 py-1 text-[11px] font-semibold text-stone-500 hover:text-stone-700 dark:text-rose-200/70"
            >
              Batal
            </button>
            <button
              type="button"
              disabled={importing || !textDraft.trim()}
              onClick={() => void handleTextImport()}
              className="inline-flex items-center gap-1 rounded-lg bg-[#d9386a] px-3 py-1 text-[11px] font-bold text-white disabled:opacity-50"
            >
              <Sparkles className="h-3 w-3" />
              <span>Ekstrak Khusus Soffie</span>
            </button>
          </div>
        </div>
      )}

      {feedback && (
        <div className="mb-2.5 rounded-xl bg-emerald-50 px-3 py-1.5 text-[11.5px] font-medium text-emerald-800 dark:bg-emerald-500/15 dark:text-emerald-200">
          {feedback}
        </div>
      )}
      {errorMsg && (
        <div className="mb-2.5 rounded-xl bg-rose-50 px-3 py-1.5 text-[11.5px] font-medium text-rose-700 dark:bg-rose-500/15 dark:text-rose-200">
          {errorMsg}
        </div>
      )}

      {loading ? (
        <p className="text-xs text-[#704b54] dark:text-rose-200/60">Memuat jadwal shift...</p>
      ) : shifts.length === 0 ? (
        <p className="text-xs text-[#704b54] dark:text-rose-200/70">
          Belum ada shift Soffie tercatat. Unggah foto jadwal (termasuk tulisan tangan/miring), PDF, Excel, atau kirim lewat chat Mimo di iPhone — otomatis masuk ke sini khusus bagian Soffie.
        </p>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-1.5">
          {shifts.slice(0, 14).map((shift) => {
            const meta = SHIFT_META[shift.shift_code] ?? SHIFT_META.lainnya;
            return (
              <div
                key={shift.id}
                className="flex items-center justify-between gap-2 rounded-xl border border-[#7A1018]/10 bg-[#fbf8f5]/80 px-2.5 py-2 dark:border-white/10 dark:bg-white/[0.03]"
              >
                <div className="min-w-0">
                  <div className="flex items-center gap-1.5">
                    <span className="text-xs font-bold text-[#43252d] dark:text-rose-50">
                      {formatDateID(shift.shift_date)}
                    </span>
                    {shift.start_time && shift.end_time && (
                      <span className="text-[10.5px] tabular-nums text-[#704b54] dark:text-rose-200/65">
                        {shift.start_time}–{shift.end_time}
                      </span>
                    )}
                  </div>
                  {shift.notes && (
                    <p className="text-[10.5px] text-[#704b54] dark:text-rose-200/70 truncate">
                      {shift.notes}
                    </p>
                  )}
                </div>

                <div className="flex items-center gap-1.5 shrink-0">
                  <span className={`rounded-lg border px-2 py-0.5 text-[10.5px] font-bold ${meta.cls}`}>
                    {meta.label}
                  </span>
                  {canEdit && (
                    <button
                      type="button"
                      title="Hapus shift"
                      onClick={async () => {
                        await deleteSoffieWorkShift(shift.id);
                        setShifts((prev) => prev.filter((s) => s.id !== shift.id));
                      }}
                      className="rounded-md p-1 text-stone-400 hover:text-rose-600 dark:text-rose-200/40 dark:hover:text-rose-300"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                    </button>
                  )}
                </div>
              </div>
            );
          })}
        </div>
      )}
    </div>
  );
};
