; WebSettings.ahk - SPIKE: the Settings window as a Knurl web page (ui/settings/) in a WebHost.
;
; Used only with [Advanced] RingRenderer=web: SettingsWin.Open() hands over to WebSettings.Open() then, and the
; native window stays the default and the fallback. Nothing about what is saved changes: the page sends its values
; on OK / Apply, Collect() turns them into the same Map SettingsWin.Collect() builds, and the same save_Settings(),
; load_Settings(), validate_Settings() and trayMenu(1) run.
;
; The host keeps what the page can't do itself: hotkey recording (the same InputHook as the native window, with
; Clipnik's own hotkeys suspended), the working copy of the rules (edited in the native RuleDialog), the color
; picker, the Ignored windows dialog, Help and the folder link. Every modal dialog runs from a timer, after the
; WebView's message handler has returned.
;
; Page -> host: ok {values, dirty}, apply {values}, cancel, rec {key}, recStop, rule {op, i, on}, pick {hex},
;               ignored, help, folder
; Host -> page: load {pages, footer, labels}, hotkey {key, rec, show, changed}, rules {rows, sel}, accent {hex},
;               saved

class WebSettings {
	static host := ""
	static rules := []            ; working copy of Rules.List, edited until Apply/OK
	static hk := Map()            ; key -> AHK hotkey string behind a recorder field
	static rec := "", recKey := "", recMods := Map(), wasSuspended := 0
	static page := "general"

	static Enabled() {
		global ini_ringRenderer
		return IsSet(ini_ringRenderer) && ini_ringRenderer = "web" && WebHost.Available()
	}

	static Instance() {
		global PROGNAME, TXT
		if !WebSettings.host {
			h := WebHost(PROGNAME " " TXT.SET__name, "settings/index.html", "Settings")
			h.g.Opt("+MinSize720x520")
			h.OnMessage(WebSettings_OnMessage)
			h.OnClose(WebSettings_OnClose)
			WebSettings.host := h
			Theme.OnChange(WebSettings_Caption)   ; after WebHost's own handler, which repaints the caption in the accent
		}
		return WebSettings.host
	}

	static Open() {
		h := WebSettings.Instance()
		if h.Visible {
			try WinActivate(h.g.Hwnd)
			return
		}
		WebSettings.rules := []
		for r in Rules.List
			WebSettings.rules.Push(r.Clone())
		h.Post("load", WebSettings.Spec())
		WebSettings.SendRules()
		WebSettings_Caption()
		if h.Show("w840 h640")
			h.Focus()
	}

	static Close() {
		WebSettings.StopRec()
		if (WebSettings.host && WebSettings.host.Visible)
			WebSettings.host.Hide()
		EmptyMem()
	}

	; ---------- what the page shows ----------

	static Row(t, key, label, hint := "", tip := "") => Map("t", t, "key", key, "label", label, "hint", hint, "tip", tip)

	static Check(key, label, v, hint := "", tip := "") {
		r := WebSettings.Row("check", key, label, hint, tip)
		r["v"] := v ? 1 : 0
		return r
	}

	static Num(key, label, v, min, max, hint := "", tip := "") {
		r := WebSettings.Row("num", key, label, hint, tip)
		r["v"] := "" v, r["min"] := min, r["max"] := max
		return r
	}

	; opts: [[value, label], ...]
	static Choice(key, label, opts, v, hint := "", tip := "") {
		r := WebSettings.Row("select", key, label, hint, tip)
		list := []
		for o in opts
			list.Push(Map("v", o[1], "label", o[2]))
		r["opts"] := list, r["v"] := v
		return r
	}

	static Text(key, label, v, hint := "", tip := "") {
		r := WebSettings.Row("text", key, label, hint, tip)
		r["v"] := "" v
		return r
	}

