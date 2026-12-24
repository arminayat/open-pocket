import assert from 'node:assert/strict';
import test from 'node:test';
import { readFrames, speechFrames, splitAtPauses, spreadOverSpeech } from '../src/lib/audio/mp3';
import { pocketMp3, spokenMp3 } from './pocket-mp3';

const near = (actual: number, expected: number, tolerance = 0.15) =>
  assert.ok(Math.abs(actual - expected) <= tolerance, `${actual} should be close to ${expected}`);

test('reads the frames and loudness of Pocket audio and refuses anything else', () => {
  const frames = readFrames(pocketMp3([10, 200, 255]))!;
  assert.deepEqual([...frames.offsets], [0, 144, 288, 432]);
  assert.deepEqual([...frames.gain], [10, 200, 255]);
  near(frames.secondsPerFrame, 0.036, 1e-9);
  // A last frame that was cut off still counts.
  assert.deepEqual([...readFrames(pocketMp3([10, 200]).slice(0, 200))!.offsets], [0, 144, 200]);
  const broken = pocketMp3([10, 200, 30]);
  broken[144] = 0;
  assert.equal(readFrames(broken), null);
  assert.equal(readFrames(new Uint8Array()), null);
  assert.equal(readFrames(new TextEncoder().encode('ID3 and then something else entirely')), null);
});

test('cuts long recordings in the middle of a pause and never loses a byte', () => {
  const bytes = spokenMp3([[true, 50], [false, 4], [true, 40], [false, 1], [true, 30]]);
  const frames = readFrames(bytes)!;
  const pieces = splitAtPauses(frames, speechFrames(frames), 60);
  assert.equal(pieces.length, 3);
  near(pieces[0].end, 52);
  near(pieces[1].end, 94.5);
  assert.equal(pieces.reduce((sum, piece) => sum + piece.length, 0), bytes.length);
  for (const [index, piece] of pieces.entries()) {
    assert.ok(piece.end - piece.start <= 60);
    assert.equal(piece.offset, index ? pieces[index - 1].offset + pieces[index - 1].length : 0);
  }
  // Without a pause a piece ends at the limit.
  const talk = readFrames(spokenMp3([[true, 100]]))!;
  const cut = splitAtPauses(talk, speechFrames(talk), 60);
  assert.equal(cut.length, 2);
  near(cut[0].end, 60);
});

test('gives text without times the moments its parts were said', () => {
  const frames = readFrames(spokenMp3([[false, 3], [true, 10], [false, 2], [true, 5], [false, 1], [true, 5]]))!;
  const speech = speechFrames(frames);
  const [piece] = splitAtPauses(frames, speech, 60);
  const times = spreadOverSpeech(['x'.repeat(98), 'y'.repeat(52), 'z'.repeat(50)], piece, frames, speech);
  near(times[0].start, 3);
  near(times[1].start, 15);
  near(times[2].start, 21);
  near(times[2].end, 26);
  assert.deepEqual(spreadOverSpeech([], piece, frames, speech), []);
});
