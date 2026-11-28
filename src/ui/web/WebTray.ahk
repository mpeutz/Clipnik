; WebTray.ahk - SPIKE: the tray menu card drawn by a web page (ui/tray/) in a WebOverlay, in the Knurl look.
;
; Used only with [Advanced] RingRenderer=web, once the page is warm; TrayCard (TrayMenuWin.ahk) stays the native
; card and the fallback, and keeps the menu content (MainSpec / SubSpec), so both cards offer the same items.
;
; The host lays every card out in CSS pixels with fixed row heights, so it knows each row's rectangle without
; asking the page. The overlay never takes focus: the arrow keys, Enter and Esc come from TrayCard's own HotIf
; hotkeys (routed here while this card is open), the mouse is polled, a click is a press and release on the
; same row, and a press outside the cards closes them.

class WebTray {
	static ov := "", isOpen := false, cards := [], hover := "", hoverSince := 0, sel := ""
	static rev := 0, origin := [0, 0], bounds := [0, 0, 0, 0], lastMx := -1, lastMy := -1, wasDown := false, pressAt := "", pollFn := "", fg := 0, openedAt := 0
	static W := 280, SubW := 240, Pad := 8, IconH := 62, RuleH := 9, HeadH := 40, RowH := 32, SepH := 9, M := 24
	static WinW := 860, WinH := 980

	static Overlay() {
		if !WebTray.ov {
			WebTray.ov := WebOverlay("tray", "tray/index.html", WebTray.WinW, WebTray.WinH)
			WebTray.ov.On("drawn", WebTray.OnDrawn.Bind(WebTray))
		}
		return WebTray.ov
	}

	static Prewarm(*) => WebTray.Overlay().Prewarm()

	static Use() {
		ov := WebTray.Overlay()
		if !ov.Enabled()
			return false
		if !ov.Ready() {
			if !ov.ctrl && !ov.creating && !ov.failed
				SetTimer(WebTray.Prewarm.Bind(WebTray), -50)
			return false
		}
		return true
	}

	; ---------- layout (CSS pixels) ----------

	; spec as TrayCard.MainSpec / SubSpec -> {level, w, h, rows, lines}; rows carry their own rectangle
	static Layout(spec, level, w) {
		hasGlyphs := Theme.HasIcons()
		gl := (n) => hasGlyphs ? Theme.Icon(n) : ""
		P := WebTray.Pad, rows := [], lines := [], y := P
		if spec.HasProp("icons") {
			n := spec.icons.Length, tile := 50
			gap := (w - 2 * P - n * tile) / (n - 1)
			for i, ic in spec.icons
				rows.Push({kind: "icon", x: P + (i - 1) * (tile + gap), y: y, w: tile, h: WebTray.IconH, fn: ic.fn, sub: ""
					, glyph: gl(ic.glyph), label: ic.label, on: (ic.HasProp("on") && ic.on) ? 1 : 0})
			y += WebTray.IconH
			lines.Push({t: "rule", x: P + 4, y: y + 4, w: w - 2 * P - 8})
			y += WebTray.RuleH
		}
		if spec.HasProp("header") {
			rows.Push({kind: "head", x: P, y: y, w: w - 2 * P, h: WebTray.HeadH, fn: spec.header.fn, sub: "", title: spec.header.title, subText: spec.header.sub})
			y += WebTray.HeadH
		}
		for it in spec.items {
			if it.HasProp("sep") {
				lines.Push({t: "sep", x: P + 6, y: y + 4, w: w - 2 * P - 12})
				y += WebTray.SepH
				continue
			}
			rows.Push({kind: "item", x: P, y: y, w: w - 2 * P, h: WebTray.RowH, fn: it.HasProp("fn") ? it.fn : "", sub: it.HasProp("sub") ? it.sub : ""
				, label: StrReplace(it.label, "&"), key: it.HasProp("key") ? it.key : "", check: it.HasProp("check") ? (it.check ? 1 : 0) : -1})
			y += WebTray.RowH
		}
		return {level: level, w: w, h: y + P, rows: rows, lines: lines, px: 0, py: 0, parentRow: 0, enter: true}
	}

	; ---------- open / close ----------

