// toast.js - SPIKE: the Knurl copy toasts. Draws the list src/ui/web/WebToast.ahk sends (in display order),
// keeps the cards that were already up so only new ones play the arrival glow, and answers with the stack's
// layout box and where the action chips are.
//   host -> page  state {seq, items: [{id, text, pill, glyph, tone, busy, label, swatch, act}], corner, dark} | warm {dark}
//   page -> host  size {seq, x, y, w, h, acts: [{id, x, y, w, h}]} | ready | warmed
(() => {
  const stack = document.getElementById("stack");
  const esc = s => String(s == null ? "" : s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const els = new Map();   // id -> element

  function build(it) {
    const el = document.createElement("div");
    const tone = it.tone === "warn" ? " warn" : it.tone === "danger" ? " danger" : "";
    el.className = "toast in" + tone + (it.busy ? " busy" : "");
    el.innerHTML = `<span class="knob"><span class="ic">${esc(it.glyph)}</span></span><span class="t">${esc(it.text)}</span>`
      + (it.pill ? `<span class="ch">${esc(it.pill)}</span>` : "")
      + (it.label ? `<span class="lb">${it.swatch ? `<span class="swatch" style="background:${esc(it.swatch)};width:10px;height:10px;margin-right:5px"></span>` : ""}${esc(it.label)}</span>` : "")
      + (it.act ? `<span class="act">${esc(it.act)}</span>` : "");
    el.addEventListener("animationend", e => { if (e.target === el && e.animationName.startsWith("toastIn")) setTimeout(() => el.classList.remove("in"), 1200); });
    return el;
  }

  function sync(s) {
    document.documentElement.dataset.k = s.dark ? "dark" : "light";
    stack.classList.toggle("corner", !!s.corner);
    const keep = new Set((s.items || []).map(i => i.id));
    for (const [id, el] of els) if (!keep.has(id)) { el.remove(); els.delete(id); }
    for (const it of s.items || []) {
      let el = els.get(it.id);
      if (!el) { el = build(it); els.set(it.id, el); }
      stack.appendChild(el);   // appending in order also re-orders the cards that stay
    }
  }

  function answer(seq) {
    const acts = [];
    for (const [id, el] of els) {
      const a = el.querySelector(".act");
      if (!a) continue;
      // layout box of the chip inside the window: the card's own offset plus the chip's
      acts.push({ id, x: stack.offsetLeft + el.offsetLeft + a.offsetLeft, y: stack.offsetTop + el.offsetTop + a.offsetTop, w: a.offsetWidth, h: a.offsetHeight });
    }
    const n = els.size;
    bridge.send("size", { seq, x: stack.offsetLeft, y: stack.offsetTop, w: n ? stack.offsetWidth : 0, h: n ? stack.offsetHeight : 0, acts });
  }

  bridge.on("state", s => { if (!s) return; sync(s); answer(s.seq); });

  bridge.on("warm", w => {
    sync({ dark: w && w.dark, corner: 0, items: [{ id: -1, text: "Clipnik", glyph: "", tone: "accent", pill: "Default", act: "Open" }] });
    setTimeout(() => { sync({ dark: w && w.dark, items: [] }); bridge.send("warmed"); }, 600);
  });

  bridge.whenReady(() => {
    const go = () => bridge.send("ready");
    if (document.fonts && document.fonts.load) document.fonts.load('16px "lucide"').then(go, go); else go();
  });
})();
