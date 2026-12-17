import React from 'react';

export interface StreakTierConfig {
  level: number;
  minDays: number;
  name: string;
  outerStart: string;
  outerEnd: string;
  innerColor: string;
  textColor: string;
  glowColor: string;
  speed: string;
  hasSparks: boolean;
  desc: string;
}

export const STREAK_TIERS: StreakTierConfig[] = [
  {
    level: 1,
    minDays: 1,
    name: 'Warm Spark (1d+)',
    outerStart: '#ffcf40',
    outerEnd: '#f59e0b',
    innerColor: '#fff8cc',
    textColor: '#f59e0b',
    glowColor: 'rgba(245, 158, 11, 0.35)',
    speed: '2.1s',
    hasSparks: false,
    desc: 'Percikan awal api cinta yang hangat. Rawat setiap hari agar api terus menyala!'
  },
  {
    level: 2,
    minDays: 3,
    name: 'Blazing Orange (3d+)',
    outerStart: '#ffaa1d',
    outerEnd: '#f95700',
    innerColor: '#fff099',
    textColor: '#ff7700',
    glowColor: 'rgba(255, 119, 0, 0.4)',
    speed: '1.85s',
    hasSparks: false,
    desc: 'Kobaran oranye cerah! Tanda kebersamaan 3 hari berturut-turut mulai mengakar kuat.'
  },
  {
    level: 3,
    minDays: 10,
    name: 'Fiery Red-Orange (10d+)',
    outerStart: '#ff7b29',
    outerEnd: '#ea2a15',
    innerColor: '#ffe082',
    textColor: '#ff4d29',
    glowColor: 'rgba(255, 77, 41, 0.45)',
    speed: '1.65s',
    hasSparks: false,
    desc: 'Api merah membara 10 hari! Bukti komitmen dan kasih sayang yang semakin menyala.'
  },
  {
    level: 4,
    minDays: 30,
    name: 'Ruby Crimson (30d+)',
    outerStart: '#ff5c77',
    outerEnd: '#e11d48',
    innerColor: '#ffccd5',
    textColor: '#f43f5e',
    glowColor: 'rgba(244, 63, 94, 0.48)',
    speed: '1.45s',
    hasSparks: true,
    desc: 'Sebulan penuh cinta! Membuka bentuk lidah api 3 tingkat & percikan bara delima ruby.'
  },
  {
    level: 5,
    minDays: 100,
    name: 'Neon Magenta (100d+)',
    outerStart: '#ff66cc',
    outerEnd: '#db2777',
    innerColor: '#ffd6f0',
    textColor: '#ec4899',
    glowColor: 'rgba(236, 72, 153, 0.52)',
    speed: '1.3s',
    hasSparks: true,
    desc: '100 hari luar biasa! Api neon magenta menyala kencang dengan partikel bara cinta.'
  },
  {
    level: 6,
    minDays: 200,
    name: 'Mythic Violet (200d+)',
    outerStart: '#c084fc',
    outerEnd: '#7e22ce',
    innerColor: '#f3e8ff',
    textColor: '#a855f7',
    glowColor: 'rgba(168, 85, 247, 0.55)',
    speed: '1.15s',
    hasSparks: true,
    desc: 'Tingkat mitis legendaris 200 hari! Api ungu abadi yang menjadi saksi cinta sejati kita.'
  }
];

export const getStreakTier = (days: number): StreakTierConfig => {
  if (days >= 200) return STREAK_TIERS[5];
  if (days >= 100) return STREAK_TIERS[4];
  if (days >= 30) return STREAK_TIERS[3];
  if (days >= 10) return STREAK_TIERS[2];
  if (days >= 3) return STREAK_TIERS[1];
  return STREAK_TIERS[0];
};

/**
 * Komponen SVG Flame Reusable
 * Menggunakan siluet dan gradient api sesuai tingkatan level streak
 */
