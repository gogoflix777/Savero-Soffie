import React, { useEffect, useState, forwardRef } from 'react';
import { getCachedManagedPhotoUrl, getManagedPhotoUrl } from '../../lib/supabase';

type ManagedImageProps = React.ImgHTMLAttributes<HTMLImageElement> & { photoKey?: string };

/** Resolves a private Supabase replacement while retaining the original image as fallback. */
export const ManagedImage = forwardRef<HTMLImageElement, ManagedImageProps>(({ src, photoKey, ...props }, ref) => {
  const rawSrc = typeof src === 'string' ? src : '';
  const fallback = rawSrc.startsWith('managed://') ? '' : rawSrc;
  const key = photoKey || (rawSrc.startsWith('managed://') ? rawSrc.slice('managed://'.length) : rawSrc);
  const [resolved, setResolved] = useState<string>(() => {
    const syncHit = key ? getCachedManagedPhotoUrl(key, fallback) : fallback;
    return syncHit ?? fallback;
  });

  useEffect(() => {
    let active = true;
    const resolve = (forceAsync = false) => {
      if (!key) {
        setResolved(fallback);
        return;
      }
      if (!forceAsync) {
        const syncHit = getCachedManagedPhotoUrl(key, fallback);
        if (syncHit !== null) {
          setResolved(syncHit);
          return;
        }
      }
      setResolved(fallback);
      void getManagedPhotoUrl(key, fallback).then((url) => {
        if (active) setResolved(url);
      });
    };
    const refreshManagedPhoto = (event: Event) => {
      const detail = (event as CustomEvent<{ photoKey: string }>).detail;
      if (detail?.photoKey === key) resolve(true);
    };
    resolve(false);
    window.addEventListener('managed-photo-updated', refreshManagedPhoto);
    return () => {
      active = false;
      window.removeEventListener('managed-photo-updated', refreshManagedPhoto);
    };
  }, [fallback, key]);

  return <img ref={ref} loading="lazy" decoding="async" {...props} src={resolved || undefined} />;
});
