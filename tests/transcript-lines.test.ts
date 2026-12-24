import assert from 'node:assert/strict';
import test from 'node:test';
import { applyCorrections, changedWord, countWord, replaceWord } from '../src/lib/transcription/corrections';
import {
  clock, editLine, firstUnnamed, groupWords, isUnchanged, knownSpeakers, lineAt, linesOf, MAX_SPEAKERS, readableText, renameSpeaker, splitText, storeLines, validMarks,
} from '../src/lib/transcription/lines';
import { lineDetails } from '../src/lib/transcription/state';

const say = (text: string, start: number, speaker: number | null = null, pace = 0.3) =>
  text.split(' ').map((word, index) => ({ text: word, start: start + index * pace, end: start + index * pace + pace * 0.9, speaker }));

test('words become lines per speaker, after pauses and at sentence ends', () => {
  const lines = groupWords([
    ...say('So the main thing is the launch date.', 1, 0),
    ...say('January works.', 4, 1),
    ...say('Good.', 9, 1),
  ]);
  assert.deepEqual(lines.map(line => [line.text, line.speaker]), [
    ['So the main thing is the launch date.', 0], ['January works.', 1], ['Good.', 1]]);
  assert.equal(lines[0].start, 1);
  assert.ok(Math.abs(lines[1].end! - 4.57) < 0.001);
  // No sentence end for a long time: the line is still cut before it gets unreadable.
  const endless = groupWords(say('word '.repeat(200).trim(), 0));
  assert.ok(endless.length > 2 && endless.every(line => line.text.length <= 300));
  assert.equal(endless.map(line => line.text).join(' '), 'word '.repeat(200).trim());
});

test('spacing follows the provider and the script', () => {
  assert.equal(groupWords([{ text: 'Hello,' }, { text: ' ' }, { text: 'world.' }])[0].text, 'Hello, world.');
  assert.equal(groupWords([{ text: ' And' }, { text: ' so on.' }])[0].text, 'And so on.');
  assert.equal(groupWords([{ text: '今日' }, { text: 'は' }, { text: '晴れ。' }])[0].text, '今日は晴れ。');
  assert.equal(groupWords([{ text: '안녕' }, { text: '하세요' }])[0].text, '안녕 하세요');
});

test('lines survive storage, and untimed text is split for reading', () => {
  const lines = groupWords([...say('First line here.', 0.5, 0), ...say('Second one.', 4, 1)]);
  const stored = storeLines(lines, ['Anna', '']);
  assert.equal(stored.text, 'First line here.\nSecond one.');
  assert.deepEqual(stored.speakers, ['Anna', '']);
  assert.ok(validMarks(stored.text, stored.marks, 2));
  assert.equal(validMarks(`${stored.text}\nExtra`, stored.marks, 2), false);
  assert.equal(validMarks(stored.text, stored.marks, 1), false, 'a speaker without a name entry is invalid');
  assert.deepEqual(linesOf(stored).map(line => line.speaker), [0, 1]);
  assert.equal(linesOf(stored)[1].start, 4);
  assert.deepEqual(storeLines(splitText('One.\n\nTwo.')), { text: 'One.\nTwo.' });
  const paragraph = 'This is a sentence that says something useful about the plan. '.repeat(12);
  assert.ok(linesOf({ text: paragraph }).length > 3);
  assert.equal(linesOf({ text: paragraph }).map(line => line.text).join(' '), paragraph.trim());
});

test('naming two speakers alike makes them one, and unused speakers go away', () => {
  const lines = [0, 1, 2, 1].map((speaker, index) => ({ text: `Line ${index}.`, start: index, end: index + 1, speaker }));
  const merged = storeLines(lines, ['Anna', 'Ben', 'Anna']);
  assert.deepEqual(merged.speakers, ['Anna', 'Ben']);
  assert.deepEqual(linesOf(merged).map(line => line.speaker), [0, 1, 0, 1]);
  // Two unnamed speakers stay apart.
  assert.deepEqual(storeLines(lines, ['', '', '']).speakers, ['', '', '']);
  assert.deepEqual(storeLines(lines.filter(line => line.speaker !== 0), ['Anna', 'Ben', '']).speakers, ['Ben', '']);
});

