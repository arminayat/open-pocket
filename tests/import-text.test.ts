import assert from 'node:assert/strict';
import test from 'node:test';
import { importTranscript } from '../src/lib/transcription/import-text';
import { linesOf, readableText, storeLines } from '../src/lib/transcription/lines';

test('subtitles keep their times and speakers', () => {
  const srt = '\ufeff1\r\n00:00:01,000 --> 00:00:03,500\r\nAnna: Hello <i>there</i>.\r\n\r\n2\r\n00:00:04,000 --> 00:00:06,000\r\nBen: Hi, Anna.\r\nReady?\r\n';
  const found = importTranscript(srt);
  assert.deepEqual(linesOf(found), [
    { text: 'Hello there.', start: 1, end: 3.5, speaker: 0 }, { text: 'Hi, Anna. Ready?', start: 4, end: 6, speaker: 1 }]);
  assert.deepEqual(found.speakers, ['Anna', 'Ben']);
  const vtt = 'WEBVTT\n\nNOTE made elsewhere\n\n00:01.000 --> 00:02.000 align:start\nOne two.\n\n01:00:05.5 --> 01:00:06.000\nThree.';
  assert.deepEqual(linesOf(importTranscript(vtt)).map(line => [line.text, line.start]), [['One two.', 1], ['Three.', 3605.5]]);
});

test('stamped lines, the way this app shares them, come back as they were', () => {
  const stored = storeLines([{ text: 'Hi. Ready?', start: 0, end: null, speaker: 0 }, { text: 'Yes.', start: 3725, end: null, speaker: 1 },
    { text: 'Go.', start: 3730, end: null, speaker: 0 }], ['Anna', '']);
  assert.deepEqual(importTranscript(readableText(stored, true)), stored);
  const apart = importTranscript('Speaker 1\n00:12\nHello.\nSpeaker 2\n00:15\nHi.');
  assert.deepEqual(linesOf(apart).map(line => line.start), [null, 12, 15]);
});

test('what other apps copy or save is read too', () => {
  const read = (text: string) => { const found = importTranscript(text); return [linesOf(found).map(line => [line.start, line.speaker, line.text]), found.speakers]; };
  const both = [[[5, 0, 'We walked. It was cold.'], [72, 1, 'Closed until March.']], ['Karl Weber', 'Mia']];
  // Otter, Teams and others put the name and the time above the words.
  assert.deepEqual(read('Karl Weber  0:05  \nWe walked.\nIt was cold.\n\nMia  1:12  \nClosed until March.\n'), both);
  assert.deepEqual(read('Karl Weber (00:05):\nWe walked. It was cold.\n\nMia (01:12):\nClosed until March.'), both);
  assert.deepEqual(read('**Karl Weber** [0:05]: We walked. It was cold.\n**Mia** [1:12]: Closed until March.'), both);
  assert.deepEqual(read('(0:05 - 0:09)\nKarl Weber: We walked. It was cold.\n(1:12 - 1:15)\nMia: Closed until March.'), both);
  // Whisper, and Teams' subtitles.
  assert.deepEqual(read('[00:00.000 --> 00:02.500]  We walked\n[00:02.500 --> 00:05.000]  along the river.\n[01:12.000 --> 01:13.000]  Closed.'),
    [[[0, null, 'We walked along the river.'], [72, null, 'Closed.']], undefined]);
  assert.deepEqual(read('WEBVTT\n\n00:00:05.000 --> 00:00:07.000\n<v Weber, Karl>We walked.</v>\n\n00:01:12.000 --> 00:01:13.000\n<v Mia>Closed.</v>'),
    [[[5, 0, 'We walked.'], [72, 1, 'Closed.']], ['Weber Karl', 'Mia']]);
});

test('very many names before a colon are headings, and the times beside them stay', () => {
  const numbered = (count: number) => importTranscript(Array.from({ length: count }, (_, index) =>
    `[0:${String(index % 60).padStart(2, '0')}] Question ${index + 1}: Why?`).join('\n'));
  assert.equal(numbered(40).speakers!.length, 40);
  const many = numbered(41);
  assert.equal(many.speakers, undefined);
  assert.deepEqual(linesOf(many)[40], { text: 'Question 41: Why?', start: 40, end: null, speaker: null });
});

test('plain text stays plain: a colon or a number at the start is not a name or a time', () => {
  assert.deepEqual(importTranscript('The plan: ship it.\n\nThen rest.'), { text: 'The plan: ship it.\nThen rest.' });
  assert.deepEqual(importTranscript('Anna: Hi.\nBen: Hello.\nHow are you?'), {
    text: 'Hi.\nHello.\nHow are you?', marks: [-1, -1, 0, -1, -1, 1, -1, -1, 1], speakers: ['Anna', 'Ben'] });
  assert.equal(importTranscript('We met at 12:30 today.\nIt was 10:15 before.').marks, undefined);
  assert.deepEqual(importTranscript('Breakfast 10:00\nLunch 12:30\nDinner (19:00)'), { text: 'Breakfast 10:00\nLunch 12:30\nDinner (19:00)' });
  assert.deepEqual(importTranscript('We met at 12:30\nand walked. Then we ate, and it was good.'), { text: 'We met at 12:30\nand walked. Then we ate, and it was good.' });
  assert.deepEqual(importTranscript('  \n'), { text: '' });
});
