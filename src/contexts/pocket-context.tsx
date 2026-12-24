import { createContext, useCallback, useContext, useEffect, useEffectEvent, useMemo, useRef, useState } from 'react';
import { AppState } from 'react-native';
import { activateKeepAwakeAsync, deactivateKeepAwake } from 'expo-keep-awake';
import { signInToPocket, connectWithApiKey, validateDeviceKey } from '@/lib/account';
import { diagnostics, safeErrorMessage } from '@/lib/diagnostics';
import { createPocketClient, PocketError } from '@/lib/pocket';
import { AUTO_RECONNECT_RETRY_MS, autoReconnectDue, createListAge, nextAutoDownload } from '@/lib/pocket/auto-download';
import { throwaway } from '@/lib/pocket/clutter';
import { pendingRemovals, withoutDeleted } from '@/lib/pocket/deletions';
import type { RecordingManifest } from '@/lib/icloud/types';
import { delay } from '@/lib/pocket/inbox';
import { DEFAULT_SETTINGS, type AppSettings } from '@/lib/pocket/settings';
import type { DeviceInfo, DownloadProgress, LocalRecording, PocketDevice, Recording, RecordingNow, Transport } from '@/lib/pocket/types';
import {
  forgetConnection, loadConnection, loadPendingCredential, saveConnection, savePendingCredential, type SavedConnection,
} from '@/storage/credentials';
import { loadSyncedKey, requireICloudNative, saveSyncedKey } from '../../modules/pocket-icloud';
import { recorderService } from '../../modules/pocket-recorder';
import { adoptArrival, adoptCloudRecording as adoptCloudRecordingInStorage, createDownloadTarget, deleteFromLibrary, loadLibrary } from '@/storage/library';
import { loadSettings, saveSettings } from '@/storage/settings';
import { useRecorderService } from './recorder-service';
import { useSharedRecords } from './shared-records';

interface Credential { key: string; source: string; accountLabel: string }
type SharedRecords = ReturnType<typeof useSharedRecords>;
interface PocketState extends Pick<SharedRecords, 'deletions' | 'forgotten' | 'dictations' | 'transcriber' | 'mac' | 'deviceId' | 'adoptDevices'
  | 'lacksTranscript' | 'lacksSummary' | 'reportUnwritten'> {
  /** What the app does with the recorder right now; `starting` and `stopping` from the moment someone asks for it. */
  busy: string | null;
  /** Someone tapped Disconnect, so the app doesn't connect by itself until they connect again. */
  isDisconnected: boolean;
  error: string | null;
  credential: Credential | null;
  saved: SavedConnection | null;
  nearby: PocketDevice[];
  device: PocketDevice | null;
  info: DeviceInfo | null;
  recordings: Recording[];
  library: LocalRecording[];
  progress: DownloadProgress | null;
  /** The recording that is running on the recorder. */
  recording: RecordingNow;
  startRecording(): Promise<void>;
  stopRecording(): Promise<void>;
  settings: AppSettings;
  changeSettings(change: Partial<AppSettings>): void;
  signIn(): Promise<void>;
  importApiKey(value: string): Promise<void>;
  importDeviceKey(value: string): Promise<void>;
  /** Looks for recorders for twelve seconds. False when it couldn't look. */
  scan(): Promise<boolean>;
  connect(device: PocketDevice): Promise<void>;
  reconnect(): Promise<void>;
  disconnect(): Promise<void>;
  forget(): Promise<void>;
  refresh(): Promise<void>;
  download(recording: Recording, transport: Transport): Promise<void>;
  /** Deletes recordings from this iPhone, iCloud, every other device and, the next time it's connected, the recorder. */
  deleteRecordings(ids: string[], keepText?: boolean): Promise<boolean>;
  adoptCloudRecording(manifest: RecordingManifest, uri: string | null): Promise<LocalRecording>;
  cancel(): Promise<void>;
  clearError(): void;
}

const PocketContext = createContext<PocketState | null>(null);