	static Hotkey(key, label, v, hint := "", tip := "") {
		global TXT
		WebSettings.hk[key] := v
		r := WebSettings.Row("hotkey", key, label, hint, tip ? tip : TXT.SET_T_record)
		r["show"] := WebSettings.HkShow(key), r["empty"] := v = "" ? 1 : 0
		return r
	}

	static Section(text) => Map("t", "section", "label", text)

	static HkShow(key) {
		global TXT
		v := WebSettings.hk.Has(key) ? WebSettings.hk[key] : ""
		return v = "" ? TXT.SET_clickToRecord : HParse_Rev(v)
	}

	static Spec() {
		global
		local pages, rows, sel, lst, k, v, themes, prios, p, i, icon, pos
		WebSettings.hk := Map()
		icon := (n) => Theme.HasIcons() ? Theme.Icon(n) : ""
		pages := []

		; General
		lst := [["-original-", "-original-"]], sel := "-original-"
		for k, v in PLUGINS.pformat {
			lst.Push([v["Name"], v["Name"]])
			if (ini_def_pformat == v["Name"])
				sel := v["Name"]
		}
		rows := [WebSettings.Section(TXT.SET_sec_clipboards)
			, WebSettings.Check("limitMaxClips", TXT.SET_limitmaxclips, ini_limitMaxClips, , TXT.SET_T_limitmaxclips)
			, WebSettings.Dep(WebSettings.Num("MaxClips", TXT.SET_maxclips, ini_limitMaxClips ? ini_MaxClips : 20, 1, 1000, , TXT.SET_T_maxclips), "limitMaxClips")
			, WebSettings.Dep(WebSettings.Num("Threshold", TXT.SET_threshold, ini_Threshold, 1, 1000, TXT.SET_thresholdHint, TXT.SET_T_threshold), "limitMaxClips")
			, WebSettings.Section(TXT.SET_sec_pastemode)
			, WebSettings.Check("startSearch", TXT.SET_startSearch, ini_startSearch, , TXT.SET_T_startSearch)
			, WebSettings.Check("PreserveClipPos", TXT.SET_keepactivepos, ini_PreserveClipPos, , TXT.SET_T_keepactivepos)
			, WebSettings.Check("revFormat2def", TXT.SET_revFormat2def, ini_revFormat2def, , TXT.SET_T_revFormat2def)
			, WebSettings.Choice("default_pformat", TXT.SET_pformat, lst, sel, , TXT.SET_T_pformat)
			, WebSettings.Section(TXT.SET_sec_capture)
			, WebSettings.Check("monitorClipboard", TXT.SET_monitorClipboard, ini_monitorClipboard, TXT.SET_monitorHint, TXT.SET_T_monitorClipboard)
			, WebSettings.Check("KeepSession", TXT.SET_keepsession, ini_KeepSession, , TXT.SET_T_keepsession)
			, WebSettings.Check("respectExclusion", TXT.SET_respectExclusion, ini_respectExclusion, TXT.SET_exclusionHint, TXT.SET_T_respectExclusion)]
		pages.Push(Map("id", "general", "title", TXT.SET_general, "icon", icon("settings"), "rows", rows))

		; Clipboard history
		rows := [WebSettings.Num("DaysToStore", TXT.SET_daystostore, ini_DaysToStore, 0, 100000, TXT.SET_daysHint, TXT.SET_T_daystostore)
			, WebSettings.Num("MaxHistory", TXT.SET_maxHistory, ini_MaxHistory, 0, 1000000, TXT.SET_maxHistoryHint, TXT.SET_T_maxHistory)
			, WebSettings.Check("IsImageStored", TXT.SET_images, ini_IsImageStored, , TXT.SET_T_images)
			, WebSettings.Num("Quality", TXT.SET_quality, ini_Quality, 1, 100, TXT.SET_qualityHint, TXT.SET_T_quality)
			, WebSettings.Num("ImageDaysToStore", TXT.SET_imageDays, ini_ImageDaysToStore, 0, 100000, TXT.SET_imageDaysHint, TXT.SET_T_imageDays)
			, WebSettings.Section(TXT.SET_sec_historyWindow)
			, WebSettings.Check("history_partial", TXT.SET_partial, history_partial)
			, WebSettings.Check("HisCloseOnInstaPaste", TXT.SET_closeOnInstaPaste, ini_HisCloseOnInstaPaste)
			, WebSettings.Check("instapasteWritesClipboard", TXT.SET_instapasteWritesClipboard, ini_instapasteWritesClipboard)]
		pages.Push(Map("id", "history", "title", TXT.SET_cb, "icon", icon("history"), "rows", rows))

		; Shortcuts
		p := WebSettings.Row("pastekey", "pst_k", TXT.SET_pasteMode, TXT.SET_pasteModeHint, TXT.SET_T_pst)
		p["v"] := paste_K, p["badge"] := pstKeyName " +"
		rows := [p
			, WebSettings.Hotkey("actmd_k", TXT.SET_actmd, Actionmode_K, , TXT.SET_T_actmd)
			, WebSettings.Hotkey("hst_k", TXT.HST__name, history_k, , TXT.SET_T_histshort)
			, WebSettings.Hotkey("org_k", TXT.SET_org, chOrg_K, , TXT.SET_org)
			, WebSettings.Hotkey("plugM_k", TXT.PLG__name, pluginManager_K, , TXT.SET_t_plugM)
			, WebSettings.Section(TXT.SET_sec_files)
			, WebSettings.Hotkey("Cfilep_K", TXT._cfilep, Copyfilepath_K, , TXT.SET_T_cfilep)
			, WebSettings.Hotkey("Cfolderp_K", TXT._cfolderp, Copyfolderpath_K, , TXT.SET_T_cfolderp)
			, WebSettings.Hotkey("Cfiled_K", TXT._cfiled, Copyfiledata_K, , TXT.SET_T_cfiled)
			, WebSettings.Section(TXT.SET_sec_capture)
			, WebSettings.Hotkey("hldClip_K", TXT.SET_holdclip, holdClip_K, , TXT.SET_T_holdclip)
			, WebSettings.Hotkey("onetime_k", TXT._ot, onetime_K, TXT.SET_onetimeHint)]
		pages.Push(Map("id", "shortcuts", "title", TXT.SET_shortcuts, "icon", icon("keyboard"), "rows", rows))

		; Channels
		p := WebSettings.Row("button", "ignored", TXT.IGN__name, TXT.SET_ignoredHint)
		p["btn"] := TXT.SET_manage
		rows := [WebSettings.Hotkey("pitswp_k", TXT._pitswp, pitswap_K, TXT.SET_pitswapHint, TXT.SET_T_pitswp)
			, WebSettings.Section(TXT.SET_sec_ignored), p]
		pages.Push(Map("id", "channels", "title", TXT.SET_channels, "icon", icon("layout-grid"), "rows", rows))

		; Rules
		p := WebSettings.Row("rules", "rules", "", TXT.SET_rulesHint)
		p["cols"] := [TXT.SET_ruleWhen, TXT.SET_ruleThen]
		p["btns"] := Map("add", TXT.SET_ruleAdd, "edit", TXT.SET_ruleEdit, "remove", TXT.SET_ruleRemove, "up", TXT.SET_ruleUp, "down", TXT.SET_ruleDown)
		pages.Push(Map("id", "rules", "title", TXT.SET_rules, "icon", icon("zap"), "rows", [p]))

		; Appearance
		themes := Map("system", 1, "dark", 1, "light", 1)
		p := WebSettings.Row("accent", "accent", TXT.SET_accent, TXT.SET_accentHint)
		p["mode"] := ini_accent ? "custom" : "windows"
		p["hex"] := ini_accent ? ini_accent : Format("{:06X}", Theme.WindowsAccent)
		p["win"] := Format("{:06X}", Theme.WindowsAccent)
		p["opts"] := [Map("v", "windows", "label", TXT.SET_accentWindows), Map("v", "custom", "label", TXT.SET_accentCustom)]
		p["pick"] := TXT.SET_pick
		pos := WebSettings.Row("pos", "pos", TXT.SET_pinnedPosition, TXT.SET_pinnedHint)
		pos["x"] := "" ini_pstMode_X, pos["y"] := "" ini_pstMode_Y, pos["btn"] := TXT.SET_useCursor
		rows := [WebSettings.Choice("Style", TXT.SET_style, [["classic", TXT.SET_styleClassic], ["knurl", TXT.SET_styleKnurl], ["plate", TXT.SET_stylePlate]], ini_style = "plate" ? "plate" : ini_style = "knurl" ? "knurl" : "classic", TXT.SET_styleHint)
			, WebSettings.Choice("Theme", TXT.SET_theme, [["system", TXT.SET_theme_system], ["dark", TXT.SET_theme_dark], ["light", TXT.SET_theme_light]], themes.Has(ini_theme) ? ini_theme : "system")
			, p
			, WebSettings.Choice("MenuStyle", TXT.SET_menuStyle, [["ring", TXT.SET_menuRing], ["list", TXT.SET_menuList]], ini_menuStyle = "list" ? "list" : "ring", TXT.SET_menuStyleHint)
			, WebSettings.Section(TXT.SET_sec_notifications)
			, WebSettings.Check("IsMessage", TXT.SET_ismessage, ini_IsMessage, , TXT.SET_T_ismessage)
			, WebSettings.Choice("ToastPosition", TXT.SET_toastPosition, [["cursor", TXT.SET_toastCursor], ["bottomright", TXT.SET_toastBottomRight]], ini_toastPosition = "bottomright" ? "bottomright" : "cursor")
			, WebSettings.Check("copyBeep", TXT.SET_copybeep, ini_CopyBeep, , TXT.SET_T_copybeep)
			, WebSettings.Num("beepFrequency", TXT.SET_beepFrequency, beepFrequency, 37, 32767)
			, WebSettings.Check("Show_pasting_tip", TXT.SET_showPastingTip, ini_showPastingTip)
			, WebSettings.Section(TXT.SET_sec_pasteCard)
			, pos]
		pages.Push(Map("id", "appearance", "title", TXT.SET_appearance, "icon", icon("palette"), "rows", rows))

		; Advanced
		prios := ["L", "B", "N", "A", "H"], sel := "N"
		for i, v in prios
			if (v = SubStr(ini_priority, 1, 1))
				sel := v
		rows := [WebSettings.Check("is_duplicate_copied", TXT.SET_duplicateCopies, ini_is_duplicate_copied)
			, WebSettings.Text("cut_equalto_delete", TXT.SET_cutIsDelete, cut_is_delete_windows, TXT.SET_cutIsDeleteHint)
			, WebSettings.Check("winClipjump", TXT.SET_winClipjump, ini_winClipjump, , TXT.SET_T_winClipjump)
			, WebSettings.Hotkey("windows_copy_shortcut", TXT.SET_winCopyShortcut, windows_copy_k, TXT.SET_winShortcutHint)
			, WebSettings.Hotkey("windows_cut_shortcut", TXT.SET_winCutShortcut, windows_cut_k)
			, WebSettings.Check("WinForPasteMode", TXT.SET_winForPasteMode, ini_winForPasteMode)
			, WebSettings.Check("SearchUsesWindow", TXT.SET_searchUsesWindow, ini_searchUsesWindow, TXT.SET_searchUsesWindowHint)
			, WebSettings.Section(TXT.SET_sec_editors)
			, WebSettings.Text("default_editor", TXT.SET_textEditor, ini_defEditor)
			, WebSettings.Text("default_image_editor", TXT.SET_imageEditor, ini_defImgEditor)
			, WebSettings.Text("default_vector_editor", TXT.SET_vectorEditor, ini_defVectorEditor, "", TXT.SET_T_vectorEditor)
			, WebSettings.Section(TXT.SET_sec_system)
			, WebSettings.Check("RunAtStartup", TXT.TRY_startup, isRunAtStartup())
			, WebSettings.Choice("Priority", TXT.SET_priority, [["L", TXT.SET_prio_L], ["B", TXT.SET_prio_B], ["N", TXT.SET_prio_N], ["A", TXT.SET_prio_A], ["H", TXT.SET_prio_H]], sel)
			, WebSettings.Check("RAM_Flush", TXT.SET_ramFlush, ini_ram_flush)]
		pages.Push(Map("id", "advanced", "title", TXT.SET_advancedPage, "icon", icon("sliders-horizontal"), "rows", rows))

		return Map("pages", pages, "page", WebSettings.page, "dark", Theme.IsDark ? 1 : 0
			, "labels", Map("ok", "OK", "cancel", TXT.SET_cancel, "apply", TXT.SET_apply, "help", TXT.TRY_help, "folder", TXT.SET_openFolder, "pressKeys", TXT.SET_pressKeys))
	}

