import { createPortal } from 'react-dom';
import { Download } from 'lucide-react';
import { LogoMark } from '@/components/icons/LogoMark';
import { megabytes, useDesktopUpdate, useDesktopUpdateAction } from './updates';

/**
 * Mandatory Android-style update lock for the Windows desktop app: blocks the app and
 * playback whenever a newer BeatBox release exists, with no dismiss button. Installs in
 * 1 click after verifying the Ed25519 signature and SHA-256 checksum against the key
 * built into the app. Leaves the title bar exposed so the user can still close the window.
 */
export function UpdatePopup() {
  const state = useDesktopUpdate();
  const act = useDesktopUpdateAction();

  if (!state) return null;
  const activeStep = state.step === 'available' || state.step === 'downloading' || state.step === 'opened';
  if (!activeStep || !state.latest) return null;

  const busy = act.isPending || state.step === 'downloading';
  const progress = state.step === 'downloading' && state.size ? Math.min(1, (state.received ?? 0) / state.size) : null;
  const note = act.error instanceof Error ? act.error.message : state.note;

  return createPortal(
    <div
      role="alertdialog"
      aria-modal="true"
      aria-labelledby="beatbox-update-title"
      aria-describedby="beatbox-update-desc"
      className="fixed inset-x-0 bottom-0 top-[var(--title-bar-height,0px)] z-[2147483600] flex items-center justify-center overflow-y-auto bg-[#09090d]/95 p-6 backdrop-blur-xl"
    >
      <div className="flex w-full max-w-[430px] flex-col items-center rounded-[24px] border border-white/10 bg-[#16171d] px-6 py-7 text-center shadow-2xl">
        <span className="inline-flex items-center gap-1.5 rounded-full bg-red-500/15 px-3 py-1 text-[11px] font-bold tracking-[0.06em] text-red-300">
          <Download size={12} aria-hidden="true" />
          {state.step === 'opened' ? 'INSTALLING UPDATE' : 'UPDATE REQUIRED'}
        </span>
        <LogoMark size={48} className="mt-5" />
        <h1 id="beatbox-update-title" className="mt-4 text-[22px] font-bold leading-tight text-white">
          BeatBox {state.latest} is required
        </h1>
        <p id="beatbox-update-desc" className="mt-2 text-[14px] leading-relaxed text-white/70 text-pretty">
          {state.step === 'downloading'
            ? state.size
              ? `Downloading update: ${megabytes(state.received ?? 0)} of ${megabytes(state.size)}`
              : 'Downloading verified update…'
            : state.step === 'opened'
              ? 'Installer started. BeatBox closes so the update can finish.'
              : state.installable
                ? `You have version ${state.current}. Update now to keep using BeatBox — the installer downloads, verifies, and runs automatically.`
                : `You have version ${state.current}. Update to the latest version to keep using BeatBox.`}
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
        <div className="mt-6 flex w-full justify-center">
          {state.step === 'available' && state.installable && (
            <button
              type="button"
              disabled={busy}
              onClick={() => act.mutate({ method: 'desktop.installUpdate' })}
              className="inline-flex min-w-[180px] items-center justify-center rounded-full bg-[#8ab4f8] px-6 py-2.5 text-[14px] font-semibold text-[#0a1c38] transition-opacity hover:opacity-90 disabled:opacity-60"
            >
              Update now{state.size ? ` (${megabytes(state.size)})` : ''}
            </button>
          )}
          {state.step === 'available' && !state.installable && state.page && (
            <a
              href={state.page}
              target="_blank"
              rel="noreferrer"
              className="inline-flex min-w-[180px] items-center justify-center rounded-full bg-[#8ab4f8] px-6 py-2.5 text-[14px] font-semibold text-[#0a1c38] transition-opacity hover:opacity-90"
            >
              Download update
            </a>
          )}
        </div>
      </div>
    </div>,
    document.body,
  );
}
