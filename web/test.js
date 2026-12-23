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

test('a stopped turn stays live until its answer is read or 2 s pass', () => {
  const i = (kind, id, x) => ({ kind, id, ...x }), items = [i('user', '1'), i('tool', '2', { tool: 'Bash' })], ended = 1000;
  assert.equal(M.liveForChat(items, false, ended, ended + 1900), true);
  assert.equal(M.liveForChat(items, false, ended, ended + 2000), false); // Esc, an error, "1 shell still running": lets go
  assert.equal(M.liveForChat(items, false, undefined), false);
  assert.equal(M.liveForChat(items, true, undefined), true);
  items.push(i('assistant', '3', { text: 'Built.' }));
  assert.equal(M.liveForChat(items, false, ended, ended + 100), false);
  assert.equal(M.turns(items, false)[0].answer.id, '3');
  // Two identical replies both show: one as a step, one as the answer.
  items.push(i('assistant', '4', { text: 'Built.' }));
  const [t] = M.turns(items, false);
  assert.deepEqual([t.work.at(-1).id, t.answer.id], ['3', '4']);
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

test('user notes', () => {
  const pasted = (inner) => `\n\n<pasted_content id="5d38">\n${inner}\n</pasted_content id="5d38">`;
  const zurafa = (from, body) => `<zurafa from="${from}">${body}</zurafa>`;
  const note = (from, text) => ({ kind: 'note', from, text }), user = (text, images = []) => ({ kind: 'user', text, images });
  assert.deepEqual(M.userNotes(pasted(zurafa('captain giratina', 'Reviewed it.\nTwo steps were out of order.'))), [note('giratina', 'Reviewed it.\nTwo steps were out of order.')]);
  assert.deepEqual(M.userNotes(pasted(zurafa('t30 zur: ampharos', 'finished its turn'))), [note('ampharos', 'finished its turn')]);
  assert.deepEqual(M.userNotes(pasted(zurafa('t45 fix-paste', '48 tests pass'))), [note('fix-paste', '48 tests pass')]);
  // A note with no paste wrapper.
  assert.deepEqual(M.userNotes(`${zurafa('captain reshiram', 'Done.')}\n`), [note('reshiram', 'Done.')]);
  // Several notes: back to back, in one paste, and between typed words.
  const two = [note('fix-paste', 'tests pass'), note('giratina', 'ship it')];
  assert.deepEqual(M.userNotes(pasted(zurafa('t45 fix-paste', 'tests pass')) + pasted(zurafa('captain giratina', 'ship it'))), two);
  assert.deepEqual(M.userNotes(pasted(zurafa('t45 fix-paste', 'tests pass') + zurafa('captain giratina', 'ship it'))), two);
  assert.deepEqual(M.userNotes(`look at this\n${pasted(zurafa('t45 fix-paste', 'tests pass'))}\nand this`), [user('look at this'), note('fix-paste', 'tests pass'), user('and this')]);
  // A plain message, a pasted one, one with a tag that is no whole element, and an empty one.
  assert.deepEqual(M.userNotes('  fix the <b>login</b>\n'), [user('fix the <b>login</b>')]);
  assert.deepEqual(M.userNotes(pasted('long paste')), [user('long paste')]);
  assert.deepEqual(M.userNotes('why does `<zurafa from="x">` show?'), [user('why does `<zurafa from="x">` show?')]);
  assert.deepEqual(M.userNotes(' \n'), []);
  // A screenshot pasted into the composer.
  const path = '/var/folders/tk/31t/T/zurafa-paste-74149891-44FD.png';
  assert.deepEqual(M.userNotes(`@${path}\nThe dashboard doesn't look good.`), [user("The dashboard doesn't look good.", [path])]);
  assert.deepEqual(M.userNotes('see @/tmp/zurafa-paste-1.txt'), [user('see @/tmp/zurafa-paste-1.txt')]);
  // The iPhone's older form: the paths ahead of the text, on its first line.
  const second = '/var/folders/tk/31t/T/zurafa-paste-1797929543616962000.png', win = 'C:\\Users\\me\\AppData\\Local\\Temp\\zurafa-paste-2-shot.jpg';
  assert.deepEqual(M.userNotes(`@${path} @${second} Ich würde gerne das Design bearbeiten.\nZweite Zeile`), [user('Ich würde gerne das Design bearbeiten.\nZweite Zeile', [path, second])]);
  assert.deepEqual(M.userNotes(`@${win} look`), [user('look', [win])]);
  assert.deepEqual(M.userNotes(`@${path}`), [user('', [path])]);
  assert.deepEqual(M.userNotes(`look @${path}`), [user(`look @${path}`)], 'only leading tokens');
  assert.deepEqual(M.userNotes('@src/zurafa-paste-1.png fix it'), [user('@src/zurafa-paste-1.png fix it')], 'an absolute path only');
  assert.deepEqual(M.userNotes(`@${path}x.txt hi`), [user(`@${path}x.txt hi`)], 'a png or jpeg only');
  // A compaction's summary, whole.
  const text = 'This session is being continued from a previous conversation that ran out of context. Summary: <zurafa from="x">a</zurafa>';
  assert.deepEqual(M.userNotes(`\n${text}`), [{ kind: 'summary', text }]);
  assert.deepEqual(M.turns([{ kind: 'user', id: '1', text: zurafa('t45 fix-paste', 'hi') }], false)[0].notes.map((n) => n.kind), ['note']);
});

test('status notes are one line; notes with words are bubbles', () => {
  assert.deepEqual(M.noteStatus('finished its turn; see zurafa read t7'), { kind: 'finished', verb: 'finished its turn', detail: '', pane: 't7' });
  assert.deepEqual(M.noteStatus('finished its turn: I closed the Mac gap; see zurafa read t39'), { kind: 'finished', verb: 'finished its turn', detail: 'I closed the Mac gap', pane: 't39' });
  assert.deepEqual(M.noteStatus('finished its turn'), { kind: 'finished', verb: 'finished its turn', detail: '', pane: null });
  assert.deepEqual(M.noteStatus('is blocked (permission); see zurafa read t2'), { kind: 'blocked', verb: 'needs approval', detail: '', pane: 't2' });
  assert.deepEqual(M.noteStatus('is blocked (question); see zurafa read t2'), { kind: 'blocked', verb: 'is waiting for you', detail: '', pane: 't2' });
  assert.deepEqual(M.noteStatus('is waiting on a dialog on its device'), { kind: 'blocked', verb: 'is waiting on a dialog', detail: '', pane: null });
  assert.deepEqual(M.noteStatus('hit an error: disk full; see zurafa read t3'), { kind: 'error', verb: 'hit an error', detail: 'disk full', pane: 't3' });
  assert.deepEqual(M.noteStatus('exited (exit 3); see zurafa read t2'), { kind: 'exited', verb: 'exited (exit 3)', detail: '', pane: 't2' });
  for (const words of ['Verdict: OK once 3 musts are fixed.', 'finished its turnaround', 'request #4 (approval) for the user: ship?', '48 tests pass']) assert.equal(M.noteStatus(words), null, words);
});

test('approval keys answer only on a card Ctrl+Shift+Y armed, and Enter never approves', () => {
  const labels = ['Yes', 'Yes, and don’t ask again for npm test', 'No'], k = (key, x = {}) => M.approvalKey({ key, ...x }, x.armed ?? true, x.labels || labels);
  assert.equal(k('2'), 2);
  assert.equal(k('Escape'), 'no');
  assert.equal(k('2', { armed: false }), null, 'not armed: a digit is text');
  assert.equal(k('Escape', { armed: false }), null);
  assert.equal(k('Enter', { ctrlKey: true, armed: false }), null);
  assert.equal(k('4'), null);
  assert.equal(k('2', { altKey: true }), null);
  assert.equal(k('2', { ctrlKey: true }), null);
  assert.equal(k('Enter'), null, 'plain Enter');
  assert.equal(k('Enter', { ctrlKey: true }), 1);
  assert.equal(k('Enter', { metaKey: true, labels: ['Yes, and use auto mode', 'No'] }), null);
  assert.equal(k('Enter', { ctrlKey: true, labels: ['Yes, always allow', 'No'] }), null);
  assert.equal(k('2', { labels: [] }), null, 'no menu yet');
});

test('auto mode takes a second press within 4 s', () => {
  const labels = ['Yes, and use auto mode', 'No'];
  const a = M.pressOption(null, 1, labels, 0);
  assert.deepEqual(a, { armed: { n: 1, until: 4000 } });
  assert.deepEqual(M.pressOption(a.armed, 1, labels, 1000), { answer: 1 });
  assert.ok(M.pressOption(a.armed, 1, labels, 5000).armed, 'too late');
  assert.deepEqual(M.pressOption(a.armed, 2, labels, 1000), { answer: 2 });
});

test('attachments: at most 10 files a message, each sent as @path before the text', () => {
  const f = (n) => ({ path: `/tmp/zurafa-paste-${n}.png`, name: `${n}.png`, size: 2048 });
  let items = M.attachAdd([], [f(1), { name: 'big.mov', error: 'big.mov is over 11 MB, too large to attach' }]);
  assert.equal(items.length, 2);
  items = M.attachAdd(items, Array.from({ length: 10 }, (_, i) => f(i + 2)));
  assert.deepEqual(items.filter((i) => i.path).length, 10);
  assert.equal(items.at(-1).error, '11.png: at most 10 files in a message');
  assert.equal(M.attachText([f(1), { error: 'x' }, f(2)], ' look '), '@/tmp/zurafa-paste-1.png @/tmp/zurafa-paste-2.png look');
  assert.equal(M.attachText([f(1)], '  '), '@/tmp/zurafa-paste-1.png', 'attachments alone can be sent');
  assert.equal(M.attachText([{ error: 'x' }], ''), '');
  assert.deepEqual([M.fileSize(100), M.fileSize(2.1 * 1024 * 1024)], ['1 KB', '2.1 MB']);
});

// Just enough of a DOM for markdown(): elements with children, text, style and attributes.
class Fake {
  constructor(tag) { Object.assign(this, { tagName: tag.toUpperCase(), className: '', kids: [], style: {}, dataset: {} }); }
  append(...k) { this.kids.push(...k); }
  get lastChild() { return this.kids.at(-1); }
  set textContent(t) { this.kids = [String(t)]; }
  get textContent() { return this.kids.map((k) => (typeof k === 'string' ? k : k.textContent)).join(''); }
  all(tag) { return this.kids.flatMap((k) => (typeof k === 'string' ? [] : [...(k.tagName === tag ? [k] : []), ...k.all(tag)])); }
  get children() { return this.kids.filter((k) => typeof k !== 'string'); }
  get classList() { return { add: (c) => { this.className = `${this.className} ${c}`.trim(); } }; }
}
let reduceMotion = false;
globalThis.matchMedia = () => ({ matches: reduceMotion });
globalThis.document = { createElement: (tag) => new Fake(tag) };
globalThis.ChatModel = M;
require('./chat.js');
const md = (text) => globalThis.ZurafaChat.markdown(text);

test('markdown tables: aligned columns, escaped pipes, Mac rules for where a table is', () => {
  const t = md('| a | b | c |\n|:--|:-:|--:|\n| x \\| y | 2 | 3 | extra |\n| 4 | 5 | 6 |\nafter | text');
  assert.deepEqual(t.all('TH').map((h) => [h.textContent, h.style.textAlign]), [['a', 'left'], ['b', 'center'], ['c', 'right']]);
  assert.deepEqual(t.all('TR')[1].all('TD').map((d) => d.textContent), ['x | y', '2', '3'], 'extra cells dropped');
  assert.equal(t.all('TR').length, 3);
  assert.equal(t.all('P')[0].textContent, 'after | text', 'the table ends at a line without a leading |');
  const r = md('use a | b here\n---');
  assert.deepEqual([r.all('TABLE').length, r.all('P').length, r.all('HR').length], [0, 1, 1]);
  assert.equal(md('| a |\n---\n| b |').all('TABLE').length, 0, 'the separator needs a |');
  const big = md(`| n |\n|---|\n${'| 1 |\n'.repeat(620)}`);
  assert.equal(big.all('TR').length, 501);
  assert.equal(big.all('P')[0].textContent, '… 120 more rows');
});

test('markdown lists, inline styles and links', () => {
  const l = md('1. one\n2. two\n   - sub\n3. three');
  assert.deepEqual([l.all('OL').length, l.all('OL')[0].kids.length, l.all('OL')[0].kids[1].all('UL').length], [1, 3, 1], 'three after the nested list is the third item');
  assert.equal(md('Then:\n\n3. three').all('OL')[0].start, 3, 'a list keeps its first number');
  assert.equal(md('- [x] done\n- [ ] not').all('SPAN').map((s) => s.className).join(), 'box on,box');
  assert.equal(md('~~x~~').all('S').length, 1);
  assert.equal(md('*x*').all('I').length, 1);
  assert.equal(md('a*b*c').all('I').length, 0);
  assert.equal(md('```js\nlet a\n```').all('PRE')[0].dataset.lang, 'js');
  assert.equal(md('# Big').all('H3')[0].className, 'h1');
  const a = md('see https://x.org/a. and [doc](https://y.org)').all('A');
  assert.deepEqual(a.map((e) => e.title), ['https://x.org/a', 'https://y.org']);
  const x = md('<img src=x onerror=alert(1)> [x](javascript:alert(1))');
  assert.deepEqual([x.all('IMG').length, x.all('A').length], [0, 0]);
  assert.equal(x.textContent, '<img src=x onerror=alert(1)> [x](javascript:alert(1))');
});

test('markdown: long lines render fast', () => {
  for (const s of ['['.repeat(20000), ' '.repeat(20000), '['.repeat(3999), `| a |\n${' '.repeat(50000)}|`, `| a |\n|${' '.repeat(3990)}`, '*a'.repeat(1999), `- ${'['.repeat(3990)}`]) {
    const t0 = performance.now(); md(s);
    assert.ok(performance.now() - t0 < 50, `${JSON.stringify(s.slice(0, 8))}… x${s.length}: ${performance.now() - t0} ms`);
  }
});

test('an answer arrives: blocks rise one after another, the work folds after it, nothing waits with Reduce Motion', () => {
  const { motion, reveal } = globalThis.ZurafaChat;
  const answer = (arrived) => reveal(md('one\n\ntwo\n\nthree\n\nfour\n\nfive\n\nsix\n\nseven'), { arrived });
  const delays = (m) => m.children.map((b) => (b.className.includes('reveal') ? parseInt(b.style.animationDelay) : null));
  assert.deepEqual(delays(answer(Date.now())), [0, 50, 100, 150, 200, 250, 270], 'top-level blocks, 50 ms apart, the last starting by 270 ms');
  // A redraw 300 ms in carries on where it was instead of starting over: the first three are done, the rest are partway.
  const later = delays(answer(Date.now() - 300)), want = [null, null, null, -150, -100, -50, -30];
  assert.ok(later.every((d, i) => (d === null ? want[i] === null : Math.abs(d - want[i]) <= 3)), `${later}`);
  assert.deepEqual(delays(answer(undefined)), Array(7).fill(null), 'history shows at once');
  reduceMotion = true;
  assert.deepEqual(delays(answer(Date.now())), Array(7).fill(null), 'Reduce Motion: no fade and no stagger');
  reduceMotion = false;
  // The fold starts when the answer has grown (morph() delays it by motion.morph), so one thing moves at a time; the
  // frames of the pinned chat holding still through both are checked in a real web view (ChatArrivalShotTests).
  assert.deepEqual([motion.morph, motion.fold, motion.ease], [300, 200, 'cubic-bezier(0.2, 0.8, 0.2, 1)']);
  assert.ok(motion.lastStart + motion.block <= motion.morph + motion.fold, 'the answer is in before the work has folded');
});

// Variant C and the repeat rule (Fix 2): the same cases as CrewReportTests.swift.
test('crew reports', () => {
  const z = (from, body) => `<zurafa from="${from}">${body}</zurafa>`, report = 'Dictation redesign started: t32 on dictation-redesign.';
  const u = (id, text, at) => ({ kind: 'user', id, text, at: `2026-12-23T15:${at}.000Z` }), a = (id, text, at) => ({ kind: 'assistant', id, text, at: `2026-12-23T15:${at}.000Z` });
  const first = [u('u1', z('captain reshiram', report), '00:00'), a('a1', 'Started.', '00:02')];

  // A report opens the lead's fold as its first step.
  let t = M.turns([u('u1', z('captain reshiram', report), '00:00'), { kind: 'tool', id: 'c1', tool: 'Read', at: '2026-12-23T15:00:01.000Z' }, a('a1', 'Started.', '00:02')], false);
  assert.deepEqual(M.foldSteps(t[0]).map((s) => s.note?.text ?? s.length), [report, 1]);
  assert.equal(M.foldSteps(t[0])[0].id, 'u1#0');
  assert.deepEqual(M.foldTitle(t[0], 'giratina', '2s'), { head: 'giratina · Report from', from: 'reshiram', tail: ' · 2s' });
  assert.equal(M.joinedLabel(t[0]), null);

  // Finished with the same report (cut at 400 with …) joins the round before as a checkmark; its answer is a step.
  t = M.turns([...first, u('u2', z('t33 zur: reshiram', 'finished its turn: Dictation redesign started: t32…; see zurafa read t33'), '01:00'), a('a2', 'Nothing new.', '01:03')], false);
  assert.equal(t.length, 1);
  assert.equal(t[0].answer.text, 'Started.');
  assert.equal(M.joinedLabel(t[0]), '+1 report');
  assert.deepEqual(M.foldSteps(t[0]).map((s) => (s.note ? s.repeats : s[0].text)), [false, true, 'Nothing new.']);

  // The same words again and an empty finish are repeats.
  t = M.turns([...first, u('u2', z('captain reshiram', 'Dictation  redesign\nstarted: t32 on dictation-redesign.') + z('t33 zur: reshiram', 'finished its turn; see zurafa read t33'), '05:00'), a('a2', 'Nothing new.', '05:03')], false);
  assert.deepEqual([t.length, t[0].joined, [...t[0].repeats]], [1, 1, ['u2#0', 'u2#1']]);

  // New words, another sender, or more than 10 minutes: no repeat.
  for (const [later, at] of [[z('t33 zur: reshiram', 'finished its turn: Dictation merged, 40 tests pass.'), '01:00'], [z('captain victini', report), '01:00'], [z('captain reshiram', report), '10:01']]) {
    t = M.turns([...first, u('u2', later, at), a('a2', 'Merged.', '10:03')], false);
    assert.deepEqual([t.length, t[1].repeats.size], [2, 0], later);
  }

  // Typed words, blocked and error notes never join or repeat.
  const blocked = z('t33 zur: reshiram', 'is blocked (permission); see zurafa read t33');
  t = M.turns([...first, u('u2', `${z('captain reshiram', report)}\nwhat about this?`, '01:00'), a('a2', 'This.', '01:02'), u('u3', blocked, '02:00'), a('a3', 'Approve it.', '02:02'), u('u4', blocked, '03:00'), a('a4', 'Still.', '03:02')], false);
  assert.equal(t.length, 4);
  assert.deepEqual([...t[1].repeats], ['u2#0']);
  assert.deepEqual(M.foldSteps(t[2]).filter((s) => s.note), [], 'blocked stays a line of its own, with Review');
  assert.equal(M.foldTitle(t[2], 'giratina', '2s').head, 'giratina worked for 2s');

  // A round of repeats whose answer is long keeps its row (the Swift testARoundOfRepeatsWithALongAnswerKeepsItsRow).
  t = M.turns([...first, u('u2', z('captain reshiram', report), '01:00'), a('a2', 'The lead says more than an acknowledgement here. '.repeat(5), '01:03')], false);
  assert.deepEqual([t.length, t[0].joined, [...t[1].repeats]], [2, 0, ['u2#0']]);
});
