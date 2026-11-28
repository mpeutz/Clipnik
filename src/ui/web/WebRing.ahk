; WebRing.ahk - SPIKE: draws the action ring and the paste-mode format ring as a web page (ui/ring/) in a
; see-through overlay, to measure whether a WebView2 ring can feel as instant as the GDI+ one.
;
; Turned on with [Advanced] RingRenderer=web in ClipnikCustom.ini; the default stays the native ring.
; Ring.ahk keeps everything that matters for behaviour: keys, hit testing, paging, flicks and the result.
; This file only replaces Ring.Present: it forwards each redraw to the page as JSON.
;
;   WebRing.Enabled()      RingRenderer=web and the WebView2 runtime is there
;   WebRing.Ready()        the page is loaded and can draw now (else Ring.ahk draws natively for that open)
;   WebRing.Prewarm()      creates the overlay and loads the page while nothing is on screen
;   WebRing.Open() / Present(st, cx, cy, page, pages) / Close()
;
; The overlay stays loaded and shown for the life of the process, with an empty window region between opens:
; nothing is visible and every click passes through, but the page is never hidden, so Chromium never
; throttles it and the first frame of an open is drawn by an already-running page.
;
; Window modes ([Advanced] WebRingWindow), both see-through over the desktop:
;   1  WS_EX_NOREDIRECTIONBITMAP: the window has no GDI surface, only the WebView's own composition (default)
;   2  DwmExtendFrameIntoClientArea over the whole window, black client area
;
; Timing, focus and memory go to %TEMP%\Clipnik\webring.log (see docs/spikes/web-ring.md).

class WebRing {
	static g := "", ctrl := "", core := "", env := "", tokens := []
	static isReady := false, creating := false, failed := false, warming := false, warmAt := 0
	static seq := 0, posts := Map(), pickAt := 0, openSeq := 0, fgAtOpen := 0, closeTimer := ""
	static W := 0, H := 0, k := 1, flip := false, onScreen := false
	static openTimes := [], hoverTimes := [], closes := 0

	static Enabled() {
		global ini_ringRenderer
		return (IsSet(ini_ringRenderer) && ini_ringRenderer = "web") && WebHost.Available()
	}

	static Ready() => WebRing.isReady && WebRing.ctrl

	; how far out the drawn ring counts as the ring for hit testing (see Ring_Sizes); 0 = the native band
	static Reach(k) => WebHost.Style() = "plate" ? Round(186 * k) : 0

	static WindowMode() {
		global CONFIGURATION_FILE
		m := 1
		try m := Integer(IniRead(CONFIGURATION_FILE, "Advanced", "WebRingWindow", 1))
		return m = 2 ? 2 : 1
	}

	static Prewarm() {
		if (!WebRing.Enabled() || WebRing.ctrl || WebRing.creating || WebRing.failed)
			return
		t := WebRing.Now()
		WebRing.creating := true
		try {
			WebRing.Build()
			WebRing.Log("prewarm: overlay created in " Round(WebRing.Now() - t) " ms (window mode " WebRing.WindowMode() ")")
		} catch as e {
			WebRing.Fail("Prewarm", e)
		}
		WebRing.creating := false
	}

