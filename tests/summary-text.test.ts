import assert from 'node:assert/strict';
import test from 'node:test';
import { BUILT_IN_STYLES, DEFAULT_STYLES, parseStyles, styleById, styleInstructions } from '../src/lib/ai/styles';
import { plainSummary, splitTodos } from '../src/lib/ai/todos';

test('plain text drops headings and emphasis, and nothing else', () => {
  assert.equal(plainSummary('It moves to **20 January**.\n\n## Decisions\n- Ship 2 * 3 boxes, _not_ more\n'), 'It moves to 20 January.\n\nDecisions\n- Ship 2 * 3 boxes, _not_ more');
});

test('to-dos are read from the end of a summary, with their dates', () => {
  const { body, todos } = splitTodos('The team planned the week.\n\n## Beta\n- It ships on Friday\n\nTo-dos:\n- Send Katrin the contract [2026-10-30]\n- Book the room');
  assert.equal(body, 'The team planned the week.\n\n## Beta\n- It ships on Friday');
  assert.deepEqual(todos, [{ text: 'Send Katrin the contract', due: '2026-10-30' }, { text: 'Book the room', due: null }]);
});

test('older summaries, checkboxes and headings in other forms work too', () => {
  assert.deepEqual(splitTodos('Gist.\n- Ship the beta\nAction items:\n- Anna writes notes'), {
    body: 'Gist.\n- Ship the beta', todos: [{ text: 'Anna writes notes', due: null }] });
  assert.deepEqual(splitTodos('Gist.\n\n## To-dos\n\n- [ ] Call the bank [2026-10-30].\n* [x] Pay').todos,
    [{ text: 'Call the bank', due: '2026-10-30' }, { text: 'Pay', due: null }]);
  assert.deepEqual(splitTodos('Gist.\nTodos:\n- Call\n\nMore text after it.'), { body: 'Gist.\n\nMore text after it.'.replace('\n\n', '\n'), todos: [{ text: 'Call', due: null }] });
});

test('a summary without to-dos, or with an impossible date, stays readable', () => {
  assert.deepEqual(splitTodos('Only text.'), { body: 'Only text.', todos: [] });
  assert.deepEqual(splitTodos('Text.\n\nTo-dos:\nNone.'), { body: 'Text.\n\nTo-dos:\nNone.', todos: [] });
  assert.deepEqual(splitTodos('Text.\n\nTo-dos:\n- Pay [2026-02-31]').todos, [{ text: 'Pay', due: null }]);
});

test('the standard style asks for more the longer a recording is', () => {
  const [standard, detailed] = BUILT_IN_STYLES;
  const asked = [20, 800, 4000, 20_000].map(words => styleInstructions(standard, 'word '.repeat(words)));
  assert.equal(new Set(asked).size, 4);
  assert.match(asked[3], /Cover the whole recording/);
  assert.equal(styleInstructions(detailed, 'word'), detailed.instructions);
});

test('damaged or unknown styles never stop summaries', () => {
  assert.deepEqual(parseStyles(null), DEFAULT_STYLES);
  const own = { id: 'own-1', name: 'Lecture', instructions: 'Explain every term.' };
  assert.deepEqual(parseStyles({ selected: 'own-1', own: [own, { id: 'standard', name: 'X', instructions: 'Y' }, { ...own, id: 'own-2', name: ' ' }, 3] }),
    { selected: 'own-1', own: [own] });
  assert.equal(parseStyles({ selected: 'gone', own: [] }).selected, 'standard');
  assert.equal(styleById({ selected: 'standard', own: [own] }, 'own-9').id, 'standard');
});
