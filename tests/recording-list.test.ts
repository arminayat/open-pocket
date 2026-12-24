import assert from 'node:assert/strict';
import test from 'node:test';
import { formatDuration, latestCopy, mergeRecordings, recordedAt, recordingDay, recordingTime } from '../src/lib/pocket/recording-list';
import type { LocalRecording, Recording } from '../src/lib/pocket/types';

process.env.TZ = 'Europe/Berlin';

const recording = (id: string, date = '2026-10-29', timestamp = `20261029${id}`): Recording =>
  ({ id, date, timestamp, durationSeconds: 68 });
const saved = (id: string, downloadedAt: string, transport: LocalRecording['transport'] = 'bluetooth', date?: string): LocalRecording =>
  ({ ...recording(id, date), uri: `file:///${id}-${transport}.mp3`, bytes: 1000, transport, downloadedAt });

test('merged list keeps the device listing, adds saved-only recordings, and sorts newest first', () => {
  const listing = [recording('090000'), recording('130000')];
  const library = [saved('130000', '2026-10-29T13:10:00Z'), saved('080000', '2026-10-28T08:10:00Z', 'bluetooth', '2026-10-28')];
  assert.deepEqual(mergeRecordings(listing, library).map(item => item.id), ['130000', '090000', '080000']);
});

test('the most recently downloaded copy represents a recording', () => {
  const library = [saved('a', '2026-10-29T10:00:00Z', 'wifi'), saved('a', '2026-10-29T11:00:00Z', 'bluetooth'), saved('b', '2026-10-29T12:00:00Z')];
  assert.equal(latestCopy(library, 'a')?.transport, 'bluetooth');
  assert.equal(latestCopy(library, 'missing'), undefined);
});

test('recordings named either way sort by when they started', () => {
  const listing = [recording('120000'), { ...recording('ph'), timestamp: 'PH261029130000' }, recording('140000')];
  assert.deepEqual(mergeRecordings(listing, []).map(item => item.id), ['140000', 'ph', '120000']);
});

test('the recorder names recordings in UTC; the app shows local days and times', () => {
  // 29 October is winter time in Berlin (UTC+1), 20 October still summer time (UTC+2).
  assert.match(recordingTime(recording('134902')), /^(14:49|02:49.PM)$/);
  assert.match(recordingTime(recording('x', '2026-10-20', '20261020134902')), /^(15:49|03:49.PM)$/);
  assert.equal(recordedAt({ timestamp: 'PH261029134902' })?.toISOString(), '2026-10-29T13:49:02.000Z');
  assert.equal(recordedAt({ timestamp: 'icloud' }), null);
  const late = recording('late', '2026-10-29', '20261029233000');
  assert.equal(recordingDay(late, new Date('2026-10-30T08:00:00Z')), 'Today');
  assert.equal(recordingDay(recording('130000'), new Date('2026-10-30T08:00:00Z')), 'Yesterday');
  assert.match(recordingDay(recording('130000'), new Date('2026-12-23T08:00:00Z')), /29/);
  assert.match(recordingDay(recording('130000'), new Date('2027-01-05T08:00:00Z')), /2026/);
});

test('times and durations are formatted for display', () => {
  assert.equal(recordingTime({ ...recording('x'), timestamp: 'icloud' }), 'icloud');
  assert.deepEqual([16, 68, 7530].map(formatDuration), ['16s', '1m 8s', '2h 5m']);
});
