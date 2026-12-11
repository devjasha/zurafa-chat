const test = require('node:test');
const assert = require('node:assert');
const M = require('./chat-model');

test('chat lines', () => {
  const c = M.newChat();
  for (const v of [{ kind: 'user', id: '1', text: 'hi' }, { kind: 'tool', id: '2', tool: 'Bash' }, { kind: 'user', id: '1' }, { kind: 'result', for: '2', text: 'no', ok: false }]) M.chatLine(c, v);
  assert.equal(c.items.length, 2);
  assert.deepEqual([c.items[1].result, c.items[1].ok], ['no', false]);
});

test('turns fold their work and keep the answer', () => {
  const i = (kind, id, x) => ({ kind, id, ...x });
  const items = [i('user', '1'), i('assistant', '2'), i('tool', '3', { tool: 'Bash' }), i('tool', '4', { tool: 'Edit', edits: [{ path: 'a', old: 'x\ny\n', new: 'x\nz\nw\n' }] }), i('assistant', '5')];
  const [t] = M.turns(items, false);
  assert.equal(t.answer.id, '5');
  assert.deepEqual(M.steps(t.work).map((s) => s.length), [1, 2]);
  assert.equal(M.summary(M.steps(t.work)[1]), 'Ran 1 command · edited 1 file');
  assert.deepEqual(M.counts(items[3].edits), { added: 2, removed: 1 });
  assert.equal(M.turns(items, true)[0].answer, undefined);
  assert.deepEqual([M.duration(400), M.duration(60000), M.duration(116000)], ['1s', '1m', '1m 56s']);
});

test('a Zur tag is taken out of the message', () => {
  assert.deepEqual(M.zurTag('@web fix the login', ['web', 'api']), { zur: 'web', text: 'fix the login' });
  assert.deepEqual(M.zurTag('fix @api the login', ['web', 'api']), { zur: 'api', text: 'fix the login' });
  assert.equal(M.zurTag('@api and @web', ['web', 'api']).zur, 'api');
  assert.equal(M.zurTag('look at @web', ['web'], ['web/']), null);
  assert.equal(M.zurTag('ask @bob', ['web']), null);
  assert.equal(M.zurTag('mail me@web', ['web']), null);
});

test('a read reply adds lines, and one starting over replaces them', () => {
  const line = (id, kind = 'user') => JSON.stringify({ kind, id, text: id });
  const c = M.newChat();
  assert.deepEqual(M.read(c, { lines: [line('3'), line('4', 'assistant')], next: 60 }), []);
  assert.deepEqual(M.read(c, { lines: [line('5'), 'not json'], next: 62 }).map((i) => i.id), ['5']);
  // The host's tail ran out under it: the whole chat read so far comes again.
  assert.deepEqual(M.read(c, { lines: [line('1'), line('3'), line('5')], next: 63, over: true }), []);
  assert.deepEqual([c.items.map((i) => i.id), c.from], [['1', '3', '5'], 63]);
  // A host that doesn't page starts over with a `next` before what was read.
  M.read(c, { lines: [line('9')], next: 1 });
  assert.deepEqual(c.items.map((i) => i.id), ['9']);
});

test('older lines rebuild the chat, which reads on where it was', () => {
  const line = (id) => JSON.stringify({ kind: 'user', id, text: id });
  const c = M.newChat();
  M.read(c, { lines: [line('3')], next: 60 });
  const d = M.rebuild(c, [line('1'), line('2'), line('3')]);
  assert.deepEqual([d.items.map((i) => i.id), d.from, M.turns(d.items, false).length], [['1', '2', '3'], 60, 3]);
});