	static Build() {
		k := Theme.Scale, WebRing.k := k
		WebRing.W := Round(720 * k), WebRing.H := Round(440 * k)
		mode := WebRing.WindowMode()
		; never activated (WS_EX_NOACTIVATE), no taskbar button, above everything; mode 1 has no GDI surface
		ex := "+E0x08000000" (mode = 1 ? " +E0x00200000" : "")
		g := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale " ex " +Owner" A_ScriptHwnd, "Clipnik_WebRing")
		if (mode = 2) {
			g.BackColor := "000000"
			margins := Buffer(16, 0xFF)   ; all four margins -1: the glass covers the whole window
			DllCall("dwmapi\DwmExtendFrameIntoClientArea", "Ptr", g.Hwnd, "Ptr", margins)
		}
		WebRing.g := g
		WebRing.SetRegion(false)
		; shown once, at the top left of the primary screen, and never hidden again: the empty region keeps it
		; invisible and click-through between opens
		g.Show("NA x0 y0 w" WebRing.W " h" WebRing.H)
		; disabled: a click on the ring must never give the WebView keyboard focus. Ring.ahk reads clicks through
		; its own ~LButton hotkeys, which a disabled window does not affect.
		g.Opt("+Disabled")
		WebOverlay_NoBeep(g.Hwnd)   ; a click on a disabled window would ding (see WebOverlay.ahk)

		dataDir := A_Temp "\Clipnik\wv2"   ; the same folder and options as WebHost: one browser for the ring and the windows
		DirCreate(dataDir)
		env := WebView2.CreateEnvironmentAsync(WebHost.EnvOptions(), dataDir, "", A_WorkingDir "\lib\vendor\WebView2\WebView2Loader.dll").await()
		ctrl := env.CreateCoreWebView2ControllerAsync(g.Hwnd).await()
		ctrl.DefaultBackgroundColor := 0              ; {A,R,G,B} all zero: fully transparent
		try ctrl.ShouldDetectMonitorScaleChanges := false
		try ctrl.RasterizationScale := k              ; 1 CSS px = k physical px, so the 720x440 page fills the window
		ctrl.Fill()
		ctrl.IsVisible := true
		core := ctrl.CoreWebView2
		s := core.Settings
		s.AreDefaultContextMenusEnabled := false
		s.IsStatusBarEnabled := false
		s.IsZoomControlEnabled := false
		s.AreDevToolsEnabled := !A_IsCompiled
		s.AreHostObjectsAllowed := false
		core.SetVirtualHostNameToFolderMapping("app.clipnik", A_WorkingDir "\ui", 1)
		core.SetVirtualHostNameToFolderMapping("icons.clipnik", A_WorkingDir "\icons", 1)
		WebRing.tokens.Push(core.WebMessageReceived(WebRing_OnMessage))
		; the page must never take keyboard focus away from the app being pasted into
		try WebRing.tokens.Push(ctrl.GotFocus(WebRing_GotFocus))
		WebRing.env := env, WebRing.ctrl := ctrl, WebRing.core := core
		core.Navigate("https://app.clipnik/ring/index.html" WebHost.StyleQuery())   ; ?style=plate: ring.js draws the Plate disc
	}

	; the window's visible and clickable shape: nothing between opens; the ring disc plus the side list while open
	; (Plate has no side list: just its disc, which reaches r 186 plus its shadow)
	static SetRegion(open) {
		if !WebRing.g
			return
		plate := WebHost.Style() = "plate"
		if (open = "warm") {
			; one transparent corner pixel: enough for the window to be composited, so the warm-up really draws
			rgn := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", 1, "Int", 1, "Ptr")
			open := false
		} else if !open {
			rgn := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
		} else {
			k := WebRing.k, cx := WebRing.W / 2, cy := WebRing.H / 2
			r := Round((plate ? 214 : 186) * k)
			rgn := DllCall("CreateEllipticRgn", "Int", Round(cx - r), "Int", Round(cy - r), "Int", Round(cx + r), "Int", Round(cy + r), "Ptr")
		}
		if (open && !plate) {
			x0 := WebRing.flip ? 0 : Round(cx + 160 * k), x1 := WebRing.flip ? Round(cx - 160 * k) : WebRing.W
			list := DllCall("CreateRectRgn", "Int", x0, "Int", Round(cy - 200 * k), "Int", x1, "Int", Round(cy + 200 * k), "Ptr")
			DllCall("CombineRgn", "Ptr", rgn, "Ptr", rgn, "Ptr", list, "Int", 2)   ; RGN_OR
			DllCall("DeleteObject", "Ptr", list)
		}
		DllCall("SetWindowRgn", "Ptr", WebRing.g.Hwnd, "Ptr", rgn, "Int", 1)   ; the window owns rgn from here on
		WebRing.onScreen := open
	}

