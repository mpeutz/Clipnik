// bridge.js - JSON messaging with the AutoHotkey host (src/ui/web/WebHost.ahk). Messages are {cmd, data}
// both ways. When window.chrome.webview is absent (page opened in a browser) mock-bridge.js is loaded
// instead, so the pages can be laid out and tested in Chrome. Pages start from bridge.whenReady(fn).
(function () {
  const listeners = new Map();
  const wv = window.chrome && window.chrome.webview;
  const bridge = {
    native: !!wv,
    send(cmd, data) {
      const d = data === undefined ? "" : data;
      if (wv) wv.postMessage({ cmd, data: d });
      else if (window.mockBridge) window.mockBridge.handle(cmd, d);
    },
    on(cmd, fn) {
      if (!listeners.has(cmd)) listeners.set(cmd, []);
      listeners.get(cmd).push(fn);
    },
    dispatch(cmd, data) {
      for (const fn of listeners.get(cmd) || []) fn(data);
    },
  };
  if (wv) wv.addEventListener("message", (e) => { const m = e.data || {}; bridge.dispatch(m.cmd, m.data); });
  bridge.on("theme", (t) => {
    if (!t) return;
    document.documentElement.style.cssText += t.vars || "";
    document.documentElement.classList.toggle("dark", !!t.dark);
    document.documentElement.classList.toggle("light", !t.dark);
    if ("knurl" in t) document.documentElement.classList.toggle("knurl", !!t.knurl);   // SPIKE: Knurl look with RingRenderer=web
    if ("plate" in t) document.documentElement.classList.toggle("plate", !!t.plate);   // Plate: Knurl pages plus plate-win.css
    // t.plate is the sheet's file time (or 1): the link is normally added by the host's document script already
    if (t.plate && !document.getElementById("plate_css")) {
      const l = document.createElement("link"); l.id = "plate_css"; l.rel = "stylesheet"; l.href = "../common/plate-win.css" + (t.plate === 1 || t.plate === true ? "" : "?v=" + t.plate); document.head.appendChild(l);
    }
  });
  // the overlay pages (ring, card, toasts, tray) are opened with ?style=plate when the Plate style is in use
  try { if (new URLSearchParams(location.search).get("style") === "plate") document.documentElement.classList.add("plate"); } catch (e) {}
  let isReady = false;
  const waiting = [];
  bridge.whenReady = (fn) => { if (isReady) fn(); else waiting.push(fn); };
  window.bridge = bridge;
  const ready = () => { isReady = true; waiting.splice(0).forEach((fn) => fn()); };
  if (wv) {
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", ready); else ready();
  } else {
    const s = document.createElement("script");
    s.src = "../common/mock-bridge.js";
    s.onload = ready;
    document.head.appendChild(s);
  }
})();
