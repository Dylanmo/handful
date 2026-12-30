// Put into a signed-out page, in Chrome and in Safari's engine: it writes down what a paste or a drop brings, and what the page shows.
(() => {
  if (window.__hf) return;
  const got = [];
  for (const kind of ['paste', 'drop']) window.addEventListener(kind, e => {
    const d = e.clipboardData || e.dataTransfer;
    got.push({ kind, types: [...d.types], files: [...d.files].map(f => ({ name: f.name, type: f.type, bytes: f.size })) });
  }, true);
  const all = (root, sel, out = []) => { out.push(...root.querySelectorAll(sel)); for (const e of root.querySelectorAll('*')) if (e.shadowRoot) all(e.shadowRoot, sel, out); return out; };
  const shown = e => { const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0 && getComputedStyle(e).visibility !== 'hidden'; };
  const rect = e => { const r = e.getBoundingClientRect(); return [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)]; };
  const say = e => e && e !== document.body ? `${e.tagName.toLowerCase()}${e.getAttribute('role') ? `[${e.getAttribute('role')}]` : ''}${e.getAttribute('contenteditable') ? '[editable]' : ''}.${[...e.classList].slice(0, 3).join('.')} "${e.getAttribute('aria-label') || ''}"` : 'nothing';
  const box = () => all(document, '[contenteditable=true], textarea').filter(shown).sort((a, b) => b.getBoundingClientRect().width - a.getBoundingClientRect().width)[0];
  // The part around the message box that would hold attached pictures
  const around = () => { let e = box(); if (!e) return null; const w = e.getBoundingClientRect().width; while (e.parentElement) { const r = e.parentElement.getBoundingClientRect(); if (r.height > 420 || r.width > w + 260) break; e = e.parentElement; } return e; };
  window.__hf = {
    got,
    focusBox: () => { const b = box(); if (b) b.focus(); return !!b; },
    state: () => {
      const b = box(), c = around();
      return {
        address: location.host + location.pathname, window: [innerWidth, innerHeight],
        cursor: say(document.activeElement), box: b ? say(b) : 'no message box', boxAt: b ? rect(b) : null, cardAt: c ? rect(c) : null,
        buttons: c ? all(c, 'button, [role=button]').filter(shown).map(e => (e.getAttribute('aria-label') || e.textContent || '').trim().slice(0, 60)).filter(Boolean) : [],
        // Asks the page for an account before it takes anything?
        asks: [...new Set(all(document, 'button, a').filter(shown).map(e => e.innerText.trim().replace(/\s+/g, ' ')).filter(t => /continue with google|sign in to/i.test(t)))],
        pictures: all(document, 'img').filter(e => shown(e) && /^(blob|data):/.test(e.src) && e.getBoundingClientRect().width > 24).length,
        fileInputs: all(document, 'input[type=file]').map(e => `${e.accept || 'any'}${e.multiple ? ' (several)' : ''}`),
        messages: [...new Set(all(document, '[role=alert], [role=alertdialog], [role=dialog], [role=status], [aria-live], mat-snack-bar-container, .cdk-overlay-pane, snack-bar').filter(shown).map(e => e.innerText.trim().replace(/\s+/g, ' ').slice(0, 300)).filter(Boolean))],
      };
    },
  };
})();
