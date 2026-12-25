import { create } from 'zustand';

/**
 * Mirrors core's MaintenanceCheck.kt so flipping site/maintenance.json locks or unlocks
 * the Android phone app, Android TV app, Windows desktop app, and Web player together.
 */

export interface MaintenanceState {
  enabled: boolean;
  title: string;
  message: string;
  reopenAt: string;
}

const DEFAULT_TITLE = 'Under Maintenance';
const DEFAULT_MESSAGE = 'BeatBox is currently undergoing maintenance. We will be back shortly.';
const STORAGE_KEY = 'beatbox:maintenance';

export const MAINTENANCE_SITE_URL = 'https://ayushnegi-ux.github.io/beatbox-app/maintenance.json';
export const MAINTENANCE_RAW_URL = 'https://raw.githubusercontent.com/AyushNegi-ux/beatbox-app/main/site/maintenance.json';
export const MAINTENANCE_API_URL = 'https://api.github.com/repos/AyushNegi-ux/beatbox-app/contents/site/maintenance.json?ref=main';
export const MAINTENANCE_POLL_MS = 20_000;

export const DEFAULT_MAINTENANCE: MaintenanceState = {
  enabled: false,
  title: DEFAULT_TITLE,
  message: DEFAULT_MESSAGE,
  reopenAt: '',
};

export function parseMaintenanceJson(body: string): MaintenanceState | null {
  try {
    const obj = JSON.parse(body) as Record<string, unknown> | null;
    if (!obj || typeof obj !== 'object' || typeof obj.enabled !== 'boolean') return null;
    const title = typeof obj.title === 'string' && obj.title.trim() ? obj.title.trim() : DEFAULT_TITLE;
    const message = typeof obj.message === 'string' && obj.message.trim() ? obj.message.trim() : DEFAULT_MESSAGE;
    const reopenAt = typeof obj.reopenAt === 'string' ? obj.reopenAt.trim() : '';
    return { enabled: obj.enabled, title, message, reopenAt };
  } catch {
    return null;
  }
}

function readStored(): MaintenanceState {
  try {
    if (typeof localStorage === 'undefined') return DEFAULT_MAINTENANCE;
    const raw = localStorage.getItem(STORAGE_KEY);
    if (!raw) return DEFAULT_MAINTENANCE;
    const parsed = parseMaintenanceJson(raw);
    return parsed?.enabled ? parsed : DEFAULT_MAINTENANCE;
  } catch {
    return DEFAULT_MAINTENANCE;
  }
}

function saveStored(state: MaintenanceState): void {
  try {
    if (typeof localStorage === 'undefined') return;
    if (state.enabled) {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } else {
      localStorage.removeItem(STORAGE_KEY);
    }
  } catch {
    // Storage may be blocked in restricted browsing modes; in-memory state still applies.
  }
}

interface MaintenanceStore {
  state: MaintenanceState;
  lastError: string | null;
}

export const useMaintenance = create<MaintenanceStore>(() => ({
  state: readStored(),
  lastError: null,
}));

type FetchOutcome =
  | { kind: 'loaded'; state: MaintenanceState }
  | { kind: 'missing' }
  | { kind: 'failed' };

async function fetchMaintenanceUrl(url: string, acceptRawGitHub = false): Promise<FetchOutcome> {
  try {
    const headers: Record<string, string> = {};
    if (acceptRawGitHub) headers.Accept = 'application/vnd.github.raw+json';
    const response = await fetch(url, {
      cache: 'no-store',
      credentials: 'omit',
      headers,
      signal: AbortSignal.timeout(12_000),
    });
    if (response.status === 404 || response.status === 410) return { kind: 'missing' };
    if (!response.ok) return { kind: 'failed' };
    const text = await response.text();
    const parsed = parseMaintenanceJson(text);
    return parsed ? { kind: 'loaded', state: parsed } : { kind: 'failed' };
  } catch {
    return { kind: 'failed' };
  }
}

let inFlight: Promise<MaintenanceState> | null = null;

export function refreshMaintenance(): Promise<MaintenanceState> {
  if (inFlight) return inFlight;
  inFlight = (async () => {
    const stamp = Date.now();
    const primary = await fetchMaintenanceUrl(`${MAINTENANCE_SITE_URL}?t=${stamp}`);
    let outcome: FetchOutcome = primary;
    if (outcome.kind !== 'loaded') {
      const raw = await fetchMaintenanceUrl(`${MAINTENANCE_RAW_URL}?t=${stamp}`);
      if (raw.kind === 'loaded') {
        outcome = raw;
      } else {
        const api = await fetchMaintenanceUrl(MAINTENANCE_API_URL, true);
        if (api.kind === 'loaded') {
          outcome = api;
        } else if (primary.kind === 'missing' && raw.kind === 'missing') {
          outcome = { kind: 'missing' };
        } else {
          outcome = { kind: 'failed' };
        }
      }
    }

    if (outcome.kind === 'loaded') {
      saveStored(outcome.state);
      useMaintenance.setState({ state: outcome.state, lastError: null });
      return outcome.state;
    }
    if (outcome.kind === 'missing') {
      saveStored(DEFAULT_MAINTENANCE);
      useMaintenance.setState({ state: DEFAULT_MAINTENANCE, lastError: null });
      return DEFAULT_MAINTENANCE;
    }
    const current = useMaintenance.getState().state;
    useMaintenance.setState({
      lastError: current.enabled ? "Couldn't reach server. Check your connection and try again." : null,
    });
    return current;
  })().finally(() => {
    inFlight = null;
  });
  return inFlight;
}
