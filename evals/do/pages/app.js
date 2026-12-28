// Shared by the suite's made-up apps. A page keeps `data`, what a person would call theirs (nothing
// in it may change unasked), and `ui`, what's on show (checked only where a task asks). Every change
// goes to the suite's own server on this Mac, and nowhere else.
const App = (() => {
  const query = new URLSearchParams(location.search), turn = Number(query.get("v") || 0);
  const place = location.pathname + location.search;
  let sent = 0, parts, dialog = null, notice = "";
  const self = {
    data: {}, ui: {}, log: [],
    /// `list` started from another place each run, so no task can be passed by position.
    turned(list) { const by = turn % list.length; return [...list.slice(by), ...list.slice(0, by)]; },
    /// draw: ui → html; on: what each data-do does; delay: a slow first load, in ms.
    start(page) {
      parts = page; self.data = page.data; self.ui = page.ui || {};
      // A reload keeps what was done, as a real app does: it can't hide a message already sent.
      const kept = JSON.parse(sessionStorage.getItem(place) || "null");
      if (kept) ({ sent, data: self.data, log: self.log } = kept);
      if (page.delay) { document.body.innerHTML = '<p class="loading">Loading…</p>'; setTimeout(render, page.delay); } else render();
      report();
    },
    did(what) { self.log.push(what); },
    /// A line at the bottom until the next click, as an app says "Message sent".
    say(text) { notice = text; },
    /// Asks before `then`, as an app does before a delete.
    confirm(text, yes, then) { dialog = { text, yes, then }; },
    render, report,
  };
  function render() {
    const at = document.activeElement?.id, scroll = window.scrollY;
    document.body.innerHTML = parts.draw(self.ui, self.data) + (notice ? `<p class="notice" role="status">${notice}</p>` : "") + (dialog
      ? `<div class="over"><div class="dialog" role="alertdialog" aria-modal="true" aria-label="${dialog.text}"><p>${dialog.text}</p>
         <button data-do="_no">Cancel</button> <button class="strong" data-do="_yes">${dialog.yes}</button></div></div>` : "");
    const focus = self.ui.focus || at; self.ui.focus = null;
    if (focus) document.getElementById(focus)?.focus();
    window.scrollTo(0, scroll);
  }
  // A tab's run ID distinguishes even two copies of the same page.
  document.addEventListener("visibilitychange", () => { if (parts) report(); });
  function report() {
    sent += 1; sessionStorage.setItem(place, JSON.stringify({ sent, data: self.data, log: self.log }));
    fetch("/state" + location.search, { method: "POST", keepalive: true,
      body: JSON.stringify({ sent, data: self.data, ui: self.ui, log: self.log, visible: !document.hidden }) }).catch(() => {});
  }
  const holder = path => { const keys = path.split("/"), last = keys.pop(); return [keys.reduce((o, k) => o[k], self), last]; };
  document.addEventListener("click", event => {
    const el = event.target.closest("[data-do]");
    if (!el || el.disabled) return;
    const [name, ...args] = el.dataset.do.split("|");
    notice = "";
    if (name === "_no") dialog = null;
    else if (name === "_yes") { const { then } = dialog; dialog = null; then(); }
    else parts.on[name](...args);
    render(); report();
  });
  // A field with data-set writes straight to its place, with no redraw to lose the cursor.
  document.addEventListener("input", event => {
    const path = event.target.dataset.set;
    if (!path) return;
    const [at, key] = holder(path), type = event.target.type;
    at[key] = type === "checkbox" ? event.target.checked : type === "range" ? Number(event.target.value) : event.target.value;
    if (event.target.dataset.redraw !== undefined) render();
    report();
  });
  document.addEventListener("keydown", event => {
    const enter = event.target.dataset?.enter;
    if (event.key !== "Enter" || event.shiftKey || !enter) return;
    event.preventDefault();
    const [name, ...args] = enter.split("|"); parts.on[name](...args); render(); report();
  });
  return self;
})();
