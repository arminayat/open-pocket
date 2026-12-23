import assert from 'node:assert/strict';
import test from 'node:test';
import { bluetoothTransfer } from '../src/lib/pocket/bluetooth-transfer';
import type { PocketConnection } from '../src/lib/pocket/connection';
import { ResponseInbox } from '../src/lib/pocket/inbox';
import type { DownloadTarget, Recording } from '../src/lib/pocket/types';

const recording: Recording = { id: '2026-10-07/20261007112233', date: '2026-10-07', timestamp: '20261007112233', durationSeconds: 1 };
function fixture(send: (push: (bytes: Uint8Array) => void, inbox: ResponseInbox) => void, write?: (bytes: Uint8Array) => void, size = 5) {
  const inbox = new ResponseInbox();
  let push!: (bytes: Uint8Array) => void;
  let stopped = false;
  const saved: number[] = [];
  const connection = {
    inbox,
    audio: async (callback: (bytes: Uint8Array) => void) => { push = callback; return () => { stopped = true; }; },
    request: async (command: string) => { assert.equal(command, 'U&2026-10-07&20261007112233'); send(push, inbox); return String(size); },
  } as unknown as PocketConnection;
  const target: DownloadTarget = { uri: 'test.part', write: bytes => { write?.(bytes); saved.push(...bytes); }, commit: async () => { throw new Error('commit belongs to the client'); }, abort: () => {} };
  return { connection, target, saved, stopped: () => stopped };
}

test('BLE transfer streams notification fragments and verifies an early OFF from history', async () => {
  const f = fixture((push, inbox) => { push(Uint8Array.of(1, 2)); push(Uint8Array.of(3)); push(Uint8Array.of(4, 5)); inbox.push({ name: 'OFF', value: '' }); });
  const bytes = await bluetoothTransfer(f.connection, recording, f.target, new AbortController().signal, () => {});
  assert.equal(bytes, 5);
  assert.deepEqual(f.saved, [1, 2, 3, 4, 5]);
  assert.equal(f.stopped(), true);
});

test('receiving all announced bytes still requires OFF and remains cancellable', async () => {
  const f = fixture(push => { push(Uint8Array.of(1, 2, 3, 4, 5)); });
  const controller = new AbortController();
  const transfer = bluetoothTransfer(f.connection, recording, f.target, controller.signal, () => {});
  const timer = setTimeout(() => controller.abort(), 10);
  await assert.rejects(transfer, { code: 'cancelled' });
  clearTimeout(timer);
  assert.equal(f.stopped(), true);
});

test('oversized notifications and failed file writes cannot return a verified download', async () => {
  const extra = fixture((push, inbox) => { push(Uint8Array.of(1, 2, 3, 4, 5, 6)); inbox.push({ name: 'OFF', value: '' }); });
  await assert.rejects(bluetoothTransfer(extra.connection, recording, extra.target, new AbortController().signal, () => {}), { code: 'transfer' });
  assert.equal(extra.stopped(), true);
  const full = fixture((push, inbox) => { push(Uint8Array.of(1, 2, 3, 4, 5)); inbox.push({ name: 'OFF', value: '' }); }, () => { throw new Error('disk full'); });
  await assert.rejects(bluetoothTransfer(full.connection, recording, full.target, new AbortController().signal, () => {}), { code: 'storage' });
  assert.equal(full.stopped(), true);
});

/** A recording as MP3-like bytes: no two neighbouring packets are alike. */
const audio = (length: number) => Uint8Array.from({ length }, (_, i) => (i * 7 + Math.floor(i / 144) * 13) & 0xff);
/** Sends `bytes` the way the firmware does: 4096-byte blocks in 244-byte notifications plus a short closing one. */
function packets(bytes: Uint8Array, repeatClosing: boolean): Uint8Array[] {
  const sent: Uint8Array[] = [];
  for (let block = 0; block < bytes.length; block += 4096) {
    const end = Math.min(block + 4096, bytes.length);
    for (let at = block; at < end; at += 244) sent.push(bytes.slice(at, Math.min(at + 244, end)));
    if (repeatClosing && end - block === 4096) sent.push(sent.at(-1)!.slice());
  }
  return sent;
}

test('packets that firmware 1.8.9 sends twice are saved once, and the announced size still has to match', async () => {
  const original = audio(3 * 4096 + 488);
  for (const repeatClosing of [true, false]) {
    const sent = packets(original, repeatClosing);
    const announced = sent.reduce((sum, packet) => sum + packet.length, 0);
    assert.equal(announced, original.length + (repeatClosing ? 3 * 192 : 0));
    const f = fixture((push, inbox) => { sent.forEach(push); inbox.push({ name: 'OFF', value: '' }); }, undefined, announced);
    const bytes = await bluetoothTransfer(f.connection, recording, f.target, new AbortController().signal, () => {});
    assert.equal(bytes, original.length);
    assert.deepEqual(Uint8Array.from(f.saved), original);
  }
});

test('a repeated packet inside a block is audio, not a firmware repeat', async () => {
  const same = new Uint8Array(100).fill(9);
  const f = fixture((push, inbox) => { push(same); push(same); push(same); inbox.push({ name: 'OFF', value: '' }); }, undefined, 300);
  assert.equal(await bluetoothTransfer(f.connection, recording, f.target, new AbortController().signal, () => {}), 300);
  assert.equal(f.saved.length, 300);
});
