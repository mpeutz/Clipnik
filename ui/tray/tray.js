// tray.js - SPIKE: the tray menu card in the Knurl look (src/ui/web/WebTray.ahk).
//   host -> page  state {rev, dark, cards:[{x, y, w, h, level, enter, rows:[{i, kind, x, y, w, h, ...}], lines:[{t, x, y, w}]}]}
//                 hover {level, i, parent}   hide   warm {dark}
//   page -> host  drawn {rev} (the state is on screen) | ready | warmed
// Every position is in CSS pixels inside the overlay window and comes from the host, which also hit-tests the
// mouse against the same rectangles: the page never decides geometry.
(function () {
  const root = document.getElementById("root");
  const esc = (s) => String(s == null ? "" : s).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
  const px = (n) => Math.round(n) + "px";
  let cardEls = [];

  function rowHtml(r) {
    const pos = `left:${px(r.x)};top:${px(r.y)};width:${px(r.w)};height:${px(r.h)}`;
    if (r.kind === "icon")
      return `<div class="r icon${r.on ? " on" : ""}" data-i="${r.i}" style="${pos}"><span class="kb ic">${esc(r.glyph)}</span><span class="lb">${esc(r.label)}</span></div>`;
    if (r.kind === "head")
      return `<div class="r head" data-i="${r.i}" style="${pos}"><span class="knob" style="width:20px;height:20px"></span><b>${esc(r.title)}</b><span class="chip ch"><i style="--k:var(--glow)"></i>${esc(r.sub)}</span></div>`;
    const ck = r.check === -1 ? "" : `<span class="ck ic">${r.check ? esc(r.checkGlyph) : ""}</span>`;
    const right = r.key ? `<span class="k">${esc(r.key)}</span>` : (r.sub ? `<span class="chev ic">${esc(r.chevGlyph)}</span>` : "");
    return `<div class="r" data-i="${r.i}" style="${pos}">${ck}<span class="t">${esc(r.label)}</span>${right}</div>`;
  }

  function draw(s) {
    document.documentElement.dataset.k = s.dark ? "dark" : "light";
    root.innerHTML = (s.cards || []).map((c) =>
      `<div class="tc${c.level ? " sub" : ""}${c.enter ? " enter" : ""}" style="left:${px(c.x)};top:${px(c.y)};width:${px(c.w)};height:${px(c.h)}">` +
      (c.lines || []).map((l) => `<div class="${l.t}" style="left:${px(l.x)};top:${px(l.y)};width:${px(l.w)}"></div>`).join("") +
      (c.rows || []).map(rowHtml).join("") + "</div>").join("");
    cardEls = [...root.children];
  }

  function hover(h) {
    cardEls.forEach((el, level) => {
      for (const r of el.querySelectorAll(".r")) {
        const i = +r.dataset.i;
        r.classList.toggle("hov", !!h && h.level === level && h.i === i);
        r.classList.toggle("open", level === 0 && !!h && h.parent === i && !(h.level === 0 && h.i === i));
      }
    });
  }

  const after2 = (fn) => requestAnimationFrame(() => requestAnimationFrame(fn));

  bridge.on("state", (s) => { if (!s) return; draw(s); hover(s.hover); after2(() => bridge.send("drawn", { rev: s.rev })); });
  bridge.on("hover", hover);
  bridge.on("hide", () => { root.innerHTML = ""; cardEls = []; });
  bridge.on("warm", (w) => {
    draw({ dark: w && w.dark, cards: [{ x: 24, y: 24, w: 280, h: 120, level: 0, enter: 1, lines: [{ t: "rule", x: 8, y: 70, w: 264 }],
      rows: [{ i: 1, kind: "icon", x: 8, y: 8, w: 50, h: 58, glyph: "", label: "History", on: 1 },
        { i: 2, kind: "head", x: 8, y: 74, w: 264, h: 40, title: "Clipnik", sub: "Default" }] }] });
    hover({ level: 0, i: 2 });
    after2(() => setTimeout(() => { root.innerHTML = ""; cardEls = []; bridge.send("warmed"); }, 300));
  });

  bridge.whenReady(() => {
    const go = () => bridge.send("ready");
    if (document.fonts && document.fonts.load) document.fonts.load('16px "lucide"').then(go, go); else go();
  });
})();
