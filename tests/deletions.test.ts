import assert from 'node:assert/strict';
import test from 'node:test';
import { deviceNoteText, deviceThat, noteChanged, parseDeviceNote, type DeviceNote, type DeviceNotes } from '../src/lib/icloud/devices';
import { createSharedController } from '../src/lib/icloud/shared';
import { isClutter, throwaway } from '../src/lib/pocket/clutter';
import { mergeDeletions, parseDeletions, pendingRemovals, withoutDeleted, type Deletions } from '../src/lib/pocket/deletions';
import type { LocalRecording } from '../src/lib/pocket/types';

const now = Date.parse('2026-12-23T12:00:00.000Z');
const day = 24 * 60 * 60 * 1000;
const at = (days: number) => new Date(now - days * day).toISOString();
const recording = (hour: number, extra: Partial<LocalRecording> = {}): LocalRecording => {
  const timestamp = `202612${String(hour).padStart(2, '0')}120000`;
  return { id: `2026-12-${String(hour).padStart(2, '0')}/${timestamp}`, date: `2026-12-${String(hour).padStart(2, '0')}`, timestamp, durationSeconds: 60,
    uri: `file:///recordings/${timestamp}.mp3`, bytes: 1000, transport: 'bluetooth', downloadedAt: '2026-12-20T12:00:00.000Z', ...extra };
};
const [one, two, three] = [recording(1), recording(2), recording(3)];
const note = (extra: Partial<DeviceNote> = {}): DeviceNote => ({ name: 'Mac', transcribes: false, summarizes: false, fetches: false, usesPocket: false, dictations: [],
  deletions: [], corrections: [], updatedAt: at(0), ...extra });

test('deletions from every device add up, and deleting everything wins over keeping the text', () => {
  const known = mergeDeletions({}, [{ id: one.id, deletedAt: at(3), keepText: true }, { id: two.id, deletedAt: at(2), keepText: false }], now);
  assert.equal(mergeDeletions(known, [{ id: two.id, deletedAt: at(1), keepText: true }], now), known);
  assert.equal(mergeDeletions(known, [{ id: one.id, deletedAt: at(1), keepText: false }], now)[one.id].keepText, false);
  // A very old one was carried out everywhere long ago; one that is known stays known.
  assert.equal(mergeDeletions(known, [{ id: three.id, deletedAt: at(400), keepText: false }], now), known);
  assert.deepEqual(withoutDeleted([one, two, three], known), [three]);
  assert.deepEqual(pendingRemovals([one, two, three], known), [one, two]);
  assert.deepEqual(pendingRemovals([{ ...one, textOnly: 'a'.repeat(64) }, three], known), []);
});

test('only well-formed deletions are taken over: a bad one must never match a recording', () => {
  const good = { id: one.id, deletedAt: at(1), keepText: false };
  assert.deepEqual(parseDeletions([good, { ...good, id: '' }, { ...good, id: '2026-12-01/../x' }, { ...good, deletedAt: 'soon' }, null, 'x']), [good]);
  assert.deepEqual(parseDeletions([{ id: two.id, deletedAt: at(1) }]), [{ id: two.id, deletedAt: at(1), keepText: false }]);
  assert.deepEqual(parseDeletions({ 0: good }), []);
});

test('a deletion is saved before anything is told about it, and a failed save deletes nothing', async () => {
  let stored: Deletions = {};
  let full = false;
  const client = createSharedController({ loadDeletions: async () => stored, loadDevices: async () => ({}), saveDevices: async () => {}, now: () => now,
    saveDeletions: async value => { assert.deepEqual(client.snapshot().deletions, stored); if (full) throw new Error('full'); stored = value; } });
  await client.load();
  await client.remove([one.id], true);
  assert.deepEqual(client.snapshot().deletions, stored);
  full = true;
  await assert.rejects(client.remove([two.id], false), /Nothing was deleted/);
  assert.deepEqual(Object.keys(client.snapshot().deletions), [one.id]);
  full = false;
  // Two at once don't overwrite each other.
  await Promise.all([client.remove([two.id], false), client.adopt({ a: note({ deletions: [{ id: three.id, deletedAt: at(1), keepText: false }] }) }, [])]);
  assert.deepEqual(Object.keys(stored).sort(), [one.id, two.id, three.id]);
  assert.deepEqual(Object.keys(client.snapshot().devices), ['a']);
  // A note iCloud took off this iPhone to save space hasn't gone; one that nobody lists any more has.
  await client.adopt({ b: note() }, ['a']);
  assert.deepEqual(Object.keys(client.snapshot().devices), ['a', 'b']);
  await client.adopt({ b: note() }, []);
  assert.deepEqual(Object.keys(client.snapshot().devices), ['b']);
});

