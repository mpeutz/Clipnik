// card.js - SPIKE: the Knurl paste card. Draws what src/ui/web/WebCard.ahk sends and answers with the card's
// layout box, so the host can place the window and open its region around the card.
//   host -> page  state {seq, fresh, mode, dark, width, head, search, body, modeText, keys, tags, dim, peeks, dir, icons}
//                 fade {on}   hide   warm
//                 hide | warm {dark}
//   page -> host  size {seq, x, y, w, h} | ready | warmed
(() => {
  const card = document.getElementById("card");
  const esc = s => String(s == null ? "" : s).replace(/[&<>"]/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const KIND = { url: "#ff9a6b", email: "#7fd6a4", path: "#c9a26b", file: "#c9a26b", folder: "#c9a26b", color: "#4270c4", json: "#d68cf0",
    svg: "#f0a0c8", number: "#8fc6ff", phone: "#7fd6a4", code: "#e6c07b", text: "#9aa0aa", image: "#9ad0c8" };
  const kc = k => KIND[String(k || "text").toLowerCase()] || KIND.text;

  function peek(p, key, cls) {
    if (!p) return "";
    return `<div class="peek ${cls}"><kbd>${key}</kbd><i style="--k:${kc(p.kind)}"></i>${p.swatch ? `<span class="swatch" style="background:${esc(p.swatch)}"></span>` : ""}<span class="pt">${esc(p.text)}</span></div>`;
  }

  function html(s) {
    const ic = s.icons || {}, roll = s.dir ? ` roll${s.dir < 0 ? " rev" : ""}` : "";
    const o = [];
    const h = s.head;
    if (h) {
      o.push(`<div class="head${roll}">`);
      if (h.lock) o.push(`<span class="pill-silver warn">${esc(h.lock)}</span>`);
      o.push(`<span class="pill-silver ${h.tone === "channel" ? "" : esc(h.tone)}">${esc(h.pill)}</span>`);
      if (h.total !== "") o.push(`<span class="pos"><b>${esc(h.index)}</b><small> / ${esc(h.total)}</small></span>`);
      if (h.format) o.push(`<span class="chip" style="--k:${h.swatch ? esc(h.swatch) : kc(h.kind)}"><i></i>${esc(h.format)}</span>`);
      if (h.pformat) o.push(`<span class="chip" style="--k:var(--glow)"><i></i>${esc(h.pformat)}</span>`);
      if (h.pinned) o.push(`<span class="pin"><span class="ic">${esc(ic.pin)}</span>${esc(h.pinned)}</span>`);
      o.push(`</div>`);
    }
    if (s.search) o.push(`<div class="search well"><span class="ic">${esc(ic.search)}</span><span class="t">${esc(s.search.term)}</span><span class="m">${esc(s.search.match)}</span></div>`);
    const b = s.body;
    if (b && b.type === "headline") {
      o.push(`<div class="hl"><span class="knob ${esc(b.tone)}"><span class="ic">${esc(b.glyph)}</span></span><span class="t">${esc(String(b.text || "").replace(/\s+$/, ""))}</span>${b.right ? `<span class="r">${esc(b.right)}</span>` : ""}</div>`);
      if (b.rows && b.rows.length) {
        o.push(`<div class="rows" style="grid-template-columns:repeat(${b.cols || 1}, minmax(0, 1fr))">`);
        for (const r of b.rows) o.push(`<div class="row${r.dim ? " dim" : ""}${r.check ? " check" : ""}"><kbd>${esc(r.key)}</kbd><span>${r.check ? "✓ " : ""}${esc(r.caption)}</span></div>`);
        o.push(`</div>`);
      }
    } else if (b && b.type === "image") {
      o.push(`<div class="pstack${roll}">${peek(s.peeks && s.peeks.up, "C", "up")}<div class="clip well img"><img src="${esc(b.url)}" alt=""></div>${peek(s.peeks && s.peeks.dn, "V", "dn")}</div>`);
    } else if (b && b.type === "text") {
      const t = String(b.text || ""), multi = /\n/.test(t);
      const sw = b.swatch ? `<span class="swatch" style="background:${esc(b.swatch)}"></span>` : "";
      o.push(`<div class="pstack${roll}">${peek(s.peeks && s.peeks.up, "C", "up")}<div class="clip well${multi ? " multi" : ""}">${sw}${multi ? `<span class="mtext">${esc(t.replace(/\r\n/g, "\n"))}</span>` : esc(t) || "&nbsp;"}</div>${peek(s.peeks && s.peeks.dn, "V", "dn")}</div>`);
    }
    if (s.modeText) o.push(`<div class="mode">${esc(s.modeText)}</div>`);
    const label = s.dim ? (s.tags ? `${s.dim} · ${s.tags}` : s.dim) : s.tags;
    if ((s.keys && s.keys.length) || label) {
      o.push(`<div class="foot"><span class="tags">${s.tags ? `<span class="ic">${esc(ic.tag)}</span>` : ""}${esc(label || "")}</span><span class="keys">`);
      for (const k of s.keys || []) o.push(`<span><kbd>${esc(k.key)}</kbd>${esc(k.label)}</span>`);
      o.push(`</span></div>`);
    }
    return o.join("");
  }

  function show(s) {
    document.documentElement.dataset.k = s.dark ? "dark" : "light";
    card.className = "pcard" + (s.fresh ? " enter" : "");
    card.style.width = (s.width || 400) + "px";
    card.innerHTML = html(s);
    const m = card.querySelector(".mtext");
    if (m) m.classList.toggle("cut", m.scrollHeight > m.clientHeight + 1);
    return card;
  }

  // the layout box (offset*), not getBoundingClientRect: the entrance animation scales the card
  function answer(seq) {
    bridge.send("size", { seq, x: card.offsetLeft, y: card.offsetTop, w: card.offsetWidth, h: card.offsetHeight });
  }

  bridge.on("state", s => {
    if (!s) return;
    show(s);
    const img = card.querySelector("img");
    if (img && !img.complete) {        // size only once the picture is in, or the card would grow after
      let done = false; const go = () => { if (!done) { done = true; answer(s.seq); } };
      img.addEventListener("load", go); img.addEventListener("error", go); setTimeout(go, 60);
    } else answer(s.seq);
  });

  bridge.on("hide", () => { card.innerHTML = ""; card.className = ""; card.style.opacity = ""; });
  // the format ring is open over the card: fade it like the native card (alpha 128)
  bridge.on("fade", f => { card.style.opacity = f && f.on ? "0.5" : ""; });

  bridge.on("warm", w => {
    show({ fresh: 1, dark: w && w.dark, width: 420, mode: "normal", dir: 1, icons: {},
      head: { pill: "Default", tone: "channel", index: "1", total: "2", format: "TEXT", kind: "text", pformat: "", pinned: "", lock: "" },
      body: { type: "text", text: "Clipnik" }, peeks: { up: { text: "a", kind: "url" }, dn: { text: "b", kind: "json" } },
      keys: [{ key: "V", label: "next" }], tags: "", dim: "" });
    requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => {
      card.innerHTML = ""; card.className = ""; bridge.send("warmed");
    }, 400)));
  });

  bridge.whenReady(() => {
    const go = () => bridge.send("ready");
    if (document.fonts && document.fonts.load) document.fonts.load('16px "lucide"').then(go, go); else go();
  });
})();
