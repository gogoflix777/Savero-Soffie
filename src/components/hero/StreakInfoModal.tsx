import React, { useState } from 'react';
import { motion, AnimatePresence, useDragControls } from 'motion/react';
import { X, Lock, CheckCircle2, Sparkles, RefreshCw, AlertCircle } from 'lucide-react';
import { soundManager } from '../../utils/audio';
import {
  STREAK_TIERS,
  StreakFlameSvg,
  getStreakTier,
  type StreakTierConfig
} from './streakTier';

export { STREAK_TIERS, StreakFlameSvg, getStreakTier, type StreakTierConfig };

export interface StreakInfoModalProps {
  isOpen: boolean;
  onClose: () => void;
  streak: number;
  isDead: boolean;
  isTodayQualified?: boolean;
  restoreAvailable: boolean;
  onRestoreStreak: () => Promise<void>;
}

export const StreakInfoModal: React.FC<StreakInfoModalProps> = ({
  isOpen,
  onClose,
  streak,
  isDead,
  isTodayQualified = false,
  restoreAvailable,
  onRestoreStreak
}) => {
  const dragControls = useDragControls();
  const currentTier = getStreakTier(streak);
  const [selectedTier, setSelectedTier] = useState<StreakTierConfig>(currentTier);
  const [isRestoring, setIsRestoring] = useState(false);
  const [restoreNotice, setRestoreNotice] = useState<string | null>(null);

  const isSelectedTierUnlocked = !isDead && streak >= selectedTier.minDays;

  const handleRestore = async () => {
    try {
      setIsRestoring(true);
      setRestoreNotice(null);
      soundManager.playTap();
      await onRestoreStreak();
      soundManager.playSuccess();
      setRestoreNotice('Streak berhasil dipulihkan! Api cinta kita kembali menyala ❤️🔥');
    } catch (err) {
      setRestoreNotice(err instanceof Error ? err.message : 'Gagal memulihkan streak.');
    } finally {
      setIsRestoring(false);
    }
  };

  return (
    <AnimatePresence>
      {isOpen && (
        <motion.div
          key="streak-modal-backdrop"
          initial={{ opacity: 0 }}
          animate={{ opacity: 1 }}
          exit={{ opacity: 0 }}
          transition={{ duration: 0.22 }}
          className="fixed inset-0 z-[120] flex items-end justify-center bg-black/65 backdrop-blur-sm sm:items-center sm:p-4"
          onClick={(e) => {
            if (e.target === e.currentTarget) {
              soundManager.playTap();
              onClose();
            }
          }}
        >
          <motion.div
            key="streak-modal-sheet"
            initial={{ y: '100%', opacity: 0.6 }}
            animate={{ y: 0, opacity: 1 }}
            exit={{ y: '100%', opacity: 0 }}
            transition={{ type: 'spring', damping: 28, stiffness: 320 }}
            drag="y"
            dragControls={dragControls}
            dragListener={false}
            dragConstraints={{ top: 0, bottom: 0 }}
            dragElastic={{ top: 0, bottom: 0.6 }}
            onDragEnd={(_e, info) => {
              if (info.offset.y > 75 || info.velocity.y > 300) {
                soundManager.playTap();
                onClose();
              }
            }}
            data-lenis-prevent
            className="relative flex max-h-[85dvh] sm:max-h-[88vh] w-full max-w-[430px] flex-col overflow-hidden rounded-t-[32px] border-t border-rose-200/60 bg-white text-[#3b121d] shadow-2xl dark:border-white/10 dark:bg-[#1e0a13] dark:text-rose-50 sm:rounded-[32px] sm:border"
          >
            {/* Top Drag Indicator (Bar & Area Drag) */}
            <div
              onPointerDown={(e) => dragControls.start(e)}
              className="mx-auto pt-2.5 pb-1 flex h-7 w-full cursor-grab items-center justify-center active:cursor-grabbing touch-none select-none"
            >
              <div className="h-1.5 w-12 rounded-full bg-stone-300 transition-colors hover:bg-stone-400 dark:bg-white/25 dark:hover:bg-white/40" />
            </div>

            {/* Close Button */}
            <button
              type="button"
              onClick={() => {
                soundManager.playTap();
                onClose();
              }}
              className="absolute right-4 top-3.5 z-20 flex h-8 w-8 items-center justify-center rounded-full bg-stone-100 text-stone-500 transition hover:bg-rose-100 hover:text-rose-600 active:scale-95 dark:bg-white/10 dark:text-stone-300 dark:hover:bg-white/20 dark:hover:text-rose-200"
              aria-label="Tutup"
            >
              <X className="h-4 w-4 stroke-[2.5]" />
            </button>

            {/* Scrollable Content Body */}
            <div className="flex-1 overflow-y-auto px-5 py-2 scrollbar-thin touch-pan-y">
              {/* Overlapping Couple Avatars (Ala TikTok) */}
              <div className="flex justify-center -space-x-3 pt-1 pb-2">
                <div className="relative h-14 w-14 overflow-hidden rounded-full border-2 border-white bg-amber-100 shadow-md ring-2 ring-rose-200/60 dark:border-[#1e0a13] dark:ring-white/10">
                  <img
                    src="/characters/expressions/savero/bahagia.webp"
                    alt="Savero"
                    loading="lazy"
                    decoding="async"
                    className="h-full w-full object-cover object-top"
                  />
                </div>
                <div className="relative h-14 w-14 overflow-hidden rounded-full border-2 border-white bg-pink-100 shadow-md ring-2 ring-rose-200/60 dark:border-[#1e0a13] dark:ring-white/10">
                  <img
                    src="/characters/expressions/soffie/bahagia.webp"
                    alt="Soffie"
                    loading="lazy"
                    decoding="async"
                    className="h-full w-full object-cover object-top"
                  />
                </div>
              </div>

              {/* Main Title & Status */}
              <div className="text-center">
                <h2 className="text-base sm:text-lg font-black tracking-tight text-stone-900 dark:text-white">
                  {isDead
                    ? !isTodayQualified && streak > 0 && !restoreAvailable
                      ? 'Streak Hari Ini Belum Menyala'
                      : 'Streak Cinta Sedang Padam'
                    : 'Streak Kita Menyala Selama'}
                </h2>
                <div className="mt-1 flex items-center justify-center gap-2">
                  <div className="h-7 w-7 sm:h-8 sm:w-8">
                    <StreakFlameSvg
                      tier={currentTier}
                      isDead={isDead}
                      idPrefix="modal-hero-flame"
                    />
                  </div>
                  <span
                    className="text-2xl font-black tracking-tight tabular-nums sm:text-3xl transition-colors"
                    style={
                      isDead
                        ? {
                            color: '#9ca3af',
                            textShadow: 'none'
                          }
                        : {
                            color: currentTier.textColor,
                            textShadow: `0 2px 14px ${currentTier.glowColor}`
                          }
                    }
                  >
                    {streak} Hari
                  </span>
                </div>
              </div>

              {/* Streak Restore Section (Diposisikan langsung di ATAS agar terlihat di mobile tanpa perlu scroll) */}
              {restoreAvailable && (
                <div className="mt-3 rounded-2xl border-2 border-amber-400 bg-gradient-to-r from-amber-50 to-orange-50 p-3.5 text-center shadow-md dark:border-amber-600/70 dark:from-amber-950/60 dark:to-orange-950/50">
                  <div className="flex items-center justify-center gap-1.5 text-xs font-black text-amber-900 dark:text-amber-200">
                    <AlertCircle className="h-4 w-4 text-amber-600 dark:text-amber-400" />
                    <span>Streak Kemarin Terlewat!</span>
                  </div>
                  <p className="mt-1 text-[11px] leading-relaxed text-amber-900/90 dark:text-amber-200/90 font-medium">
                    Jangan khawatir, kalian memiliki 1 kesempatan pemulihan untuk menyalakan kembali api cinta kalian.
                  </p>

                  <button
                    type="button"
                    onClick={handleRestore}
                    disabled={isRestoring}
                    className="mt-2.5 inline-flex w-full items-center justify-center gap-2 rounded-xl bg-gradient-to-r from-amber-500 via-orange-500 to-amber-500 py-2.5 px-4 text-xs font-black text-white shadow-md transition hover:brightness-105 active:scale-98 disabled:opacity-50 ring-1 ring-amber-300 dark:ring-amber-700"
                  >
                    {isRestoring ? (
                      <>
                        <RefreshCw className="h-3.5 w-3.5 animate-spin" />
                        <span>Memulihkan streak...</span>
                      </>
                    ) : (
                      <>
                        <Sparkles className="h-3.5 w-3.5 text-amber-200" />
                        <span className="text-[12px] tracking-wide">🔥 Pulihkan Streak Kemarin</span>
                      </>
                    )}
                  </button>

                  {restoreNotice && (
                    <p className="mt-2 text-[10.5px] font-extrabold text-emerald-700 dark:text-emerald-300">
                      {restoreNotice}
                    </p>
                  )}
                </div>
              )}

              {/* Description */}
              <p className="mt-2.5 px-2 text-center text-[11px] leading-relaxed text-stone-600 dark:text-rose-200/80">
                {isDead && !isTodayQualified && streak > 0 && !restoreAvailable
                  ? 'Kalian belum check-in bersama hari ini! Selesaikan check-in dan penuhi love bar hari ini agar api streak kalian kembali menyala dan bertambah.'
                  : 'Streak bertambah saat Savero & Soffie sama-sama aktif mengisi check-in atau cinta harian berturut-turut. Terus jaga api cinta kita setiap hari untuk membuka tingkatan api yang lebih membara!'}
              </p>

              {/* Milestone Progression Timeline (Ala TikTok) */}
              <div className="mt-4 rounded-2xl bg-stone-50/90 p-3.5 border border-stone-200/60 dark:bg-black/30 dark:border-white/5">
                <div className="mb-2.5 flex items-center justify-between text-[11px] font-black uppercase tracking-wider text-stone-500 dark:text-rose-200/60">
                  <span>Tingkatan Api</span>
                  <span className="text-[10px] font-bold text-rose-500 dark:text-rose-400">
                    Klik ikon untuk info
                  </span>
                </div>

                <div className="flex items-center justify-between">
                  {STREAK_TIERS.map((tier, idx) => {
                    const isUnlocked = !isDead && streak >= tier.minDays;
                    const isSelected = selectedTier.level === tier.level;

                    return (
                      <React.Fragment key={tier.level}>
                        {/* Milestone Item */}
                        <button
                          type="button"
                          onClick={() => {
                            soundManager.playTap();
                            setSelectedTier(tier);
                          }}
                          className={`group relative flex flex-col items-center p-1 rounded-xl transition-all active:scale-90 ${
                            isSelected
                              ? 'scale-110 bg-white shadow-sm ring-2 ring-rose-400 dark:bg-white/10 dark:ring-rose-400'
                              : 'hover:bg-white/60 dark:hover:bg-white/5'
                          }`}
                          title={`${tier.name} (${tier.minDays}d)`}
                        >
                          <div className="relative h-7 w-7 sm:h-8 sm:w-8">
                            <StreakFlameSvg
                              tier={tier}
                              isDead={!isUnlocked}
                              idPrefix={`milestone-${tier.level}`}
                            />
                            {!isUnlocked && (
                              <span className="absolute -bottom-0.5 -right-0.5 flex h-3 w-3 items-center justify-center rounded-full bg-black/60 text-[7px] text-stone-200 shadow-2xs backdrop-blur-2xs ring-1 ring-white/20">
                                <Lock className="h-1.5 w-1.5" />
                              </span>
                            )}
                          </div>
                          <span
                            className={`mt-1 text-[10.5px] font-black tabular-nums transition-colors ${
                              isUnlocked
                                ? 'text-stone-800 dark:text-rose-100'
                                : 'text-stone-400 dark:text-stone-500'
                            }`}
                          >
                            {tier.minDays}d
                          </span>
                        </button>

                        {/* Connecting Line between milestones */}
                        {idx < STREAK_TIERS.length - 1 && (
                          <div
                            className={`h-[2px] flex-1 mx-0.5 rounded-full transition-colors ${
                              !isDead && streak >= STREAK_TIERS[idx + 1].minDays
                                ? 'bg-gradient-to-r from-orange-400 to-rose-500'
                                : 'bg-stone-200 dark:bg-stone-700'
                            }`}
                          />
                        )}
                      </React.Fragment>
                    );
                  })}
                </div>
              </div>

              {/* Selected Tier Detail Card */}
              <div className="mt-3.5 mb-2 rounded-2xl border border-rose-100 bg-rose-50/70 p-3.5 text-left transition-all dark:border-white/10 dark:bg-white/5">
                <div className="flex items-center gap-3">
                  <div className="h-10 w-10 shrink-0">
                    <StreakFlameSvg
                      tier={selectedTier}
                      isDead={!isSelectedTierUnlocked}
                      idPrefix="selected-tier-detail"
                    />
                  </div>

                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-1.5 flex-wrap">
                      <h4 className="text-xs font-black text-[#5c192b] dark:text-rose-100">
                        {isSelectedTierUnlocked
                          ? selectedTier.name
                          : `Tingkat ${selectedTier.level}: Rahasia Terkunci 🔒`}
                      </h4>

                      {isSelectedTierUnlocked ? (
                        <span className="inline-flex items-center gap-1 rounded-full bg-emerald-100 px-2 py-0.5 text-[9.5px] font-extrabold text-emerald-800 dark:bg-emerald-950/60 dark:text-emerald-300">
                          <CheckCircle2 className="h-2.5 w-2.5" />
                          Terbuka
                        </span>
                      ) : (
                        <span className="inline-flex items-center gap-1 rounded-full bg-stone-200 px-2 py-0.5 text-[9.5px] font-bold text-stone-700 dark:bg-stone-800 dark:text-stone-300">
                          <Lock className="h-2.5 w-2.5" />
                          Syarat: {selectedTier.minDays}d
                        </span>
                      )}
                    </div>

                    <p className="mt-1 text-[11px] leading-relaxed text-[#7a2e42] dark:text-rose-200/80">
                      {isSelectedTierUnlocked
                        ? selectedTier.desc
                        : `Api misterius ini masih tertidur... Terus aktif bersama Soffie & Savero setiap hari untuk membangkitkan warna dan kekuatan apinya! ✨`}
                    </p>
                  </div>
                </div>
              </div>
            </div>

            {/* Sticky Bottom Action Button: Got It / Sip, Mengerti! */}
            <div className="border-t border-stone-200/60 bg-white/95 px-5 pt-2.5 pb-[max(1.25rem,calc(env(safe-area-inset-bottom)+0.75rem))] backdrop-blur-md dark:border-white/10 dark:bg-[#1e0a13]/95">
              <button
                type="button"
                onClick={() => {
                  soundManager.playTap();
                  onClose();
                }}
                className="w-full rounded-2xl bg-gradient-to-r from-[#FF5C77] to-[#d9386a] py-3 text-center text-sm font-black text-white shadow-md transition hover:opacity-95 active:scale-98"
              >
                Sip, Mengerti!
              </button>
            </div>
          </motion.div>
        </motion.div>
      )}
    </AnimatePresence>
  );
};
