import { createContext, useCallback, useContext, useEffect, useRef, useState } from 'react';
import { setAudioModeAsync, useAudioPlayer, useAudioPlayerStatus, type AudioPlayer } from 'expo-audio';
import type { LocalRecording } from '@/lib/pocket/types';

interface PlayerState {
  player: AudioPlayer;
  /** The recording that is open, so the pages showing it share one position. */
  uri: string | null;
  error: string | null;
  /** Gets a recording ready while a page shows it. Playback stops when the last such page closes. */
  open(uri: string): () => void;
  play(): Promise<void>;
  pause(): void;
  /** Plays a recording from a moment on, or only up to `until`. */
  playFrom(recording: LocalRecording, seconds: number, until?: number | null): Promise<void>;
  seek(seconds: number): Promise<void>;
}
const PlayerContext = createContext<PlayerState | null>(null);

const LOAD_TIMEOUT_MS = 10_000;

/** iOS refuses to move a recording that is still being loaded. */
function loaded(player: AudioPlayer): Promise<void> {
  if (player.isLoaded) return Promise.resolve();
  return new Promise((resolve, reject) => {
    const done = (finish: () => void) => { clearTimeout(timer); subscription.remove(); finish(); };
    const timer = setTimeout(() => done(() => reject(new Error('The recording did not load.'))), LOAD_TIMEOUT_MS);
    const subscription = player.addListener('playbackStatusUpdate', status => { if (status.isLoaded) done(resolve); });
  });
}

/** One player for the whole app: the recording page and its transcript control the same playback. */
export function PlayerProvider({ children }: { children: React.ReactNode }) {
  const [uri, setUri] = useState<string | null>(null);
  const player = useAudioPlayer(uri, { updateInterval: 200 });
  const [error, setError] = useState<string | null>(null);
  const pages = useRef(0);
  /** Where to start once a recording that isn't open yet has been opened. */
  const startAt = useRef<number | null>(null);
  /** Where a sample ends. */
  const stopAt = useRef<number | null>(null);

  const start = useCallback(async (target: AudioPlayer, seconds?: number) => {
    setError(null);
    try {
      await setAudioModeAsync({ playsInSilentMode: true, allowsRecording: false, shouldPlayInBackground: false, interruptionMode: 'doNotMix' });
      // Without tolerances iOS jumps to wherever is convenient, which can be seconds away from the line.
      if (seconds !== undefined) { await loaded(target); await target.seekTo(Math.max(0, seconds), 0, 0); }
      target.play();
    } catch { setError('This recording could not be played.'); }
  }, []);
  useEffect(() => {
    const seconds = startAt.current;
    startAt.current = null;
    if (seconds !== null) void start(player, seconds);
    const subscription = player.addListener('playbackStatusUpdate', status => {
      if (stopAt.current === null || !status.playing || status.currentTime < stopAt.current) return;
      stopAt.current = null;
      player.pause();
    });
    return () => subscription.remove();
  }, [player, start]);

  const open = useCallback((next: string) => {
    pages.current += 1;
    setError(null);
    setUri(next);
    // Without a source the previous player is released, which stops it.
    return () => { pages.current -= 1; if (!pages.current) setUri(null); };
  }, []);

  return <PlayerContext.Provider value={{
    player, uri, error, open,
    play: () => { stopAt.current = null; return start(player); },
    pause: () => { stopAt.current = null; player.pause(); },
    async playFrom(recording, seconds, until = null) {
      stopAt.current = until;
      if (recording.uri === uri) await start(player, seconds);
      else { startAt.current = seconds; setUri(recording.uri); }
    },
    async seek(seconds) {
      stopAt.current = null;
      setError(null);
      try { await player.seekTo(Math.max(0, seconds), 0, 0); }
      catch { setError('This recording could not be moved to that point.'); }
    },
  }}>{children}</PlayerContext.Provider>;
}

export function usePlayer() {
  const context = useContext(PlayerContext);
  if (!context) throw new Error('PlayerProvider is missing.');
  return context;
}

/** Position and state, several times a second: only for components that show them. */
export function usePlayback() {
  return useAudioPlayerStatus(usePlayer().player);
}
