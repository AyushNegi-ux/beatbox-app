import { useState } from 'react';
import { createPortal } from 'react-dom';
import { Info } from 'lucide-react';
import { LogoMark } from '@/components/icons/LogoMark';
import { refreshMaintenance, useMaintenance, type MaintenanceState } from '@/config/maintenance';

/**
 * Full-screen lock shown over both the Windows desktop player and the browser web player
 * when site/maintenance.json has `"enabled": true`. Leaves the desktop title bar exposed
 * so the user can still move, minimize, or close the window.
 */
export function MaintenanceOverlay({ state }: { state: MaintenanceState }) {
  const lastError = useMaintenance((s) => s.lastError);
  const [checking, setChecking] = useState(false);
  const [checkedActive, setCheckedActive] = useState(false);

  const checkAgain = () => {
    setChecking(true);
    setCheckedActive(false);
    void refreshMaintenance().then((next) => {
      setChecking(false);
      setCheckedActive(next.enabled && useMaintenance.getState().lastError === null);
    });
  };

  const statusNote = lastError ?? (checkedActive ? 'Maintenance mode is still active.' : null);

  return createPortal(
    <div
      role="alertdialog"
      aria-modal="true"
      aria-labelledby="beatbox-maintenance-title"
      aria-describedby="beatbox-maintenance-desc"
      className="fixed inset-x-0 bottom-0 top-[var(--title-bar-height,0px)] z-[2147483640] flex items-center justify-center overflow-y-auto bg-[#09090d]/95 p-6 backdrop-blur-xl"
    >
      <div className="flex w-full max-w-[460px] flex-col items-center rounded-[24px] border border-white/10 bg-[#16171d] px-6 py-7 text-center shadow-2xl">
        <span className="inline-flex items-center rounded-full bg-red-500/15 px-3 py-1 text-[11px] font-bold tracking-[0.06em] text-red-300">
          MAINTENANCE MODE ON
        </span>
        <LogoMark size={48} className="mt-5" />
        <Info size={22} className="mt-4 text-[#8ab4f8]" aria-hidden="true" />
        <h1 id="beatbox-maintenance-title" className="mt-3 text-[24px] font-bold leading-tight text-white">
          {state.title || 'Under Maintenance'}
        </h1>
        <p id="beatbox-maintenance-desc" className="mt-2.5 text-[14px] leading-relaxed text-white/70 text-pretty">
          {state.message || 'BeatBox is currently undergoing maintenance. We will be back shortly.'}
        </p>
        {state.reopenAt && (
          <p className="mt-3 text-[13px] font-semibold text-[#8ab4f8]">
            Expected back: {state.reopenAt}
          </p>
        )}
        {statusNote && (
          <p
            role="status"
            className={`mt-3 text-[12px] ${lastError ? 'text-red-300' : 'text-white/60'}`}
          >
            {statusNote}
          </p>
        )}
        <button
          type="button"
          onClick={checkAgain}
          disabled={checking}
          className="mt-6 inline-flex min-w-[132px] items-center justify-center rounded-full bg-[#8ab4f8] px-5 py-2.5 text-[14px] font-semibold text-[#0a1c38] transition-opacity hover:opacity-90 disabled:opacity-60"
        >
          {checking ? 'Checking…' : 'Check again'}
        </button>
      </div>
    </div>,
    document.body,
  );
}
