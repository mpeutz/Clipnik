; WebToast.ahk - SPIKE: the copy toasts drawn by a web page (ui/toast/) in a WebOverlay, in the Knurl look.
; Toast.ahk still owns the list: slots, the limit of visible cards, timers and the action callbacks. A web
; toast is a plain record in Toast.cards (web: true); after every change the whole list is sent to the page,
; which lays the stack out and answers with its size and where any action chips are. The window is then
; placed by the same rules as the native stack (near the cursor, or the work-area corner).
;
; The window is disabled so it can never take focus, which also means it gets no clicks: an action chip is
; clicked by watching the left button while such a toast is up, and testing the chip rectangles from the page.
;
; Used only with [Advanced] RingRenderer=web.

class WebToast {
	static ov := "", seq := 0, nextId := 0, pending := Map(), acts := [], watching := false, wasDown := false, pollFn := ""
	static M := 24

	static Overlay() {
		if !WebToast.ov {
			WebToast.ov := WebOverlay("toast", "toast/index.html", 480, 260)
			WebToast.ov.On("size", WebToast.OnSize.Bind(WebToast))
		}
		return WebToast.ov
	}

	static Prewarm(*) => WebToast.Overlay().Prewarm()

	static Use() {
		ov := WebToast.Overlay()
		if !ov.Enabled()
			return false
		if !ov.Ready() {
			if !ov.ctrl && !ov.creating && !ov.failed
				SetTimer(WebToast.Prewarm.Bind(WebToast), -50)
			return false
		}
		return true
	}

	; the record Toast.cards keeps for a web toast
	static Make(text, kind, slot, extra := "") {
		WebToast.nextId += 1
		orig := {text: text, kind: kind, extra: extra}   ; kept so the toast can be redrawn natively if the overlay fails
		gl := Toast.Glyph(kind)
		text := StrReplace(StrReplace(text, "`r`n", " "), "`n", " ")
		pill := ""
		if RegExMatch(text, "^(.*?)\s*\{([^{}]+)\}$", &m)   ; a trailing {channel} becomes a pill
			text := m[1], pill := m[2]
		label := "", swatch := "", act := "", fn := ""
		if IsObject(extra) {
			if (extra.HasProp("label") && extra.label != "")
				label := extra.label
			if (extra.HasProp("swatch") && extra.swatch != "" && extra.swatch != -1)
				swatch := Format("#{:06X}", extra.swatch)
			if (extra.HasProp("action") && IsObject(extra.action))
				act := extra.action.label, fn := extra.action.fn
		}
		return {web: true, id: WebToast.nextId, text: text, pill: pill, glyph: Theme.Icon(gl[1]), tone: gl[2], busy: kind = "busy" ? 1 : 0
			, label: label, swatch: swatch, act: act, fn: fn, slot: slot, timer: "", w: 0, h: 0, orig: orig}
	}

	; send the visible web toasts to the page; the answer places the window
	static Sync() {
		ov := WebToast.ov
		if !ov || !ov.Ready() {
			WebToast.Demote()
			return
		}
		try {
			corner := Toast.Position != "cursor"
			items := []
			for card in Toast.cards
				if card.HasProp("web")
					items.Push(Map("id", card.id, "text", card.text, "pill", card.pill, "glyph", card.glyph, "tone", card.tone, "busy", card.busy
						, "label", card.label, "swatch", card.swatch, "act", card.act))
			if !corner {   ; near the cursor the newest is on top; in the corner it is at the bottom
				rev := []
				loop items.Length
					rev.Push(items[items.Length - A_Index + 1])
				items := rev
			}
			if !items.Length {
				ov.SetRegion([]), WebToast.acts := [], WebToast.Watch()
				ov.Post("state", Map("seq", WebToast.seq += 1, "items", [], "corner", corner ? 1 : 0, "dark", Theme.IsDark ? 1 : 0))
				return
			}
			MouseGetPos(&mx, &my)
			WebToast.seq += 1
			WebToast.pending[WebToast.seq] := {mx: mx, my: my, corner: corner}
			ov.Post("state", Map("seq", WebToast.seq, "items", items, "corner", corner ? 1 : 0, "dark", Theme.IsDark ? 1 : 0))
		} catch as e {
			ov.Fail("Sync", e)
			WebToast.Demote()
		}
	}

