import { useEffect, useEffectEvent, useRef } from 'react';
import type { AppStateStatus } from 'react-native';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import type { DownloadProgress } from '@/lib/pocket/types';
import { recorderService, type RecorderCommand, type RecorderSetup } from '../../modules/pocket-recorder';

interface App {
  /** Undefined until a recorder is known. */
  setup: RecorderSetup | undefined;
  deviceKey: string | undefined;
  appState: AppStateStatus;
  busy: string | null;
  run(stage: string, work: () => Promise<void>, quiet: boolean): Promise<unknown>;
  isConnected(): boolean;
  /** Connects; `linked`: over the service's open link. */
  join(linked: boolean): Promise<void>;
  disconnect(): Promise<void>;
  /** Takes over the recordings that arrived. */
  adopt(): Promise<void>;
  /** Null when it worked, otherwise what to tell the person. `isAsked` turns false when whoever asked has given up. */
  follow(command: RecorderCommand, isAsked: () => Promise<boolean>): Promise<string | null>;
  onProgress(progress: DownloadProgress | null): void;
}

/**
 * The native service (`modules/pocket-recorder`) looks after the recorder while the app isn't open. This passes the recorder
 * from one to the other. The returned ref is true while the service has it; the app then leaves the recorder alone.
 */
export function useRecorderService(app: App) {
  const isAway = useRef(Boolean(recorderService));
  /** The app was connected when it was left. The service lets go of a recorder it has nothing to do with. */
  const wasConnected = useRef(false);
  const configure = useEffectEvent(async () => {
    if (app.setup && app.deviceKey) await recorderService?.configure(app.setup, app.deviceKey);
  });
  const passOn = useEffectEvent(() => {
    if (!recorderService || app.busy) return;
    if (!isAway.current && app.appState === 'background') {
      isAway.current = true;
      wasConnected.current = app.isConnected();
      void configure().then(() => recorderService!.resume()).catch(problem);
    } else if (isAway.current && app.appState === 'active') {
      const takeBack = async () => {
        // Waits for a recording the service is still fetching.
        const linked = await recorderService!.pause();
        try {
          await app.adopt();
          if ((linked || wasConnected.current) && !app.isConnected()) await app.join(linked);
        } finally {
          isAway.current = false;
          wasConnected.current = false;
          app.onProgress(null);
          await recorderService!.letGo();
        }
      };
      // Without a recorder there is nothing to wait for, and the setup stays free to begin.
      void (app.setup ? app.run('connect', takeBack, true) : takeBack().catch(problem));
    }
  });
  const receiving = useEffectEvent(({ id, received = 0, expected = 0 }: { id?: string; received?: number; expected?: number }) => {
    app.onProgress(id ? { recordingId: id, transport: 'bluetooth', stage: 'Downloading over Bluetooth', receivedBytes: received, expectedBytes: expected } : null);
  });
  const follow = useEffectEvent((id: number, command: RecorderCommand) => {
    void app.follow(command, () => recorderService!.isAsked(id)).then(answer => recorderService!.answer(id, answer)).catch(problem);
  });
  const disconnect = useEffectEvent(() => { if (app.isConnected()) void app.disconnect().catch(problem); });

  // iOS reports 'inactive' before 'background', so both have to count.
  useEffect(() => { passOn(); }, [app.appState, app.busy]);
  const contents = JSON.stringify([app.setup, app.deviceKey]);
  useEffect(() => {
    const timer = setTimeout(() => void configure().catch(problem), 500);
    return () => clearTimeout(timer);
  }, [contents]);
  useEffect(() => {
    if (!recorderService) return;
    const subscriptions = [
      recorderService.addListener('onReceiving', event => receiving(event)),
      recorderService.addListener('onCommand', event => follow(event.id, event.command)),
      recorderService.addListener('onDisconnect', () => disconnect()),
    ];
    return () => subscriptions.forEach(item => item.remove());
  }, []);
  return isAway;
}

function problem(cause: unknown) { diagnostics.log('recorder-service', safeErrorMessage(cause)); }