	; the page has loaded: play one full open, a few hovers and a close where nobody can see it, so the first real
	; open does not pay for starting the GPU path, compiling the glow filters and laying out the icon font
	static Warm() {
		WebRing.warming := true, WebRing.warmAt := WebRing.Now()
		WebRing.SetRegion("warm")
		items := []
		loop 8
			items.Push(Map("key", "", "label", "Warm " A_Index, "short", "Warm", "desc", "", "icon", "", "nav", "", "active", 0, "dim", 0))
		base := Map("page", 1, "pages", 1, "items", items, "title", "", "sub", "", "flip", 0, "dark", Theme.IsDark ? 1 : 0)
		step := (open, hover) => (d := base.Clone(), d["open"] := open, d["hover"] := hover, WebRing.seq += 1, d["seq"] := WebRing.seq
			, WebRing.posts[WebRing.seq] := {at: WebRing.Now(), kind: open ? "warm" : "warmhover"}, WebRing.Post("state", d))
		step(1, -1)
		loop 4
			SetTimer(step.Bind(0, A_Index - 1), -(250 + 60 * A_Index))
		SetTimer(() => WebRing.Post("close", Map("seq", 0)), -650)
		SetTimer(() => (WebRing.warming ? WebRing.WarmDone("no answer from the page") : 0), -5000)
	}

	static WarmDone(why := "") {
		WebRing.warming := false
		WebRing.SetRegion(false)
		WebRing.posts := Map(), WebRing.hoverTimes := []
		WebRing.isReady := true
		WebRing.Log("warm-up done in " Round(WebRing.Now() - WebRing.warmAt) " ms" (why ? " (" why ")" : "") " - the web ring is ready")
	}

	; Ring.Pick is starting: remember when, and which window had the focus
	static Open() {
		WebRing.pickAt := WebRing.Now()
		WebRing.fgAtOpen := DllCall("GetForegroundWindow", "Ptr")
		WebRing.openSeq := 0
		if WebRing.closeTimer {
			SetTimer(WebRing.closeTimer, 0)
			WebRing.closeTimer := ""
		}
	}

	; one redraw of Ring.ahk: st is Ring.State(); (cx, cy) the ring's centre in screen pixels
	static Present(st, cx, cy, page, pages) {
		global TXT
		first := !WebRing.onScreen || !WebRing.openSeq
		if first {
			Theme.WorkAreaAt(cx, cy, &l, &t, &r, &b)
			WebRing.flip := cx + 360 * WebRing.k > r
			x := Round(cx - WebRing.W / 2), y := Round(cy - WebRing.H / 2)
			; SWP_NOSIZE | SWP_NOACTIVATE, HWND_TOPMOST: move and re-claim the top of the z-order without focus
			DllCall("SetWindowPos", "Ptr", WebRing.g.Hwnd, "Ptr", -1, "Int", x, "Int", y, "Int", 0, "Int", 0, "UInt", 0x0011)
			WebRing.ctrl.NotifyParentWindowPositionChanged()
		}
		items := []
		for it in st.items {
			isNav := it.HasProp("nav")
			m := Map("key", isNav ? "" : it.key, "label", isNav ? Ring.NavLabel(it.nav) : it.label
				, "short", isNav ? Ring.NavLabel(it.nav) : Ring.Short(it)
				, "desc", isNav ? (it.nav = "more" ? TXT.RNG_moreDesc : TXT.RNG_backDesc) : (it.HasProp("desc") ? it.desc : "")
				, "icon", it.HasProp("icon") ? it.icon : "", "nav", isNav ? it.nav : ""
				, "active", (it.HasProp("active") && it.active) ? 1 : 0, "dim", (it.HasProp("dim") && it.dim) ? 1 : 0)
			items.Push(m)
		}
		WebRing.seq += 1
		data := Map("seq", WebRing.seq, "open", first ? 1 : 0, "page", page, "pages", pages, "hover", st.hover
			, "items", items, "title", st.hubTitle, "sub", st.hubSub, "flip", WebRing.flip ? 1 : 0, "dark", Theme.IsDark ? 1 : 0)
		WebRing.posts[WebRing.seq] := {at: WebRing.Now(), kind: first ? "open" : "update"}
		if first
			WebRing.openSeq := WebRing.seq
		WebRing.Post("state", data)
		if first
			WebRing.SetRegion(true)
	}

	; Ring.Pick has returned: play the close animation; the region empties when the page says it is done
	static Close() {
		if !WebRing.ctrl
			return
		WebRing.seq += 1
		WebRing.posts[WebRing.seq] := {at: WebRing.Now(), kind: "close"}
		WebRing.Post("close", Map("seq", WebRing.seq))
		WebRing.openSeq := 0
		; fallback in case the page never answers
		WebRing.closeTimer := WebRing_Closed.Bind(Map("frames", -1))
		SetTimer(WebRing.closeTimer, -700)
		fg := WebRing.fgAtOpen
		SetTimer(() => WebRing.CheckFocus(fg), -60)
	}