	; the overlay failed (or was never ready): turn every web toast into a native card in place, so its timer,
	; slot and place in Toast.cards keep working and Toast.Layout places it with the native ones
	static Demote() {
		for card in Toast.cards.Clone() {
			if !card.HasProp("web")
				continue
			try {
				n := Toast.Create(card.orig.text, card.orig.kind, card.slot, card.orig.extra)
				card.gui := n.gui, card.w := n.w, card.h := n.h
				card.DeleteProp("web")
			} catch {   ; no native card either: drop it rather than leave a record Layout cannot place
				if card.timer
					SetTimer(card.timer, 0)
				for i, c in Toast.cards
					if (c = card) {
						Toast.cards.RemoveAt(i)
						break
					}
			}
		}
		WebToast.acts := []
		try WebToast.Watch()
	}

	static OnSize(data) {
		if !(data is Map) || !data.Has("seq") || !WebToast.pending.Has(data["seq"])
			return
		p := WebToast.pending.Delete(data["seq"])
		ov := WebToast.ov, k := ov.k, s := Theme.Scale
		bx := Round(data["x"] * k), by := Round(data["y"] * k), W := Round(data["w"] * k), H := Round(data["h"] * k)
		if (W <= 0 || H <= 0) {
			ov.SetRegion([])
			return
		}
		if p.corner {
			Toast.Anchor(&ax, &ay, &right, &bottom)
			x := right - Round(Toast.Margin * s) - W, y := bottom - Round(Toast.Margin * s) - H
		} else {
			Theme.WorkAreaAt(p.mx, p.my, &l, &t, &r, &b)
			x := p.mx + Round(16 * s), y := p.my + Round(20 * s)
			if (x + W > r - 8)
				x := p.mx - Round(16 * s) - W
			if (y + H > b - 8)
				y := p.my - Round(20 * s) - H
			x := Max(l, x), y := Max(t, y)
		}
		ov.MoveTo(x - bx, y - by)
		m := Round(WebToast.M * k)
		ov.SetRegion([[Max(0, bx - m), Max(0, by - m), W + 2 * m, H + 2 * m]])
		; action chips, in screen pixels
		acts := []
		if data.Has("acts")
			for a in data["acts"]
				acts.Push({id: a["id"], x: x - bx + Round(a["x"] * k), y: y - by + Round(a["y"] * k), w: Round(a["w"] * k), h: Round(a["h"] * k)})
		WebToast.acts := acts
		WebToast.Watch()
	}

	; poll the left button only while an action chip is on screen
	static Watch() {
		want := WebToast.acts.Length > 0
		if (want = WebToast.watching)
			return
		WebToast.watching := want, WebToast.wasDown := GetKeyState("LButton", "P")
		if !WebToast.pollFn
			WebToast.pollFn := WebToast.Poll.Bind(WebToast)
		SetTimer(WebToast.pollFn, want ? 30 : 0)
	}

	static Poll(*) {
		down := GetKeyState("LButton", "P")
		if (down && !WebToast.wasDown) {
			CoordMode("Mouse", "Screen")
			MouseGetPos(&mx, &my)
			for a in WebToast.acts
				if (mx >= a.x && mx < a.x + a.w && my >= a.y && my < a.y + a.h) {
					for card in Toast.cards
						if card.HasProp("web") && card.id = a.id && IsObject(card.fn) {
							Toast_ActionClick(card.fn, card.slot)
							break
						}
					break
				}
		}
		WebToast.wasDown := down
	}
}
