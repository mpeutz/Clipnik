// ring.js - the Knurl ring for the web ring spike. Ported from the Knurl kit mockup.
//
// AutoHotkey (src/ui/web/WebRing.ahk) sends:
//   state {seq, open, page, pages, hover, items[], title, sub, flip, dark}   every redraw of Ring.ahk
//   close {seq}                                                             the ring closed
// and this page answers:
//   ready                    once, when it can draw
//   frame {seq}              two animation frames after a state or close was applied (= on screen)
//   closed {frames, slow, maxGap}  after the close animation, with frame-time stats for that open
//
// Items: {key, label, short, desc, icon (a Lucide glyph character, may be ""), nav ("more"|"back"), active, dim}.

(() => {
  const R1 = 148, R0 = 56, HUB = 48;
  const rad = d => d * Math.PI / 180;
  const P = (r, deg) => [r * Math.sin(rad(deg)), -r * Math.cos(rad(deg))];
  const f = n => +n.toFixed(2);
  const pt = p => f(p[0]) + " " + f(p[1]);
  const esc = s => String(s == null ? "" : s).replace(/&/g, "&amp;").replace(/</g, "&lt;");
  const hx = c => [1, 3, 5].map(k => parseInt(c.slice(k, k + 2), 16));
  const mix = (a, b, t) => { const A = hx(a), B = hx(b); return "#" + A.map((v, k) => Math.round(v + (B[k] - v) * Math.max(0, Math.min(1, t))).toString(16).padStart(2, "0")).join(""); };
  const T = (x, y, s, a = "") => `<text x="${f(x)}" y="${f(y)}" ${a}>${esc(s)}</text>`;

  function corner(a, sign, R, outer, d, rr) {
    const t0 = rad(a), ex = Math.sin(t0), ey = -Math.cos(t0), nx = sign * Math.cos(t0), ny = sign * Math.sin(t0);
    const cr = outer ? R - rr : R + rr, off = d + rr, t = Math.sqrt(Math.max(cr * cr - off * off, 0));
    const cx = ex * t + nx * off, cy = ey * t + ny * off, len = Math.hypot(cx, cy);
    return { onLine: [ex * t + nx * d, ey * t + ny * d], onArc: [cx / len * R, cy / len * R] };
  }
  // same outline as RingGeom.WedgeArcs: outer arc, fillets, inner arc, an even gap between neighbours
  function wedge(i, n, r0, r1, gap, cor) {
    const step = 360 / n, a0 = i * step - step / 2, a1 = i * step + step / 2, d = gap / 2;
    const rr = Math.max(0, Math.min(cor, 0.3 * r0 * (2 * Math.PI / n), (r1 - r0) / 2 - 2));
    const AO = corner(a0, 1, r1, true, d, rr), BO = corner(a1, -1, r1, true, d, rr);
    const BI = corner(a1, -1, r0, false, d, rr), AI = corner(a0, 1, r0, false, d, rr);
    const big = step > 180 ? 1 : 0;
    let s = `M${pt(AO.onArc)} A${r1} ${r1} 0 ${big} 1 ${pt(BO.onArc)}`;
    if (rr >= .5) s += ` A${rr} ${rr} 0 0 1 ${pt(BO.onLine)} L${pt(BI.onLine)} A${rr} ${rr} 0 0 1 ${pt(BI.onArc)}`; else s += ` L${pt(BI.onArc)}`;
    s += ` A${r0} ${r0} 0 ${big} 0 ${pt(AI.onArc)}`;
    if (rr >= .5) s += ` A${rr} ${rr} 0 0 1 ${pt(AI.onLine)} L${pt(AO.onLine)} A${rr} ${rr} 0 0 1 ${pt(AO.onArc)}`;
    return s + "Z";
  }

  // ---------- colours: dark is the Knurl kit's own; light swaps through KL ----------
  const KL = { "#fbfbfa": "#6a6e76", "#dcdddb": "#3d4048", "#9c9ea2": "#1c1e22", "#f6f6f4": "#4a4e56", "#d4d5d3": "#2c2f35",
    "#ff7a3d": "#ff6a2b", "#ffe3cf": "#ff5a14", "#30333a": "#fdfdfd", "#25272c": "#e9eaec", "#3b3f47": "#e4e6e9", "#8e939c": "#7c818a", "#ffb38c": "#d9582a",
    "#767b84": "#80858e", "#f2f2f0": "#1d1f24", "#c9ccd1": "#3b3f46", "#4d5159": "#a3a7ae", "#15171b": "#d3d6da", "#7d7f83": "#15171b",
    "#8a8c90": "#7a7e86", "#bfc0c2": "#5a5e66", "#e9e9e7": "#5a5e66", "#2c3a52": "#f2f2f0", "#2b2e34": "#fafafb", "#e9eaec": "#1d1f24",
    "#9aa0aa": "#676c75", "#b8bcc3": "#4a4e56", "#8d929a": "#676c75", "#1b1d21": "#e4e5e8", "#3a3e46": "#c6c9ce",
    w: "rgba(0,0,0,", ring: "rgba(30,32,38,.22)", sh: ".16" };
  const KD = { w: "rgba(255,255,255,", ring: "rgba(220,225,235,.38)", sh: ".55" };
  let LIGHT = false;
  const K = c => LIGHT ? (KL[c] || c) : (KD[c] || c);

  // an item's icon: its Lucide glyph, else its short word (format rings have no icons)
  function mark(it, x, y, size, color, weight = 400) {
    if (it.nav) return T(x, y + size * .36, it.nav === "more" ? "→" : "←", `fill="${color}" font-size="${size}" text-anchor="middle"`);
    if (it.icon) return T(x, y + size * .5, it.icon, `fill="${color}" font-family="lucide" font-size="${size}" text-anchor="middle"`);
    const w = it.short || String(it.label || "").split(" ")[0];
    return T(x, y + 4, w.length > 9 ? w.slice(0, 8) + "…" : w, `fill="${color}" font-size="11" font-weight="${weight}" text-anchor="middle"`);
  }

  // the idle pulse is the only thing that moves once the ring has settled; frames then update just this circle
  function pulseAt(vis, time) {
    const pulse = (1 - vis) * (.5 - .5 * Math.cos(time * 1.6));
    return { r: f(76 + 4 * vis + 26 * pulse), o: f(Math.min(1, .4 + .5 * vis + .45 * pulse)) };
  }

  function render(s) {
    const o = [], a = s.ang, fx = s.fx;
    const wg = i => { if (!fx) return ""; const c = P(104, i * s.step); return ` opacity="${f(fx.wo[i])}" transform="translate(${pt(c)}) scale(${f(fx.ws[i])}) translate(${f(-c[0])} ${f(-c[1])})"`; };
    o.push(`<defs>
      <radialGradient id="kn-knob" cx="40%" cy="35%" r="70%"><stop offset="0" stop-color="${K('#fbfbfa')}"/><stop offset=".55" stop-color="${K('#dcdddb')}"/><stop offset="1" stop-color="${K('#9c9ea2')}"/></radialGradient>
      <radialGradient id="kn-face" cx="45%" cy="40%" r="65%"><stop offset="0" stop-color="${K('#f6f6f4')}"/><stop offset="1" stop-color="${K('#d4d5d3')}"/></radialGradient>
      <radialGradient id="kn-glow"><stop offset="0" stop-color="${K('#ff7a3d')}" stop-opacity=".7"/><stop offset=".45" stop-color="${K('#ff7a3d')}" stop-opacity=".3"/><stop offset="1" stop-color="${K('#ff7a3d')}" stop-opacity="0"/></radialGradient>
      <filter id="kn-ig" x="-60%" y="-60%" width="220%" height="220%"><feGaussianBlur stdDeviation="3"/></filter>
      <filter id="kn-ig2" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="1.1"/></filter>
      <linearGradient id="kn-band" x1="0" y1="-1" x2="0" y2="1"><stop offset="0" stop-color="${K('#30333a')}"/><stop offset="1" stop-color="${K('#25272c')}"/></linearGradient>
      <pattern id="kn-hatch" width="5" height="5" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><rect width="5" height="5" fill="${K('#3b3f47')}"/><path d="M0 0v5" stroke="${K('#8e939c')}" stroke-opacity=".45" stroke-width="1.2"/></pattern>
      <filter id="kn-sh" x="-40%" y="-40%" width="180%" height="180%"><feDropShadow dx="0" dy="10" stdDeviation="12" flood-color="#000" flood-opacity="${K("sh")}"/></filter>
    </defs>`);
    o.push(`<g filter="url(#kn-sh)">`);
    s.items.forEach((it, i) => {
      const h = s.heat[i], w = wedge(i, s.n, 64, R1, 6, 16);
      if (fx && fx.wo[i] <= .005) return;
      const act = it.active && h < .5 ? ` stroke="${K('#ff7a3d')}" stroke-opacity=".7"` : ` stroke="${K("w")}${f(.04 + .24 * h)})"`;
      o.push(`<g${wg(i)}><g transform="translate(${pt(P(3 * h, i * s.step))})"><path d="${w}" fill="url(#kn-band)"${act}/>${h > .01 ? `<path d="${w}" fill="url(#kn-hatch)" opacity="${f(h)}"/>` : ""}</g></g>`);
    });
    o.push(`</g>`);
    o.push(`<circle r="${R1 + 18}" fill="none" stroke="${K("w")}.05)"${fx ? ` opacity="${f(fx.ho)}"` : ""}/>`);
    s.items.forEach((it, i) => {
      const h = s.heat[i], [x, y] = P(104 + 3 * h, i * s.step), [kx, ky] = P(136 + 3 * h, i * s.step);
      if (fx && fx.wo[i] <= .005) return;
      const c = mix(it.active ? K("#ffb38c") : K("#767b84"), K("#ffe3cf"), h), sz = 19 + 3 * h;
      const glow = h > .02 ? `<g filter="url(#kn-ig)" opacity="${f(.6 * h)}">${mark(it, x, y, sz, K("#ff7a3d"), 700)}</g><g filter="url(#kn-ig2)" opacity="${f(.85 * h)}">${mark(it, x, y, sz, K("#ff7a3d"), 700)}</g>` : "";
      o.push(`<g${wg(i)}><g opacity="${f(it.dim ? .35 + .65 * h : 1)}">${glow}${mark(it, x, y, sz, c)}</g>`);
      o.push(T(kx, ky + 3, it.nav ? "" : it.key, `fill="${h > .5 ? K("#c9ccd1") : K("#4d5159")}" font-family="Cascadia Mono, Consolas, monospace" font-size="8.5" text-anchor="middle"`) + "</g>");
    });
    // knob: scales in first, the wedges follow
    o.push(fx ? `<g opacity="${f(fx.ho)}" transform="scale(${f(fx.hs)})">` : "<g>");
    { const [gx, gy] = P(22 * s.vis, a), p = pulseAt(s.vis, s.time); o.push(`<circle id="kn-pulse" cx="${f(gx)}" cy="${f(gy)}" r="${p.r}" fill="url(#kn-glow)" opacity="${p.o}"/>`); }
    o.push(`<circle r="58" fill="${K('#15171b')}"/>`);
    o.push(`<circle r="${HUB}" fill="url(#kn-knob)" stroke="${K('#7d7f83')}" stroke-width=".8"/>`);
    let k = ""; for (let d = 0; d < 360; d += 4) { const p1 = P(41, d), p2 = P(46, d); k += `M${pt(p1)}L${pt(p2)}`; }
    o.push(`<path d="${k}" stroke="${K('#8a8c90')}" stroke-width="1" transform="rotate(${f(a * .5)})"/>`);
    o.push(`<circle r="39" fill="url(#kn-face)" stroke="${K('#bfc0c2')}"/><circle r="35" fill="none" stroke="${K('#e9e9e7')}" stroke-width=".6"/>`);
    if (s.hot && !s.hot.nav && (s.hot.icon || s.hot.short || s.hot.label)) o.push(mark(s.hot, 0, 0, 20, K("#2c3a52"), 600));
    else o.push(`<path d="M-7 -5h14M-7 0h14M-7 5h14" stroke="${K('#2c3a52')}" stroke-width="1.6" stroke-linecap="round"/>`);
    { const [mx, my] = P(37.7, a); o.push(`<circle cx="${f(mx)}" cy="${f(my)}" r="2" fill="${K('#ff7a3d')}" opacity="${f(s.vis)}"/>`); }
    o.push("</g>");
    // fanned list beside the ring; flipped to the left near the right screen edge
    if (fx && fx.lo <= .005) return o.join("");
    const sx = s.flip ? -1 : 1;
    o.push(fx ? `<g opacity="${f(fx.lo)}" transform="translate(${f(-14 * sx * (1 - fx.lo))} 0)">` : "<g>");
    const n = s.n, c0 = s.center, base = Math.round(c0), X = 170;
    for (let d = -3; d <= 3; d++) {
      const off = base + d - c0, ao = Math.abs(off);
      const it = s.items[((base + d) % n + n) % n], y = off * 50, rot = off * 5 * sx;
      const op = ao < 1 ? 1 - .5 * ao : ao < 2 ? .5 - .32 * (ao - 1) : Math.max(0, .18 - .18 * (ao - 2));
      if (op <= .01) continue;
      const e = Math.max(0, 1 - ao * 1.6), isC = e > .5, w = 140 + 46 * e, h = 32 + 20 * e;
      const label = isC && s.idle ? s.title : (it.nav ? (it.label || it.nav) : it.label);
      const sub = isC ? s.sub : "";
      const x0 = s.flip ? -X - w : X;
      // the row's icon; items without one (format rings) get a small dot, so the word is not shown twice
      const icColor = isC ? K("#e9eaec") : K("#9aa0aa");
      const icMark = isC && s.idle ? `<path d="M14 -5h12M14 0h12M14 5h12" stroke="${icColor}" stroke-width="1.5" stroke-linecap="round"/>`
        : it.icon || it.nav ? mark(it, 20, 0, 16, icColor) : `<circle cx="20" cy="0" r="3" fill="${it.active ? K("#ff7a3d") : icColor}"/>`;
      o.push(`<g transform="translate(${f(x0)} ${f(y)}) rotate(${f(rot)}, ${s.flip ? f(w) : 0}, 0)" opacity="${f(op)}">
        <rect x="0" y="${f(-h / 2)}" width="${f(w)}" height="${f(h)}" rx="9" fill="${K('#2b2e34')}" stroke="${isC ? K("ring") : K("w") + ".06)"}"/>
        ${icMark}
        ${T(38, isC ? -2 : 4.5, label.length > 17 ? label.slice(0, 16) + "…" : label, `fill="${isC ? K("#f2f2f0") : K("#b8bcc3")}" font-size="${isC ? 13 : 12}" font-weight="600"`)}
        ${sub ? T(38, 14, sub.length > 24 ? sub.slice(0, 23) + "…" : sub, `fill="${K('#8d929a')}" font-size="10.5"`) : ""}
        ${isC && !s.idle && !it.nav && it.key ? `<rect x="${f(w - 30)}" y="-15" width="${Math.max(20, 8 + 7 * String(it.key).length)}" height="18" rx="5" fill="${K('#1b1d21')}" stroke="${K('#3a3e46')}"/>${T(w - 30 + Math.max(20, 8 + 7 * String(it.key).length) / 2, -2, it.key, `fill="${K('#e9eaec')}" font-family="Cascadia Mono, Consolas, monospace" font-size="10" text-anchor="middle"`)}` : ""}
      </g>`);
    }
    o.push("</g>");
    return o.join("");
  }

  // ---------- animation: show, level change and hide are staged (times in ms) ----------
  const SEQ = { hub: 210, w0: 50, stag: 30, wDur: 240, oStag: 14, oDur: 130, l0: 200, lDur: 220, hubOut: 170 };
  const clamp01 = t => Math.min(1, Math.max(0, t));
  const easeO = t => 1 - Math.pow(1 - clamp01(t), 3);
  const easeB = t => { t = clamp01(t); const c1 = 1.6, c3 = c1 + 1; return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2); };
  const reduce = matchMedia("(prefers-reduced-motion: reduce)");
  const still = () => reduce.matches;

  const svg = document.getElementById("ring");
  let cur = null;          // last state from AutoHotkey
  let prev = null;         // the page shown before a level change
  let shown = false;       // something is on screen
  let seq = null;          // {kind: "open"|"level"|"close", at, dir}
  const an = { heat: [], ang: 0, vel: 0, vis: 0, time: 0, prevHover: -1 };
  let raf = 0, last = 0, ackSeq = 0, ackFrames = -1;
  let dirty = true, hadFx = false, pulseEl = null;   // dirty: a new state or close arrived since the last full draw
  const stats = { frames: 0, slow: 0, maxGap: 0 };

  function seqFx(now) {
    if (!seq) return null;
    const ms = still() ? 1e6 : now - seq.at;
    const inW = (n, t0, dir) => { const ws = [], wo = []; for (let i = 0; i < n; i++) { const ord = dir < 0 ? (n - i) % n : i, p = (t0 - SEQ.stag * ord) / SEQ.wDur; ws.push(.55 + .45 * easeB(p)); wo.push(easeO(p * 1.5)); } return { ws, wo, end: SEQ.stag * (n - 1) + SEQ.wDur }; };
    const outW = (n, t0, dir) => { const ws = [], wo = []; for (let i = 0; i < n; i++) { const ord = dir < 0 ? (n - i) % n : i, p = easeO((t0 - SEQ.oStag * ord) / SEQ.oDur); ws.push(1 - .2 * p); wo.push(1 - p); } return { ws, wo, end: SEQ.oStag * (n - 1) + SEQ.oDur }; };
    const n = cur.items.length;
    if (seq.kind === "open") {
      const w = inW(n, ms - SEQ.w0, 1), hp = ms / SEQ.hub;
      return { st: cur, ws: w.ws, wo: w.wo, hs: .3 + .7 * easeB(hp), ho: easeO(hp * 1.6), lo: easeO((ms - SEQ.l0) / SEQ.lDur), done: ms > Math.max(SEQ.w0 + w.end, SEQ.l0 + SEQ.lDur) };
    }
    if (seq.kind === "level") {
      const out = outW(prev.items.length, ms, seq.dir), bump = 1 - .05 * Math.sin(Math.PI * clamp01(ms / (out.end + 160)));
      if (ms < out.end) return { st: prev, ws: out.ws, wo: out.wo, hs: bump, ho: 1, lo: 1 - easeO(ms / 90), done: false };
      const t = ms - out.end, w = inW(n, t, seq.dir);
      return { st: cur, ws: w.ws, wo: w.wo, hs: bump, ho: 1, lo: easeO((t - 60) / SEQ.lDur), done: t > Math.max(w.end, 60 + SEQ.lDur) };
    }
    const src = prev || cur, out = outW(src.items.length, ms, -1), hp = clamp01((ms - out.end * .6) / SEQ.hubOut);
    return { st: src, ws: out.ws, wo: out.wo, hs: 1 - .7 * easeO(hp), ho: 1 - easeO(hp), lo: 1 - easeO(ms / 100), done: hp >= 1, closing: true };
  }

  function kick() { if (!raf) { last = performance.now(); raf = requestAnimationFrame(frame); } }

  function frame(now) {
    raf = 0;
    const gap = now - last;
    let dt = Math.min(.05, gap / 1000); last = now; if (still()) dt = 1;
    if (shown) { stats.frames++; if (gap > 25) stats.slow++; if (gap > stats.maxGap && stats.frames > 1) stats.maxGap = gap; }
    let moving = false;
    if (cur) {
      const n = cur.items.length, stepA = 360 / n, hover = seq && seq.kind === "close" ? -1 : cur.hover;
      an.time += still() ? 0 : dt;
      const ease = tau => 1 - Math.exp(-dt / tau);
      for (let i = 0; i < n; i++) {
        const tgt = i === hover ? 1 : 0, v = an.heat[i] || 0, nv = v + (tgt - v) * ease(i === hover ? .07 : .14);
        an.heat[i] = Math.abs(tgt - nv) < .004 ? tgt : nv; if (an.heat[i] !== tgt) moving = true;
      }
      const vt = hover >= 0 ? 1 : 0; an.vis += (vt - an.vis) * ease(.1); if (Math.abs(vt - an.vis) < .003) an.vis = vt; else moving = true;
      if (hover >= 0) {
        let target = hover * stepA;
        if (an.vis < .05) { an.ang = target; an.vel = 0; }
        target = an.ang + ((target - an.ang + 540) % 360) - 180;
        if (still()) { an.ang = target; an.vel = 0; }
        else for (let k = 0; k < 4; k++) { const h = dt / 4, acc = 320 * (target - an.ang) - 24 * an.vel; an.vel += acc * h; an.ang += an.vel * h; }
        if (Math.abs(target - an.ang) < .05 && Math.abs(an.vel) < .5) { an.ang = target; an.vel = 0; } else moving = true;
      }
      let fx = seqFx(now);
      if (fx && fx.done) {
        const wasClose = fx.closing;
        seq = null; prev = null; fx = null;
        if (wasClose) {
          shown = false; svg.innerHTML = ""; pulseEl = null;
          bridge.send("closed", { frames: stats.frames, slow: stats.slow, maxGap: Math.round(stats.maxGap) });
        }
      } else if (fx) moving = true;
      if (shown) {
        const src = fx ? fx.st : cur, same = src === cur;
        const items = src.items, nn = items.length, hv = same ? hover : -1;
        const h = hv >= 0 ? items[hv] : null;
        const s = { items, n: nn, step: 360 / nn, hot: h, idle: !h, flip: cur.flip,
          title: h ? (h.nav ? h.label || h.nav : h.label) : src.title, sub: h ? (h.desc || "") : src.sub,
          heat: items.map((_, i) => same ? an.heat[i] || 0 : 0), ang: same ? an.ang : 0, vis: same ? an.vis : 0, time: an.time,
          center: same ? ((an.ang / (360 / nn)) % nn + nn) % nn : 0 };
        if (fx) s.fx = fx;
        // a full redraw only while something besides the pulse changes; a settled ring updates two attributes
        if (moving || fx || dirty || hadFx || !pulseEl) {
          svg.innerHTML = render(s);
          pulseEl = svg.querySelector("#kn-pulse");
          dirty = false; hadFx = !!fx;
        } else {
          const p = pulseAt(s.vis, s.time);
          pulseEl.setAttribute("r", p.r); pulseEl.setAttribute("opacity", p.o);
        }
        moving = true;      // the idle pulse keeps the loop alive while the ring is up
      }
    }
    // a state counts as on screen two frames after it was drawn
    if (ackFrames >= 0 && ++ackFrames >= 2) { bridge.send("frame", { seq: ackSeq }); ackFrames = -1; }
    if (moving || ackFrames >= 0) raf = requestAnimationFrame(frame);
  }

  bridge.on("state", st => {
    if (!st || !Array.isArray(st.items)) return;
    LIGHT = !st.dark;
    if (st.open || !shown) {
      prev = null; cur = st; shown = true;
      an.heat = []; an.vis = 0; an.ang = 0; an.vel = 0; an.prevHover = -1;
      stats.frames = 0; stats.slow = 0; stats.maxGap = 0;
      seq = { kind: "open", at: performance.now(), dir: 1 };
    } else if (cur && st.page !== cur.page) {
      prev = cur; cur = st; an.heat = []; an.vis = 0;
      seq = { kind: "level", at: performance.now(), dir: st.page > prev.page ? 1 : -1 };
    } else cur = st;
    ackSeq = st.seq; ackFrames = 0; dirty = true;
    kick();
  });

  bridge.on("close", m => {
    if (!shown) { bridge.send("closed", { frames: 0, slow: 0, maxGap: 0 }); return; }
    prev = null;
    seq = { kind: "close", at: performance.now(), dir: -1 };
    ackSeq = m && m.seq; ackFrames = 0; dirty = true;
    kick();
  });

  // a hidden page would be throttled; this page is never hidden, it just draws nothing between opens
  // load the icon font before saying ready, so the first open never draws empty icons
  bridge.whenReady(() => {
    const go = () => bridge.send("ready");
    if (document.fonts && document.fonts.load) document.fonts.load('16px "lucide"').then(go, go); else go();
  });
})();
