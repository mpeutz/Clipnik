// settings.js - SPIKE: the Settings window as a Knurl page. The host (src/ui/web/WebSettings.ahk) sends every page
// and row with its text and value already resolved ("load"); this page only draws them, keeps the edited values
// and hands them back on OK / Apply. Hotkeys are recorded by the host (it suspends Clipnik's own hotkeys while a
// field listens), and the rules list is the host's working copy.
(function () {
  const $ = (id) => document.getElementById(id);
  // the host's texts carry Windows accelerator marks ("&Apply"); "&&" stands for a literal "&"
  const amp = (t) => String(t).replace(/&(&|(?=\S))/g, "$1");
  const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = amp(text); return n; };
  const send = (cmd, data) => bridge.send(cmd, data);

  let vals = {}, dirty = false, current = "", pages = [];
  const deps = [];             // [row element, key it depends on]
  const hkEls = {};            // hotkey key -> element
  const setters = {};          // key -> fn(value) for values the host changes (accent)
  let rulesUI = null, ruleSel = 0, ruleRows = [];

  function setDirty(on) { dirty = on; $("apply").disabled = !on; }
  function change(key, v) { vals[key] = v; setDirty(true); refreshDeps(); }
  function refreshDeps() { for (const [row, key] of deps) row.classList.toggle("off", !Number(vals[key])); }

  // ---------- rows ----------

  function shell(r) {
    const row = el("div", "srow");
    const lbl = el("div", "lbl");
    lbl.appendChild(el("b", "", r.label));
    if (r.hint) lbl.appendChild(el("small", "", r.hint));   // the native window's hint; its tooltip stays a tooltip
    if (r.tip) row.title = amp(r.tip);
    const ctl = el("div", "ctl");
    row.append(lbl, ctl);
    if (r.dep) deps.push([row, r.dep]);
    return { row, ctl };
  }

  function toggle(on, fn, sm) {
    const t = el("button", "toggle" + (sm ? " sm" : "") + (on ? " on" : ""));
    t.setAttribute("role", "switch");
    t.setAttribute("aria-checked", on ? "true" : "false");
    t.addEventListener("click", (e) => { e.stopPropagation(); const v = !t.classList.contains("on"); t.classList.toggle("on", v); t.setAttribute("aria-checked", v ? "true" : "false"); fn(v); });
    return t;
  }

  function seg(opts, v, fn) {
    const s = el("div", "seg");
    s.setAttribute("role", "radiogroup");
    for (const o of opts) {
      const b = el("button", o.v === v ? "on" : "", o.label);
      b.setAttribute("role", "radio");
      b.addEventListener("click", () => { for (const x of s.children) x.classList.toggle("on", x === b); fn(o.v); });
      s.appendChild(b);
    }
    s.pick = (val) => { [...s.children].forEach((x, i) => x.classList.toggle("on", opts[i].v === val)); };
    return s;
  }

  function dropdown(opts, v, fn, w) {
    const s = el("select", "inp");
    if (w) s.style.width = w + "px";
    for (const o of opts) { const op = el("option", "", o.label); op.value = o.v; s.appendChild(op); }
    s.value = v;
    s.addEventListener("change", () => fn(s.value));
    return s;
  }

  // short choices read best as a segmented switch, long ones as a dropdown
  function choice(r, fn) {
    const total = r.opts.reduce((n, o) => n + String(o.label).length, 0);
    return (r.opts.length <= 3 && total <= 26) ? seg(r.opts, r.v, fn) : dropdown(r.opts, r.v, fn);
  }

  function input(v, cls, w, fn) {
    const i = el("input", "inp" + (cls ? " " + cls : ""));
    i.type = "text"; i.spellcheck = false; i.autocomplete = "off"; i.value = v == null ? "" : v;
    if (w) i.style.width = w + "px";
    i.addEventListener("input", () => fn(i.value, i));
    return i;
  }

  function stepper(r) {
    const box = el("div", "step");
    const minus = el("button", "", "−"), plus = el("button", "", "+");
    minus.tabIndex = -1; plus.tabIndex = -1;
    const i = input(r.v, "", 0, (v, n) => { const d = v.replace(/\D/g, ""); if (d !== v) n.value = d; change(r.key, d); });
    const clamp = (n) => Math.min(r.max, Math.max(r.min, n));
    const bump = (d) => { const n = clamp((parseInt(i.value, 10) || 0) + d); i.value = String(n); change(r.key, i.value); };
    minus.addEventListener("click", () => bump(-1));
    plus.addEventListener("click", () => bump(1));
    i.addEventListener("keydown", (e) => { if (e.key === "ArrowUp") { e.preventDefault(); bump(1); } else if (e.key === "ArrowDown") { e.preventDefault(); bump(-1); } });
    box.append(minus, i, plus);
    return box;
  }

  function hotkeyField(r) {
    const h = el("div", "hk" + (r.empty ? " empty" : ""), r.show);
    h.tabIndex = 0;
    h.addEventListener("focus", () => send("rec", { key: r.key }));
    h.addEventListener("blur", () => send("recStop"));   // a no-op for the host when nothing is recording
    hkEls[r.key] = h;
    return h;
  }

  function buildRow(r) {
    if (r.t === "section") return el("div", "grp", r.label);
    if (r.t === "rules") return buildRules(r);
    const { row, ctl } = shell(r);
    switch (r.t) {
      case "check":
        vals[r.key] = r.v;
        ctl.appendChild(toggle(!!r.v, (on) => change(r.key, on ? 1 : 0)));
        row.addEventListener("click", (e) => { if (e.target === row || row.querySelector(".lbl").contains(e.target)) ctl.firstChild.click(); });
        break;
      case "num":
        vals[r.key] = r.v;
        ctl.appendChild(stepper(r));
        break;
      case "select":
        vals[r.key] = r.v;
        ctl.appendChild(choice(r, (v) => change(r.key, v)));
        break;
      case "text":
        vals[r.key] = r.v;
        ctl.appendChild(input(r.v, "", 240, (v) => change(r.key, v)));
        break;
      case "hotkey":
        ctl.appendChild(hotkeyField(r));
        break;
      case "pastekey": {
        vals[r.key] = r.v;
        ctl.appendChild(el("kbd", "", r.badge));
        const i = input(r.v, "mono c", 48, (v, n) => {
          const u = v.toUpperCase(), ok = u.replace(/[ESCXZAFH\s]/g, "").slice(0, 1);
          if (n.value !== ok) n.value = ok;
          change(r.key, ok);
        });
        i.maxLength = 1;
        ctl.appendChild(i);
        break;
      }
      case "accent": {
        vals.accentMode = r.mode; vals.accentHex = r.hex;
        const sw = el("span", "swatch");
        const hex = input(r.hex, "mono c", 92, (v, n) => { const u = v.toUpperCase().replace(/[^0-9A-F]/g, "").slice(0, 6); if (n.value !== u) n.value = u; vals.accentHex = u; paint(); setDirty(true); });
        hex.maxLength = 6;
        const pick = el("button", "btn sm", r.pick);
        const paint = () => {
          const custom = vals.accentMode === "custom";
          if (!custom) { hex.value = r.win; vals.accentHex = r.win; }
          hex.disabled = !custom; pick.disabled = !custom;
          if (/^[0-9A-F]{6}$/i.test(hex.value)) sw.style.background = "#" + hex.value;
        };
        const mode = seg(r.opts, r.mode, (v) => { vals.accentMode = v; paint(); setDirty(true); });
        pick.addEventListener("click", () => send("pick", { hex: hex.value }));
        setters.accent = (h) => { hex.value = h; vals.accentHex = h; paint(); setDirty(true); };
        ctl.append(mode, sw, hex, pick);
        paint();
        break;
      }
      case "pos": {
        vals.pstMode_X = r.x; vals.pstMode_Y = r.y;
        const x = input(r.x, "mono c", 70, (v) => change("pstMode_X", v));
        const y = input(r.y, "mono c", 70, (v) => change("pstMode_Y", v));
        const b = el("button", "btn sm", r.btn);
        b.addEventListener("click", () => { x.value = ""; y.value = ""; vals.pstMode_X = ""; vals.pstMode_Y = ""; setDirty(true); });
        ctl.append(el("span", "lbl-x", "X"), x, el("span", "lbl-x", "Y"), y, b);
        break;
      }
      case "button": {
        const b = el("button", "btn", r.btn);
        b.addEventListener("click", () => send(r.key));
        ctl.appendChild(b);
        break;
      }
    }
    return row;
  }

  // ---------- rules ----------

  function buildRules(r) {
    const wrap = el("div");
    if (r.hint) { const p = el("div", "srow"); const l = el("div", "lbl"); l.appendChild(el("small", "", r.hint)); p.appendChild(l); p.style.borderBottom = "0"; p.style.minHeight = "0"; wrap.appendChild(p); }
    const box = el("div", "rules");
    const hdr = el("div", "hdr");
    hdr.append(el("span"), el("span", "", r.cols[0]), el("span", "", r.cols[1]));
    const list = el("div", "list");
    list.tabIndex = 0;
    box.append(hdr, list);
    const bar = el("div", "rbar");
    const mk = (id) => { const b = el("button", "btn sm", r.btns[id]); b.addEventListener("click", () => ruleCmd(id)); bar.appendChild(b); return b; };
    mk("add"); const be = mk("edit"), bx = mk("remove"); bar.appendChild(el("span", "sp")); const bu = mk("up"), bd = mk("down");
    wrap.append(box, bar);
    list.addEventListener("keydown", (e) => {
      if (!ruleRows.length) return;
      if (e.key === "ArrowDown") { e.preventDefault(); selectRule(Math.min(ruleRows.length, ruleSel + 1 || 1)); }
      else if (e.key === "ArrowUp") { e.preventDefault(); selectRule(Math.max(1, ruleSel - 1)); }
      else if (e.key === "Delete") { e.preventDefault(); ruleCmd("remove"); }
      else if (e.key === "Enter") { e.preventDefault(); e.stopPropagation(); ruleCmd("edit"); }
      else if (e.key === " " && ruleSel) { e.preventDefault(); list.children[ruleSel - 1].querySelector(".toggle").click(); }
    });
    rulesUI = { list, be, bx, bu, bd, none: r.none || "" };
    drawRules();
    return wrap;
  }

  function ruleCmd(op) {
    if (op !== "add" && !ruleSel) return;
    if (op === "remove" || op === "up" || op === "down") setDirty(true);
    send("rule", { op, i: ruleSel });
  }

  function selectRule(i) {
    ruleSel = i;
    if (!rulesUI) return;
    [...rulesUI.list.querySelectorAll(".r")].forEach((n, k) => n.classList.toggle("sel", k + 1 === i));
    const n = ruleRows.length;
    rulesUI.be.disabled = rulesUI.bx.disabled = !i;
    rulesUI.bu.disabled = !i || i <= 1;
    rulesUI.bd.disabled = !i || i >= n;
    const node = rulesUI.list.children[i - 1];
    if (node && node.scrollIntoView) node.scrollIntoView({ block: "nearest" });
  }

  function drawRules() {
    if (!rulesUI) return;
    const list = rulesUI.list;
    list.textContent = "";
    if (!ruleRows.length) list.appendChild(el("div", "none", "—"));
    ruleRows.forEach((rr, k) => {
      const i = k + 1;
      const row = el("div", "r");
      const t = toggle(!!rr.on, (on) => { rr.on = on ? 1 : 0; setDirty(true); send("rule", { op: "toggle", i, on: rr.on }); }, true);
      const cell = el("span"); cell.appendChild(t);
      const w = el("span", "", rr.when), th = el("span", "", rr.then);
      w.title = rr.when; th.title = rr.then;
      row.append(cell, w, th);
      row.addEventListener("click", () => { selectRule(i); list.focus(); });
      row.addEventListener("dblclick", () => { selectRule(i); ruleCmd("edit"); });
      list.appendChild(row);
    });
    selectRule(ruleSel > ruleRows.length ? ruleRows.length : ruleSel);
  }

  // ---------- pages ----------

  function show(id) {
    if (!pages.some((p) => p.id === id)) id = pages.length ? pages[0].id : "";
    current = id;
    for (const a of $("nav").children) a.classList.toggle("sel", a.dataset.id === id);
    for (const p of $("page").children) p.hidden = p.dataset.id !== id;
    $("page").scrollTop = 0;
    send("page", id);
  }

  function setDark(dark) {
    document.documentElement.classList.toggle("dark", !!dark);
    document.documentElement.classList.toggle("light", !dark);
  }

  function load(spec) {
    if ("dark" in spec) setDark(spec.dark);
    vals = {}; deps.length = 0; rulesUI = null; ruleSel = 0;
    for (const k in hkEls) delete hkEls[k];
    pages = spec.pages || [];
    const nav = $("nav"), page = $("page");
    nav.textContent = ""; page.textContent = "";
    for (const p of pages) {
      const a = el("a");
      a.href = "#"; a.dataset.id = p.id;
      if (p.icon) a.appendChild(el("i", "ic", p.icon));
      a.appendChild(el("span", "", p.title));
      a.addEventListener("click", (e) => { e.preventDefault(); show(p.id); });
      nav.appendChild(a);
      const pg = el("section", "pg");
      pg.dataset.id = p.id;
      pg.appendChild(el("h3", "", p.title));
      for (const r of p.rows) pg.appendChild(buildRow(r));
      page.appendChild(pg);
    }
    const L = spec.labels || {};
    for (const id of ["ok", "cancel", "apply", "help", "folder"]) if (L[id]) $(id).textContent = amp(L[id]);
    refreshDeps();
    setDirty(false);
    show(current || spec.page || "general");
  }

  // ---------- host messages ----------

  bridge.on("load", load);
  bridge.on("hotkey", (d) => {
    const h = hkEls[d.key];
    if (!h) return;
    h.textContent = d.show;
    h.classList.toggle("rec", !!d.rec);
    h.classList.toggle("empty", !d.rec && !!d.empty);
    if (!d.rec) {
      if (d.changed) { setDirty(true); $("ok").focus(); }
      else if (document.activeElement === h) h.blur();
    }
  });
  bridge.on("rules", (d) => { ruleRows = d.rows || []; if (d.sel) ruleSel = d.sel; drawRules(); });
  bridge.on("accent", (d) => { if (setters.accent) setters.accent(d.hex); });
  bridge.on("dirty", () => setDirty(true));
  bridge.on("saved", (d) => { setDirty(false); if (d && "dark" in d) setDark(d.dark); });

  // ---------- footer and keys ----------

  const values = () => Object.assign({}, vals);
  $("ok").addEventListener("click", () => send("ok", { values: values(), dirty: dirty ? 1 : 0 }));
  $("apply").addEventListener("click", () => { if (dirty) send("apply", { values: values() }); });
  $("cancel").addEventListener("click", () => send("cancel"));
  $("help").addEventListener("click", () => send("help"));
  $("folder").addEventListener("click", (e) => { e.preventDefault(); send("folder"); });

  document.addEventListener("keydown", (e) => {
    const t = e.target;
    if (e.key === "Escape") { e.preventDefault(); send("cancel"); return; }
    if (e.key === "Enter" && t && t.tagName === "INPUT") { e.preventDefault(); $("ok").click(); return; }
    if (e.ctrlKey && e.key === "Tab") {
      e.preventDefault();
      const i = pages.findIndex((p) => p.id === current), n = pages.length;
      if (n) show(pages[(i + (e.shiftKey ? n - 1 : 1)) % n].id);
    }
  });
  document.addEventListener("contextmenu", (e) => { if (!(e.target && e.target.tagName === "INPUT")) e.preventDefault(); });

  bridge.whenReady(() => send("ready"));
  window.settingsPage = { load, values, state: () => ({ dirty, current, vals }) };
})();