test('readable text names each turn', () => {
  const stored = storeLines([
    { text: 'Hi.', start: 0, end: 1, speaker: 0 }, { text: 'Ready?', start: 1, end: 2, speaker: 0 },
    { text: 'Yes.', start: 3725, end: 3726, speaker: 1 }], ['Anna', '']);
  assert.equal(readableText(stored), 'Anna: Hi. Ready?\nSpeaker 2: Yes.');
  assert.equal(readableText(stored, true), '[0:00] Anna: Hi. Ready?\n[1:02:05] Speaker 2: Yes.');
  assert.equal(readableText({ text: 'One.\nTwo.' }, true), 'One.\nTwo.');
  assert.equal(clock(59.9), '0:59');
});

test('a corrected word changes whole words only and keeps sentence capitals', () => {
  assert.deepEqual(replaceWord('Katrin met KATRIN’s team in Katrineholm. katrin!', 'Katrin', 'Kathrin'),
    { text: 'Kathrin met Kathrin’s team in Katrineholm. Kathrin!', count: 3 });
  assert.deepEqual(replaceWord('Teh plan. teh end', 'teh', 'the'), { text: 'The plan. the end', count: 2 });
  assert.equal(replaceWord('über Über', 'über', 'über').count, 0, 'already right');
  assert.deepEqual(replaceWord('東京都で会う', '東京', '大阪'), { text: '大阪都で会う', count: 1 });
  assert.equal(replaceWord('nothing', '  ', 'x').count, 0);
  assert.deepEqual(replaceWord('İstanbul’da Jon ile, jon!', 'Jon', 'Can'), { text: 'İstanbul’da Can ile, Can!', count: 2 });
  assert.deepEqual(replaceWord('Jon👍 本当？Jon？', 'Jon', 'John'), { text: 'John👍 本当？John？', count: 2 });
  assert.deepEqual(countWord([['a', 'Katrin met Katrin.'], ['a', 'Call with Katrin'], ['b', 'Katrineholm']], { wrong: 'Katrin', right: 'Kathrin' }), { recordings: 1, times: 3 });
  // The right words may contain the wrong one, or stand beside it already.
  assert.deepEqual(replaceWord('Anna Berg met Anna and anna berg.', 'Anna', 'Anna Berg'), { text: 'Anna Berg met Anna Berg and Anna Berg.', count: 2 });
  assert.equal(replaceWord('Anna Berg met Anna Berg.', 'Berg', 'Anna Berg').count, 0);
  assert.equal(replaceWord('Jon Smith, Jon and JON SMITHSON', 'Jon', 'John Smith').text, 'John Smith, John Smith and John Smith SMITHSON');
  assert.equal(replaceWord('Jonn said', 'Jonn', 'Jon S').text, 'Jon S said');
  assert.equal(replaceWord('Anna-Lena, Anna', 'Anna', 'Anna-Lena').text, 'Anna-Lena, Anna-Lena');
  assert.equal(replaceWord('Anna Bergh Olsen', 'Bergh', 'Anna Berg Olsen').text, 'Anna Berg Olsen');
  assert.equal(replaceWord('一 X 一', 'X', '一 一').text, '一 一 一');
  assert.equal(replaceWord('東京都と東京', '東京', '東京都').text, '東京都と東京都');
  assert.equal(replaceWord('open pocket', 'open pocket', 'Open Pocket').text, 'Open Pocket', 'only capitals change');
  assert.equal(applyCorrections('Open pocked and pocked', [{ wrong: 'pocked', right: 'Pocket' }]), 'Open Pocket and Pocket');
});