	static Open(x := "", y := "") {
		if WebTray.isOpen
			WebTray.Close()
		CoordMode("Mouse", "Screen")
		if (x = "")
			MouseGetPos(&x, &y)
		k := WebTray.ov.k
		main := WebTray.Layout(TrayCard.MainSpec(), 0, WebTray.W)
		Theme.WorkAreaAt(x, y, &l, &t, &r, &b)
		w := Round(main.w * k), h := Round(main.h * k)
		px := x - w, py := y - h
		if (px < l)
			px := Min(x, r - w)
		if (py < t)
			py := Min(y, b - h)
		main.px := px, main.py := py
		; one window origin for the whole open, with room for a submenu on either side and above, so the main card
		; never moves inside the window when a submenu opens
		subMax := 0
		for name in ["channels", "tools", "options"]
			subMax := Max(subMax, WebTray.Layout(TrayCard.SubSpec(name), 1, WebTray.SubW).h)
		ox := px - Round((WebTray.SubW + WebTray.M) * k)
		oy := Min(py, b - Round(subMax * k)) - Round(WebTray.M * k)
		WebTray.origin := [ox, oy]
		WebTray.bounds := [l, t, r, b]
		WebTray.cards := [main]
		WebTray.isOpen := true
		WebTray.hover := "", WebTray.sel := "", WebTray.pressAt := ""
		WebTray.wasDown := GetKeyState("LButton", "P") || GetKeyState("RButton", "P")
		WebTray.lastMx := -1, WebTray.lastMy := -1
		WebTray.fg := WinExist("A"), WebTray.openedAt := A_TickCount
		WebTray.ov.MoveTo(ox, oy)
		WebTray.Sync()
		if !WebTray.pollFn
			WebTray.pollFn := WebTray.Poll.Bind(WebTray)
		SetTimer(WebTray.pollFn, 30)
	}

	static Close() {
		if !WebTray.isOpen
			return
		WebTray.isOpen := false
		SetTimer(WebTray.pollFn, 0)
		WebTray.cards := [], WebTray.hover := "", WebTray.sel := ""
		try WebTray.ov.SetRegion([])
		try WebTray.ov.Post("hide")
	}

	static Run(fn) {
		WebTray.Close()
		SetTimer(fn, -10)
	}

	; send the cards; the region opens once the page says they are drawn
	static Sync() {
		ov := WebTray.ov, k := ov.k, o := WebTray.origin
		cards := []
		for c in WebTray.cards {
			rows := []
			for i, r in c.rows {
				m := Map("i", i, "kind", r.kind, "x", r.x, "y", r.y, "w", r.w, "h", r.h)
				switch r.kind {
					case "icon": m["glyph"] := r.glyph, m["label"] := r.label, m["on"] := r.on
					case "head": m["title"] := r.title, m["sub"] := r.subText
					default:
						m["label"] := r.label, m["key"] := r.key, m["check"] := r.check, m["sub"] := r.sub != "" ? 1 : 0
						m["checkGlyph"] := Theme.HasIcons() ? Theme.Icon("check") : "✓"
						m["chevGlyph"] := Theme.HasIcons() ? Theme.Icon("chevron-right") : ">"
				}
				rows.Push(m)
			}
			lines := []
			for ln in c.lines
				lines.Push(Map("t", ln.t, "x", ln.x, "y", ln.y, "w", ln.w))
			cards.Push(Map("x", (c.px - o[1]) / k, "y", (c.py - o[2]) / k, "w", c.w, "h", c.h, "level", c.level
				, "enter", c.enter ? 1 : 0, "rows", rows, "lines", lines))
			c.enter := false
		}
		WebTray.rev += 1
		ov.Post("state", Map("rev", WebTray.rev, "dark", Theme.IsDark ? 1 : 0, "cards", cards, "hover", WebTray.HoverMsg()))
	}

	static OnDrawn(data) {
		if !WebTray.isOpen || !(data is Map) || data["rev"] != WebTray.rev
			return
		ov := WebTray.ov, k := ov.k, o := WebTray.origin, m := Round(WebTray.M * k)
		rects := []
		for c in WebTray.cards
			rects.Push([c.px - o[1] - m, c.py - o[2] - m, Round(c.w * k) + 2 * m, Round(c.h * k) + 2 * m])
		ov.SetRegion(rects)
	}

