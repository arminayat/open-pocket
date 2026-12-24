import assert from 'node:assert/strict';
import test from 'node:test';
import { createSearch, excerpt, fold, type Searchable } from '../src/lib/search';

const items: Searchable[] = [
  { id: 'c', transcript: 'Hello.\nThe budget for the café is fine.\nBye.' },
  { id: 'b', title: 'Budget review', summary: 'Numbers for next year.', speakers: 'Katrin' },
  { id: 'a', title: 'Walk', notes: 'Ask Katrin about the café' },
];
const ids = (query: string) => createSearch()(items, query).map(hit => `${hit.id}:${hit.place}`);

test('titles come before transcripts, whatever the capitals and accents', () => {
  assert.deepEqual(ids('budget'), ['b:title', 'c:transcript']);
  assert.deepEqual(ids('CAFE'), ['a:notes', 'c:transcript']);
  assert.deepEqual(ids('katrin'), ['b:speakers', 'a:notes']);
  assert.equal(fold('ÜBER Straße Élan'), 'uber strasse elan');
});

test('every word has to be in the recording, not all in one place', () => {
  assert.deepEqual(ids('budget café'), ['c:transcript']);
  assert.deepEqual(ids('budget katrin'), ['b:title']);
  assert.deepEqual(ids('budget piano'), []);
  assert.deepEqual(ids('  '), []);
});

test('a changed text is searched again', () => {
  const search = createSearch();
  assert.equal(search([{ id: 'a', title: 'Old' }], 'old').length, 1);
  assert.equal(search([{ id: 'a', title: 'New' }], 'old').length, 0);
  assert.equal(search([{ id: 'a', title: 'New' }], 'new').length, 1);
});

test('the excerpt shows the line with the most words and marks the right letters', () => {
  assert.deepEqual(excerpt(items[0].transcript!, 'cafe'), { before: 'The budget for the ', match: 'café', after: ' is fine.', line: 1 });
  assert.equal(excerpt('One café.\nThe budget for the café.', 'budget cafe')!.line, 1);
  assert.deepEqual(excerpt('## Beta\n- It ships', 'ships'), { before: 'It ', match: 'ships', after: '', line: 1 });
  const long = excerpt(`${'word '.repeat(40)}needle ${'more '.repeat(60)}`, 'needle')!;
  assert.ok(long.before.startsWith('…word') && long.before.length < 45 && long.after.length === 120);
  assert.equal(excerpt('Die Straße ist lang', 'strasse')!.match, 'Straße');
  assert.equal(excerpt('nothing', 'else'), null);
});