test('an unreadable list of deletions doesn’t keep the app from starting', async () => {
  const client = createSharedController({ loadDeletions: async () => { throw new Error('corrupt'); }, loadDevices: async () => { throw new Error('corrupt'); },
    saveDeletions: async () => {}, saveDevices: async () => {} });
  await client.load();
  assert.deepEqual(client.snapshot(), { deletions: {}, devices: {} });
});

test('device notes survive a round trip, and newer or broken ones do no harm', () => {
  const full = note({ dictations: [one.id], transcribes: true, fetches: true, usesPocket: true, deletions: [{ id: two.id, deletedAt: at(1), keepText: true }],
    corrections: [{ wrong: 'Katrin', right: 'Kathrin', updatedAt: at(1) }, { wrong: 'gone', right: null, updatedAt: at(2) }] });
  assert.deepEqual(parseDeviceNote(deviceNoteText(full)), full);
  assert.deepEqual(parseDeviceNote(JSON.stringify({ schema: 1, updatedAt: at(1), transcribes: 'yes', future: [1] })), note({ name: '', updatedAt: at(1) }));
  for (const text of ['', '[]', 'null', '{"schema":2,"updatedAt":"2026-12-20T12:00:00.000Z"}', '{"schema":1}']) assert.equal(parseDeviceNote(text), null);
});

test('a note is written again when something changed, or to show that the device is still in use', () => {
  const stored = note({ deletions: [{ id: one.id, deletedAt: at(1), keepText: false }, { id: two.id, deletedAt: at(1), keepText: false }], updatedAt: at(5) });
  assert.equal(noteChanged({ ...stored, updatedAt: at(0), deletions: [...stored.deletions].reverse() }, stored, now), false);
  assert.equal(noteChanged({ ...stored, dictations: [three.id] }, stored, now), true);
  assert.equal(noteChanged({ ...stored, fetches: true }, stored, now), true);
  assert.equal(noteChanged(stored, undefined, now), true);
  assert.equal(noteChanged({ ...stored, transcribes: true }, { ...stored, transcribes: true }, now), true);
  assert.equal(noteChanged({ ...stored, transcribes: true }, { ...stored, transcribes: true, updatedAt: at(1) }, now), false);
});

test('another device does a job only while it is in use, and never this one', () => {
  const devices: DeviceNotes = { own: note({ transcribes: true }), mac: note({ name: 'Studio', transcribes: true, usesPocket: true, updatedAt: at(2) }),
    old: note({ name: 'Old Mac', transcribes: true, updatedAt: at(60) }), pad: note({ name: 'iPad', summarizes: true, updatedAt: at(1) }) };
  assert.equal(deviceThat('transcribes', devices, 'own', now)?.name, 'Studio');
  assert.equal(deviceThat('summarizes', devices, 'own', now)?.name, 'iPad');
  assert.equal(deviceThat('usesPocket', devices, 'own', now)?.name, 'Studio');
  assert.equal(deviceThat('transcribes', { own: devices.own, old: devices.old }, 'own', now), undefined);
});

test('short, dictated and wordless recordings are put aside; anything with text or notes stays', () => {
  const dictations = new Set([two.id]);
  const short = recording(4, { durationSeconds: 3 });
  assert.equal(throwaway(short, dictations), true);
  assert.equal(throwaway(two, dictations), true);
  assert.equal(throwaway({ ...two, durationSeconds: 600 }, dictations), false);
  assert.equal(throwaway(one, dictations), false);
  assert.equal(isClutter(short, dictations, { written: false }), true);
  assert.equal(isClutter(short, dictations, { transcript: 'Buy milk.', written: false }), false);
  assert.equal(isClutter(short, dictations, { written: true }), false);
  assert.equal(isClutter(one, dictations, { transcript: ' ', written: false }), true);
  assert.equal(isClutter(one, dictations, { written: false }), false);
  assert.equal(isClutter({ ...one, durationSeconds: 1200 }, dictations, { transcript: '', written: false }), false);
});
