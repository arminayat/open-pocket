/**
 * Pocket records MPEG-2 Layer III, 16 kHz, mono. Its frames can be cut apart and their loudness estimated from the
 * frame headers alone, so long recordings are split at pauses without decoding any audio.
 */
export interface Mp3Frames {
  /** Byte offset of every frame, plus the end of the last one. */
  offsets: Uint32Array;
  /** Each frame's quantizer gain. Higher is louder; only differences within one recording mean anything. */
  gain: Uint8Array;
  secondsPerFrame: number;
}

/** A stretch of audio that can be sent on its own. */
export interface AudioPiece { start: number; end: number; offset: number; length: number }

const BITRATES = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160];
const SAMPLE_RATES = [22050, 24000, 16000];

/** Null when the file isn't in Pocket's format from start to end. */
export function readFrames(bytes: Uint8Array): Mp3Frames | null {
  const offsets: number[] = [];
  const gain: number[] = [];
  let sampleRate = 0;
  let at = 0;
  while (at + 13 <= bytes.length) {
    // Sync, MPEG-2, Layer III, mono.
    if (bytes[at] !== 0xff || (bytes[at + 1] & 0xfe) !== 0xf2 || bytes[at + 3] >> 6 !== 3) return null;
    const rate = SAMPLE_RATES[(bytes[at + 2] >> 2) & 3];
    const bitrate = BITRATES[bytes[at + 2] >> 4];
    if (!rate || !bitrate || (sampleRate && rate !== sampleRate)) return null;
    sampleRate = rate;
    // Side information follows the header and an optional checksum; the gain is its bits 30 to 37.
    const side = at + 4 + (bytes[at + 1] & 1 ? 0 : 2);
    offsets.push(at);
    gain.push(((bytes[side + 3] & 3) << 6) | (bytes[side + 4] >> 2));
    at += Math.floor((72_000 * bitrate) / rate) + ((bytes[at + 2] >> 1) & 1);
  }
  if (!offsets.length || at < bytes.length) return null;
  offsets.push(Math.min(at, bytes.length));
  return { offsets: Uint32Array.from(offsets), gain: Uint8Array.from(gain), secondsPerFrame: 576 / sampleRate };
}

/** Which frames hold speech: clearly louder than the recording's quiet parts. */
export function speechFrames({ gain }: Mp3Frames): Uint8Array {
  const counts = new Uint32Array(256);
  for (const value of gain) counts[value] += 1;
  const percentile = (share: number) => {
    let left = gain.length * share;
    for (let value = 0; value < 256; value++) { left -= counts[value]; if (left < 0) return value; }
    return 255;
  };
  const quiet = percentile(0.02);
  const loud = percentile(0.9);
  const speech = new Uint8Array(gain.length);
  // Too little difference between quiet and loud: treat everything alike rather than guess.
  if (loud - quiet < 6) return speech.fill(1);
  const threshold = quiet + (loud - quiet) * 0.35;
  for (let index = 0; index < gain.length; index++) {
    // The frames next to speech belong to it, so soft beginnings and ends of words don't count as pauses.
    if (gain[index] >= threshold) speech.fill(1, Math.max(0, index - 1), index + 2);
  }
  return speech;
}

/** Cuts a recording into pieces of at most `longest` seconds, each cut in the middle of the longest pause nearby. */
export function splitAtPauses(frames: Mp3Frames, speech: Uint8Array, longest: number): AudioPiece[] {
  const { offsets, secondsPerFrame } = frames;
  const total = speech.length;
  const limit = Math.max(1, Math.floor(longest / secondsPerFrame));
  const pieces: AudioPiece[] = [];
  let from = 0;
  while (from < total) {
    let to = Math.min(total, from + limit);
    if (to < total) {
      let best = 0;
      let run = 0;
      // Look for a pause in the second half of the piece; without one, cut at the limit.
      for (let index = from + Math.floor(limit / 2); index < from + limit; index++) {
        run = speech[index] ? 0 : run + 1;
        if (run > best) { best = run; to = index + 1 - Math.floor(run / 2); }
      }
    }
    pieces.push({ start: from * secondsPerFrame, end: to * secondsPerFrame, offset: offsets[from], length: offsets[to] - offsets[from] });
    from = to;
  }
  return pieces;
}

/** A place where one part of a text can end and the next begin. */
interface Cut {
  frame: number;
  /** Speech frames before it. */
  spoken: number;
  /** Quiet frames right before it. */
  pause: number;
}

/**
 * When each part of a text was said, for services that only return the text of a piece. Longer parts take longer to
 * say and most end at a pause, so this finds the pauses that fit all parts best together.
 */
export function spreadOverSpeech(parts: readonly string[], piece: AudioPiece, frames: Mp3Frames, speech: Uint8Array): { start: number; end: number }[] {
  const { secondsPerFrame } = frames;
  const first = Math.round(piece.start / secondsPerFrame);
  const last = Math.min(speech.length, Math.round(piece.end / secondsPerFrame));
  let total = 0;
  for (let frame = first; frame < last; frame++) total += speech[frame];
  if (!total || !parts.length) return parts.map(() => ({ start: piece.start, end: piece.end }));

  // A few letters more for every part: short answers take longer than their length suggests.
  const weights = parts.map(part => part.length + 6);
  const perLetter = total / weights.reduce((sum, weight) => sum + weight, 0);
  const expected = weights.map(weight => weight * perLetter);
  // Without enough pauses, a part can also end where its length says.
  const guesses: number[] = [];
  for (const length of expected.slice(0, -1)) guesses.push((guesses[guesses.length - 1] ?? 0) + length);

  const cuts: Cut[] = [];
  let spoken = 0;
  let pause = 0;
  let end = first;
  for (let frame = first; frame < last; frame++) {
    if (!speech[frame]) { pause += 1; continue; }
    let guessed = false;
    while (guesses.length && guesses[0] <= spoken) { guesses.shift(); guessed = true; }
    if (pause || guessed || !cuts.length) cuts.push({ frame, spoken, pause });
    spoken += 1;
    pause = 0;
    end = frame + 1;
  }
  const finish = cuts.push({ frame: end, spoken: total, pause: 0 }) - 1;
  if (finish < parts.length) return parts.map(() => ({ start: piece.start, end: piece.end }));

  let costs = new Float64Array(cuts.length).fill(Infinity);
  costs[0] = 0;
  const previous = parts.map((_, part) => {
    const next = new Float64Array(cuts.length).fill(Infinity);
    const from = new Int32Array(cuts.length);
    const tolerance = expected[part] * 0.3 + 0.35 / secondsPerFrame;
    const isLast = part === parts.length - 1;
    for (let to = isLast ? finish : 1; to < (isLast ? finish + 1 : finish); to++) {
      const reward = isLast ? 0 : 2 * Math.min(1, (cuts[to].pause * secondsPerFrame) / 0.6);
      for (let start = 0; start < to; start++) {
        const off = (cuts[to].spoken - cuts[start].spoken - expected[part]) / tolerance;
        const cost = costs[start] + off * off - reward;
        if (cost < next[to]) { next[to] = cost; from[to] = start; }
      }
    }
    costs = next;
    return from;
  });
  const chosen = [finish];
  for (let part = parts.length - 1; part >= 0; part--) chosen.unshift(previous[part][chosen[0]]);
  return parts.map((_, part) => ({ start: cuts[chosen[part]].frame * secondsPerFrame, end: cuts[chosen[part + 1]].frame * secondsPerFrame }));
}