export const StreakFlameSvg: React.FC<{
  tier: StreakTierConfig;
  isDead?: boolean;
  className?: string;
  idPrefix?: string;
}> = ({ tier, isDead = false, className = 'h-full w-full', idPrefix = 'flame' }) => {
  const gradId = `${idPrefix}-grad-${tier.level}-${isDead ? 'dead' : 'live'}`;

  return (
    <div
      className="relative flex h-full w-full items-center justify-center select-none"
      style={
        {
          '--flame-glow': isDead ? 'rgba(120, 120, 120, 0.2)' : tier.glowColor,
          '--flame-speed': tier.speed
        } as React.CSSProperties
      }
    >
      <svg
        viewBox="0 0 28 32"
        className={`streak-multi-flame-svg overflow-visible ${className} ${
          isDead ? 'streak-multi-flame-dead' : ''
        }`}
        aria-hidden="true"
      >
        <defs>
          <linearGradient id={gradId} x1="0%" y1="0%" x2="0%" y2="100%">
            <stop offset="0%" stopColor={isDead ? '#9ca3af' : tier.outerStart} />
            <stop offset="100%" stopColor={isDead ? '#4b5563' : tier.outerEnd} />
          </linearGradient>
        </defs>

        {tier.level === 1 && (
          <>
            <path
              d="M14 4 C14 4 20.5 11.5 20.5 18 C20.5 23.5 17.5 28 14 28 C10.5 28 7.5 23.5 7.5 18 C7.5 11.5 14 4 14 4 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 16 C14 16 17 19.5 17 22.5 C17 25 15.6 26.5 14 26.5 C12.4 26.5 11 25 11 22.5 C11 19.5 14 16 14 16 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {tier.level === 2 && (
          <>
            <path
              d="M14.5 2.5 C14.5 2.5 21 8.5 20 14.5 C22 13 22.8 11 22.8 11 C25 15.5 24.2 22 20.5 26 C18.8 28 16.5 29 14 29 C11.2 29 8.8 27.5 7.2 25.5 C4 21 4.5 14.5 7.5 10 C7.5 10 8.2 12.5 10 13.5 C9.5 8 14.5 2.5 14.5 2.5 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 15 C14 15 17.5 18.5 17.2 22 C17 25 15.8 26.8 14 26.8 C12.2 26.8 11 25 10.8 22 C10.5 18.5 14 15 14 15 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {tier.level === 3 && (
          <>
            <path
              d="M14 1.5 C14 1.5 18.5 7.5 18 12 C20.5 10 22.5 8 22.5 8 C25 13.5 24.5 20.5 21 25.5 C19 28 16.5 29.5 14 29.5 C11.5 29.5 9 28 7 25.5 C3.5 20.5 3 13.5 5.5 8 C5.5 8 7.5 10 10 12 C9.5 7.5 14 1.5 14 1.5 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 13.5 C14 13.5 18 17.5 17.5 22 C17.2 25.5 15.8 27.2 14 27.2 C12.2 27.2 10.8 25.5 10.5 22 C10 17.5 14 13.5 14 13.5 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {tier.level === 4 && (
          <>
            <path
              d="M14 1 C14 1 18 6.5 17.5 10.5 C19.5 9 21.5 7.5 21.5 7.5 C23 11 23.5 14 22 16.5 C24.5 15.5 25.8 13.5 25.8 13.5 C27 18.5 25.5 24 21.5 27.5 C19.2 29.5 16.5 30.5 14 30.5 C11.5 30.5 8.8 29.5 6.5 27.5 C2.5 24 1 18.5 2.2 13.5 C2.2 13.5 3.5 15.5 6 16.5 C4.5 14 5 11 6.5 7.5 C6.5 7.5 8.5 9 10.5 10.5 C10 6.5 14 1 14 1 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 13 C14 13 18.5 17 18 22.5 C17.6 26.5 16 28 14 28 C12 28 10.4 26.5 10 22.5 C9.5 17 14 13 14 13 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {tier.level === 5 && (
          <>
            <path
              d="M14 0.5 C14 0.5 17.5 5 17.2 9 C19 7.2 21 6 21 6 C22.8 9.5 22.5 12.8 21 15 C23.5 14 25.5 12 25.5 12 C27.5 16.5 26.8 22.5 23 26.8 C20.5 29.5 17.2 31 14 31 C10.8 31 7.5 29.5 5 26.8 C1.2 22.5 0.5 16.5 2.5 12 C2.5 12 4.5 14 7 15 C5.5 12.8 5.2 9.5 7 6 C7 6 9 7.2 10.8 9 C10.5 5 14 0.5 14 0.5 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 11.5 C14 11.5 16.8 15.5 18.5 18 C18.2 23 16.5 27.5 14 27.5 C11.5 27.5 9.8 23 9.5 18 C11.2 15.5 14 11.5 14 11.5 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {tier.level >= 6 && (
          <>
            <path
              d="M14 0.2 C14 0.2 16.8 4 16.5 7.5 C18.2 5.5 20.5 4.5 20.5 4.5 C21.8 7.8 21.5 10.5 20 12.5 C22.8 11 25.2 9 25.2 9 C27.5 13.5 26.5 17.5 24 19.5 C27.2 19 28.5 16.5 28.5 16.5 C29.5 22 26.5 27.5 22 30 C19.5 31.5 16.8 32 14 32 C11.2 32 8.5 31.5 6 30 C1.5 27.5 -1.5 22 -0.5 16.5 C-0.5 16.5 0.8 19 4 19.5 C1.5 17.5 0.5 13.5 2.8 9 C2.8 9 5.2 11 8 12.5 C6.5 10.5 6.2 7.8 7.5 4.5 C7.5 4.5 9.8 5.5 11.5 7.5 C11.2 4 14 0.2 14 0.2 Z"
              fill={`url(#${gradId})`}
            />
            <path
              d="M14 10 C14 10 18.5 14.5 19 20 C19 25.5 16.8 28.5 14 28.5 C11.2 28.5 9 25.5 9 20 C9.5 14.5 14 10 14 10 Z"
              fill={isDead ? '#d1d5db' : tier.innerColor}
              opacity="0.92"
            />
          </>
        )}

        {!isDead && tier.hasSparks && (
          <>
            <circle
              cx="22.5"
              cy="4.5"
              r="1.6"
              fill={tier.outerStart}
              className="streak-ember-spark-1"
            />
            <circle
              cx="6"
              cy="5.5"
              r="1.3"
              fill={tier.innerColor}
              className="streak-ember-spark-2"
            />
            {tier.level >= 5 && (
              <circle
                cx="14"
                cy="2"
                r="1.3"
                fill={tier.outerStart}
                className="streak-ember-spark-1"
              />
            )}
          </>
        )}
      </svg>
    </div>
  );
};