	static Dep(row, key) {
		row["dep"] := key
		return row
	}

	; ---------- saving ----------

	; the page's values -> the Map SettingsWin.Collect() builds, key for key
	static Collect(p) {
		v := Map()
		v.CaseSense := "Off"
		get := (k, d := "") => (p is Map && p.Has(k)) ? p[k] : d
		for k in ["limitMaxClips", "IsMessage", "copyBeep", "KeepSession", "IsImageStored", "startSearch", "PreserveClipPos", "revFormat2def"
			, "monitorClipboard", "respectExclusion", "history_partial", "HisCloseOnInstaPaste", "instapasteWritesClipboard", "Show_pasting_tip"
			, "is_duplicate_copied", "winClipjump", "WinForPasteMode", "SearchUsesWindow", "RAM_Flush", "RunAtStartup"]
			v[k] := get(k, 0) ? 1 : 0
		for k in ["MaxClips", "Threshold", "Quality", "DaysToStore", "MaxHistory", "ImageDaysToStore", "beepFrequency"]
			v[k] := RegExReplace(String(get(k)), "\D")           ; the native fields are Number edits
		for k in ["default_pformat", "cut_equalto_delete", "default_editor", "default_image_editor", "default_vector_editor", "pstMode_X", "pstMode_Y"]
			v[k] := String(get(k))
		v["pst_k"] := SubStr(Trim(StrUpper(String(get("pst_k"))), "ESCXZAFH `t"), 1, 1)
		for k, hv in WebSettings.hk
			v[k] := hv
		pick := (k, allowed, d) => WebSettings.OneOf(String(get(k)), allowed, d)
		v["Style"] := pick("Style", ["classic", "knurl", "plate"], "knurl")
		v["Theme"] := pick("Theme", ["system", "dark", "light"], "system")
		hex := String(get("accentHex"))
		v["Accent"] := (get("accentMode") = "custom" && Theme.ValidHex(hex)) ? StrUpper(hex) : ""
		v["ToastPosition"] := pick("ToastPosition", ["cursor", "bottomright"], "cursor")
		v["MenuStyle"] := pick("MenuStyle", ["ring", "list"], "ring")
		v["Priority"] := pick("Priority", ["L", "B", "N", "A", "H"], "N")
		v["Rules"] := WebSettings.rules
		return v
	}

