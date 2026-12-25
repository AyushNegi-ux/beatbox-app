import { useState } from 'react';
import { createPortal } from 'react-dom';
import { Download } from 'lucide-react';
import { LogoMark } from '@/components/icons/LogoMark';
import { megabytes, useDesktopUpdate, useDesktopUpdateAction } from './updates';

/**
 * Android-style in-app update popup for the Windows desktop app: appears automatically when
 * a newer BeatBox release is found and installs it in 1 click after verifying the Ed25519
 * signature and SHA-256 checksum against the key built into the app.
 */
export function UpdatePopup() {
  const state = useDesktopUpdate();
  const act = useDesktopUpdateAction();
  const [dismissedVersion, setDismissedVersion] = useState<string | null>(null);

  if (!state) return null;
  const activeStep = state.step === 'available' || state.step === 'downloading' || state.step === 'opened';
  if (!activeStep || !state.latest) return null;
  if (state.step === 'available' && dismissedVersion === state.latest) return null;

  const busy = act.isPending || state.step === 'downloading';
  const progress = state.step === 'downloading' && state.size ? Math.min(1, (state.received ?? 0) / state.size) : null;
  const note = act.error instanceof Error ? act.error.message : state.note;

  return createPortal(
    <div
      role="dialog"
      aria-modal="true"
      aria-labelledby="beatbox-update-title"
      aria-describedby="beatbox-update-desc"
      className="fixed inset-x-0 bottom-0 top-[var(--title-bar-height,0px)] z-[2147483600] flex items-center justify-center overflow-y-auto bg-black/75 p-6 backdrop-blur-md"
    >
      <div className="flex w-full max-w-[430px] flex-col items-center rounded-[24px] border border-white/10 bg-[#16171d] px-6 py-7 text-center shadow-2xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-[#3478f6]/20 px-3 py-1 text-[11px] font-bold tracking-[0.06em] text-[#8ab4f8]">
          <Download size={12} aria-hidden="true" />
          {state.step === 'opened' ? 'INSTALLING UPDATE' : 'UPDATE AVAILABLE'}
        </span>
        <LogoMark size={48} className="mt-5" />
        <h1 id="beatbox-update-title" className="mt-4 text-[22px] font-bold leading-tight text-white">
          BeatBox {state.latest} is ready
        </h1>
        <p id="beatbox-update-desc" className="mt-2 text-[14px] leading-relaxed text-white/70 text-pretty">
          {state.step === 'downloading'
            ? state.size
              ? `Downloading update: ${megabytes(state.received ?? 0)} of ${megabytes(state.size)}`
              : 'Downloading verified update…'
            : state.step === 'opened'
              ? 'Installer started. BeatBox closes so the update can finish.'
              : state.installable
                ? `You have version ${state.current}. Install now — BeatBox verifies the signature, downloads the installer, and updates automatically.`
                : `You have version ${state.current}. Download the newest build from the release page.`}
        </p>
        {progress !== null && (
          <div className="mt-4 h-1.5 w-full overflow-hidden rounded-full bg-white/10" aria-hidden="true">
            <div
              className="h-full rounded-full bg-[#8ab4f8] transition-[width] duration-300 ease-out"
              style={{ width: `${Math.round(progress * 100)}%` }}
            />
          </div>
        )}
        {note && state.step !== 'opened' && (
          <p role="status" className="mt-3 text-[12px] text-white/65">
            {note}
          </p>
        )}
        <div className="mt-6 flex w-full flex-col gap-2.5 sm:flex-row sm:justify-center">
          {state.step === 'available' && state.installable && (
            <button
              type="button"
              disabled={busy}
              onClick={() => act.mutate({ method: 'desktop.installUpdate' })}
              className="inline-flex min-w-[150px] items-center justify-center rounded-full bg-[#8ab4f8] px-5 py-2.5 text-[14px] font-semibold text-[#0a1c38] transition-opacity hover:opacity-90 disabled:opacity-60"
            >
              Install update{state.size ? ` (${megabytes(state.size)})` : ''}
            </button>
          )}
          {state.step === 'available' && !state.installable && state.page && (
            <a
              href={state.page}
              target="_blank"
              rel="noreferrer"
              className="inline-flex min-w-[150px] items-center justify-center rounded-full bg-[#8ab4f8] px-5 py-2.5 text-[14px] font-semibold text-[#0a1c38] transition-opacity hover:opacity-90"
            >
              Open release page
            </a>
          )}
          {state.step === 'available' && (
            <button
              type="button"
              onClick={() => setDismissedVersion(state.latest ?? null)}
              className="inline-flex items-center justify-center rounded-full border border-white/15 bg-white/5 px-5 py-2.5 text-[14px] font-medium text-white/85 transition-colors hover:bg-white/10"
            >
              Later
            </button>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
