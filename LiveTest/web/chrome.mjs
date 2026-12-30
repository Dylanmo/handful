// A real paste in Chrome for Testing, signed out, with a clipboard of its own. web.sh starts it: node chrome.mjs <browser> <work folder>
// Nothing is sent: Return is never pressed, and Send is never clicked.
import { spawn, execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { readFileSync, mkdirSync, writeFileSync } from 'node:fs';
const [chrome, work] = process.argv.slice(2), here = fileURLToPath(new URL('.', import.meta.url));
const put = (...a) => execFileSync(`${work}/put`, a).toString().trim();
const board = `handful.test.web.${process.pid}`, pics = `${work}/pics`, shots = `${work}/shots`;
mkdirSync(shots, { recursive: true });
const sleep = ms => new Promise(r => setTimeout(r, ms));
const steps = (process.env.STEPS || 'engine,gemini').split(',');

// A real Chrome, not a headless one (that has a pretend clipboard), with no window: board.m keeps it out of the Dock and out of the way
const browser = spawn(chrome, ['--no-startup-window', '--remote-debugging-pipe', `--user-data-dir=${work}/profile`, '--no-first-run', '--no-default-browser-check', '--use-mock-keychain', '--password-store=basic', '--lang=en-GB'],
  { env: { ...process.env, DYLD_INSERT_LIBRARIES: `${work}/board.dylib`, HANDFUL_BOARD: board }, stdio: ['ignore', 'ignore', 'ignore', 'pipe', 'pipe'] });
const stop = () => { browser.kill(); try { put('end', board); } catch {} };
process.on('exit', stop); for (const s of ['SIGINT', 'SIGTERM']) process.on(s, () => process.exit(1));
browser.on('exit', () => process.exit(1));
setTimeout(() => { console.log('FAIL took too long, stopped'); process.exit(1); }, 240000);

let n = 0, session, buffer = ''; const waiting = new Map();
browser.stdio[4].on('data', c => { buffer += c; let i; while ((i = buffer.indexOf('\0')) >= 0) { const d = JSON.parse(buffer.slice(0, i)); buffer = buffer.slice(i + 1); waiting.get(d.id)?.(d); waiting.delete(d.id); } });
const send = (method, params = {}) => new Promise((done, fail) => { waiting.set(++n, d => d.error ? fail(new Error(`${method}: ${d.error.message}`)) : done(d.result)); browser.stdio[3].write(JSON.stringify({ id: n, method, params, sessionId: session }) + '\0'); });
let targetId;      // right after the start Chrome refuses a page without a window, so ask until it says yes
for (let i = 0; !targetId; i++) { try { ({ targetId } = await send('Target.createTarget', { url: 'about:blank', hidden: true })); } catch (e) { if (i > 40) throw e; await sleep(250); } }
session = (await send('Target.attachToTarget', { targetId, flatten: true })).sessionId;
await send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 813, deviceScaleFactor: 1, mobile: false });
await send('Emulation.setFocusEmulationEnabled', { enabled: true });
const run = async js => { const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true }); if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || 'page error'); return r.result.value; };
const go = async url => { await send('Page.navigate', { url }); for (let i = 0; i < 100; i++) { await sleep(150); if (await run('document.readyState') === 'complete') return; } };
// The same as ⌘V on a Mac: Chrome's own Paste command, which reads the clipboard itself
const paste = async () => { for (const type of ['rawKeyDown', 'keyUp']) await send('Input.dispatchKeyEvent', { type, modifiers: 4, key: 'v', code: 'KeyV', windowsVirtualKeyCode: 86, ...(type === 'rawKeyDown' ? { commands: ['paste'] } : {}) }); };
const picture = async (name, clip) => writeFileSync(`${shots}/${name}.png`, Buffer.from((await send('Page.captureScreenshot', clip ? { clip: { ...clip, scale: 1 } } : {})).data, 'base64'));
const look = readFileSync(`${here}look.js`, 'utf8');
const file = i => `${pics}/handful-check-${i}.png`;
const order = [3, 1, 2, 7, 5, 4, 6, 11, 9, 8, 10];      // picked in an order that is not the order of the names
const sets = [['one', [file(1)]], ['three', order.slice(0, 3).map(file)], ['ten', order.filter(i => i !== 11).map(file)], ['eleven', order.map(file)],
  ['png jpg heic', [file(1), `${pics}/kind.jpg`, `${pics}/kind.heic`]], ['tall and wide', [`${pics}/tall.png`, `${pics}/wide.png`]], ['over 100 MB', [`${pics}/over100mb.png`]]];
const names = f => f.map(x => x.name).join(' ');

// 0. Does this browser read the clipboard of the test? On a page of its own, without any network. If not, nothing else is pasted.
await send('Page.enable');
await go('data:text/html,<div id=b contenteditable style="width:600px;height:200px;border:1px solid"></div>');
const mark = `handful-mark-${process.pid}-${Date.now()}`;
put('text', board, mark);
await run(`b.focus()`); await paste(); await sleep(300);
if (!await run(`b.textContent === ${JSON.stringify(mark)}`)) { console.log('FAIL the test browser does not read the clipboard of the test: nothing else tried'); process.exit(1); }
console.log('PASS the test browser reads a clipboard of its own, yours is not used');

