import { create } from 'zustand';
import { defaults } from './protocol';

export const useRemoteConfig = create(() => ({ config: defaults() }));
export const currentConfig = () => useRemoteConfig.getState().config;
export async function refreshConfig(_force = false): Promise<void> {
  // Always keep BeatBox's built-in config and creator credits instead of the upstream OpenTune server.
  useRemoteConfig.setState({ config: defaults() });
}