	static OneOf(s, allowed, d) {
		for a in allowed
			if (s == a)
				return a
		return d
	}

	static Save(values) {
		WebSettings.StopRec()
		save_Settings(WebSettings.Collect(values))
		load_Settings(), validate_Settings()
		trayMenu(1)
	}

	; ---------- rules ----------

	static SendRules(sel := 0) {
		rows := []
		for r in WebSettings.rules {
			d := Rules.Describe(r)
			rows.Push(Map("on", r["on"] ? 1 : 0, "when", d[1], "then", d[2]))
		}
		WebSettings.host.Post("rules", Map("rows", rows, "sel", sel))
	}

	; toggle / remove / up / down answer at once; add and edit open the native dialog from a timer
	static RuleOp(d) {
		op := d["op"], i := d.Has("i") ? Integer(d["i"]) : 0, n := WebSettings.rules.Length
		switch op {
			case "toggle":
				if (i >= 1 && i <= n)
					WebSettings.rules[i]["on"] := d["on"] ? 1 : 0
			case "remove":
				if (i < 1 || i > n)
					return
				WebSettings.rules.RemoveAt(i)
				WebSettings.SendRules(Min(i, WebSettings.rules.Length))
			case "up", "down":
				j := i + (op = "up" ? -1 : 1)
				if (i < 1 || i > n || j < 1 || j > n)
					return
				t := WebSettings.rules[i], WebSettings.rules[i] := WebSettings.rules[j], WebSettings.rules[j] := t
				WebSettings.SendRules(j)
			case "add":
				SetTimer(WebSettings_RuleDialog.Bind(0), -1)
			case "edit":
				if (i >= 1 && i <= n)
					SetTimer(WebSettings_RuleDialog.Bind(i), -1)
		}
	}

