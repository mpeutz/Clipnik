// Clipboard History page. State lives here; the host owns the data (see src/ui/web/HistoryWin.ahk).
(function () {
  const { el, esc, bytes, oneLine, debounce, hotkey, isTyping } = cj;
  const T = {
    HST_partial: "Partial", HST_exact: "Exact", HST_refresh: "Refresh", HST_clear: "Clear history…", HST_search: "Search history",
    HST_clip: "Clip", HST_date: "Date", HST_size: "Size", HST_copy: "Copy", HST_insta: "Insta-Paste", HST_hold: "Hold", HST_edit: "Edit",
    HST_export: "Export", HST_delete: "Delete", HST_empty: "Nothing copied yet", HST_noMatch: "No clips match", HST_items: "items",
    HST_match: "of %2 items match", HST_onDisk: "on disk", HST_sortedBy: "sorted by", HST_selectHint: "Select a clip to preview it",
    HST_viewimage: "[IMAGE]", HST_today: "Today", HST_yesterday: "Yesterday", HST_type: "Type", HST_allTypes: "All types",
    HST_actions: "Actions", HST_viewHistory: "History", VLT__name: "Vault", VLT_yourOrder: "in your order", VLT_add: "Add from clipboard", VLT_rename: "Rename...", VLT_moveUp: "Move up", VLT_moveDown: "Move down", VLT_saveToVault: "Save to Vault",
  };
  const state = { view: "history", q: "", partial: true, sort: "time", asc: false, rows: [], sel: new Set(), anchor: null, focusId: null, preview: null, kind: "", kinds: [], labels: {}, actionsByKind: {} };
  const rowsEl = el("rows"), tableEl = el("table"), qEl = el("q");
  cj.dropBrokenThumbs(rowsEl);

  function applyI18n() {
    document.querySelectorAll("[data-i18n]").forEach((n) => { const k = n.dataset.i18n; if (T[k]) n.textContent = T[k]; });
    qEl.placeholder = T.HST_search;
    el("kind").title = T.HST_type;
  }

  function fmtDate(s) {
    // "YYYY-MM-DD HH:MM:SS" from SQLite
    const m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})/.exec(s || "");
    if (!m) return s || "";
    const d = new Date(+m[1], +m[2] - 1, +m[3]);
    const now = new Date(), today = new Date(now.getFullYear(), now.getMonth(), now.getDate());
    const diff = Math.round((today - d) / 86400000);
    const hm = m[4] + ":" + m[5];
    if (diff === 0) return T.HST_today + " " + hm;
    if (diff === 1) return T.HST_yesterday + " " + hm;
    if (diff < 7) return d.toLocaleDateString(undefined, { weekday: "short" }) + " " + hm;
    return d.toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" }) + " " + hm;
  }

  const rx = (w) => new RegExp(w.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"), "ig");
  // escapes text and marks every search word
  const hlWords = (text, words) => words.reduce((acc, w) => acc.replace(rx(esc(w)), (m) => `<mark>${m}</mark>`), esc(text));
  const searchWords = () => { const q = state.q.trim(); return state.partial ? q.split(/\s+/).filter(Boolean) : (q ? [q] : []); };

  function requestList() {
    bridge.send("list", { view: state.view, q: state.q, partial: state.partial ? 1 : 0, sort: state.sort, asc: state.asc ? 1 : 0, kind: state.kind });
  }

  function render() {
    const q = state.q.trim();
    const words = searchWords();
    if (!state.rows.length) {
      rowsEl.innerHTML = `<div class="empty">${esc(q ? T.HST_noMatch : T.HST_empty)}</div>`;
      return;
    }
    rowsEl.innerHTML = state.rows.map((r) => {
      const isImg = +r.type === 1;
      // an image row shows its thumbnail and then its name (a Vault entry) or its size; [IMAGE] only when neither is known
      const text = r.name ? r.name : (isImg ? cj.dims(r.width, r.height) || T.HST_viewimage : oneLine(r.clip, 220));
      const html = (isImg ? cj.thumb(r.url, r.width, r.height) : "") + hlWords(text, words);
      return `<div class="tr${state.sel.has(r.id) ? " sel" : ""}" data-id="${r.id}" tabindex="-1" draggable="false">` +
        `<span class="mono${isImg ? " dim" : ""}">${html}</span><span>${cj.kindBadge(r.kind, state.labels)}</span><span class="dim">${esc(fmtDate(r.time))}</span><span class="dim">${bytes(r.size)}</span></div>`;
    }).join("");
    // the Vault has one order and it is the user's, so no header carries a sort arrow there: the caret and
    // the pointer cursor would both promise a sort that does not happen
    const sortable = state.view !== "vault";
    el("hdr").classList.toggle("nosort", !sortable);
    document.querySelectorAll("#hdr span").forEach((s) => {
      s.classList.toggle("sorted", sortable && s.dataset.sort === state.sort);
      s.classList.toggle("asc", sortable && s.dataset.sort === state.sort && state.asc);
    });
  }

  function renderStatus(d) {
    const q = state.q.trim();
    el("count").textContent = q ? `${d.matched} ${T.HST_match.replace("%2", d.total)}` : `${d.total} ${T.HST_items}`;
    // the vault has one order and it is the user's, so there is no sort to name
    const sortName = { clip: T.HST_clip, time: T.HST_date, size: T.HST_size }[state.sort];
    const sorted = state.view === "vault" ? T.VLT_yourOrder : `${T.HST_sortedBy} ${sortName.toLowerCase()}`;
    el("disk").textContent = `${bytes(d.bytes)} ${T.HST_onDisk} · ${sorted}`;
  }

  function select(id, { add = false, range = false, focus = true } = {}) {
    if (range && state.anchor != null) {
      const ids = state.rows.map((r) => r.id);
      const a = ids.indexOf(state.anchor), b = ids.indexOf(id);
      if (a >= 0 && b >= 0) {
        state.sel = new Set(ids.slice(Math.min(a, b), Math.max(a, b) + 1));
      }
    } else if (add) {
      if (state.sel.has(id)) state.sel.delete(id); else state.sel.add(id);
      state.anchor = id;
    } else {
      state.sel = new Set([id]);
      state.anchor = id;
    }
    state.focusId = id;
    document.querySelectorAll(".tr").forEach((n) => n.classList.toggle("sel", state.sel.has(+n.dataset.id)));
    const n = rowsEl.querySelector(`.tr[data-id="${id}"]`);
    if (n) n.scrollIntoView({ block: "nearest" });
    if (focus) tableEl.focus({ preventScroll: true });
    if (state.sel.size === 1) bridge.send("get", { view: state.view, id });
    else showPreview(null);
    updateButtons();
  }

  function updateButtons() {
    const one = state.sel.size === 1, any = state.sel.size > 0;
    const isImg = state.preview && +state.preview.type === 1;
    el("copy").disabled = !one;
    el("insta").disabled = !any;
    el("hold").disabled = !one || isImg;
    el("edit").disabled = !one;
    el("export").disabled = !one;
    el("delete").disabled = !any;
  }

  function showPreview(rec) {
    state.preview = rec;
    const ph = el("ph"), body = el("body");
    if (!rec) {
      ph.innerHTML = `<span class="dim">${esc(state.sel.size > 1 ? `${state.sel.size} ${T.HST_items}` : T.HST_selectHint)}</span>`;
      body.className = "body mono";
      body.innerHTML = "";
      updateButtons();
      return;
    }
    const isImg = +rec.type === 1;
    const acts = state.actionsByKind[rec.kind] || [];
    const actionsBtn = acts.length ? `<button class="btn" id="actions" style="margin-left: auto; height: 24px;">${esc(T.HST_actions)} ▾</button>` : "";
    const dims = rec.width && rec.height ? ` · ${rec.width}×${rec.height}` : "";
    if (isImg) {
      ph.innerHTML = `<span class="badge">${esc(String(state.labels.image || "IMAGE").toUpperCase())}</span><span class="dim" style="font-size: 12px;">${bytes(rec.size)}${dims} · ${esc(fmtDate(rec.time))}</span>` + actionsBtn;
      body.className = "body image";
      body.innerHTML = `<img src="${esc(rec.url)}" alt="">`;
    } else {
      ph.innerHTML = `${cj.kindBadge(rec.kind, state.labels) || `<span class="badge">${esc(String(state.labels.text || "TEXT").toUpperCase())}</span>`}<span class="dim" style="font-size: 12px;">${bytes(rec.size)} · ${esc(fmtDate(rec.time))}</span>` + actionsBtn;
      body.className = "body mono";
      body.innerHTML = hlWords(rec.data, searchWords());
    }
    if (acts.length) el("actions").addEventListener("click", () => cj.menu(el("actions"), [{ head: state.labels[rec.kind] || rec.kind }, ...acts.map((a) => ({ id: a.id, label: a.label }))], (id) => bridge.send("action", { view: state.view, id: rec.id, action: id })));
    updateButtons();
  }

  function act(name) {
    const ids = [...state.sel];
    if (!ids.length) return;
    // the vault-only actions work on one entry and are meaningless in the history view
    if (name === "saveToVault") {
      if (state.view !== "vault" && ids.length === 1) bridge.send("saveToVault", { view: state.view, id: ids[0] });
      return;
    }
    if (name === "rename" || name === "moveUp" || name === "moveDown") {
      if (state.view !== "vault" || ids.length !== 1) return;
      if (name === "rename") bridge.send("rename", { view: state.view, id: ids[0] });
      else bridge.send("move", { view: state.view, id: ids[0], delta: name === "moveUp" ? -1 : 1 });
      return;
    }
    if (name === "instaPaste" || name === "delete") bridge.send(name, { view: state.view, ids });
    else if (ids.length === 1) bridge.send(name, { view: state.view, id: ids[0] });
  }

  // ---------- events ----------
  bridge.on("i18n", (m) => { Object.assign(T, m || {}); applyI18n(); });
  bridge.on("list", (d) => {
    // a reply for the view the page has since left: a large history list can arrive after the Vault's
    if (d.view && d.view !== state.view) return;
    state.rows = (d.rows || []).map((r) => ({ ...r, id: +r.id, type: +r.type, size: +r.size }));
    if (d.partial != null) { state.partial = !!+d.partial; el("partial").classList.toggle("on", state.partial); el("exact").classList.toggle("on", !state.partial); }
    const ids = new Set(state.rows.map((r) => r.id));
    state.sel = new Set([...state.sel].filter((id) => ids.has(id)));
    render();
    renderStatus(d);
    if (state.sel.size === 1) bridge.send("get", { view: state.view, id: [...state.sel][0] });
    else showPreview(null);
  });
  bridge.on("preview", (rec) => { rec.id = +rec.id; if (state.sel.size === 1 && state.sel.has(rec.id)) showPreview(rec); });
  bridge.on("toast", (t) => cj.toast(t));
  bridge.on("refreshed", requestList);
  bridge.on("setView", (v) => setView(v === "vault" ? "vault" : "history"));
  bridge.on("kinds", (d) => {
    state.kinds = d.kinds || [], state.labels = d.labels || {}, state.actionsByKind = d.actions || {};
    const sel = el("kind");
    const cur = state.kind;
    sel.innerHTML = `<option value="">${esc(T.HST_allTypes)}</option>` + state.kinds.map((k) => `<option value="${k}"${k === cur ? " selected" : ""}>${esc(state.labels[k] || k)}</option>`).join("");
    if (cur && !state.kinds.includes(cur)) { state.kind = ""; requestList(); }
  });
  el("kind").addEventListener("change", () => { state.kind = el("kind").value; requestList(); });
  // a fresh open starts at the newest clip with no search or selection carried over
  bridge.on("opened", () => {
    state.q = "", qEl.value = "", state.sel = new Set(), state.anchor = null, state.focusId = null;
    state.kind = "", el("kind").value = "";
    showPreview(null);
    requestList();
    qEl.focus();
  });

  qEl.addEventListener("input", debounce(() => { state.q = qEl.value; requestList(); }, 120));
  el("partial").addEventListener("click", () => { state.partial = true; el("partial").classList.add("on"); el("exact").classList.remove("on"); bridge.send("setPartial", 1); requestList(); });
  el("exact").addEventListener("click", () => { state.partial = false; el("exact").classList.add("on"); el("partial").classList.remove("on"); bridge.send("setPartial", 0); requestList(); });
  function setView(v) {
    if (state.view === v) return;
    state.view = v;
    el("viewHistory").classList.toggle("on", v === "history");
    el("viewVault").classList.toggle("on", v === "vault");
    el("clear").hidden = v === "vault";
    el("addClip").hidden = v !== "vault";
    state.sel.clear();
    state.focusId = null;
    showPreview(null);
    requestList();
  }
  el("viewHistory").addEventListener("click", () => setView("history"));
  el("viewVault").addEventListener("click", () => setView("vault"));
  el("refresh").addEventListener("click", requestList);
  el("clear").addEventListener("click", () => bridge.send("clear"));
  el("addClip").addEventListener("click", () => bridge.send("addClipboard", { view: state.view }));
  el("hdr").addEventListener("click", (e) => {
    if (state.view === "vault") return;
    const s = e.target.closest("[data-sort]");
    if (!s) return;
    if (state.sort === s.dataset.sort) state.asc = !state.asc; else { state.sort = s.dataset.sort; state.asc = s.dataset.sort === "clip"; }
    requestList();
  });
  rowsEl.addEventListener("mousedown", (e) => {
    const tr = e.target.closest(".tr");
    if (!tr) return;
    select(+tr.dataset.id, { add: e.ctrlKey, range: e.shiftKey });
  });
  rowsEl.addEventListener("dblclick", (e) => { if (e.target.closest(".tr")) act("instaPaste"); });
  rowsEl.addEventListener("contextmenu", (e) => {
    const tr = e.target.closest(".tr");
    if (!tr) return;
    e.preventDefault();
    const id = +tr.dataset.id;
    if (!state.sel.has(id)) select(id);
    const row = state.rows.find((r) => r.id === id);
    const acts = row ? (state.actionsByKind[row.kind] || []).map((a) => ({ id: "act:" + a.id, label: a.label })) : [];
    const vaultItems = state.view !== "vault" ? [] : [
      { id: "rename", label: T.VLT_rename }, { id: "moveUp", label: T.VLT_moveUp, key: "Alt+Up" },
      { id: "moveDown", label: T.VLT_moveDown, key: "Alt+Down" }, { sep: true }];
    const items = [...(acts.length ? [{ head: state.labels[row.kind] || row.kind }, ...acts, { sep: true }] : []),
      ...vaultItems,
      ...(state.view === "vault" ? [] : [{ id: "saveToVault", label: T.VLT_saveToVault }, { sep: true }]),
      { id: "copy", label: T.HST_copy, key: "Ctrl+C" }, { id: "instaPaste", label: T.HST_insta, key: "Space" }, { id: "edit", label: T.HST_edit, key: "Ctrl+H" }, { id: "delete", label: T.HST_delete, key: "Del" }];
    cj.menu({ x: e.clientX, y: e.clientY }, items, (pick) => pick.startsWith("act:") ? bridge.send("action", { view: state.view, id, action: pick.slice(4) }) : act(pick));
  });
  document.querySelector(".actions").addEventListener("click", (e) => {
    const b = e.target.closest("[data-act]");
    if (b) act(b.dataset.act);
  });

  document.addEventListener("keydown", (e) => {
    const k = hotkey(e);
    if (k === "Escape") { if (isTyping(e) && qEl.value) { qEl.value = ""; state.q = ""; requestList(); } else bridge.send("close"); e.preventDefault(); return; }
    if (k === "Ctrl+F" || k === "Alt+D") { qEl.focus(); qEl.select(); e.preventDefault(); return; }
    if (k === "F5") { requestList(); e.preventDefault(); return; }
    if (isTyping(e) && !["ArrowDown", "ArrowUp", "Enter"].includes(e.key)) return;
    const ids = state.rows.map((r) => r.id);
    const i = ids.indexOf(state.focusId);
    switch (k) {
      case "ArrowDown": case "Shift+ArrowDown": if (ids.length) select(ids[Math.min(ids.length - 1, i + 1)], { range: e.shiftKey }); e.preventDefault(); break;
      case "ArrowUp": case "Shift+ArrowUp": if (ids.length) select(ids[Math.max(0, i - 1)], { range: e.shiftKey }); e.preventDefault(); break;
      case "Home": if (ids.length) select(ids[0]); e.preventDefault(); break;
      case "End": if (ids.length) select(ids[ids.length - 1]); e.preventDefault(); break;
      case "Ctrl+A": state.sel = new Set(ids); document.querySelectorAll(".tr").forEach((n) => n.classList.add("sel")); showPreview(null); e.preventDefault(); break;
      case "Ctrl+C": act("copy"); e.preventDefault(); break;
      case "Space": case "Enter": act("instaPaste"); e.preventDefault(); break;
      case "Alt+C": act("hold"); e.preventDefault(); break;
      case "Ctrl+H": act("edit"); e.preventDefault(); break;
      case "Alt+ArrowUp": act("moveUp"); e.preventDefault(); break;
      case "Alt+ArrowDown": act("moveDown"); e.preventDefault(); break;
      case "Ctrl+E": act("export"); e.preventDefault(); break;
      case "Delete": act("delete"); e.preventDefault(); break;
    }
  });

  bridge.whenReady(() => {
    applyI18n();
    updateButtons();
    bridge.send("ready");
    qEl.focus();
  });
})();