test('a corrected word is found in any script, but never taken out of a longer one or away from its marks', () => {
  // Each script has its own punctuation: danda, Arabic comma and question mark, maqaf, the Greek question mark.
  assert.deepEqual(replaceWord('राम। राम, रामायण', 'राम', 'श्याम'), { text: 'श्याम। श्याम, रामायण', count: 2 });
  assert.deepEqual(replaceWord('أحمد، أحمد؟ أحمدي', 'أحمد', 'محمد'), { text: 'محمد، محمد؟ أحمدي', count: 2 });
  assert.deepEqual(replaceWord('דן־לוי דן. דנה', 'דן', 'רן'), { text: 'רן־לוי רן. דנה', count: 2 });
  assert.deepEqual(replaceWord('Νίκος; ΝΊΚΟΣ.Ναι· Νίκοσα', 'Νίκος', 'Πέτρος'), { text: 'Πέτρος; Πέτρος.Ναι· Νίκοσα', count: 2 });
  // Without the vowel after it, or the part behind a joiner, it is another word.
  assert.equal(replaceWord('कि', 'क', 'ख').count, 0);
  assert.equal(replaceWord('می‌خواهم', 'می', 'نمی').count, 0);
  // Thai has no spaces between words, so only its marks tell where a letter ends.
  assert.deepEqual(replaceWord('กาไปกินกาแฟ', 'กา', 'ปู'), { text: 'ปูไปกินปูแฟ', count: 2 });
  assert.equal(replaceWord('ก็กิน', 'ก', 'ข').count, 0);
  assert.equal(replaceWord('Hawaiʻi', 'Hawai', 'Maui').count, 0);
  assert.equal(replaceWord('⚠️Jon', 'Jon', 'John').text, '⚠️John');
  // Only the letter itself: “ß” is neither “ss” nor “s”.
  assert.deepEqual(replaceWord('Straus, Strauss, Strauß', 'Strauß', 'Kraus'), { text: 'Straus, Strauss, Kraus', count: 1 });
});

test('an edit that swaps one word or name is recognised', () => {
  assert.deepEqual(changedWord('We met Katrin, today.', 'We met Kathrin, today.'), { wrong: 'Katrin', right: 'Kathrin' });
  assert.deepEqual(changedWord('Ask yan sen about it', 'Ask Jensen about it'), { wrong: 'yan sen', right: 'Jensen' });
  assert.equal(changedWord('One two three', 'One two three four'), null);
  assert.equal(changedWord('It is fine', 'It was fine'), null, 'short words are left alone');
  assert.equal(changedWord('hello there', 'Hello there'), null);
  assert.equal(changedWord('a b c d e f', 'z y x w v u'), null);
});

const talk = () => storeLines([
  { text: 'Hi.', start: 0, end: 1, speaker: 0 }, { text: 'Hello.', start: 1.5, end: 2, speaker: 1 }, { text: 'Bye.', start: 4, end: 5, speaker: 0 }], []);

test('one line can be corrected, given to someone else or removed', () => {
  const edited = editLine(talk(), 1, ' Hello\nthere. ');
  assert.equal(edited.text, 'Hi.\nHello there.\nBye.');
  assert.deepEqual(edited.marks, talk().marks);
  assert.deepEqual(linesOf(editLine(talk(), 2, 'Bye.', 1)).map(line => line.speaker), [0, 1, 1]);
  const named = editLine(talk(), 2, 'Bye.', ' Anna ');
  assert.deepEqual(named.speakers, ['', '', 'Anna']);
  assert.deepEqual(linesOf(named).map(line => line.speaker), [0, 1, 2]);
  assert.equal(editLine(talk(), 1, '  ').text, 'Hi.\nBye.');
  assert.deepEqual(editLine(talk(), 9, 'x'), talk());
  // Text from another app has no times; editing keeps it that way, and a speaker can still be added.
  assert.deepEqual(editLine({ text: 'One.\nTwo.' }, 0, 'Once.'), { text: 'Once.\nTwo.' });
  assert.deepEqual(editLine({ text: 'One.\nTwo.' }, 1, 'Two.', 'Ben'), { text: 'One.\nTwo.', marks: [-1, -1, -1, -1, -1, 0], speakers: ['Ben'] });
});

