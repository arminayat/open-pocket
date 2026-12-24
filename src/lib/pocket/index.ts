import { PocketConnection, connectionError } from './connection';
import { bluetoothTransfer } from './bluetooth-transfer';
import { wifiTransfer } from './wifi-transfer';
import { delay } from './inbox';
import { cancelledError, disconnectedError, PocketError, recorderClock, silentError, validateDeviceKey, validateDirectories, validateListing } from './protocol';
import { mergeRecordings, recordedAt } from './recording-list';
import type { DiagnosticLogger, PocketClient, Recording, RecordingNow } from './types';

const LOGIN_TIMEOUT_MS = 6000;
const LOGIN_ATTEMPTS = 3;
const SILENT_LOGIN = new Set(['timeout', 'stalled', 'disconnected']);
const busyError = () => new PocketError('busy', 'Open Pocket is busy with your Pocket. Try again in a moment.');

export function createPocketClient(log: DiagnosticLogger): PocketClient {
  const connection = new PocketConnection(log);
  let busy = false;
  let authenticated = false;
  let activeTransfer: AbortController | null = null;
  let activeWork: Promise<unknown> | null = null;
  let recording: RecordingNow = null;
  const recordingListeners = new Set<(now: RecordingNow) => void>();
  connection.onDisconnect(() => { authenticated = false; recording = null; activeTransfer?.abort(); });
  connection.onResponse = ({ name, value }) => {
    if (name !== 'STA' && name !== 'STO' && name !== 'STE') return;
    if (name === 'STO' || (name === 'STE' && value === '0')) recording = null;
    else if (name === 'STA') recording = { since: recordedAt({ timestamp: value.split('&')[0] })?.getTime() ?? Date.now() };
    else recording ??= { since: null };
    for (const listener of recordingListeners) listener(recording);
  };
  const exclusive = async <T,>(operation: () => Promise<T>): Promise<T> => {
    if (busy) throw busyError();
    busy = true;
    try { return await operation(); } finally { busy = false; }
  };
  // Optional info requests may go unanswered, but a stalled write means the link is unusable.
  const optional = (request: Promise<string>, fallback: string) =>
    request.catch(error => { if (error instanceof PocketError && error.code === 'stalled') throw error; return fallback; });
  // A new link sometimes goes silent before the login reply (Pocket Libre PROTOCOL.md).
  // The vendor app recovers by reconnecting, so a silent login is retried on a fresh link.
  const login = async (id: string, key: string): Promise<number> => {
    for (let attempt = 1; ; attempt++) {
      await connection.connect(id);
      const session = connection.session();
      try {
        log('authenticate', 'Checking the account key with the recorder.', { attempt });
        const result = await connection.request(`SK&${key}`, 'SK', LOGIN_TIMEOUT_MS);
        if (result !== 'OK') throw new PocketError('authentication', 'Your Pocket didn’t accept this key: it’s paired with a different one. Use the account it was set up with, or its own key.');
        return session;
      } catch (error) {
        // A user disconnect invalidates the session; only the recorder's silence is retried.
        const superseded = !connection.isCurrent(session);
        await connection.disconnectIfCurrent(session);
        const silent = error instanceof PocketError && SILENT_LOGIN.has(error.code);
        if (superseded || !silent) throw error;
        log('authenticate', 'Pocket did not answer the login; reconnecting.', { attempt });
        if (attempt >= LOGIN_ATTEMPTS) throw silentError('No answer to the sign-in.');
        const idle = connection.session();
        await delay(1000);
        if (!connection.isCurrent(idle)) throw disconnectedError();
      }
    }
  };
  /** Whoever opened the link has signed in; an answer proves it. */
  const join = async (id: string): Promise<number> => {
    await connection.connect(id);
    const session = connection.session();
    try { await connection.request('STE', 'STE', 3000); return session; }
    catch (error) { await connection.disconnectIfCurrent(session); throw error; }
  };
  const requireConnection = () => { if (!authenticated || !connection.isConnected()) throw disconnectedError(); };
  return {
    scan: callback => connection.scan(callback),
    stopScan: () => connection.stopScan(),
    isConnected: () => authenticated && connection.isConnected(),
    connect: (device, key, joined = false) => exclusive(async () => {
      validateDeviceKey(key);
      authenticated = false;
      let session = 0;
      try {
        session = joined ? await join(device.id) : await login(device.id, key);
        authenticated = true;
        log('authenticated', 'Pocket acknowledged authentication.');
        const batteryValue = await optional(connection.request('BAT', 'BAT', 5000), '');
        const battery = /^\d+$/.test(batteryValue) && Number(batteryValue) <= 100 ? Number(batteryValue) : null;
        const firmware = await optional(connection.request('FW', 'FW', 5000), 'unknown');
        const wifiFirmware = await optional(connection.request('WF', 'WF', 5000), 'unknown');
        // The vendor app also sets the clock and asks for the switch and the recording state on every connection.
        // Recordings are named by that clock, so a wrong one would give them wrong times.
        for (const [command, answer] of [[`T&${recorderClock(new Date())}`, 'T'], ['REC&SECEN', 'REC'], ['STE', 'STE']]) {
          await optional(connection.request(command, answer, 3000), '');
        }
        requireConnection();
        // Report firmware only if it resembles a version, never arbitrary responses.
        log('device-info', 'Read recorder information.', { battery, firmware: /^[A-Za-z0-9.-]{1,32}$/.test(firmware) ? firmware : 'unknown', wifiFirmware: /^[A-Za-z0-9.-]{1,32}$/.test(wifiFirmware) ? wifiFirmware : 'unknown' });
        return { battery, firmware, wifiFirmware };
      } catch (error) { await connection.disconnectIfCurrent(session); throw connectionError(error); }
    }),
    listRecordings: (mayStop = () => false) => exclusive(async () => {
      requireConnection();
      if (mayStop()) throw cancelledError();
      log('listing', 'Reading recording directories.');
      const mark = connection.inbox.mark();
      const count = await connection.request('LIST_DIRS', 'DIRS_SUM', 20000);
      const directories = validateDirectories(connection.inbox.after(mark), count);
      const recordings: Recording[] = [];
      for (const date of directories) {
        if (mayStop()) throw cancelledError();
        const listingMark = connection.inbox.mark();
        const fileCount = await connection.request(`LIST&${date}`, 'LIST', 20000);
        recordings.push(...validateListing(connection.inbox.after(listingMark), fileCount, date));
        if (directories.length > 1) await delay(200);
      }
      log('listed', 'Recording counts verified.', { directories: directories.length, recordings: recordings.length });
      return mergeRecordings(recordings, []);
    }),
    // The recorder takes a second `STA` like a press of its button and stops, so it is asked first.
    startRecording: () => exclusive(async () => {
      requireConnection();
      if (await connection.request('STE', 'STE', 3000) !== '0') return;
      const mark = await connection.send('STA');
      const answer = await connection.inbox.wait(['STA', 'STO'], mark, 8000);
      // It was recording after all and this stopped it. Asked to record, so it starts again.
      if (answer.name === 'STO') await connection.request('STA', 'STA', 8000);
      log('recording', 'Started a recording.');
    }),
    stopRecording: () => exclusive(async () => {
      requireConnection();
      if (await connection.request('STE', 'STE', 3000) === '0') return;
      await connection.request('STO', 'STO', 8000);
      log('recording', 'Stopped the recording.');
    }),
    onRecording: callback => { recordingListeners.add(callback); return () => { recordingListeners.delete(callback); }; },
    deleteRecording: recording => exclusive(async () => {
      requireConnection();
      const idle = await connection.request('STE', 'STE', 3000);
      if (idle !== '0') throw new PocketError('recording', 'Pocket is recording. The recording is deleted when it stops.');
      const list = async () => {
        const mark = connection.inbox.mark();
        const count = await connection.request(`LIST&${recording.date}`, 'LIST', 20000);
        return validateListing(connection.inbox.after(mark), count, recording.date);
      };
      // The recorder doesn't say whether it worked, so only a complete list without the recording counts.
      if (!(await list()).some(item => item.id === recording.id)) return;
      await connection.request(`D&${recording.date}&${recording.timestamp}`, 'D', 10000);
      if ((await list()).some(item => item.id === recording.id)) throw new PocketError('delete', 'Pocket kept the recording. Open Pocket tries again the next time it connects.');
      log('deleted', 'Pocket deleted a recording.');
    }),
    download: (recording, transport, target, onProgress) => {
      if (busy) {
        target.abort();
        return Promise.reject(busyError());
      }
      const operation = exclusive(async () => {
        const session = connection.session();
        activeTransfer = new AbortController();
        const signal = activeTransfer.signal;
        log('download', 'Starting direct recorder download.', { transport });
        try {
          requireConnection();
          const bytes = transport === 'bluetooth'
            ? await bluetoothTransfer(connection, recording, target, signal, onProgress)
            : await wifiTransfer(connection, recording, target, signal, onProgress, log);
          if (signal.aborted) throw cancelledError();
          const result = await target.commit(bytes);
          log('saved', 'Recording saved locally.', { transport, bytes });
          return result;
        } catch (error) {
          target.abort();
          // There is no proven safe stop command for a transfer. Wi-Fi cleanup
          // runs first; disconnecting then gives the next attempt a clean state.
          await connection.disconnectIfCurrent(session);
          throw connectionError(error);
        } finally { activeTransfer = null; }
      });
      activeWork = operation;
      void operation.finally(() => { if (activeWork === operation) activeWork = null; }).catch(() => {});
      return operation;
    },
    cancel: async () => {
      activeTransfer?.abort();
      if (activeWork) await activeWork.catch(() => {});
    },
    disconnect: async () => {
      activeTransfer?.abort();
      await connection.disconnect();
      if (activeWork) await activeWork.catch(() => {});
    },
    onDisconnect: callback => connection.onDisconnect(callback),
  };
}

export { PocketError } from './protocol';
export type * from './types';