	static HoverMsg() {
		h := WebTray.hover
		parent := WebTray.cards.Length > 1 ? WebTray.cards[2].parentRow : 0
		return h ? Map("level", h.card.level, "i", h.row, "parent", parent) : Map("level", -1, "i", 0, "parent", parent)
	}

	; ---------- hover, submenus, activation (TrayCard's rules) ----------

	static SetHover(card, idx) {
		h := WebTray.hover
		if (h && h.card == card && h.row = idx)
			return
		WebTray.hover := idx ? {card: card, row: idx} : ""
		WebTray.hoverSince := A_TickCount
		if idx
			WebTray.sel := {card: card, row: idx}
		if (idx && card.level = 0 && WebTray.cards.Length > 1 && WebTray.cards[2].parentRow != idx)
			WebTray.CloseSub()
		WebTray.ov.Post("hover", WebTray.HoverMsg())
	}

	static OpenSub(name, parentIdx) {
		WebTray.CloseSub()
		main := WebTray.cards[1], k := WebTray.ov.k, b := WebTray.bounds
		card := WebTray.Layout(TrayCard.SubSpec(name), 1, WebTray.SubW)
		card.parentRow := parentIdx
		row := main.rows[parentIdx]
		w := Round(card.w * k), h := Round(card.h * k)
		px := main.px + Round(main.w * k) - Round(4 * k)
		if (px + w > b[3])
			px := main.px - w + Round(4 * k)
		py := main.py + Round((row.y - WebTray.Pad) * k)
		if (py + h > b[4])
			py := b[4] - h
		card.px := px, card.py := py
		WebTray.cards.Push(card)
		WebTray.Sync()
	}

	static CloseSub() {
		if (WebTray.cards.Length < 2)
			return
		sub := WebTray.cards.Pop()
		if (WebTray.hover && WebTray.hover.card == sub)
			WebTray.hover := ""
		if (WebTray.sel && WebTray.sel.card == sub)
			WebTray.sel := ""
		WebTray.Sync()
	}

	static Activate(card, idx) {
		row := card.rows[idx]
		if (row.sub != "") {
			WebTray.OpenSub(row.sub, idx)
			WebTray.SetHover(WebTray.cards[2], 1)
			return
		}
		if row.fn
			WebTray.Run(row.fn)
	}

	; the card and row under a screen point: {card, row} (row 0 between rows), or "" outside every card
	static HitTest(mx, my) {
		k := WebTray.ov.k
		loop WebTray.cards.Length {
			c := WebTray.cards[WebTray.cards.Length - A_Index + 1]   ; the submenu sits on top
			cx := (mx - c.px) / k, cy := (my - c.py) / k
			if (cx < 0 || cy < 0 || cx >= c.w || cy >= c.h)
				continue
			for i, r in c.rows
				if (cx >= r.x && cx < r.x + r.w && cy >= r.y && cy < r.y + r.h)
					return {card: c, row: i}
			return {card: c, row: 0}
		}
		return ""
	}

	static Poll(*) {
		if !WebTray.isOpen
			return
		; focus moved away (Alt+Tab, a hotkey): close, so the menu keys stop being taken. The first half second only
		; follows the foreground, because clicking the tray icon can settle activation just after the open.
		fg := WinExist("A")
		if (A_TickCount - WebTray.openedAt < 500)
			WebTray.fg := fg
		else if (fg != WebTray.fg) {
			WebTray.Close()
			return
		}
		CoordMode("Mouse", "Screen")
		MouseGetPos(&mx, &my)
		hit := WebTray.HitTest(mx, my)
		down := GetKeyState("LButton", "P") || GetKeyState("RButton", "P")
		if (down && !WebTray.wasDown) {          ; press
			WebTray.wasDown := true
			if !hit {
				WebTray.Close()
				return
			}
			WebTray.pressAt := hit
		} else if (!down && WebTray.wasDown) {   ; release: a click when it lands on the row it was pressed on
			WebTray.wasDown := false
			p := WebTray.pressAt, WebTray.pressAt := ""
			if (p && hit && p.card == hit.card && p.row = hit.row && hit.row) {
				WebTray.Activate(hit.card, hit.row)
				return
			}
		}
		moved := (mx != WebTray.lastMx || my != WebTray.lastMy)
		WebTray.lastMx := mx, WebTray.lastMy := my
		if moved {   ; keyboard selection stays until the mouse moves again, like a system menu
			if !hit {
				if WebTray.hover
					WebTray.SetHover(WebTray.cards[1], 0)
			} else
				WebTray.SetHover(hit.card, hit.row)
		}
		h := WebTray.hover
		if (h && h.card.level = 0 && h.row && h.card.rows[h.row].sub != "" && A_TickCount - WebTray.hoverSince > 220
			&& (WebTray.cards.Length < 2 || WebTray.cards[2].parentRow != h.row))
			WebTray.OpenSub(h.card.rows[h.row].sub, h.row)
	}

	static Key(k) {
		if !WebTray.cards.Length
			return
		card := WebTray.sel ? WebTray.sel.card : WebTray.cards[WebTray.cards.Length]
		if !WebTray.HasCard(card)
			card := WebTray.cards[WebTray.cards.Length], WebTray.sel := ""
		idx := WebTray.sel ? WebTray.sel.row : 0
		rows := card.rows
		switch k {
			case "Escape":
				if (card.level = 1) {
					pr := card.parentRow
					WebTray.CloseSub()
					WebTray.SetHover(WebTray.cards[1], pr)
				} else
					WebTray.Close()
			case "Down", "Up":
				step := k = "Down" ? 1 : -1
				firstItem := 1
				while (firstItem <= rows.Length && rows[firstItem].kind = "icon")
					firstItem++
				if (idx && rows[idx].kind = "icon")
					i := k = "Down" ? firstItem : idx
				else if (k = "Up" && idx = firstItem && firstItem > 1)
					i := firstItem - 1
				else {
					i := idx ? idx + step : (k = "Down" ? firstItem : rows.Length)
					if (i > rows.Length)
						i := firstItem
					if (i < firstItem)
						i := rows.Length
				}
				WebTray.SetHover(card, i)
			case "Home": WebTray.SetHover(card, 1)
			case "End": WebTray.SetHover(card, rows.Length)
			case "Left":
				if (idx && rows[idx].kind = "icon")
					WebTray.SetHover(card, idx > 1 ? idx - 1 : idx)
				else if (card.level = 1) {
					pr := card.parentRow
					WebTray.CloseSub()
					WebTray.SetHover(WebTray.cards[1], pr)
				}
			case "Right":
				if (idx && rows[idx].kind = "icon")
					WebTray.SetHover(card, (idx < rows.Length && rows[idx + 1].kind = "icon") ? idx + 1 : idx)
				else if (idx && rows[idx].sub != "")
					WebTray.Activate(card, idx)
			case "Enter", "Space":
				if idx
					WebTray.Activate(card, idx)
		}
	}

	static HasCard(card) {
		for c in WebTray.cards
			if (c == card)
				return true
		return false
	}
}

; Lives here, not in WebHost.ahk, because it names every web class and tests include WebHost.ahk alone.
; Runs first when Clipnik exits or restarts (registered with OnExit(..., -1) at startup): closes every WebView2
; controller while the message loop still runs. Left to the end of the script, releasing them can wait on the
; browser processes with nobody pumping messages, and the old instance then never closes ("Could not close the
; previous instance").
WebUi_Shutdown(*) {
	ctrls := []
	try ctrls.Push(WebRing.ctrl)
	for ov in [WebCard.ov, WebToast.ov, WebTray.ov]
		try ctrls.Push(ov.ctrl)
	for hwnd, h in WebHost.hosts
		try ctrls.Push(h.ctrl)
	for c in ctrls {
		if !IsObject(c)
			continue
		try c.IsVisible := false
		try c.Close()
	}
	try WebRing.ctrl := ""
	for ov in [WebCard.ov, WebToast.ov, WebTray.ov]
		try ov.ctrl := "", ov.core := ""
	for hwnd, h in WebHost.hosts
		try h.ctrl := "", h.core := ""
	return 0   ; never cancels the exit
}