if (steps.includes('engine')) {
  console.log('--- Chrome itself: what arrives from a paste of Handful\'s clipboard (a page of our own)');
  await run(look);
  for (const [label, files] of sets) {
    const wrote = put('copy', board, ...files);
    await run(`__hf.got.length = 0; b.textContent = ''; b.focus()`); const t = Date.now(); await paste();
    for (let i = 0; i < 200 && !await run('__hf.got.length'); i++) await sleep(25);
    const ms = Date.now() - t, g = await run('__hf.got[0] || null');
    const arrived = g?.files || [];
    const same = names(arrived) === wrote;
    console.log(`${same ? 'PASS' : 'FAIL'} ${label}: ${arrived.length} of ${files.length} arrive${same ? ', same names, same order' : ''}  [${ms} ms] ${arrived.length < 4 ? arrived.map(f => `${f.name} ${f.type || 'no type'} ${Math.round(f.bytes / 1024)} KB`).join(', ') : ''}${same ? '' : `\n     wrote: ${wrote}\n     got:   ${names(arrived)}`}`);
  }
}

if (steps.includes('gemini')) {
  console.log('--- gemini.google.com, signed out');
  await go('https://gemini.google.com/app'); await sleep(4000);
  await run(look);
  let s = await run('__hf.state()');
  console.log('address', s.address, 'window', s.window.join('x'));
  console.log('cursor on a new chat:', s.cursor);
  console.log('message box:', s.box, 'at', JSON.stringify(s.boxAt), 'card', JSON.stringify(s.cardAt));
  console.log('buttons at the box:', s.buttons.join(' | '));
  console.log('file inputs:', s.fileInputs.join(' | ') || 'none');
  if (s.messages.length) console.log('messages on the page:', s.messages.join(' / '));
  await picture('gemini-new');
  if (!s.address.startsWith('gemini.google.com') || !s.boxAt) console.log('not a page with a message box: nothing pressed, nothing pasted');
  else {
    for (const [label, files] of [['nothing pasted', []], ...sets].filter(([l]) => !process.env.SETS || process.env.SETS.split(',').includes(l))) {
      await go('https://gemini.google.com/app'); await sleep(3000); await run(look);
      const before = await run('__hf.state()');
      if (files.length) put('copy', board, ...files);      // the first round pastes nothing: what does the page say by itself?
      await run('__hf.focusBox()'); const t = Date.now(); if (files.length) await paste();
      let after = before; const said = new Set();
      for (let i = 0; i < 16; i++) { await sleep(500); after = await run('__hf.state()'); after.messages.forEach(m => said.add(m)); if (files.length && after.pictures >= before.pictures + files.length) break; }
      const g = await run('__hf.got[0] || null');
      const fresh = [...said].filter(m => !before.messages.includes(m));
      console.log(`${label}: the page was handed ${g ? g.files.length : 'no paste'} of ${files.length}; pictures shown ${after.pictures - before.pictures} [${Date.now() - t} ms]${fresh.length ? `; it says: ${fresh.join(' / ')}` : '; no message'}`);
      const asks = after.asks.filter(a => !before.asks.includes(a));
      if (asks.length) console.log('     and then it asks:', asks.join(' / '));
      await picture(`gemini-paste-${label.replaceAll(' ', '-')}`);
    }
    // Where the loose strip would stand in windows of other sizes: 692 by 150 points at most, 170 above the bottom of the window (App.place)
    console.log('where the loose strip stands on a new chat, calculated from the page:');
    for (const [w, h] of [[1280, 700], [1440, 813], [1728, 1000], [2056, 1200]]) {
      await send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: 1, mobile: false });
      await go('https://gemini.google.com/app'); await sleep(3000); await run(look);
      const { cardAt: [x, y, cw, ch] } = await run('__hf.state()'), sw = Math.max(420, Math.min(692, w - 32)), top = h - 170 - 150, covered = Math.min(y + ch, top + 150) - Math.max(y, top);
      console.log(`     window ${w}x${h}: message box from ${y} to ${y + ch}, strip from ${top} to ${top + 150}: ${covered > 0 && x < (w + sw) / 2 && x + cw > (w - sw) / 2 ? `covers ${covered} of its ${ch} points` : 'does not cover it'}`);
    }
    await send('Emulation.setDeviceMetricsOverride', { width: 1440, height: 813, deviceScaleFactor: 1, mobile: false });
    // A drop of three files, with Chrome's own drag handling. This is not a drag out of Handful's strip.
    await go('https://gemini.google.com/app'); await sleep(3000); await run(look);
    const before = await run('__hf.state()'), [x, y, w, h] = before.boxAt, data = { items: [], files: [file(3), file(1), file(2)], dragOperationsMask: 1 };
    for (const type of ['dragEnter', 'dragOver', 'drop']) { await send('Input.dispatchDragEvent', { type, x: x + w / 2, y: y + h / 2, data }); await sleep(200); }
    await sleep(4000);
    const after = await run('__hf.state()'), g = await run("__hf.got.find(g => g.kind === 'drop') || null"), fresh = after.messages.filter(m => !before.messages.includes(m));
    console.log(`drop of 3: the page was handed ${g ? g.files.length : 'no drop'}; pictures shown ${after.pictures - before.pictures}${fresh.length ? `; it says: ${fresh.join(' / ')}` : '; no message'}; address ${after.address}`);
    await picture('gemini-drop');
    // What the + button offers without an account
    await go('https://gemini.google.com/app'); await sleep(3000); await run(look);
    const was = (await run('__hf.state()')).messages;
    await run(`[...document.querySelectorAll('button')].find(b => /input menu|upload/i.test(b.getAttribute('aria-label') || ''))?.click()`); await sleep(2000);
    console.log('the + menu says:', (await run('__hf.state()')).messages.filter(m => !was.includes(m)).join(' / ') || 'nothing');
    await picture('gemini-plus');
  }
}
process.exit(0);