test('an edit fits a transcript that was replaced meanwhile only where the line and the speakers are the same', () => {
  const lines = [{ text: 'Hi.', start: 0, end: 1, speaker: 0 }, { text: 'Yes.', start: 2, end: 3, speaker: 1 }, { text: 'Go.', start: 4, end: 5, speaker: 0 }];
  const opened = storeLines(lines, ['Anna', '']);
  assert.ok(isUnchanged(opened, { ...opened }, 1));
  // Corrected somewhere else in the transcript.
  assert.ok(isUnchanged(opened, editLine(opened, 0, 'Hello.'), 1));
  assert.ok(!isUnchanged(opened, editLine(opened, 1, 'Yeah.'), 1));
  assert.ok(!isUnchanged(opened, editLine(opened, 0, ''), 1), 'the line moved up');
  assert.ok(!isUnchanged(opened, renameSpeaker(opened, 1, 'Ben'), 0), 'the numbers may mean other people now');
  assert.ok(!isUnchanged(opened, { text: 'Hi.' }, 1), 'the line is gone');
});

test('with more speakers than a transcript can hold, the rest are unknown and everything else is kept', () => {
  const crowd = storeLines(Array.from({ length: MAX_SPEAKERS + 3 }, (_, index) => ({ text: `Line ${index}.`, start: index, end: index + 1, speaker: index })),
    Array.from({ length: MAX_SPEAKERS + 3 }, (_, index) => index % 2 ? '' : `Person ${index}`));
  assert.equal(crowd.speakers!.length, MAX_SPEAKERS);
  assert.deepEqual(linesOf(crowd).slice(-4).map(line => [line.start, line.speaker]), [[39, 39], [40, null], [41, null], [42, null]]);
  assert.deepEqual(lineDetails(crowd.text, crowd.marks, crowd.speakers), { marks: crowd.marks, speakers: crowd.speakers }, 'readable at the next start');
});

test('a speaker is named once for the whole transcript, and two with one name are one person', () => {
  const named = renameSpeaker(talk(), 1, 'Anna');
  assert.equal(readableText(named), 'Speaker 1: Hi.\nAnna: Hello.\nSpeaker 1: Bye.');
  const merged = renameSpeaker(named, 0, 'Anna');
  assert.deepEqual(merged.speakers, ['Anna']);
  assert.equal(readableText(merged), 'Anna: Hi. Hello. Bye.');
  assert.equal(readableText(renameSpeaker(named, 1, '')), 'Speaker 1: Hi.\nSpeaker 2: Hello.\nSpeaker 1: Bye.');
  assert.deepEqual(knownSpeakers([named, { speakers: ['Ben', 'Anna'] }, { speakers: ['', 'Cleo'] }, {}]), ['Anna', 'Ben', 'Cleo']);
});

test('who somebody is, is asked where a speaker without a name speaks first', () => {
  const ask = (transcript: ReturnType<typeof talk>) => [...firstUnnamed(linesOf(transcript), transcript.speakers)];
  assert.deepEqual(ask(talk()), [0, 1]);
  assert.deepEqual(ask(renameSpeaker(talk(), 0, 'Anna')), [1]);
  assert.deepEqual(ask(renameSpeaker(renameSpeaker(talk(), 0, 'Anna'), 1, 'Ben')), []);
  assert.deepEqual([...firstUnnamed(splitText('Nobody is known here.'), undefined)], []);
});

test('the line being spoken is the last one that started', () => {
  const lines = linesOf(talk());
  assert.deepEqual([0, 1.2, 1.5, 3, 60].map(seconds => lineAt(lines, seconds)), [0, 0, 1, 1, 2]);
  assert.equal(lineAt(linesOf({ text: 'One.' }), 5), -1);
});