export function PocketProvider({ children }: { children: React.ReactNode }) {
  const [client] = useState(() => createPocketClient(diagnostics.log));
  const [busy, setBusy] = useState<string | null>('loading');
  const locked = useRef(true);
  const [error, setError] = useState<string | null>(null);
  const [credential, setCredential] = useState<Credential | null>(null);
  const [saved, setSaved] = useState<SavedConnection | null>(null);
  const [nearby, setNearby] = useState<PocketDevice[]>([]);
  const [device, setDevice] = useState<PocketDevice | null>(null);
  const [info, setInfo] = useState<DeviceInfo | null>(null);
  const [recordings, setRecordings] = useState<Recording[]>([]);
  const [library, setLibrary] = useState<LocalRecording[]>([]);
  const initialLibrary = useRef<Promise<LocalRecording[]> | null>(null);
  const [progress, setProgress] = useState<DownloadProgress | null>(null);
  const [recording, setRecording] = useState<RecordingNow>(null);
  /** Someone wants to start or stop a recording: everything the app does by itself waits. */
  const [wish, setWish] = useState<'starting' | 'stopping' | null>(null);
  const isWished = useRef(false);
  const shared = useSharedRecords();
  const { deletions, load: loadShared } = shared;
  /** Recordings the recorder didn't delete; tried again on the next connection. */
  const keptByPocket = useRef(new Set<string>());
  const removing = useRef(false);
  const unreadable = useRef(new Set<string>());
  const [settings, setSettings] = useState(DEFAULT_SETTINGS);
  const activeTransport = useRef<Transport | null>(null);
  /** Recordings whose automatic download failed or was cancelled; cleared on each new connection. */
  const autoSkipped = useRef(new Set<string>());
  const lastAutoReconnect = useRef<number | null>(null);
  /** A manual Disconnect pauses automatic reconnects until the user connects again. */
  const userDisconnected = useRef(false);
  const [isDisconnected, setIsDisconnected] = useState(false);
  const setDisconnected = (value: boolean) => { userDisconnected.current = value; setIsDisconnected(value); };
  const [listAge] = useState(createListAge);
  const [appState, setAppState] = useState(AppState.currentState);
  const appActive = appState === 'active';
  const mounted = useRef(true);
  const search = useRef<Promise<string | null>>(Promise.resolve(null));
  const forgetCredentialSecrets = useRef<(() => void)[]>([]);

  const rememberCredential = useCallback((value: Credential) => {
    if (!mounted.current) return;
    forgetCredentialSecrets.current.forEach(cleanup => cleanup());
    forgetCredentialSecrets.current = [diagnostics.registerSecret(value.key), diagnostics.registerSecret(value.key.slice(0, 8))];
    if (value.accountLabel) forgetCredentialSecrets.current.push(diagnostics.registerSecret(value.accountLabel));
    setCredential(value);
  }, []);

  useEffect(() => {
    mounted.current = true;
    initialLibrary.current = loadLibrary().then(files => {
      if (mounted.current) setLibrary(files);
      return files;
    });
    void Promise.all([loadConnection(), loadPendingCredential(), loadSettings().catch(() => DEFAULT_SETTINGS),
      initialLibrary.current, loadShared()]).then(async ([connection, pending, stored]) => {
      if (!mounted.current) return;
      setSettings(stored);
      if (connection) {
        setSaved(connection);
        rememberCredential({ key: connection.key, source: connection.source, accountLabel: 'Saved Pocket connection' });
      } else if (pending) rememberCredential(pending);
      else {
        // Set up on a Mac or another iPhone: the key arrives through iCloud Keychain.
        const synced = await loadSyncedKey();
        if (!synced || !mounted.current) return;
        try {
          const fromICloud = { key: validateDeviceKey(synced), source: 'icloud-keychain', accountLabel: 'Key from iCloud Keychain' };
          await savePendingCredential(fromICloud);
          if (mounted.current) rememberCredential(fromICloud);
        } catch { diagnostics.log('credential', 'The key in iCloud Keychain is not a 16-character key; ignored.'); }
      }
    }).catch(() => {
      if (mounted.current) setError('Saved connection could not be loaded. Try connecting again.');
    }).finally(() => {
      locked.current = false;
      if (mounted.current) setBusy(null);
    });
    const remove = client.onDisconnect(() => {
      lastAutoReconnect.current = null;
      if (mounted.current) { setDevice(null); setInfo(null); setRecordings([]); setRecording(null); }
    });
    const subscription = AppState.addEventListener('change', state => {
      if (state === 'active') lastAutoReconnect.current = null;
      setAppState(state);
      // Bluetooth downloads continue in the background; Wi-Fi needs the app open to hold the hotspot.
      if (state === 'background' && activeTransport.current === 'wifi') {
        void client.cancel().catch(() => {});
        diagnostics.log('transfer', 'Wi-Fi download stopped because the app moved to the background.');
      }
    });
    return () => {
      mounted.current = false;
      forgetCredentialSecrets.current.forEach(cleanup => cleanup());
      remove(); subscription.remove();
      client.stopScan();
      void client.disconnect().catch(() => {});
    };
  }, [client, rememberCredential, loadShared]);

  /** New candidate keys survive app restarts until a recorder verifies or the user forgets them. */
  const adoptCredential = async (value: Credential) => {
    await savePendingCredential({ key: value.key, source: value.source, accountLabel: value.accountLabel });
    rememberCredential(value);
  };

  const clearError = useCallback(() => setError(null), []);

  /** Quiet runs are automatic work: failures are logged, never shown as an alert. Returns what went wrong, if anything. */
  const run = useCallback(async (stage: string, work: () => Promise<void>, quiet = false): Promise<string | null> => {
    if (locked.current) return 'Open Pocket is busy with your Pocket. Try again in a moment.';
    locked.current = true;
    setBusy(stage);
    if (!quiet) setError(null);
    diagnostics.log(stage, 'Started.');
    try { await work(); return null; }
    catch (cause) {
      const message = safeErrorMessage(cause);
      if (mounted.current && !quiet) setError(cause instanceof PocketError && cause.code === 'cancelled' ? null : message);
      diagnostics.log(stage, cause instanceof PocketError && cause.detail ? `${message} ${cause.detail}` : message);
      return message;
    } finally {
      locked.current = false;
      if (mounted.current) setBusy(null);
    }
  }, []);

  const connectDevice = async (next: PocketDevice, current = credential, joined = false) => {
    if (!current) throw new Error('Sign in to Pocket or enter your device key first.');
    autoSkipped.current.clear();
    keptByPocket.current.clear();
    setDevice(null); setInfo(null); setRecordings([]);
    diagnostics.registerSecret(next.id);
    diagnostics.registerSecret(next.name);
    const details = await client.connect(next, current.key, joined);
    if (!mounted.current) { await client.disconnect(); return; }
    setDevice(next); setInfo(details);
    const verified = { key: current.key, source: current.source, device: next };
    await saveConnection(verified);
    // Share the key the recorder accepted with Open Pocket for Mac and other devices.
    void saveSyncedKey(current.key).then(shared => { if (!shared) diagnostics.log('credential', 'iCloud Keychain did not take the key.'); });
    if (!mounted.current) return;
    setSaved(verified);
    diagnostics.log('authentication', 'Recorder accepted the device key.', { source: current.source, firmware: details.firmware });
  };
  const readRecordings = async () => {
    const since = listAge.begin();
    try {
      const listing = await client.listRecordings(() => isWished.current);
      listAge.finished(since);
      if (mounted.current) setRecordings(listing);
      return listing;
    } catch (cause) {
      if (isWished.current) listAge.changed();
      throw cause;
    }
  };

  const connectSaved = async (joined = false) => {
    if (!saved) throw new Error('No verified recorder has been saved yet.');
    const verifiedCredential = { key: saved.key, source: saved.source, accountLabel: 'Saved Pocket connection' };
    rememberCredential(verifiedCredential);
    await connectDevice(saved.device, verifiedCredential, joined);
  };
  const reconnectSaved = async () => { await connectSaved(); await readRecordings(); };

  /** Starts or stops a recording for a button here, or for a control while the app is open, as long as that waits for it. */
  const record = async (start: boolean, quiet = false, isAsked = async () => true): Promise<string | null> => {
    const stage = start ? 'starting' : 'stopping';
    const fulfil = () => { isWished.current = false; if (mounted.current) setWish(null); };
    isWished.current = true;
    setWish(stage);
    try {
      // A download would keep the recorder busy for minutes. It is fetched again afterwards.
      if (isAway.current) await recorderService?.cancelDownload().catch(() => {});
      else if (activeTransport.current) await client.cancel().catch(() => {});
      // An attempt to connect takes the longest, and has to end first.
      for (let tries = 0; tries < 125 && locked.current; tries++) await delay(200);
      return await run(stage, async () => {
        try {
          if (!client.isConnected()) { setDisconnected(false); await connectSaved(); }
          if (!await isAsked()) throw new Error('Nobody is waiting for this any more.');
          await (start ? client.startRecording() : client.stopRecording());
        } finally { fulfil(); }
      }, quiet);
    } finally { fulfil(); }
  };
  /** Recordings the service fetched while the app wasn't open. */
  const adoptArrivals = async () => {
    for (const arrival of await recorderService?.arrivals() ?? []) {
      try {
        if (!deletions[arrival.id]) {
          const local = await adoptArrival({ id: arrival.id, date: arrival.date, timestamp: arrival.timestamp, durationSeconds: arrival.durationSeconds, uri: arrival.uri, bytes: arrival.bytes });
          if (mounted.current) setLibrary(previous => [local, ...previous.filter(item => item.uri !== local.uri)]);
        }
        await recorderService?.adopted(arrival.id);
      } catch (cause) { diagnostics.log('arrival', safeErrorMessage(cause)); }
    }
    const now = await recorderService?.recording();
    if (mounted.current && now) setRecording(now.recording ? { since: now.since ?? null } : null);
  };

  const { mac } = shared;
  const sharesPocket = settings.sharesPocket ?? Boolean(mac);
  const isAway = useRecorderService({
    setup: useMemo(() => saved && busy !== 'loading' ? {
      peripheral: saved.device.id, receives: settings.autoDownload && !isDisconnected, shares: sharesPocket, reminderHours: settings.reminderHours,
      skip: [...new Set([...library.map(item => item.id), ...shared.forgotten, ...shared.dictations])],
      deletions: Object.keys(deletions),
    } : undefined, [saved, busy, settings, isDisconnected, sharesPocket, library, shared.forgotten, shared.dictations, deletions]),
    deviceKey: saved?.key, appState, busy, run,
    isConnected: () => client.isConnected(),
    // Also after Disconnect: a control or Siri has connected it since.
    join: async linked => { setDisconnected(false); await connectSaved(linked); await readRecordings(); },
    disconnect: () => client.disconnect(), adopt: adoptArrivals, follow: (command, isAsked) => record(command === 'start', true, isAsked), onProgress: setProgress,
  });

  const downloadRecording = async (recording: Recording, transport: Transport) => {
    const foreground = AppState.currentState !== 'background';
    if (transport === 'wifi' && !foreground) throw new Error('Keep Open Pocket open to start a Wi-Fi download.');
    activeTransport.current = transport;
    let target: ReturnType<typeof createDownloadTarget> | null = null;
    try {
      if (foreground) await activateKeepAwakeAsync('openpocket-transfer').catch(() => {});
      if (!mounted.current) throw new Error('Open Pocket closed before the download started.');
      target = createDownloadTarget(recording, transport);
      setProgress({ recordingId: recording.id, transport, stage: 'Preparing download', receivedBytes: 0, expectedBytes: 0 });
      const local = await client.download(recording, transport, target, setProgress);
      if (mounted.current) setLibrary(previous => [local, ...previous.filter(item => item.id !== local.id || item.transport !== local.transport)]);
      diagnostics.log('download', 'Recording saved.', { transport, bytes: local.bytes });
    } catch (cause) {
      try { target?.abort(); } catch { /* preserve original failure */ }
      throw cause;
    } finally {
      activeTransport.current = null;
      deactivateKeepAwake('openpocket-transfer');
      if (mounted.current) setProgress(null);
    }
  };

  // Deleted here or on another device: this iPhone's copy goes at once, the recorder's as soon as it is connected.
  const removeDeleted = useEffectEvent(() => {
    const pending = pendingRemovals(library, deletions).filter(item => item.id !== progress?.recordingId && !unreadable.current.has(item.id));
    if (!pending.length || removing.current) return;
    removing.current = true;
    // One that can't be read is left for the next start and doesn't hold up the others.
    void deleteFromLibrary(new Set(pending.map(item => item.id)), deletions, ({ id, uri, bytes }) => requireICloudNative().identify(uri, bytes)
      .catch(cause => { unreadable.current.add(id); diagnostics.log('delete', safeErrorMessage(cause)); return null; }))
      .then(left => { if (mounted.current) setLibrary(left); }, cause => diagnostics.log('delete', safeErrorMessage(cause)))
      .finally(() => { removing.current = false; });
  });
  const deleteOnPocket = useEffectEvent(() => {
    if (busy || !device || isAway.current || isWished.current) return;
    const next = recordings.find(item => deletions[item.id] && !keptByPocket.current.has(item.id));
    if (!next) return;
    void run('delete', async () => {
      try { await client.deleteRecording(next); }
      catch (cause) { keptByPocket.current.add(next.id); throw cause; }
      if (mounted.current) setRecordings(previous => previous.filter(item => item.id !== next.id));
    }, true);
  });
  useEffect(() => { removeDeleted(); }, [library, deletions, progress]);
  useEffect(() => { deleteOnPocket(); }, [busy, device, recordings, deletions]);

  // Automatic download: while the app is open, reconnect the saved recorder (at once on launch,
  // foreground, or link loss, then every 30 seconds until it answers), fetch every recording that
  // has no local copy over Bluetooth (newest first), and look for new ones every 2 minutes.
  const autoReconnect = useEffectEvent(() => {
    if (busy || !appActive || isAway.current || isWished.current || !settings.autoDownload || !saved || device || userDisconnected.current) return;
    const now = Date.now();
    if (!autoReconnectDue(lastAutoReconnect.current, now)) return;
    lastAutoReconnect.current = now;
    void run('connect', reconnectSaved, true);
  });
  const autoDownloadNext = useEffectEvent(() => {
    if (busy || isAway.current || isWished.current || recording || !settings.autoDownload || !device || !listAge.isCurrent()) return;
    const wanted = withoutDeleted(recordings, deletions).filter(item => !throwaway(item, shared.dictations));
    const next = nextAutoDownload(wanted, library, autoSkipped.current);
    if (!next) return;
    void run('sync', async () => {
      try { await downloadRecording(next, 'bluetooth'); }
      catch (cause) { autoSkipped.current.add(next.id); throw cause; }
    }, true);
  });
  const autoRefresh = useEffectEvent(() => {
    if (!busy && !isAway.current && !isWished.current && !recording && device) void run('listing', async () => { await readRecordings(); }, true);
  });
  const hearRecording = useEffectEvent((now: RecordingNow) => {
    // The time isn't forgotten because someone else noticed the recording later.
    const next = now && now.since === null && recording ? recording : now;
    if (recording && !next) listAge.changed();
    setRecording(next);
    void recorderService?.noteRecording(Boolean(next), next?.since ?? null, true).catch(() => {});
  });
  useEffect(() => client.onRecording(now => hearRecording(now)), [client]);
  // A recording that just ended is listed a moment later.
  useEffect(() => {
    if (busy || recording || !device || !listAge.isDue()) return;
    const timer = setTimeout(() => autoRefresh(), 2500);
    return () => clearTimeout(timer);
  }, [busy, recording, device, listAge]);
  useEffect(() => { autoReconnect(); }, [appActive, busy, saved, device, settings.autoDownload]);
  useEffect(() => {
    if (!appActive || !settings.autoDownload || !saved || device) return;
    const timer = setInterval(() => autoReconnect(), AUTO_RECONNECT_RETRY_MS);
    return () => clearInterval(timer);
  }, [appActive, device, saved, settings.autoDownload]);
  useEffect(() => { autoDownloadNext(); }, [busy, device, recording, recordings, library, deletions, settings.autoDownload]);
  useEffect(() => {
    if (!settings.autoDownload || !device) return;
    const timer = setInterval(() => autoRefresh(), 120_000);
    return () => clearInterval(timer);
  }, [device, settings.autoDownload]);

  const changeSettings = (change: Partial<AppSettings>) => {
    const next = { ...settings, ...change };
    setSettings(next);
    try { saveSettings(next); } catch { setError('The setting could not be saved. Try again.'); }
  };

  const deleteRecordings = async (ids: string[], keepText = false) => {
    if (progress && ids.includes(progress.recordingId)) await client.cancel().catch(() => {});
    try { await shared.remove(ids, keepText); return true; }
    catch (cause) { setError(safeErrorMessage(cause)); return false; }
  };

  const adoptCloudRecording = useCallback(async (manifest: RecordingManifest, uri: string | null) => {
    if (!initialLibrary.current) throw new Error('The recording library is still loading. Try syncing again.');
    await initialLibrary.current;
    const local = await adoptCloudRecordingInStorage(manifest, uri);
    if (mounted.current) setLibrary(previous => [local, ...previous.filter(item => item.uri !== local.uri || item.id !== local.id)]);
    return local;
  }, []);

  const { forgotten, dictations, transcriber, deviceId, adoptDevices, lacksTranscript, lacksSummary, reportUnwritten } = shared;
  const pressRecord = async (start: boolean) => {
    const problem = await record(start);
    if (problem) setError(problem);
  };
  /** Whoever has found their recorder, or wants another account, doesn't wait for the rest of the search. */
  const endSearch = async () => { client.stopScan(); await search.current; };
  const value: PocketState = {
    busy: wish ?? busy, isDisconnected, error, credential, saved, nearby, device, info, progress,
    recordings: useMemo(() => withoutDeleted(recordings, deletions), [recordings, deletions]),
    library: useMemo(() => library.filter(item => !forgotten.has(item.id)), [library, forgotten]),
    deletions, forgotten, dictations, transcriber, mac, deviceId, adoptDevices, lacksTranscript, lacksSummary, reportUnwritten, deleteRecordings,
    recording, startRecording: () => pressRecord(true), stopRecording: () => pressRecord(false),
    settings, changeSettings,
    clearError, adoptCloudRecording,
    signIn: async () => { await run('sign-in', async () => adoptCredential(await signInToPocket())); },
    importApiKey: async value => { await run('account', async () => adoptCredential(await connectWithApiKey(value))); },
    importDeviceKey: async value => { await run('credential', async () => adoptCredential({ key: validateDeviceKey(value), source: 'device-key', accountLabel: 'The key you entered' })); },
    scan: async () => {
      search.current = run('scan', async () => {
        setNearby([]);
        await client.scan(found => setNearby(previous => [...previous.filter(item => item.id !== found.id), found].sort((a, b) => (b.rssi ?? -100) - (a.rssi ?? -100))));
      });
      return await search.current === null;
    },
    connect: async next => {
      await endSearch();
      setDisconnected(false);
      await run('connect', async () => { await connectDevice(next); await readRecordings(); });
    },
    reconnect: async () => { setDisconnected(false); await run('connect', reconnectSaved); },
    disconnect: async () => { await run('disconnect', async () => {
      setDisconnected(true);
      await client.disconnect(); setDevice(null); setInfo(null); setRecordings([]);
    }); },
    forget: async () => {
      await endSearch();
      await run('forget', async () => {
        setDisconnected(false);
        await client.disconnect(); await forgetConnection();
        await recorderService?.configure(null, null);
        forgetCredentialSecrets.current.forEach(cleanup => cleanup());
        forgetCredentialSecrets.current = [];
        setDevice(null); setInfo(null); setCredential(null); setSaved(null); setNearby([]); setRecordings([]);
      });
    },
    refresh: async () => { await run('listing', async () => { await readRecordings(); }); },
    download: async (item, transport) => { await run('download', async () => {
      const listed = listAge.isCurrent() ? recordings : await readRecordings();
      await downloadRecording(listed.find(({ id }) => id === item.id) ?? item, transport);
    }); },
    cancel: async () => {
      if (progress) autoSkipped.current.add(progress.recordingId);
      try { await (isAway.current ? recorderService?.cancelDownload() : client.cancel()); }
      catch (cause) { setError(safeErrorMessage(cause)); }
    },
  };
  return <PocketContext.Provider value={value}>{children}</PocketContext.Provider>;
}

export function usePocket() {
  const value = useContext(PocketContext);
  if (!value) throw new Error('PocketProvider is missing.');
  return value;
}
