; WebCard.ahk - SPIKE: the paste card drawn by a web page (ui/card/) in a WebOverlay, in the Knurl look.
; Hud.ahk still owns the state, the keys and the modes: Hud.Render hands its state here when the web card is
; ready, and everything it would have drawn natively is resolved to plain text and sent to the page. The page
; lays the card out and answers with its size; the window is then moved so the card sits where the native card
; would have, and its region is opened around it.
;
; Used only with [Advanced] RingRenderer=web. Falls back to the native card until the page is warm, and for
; good after any failure.

class WebCard {
	static ov := "", seq := 0, shown := false, pending := Map(), lastSize := ""
	static rect := [0, 0, 0, 0]      ; the card on screen: x, y, w, h (physical pixels)
	static lastCh := "", lastActive := 0, renders := [], M := 24

	static Overlay() {
		if !WebCard.ov {
			WebCard.ov := WebOverlay("card", "card/index.html", 700, 820)
			WebCard.ov.On("size", WebCard.OnSize.Bind(WebCard))
		}
		return WebCard.ov
	}

	static Prewarm(*) => WebCard.Overlay().Prewarm()

	; true when this render went to the web card
	static Render(state, ax, ay, wl, wt, wr, wb) {
		ov := WebCard.Overlay()
		if !ov.Enabled()
			return false
		if !ov.Ready() {
			if !ov.ctrl && !ov.creating && !ov.failed
				SetTimer(WebCard.Prewarm.Bind(WebCard), -50)
			return false
		}
		try {
			d := WebCard.Data(state, wr - wl)
			WebCard.seq += 1, seq := WebCard.seq
			d["seq"] := seq, d["fresh"] := WebCard.shown ? 0 : 1
			if !WebCard.shown   ; until the page answers, GetPos reports the anchor, not the last card's place
				WebCard.rect := [ax, ay, 0, 0]
			WebCard.pending[seq] := {at: Ring.Ms(), ax: ax, ay: ay, wl: wl, wt: wt, wr: wr, wb: wb}
			ov.Post("state", d)
			WebCard.shown := true
			SetTimer(WebCard.SizeTimeout.Bind(WebCard, seq), -1000)   ; the page must answer, or the card goes native
			; no waiting for the answer here: the page's message is only handled once this thread returns (a wait
			; measured 80 ms of pure delay on a real machine), so OnSize places the card a few ms later
			return true
		} catch as e {
			ov.Fail("Render", e)
			return false
		}
	}

	; the page laid out state #seq: place the window so the card's top-left lands where the native card would go
	static OnSize(data) {
		if !(data is Map) || !data.Has("seq")
			return
		seq := data["seq"]
		if !WebCard.pending.Has(seq)
			return
		p := WebCard.pending.Delete(seq)
		old := []
		for k in WebCard.pending
			if (k < seq)
				old.Push(k)
		for k in old
			WebCard.pending.Delete(k)
		if !WebCard.shown
			return
		ov := WebCard.ov, k := ov.k
		cx := Round(data["x"] * k), cy := Round(data["y"] * k), W := Round(data["w"] * k), H := Round(data["h"] * k)
		x := Min(p.ax, p.wr - W - 8), y := Min(p.ay, p.wb - H - 8)
		x := Max(p.wl, x), y := Max(p.wt, y)
		ov.MoveTo(x - cx, y - cy)
		m := Round(WebCard.M * k)   ; room for the shadow
		ov.SetRegion([[Max(0, cx - m), Max(0, cy - m), W + 2 * m, H + 2 * m + Round(16 * k)]])
		WebCard.rect := [x, y, W, H]
		WebCard.renders.Push(Ring.Ms() - p.at)
		if (Mod(WebCard.renders.Length, 20) = 1)
			WebRing.Log(Format("card: render -> on screen {:.1f} ms (median of {} renders {:.1f} ms)", WebCard.renders[WebCard.renders.Length], WebCard.renders.Length, WebRing.Pct(WebCard.renders, 50)))
	}

	static Hide() {
		if !WebCard.shown
			return
		WebCard.shown := false, WebCard.pending := Map(), WebCard.lastCh := "", WebCard.rect := [0, 0, 0, 0]
		try {
			WebCard.ov.SetRegion([])
			WebCard.ov.Post("hide")
		}
	}

	; render #seq got no size answer in time (the page hung or crashed): stop using the web card and redraw natively
	static SizeTimeout(seq) {
		if !WebCard.shown || !WebCard.pending.Has(seq)
			return
		WebCard.ov.Fail("Render", Error("the page did not answer render #" seq " within 1 s"))
		WebCard.Hide()
		if Hud.visible
			try Hud.Render(Hud.State)
	}

	; fade the card while the format ring is open over it (the native card gets alpha 128 from Ring.Pick's dim)
	static Fade(on) {
		if WebCard.shown
			try WebCard.ov.Post("fade", Map("on", on ? 1 : 0))
	}

	static GetPos(&x, &y, &w, &h) {
		x := WebCard.rect[1], y := WebCard.rect[2], w := WebCard.rect[3], h := WebCard.rect[4]
	}

	; ---------- the card's content, resolved to plain text ----------

	static Data(state, workW) {
		global TXT, VAULT, CN, realActive
		sc := Theme.Scale, mode := state.mode, info := Hud.ModeInfo(mode)
		d := Map("mode", mode, "dark", Theme.IsDark ? 1 : 0)
		; the same widths as the native card, in CSS pixels
		W := Max(Min(Hud.MaxWidth, workW / sc * 0.45), Hud.MinWidth)
		if (mode = "menu" || mode = "help")
			W := (mode = "help") ? 600 : 320
		else if (mode = "message" || mode = "confirm")
			W := 380
		d["width"] := Round(W)

		head := ""
		if (state.channel != "" && mode != "message" && mode != "menu" && mode != "confirm") {
			head := Map("lock", (state.locked && !info) ? TXT.HUD_locked : "")
			head["pill"] := info ? info.title : state.channel
			head["tone"] := info ? (info.fill = "surfaceAlt" ? "plain" : info.fill) : "channel"
			head["index"] := "" state.index, head["total"] := "" state.total
			head["format"] := "", head["kind"] := "", head["swatch"] := ""
			if (state.format != "") {
				head["format"] := (state.kind != "" && state.kind != "text") ? ClipType.Label(state.kind) : state.format
				head["kind"] := state.kind != "" ? state.kind : StrLower(state.format)
				if (state.kind = "color" && state.swatch != "" && state.swatch != -1)
					head["swatch"] := Format("#{:06X}", state.swatch)
			}
			head["pformat"] := state.pformat
			head["pinned"] := (state.fixed && !info) ? TXT.HUD_pinned : ""
		}
		d["head"] := head

		d["search"] := (state.searchActive || mode = "search")
			? Map("term", state.searchTerm, "match", state.matchCount != "" ? state.matchIndex " / " state.matchCount : "") : ""

		body := ""
		if (mode = "message")
			body := Map("type", "headline", "text", state.message, "glyph", Theme.Icon("loader"), "tone", "accent", "right", "")
		else if (mode = "confirm")
			body := Map("type", "headline", "text", state.mono, "glyph", Theme.Icon("trash-2"), "tone", "danger", "right", "")
		else if (mode = "help" || mode = "menu") {
			items := mode = "help" ? Hud.HelpItems() : state.items
			rows := []
			for it in items
				rows.Push(Map("key", it.key, "caption", it.caption
					, "check", (it.HasProp("check") && it.check) ? 1 : 0, "dim", (it.HasProp("dim") && it.dim) ? 1 : 0))
			body := Map("type", "headline", "glyph", Theme.Icon(mode = "help" ? "circle-help" : "zap"), "tone", "accent"
				, "text", mode = "help" ? TXT.HUD_helpTitle : (state.title != "" ? state.title : TXT.ACT__name)
				, "right", mode = "help" ? TXT.HUD_helpClose : TXT.HUD_menuClose, "rows", rows, "cols", mode = "help" ? 2 : 1)
		}
		else if (state.imagePath != "") {
			url := FileExist(state.imagePath) ? WebOverlay.FileUrl(state.imagePath) : ""
			body := url != "" ? Map("type", "image", "url", url) : Map("type", "text", "text", TXT.TIP_error)
		}
		else if (state.text != "" || mode = "normal" || info)
			body := Map("type", "text", "text", state.text, "swatch", head is Map ? head["swatch"] : "")
		d["body"] := body
		d["modeText"] := info ? StrSplit(TXT.TIP_modem, "`n")[1] : ""

		chips := []
		if (mode = "confirm")
			chips := Hud.KeysAsChips(state.keys)
		else if state.searchActive
			chips := Hud.Chips(TXT.HUD_keys_search)
		else if info
			chips := Hud.Chips(TXT.HUD_keys_mode)
		else if (mode = "normal")
			chips := Hud.Chips(state.locked ? (VAULT.ACTIVE ? TXT.HUD_keys_vaultlock : TXT.HUD_keys_lock)
				: (VAULT.ACTIVE ? TXT.HUD_keys_vault : TXT.HUD_keys_normal))
		keys := []
		for i, ch in chips
			if (i <= Hud.MaxChips)
				keys.Push(Map("key", ch[1], "label", ch[2]))
		d["keys"] := keys
		d["tags"] := (mode = "normal" || info) && state.tags != "" ? StrReplace(Trim(state.tags), " ", " · ") : ""
		d["dim"] := (mode = "normal" || info) ? state.dim : ""

		; the clip stack: one-line peeks of the clips C and V would show, and which way the last step went
		d["peeks"] := "", d["dir"] := 0
		if (mode = "normal" && head is Map && !VAULT.ACTIVE && !state.searchActive) {
			d["peeks"] := WebCard.Peeks()
			if (WebCard.lastCh = CN.NG && WebCard.lastActive != realActive)
				d["dir"] := WebCard.StepDir(WebCard.lastActive, realActive)
			WebCard.lastCh := CN.NG, WebCard.lastActive := realActive
		}
		d["icons"] := Map("pin", Theme.Icon("pin"), "tag", Theme.Icon("tag"), "search", Theme.Icon("search"), "lock", Theme.Icon("ban"))
		return d
	}

	; +1 when the clip moved one older (V), -1 one newer (C), both wrapping like the walker
	static StepDir(was, now) {
		global CURSAVE
		if (now = was - 1 || (was = 1 && now = CURSAVE))
			return 1
		if (now = was + 1 || (was = CURSAVE && now = 1))
			return -1
		return 0
	}

	static Peeks() {
		global CN, realActive, CURSAVE
		if (CURSAVE < 2)
			return ""
		newer := realActive >= CURSAVE ? 1 : realActive + 1
		older := realActive <= 1 ? CURSAVE : realActive - 1
		return Map("up", WebCard.PeekOf(CN.NG, newer), "dn", WebCard.PeekOf(CN.NG, older))
	}

	static PeekOf(ch, n) {
		global CDS
		kind := "", text := ""
		try kind := ClipType.Of(ch, n)
		try text := CDS[ch][n]
		if (text = "")
			try text := CDS[ch]["" n]
		if (kind = "image" || text = "")
			return Map("text", ClipType.Label("image"), "kind", "image", "swatch", "")
		text := SubStr(RegExReplace(text, "\s+", " "), 1, 120)
		sw := ""
		if (kind = "color") {
			rgb := ClipType.ColorRgb(text)
			if (rgb >= 0)
				sw := Format("#{:06X}", rgb)
		}
		return Map("text", text, "kind", kind != "" ? kind : "text", "swatch", sw)
	}
}