	; ---------- hotkey recording (the same InputHook as SettingsWin) ----------

	static StartRec(key) {
		global TXT
		WebSettings.StopRec()
		if !WebSettings.hk.Has(key)
			return
		WebSettings.recKey := key
		WebSettings.wasSuspended := A_IsSuspended
		Suspend(true)
		ih := InputHook("")
		ih.KeyOpt("{All}", "N S")
		ih.KeyOpt("{LCtrl}{RCtrl}{LShift}{RShift}{LAlt}{RAlt}{LWin}{RWin}", "-S")
		ih.OnKeyDown := WebSettings_RecKey
		ih.OnKeyUp := WebSettings_RecKeyUp
		WebSettings.recMods := Map()
		ih.Start()
		WebSettings.rec := ih
		WebSettings.host.Post("hotkey", Map("key", key, "rec", 1, "show", TXT.SET_pressKeys))
	}

	static StopRec(changed := false) {
		if !WebSettings.rec
			return
		try WebSettings.rec.Stop()
		WebSettings.rec := ""
		if !WebSettings.wasSuspended
			Suspend(false)
		key := WebSettings.recKey
		WebSettings.recKey := ""
		if key
			WebSettings.host.Post("hotkey", Map("key", key, "rec", 0, "show", WebSettings.HkShow(key)
				, "empty", WebSettings.hk[key] = "" ? 1 : 0, "changed", changed ? 1 : 0))
	}

