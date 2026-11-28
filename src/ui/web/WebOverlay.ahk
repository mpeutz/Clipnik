; WebOverlay.ahk - SPIKE: a see-through, never-focused WebView2 window that a web page draws into, for the
; paste card (WebCard.ahk) and the copy toasts (WebToast.ahk). The ring has its own copy of this in WebRing.ahk.
;
; Every overlay shares one browser with the ring and the History/Organizer windows (same profile folder and
; options, see WebHost.EnvOptions). The window is created once, shown at once and never hidden: an empty window
; region makes it invisible and click-through, and a region around what the page drew shows it. The window is
; disabled, so a click can never give the page keyboard focus.
;
; Page protocol (both ways {cmd, data}):
;   page -> host  ready                      fonts loaded, page can draw
;                 warmed                     the hidden warm-up frame is on screen
;                 any other cmd              passed to the handler registered with On(cmd, fn)
;   host -> page  warm {dark}                draw a sample once, unseen, then answer warmed
;                 anything else the page understands (state, hide)
;
; Used only with [Advanced] RingRenderer=web, like the web ring.

class WebOverlay {
	static envObj := ""

	; one environment object for all overlays: same folder and options as WebHost, so one browser
	static Env() {
		if !WebOverlay.envObj {
			dataDir := A_Temp "\Clipnik\wv2"
			DirCreate(dataDir)
			WebOverlay.envObj := WebView2.CreateEnvironmentAsync(WebHost.EnvOptions(), dataDir, "", A_WorkingDir "\lib\vendor\WebView2\WebView2Loader.dll").await()
		}
		return WebOverlay.envObj
	}

