import assert from 'node:assert/strict';
import test from 'node:test';
import { clock, recorderStatus } from '../src/lib/pocket/recorder-status';
import { DEFAULT_SETTINGS, parseSettings } from '../src/lib/pocket/settings';

const idle = { busy: null, connected: true, isDisconnected: false, recording: null, progress: null, battery: 64, autoDownload: true };
const progress = { recordingId: 'a', transport: 'bluetooth' as const, stage: '', receivedBytes: 0, expectedBytes: 0 };
const say = (change: Partial<Parameters<typeof recorderStatus>[0]>) => {
  const { title, detail, action } = recorderStatus({ ...idle, ...change });
  return [title, detail, action];
};

test('the bar says how the recorder is and offers the one thing to do', () => {
  assert.deepEqual(say({}), ['Pocket is ready', 'Connected · 64%', 'start']);
  assert.deepEqual(say({ battery: 12 }), ['Pocket is ready', 'Low battery: 12%', 'start']);
  assert.deepEqual(say({ battery: null }), ['Pocket is ready', 'New recordings arrive by themselves', 'start']);
  assert.deepEqual(say({ connected: false }), ['Pocket isn’t connected', 'New recordings arrive when it’s near', 'connect']);
  assert.deepEqual(say({ connected: false, isDisconnected: true }), ['Pocket isn’t connected', 'Tap Connect to get new recordings', 'connect']);
  assert.deepEqual(say({ connected: false, autoDownload: false }), ['Pocket isn’t connected', '“Get new recordings” is off', 'connect']);
  assert.deepEqual(say({ connected: false, busy: 'connect' }), ['Looking for your Pocket…', 'Keep it near your iPhone', null]);
});

test('a recording comes first, with its time when that is known', () => {
  assert.deepEqual(say({ recording: { since: 1000 }, progress }), ['Recording', null, 'stop']);
  assert.deepEqual(say({ recording: { since: null } }), ['Recording', 'Started on your Pocket', 'stop']);
});

test('while a button does its work, the bar says what is happening and has no second button', () => {
  assert.deepEqual(say({ busy: 'starting', connected: false }), ['Connecting to your Pocket…', '', null]);
  assert.deepEqual(say({ busy: 'starting', progress }), ['Starting…', '', null]);
  assert.deepEqual(say({ busy: 'starting', recording: { since: 1000 } }), ['Starting…', '', null]);
  assert.deepEqual(say({ busy: 'stopping', recording: { since: 1000 } }), ['Stopping…', '', null]);
});

test('a recording can be started while another one is being saved', () => {
  assert.deepEqual(say({ busy: 'sync', progress }), ['Saving a recording', 'Just a moment', 'start']);
  assert.deepEqual(say({ busy: 'sync', progress: { ...progress, receivedBytes: 50, expectedBytes: 200 } }), ['Saving a recording', '25%', 'start']);
  assert.deepEqual(say({ busy: 'sync', progress: { ...progress, receivedBytes: 200, expectedBytes: 200 } }), ['Saving a recording', '99%', 'start']);
});

test('the time counts like a clock', () => {
  assert.deepEqual([-5, 7_400, 751_000, 3_725_000].map(clock), ['0:00', '0:07', '12:31', '1:02:05']);
});

test('settings survive, and anything unreadable falls back to the default', () => {
  const chosen = { autoDownload: false, reminderHours: 0, reminderOffered: true, sharesPocket: false };
  assert.deepEqual(parseSettings(JSON.stringify(chosen)), chosen);
  assert.deepEqual(parseSettings('{"autoDownload":false}'), { ...DEFAULT_SETTINGS, autoDownload: false });
  assert.deepEqual(parseSettings('{"autoDownload":"no","reminderHours":7,"reminderOffered":1,"sharesPocket":"yes"}'), DEFAULT_SETTINGS);
  assert.deepEqual(parseSettings('nonsense'), DEFAULT_SETTINGS);
  assert.deepEqual(parseSettings('null'), DEFAULT_SETTINGS);
});