	static IsModifier(vk) => (vk >= 16 && vk <= 18) || vk = 91 || vk = 92 || (vk >= 160 && vk <= 165)

	static ModDown(vk) => WebSettings.recMods.Has(vk) && WebSettings.recMods[vk]

	static RecordKey(vk, sc) {
		if WebSettings.IsModifier(vk) {
			WebSettings.recMods[vk] := true
			return
		}
		key := WebSettings.recKey
		name := GetKeyName(Format("vk{:X}sc{:X}", vk, sc))
		md := WebSettings.ModDown.Bind(WebSettings)
		m := ((md(17) || md(162) || md(163)) ? "^" : "") ((md(16) || md(160) || md(161)) ? "+" : "") ((md(18) || md(164) || md(165)) ? "!" : "") ((md(91) || md(92)) ? "#" : "")
		if (m = "" && vk = 27) {                   ; Esc: keep the old value
			WebSettings.StopRec()
			return
		}
		if (m = "" && (vk = 8 || vk = 46))         ; Backspace / Delete: clear
			WebSettings.hk[key] := ""
		else
			WebSettings.hk[key] := m (StrLen(name) = 1 ? StrLower(name) : name)
		WebSettings.StopRec(true)
	}
}

; ---------- event handlers (plain functions so Bind() works everywhere) ----------