	; https://files.clipnik/... for a file inside Clipnik's folder (thumbnails, vault images), else ""
	static FileUrl(path) {
		full := path
		if !RegExMatch(path, "^[A-Za-z]:\\|^\\\\")
			full := A_WorkingDir "\" path
		full := StrReplace(full, "/", "\")
		root := A_WorkingDir "\"
		if (SubStr(full, 1, StrLen(root)) != root)
			return ""
		rel := StrReplace(SubStr(full, StrLen(root) + 1), "\", "/")
		v := ""
		try v := FileGetTime(full, "M") FileGetSize(full)
		return "https://files.clipnik/" WebOverlay.UrlEncode(rel) "?v=" v
	}

	static UrlEncode(s) {   ; percent-encodes the UTF-8 bytes, so a non-ASCII folder name still makes a valid URL
		buf := Buffer(StrPut(s, "UTF-8"))
		n := StrPut(s, buf, "UTF-8") - 1
		out := ""
		loop n {
			b := NumGet(buf, A_Index - 1, "UChar")
			out .= (b >= 0x30 && b <= 0x39) || (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || InStr("/._~-", Chr(b)) ? Chr(b) : Format("%{:02X}", b)
		}
		return out
	}

	__New(name, page, cssW, cssH) {
		this.name := name, this.page := page, this.cssW := cssW, this.cssH := cssH
		this.g := "", this.ctrl := "", this.core := "", this.tokens := []
		this.isReady := false, this.failed := false, this.creating := false, this.warming := false, this.warmAt := 0
		this.k := 1, this.W := 0, this.H := 0, this.onScreen := false, this.x := 0, this.y := 0
		this.handlers := Map()
	}

	Enabled() => WebRing.Enabled()
	Ready() => this.isReady && this.ctrl && !this.failed

	On(cmd, fn) {
		this.handlers[cmd] := fn
	}

	Prewarm() {
		if (!this.Enabled() || this.ctrl || this.creating || this.failed)
			return
		t := Ring.Ms()
		this.creating := true
		try {
			this.Build()
			WebRing.Log(this.name ": overlay created in " Round(Ring.Ms() - t) " ms")
		} catch as e {
			this.Fail("Prewarm", e)
		}
		this.creating := false
	}

	Build() {
		k := Theme.Scale, this.k := k
		this.W := Round(this.cssW * k), this.H := Round(this.cssH * k)
		mode := WebRing.WindowMode()
		ex := "+E0x08000000" (mode = 1 ? " +E0x00200000" : "")
		g := Gui("-Caption +AlwaysOnTop +ToolWindow -DPIScale " ex " +Owner" A_ScriptHwnd, "Clipnik_Web" this.name)
		if (mode = 2) {
			g.BackColor := "000000"
			margins := Buffer(16, 0xFF)
			DllCall("dwmapi\DwmExtendFrameIntoClientArea", "Ptr", g.Hwnd, "Ptr", margins)
		}
		this.g := g
		this.SetRegion([])
		g.Show("NA x0 y0 w" this.W " h" this.H)
		g.Opt("+Disabled")
		WebOverlay_NoBeep(g.Hwnd)
		ctrl := WebOverlay.Env().CreateCoreWebView2ControllerAsync(g.Hwnd).await()
		ctrl.DefaultBackgroundColor := 0
		try ctrl.ShouldDetectMonitorScaleChanges := false
		try ctrl.RasterizationScale := k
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
		core.SetVirtualHostNameToFolderMapping("files.clipnik", A_WorkingDir, 1)
		this.tokens.Push(core.WebMessageReceived(this.OnRaw.Bind(this)))
		try this.tokens.Push(ctrl.GotFocus(this.OnFocus.Bind(this)))
		this.ctrl := ctrl, this.core := core
		core.Navigate("https://app.clipnik/" this.page WebHost.StyleQuery())   ; ?style=plate: the page adds html.plate
	}

	; rects: [[x, y, w, h], ...] in physical pixels inside the window; [] hides the window. "warm" shows one
	; transparent corner pixel, so the warm-up frame is really composited.
	SetRegion(rects) {
		if !this.g
			return
		if !IsObject(rects)   ; "warm"
			rects := [[0, 0, 1, 1]], warm := true
		else
			warm := false
		rgn := DllCall("CreateRectRgn", "Int", 0, "Int", 0, "Int", 0, "Int", 0, "Ptr")
		for r in rects {
			part := DllCall("CreateRectRgn", "Int", r[1], "Int", r[2], "Int", r[1] + r[3], "Int", r[2] + r[4], "Ptr")
			DllCall("CombineRgn", "Ptr", rgn, "Ptr", rgn, "Ptr", part, "Int", 2)   ; RGN_OR
			DllCall("DeleteObject", "Ptr", part)
		}
		DllCall("SetWindowRgn", "Ptr", this.g.Hwnd, "Ptr", rgn, "Int", 1)
		this.onScreen := rects.Length > 0 && !warm
	}

	; move the window's top-left corner to (x, y) on the screen, on top, without activating it
	MoveTo(x, y) {
		if (x = this.x && y = this.y && this.onScreen)
			return
		this.x := x, this.y := y
		DllCall("SetWindowPos", "Ptr", this.g.Hwnd, "Ptr", -1, "Int", x, "Int", y, "Int", 0, "Int", 0, "UInt", 0x0011)   ; NOSIZE | NOACTIVATE
		try this.ctrl.NotifyParentWindowPositionChanged()
	}

	Post(cmd, data := "") {
		this.core.PostWebMessageAsJson(JSON.stringify(Map("cmd", cmd, "data", data), 0))
	}

	OnRaw(sender, args) {
		try {
			msg := ""
			try msg := JSON.parse(args.WebMessageAsJson)
			if !(msg is Map)
				return
			cmd := msg.Has("cmd") ? msg["cmd"] : "", data := msg.Has("data") ? msg["data"] : ""
			switch cmd {
				case "ready":
					WebRing.Log(this.name ": page ready")
					this.Warm()
				case "warmed":
					if this.warming
						this.WarmDone()
				default:
					if this.handlers.Has(cmd)
						this.handlers[cmd](data)
			}
		} catch as e
			this.Fail("OnMessage", e)
	}

	OnFocus(sender, args) {
		WebRing.Log("FOCUS: the " this.name " WebView received keyboard focus")
	}

	Warm() {
		this.warming := true, this.warmAt := Ring.Ms()
		this.SetRegion("warm")
		this.Post("warm", Map("dark", Theme.IsDark ? 1 : 0))
		SetTimer(() => (this.warming ? this.WarmDone("no answer from the page") : 0), -5000)
	}

	WarmDone(why := "") {
		this.warming := false
		this.SetRegion([])
		this.isReady := true
		WebRing.Log(this.name ": warm-up done in " Round(Ring.Ms() - this.warmAt) " ms" (why ? " (" why ")" : "") " - ready")
	}

	Fail(where, e) {
		this.failed := true, this.isReady := false
		try this.SetRegion([])
		WebRing.Log(this.name " FAILED in " where ": " Type(e) " " e.Message " " e.Extra " (" e.File ":" e.Line ") - using the native one from now on")
		try WebRing.Log("  stack: " StrReplace(e.Stack, "`n", "`n  "))
	}
}

; The overlays (ring, card, toasts, tray) are disabled windows so a click can never give them focus. Windows
; plays the Default Beep when a mouse button goes down over a disabled window (DefWindowProc answering
; WM_SETCURSOR with HTERROR), so every click on the ring dinged: More/Back, or a pick that opens History,
; Settings or the Organizer. Answering WM_SETCURSOR for these windows ourselves (arrow cursor) skips that
; DefWindowProc call; Ring.ahk still reads the click through its own hotkeys.
WebOverlay_Quiet() {
	static hwnds := Map()
	return hwnds
}

WebOverlay_NoBeep(hwnd) {
	m := WebOverlay_Quiet()
	if !m.Count
		OnMessage(0x0020, WebOverlay_SetCursor)   ; WM_SETCURSOR
	m[hwnd] := true
}

WebOverlay_SetCursor(wParam, lParam, msg, hwnd) {
	if !WebOverlay_Quiet().Has(hwnd)
		return
	DllCall("SetCursor", "Ptr", DllCall("LoadCursor", "Ptr", 0, "Ptr", 32512, "Ptr"))   ; IDC_ARROW
	return 1
}