	static CheckFocus(fg) {
		now := DllCall("GetForegroundWindow", "Ptr")
		if (fg && now != fg)
			WebRing.Log("FOCUS: the foreground window changed while the ring was open (" Format("0x{:X}", fg) " -> " Format("0x{:X}", now) " " WinGetTitleSafe(now) ")")
	}

	static Post(cmd, data) {
		s := JSON.stringify(Map("cmd", cmd, "data", data), 0)
		WebRing.core.PostWebMessageAsJson(s)
	}

	; ---------- measuring ----------

	static Now() => Ring.Ms()

	static OnFrame(seq) {
		if !WebRing.posts.Has(seq)
			return
		p := WebRing.posts.Delete(seq), now := WebRing.Now(), d := now - p.at
		; the page acknowledges only the latest state; older ones it merged are dropped unmeasured
		old := []
		for k in WebRing.posts
			if (k < seq)
				old.Push(k)
		for k in old
			WebRing.posts.Delete(k)
		if (p.kind = "warm") {
			WebRing.Log(Format("warm-up: first frame on screen after {:.1f} ms", d))
		} else if (p.kind = "open") {
			total := now - WebRing.pickAt
			WebRing.openTimes.Push(total)
			WebRing.Log(Format("open   #{}  ring call -> page drew it: {:.1f} ms  (post -> frame {:.1f} ms)", WebRing.openTimes.Length, total, d))
		} else if (p.kind = "update") {
			WebRing.hoverTimes.Push(d)
		}
	}

	static OnClosed(stats) {
		WebRing.closes += 1
		h := WebRing.hoverTimes
		line := "close  #" WebRing.closes
		if (stats.Has("frames") && stats["frames"] >= 0)
			line .= "  frames " stats["frames"] "  slow (>25 ms) " stats["slow"] "  longest gap " stats["maxGap"] " ms"
		if h.Length
			line .= Format("  hover updates {}: median {:.1f} ms, worst {:.1f} ms", h.Length, WebRing.Pct(h, 50), WebRing.Pct(h, 100))
		WebRing.hoverTimes := []
		if (WebRing.openTimes.Length >= 2)
			line .= Format("  | opens so far {}: median {:.1f} ms, p95 {:.1f} ms", WebRing.openTimes.Length, WebRing.Pct(WebRing.openTimes, 50), WebRing.Pct(WebRing.openTimes, 95))
		WebRing.Log(line)
		if (WebRing.closes = 1 || Mod(WebRing.closes, 10) = 0)
			SetTimer(() => WebRing.LogMemory(), -500)
	}

	static Pct(arr, p) {
		a := []
		for v in arr
			a.Push(v)
		; insertion sort: these lists are short
		loop a.Length - 1 {
			i := A_Index + 1, v := a[i], j := i - 1
			while (j >= 1 && a[j] > v)
				a[j + 1] := a[j], j--
			a[j + 1] := v
		}
		idx := Max(1, Min(a.Length, Ceil(p / 100 * a.Length)))
		return a[idx]
	}

	; memory of the ring's browser process and all its children (renderer, GPU, utility). Plain API calls, no WMI:
	; a WMI query pumps messages for seconds, and the page's messages were handled in the middle of it.
	static LogMemory() {
		t0 := WebRing.Now()
		try {
			root := WebRing.core.BrowserProcessId
			parent := Map()
			snap := DllCall("CreateToolhelp32Snapshot", "UInt", 2, "UInt", 0, "Ptr")   ; TH32CS_SNAPPROCESS
			pe := Buffer(568, 0), NumPut("UInt", 568, pe)
			ok := DllCall("Process32FirstW", "Ptr", snap, "Ptr", pe)
			while ok {
				parent[NumGet(pe, 8, "UInt")] := NumGet(pe, 32, "UInt")
				ok := DllCall("Process32NextW", "Ptr", snap, "Ptr", pe)
			}
			DllCall("CloseHandle", "Ptr", snap)
			tree := Map(root, 1), grew := true
			while grew {
				grew := false
				for pid, ppid in parent
					if (!tree.Has(pid) && tree.Has(ppid))
						tree[pid] := 1, grew := true
			}
			ws := 0, pv := 0, n := 0
			for pid in tree
				if WebRing.ProcMem(pid, &w, &v)
					ws += w, pv += v, n++
			WebRing.ProcMem(DllCall("GetCurrentProcessId"), &self, &selfPv)
			WebRing.Log(Format("memory: ring web processes {} MB private ({} MB working set, which counts shared pages once per process) in {} processes; Clipnik itself {} MB  [read in {:.0f} ms]", Round(pv / 1048576), Round(ws / 1048576), n, Round(self / 1048576), WebRing.Now() - t0))
		} catch as e
			WebRing.Log("memory: could not read (" e.Message ")")
	}