WebSettings_OnMessage(cmd, data, host) {
	global TXT
	switch cmd {
		case "ready":   ; WebHost re-applies the theme on ready, which paints the caption in the accent again
			WebSettings_Caption()
		case "ok":
			if (data is Map && data.Has("dirty") && data["dirty"])
				WebSettings.Save(data["values"])
			WebSettings.Close()
		case "apply":
			if (data is Map && data.Has("values"))
				WebSettings.Save(data["values"])
			WebHost.Log("settings: applied, Theme.Mode=" Theme.Mode " IsDark=" Theme.IsDark)
			host.Post("saved", Map("dark", Theme.IsDark ? 1 : 0))   ; the page follows a theme change even if the theme message is missed
		case "cancel":
			WebSettings.Close()
		case "page":
			WebSettings.page := String(data)
		case "rec":
			WebSettings.StartRec(data is Map ? data["key"] : String(data))
		case "recStop":
			WebSettings.StopRec()
		case "rule":
			if (data is Map && data.Has("op"))
				WebSettings.RuleOp(data)
		case "pick":
			SetTimer(WebSettings_Pick.Bind(data is Map && data.Has("hex") ? String(data["hex"]) : ""), -1)
		case "ignored":
			SetTimer(() => IgnoredWindowsWin.Open(WebSettings.host.g), -1)
		case "help":
			SetTimer(() => HelpWin.Open("reference-settings"), -1)
		case "folder":
			Run('explorer.exe "' A_WorkingDir '"')
	}
}

; the title bar in the Knurl (or Plate) chrome color instead of the accent (Windows 11; older Windows ignores it)
WebSettings_Caption(*) {
	if !WebSettings.host
		return
	hwnd := WebSettings.host.g.Hwnd
	; COLORREF 0x00BBGGRR: chrome, caption text, border (Knurl dark / light)
	if (WebHost.Style() = "plate")
		c := Theme.IsDark ? [0x201D1C, 0xC8C4C1, 0x100F0E] : [0xD9D8D6, 0x3F3B39, 0xAFACA9]
	else
		c := Theme.IsDark ? [0x1C1817, 0xC3BCB8, 0x13100F] : [0xEBE8E6, 0x463F3B, 0xCCC7C4]
	try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 35, "UInt*", c[1], "UInt", 4)   ; DWMWA_CAPTION_COLOR
	try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 36, "UInt*", c[2], "UInt", 4)   ; DWMWA_TEXT_COLOR
	try DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hwnd, "UInt", 34, "UInt*", c[3], "UInt", 4)   ; DWMWA_BORDER_COLOR
}

WebSettings_OnClose() {
	WebSettings.StopRec()
	EmptyMem()
}

WebSettings_RuleDialog(i) {
	if !WebSettings.host || !WebSettings.host.Visible
		return
	r := RuleDialog.Open(WebSettings.host.g, i ? WebSettings.rules[i] : Rules.New())
	if (r = "")
		return
	if i
		WebSettings.rules[i] := r
	else
		WebSettings.rules.Push(r), i := WebSettings.rules.Length
	WebSettings.SendRules(i)
	WebSettings.host.Post("dirty")
}

WebSettings_Pick(hex) {
	rgb := Theme.PickColor(Theme.ValidHex(hex) ? Integer("0x" hex) : Theme.WindowsAccent, WebSettings.host.g.Hwnd)
	if (rgb = "")
		return
	WebSettings.host.Post("accent", Map("hex", Format("{:06X}", rgb)))
}

WebSettings_RecKey(ih, vk, sc) {
	WebSettings.RecordKey(vk, sc)
}

WebSettings_RecKeyUp(ih, vk, sc) {
	if WebSettings.IsModifier(vk)
		WebSettings.recMods[vk] := false
}
