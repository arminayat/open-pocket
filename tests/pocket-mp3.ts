const FRAME_BYTES = 144;
export const FRAME_SECONDS = 576 / 16_000;

/** Synthetic audio in the Pocket's format: one number per 36 ms frame, about 200 for speech and 150 for silence. */
export function pocketMp3(gains: readonly number[]): Uint8Array {
  const bytes = new Uint8Array(gains.length * FRAME_BYTES);
  gains.forEach((gain, index) => {
    const at = index * FRAME_BYTES;
    bytes.set([0xff, 0xf3, 0x48, 0xc4], at);
    bytes[at + 7] = gain >> 6;
    bytes[at + 8] = (gain & 0x3f) << 2;
  });
  return bytes;
}

/** `[true, 10]` is ten seconds of speech, `[false, 2]` two seconds of silence. */
export function spokenMp3(parts: readonly (readonly [speech: boolean, seconds: number])[]): Uint8Array {
  return pocketMp3(parts.flatMap(([speech, seconds]) =>
    Array.from({ length: Math.round(seconds / FRAME_SECONDS) }, (_, index) => (speech ? 200 : 150) + (index % 3))));
}