	static ProcMem(pid, &ws, &priv) {
		ws := 0, priv := 0
		h := DllCall("OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", pid, "Ptr")   ; PROCESS_QUERY_LIMITED_INFORMATION
		if !h
			return false
		pmc := Buffer(80, 0), NumPut("UInt", 80, pmc)   ; PROCESS_MEMORY_COUNTERS_EX
		ok := DllCall("K32GetProcessMemoryInfo", "Ptr", h, "Ptr", pmc, "UInt", 80)
		DllCall("CloseHandle", "Ptr", h)
		if ok
			ws := NumGet(pmc, 16, "UPtr"), priv := NumGet(pmc, 72, "UPtr")
		return ok
	}

	; a failure while the ring is in use: log it with where it happened, and stop using the web ring this run
	static Fail(where, e) {
		WebRing.failed := true, WebRing.isReady := false
		try WebRing.SetRegion(false)
		WebRing.Log("FAILED in " where ": " Type(e) " " e.Message " " e.Extra " (" e.File ":" e.Line ") - using the native ring from now on")
		try WebRing.Log("  stack: " StrReplace(e.Stack, "`n", "`n  "))
	}

	static Log(text) {
		; a viewer that holds the file open (an editor, a file manager's preview pane) makes appends fail; lines wait
		; in memory and go out with the next append that works, so none are lost
		static pending := "", rotated := false
		pending .= FormatTime(, "HH:mm:ss") " " text "`n"
		try DirCreate(A_Temp "\Clipnik")
		if !rotated {   ; once per run: past 1 MB the log starts over, keeping the previous one as webring.old.log
			rotated := true
			try {
				if (FileGetSize(A_Temp "\Clipnik\webring.log") > 1048576)
					FileMove(A_Temp "\Clipnik\webring.log", A_Temp "\Clipnik\webring.old.log", 1)
			}
		}
		try {
			FileAppend(pending, A_Temp "\Clipnik\webring.log", "UTF-8-RAW")
			pending := ""
		}
	}
}

WebRing_OnMessage(sender, args) {
	try WebRing_Handle(args)
	catch as e
		WebRing.Fail("OnMessage", e)
}

WebRing_Handle(args) {
	msg := ""
	try msg := JSON.parse(args.WebMessageAsJson)
	if !(msg is Map)
		return
	cmd := msg.Has("cmd") ? msg["cmd"] : "", data := msg.Has("data") ? msg["data"] : ""
	switch cmd {
		case "ready":
			WebRing.Log("page ready")
			WebRing.Warm()
			SetTimer(() => WebRing.LogMemory(), -2000)
		case "frame":
			if (data is Map && data.Has("seq"))
				WebRing.OnFrame(data["seq"])
		case "closed":
			WebRing_Closed(data is Map ? data : Map())
	}
}

; the close animation finished (or the fallback timer ran): empty the region unless the ring opened again since
WebRing_Closed(stats, *) {
	if WebRing.warming {
		WebRing.WarmDone()
		return
	}
	if WebRing.closeTimer {
		SetTimer(WebRing.closeTimer, 0)
		WebRing.closeTimer := ""
	}
	if WebRing.openSeq     ; reopened meanwhile
		return
	WebRing.SetRegion(false)
	WebRing.OnClosed(stats)
}

WebRing_GotFocus(sender, args) {
	WebRing.Log("FOCUS: the ring's WebView received keyboard focus")
}

WebRing_Prewarm(*) => WebRing.Prewarm()

WinGetTitleSafe(hwnd) {
	try return "'" WinGetTitle(hwnd) "'"
	return ""
}
