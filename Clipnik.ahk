/*
	Clipnik, a fork of Clipjump

	Copyright 2013-15 Avi Aryan
	Modifications copyright 2026 mpeutz: ported to AutoHotkey v2 and extended.

	Licensed under the Apache License, Version 2.0 (the "License");
	you may not use this file except in compliance with the License.
	You may obtain a copy of the License at

	http://www.apache.org/licenses/LICENSE-2.0

	Unless required by applicable law or agreed to in writing, software
	distributed under the License is distributed on an "AS IS" BASIS,
	WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
	See the License for the specific language governing permissions and
	limitations under the License.
*/

;@Ahk2Exe-SetName Clipnik
;@Ahk2Exe-SetDescription Clipnik
;@Ahk2Exe-SetVersion 1.0
;@Ahk2Exe-SetCopyright Avi Aryan, mpeutz
;@Ahk2Exe-SetOrigFilename Clipnik.exe

#Requires AutoHotkey v2.0
#Warn All, StdOut
#Warn Unreachable, Off   ; class definitions after the auto-execute return are hoisted; the warning is spurious
SetWorkingDir A_ScriptDir
#SingleInstance Force
#ClipboardTimeout 0              ;keeping this value low as I already check for OpenClipboard in OnClipboardChange label
CoordMode "Mouse", "Screen"
CoordMode "ToolTip", "Screen"
FileEncoding "UTF-8"
ListLines false
KeyHistory 0
A_HotkeyInterval := 1000
A_MaxHotkeysPerInterval := 1000
SendMode "Event"          ; v1 default; paste-mode timing was tuned against it
SetTitleMatchMode 1       ; v1 default (prefix match)

global ini_LANG := "", H_Compiled := RegExMatch(SubStr(A_AhkPath, InStr(A_AhkPath, "\", , -1) + 1), "iU)^(Clipnik).*(\.exe)$") && (!A_IsCompiled) ? 1 : 0
global mainIconPath := H_Compiled || A_IsCompiled ? A_AhkPath : "icons/icon.ico"

/*
**********************
PROGRAM VARIABLES
**********************
*/

global PROGNAME := "Clipnik"
global VERSION := "1.0"
global CONFIGURATION_FILE := "settings.ini"

; registry of Gui objects keyed by the v1 gui names (History, Settings, chOrg, ...)
global CJGUI := Map()
; storage for dynamically created variables (customizer, API.setVar)
global STORE := CJMap()

ini_LANG := ini_read("System", "lang")
if !ini_LANG
	ini_LANG := "english"
global TXT := Translations_load("languages/" ini_LANG ".txt") 		;Load translations

global AUTHOR := "mpeutz"
global ORIGINAL_AUTHOR := "Avi Aryan", AUTHOR_PAGE := "https://github.com/aviaryan/Clipjump"   ; the project this fork continues

global MSG_TRANSFER_COMPLETE := ""
 , MSG_CLIPJUMP_EMPTY := ""
 , MSG_ERROR := ""
 , MSG_MORE_PREVIEW := ""
 , MSG_PASTING := ""
 , MSG_DELETED := ""
 , MSG_ALL_DELETED := ""
 , MSG_CANCELLED := ""
 , MSG_FIXED := ""
 , MSG_HISTORY_PREVIEW_IMAGE := ""
 , MSG_FILE_PATH_COPIED := ""
 , MSG_FOLDER_PATH_COPIED := ""
; Translations_fixglobalVars() runs after the global declarations below (see "GET THE PROGRAM WORKING")

;History Tool
global hidden_date_no := 4, history_w := "", history_partial := 1 ;start off with partial=1 <> much better
global GHICON_PATH := A_ScriptDir "\icons\lucide.ttf"
global DBPATH := "cache\data.db"

/*
****************
BASIC STRUCTURE
****************
*/

; v1 registered its OnClipboardChange label at load time; the clip loader below relies on the callback being live

;Creating Storage Directories
DirCreate("cache")
DirCreate("cache/clips")
DirCreate("cache/thumbs")
DirCreate("cache/history")
try FileSetAttrib("-H", A_WorkingDir "\cache")

;Init Non-Ini Configurations
try FileDelete(A_Temp "/clipnikcom.txt")


/*
*********
VARIABLES
*********
*/
MonitorGetWorkArea(, &templeft, &temptop, &tempright, &tempbottom)
global WORKINGHT := tempbottom - temptop, restoreCaller := 0, startUpComplete := 0

;Global Inits
global CN := CJMap(), CUSTOMS := CJMap(), CDS := CJMap(), CPS := CJMap(), SEARCHOBJ := CJMap(), HISTORYOBJ := CJMap(), TOTALCLIPS := "", ACTIONMODE := CJMap(), PLUGINS := CJMap()
global cut_is_delete_windows := "XLMAIN QWidget" 			;excel, kingsoft office
global CURSAVE := 0, TEMPSAVE := 0, LASTCLIP := "", LASTFORMAT := "", Islastformat_Changed := 1, IScurCBACTIVE := 0, curPformat := "", curPfunction := "", curPisPreviewable := 0, LASTKIND := ""
global NOINCOGNITO := 1, historyOffByDays := 0, SPM := CJMap(), protected_DoBeep := 1
global LOCK := CJMap()   ; ACTIVE, ih (InputHook), keys (vk -> action), target (hwnd at lock time), suspended
global pastemodekey := CJMap(), spmkey := CJMap()
global windows_copy_k := "", windows_cut_k := "", ini_OpenAllChbyDef := 0, pstIdentifier := "^", pstKeyName := (pstIdentifier == "^") ? "Ctrl" : "LWin"

;Initailizing Common Global Variables
global CALLER_STATUS := 1, CLIPJUMP_STATUS := 1
global CALLER := CALLER_STATUS := 1, IN_BACK := 0, MULTIPASTE := 0, PASTEMODE_ACT := 0
global CLIP_ACTION := "", ONCLIPBOARD := 1, ISACTIVEEXCEL := 0, HASCOPYFAILED := 0, ctrlRef := ""		;specific purpose global vars
global wasManualClipboard := false
global LASTIMAGETICK := 0, IMGW := 0, IMGH := 0
global Options_Tray := Menu(), Tools_Tray := Menu(), Maintanence_Tray := Menu()

;Global Ini declarations
global ini_IsImageStored := "", ini_Quality := "", ini_MaxClips := "", ini_Threshold := "", ini_isMessage := "", CopyMessage := "", ini_DaysToStore := ""
global ini_MaxHistory := "", ini_ImageDaysToStore := ""
		, Copyfolderpath_K := "", Copyfilepath_K := "", Copyfiledata_K := "", onetime_K := "", paste_k := "", actionmode_k := "", ini_is_duplicate_copied := "", ini_formatting := ""
		, ini_CopyBeep := "", beepFrequency := "", ignoreWindows := "", ini_defEditor := "", ini_defImgEditor := "", ini_defVectorEditor := "", ini_def_Pformat := "", pluginManager_k := "", holdClip_K := "", ini_PreserveClipPos := ""
		, chOrg_K := "", ini_startSearch := "", ini_revFormat2def := "", ini_pstMode_X := "", ini_pstMode_Y := "", ini_HisCloseOnInstaPaste := "", history_K := "", ini_ram_flush := "", ini_winClipjump := 1
		, ini_monitorClipboard := 0, channel_K := "", pitswap_K := "", ini_Version := ""
		, ini_theme := "system", ini_accent := "", ini_toastPosition := "cursor", ini_menuStyle := "ring", ini_respectExclusion := 1, ini_searchUsesWindow := 0
		, ini_showPastingTip := 0, ini_instapasteWritesClipboard := 0, ini_winForPasteMode := 0, ini_priority := "N", IGNORE_GROUP := "ignoreGroup", ini_prewarmWebViews := 1, ini_ringRenderer := "native", ini_style := "", ini_trayMenu := "card"
global ini_limitMaxClips := "", ini_KeepSession := ""
global new_limitMaxClips := "", new_MaxClips := "", new_Threshold := "", new_Quality := "", new_startSearch := "", new_revFormat2def := "", new_copyBeep := ""
	, new_IsMessage := "", new_KeepSession := "", new_PreserveClipPos := "", new_winClipjump := "", new_default_pformat := "", new_DaysToStore := "", new_IsImageStored := ""
	, pst_K := "", actmd_K := "", hst_K := "", org_K := "", cfilep_K := "", cfolderp_K := "", cfiled_K := "", hldClip_K := "", plugM_K := "", pitswp_K := ""

;State shared between the paste-mode routines (v1 kept these as globals written by labels)
global is_pstMode_active := 0, realActive := 0, realclipno := 0, halfClip := "", fixStatus := "", temp_clipboard := ""
global VAULT := CJMap()   ; ACTIVE, ids (captured when the Vault is entered), i (1-based index into ids)
		, dopop := 0, oldclip_data := "", oldclip_exist := 0, sleeptime := 300, temp_spmWasActive := 0, firstPasteMode := 0
		, jumpClip_sign := 0, lastClipboardTime := 0, prefs_changed := 0, onetimeOn := 0, isnewdb := 0, temp21 := ""
		, editclip_pid := 0, editclip_cancelled := 0, holdclip_continue := 0, matched_pformat := 0
		, __x := "", __y := "", __fontops := "", __fontname := "", emptyvar := "", empty := "", blank := "", ablankvar := ""

Translations_fixglobalVars() ; copymessage will be globalized and fixed in validateSettings()

; v1 label names resolved to functions for customizer "run = label", API.runLabel and action mode
global ACTIONS := CJMap(
	"paste", paste, "moveBack", moveBack, "cancel", cancel, "delete", delete_mode, "cutclip", cutclip, "copyclip", copyclip, "deleteall", deleteall
	, "nativeCopy", nativeCopy, "nativeCut", nativeCut, "Formatting", Formatting, "fixate", fixate, "TogglejumpClip", TogglejumpClip, "AddjumpClip", AddjumpClip
	, "move_to_first", move_to_first, "navigate_to_first", navigate_to_first, "setClipTag", setClipTag, "multiPaste", multiPaste_run, "endPastemode", endPastemode
	, "Ssuspnd", Ssuspnd, "pstMode_Help", pstMode_Help, "channel_up", channel_up, "channel_down", channel_down, "pitSwap", pitSwap, "holdClip", holdClip
	, "actionmode", actionmode_run, "copyFile", copyFile, "copyFolder", copyFolder, "CopyFileData", CopyFileData, "strtup", strtup
	, "oneTime", oneTime, "incognito", incognito, "export", export, "editclip", editclip_pm, "windows_copy", windows_copy, "windows_cut", windows_cut
	, "disable_clipjump", disable_clipjump, "run_searchpm", run_searchpm, "settings", settings, "history", history, "classTool", classTool
	, "plugin_deleteFileFolder", tray_deleteFileFolder, "main", main, "exit", exitClipjump, "reload", reloadClipjump, "reloadCustom", reloadCustom
	, "emptylabel", emptylabel, "keyblocker", keyblocker, "simplePaste", simplePaste, "searchpm", searchpm, "SPM_dispose", SPM_dispose
	, "channelOrganizer", channelOrganizer, "pluginManagerGUI", pluginManagerGui, "help", help
	, "help_actionmode", help_actionmode, "help_pastemode", help_pastemode
	, "Exit_actmd", emptylabel)

/*
***********************
GET THE PROGRAM WORKING
***********************
*/

;Setting up Icons
DirCreate("icons")
try FileInstall("icons\no_history.Ico", "icons\no_history.Ico", 0) 			;Allow users to have their icons
try FileInstall("icons\no_monitoring.ico", "icons\no_monitoring.ico", 0)

;MANAGE PROGRAM UPDATE
ini_Version := IniRead(CONFIGURATION_FILE, "System", "Version", "")

if !FileExist(CONFIGURATION_FILE)
{
	save_default(1)
	; a new install's first start: one quiet note, never a dialog. Not running as administrator is normal; it only
	; means apps that run as administrator cannot receive Clipnik's pastes.
	try TrayTip(TXT.ABT_cjready (A_IsAdmin ? "" : "`n" TXT.ABT_runadmin), "Clipnik", 1)
}
else if (ini_Version != VERSION)
{
	save_default(0) 			;0 corresponds to selective save
	; pick up the plugins this version ships, then restart on them. Not reloadClipjump(): its exit routine would
	; write settings that are not loaded yet and close a history database that is not open yet.
	updatePluginIncludes()
	Reload()
	Sleep 10000 		; to counter race condition
}

; start history
; migrate if needed
global DB := SQLiteDB()
isnewdb := !FileExist(DBPATH) ? 1 : 0
if (!DB.OpenDB(DBPATH))
	MsgBox("some error occured`n" DB.ErrorMsg)

/*
***********************
DEFAULT SETTINGS LOADING
************************
*/
for spmk in StrSplit("Enter|Up|Down|Home", "|")
	spmkey[spmk] := spmk

init_actionmode() ;Initialising Clipnik Channels
initChannels()

/*
********************
LOAD USER SETTINGS
********************
*/
trayMenu() ; before customization and settings as customization can affect tray
;loading Settings
load_Settings(1)
validate_Settings()
loadPlugins()
Transforms.Register()
set_pformat()   ; the default format may be a built-in transform

; ---- modern UI: theme, HUD card, toasts ----
if FileExist(GHICON_PATH)   ; the icon font must be registered before any card is built (Theme caches the font check)
	DllCall("GDI32.DLL\AddFontResourceEx", "Str", GHICON_PATH, "UInt", 0x10, "Int", 0) ; FR_PRIVATE
else
	MsgBox(valueof(TXT.ABT_errorFontIcon), PROGNAME, 16)
Theme.Init(ini_theme, ini_accent)
Theme.OnChange(changeIcon)
changeIcon()   ; the tray icon was set before the theme existed; repaint its ring in the accent
Toast.Position := ini_toastPosition
Hud.Init()
ClipExclusion.Init()
if ini_prewarmWebViews
	SetTimer(WebHost_Prewarm, -3000)
Hud.Web := WebCard, Toast.Web := WebToast   ; SPIKE: web paste card and toasts, also only with RingRenderer=web
Ring.Renderer := WebRing         ; SPIKE: the web ring, used only with [Advanced] RingRenderer=web
if (ini_ringRenderer = "web")
	WebRing.Log("start: RingRenderer=" ini_ringRenderer " (read from " A_ScriptDir "\settings.ini)")   ; SPIKE: proves which setting was picked up
if (ini_ringRenderer = "web") {    ; SPIKE: load the web ring, paste card and toasts before their first use
	SetTimer(WebRing_Prewarm, -200)    ; the ring first: until it is warm (about 1 s) an open falls back to the native ring
	SetTimer(WebCard.Prewarm.Bind(WebCard), -1400)
	SetTimer(WebToast.Prewarm.Bind(WebToast), -1800)
	SetTimer(WebTray.Prewarm.Bind(WebTray), -2400)
}
TrayCard.Init()

loop
{
	if !FileExist("cache/Clips/" A_Index ".avc")
	{
		CURSAVE := A_Index - 1, TEMPSAVE := CURSAVE
		break
	}
}


global CLIPS_dir := "cache/clips"
	, THUMBS_dir := "cache/thumbs"
	, FIXATE_txt := "fixed"
	, NUMBER_ADVANCED := 34 + CN.Total 					;the number stores the line number of ADVANCED section

/*
******************************
MORE SETTINGS A/C USER SETTINGS
******************************
*/

for pmk in StrSplit("a|c|s|z|space|x|e|up|down|f|h|Enter|t|F1|q|b|l", "|")
	pastemodekey[pmk] := pmk
if (pstIdentifier = "#")
	pastemodekey.l := "k" 	; Win+L is the OS lock screen: it cannot be hooked

;Setting Up shortcuts
hkZ((paste_k ? "$" pstIdentifier paste_k : ""), paste)
copyCutShortcuts()
hkZ(Copyfilepath_K, copyFile), hkZ(Copyfolderpath_K, copyFolder)
hkZ(history_K, history)
hkZ(Copyfiledata_K, CopyFileData)
hkZ(onetime_K, oneTime), hkZ(pitswap_K, pitSwap)
hkZ(actionmode_K, actionmode_run), hkZ(pluginManager_k, pluginManagerGui)
hkZ(holdClip_K, holdClip), hkZ(chOrg_K, channelOrganizer)
;more shortcuts
hkZ(windows_copy_k, windows_copy), hkZ(windows_cut_k, windows_cut)

;create Ignore windows group from | separated values
rebuildIgnoreGroup()

/*
*********************
LOAD END-USER CUSTOMIZATIONS
*********************
*/

OnClipboardChange(cjClipboardChanged) 	; after every global above is initialized, before the clips load
loadClipboardDataS()
loadCustomizations()

/*
***************
ERROR HANDLINGS AND
COMPATIBILITY
***************
*/

if (isnewdb == 1) {
	migrateHistory()
}
; also when the file already exists: a first start that stopped between opening the database and the
; migration above leaves an empty data.db, and every later start then failed with "no such table: history"
createHisTable()

historyAddKindColumn()
historyAddImageSizeColumns()
vaultCreateTable()
SetTimer(historyBackfillTick, -4000)   ; classify old rows in small batches after startup

/*
**********
LAST WORDS
**********
*/

fillHISTORYOBJ()
historyCleanup() ;Clean History
SetTimer(historyCleanup, 86400000)   ; and daily after that: a machine left running for weeks never restarts into it
OnMessage(0x4a, Receive_WM_COPYDATA)  ; 0x4a is WM_COPYDATA
; Portable Startup: re-point the shortcut when the folder moved. A Clipjump.lnk from before the rename is
; taken over only when it starts this folder, so another Clipjump install keeps its own shortcut. The same goes
; for Clipnik.lnk: it is re-pointed only when it starts a file that is gone - re-pointing it whenever it existed
; let any second copy (a test copy, another portable install) take over the login shortcut just by starting.
if migrateStartupShortcut()
	setRunAtStartup(true)
else if isRunAtStartup() && !startupShortcutWorks()
{
	FileDelete(A_Startup "\Clipnik.lnk")
	setRunAtStartup(true)
}
EmptyMem()
lastClipboardTime := 0
startUpComplete := 1
OnExit(onExitHandler)
OnExit(WebUi_Shutdown, -1)   ; SPIKE: close the WebView2 controllers before anything else when exiting or restarting

return

;Tooltip No 1 is used for Paste Mode tips, 2 is used for notifications , 3 is used for updates , 4 was the hover tip , 5 is used in Action Mode
;6 used in Class Tool, 7 in API (Plugin) , 8 used in Customizer, 9 used in history tool, 10 in edit clips, 11 in Channel Organizer

;End Of Auto-Execute================================================================================================================

; what the Startup shortcut should launch: the compiled exe, or the launcher for the portable runtime
startupTarget() {
	global H_Compiled
	if (A_IsCompiled || H_Compiled)
		return A_AhkPath
	return FileExist(A_ScriptDir "\Clipnik.cmd") ? A_ScriptDir "\Clipnik.cmd" : A_ScriptFullPath
}

onExitHandler(*) {
	routines_Exit()
	return 0
}

; each clip's text is read from its file: putting every clip on the clipboard to read it back left the user's
; clipboard replaced by whichever clip loaded last
loadClipboardDataS() {
	global
	local fp, R
	API.showTip(TXT.TIP_initMsg)
	loop CN.Total
	{
		fp := "cache\clips" (A_Index - 1 ? A_Index - 1 : "")
		CDS[R := A_Index - 1] := CJMap()
		CPS[R] := ini2Obj(fp "\prefs.ini")
		loop files fp "\*.avc"
			CDS[R][SubStr(A_LoopFileName, 1, -4)] := ClipFile_TextOf(A_LoopFileFullPath)
	}
	API.removeTip()
}

; calls the active paste-format plugin function on text
callPformat(fnName, text) {
	f := FuncByName(fnName)
	return f ? f(text) : text
}

paste(*) {
	global
	Critical "On"
	if WinActive("ahk_group " IGNORE_GROUP)
	{
		Send("^{vk56}")
		return
	}

	CALLER := 0
	if !ctrlRef
		firstPasteMode := 1
	if ini_startSearch && firstPasteMode
		SPM.ACTIVE := 1
	ctrlRef := "pastemode"
	if IN_BACK
		IN_BACK_correction()

	if (TEMPSAVE > CURSAVE) || !TEMPSAVE
		TEMPSAVE := CURSAVE

	if !FileExist(CLIPS_dir "/" TEMPSAVE ".avc")
	{
		if !oldclip_exist
		{
			oldclip_exist := 1
			try oldclip_data := ClipboardAll()
		}

		try trySetClipboard("")
		hkZ(pstIdentifier pastemodekey.up, channel_up), hkZ(pstIdentifier pastemodekey.down, channel_down) 		;activate the 2 keys to jump channels
		PasteModeTooltip("{" CN.Name "} " MSG_CLIPJUMP_EMPTY, 1) 				;No Clip Exists
		SetTimer(ctrlCheck, 50)
	}
	else
	{
		if !oldclip_exist 					;will be false when V is pressed for 1st time
		{
			oldclip_exist := 1
			try oldclip_data := ClipboardAll()
			catch {
				makeClipboardAvailable(0)  						; make clipbboard available in case it is blocked
			}
		}
		else
			IScurCBACTIVE := 0 				;false it when V is pressed for the 2nd time

		if !is_pstMode_active
			hkZ_pasteMode(1), is_pstMode_active := 1

		if VAULT.ACTIVE 				;walking the Vault: V steps its entries and leaves the clip stack where it is
		{
			vaultStep(1)
			SetTimer(ctrlCheck, 50)
			return
		}

		if !IScurCBACTIVE 				;if the current clipboard is not asked for , then only load from file
			try_ClipboardfromFile(A_WorkingDir "/" CLIPS_dir "/" TEMPSAVE ".avc") 	; gets file onto clipboard trying 100 times

		temp_clipboard := tryGetClipboard()  	;gets variable with multiple tries

		fixStatus := fixCheck()
		realclipno := CURSAVE - TEMPSAVE + 1

		if (temp_clipboard != "")
		{
			if StrLen(temp_clipboard) > 200
				halfClip := SubStr(temp_clipboard, 1, 200) "`n`n" MSG_MORE_PREVIEW
			else
				halfClip := temp_clipboard
			if curPisPreviewable
				halfClip := callPformat(curPfunction, halfClip)
		}
		realActive := TEMPSAVE
		PasteModeTooltip(temp_clipboard)
		SetTimer(ctrlCheck, 50)

		TEMPSAVE -= 1
		if (TEMPSAVE == 0)
			TEMPSAVE := CURSAVE
	}
	if ini_startSearch && firstPasteMode
		SetTimer(run_searchpm, -10) 	; dont open in this thrd. critical
	firstPasteMode := 0
}

cjClipboardChanged(DataType) {
	global
	local timeDiff, clipboard_copy, temp_lastformat, returnV
	Critical "On"
	if !ONCLIPBOARD
	{
		ONCLIPBOARD := 1 	; if let blank, the label ends quickly
		return
	}
	ONCLIPBOARD := 1 		;used by paste/or another to identify if OnCLipboard has been breached
	if !startUpComplete 	;if not started, not allow - after onclipboard=1 as the purpose of onc is served
		return
	; check for machine-done clipboard manipulations
	timeDiff := TickCount64() - lastClipboardTime
	lastClipboardTime := TickCount64()
	if (timeDiff < 200) {
		return
	}
	; check monitor clipboard setting
	if (ini_monitorClipboard == 0) {
		if (wasManualClipboard == false) {
			return
		} else {
			wasManualClipboard := false
			SetTimer(manualClipboardTimer, 0)
		}
	}
	; ignore windows
	if WinActive("ahk_group " IGNORE_GROUP)
		return
	; content marked private by the source app (password managers): never record it
	if ini_respectExclusion && CALLER && ClipExclusion.IsExcluded() {
		LASTCLIP := "", LASTFORMAT := ""
		Toast.Show(TXT.TIP_clipExcluded, 1200, "warn", "copy")
		return
	}

	if CALLER
	{
		STORE.CBCaptured := 0
		clipboard_copy := "", returnV := "", temp_lastformat := ""
		if !WinActive("ahk_class XLMAIN") {
			try clipboard_copy := makeClipboardAvailable(), ISACTIVEEXCEL := 0
		} else {
			try clipboard_copy := LASTCLIP, ISACTIVEEXCEL := 1
		}  	;so that Cj doesnt open excel clipboard (for a longer time) and cause problems
		;clipboard_copy = lastclip as to remove duplicate copies in excel , ^x or ^c makes lastclip empty

		if ISACTIVEEXCEL
			isLastFormat_changed := 1                           ;same reason as above
		else
			try isLastFormat_changed := (LASTFORMAT != (temp_lastformat := GetClipboardFormat(0))) ? 1 : 0
		if isLastFormat_changed || (LASTCLIP != clipboard_copy) || (clipboard_copy == "")
			returnV := clipChange(DataType, clipboard_copy)
		LASTFORMAT := temp_lastformat, CLIP_ACTION := returnV ? "" : CLIP_ACTION  		;make CLIP_ACTION empty if copy/cut succeeded else let it be so that if window uses
			;2 transfers like Excel , the demand can be fulfilled
		IScurCBACTIVE := returnV 									;current clipboard is active after new data copied to clipboard SUCCESSFULLY
		if clipPref(CN.NG, CURSAVE, FIXATE_txt)	; not active if the first clip is FIXED
			IScurCBACTIVE := 0
		if !ISACTIVEEXCEL 				;excel has known bugs with AHK and manipulating clipboard *infront* of it will cause errors
			makeClipboardAvailable(0) 						;close clipboard in case it is still opened by clipnik
		STORE.CBCaptured := 1
	}
	else
	{
		LASTFORMAT := WinActive("ahk_class XLMAIN") ? "" : GetClipboardFormat(0)
		if restoreCaller
			restoreCaller := "", CALLER := CALLER_STATUS
		if onetimeOn
		{
			onetimeOn := 0 ;--- To avoid OnClipboardChange label to open this routine [IMPORTANT]
			Sleep 500 ;--- Allows the restore Clipboard Transfer in apps
			CALLER := CALLER_STATUS
			autoTooltip("One Time Stop " TXT.TIP_deactivated, 600, 2)
			changeIcon()
		}
	}
}

; reads a clip preference (fixed / Tags) without auto-creating intermediate objects
clipPref(ch, clip, name) {
	global CPS
	if !IsObject(CPS[ch]) || !IsObject(CPS[ch][clip])
		return ""
	return CPS[ch][clip][name]
}

clipChange(CErrorlevel, clipboard_copy) {
	global
	local temp, activeclass, returnV := "", ruleKind, ruleApp, ruleCls, rule, msg

	if (CErrorlevel = 1)
	{
		if (clipboard_copy != LASTCLIP) || (clipboard_copy == "")        ;dont let go if lastclip = clipboard_copy = <empty>
		{
			; the source app is read here, before the clip is saved, because saving can take long enough for
			; the user to switch windows; the rule itself is judged below, on the clip that was captured
			rule := "", ruleKind := "", ruleApp := "", ruleCls := ""
			try ruleApp := WinGetProcessName("A")
			try ruleCls := WinGetClass("A")
			CURSAVE += 1

			if ISACTIVEEXCEL
				LASTCLIP := clipsaver()
			else
				LASTCLIP := clipboard_copy, temp := clipSaver()

			if HASCOPYFAILED
			{
				CURSAVE -= 1, TEMPSAVE := CURSAVE
				return
			}

			; clipboard_copy is what OnClipboardChange handed us, which can still be the moment before the new
			; content landed: writers clear the clipboard first and that empty state is its own notification.
			; clipSaver captured the clipboard as it actually was, so take the clip from there -- otherwise the
			; kind, the history row and the toast all describe a clip that is not the one that was stored.
			if !ISACTIVEEXCEL
				LASTCLIP := CDS[CN.NG][CURSAVE]

			; nothing was on the clipboard when it was captured: this is the clear half of somebody's
			; clear-then-write landing on its own, not a copy, and recording it produces the empty clips
			; that fill up the stack and history. A text notification with no text is never a real copy.
			if (!ISACTIVEEXCEL && LASTCLIP == "")
			{
				try FileDelete(CLIPS_dir "/" CURSAVE ".avc")
				CURSAVE -= 1, TEMPSAVE := CURSAVE
				return
			}

			LASTKIND := ClipType.Detect(LASTCLIP)

			; copy-time rules, judged on the clip that was captured rather than on clipboard_copy: that
			; snapshot can be the empty clipboard from the moment before the content landed, and a rule
			; judged on nothing matches nothing, so routing, tagging and ignore would silently do nothing.
			; Skipped for Excel, where clipsaver owns the text. Ignore has to undo the save, the same
			; rollback the image arm does; nothing else is written yet, so there is nothing more to undo.
			if !ISACTIVEEXCEL {
				ruleKind := LASTKIND
				rule := Rules.Evaluate(Rules.List, ruleKind, LASTCLIP, ruleApp, ruleCls)
				if IsObject(rule) && (rule["action"] = "ignore") {
					try FileDelete(CLIPS_dir "/" CURSAVE ".avc")
					CURSAVE -= 1, TEMPSAVE := CURSAVE
					Toast.Show(StrReplace(TXT.RUL_ignored, "%rule%", rule["name"] != "" ? rule["name"] : Rules.Describe(rule)[1]), 1500, "warn", "copy")
					return
				}
			}

			ClipType.Store(CN.NG, CURSAVE, LASTKIND)

			if IsObject(rule) {
				switch rule["action"] {
					case "transform":
						Rules_ApplyTransform(rule["arg"])
						LASTKIND := ClipType.Detect(LASTCLIP)       ; the transform rewrote the clip
						ClipType.Store(CN.NG, CURSAVE, LASTKIND)
					case "tag": AddClipPref(CN.NG, CURSAVE, "Tags", rule["arg"]), Prefs2Ini()
				}
			}

			if NOINCOGNITO && (CN.Name != "pit") {
				addHistoryText(LASTCLIP, A_Now, LASTKIND)
			}

			BeepAt(ini_CopyBeep, beepFrequency)
			if (copyMessage != "") {
				msg := copyMessage
				if IsObject(rule) && (rule["action"] = "channel") && IsInteger(rule["arg"]) && (rule["arg"] != CN.NG) && (rule["arg"] < CN.Total)
					msg := MSG_TRANSFER_COMPLETE " {" (Rules.ChannelName(rule["arg"]) != "" ? Rules.ChannelName(rule["arg"]) : rule["arg"]) "}"
				showCopyToast(msg)
			}

			if (CLIP_ACTION = "CUT")
			{
				activeclass := WinGetClass("A")
				if InStr(cut_is_delete_windows, activeclass)
					Send("{vk2e}") 			;del
			}

			TEMPSAVE := CURSAVE
			if IsObject(rule) && (rule["action"] = "channel") && IsInteger(rule["arg"]) && (rule["arg"] != CN.NG) && (rule["arg"] < CN.Total) {
				API.manageClip(rule["arg"], CN.NG, 1, 0)   ; move the newest clip out of the active channel
				TEMPSAVE := CURSAVE
			}
			while (CURSAVE >= TOTALCLIPS)
				compacter()

			returnV := 1
		}
	}
	else if (CErrorlevel = 2)
	{
			LASTKIND := "image"
			CURSAVE += 1, TEMPSAVE := CURSAVE, LASTCLIP := ""

			clipSaver()
			if HASCOPYFAILED
			{
				CURSAVE -= 1, TEMPSAVE := CURSAVE
				return
			}
			; snipping tools write the same image twice in a row; keep one (a deliberate second Ctrl+C still records)
			if imageIsRepeat()
			{
				try FileDelete(CLIPS_dir "/" CURSAVE ".avc")
				CURSAVE -= 1, TEMPSAVE := CURSAVE
				return
			}
			LASTIMAGETICK := A_TickCount

			; rules for images: kind is always "image" with no text, so a regex condition never matches, and
			; transform is skipped (it rewrites clip text). Evaluated here, before anything else is written, so
			; an ignored image never gets a beep or a toast, and there is no thumbnail, pref or history row to undo.
			; No ISACTIVEEXCEL guard here: that guard protects the text arm's possibly-stale clipboard_copy text,
			; and the image arm never reads clipboard_copy.
			rule := "", ruleApp := "", ruleCls := ""
			try ruleApp := WinGetProcessName("A")
			try ruleCls := WinGetClass("A")
			rule := Rules.Evaluate(Rules.List, "image", "", ruleApp, ruleCls)
			if IsObject(rule) && (rule["action"] = "ignore") {
				try FileDelete(CLIPS_dir "/" CURSAVE ".avc")
				CURSAVE -= 1, TEMPSAVE := CURSAVE
				Toast.Show(StrReplace(TXT.RUL_ignored, "%rule%", rule["name"] != "" ? rule["name"] : Rules.Describe(rule)[1]), 1500, "warn", "copy")
				return
			}

			BeepAt(ini_CopyBeep, beepFrequency)
			if (copyMessage != "") {
				msg := copyMessage
				if IsObject(rule) && (rule["action"] = "channel") && IsInteger(rule["arg"]) && (rule["arg"] != CN.NG) && (rule["arg"] < CN.Total)
					msg := MSG_TRANSFER_COMPLETE " {" (Rules.ChannelName(rule["arg"]) != "" ? Rules.ChannelName(rule["arg"]) : rule["arg"]) "}"
				showCopyToast(msg)
			}

			ClipType.Store(CN.NG, CURSAVE, "image")
			if IsObject(rule) && (rule["action"] = "tag")
				AddClipPref(CN.NG, CURSAVE, "Tags", rule["arg"])
			thumbGenerator()   ; also writes the Dim pref and flushes prefs.ini once, catching Kind and Tags too

			if NOINCOGNITO && ini_IsImageStored && (CN.Name != "pit") {
				addHistoryImage(THUMBS_dir "\" CURSAVE ".jpg", A_Now, "image", IMGW, IMGH)
			}

			; the move happens after the thumbnail exists and the history row is inserted; the copy toast above
			; already named the target channel when this is a "channel" rule, so no second toast here
			if IsObject(rule) && (rule["action"] = "channel") && IsInteger(rule["arg"]) && (rule["arg"] != CN.NG) && (rule["arg"] < CN.Total) {
				API.manageClip(rule["arg"], CN.NG, 1, 0)   ; move the newest clip out of the active channel
				TEMPSAVE := CURSAVE
			}

			while (CURSAVE >= TOTALCLIPS)
				compacter()

			returnV := 2
	}
	emptyMem()
	return returnV
}

; ---- the Vault in paste mode -------------------------------------------------------------------------
; B swaps the walker between the clip stack and the Vault. The id list is captured on entry, so an edit made
; in the Clipboard History window mid-walk cannot move what the next keypress lands on.
vaultToggle(*) {
	global
	local r
	Critical "On"
	if WinActive("ahk_group " IGNORE_GROUP)
		return
	if !is_pstMode_active
		return
	if VAULT.ACTIVE
	{
		VAULT.ACTIVE := 0
		IScurCBACTIVE := 0
		try_ClipboardfromFile(CLIPS_dir "/" realActive ".avc")   ; back to the clip the walker was showing
		temp_clipboard := tryGetClipboard()
		fixStatus := fixCheck()
		realclipno := CURSAVE - realActive + 1
		halfClip := (StrLen(temp_clipboard) > 200) ? SubStr(temp_clipboard, 1, 200) "`n`n" MSG_MORE_PREVIEW : temp_clipboard
		PasteModeTooltip(temp_clipboard)
		return
	}
	if !vaultCount()
	{
		autoTooltip(TXT.VLT_empty, 900, 2)
		return
	}
	VAULT.ids := []
	for r in vaultList()["rows"]
		VAULT.ids.Push(r["id"])
	VAULT.i := 1, VAULT.ACTIVE := 1
	vaultStep(0)
}

; loads the entry at the current index after moving by delta, wrapping at both ends the way the clip walker does
vaultStep(delta) {
	global
	local n := VAULT.ids.Length
	if !n
	{
		VAULT.ACTIVE := 0
		return
	}
	VAULT.i := Mod(VAULT.i - 1 + delta + n, n) + 1
	IScurCBACTIVE := 0
	vaultToClipboard(VAULT.ids[VAULT.i])
	temp_clipboard := tryGetClipboard()
	halfClip := (StrLen(temp_clipboard) > 200) ? SubStr(temp_clipboard, 1, 200) "`n`n" MSG_MORE_PREVIEW : temp_clipboard
	PasteModeTooltip(temp_clipboard)
}

; test hook: "1 <i>/<total>" while paste mode is walking the Vault, else "0"
Vault_IsActive() => VAULT.ACTIVE ? "1 " VAULT.i "/" VAULT.ids.Length : "0"

moveBack(*) {
	global
	Critical "On"
	if WinActive("ahk_group " IGNORE_GROUP)
		return
	if VAULT.ACTIVE
	{
		vaultStep(-1)
		return
	}
	IN_BACK := true
	TEMPSAVE := realActive + 1
	if (realActive = CURSAVE)
		TEMPSAVE := 1
	realActive := TEMPSAVE
	IScurCBACTIVE := 0 			;the key will be always pressed after V
	try_ClipboardfromFile(CLIPS_dir "/" TEMPSAVE ".avc")
	temp_clipboard := tryGetClipboard()

	fixStatus := fixCheck()
	realClipNo := CURSAVE - TEMPSAVE + 1
	if (temp_clipboard != "")
	{
		if StrLen(temp_clipboard) > 200
			halfClip := SubStr(temp_clipboard, 1, 200) "`n`n" MSG_MORE_PREVIEW
		else
			halfClip := temp_clipboard
		if curPisPreviewable
			halfClip := callPformat(curPfunction, halfClip)
	}
	PasteModeTooltip(temp_clipboard)
	SetTimer(ctrlCheck, 50)
}

IN_BACK_correction() { 	; corrects TEMPSAVE value when C (backwards) is used in paste mode
	global
	IN_BACK := false
	if (TEMPSAVE == 1)
		TEMPSAVE := CURSAVE
	else
		TEMPSAVE -= 1
}

;-------------- paste mode tips ------------------------

multiPaste_run(*) {
	global
	if VAULT.ACTIVE
		return
	; exactly one mechanism may keep the card alive. Locked, the teardown would drop the lock, paste()
	; would reopen the card unlocked with Ctrl not held, and the next tick would paste again: a loop.
	if LOCK.ACTIVE
		return
	if SPM.ACTIVE && WinExist("Clipnik_SPM ahk_class AutoHotkeyGUI") {
		WinHide("Clipnik_SPM ahk_class AutoHotkeyGUI")
		WinWaitNotActive("Clipnik_SPM ahk_class AutoHotkeyGUI")
		temp_spmWasActive := 1
	}
	MULTIPASTE := PASTEMODE_ACT := 1
	while PASTEMODE_ACT
		Sleep 50 		; wait till ctrlCheck: runs
	if MULTIPASTE 		; if multipaste is still ON, becomes OFF due to release of ctrl (which doesnt disturb when spm is active)
		paste()
	if temp_spmWasActive {
		try WinShow("Clipnik_SPM ahk_class AutoHotkeyGUI")
		temp_spmWasActive := 0
	}
}

cancel(*) {
	global
	if VAULT.ACTIVE
		return
	ctrlref := "cancel"
	Hud.SetMode("cancel")
	if SPM.ACTIVE
		SPM_dispose() 	; dispose it if There - Note that this step ends the label as ctrlCheck dies so ctrlRef is kept upwards to be updated
	hkZ_pasteMode(0, 0), hkZ_pi(pastemodekey.x, delete_mode, 1)
}

delete_mode(*) {
	global
	ctrlref := "delete"
	Hud.SetMode("delete")
	hkZ_pi(pastemodekey.x, delete_mode, 0), hkZ_pi(pastemodekey.x, cutclip, 1)
}

cutclip(*) {
	global
	ctrlref := "cut"
	Hud.SetMode("cut")
	hkZ_pi(pastemodekey.x, cutclip, 0), hkZ_pi(pastemodekey.x, copyclip, 1)
}

copyclip(*) {
	global
	ctrlref := "copy"
	Hud.SetMode("copy")
	hkZ_pi(pastemodekey.x, copyclip, 0), hkZ_pi(pastemodekey.x, deleteall, 1)
}

deleteall(*) {
	global
	ctrlref := "deleteAll"
	Hud.SetMode("deleteall")
	hkZ_pi(pastemodekey.x, deleteall, 0), hkZ_pi(pastemodekey.x, cancel, 1)
}

nativeCopy(*) {
	global
	Critical "On"
	if WinActive("ahk_class XLMAIN")
	{
		copyCutShortcuts(0)
		hkZ("$^c", keyblocker)
		LASTCLIP := ""
		SetTimer(ctrlForCopy, 50)
	}
	if ini_is_duplicate_copied
		LASTCLIP := "", LASTIMAGETICK := 0
	CLIP_ACTION := "COPY"
	wasManualClipboard := true
	SetTimer(manualClipboardTimer, -1000)
	Send("^{vk43}")
}

nativeCut(*) {
	global
	Critical "On"
	if WinActive("ahk_class XLMAIN")
	{
		copyCutShortcuts(0)
		hkZ("$^x", keyblocker)
		LASTCLIP := ""
		SetTimer(ctrlForCopy, 50)
	}
	if ini_is_duplicate_copied
		LASTCLIP := "", LASTIMAGETICK := 0
	CLIP_ACTION := "CUT"
	wasManualClipboard := true
	SetTimer(manualClipboardTimer, -1000)
	Send("^{vk58}")
}

ctrlForCopy(*) {
	if GetKeyState("Ctrl", "P") = 0		; if key is up
	{
		Critical "On" 			;To make sure the hotkeys are changed
		copyCutShortcuts()	; keyblocker is removed bcoz ^x and ^c overwrites it
		SetTimer(ctrlForCopy, 0)
	}
}

manualClipboardTimer(*) {
	global wasManualClipboard
	wasManualClipboard := false
}

; Z in paste mode: the format ring at the pointer, or with [Main] MenuStyle=list the same formats as a list on the
; card. Formats that fit the clip's kind come first, the rest are dimmed; the active format is outlined (ring) or
; checked (list). Ring: release Z over a wedge, click one, or press its letter. List: press its letter. Z again or
; Esc closes either. Ctrl stays held throughout; releasing it pastes with the current format and closes the menu.
Formatting(*) {
	global
	local kind, m, picked, letter, pre, trg, list, webCard
	if !is_pstMode_active
		return
	kind := (temp_clipboard != "") ? ClipType.Of(CN.NG, realActive) : ""
	m := Formatting_Items(kind)
	; locked, Ctrl is up: the menu's letters have to be bare or none of them would ever fire. Its own
	; hotkeys consume them while it is open, so the suspended lock hook misses nothing.
	pre := LOCK.ACTIVE ? "" : pstIdentifier
	trg := LOCK.ACTIVE ? "" : pastemodekey.z
	pasteLock_suspend()
	if (ini_menuStyle = "list") {
		; Z, Esc and Enter close it: none of them is a format letter, so they fall through unchanged below
		list := Hud.MenuFromRing(m.items, pre, ["Esc", pastemodekey.z, "Enter"])
		picked := RegExReplace(Hud.Menu(list.items, list.keys, TXT.HUD_formatTitle), "^[~*$!^+#<>]*")
	} else {
		webCard := IsObject(Hud.Web) && Hud.Web.shown   ; SPIKE: the web card fades itself; Hud.g is hidden then
		if webCard
			Hud.Web.Fade(true)
		try {
			picked := Ring.Pick(m.items, {prefix: pre, trigger: trg, triggerHotkey: pre pastemodekey.z
				, dim: webCard ? 0 : Hud.g.Hwnd, until: Formatting_Ended, idleTitle: curPformat != "" ? curPformat : TXT.HUD_formatOriginal
				, idleSub: TXT.RNG_activeFormat})
		} finally {
			if webCard
				Hud.Web.Fade(false)
		}
	}
	pasteLock_resume()
	if !is_pstMode_active      ; Ctrl was released while the menu was open: the paste already happened
		return
	hkZ_pasteMode(1)           ; the menu replaced ^z and the letters; paste-mode keys come back
	letter := StrUpper(picked)
	if (letter != "" && m.byKey.Has(letter)) {
		set_pformat(m.byKey[letter])
		if (temp_clipboard != "") {
			halfClip := StrLen(temp_clipboard) > 200 ? SubStr(temp_clipboard, 1, 200) "`n`n" MSG_MORE_PREVIEW : temp_clipboard
			if curPisPreviewable
				halfClip := callPformat(curPfunction, halfClip)
		}
	}
	PasteModeTooltip(temp_clipboard)
}

Formatting_Ended() {
	global is_pstMode_active
	return !is_pstMode_active
}

; ring items for the format ring; returns {items, byKey}: byKey maps an upper-case letter to a format name
; ("-original-" for Original, the sentinel set_pformat reads as "no format"). Formats are listed in a fixed
; priority order, those that fit the clip's kind first. Letters: formats with a preferred letter (the built-ins)
; claim theirs before the others pick from their names, so a plugin can never take a built-in's letter.
Formatting_Items(kind) {
	global PLUGINS, curPformat, TXT
	static priority := ["noformatting", "stripTracking", "markdownLink", "prettyJson", "minifyJson", "sentencecase"
		, "title", "upper", "lower", "oneLine", "slugify", "base64", "commonformats"]
	used := Map("V", 1, "C", 1, "Z", 1), byKey := Map(), letters := Map(), order := [], seen := Map(), fit := [], rest := []
	seen.CaseSense := "Off"
	for k in priority
		if PLUGINS.pformat.HasKey(k)
			order.Push(k), seen[k] := 1
	for k in PLUGINS.pformat
		if !seen.Has(k)
			order.Push(k)
	oL := Formatting_Letter("", "O", used)
	used[oL] := 1, byKey[oL] := "-original-"
	for pass in [1, 2]
		for k in order {
			v := PLUGINS.pformat[k], pref := ""
			try pref := v["key"]
			if ((pass = 1 && pref = "") || (pass = 2 && pref != ""))
				continue
			l := Formatting_Letter(v["name"], pref, used)
			used[l] := 1, byKey[l] := v["name"], letters[k] := l
		}
	fit.Push({key: oL, label: TXT.HUD_formatOriginal, short: TXT.RNG_origShort, desc: TXT.RNG_origDesc, active: curPformat = ""})
	for k in order {
		v := PLUGINS.pformat[k]
		desc := v["desc"] != "" ? v["desc"] : v["Description"]
		it := {key: letters[k], label: v["name"], short: v["short"], desc: desc, active: curPformat = v["name"]
			, dim: !Transforms.AppliesTo(v, kind)}
		(it.dim ? rest : fit).Push(it)
	}
	items := []
	for it in fit
		items.Push(it)
	for it in rest
		items.Push(it)
	return {items: items, byKey: byKey}
}

; first free letter: the preferred one, then letters of the name, then the alphabet
Formatting_Letter(name, pref, used) {
	if (pref != "" && !used.Has(StrUpper(pref)))
		return StrUpper(pref)
	loop parse StrUpper(name)
		if RegExMatch(A_LoopField, "[A-Z]") && !used.Has(A_LoopField)
			return A_LoopField
	loop 26 {
		l := Chr(64 + A_Index)
		if !used.Has(l)
			return l
	}
	return "?"
}

fixate(*) {
	global
	if VAULT.ACTIVE
		return
	if clipPref(CN.NG, realActive, FIXATE_txt)
		fixStatus := "", CPS[CN.NG][realActive].Remove(FIXATE_txt)
	else
		fixStatus := MSG_FIXED, AddClipPref(CN.NG, realActive, FIXATE_txt, 1)
	prefs_changed := 1
	PasteModeTooltip(temp_clipboard)
}

TogglejumpClip(*) {
	global VAULT
	if VAULT.ACTIVE
		return
	global jumpClip_sign
	jumpClip_sign := !jumpClip_sign
}

AddjumpClip(ThisHotkey := "", *) {
	global
	if VAULT.ACTIVE
		return
	if IN_BACK
		IN_BACK_correction()
	TEMPSAVE += (!jumpClip_sign ? -SubStr(ThisHotkey, 2) + 1 : SubStr(ThisHotkey, 2) + 1)
	loop 	; as somthing like +9 could make tempsave = 17 when tempsave was 8 and the cursave is also 8
		if (TEMPSAVE > CURSAVE)
			TEMPSAVE := TEMPSAVE - CURSAVE
		else if TEMPSAVE < 1
			TEMPSAVE := CURSAVE + TEMPSAVE
		else
			break
	paste()
}

move_to_first(*) {
	global
	if VAULT.ACTIVE
		return
	API.manageClip(CN.NG, CN.NG, realClipNo, 0)
	navigate_to_first()
}

navigate_to_first(*) {
	global
	if VAULT.ACTIVE      ; the Vault has no newest clip to jump to, and moving TEMPSAVE would lose the walker's place
		return
	if IN_BACK
		IN_BACK_correction()
	TEMPSAVE := CURSAVE 		; make tempsave 29 if total clips (cursave) is 29 . so load the first (latest) clip
	paste()
}

setClipTag(*) {
	global
	if VAULT.ACTIVE
		return
	local ib
	endPastemode()
	ib := InputBox(TXT.TIP_tagprompt, TXT._tags, , clipPref(CN.NG, realActive, "Tags"))
	if (ib.Result = "OK")
		AddClipPref(CN.NG, realActive, "Tags", ib.Value), Prefs2Ini(), autoTooltip(TXT.TIP_done, 800, 2)
	else
		autoTooltip(TXT.TIP_cancelled, 800, 2)
	EmptyMem()
}

clipSaver() {
	global
	local copied := 0, tempC := "", tempCB := "", test := ""
	try FileDelete(CLIPS_dir "/" CURSAVE ".avc")
	HASCOPYFAILED := 0
	temp21 := ""

	while !copied
	{
		if (A_Index = 100) || HASCOPYFAILED {
			HASCOPYFAILED := 1
			return
		}
		try {
			if ISACTIVEEXCEL
			{
				foolGUI(1) 										;foolGUI() is a blank gui to get focus over excel [crazy bug- crazy fix]
				tempC := ClipboardAll()
				tempCB := A_Clipboard
				foolGUI(0)
			}
			else
				tempC := ClipboardAll()

			temp21 := "Y"
			if (SubStr(CN.Name, 1, 1) = "_") 		; protected channels
			{
				Critical "Off"
				BeepAt(protected_DoBeep, 2000, 200)
				temp21 := Hud.Confirm("{" CN.Name "}`n" TXT.TIP_confirmcopy, "Y N Insert")   ; "" = the card was hidden mid-prompt
				Critical "On"
			}
			if (temp21 = "Y")
			{
				FileAppend(tempC, CLIPS_dir "/" CURSAVE ".avc")
				CDS[CN.NG][CURSAVE] := ISACTIVEEXCEL ? tempCB : A_Clipboard
				copied := 1
			}
			else {
				LASTCLIP := "", LASTFORMAT := "", HASCOPYFAILED := 1 	; lastclip was not captured by cj
				if (temp21 = "Insert") {
					Toast.Show(TXT["_processing"], 0, "info", "api")
					SetTimer(addClipLater, -50)
				}
			}
		} catch {
			if ISACTIVEEXCEL
				foolGUI(0)
		}
	}
	; check for empty file
	try test := FileRead(CLIPS_dir "/" CURSAVE ".avc", "RAW")
	if !IsObject(test) || !test.Size {
		HASCOPYFAILED := 1 			;actually the return doesnt matter here
		return ""
	}

	manageFIXATE(CURSAVE, CN.NG, CN.N)
	return tempCB
}

manageFIXATE(clipAdded, channel, Dir_constant) {
	; manages how Fixed clip are re-positioned when a new clip is added disturing the order.
	; It is necessary for the new clip to be added at Clip 1 position
	global
	local path_CLIPS, path_THUMBS, tempNo, t_TempNo, z, rmv
	path_CLIPS := "cache\clips" Dir_constant
	path_THUMBS := "cache\thumbs" Dir_constant

	loop clipAdded
	{
		tempNo := clipAdded - A_Index + 1
		if clipPref(channel, tempNo, FIXATE_txt)
		{
			t_TempNo := tempNo + 1
			try FileMove(path_CLIPS "\" t_TempNo ".avc", path_CLIPS "\" t_TempNo "_a.avc")
			try FileMove(path_CLIPS "\" tempNo ".avc", path_CLIPS "\" t_TempNo ".avc")
			try FileMove(path_CLIPS "\" t_TempNo "_a.avc", path_CLIPS "\" tempNo ".avc")

			z := CDS[channel][t_TempNo], CDS[channel][t_TempNo] := CDS[channel][tempNo], CDS[channel][tempNo] := z
			if FileExist(path_THUMBS "\" tempNo ".jpg")
			{
				try FileMove(path_THUMBS "\" t_TempNo ".jpg", path_THUMBS "\" t_TempNo "_a.jpg")
				try FileMove(path_THUMBS "\" tempNo ".jpg", path_THUMBS "\" t_TempNo ".jpg")
				try FileMove(path_THUMBS "\" t_TempNo "_a.jpg", path_THUMBS "\" tempNo ".jpg")
			}
			rmv := CPS[channel][t_TempNo], CPS[channel][t_TempNo] := CPS[channel][tempNo], CPS[channel][tempNo] := rmv
			prefs_changed := 1
		}
	}
	if prefs_changed
		Prefs2Ini()
}


fixCheck() {
	global
	if clipPref(CN.NG, TEMPSAVE, FIXATE_txt)
		return TXT.TIP_fixed
	return ""
}

;Shows the paste-mode card. notpaste=1 shows a plain message instead of the clip preview.
PasteModeTooltip(cText, notpaste := 0) {
	if (notpaste == 1)
		Hud.Message(cText)
	else
		Hud.Render(Hud.FromPasteVars())
}

ctrlCheck(*) {
	global
	local zCb, Coutput
	if ((!GetKeyState(pstKeyName)) && (!SPM.ACTIVE) && (!LOCK.ACTIVE)) || PASTEMODE_ACT
	{
		Critical "On"
		SetTimer(ctrlCheck, 0)
		CALLER := false, sleeptime := 300, TEMPSAVE := realActive 				; keep the current clip pos saved
		; Change vars a/c MULTIPASTE
		if MULTIPASTE && !GetKeyState(pstKeyName) && !temp_spmWasActive 		;if spmIsActive user is not expected to cancel by releasing Ctrl
			if (ctrlRef = "pastemode")
				ctrlRef := "cancel"
		; ---
		if (ctrlRef = "cancel")
		{
			PasteModeTooltip(MSG_CANCELLED, 1)
			sleeptime := 200
		}
		else if (ctrlRef = "deleteAll")
		{
			Critical "Off" 			;End Critical so that the below function can overlap this thread
			IScurCBACTIVE := 0 		; now not active in clipnik

			temp21 := Hud.Confirm(TXT.TIP_delallprompt, "Y N")
			if (temp21 = "Y")
			{
				PasteModeTooltip(MSG_ALL_DELETED, 1)
				clearData()
			}
			else
				PasteModeTooltip(MSG_CANCELLED, 1)

			Critical "On" 			;Just in case this may be required.
		}
		else if (ctrlRef = "delete")
		{
			IScurCBACTIVE := 0
			PasteModeToolTip(MSG_DELETED, 1)
			clearClip(realActive)
		}
		else if (ctrlRef = "cut" || ctrlRef = "copy")
		{
			Hud.Hide()
			Critical "Off"
			temp21 := choosechannelgui()
			if (temp21 != "") && (InStr(temp21, "-") != 1)
			{
				API.manageClip(temp21, "", "", (ctrlref == "cut") ? 0 : 1)
				PasteModeTooltip(TXT.TIP_done, 1)
			}
			else
				PasteModeTooltip(TXT.TIP_copycutfailed, 1)
			Critical "On"
		}
		else if (ctrlRef = "pastemode")
		{
			PasteModeToolTip(MSG_PASTING, 1)
			if (GetKeyState("Shift")) ; POP
				dopop := 1
			if curPformat 	;use curpf to get the func
			{
				Critical "Off"
				API.blockMonitoring(1) 	; this is done to have the boomerang effect ONCLIPBOARD work.
				STORE.ClipboardChanged := 0
				zCb := tryGetClipboard()
				Coutput := ""
				if HasFuncByName(curPfunction)
					Coutput := callPformat(curPfunction, zCb) 	; don't try here, the exception in fileread-filemissing-commonformats will nt allow it.
				; old pformat plugins flag the change themselves; built-in transforms just return the new text
				if STORE.ClipboardChanged || (Coutput != "" && Coutput !== zCb) {
					if trySetClipboard(Coutput)
						IScurCBACTIVE := 0
				} else
					ONCLIPBOARD := 1
				API.blockMonitoring(0, 5)
				Critical "On"
				Send("^{vk56}")
				sleeptime := 1
			}
			else
			{
				Send("^{vk56}")
				sleeptime := 100
			}
		}

		IN_BACK := is_pstMode_active := oldclip_exist := jumpClip_sign := 0, VAULT.ACTIVE := 0
		pasteLock_clear() 		; PASTEMODE_ACT can force this branch with the lock still set
		hkZ_pasteMode(0)
		restoreCaller := 1 			; Restore CALLER in the ONC label . This a second line of defence wrt to the last line of this label.

		Critical "Off"
		; The below thread will be interrupted when the Clipboard command is executed. The ONC label will exit as CALLER := 0 in the situtaion
		if ((ctrlRef == "pastemode") && dopop) ; pop clip
		{
			clearClip(TEMPSAVE)
			IScurCBACTIVE := 0
		}
		if !ini_PreserveClipPos
			TEMPSAVE := cursave 		; not preserve active clip

		if (ctrlref = "cancel" || ctrlref = "delete" || ctrlref = "DeleteAll")
			if !IScurCBACTIVE 						;dont disturb current clipboard if it is already active
				try trySetClipboard(oldclip_data)       ;The command opens, writes and closes clipboard . The ONCC Label is launched when writing takes place.

		Sleep sleeptime
		Hud.Hide()
		Hud.ClearAnchor()

		restoreCaller := PASTEMODE_ACT := 0 	; restoreCaller - make it 0 in case Clipboard was not touched (Pasting was done)
		if !GetKeyState(pstKeyName) && !SPM.ACTIVE
			MULTIPASTE := 0 		; deactivated when Ctrl released
		ctrlRef := ""
		CALLER := CALLER_STATUS
		if ini_revFormat2def
			set_pformat(ini_def_Pformat)
		if prefs_changed
			Prefs2Ini() 	; save preferences in memory
		EmptyMem()
		dopop := 0
	} else if LOCK.ACTIVE {
		; locked: Ctrl is up by definition, so the Shift poll below would only ever read 0. The pop is
		; taken from Shift+Enter instead (pasteLock_paste), and this tick is the focus watchdog.
		pasteLock_watch()
	} else {
		; record previous shift presses too
		; is more user convenient
		if (GetKeyState("Shift"))
			dopop := 1
		else
			dopop := 0
	}
}

endPastemode(*) {
	; ends the paste abruptly - as required by export and suspend
	global
	Hud.Hide()
	Hud.ClearAnchor()
	SetTimer(ctrlCheck, 0)
	pasteLock_clear() 		; before SPM_dispose, so it does not hand the keyboard back to a dead lock
	if SPM.ACTIVE
		SPM_dispose()
	if !ini_PreserveClipPos
		TEMPSAVE := cursave
	else
		TEMPSAVE := realActive
	API.blockMonitoring(1)
	if !IScurCBACTIVE
		try trySetClipboard(oldclip_data)
	API.blockMonitoring(0)
	ctrlRef := "", restoreCaller := is_pstMode_active := IN_BACK := oldclip_exist := jumpClip_sign := 0, VAULT.ACTIVE := 0
	hkZ_pasteMode(0), CALLER := CALLER_STATUS
	if ini_revFormat2def
		set_pformat(ini_def_Pformat)
	if prefs_changed
		Prefs2Ini()
	EmptyMem()
}

Ssuspnd(*) {
	global
	endPastemode()
	addToWinClip(realactive, TXT.TIP_syscb)
}

pstMode_Help(*) {
	Hud.SetMode("help")
}

addClipLater(*) {
	global
	local tempVar
	while !STORE.CBCaptured 	; wait for capture to over
		Sleep 50
	tempVar := ClipboardAll()
	API.AddClip(0, tempVar, 1)
	autoTooltip(TXT.TIP_protectedMoved, 700)
}

hkZ_pasteMode(mode := 0, disableAll := 1) {
; mode=0 is for initialising Clipnik
; mode=1 is for init Paste Mode
	global
	Critical "On"

	loop 9
		hkZ(pstIdentifier A_Index, AddjumpClip, mode) 	; above them to allow any modifications
	hkZ(pstIdentifier "-", TogglejumpClip, mode)
	hkZ_pi(pastemodekey.c, moveBack, mode), hkZ_pi(pastemodekey.x, cancel, mode), hkZ_pi(pastemodekey.z, Formatting, mode)
	hkZ_pi(pastemodekey.space, fixate, mode), hkZ_pi(pastemodekey.s, Ssuspnd, mode), hkZ_pi(pastemodekey.e, export, mode)
	hkZ_pi(pastemodekey.up, channel_up, mode), hkZ_pi(pastemodekey.down, channel_down, mode), hkZ_pi(pastemodekey.a, navigate_to_first, mode)
	hkZ_pi(pastemodekey.f, searchpm, mode), hkZ_pi(pastemodekey.h, editclip_pm, mode), hkZ_pi(pastemodekey.enter, multiPaste_run, mode)
	hkZ_pi(pastemodekey.t, setClipTag, mode), hkZ_pi(pastemodekey.F1, pstMode_Help, mode), hkZ_pi(pastemodekey.q, move_to_first, mode), hkZ_pi(pastemodekey.b, vaultToggle, mode)
	hkZ_pi(pastemodekey.l, pasteLock_toggle, mode)

	if (!mode) && disableAll        ;init Cj
	{
		hkZ_pi(pastemodekey.x, deleteall, 0), hkZ_pi(pastemodekey.x, delete_mode, 0)
		hkZ_pi(pastemodekey.x, cutclip, 0), hkZ_pi(pastemodekey.x, copyclip, 0)
		hkZ("$^x", keyblocker, 0), hkZ("$^c", keyblocker, 0) 			;taken as a preventive step
		copyCutShortcuts()
	}
}

;--------------------------- CHANNEL FUNCTIONS ----------------------------------------------------------------

channel_up(*) {
	global
	if VAULT.ACTIVE
		return
	CN.NG += 2
	channel_down()
}

channel_down(*) {
	global
	if VAULT.ACTIVE
		return
	CN.NG -= 1, correctTEMPSAVE()
	if InStr(CN.NG, "-")
		CN.NG := CN.Total - 1
	else if (CN.NG == CN.Total) 		;if no of channels has exceeded
		CN.NG := 0
	changeChannel(CN.NG), CN.pit_NG := ""
	paste()
}

pitSwap(*) {
	global
	local temp
	if (CN.pit_NG != "")
	{
		changeChannel(CN.pit_NG), CN.pit_NG := ""
		, autoTooltip("PitSwap Deactivated", 500)
		return
	}
	if (temp := channel_find("pit")) == ""
		autoTooltip('"Pit" channel not found !', 800, 2)
	else
		CN.pit_NG := CN.NG, changeChannel(temp)
		, autoTooltip("PitSwap Activated", 500)
	EmptyMem()
}

holdClip(*) {
	global
	local temp_cb := "", keyPressed, t_cb := ""
	; cut - make own by clipnik custom ---- send = this, then del
	API.blockMonitoring(1), ONCLIPBOARD := 0, IScurCBACTIVE := 0
	if (STORE.holdClip_preText == "")
		Send(STORE.holdClip_send ? STORE.holdClip_send : "^{vk43}")
	else
		try trySetClipboard(STORE.holdClip_preText)
	STORE.holdClip_send := "^{vk43}", STORE.holdClip_preText := "" 	; default

	while !ONCLIPBOARD
	{
		if A_Index > 20
		{
			API.blockMonitoring(0)
			return
		}
		Sleep 50
	}
	holdclip_continue := 1, hkZ((paste_k ? "$" pstIdentifier paste_k : ""), paste, 0) 	; disable paste mode
	try temp_cb := tryGetClipboard()
	keyPressed := Hud.Confirm(TXT.TIP_holdclip "`n`n" SubStr(temp_cb, 1, 200) " ...", "Insert F2 Esc")
	if (keyPressed = "F2")
	{
		guiMsgBox(TXT["_output"], API.runPlugin("pformat.commonformats.ahk", A_Clipboard))
	}
	else if (keyPressed = "Insert")
	{
		try t_cb := ClipboardAll()
		try trySetClipboard("")
	}
	API.blockMonitoring(0)
	if (keyPressed = "Insert")
		try trySetClipboard(t_cb)
	hkZ((paste_k && CLIPJUMP_STATUS ? "$" pstIdentifier paste_k : ""), paste)
	EmptyMem()
}

;---------------     Clips management based functions       ------------------

correctTEMPSAVE() {
	global
	TEMPSAVE += 1 		;to make active clip index be same when switching channels , counter-effects TEMPSAVE-=1 in paste_mode label.
	if in_back
		IN_BACK_correction()
	if (TEMPSAVE > CURSAVE)
		TEMPSAVE := 1
	return TEMPSAVE
}

compacter() {
	global
	local avcNumber
	loop ini_Threshold
	{
		CDS[CN.NG][A_Index] := ""
		try FileDelete(A_WorkingDir "\" CLIPS_dir "\" A_Index ".avc")
		try FileDelete(A_WorkingDir "\" THUMBS_dir "\" A_Index ".jpg")
	}
	CPS[CN.NG].RemoveFirst(ini_Threshold)   ; the prefs move down by the same amount as the files below
	loop CURSAVE - ini_Threshold
	{
		avcNumber := A_Index + ini_Threshold
		CDS[CN.NG][A_Index] := CDS[CN.NG][avcNumber], CDS[CN.NG][avcNumber] := ""
		try FileMove(A_WorkingDir "/" CLIPS_dir "/" avcnumber ".avc", A_WorkingDir "/" CLIPS_dir "/" A_Index ".avc", 1)
		try FileMove(A_WorkingDir "/" THUMBS_dir "/" avcnumber ".jpg", A_WorkingDir "/" THUMBS_dir "/" A_Index ".jpg", 1)
	}
	TEMPSAVE := CURSAVE := CURSAVE - ini_Threshold 	; dont use TOTALCLIPS, could be a late clip compaction due to ini
}

clearData() {
	global
	API.emptyChannel(CN.NG)
}

clearClip(realActive) {
	global
	LASTCLIP := ""
	CDS[CN.NG][realActive] := ""
	try FileDelete(CLIPS_dir "\" realactive ".avc")
	try FileDelete(THUMBS_dir "\" realactive ".jpg")
	CPS[CN.NG].Remove(realActive)
	TEMPSAVE := realActive - 1
	if (TEMPSAVE == 0)
		TEMPSAVE := 1
	renameCorrect(realActive)
	CURSAVE -= 1
}

renameCorrect(realActive) {
	global
	local loopTime, newName
	loopTime := CURSAVE - realactive
	loop loopTime
	{
		newName := realActive
		realActive += 1
		CDS[CN.NG][newname] := CDS[CN.NG][realactive], CDS[CN.NG][realActive] := ""
		try FileMove(CLIPS_dir "/" realactive ".avc", CLIPS_dir "/" newname ".avc", 1)
		try FileMove(THUMBS_dir "/" realactive ".jpg", THUMBS_dir "/" newname ".jpg", 1)
	}
}

; True when the image just saved as clip CURSAVE is the same capture as clip CURSAVE-1 and arrived within 1.5 s
; of it. Compared by content, not as raw bytes: the Snipping Tool writes through OLE, which adds a DataObject
; handle that is new on every write, so its two writes of one image never match byte for byte. No file-size
; shortcut either - Ole Private Data can differ in size between two writes of the same image.
imageIsRepeat() {
	global
	local prev, fa, fb
	if (A_TickCount - LASTIMAGETICK > 1500)
		return false
	prev := CURSAVE - 1
	if (prev < 1 || CDS[CN.NG][prev] != "")
		return false
	fa := CLIPS_dir "/" prev ".avc", fb := CLIPS_dir "/" CURSAVE ".avc"
	if !FileExist(fa)
		return false
	try return ClipFile_SameContent(FileRead(fa, "RAW"), FileRead(fb, "RAW"))
	return false
}

thumbGenerator() {
	global
	Critical "On"
	ClipWait(3, 1) 				;Dont need a Clipwait here , but just for special cases I put a wait of 3 secs
	local w := 0, h := 0
	Gdip_CaptureClipboard(A_WorkingDir "\" THUMBS_dir "\" CURSAVE ".jpg", ini_Quality, &w, &h)
	IMGW := w, IMGH := h
	if (w && h) {
		AddClipPref(CN.NG, CURSAVE, "Dim", w "x" h)
		Prefs2Ini()
	}
}

Prefs2Ini() {
	global
	local fp
	loop CN.Total
	{
		fp := "cache\clips" (A_Index - 1 ? A_Index - 1 : "")
		Obj2Ini(CPS[A_Index - 1], fp "\prefs.ini")
	}
	prefs_changed := 0
}

ClipPref_makeKeys(Ch, Cl) {
	global CPS
	static l := ["fixed", "Tags", "Kind", "Dim"]
	if !IsObject(CPS[Ch])
		CPS[Ch] := CJMap()
	if !IsObject(CPS[Ch][Cl])
		CPS[Ch][Cl] := CJMap()
	for k in l
		if !CPS[Ch][Cl].HasKey(k)
			CPS[Ch][Cl][k] := ""
}

AddClipPref(Ch, Cl, Pr, val) {
	global CPS
	ClipPref_makeKeys(Ch, Cl)
	CPS[Ch][Cl][Pr] := val
}

; test hooks: RunFunc misroutes dotted names to API.*
ClipType_KindOf(ch, clip) => ClipType.Of(ch, clip)
Image_DimOf(ch, clip) => clipPref(ch, clip, "Dim")

;~ ;**************** GUI Functions ***************************************************************************


historyCleanup() {
; applies the three history retention limits; the work itself lives in historyPrune so it can be tested
	global ini_DaysToStore, ini_ImageDaysToStore, ini_MaxHistory
	historyPrune(ini_DaysToStore, ini_ImageDaysToStore, ini_MaxHistory)
}


;----------------------- ACTION MODE ----------------------------------------------------

actionmode_run(*) {
	global
	local temp_am, act
	update_actionmode()
	; the ring and the list both bind their letters bare, and a bare hotkey loses to a suppressing InputHook:
	; the locked card would swallow E B F H T X and the digits before the menu ever saw them (same reason
	; Formatting() suspends). Ring.isOpen alone cannot help - that keystroke never arrives.
	pasteLock_suspend()
	if (ini_menuStyle = "list")        ; [Main] MenuStyle: the card list Action Mode had before the ring
		temp_am := Hud.Menu(ACTIONMODE.items, ACTIONMODE.keys, PROGNAME " " TXT.ACT__name)
	else
		temp_am := Ring.Pick(ActionRing_Items(), {prefix: "", trigger: ActionRing_Trigger(), idleTitle: TXT.RNG_actionTitle
			, extraKeys: ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "D"]})
	pasteLock_resume()
	if (temp_am = "")			; cancelled (Esc or an outside click): route through the same exit path Hud.Menu used
		temp_am := "Esc"
	act := ACTIONMODE[temp_am]
	if (act != "Exit_actmd")
	{
		if InStr(act, "(")
			RunFunc(act)
		else if act
			actionFor(act)()
		else if IsInteger(temp_am) 			; give user chance to override setting
			if changeChannel(temp_am)
				autoTooltip(RegExReplace(TXT.CNL_chngMsg, "%cv1%", temp_am " {" CN.Name "}"), 800, 2)
			else
				autoTooltip(RegExReplace(TXT.CNL_chNtExst, "%cv1%", temp_am " {" CN.Name "}"), 800, 2)
	}
	else
		EmptyMem()
}

; Action Mode F1: the help window opened at the action-mode reference
help_actionmode(*) {
	HelpWin.Open("reference-actionmode")
}

; Action Mode F2: the help window opened at the paste-mode reference
help_pastemode(*) {
	HelpWin.Open("reference-pastemode")
}

; Action Mode entries for the ring: the everyday ones first, customizer-added ones last. D, Esc and the channel
; digits stay on the keyboard (digits and D come back through extraKeys).
ActionRing_Items() {
	global ACTIONMODE, TXT
	static order := ["H", "O", "E", "B", "P", "T", "C", "M", "L", "X", "F", "U", "F2", "F1"]
	static icons := Map("H", "history", "O", "layout-grid", "E", "settings", "B", "pin", "P", "zap", "T", "ban"
		, "C", "file", "M", "wrench", "L", "eye-off", "X", "folder", "F", "copy", "U", "clipboard-check"
		, "F2", "keyboard", "F1", "circle-help")
	items := [], seen := Map()
	seen.CaseSense := "Off"
	add(k) {
		v := ACTIONMODE[k]
		if (v = "" || seen.Has(k))
			return
		seen[k] := 1
		cap := ACTIONMODE[k "_caption"]
		ik := StrUpper(k)
		items.Push({key: k, label: cap != "" ? cap : v, short: TXT["RNG_short_" ik], desc: TXT["RNG_act_" ik], icon: Theme.Icon(icons.Has(ik) ? icons[ik] : "chevron-right")})
	}
	for k in order
		add(k)
	for k, v in ACTIONMODE
		if (!InStr(k, "_") && k != "Esc" && k != "D" && k != "keys" && k != "text" && k != "items" && !IsInteger(k))
			add(k)
	return items
}

; the letter of the Action Mode hotkey, whose held state lets a flick commit on release
ActionRing_Trigger() {
	global actionmode_K
	return RegExReplace(actionmode_K, "[~*$!^+#<>]")
}

init_actionmode() {
	global
	ACTIONMODE := CJMap("H", "history", "O", "channelOrganizer", "C", "copyfile", "X", "copyfolder", "F", "CopyFileData", "D", "disable_clipjump"
		, "P", "pitswap", "T", "onetime", "E", "settings", "F1", "help_actionmode", "Esc", "Exit_actmd", "M", "pluginManager_GUI()", "F2", "help_pastemode", "L", "classTool"
		, "U", "API.runPlugin(updateClipnikClipboard.ahk)", "B", "holdclip"
		, "H_caption", TXT.HST__name, "O_caption", TXT.SET_org, "C_caption", TXT._cfilep, "X_caption", TXT._cfolderp, "F_caption", TXT._cfiled
		, "D_caption", TXT.ACT_disable " " PROGNAME, "P_caption", TXT._pitswp, "T_caption", TXT._ot, "E_caption", TXT.SET__name
		, "F1_caption", TXT.TRY_help, "Esc_caption", TXT.ACT_exit, "M_caption", TXT.PLG__name, "F2_caption", TXT.try_pstmdshorts, "L_caption", TXT.IGN__name
		, "U_caption", TXT.PLG_sync_cb, "B_caption", TXT.SET_holdclip)
}		; use runPlugin so that user might delete plugin

update_actionmode() {
	global
	static numadd := "0123456789"
	local thetext, thekeys := "", k, v, items
	thetext := ""
	.  PROGNAME " " TXT.ACT__name
	. "`n-----------"
	. "`n"
	ACTIONMODE.Remove("text"), ACTIONMODE.Remove("keys"), ACTIONMODE.Remove("items")
	items := [{key: "0..9", caption: TXT.ACT_switchChannel}]

	thetext .= "`n" fillWithSpaces(TXT.ACT_switchChannel, 25) " -  " "0..9"

	for k, v in ACTIONMODE
	if !InStr(k, "_") && (k != "Esc") && v {
		thekeys .= k " "
		thetext .= "`n" fillwithSpaces(ACTIONMODE[k "_caption"] ? ACTIONMODE[k "_caption"] : v, 25) " -  " k
		items.Push({key: k, caption: ACTIONMODE[k "_caption"] ? ACTIONMODE[k "_caption"] : v})
	}
	if ACTIONMODE.Esc {
		thetext .= "`n`n" fillwithSpaces(ACTIONMODE.Esc_caption ? ACTIONMODE.Esc_caption : ACTIONMODE.Esc, 25) " -  Esc", thekeys .= "Esc"
		items.Push({key: "Esc", caption: ACTIONMODE.Esc_caption ? ACTIONMODE.Esc_caption : ACTIONMODE.Esc})
	}
	loop parse numadd
		thekeys .= " " A_LoopField
	ACTIONMODE.keys := Trim(thekeys)
	ACTIONMODE.text := thetext
	ACTIONMODE.items := items
}

;****************COPY FILE/FOLDER/DATA***************************************************************************

copyFile(*) {
	global
	local selectedFile
	copyMessage := MSG_FILE_PATH_COPIED
	selectedFile := GetFile()
	if (selectedFile != "")
		try trySetClipboard(selectedfile)
	CopyMessage := MSG_TRANSFER_COMPLETE " {" CN.Name "}"
}

copyFolder(*) {
	global
	local openedFolder
	copyMessage := MSG_FOLDER_PATH_COPIED
	openedFolder := GetFolder()
	if (openedfolder != "")
		try trySetClipboard(openedFolder)
	copyMessage := MSG_TRANSFER_COMPLETE " {" CN.Name "}"
}

CopyFileData(*) {
	global
	local selectedFile, temp_extension, oldclip, temp
	hkZ(Copyfiledata_K, CopyFileData, 0) ;disable key for repeate copies

	selectedFile := GetFile()
	temp_extension := SubStr(selectedFile, InStr(selectedFile, ".", , -1) + 1)

	if InStr("|jpg|jpeg|tiff|png|bmp|gif|", "|" temp_extension "|")
		Gdip_SetImagetoClipboard(selectedFile)

	else if ClipFile_IsDump(selectedFile)
	{
		API.blockMonitoring(1)
		try_ClipboardfromFile(selectedFile)
		ClipWait(1, 1)
		oldclip := ClipboardAll()
		API.blockMonitoring(0)
		try trySetClipboard(oldclip)
		oldclip := ""           ;The methodology is adopted due to an AHK Bug
	}
	else
	{
		try {
			temp := FileRead(selectedFile)
			A_Clipboard := temp
		}
	}

	Sleep 1000
	hkZ(CopyFileData_k, CopyFileData)
}

;**********       Extra Functions and Labels            *******************************************************

strtup(*) {
	global
	setRunAtStartup(!isRunAtStartup())
	Options_Tray.ToggleCheck(TXT.TRY_startup)
}

; the Startup-folder shortcut is the only record of this option: the tray and Settings both read it
isRunAtStartup() => FileExist(A_Startup "\Clipnik.lnk") ? true : false

; true while Clipnik.lnk starts a file that still exists, wherever that copy lives
startupShortcutWorks() {
	try FileGetShortcut(A_Startup "\Clipnik.lnk", &target)
	catch
		return false
	return (target != "" && FileExist(target)) ? true : false
}

; deletes the pre-rename Clipjump.lnk when it points into this folder, or at a file that is gone (the folder was
; renamed along with the app); true when it did
migrateStartupShortcut() {
	old := A_Startup "\Clipjump.lnk"
	if !FileExist(old) || isRunAtStartup()
		return false
	try FileGetShortcut(old, &target, &dir)
	catch
		return false
	if !InStr(target, A_ScriptDir "\") && dir != A_ScriptDir && FileExist(target)
		return false
	try FileDelete(old)
	return true
}

setRunAtStartup(on) {
	lnk := A_Startup "\Clipnik.lnk"
	if (on && !FileExist(lnk))
		FileCreateShortcut(startupTarget(), lnk, A_ScriptDir)
	else if (!on && FileExist(lnk))
		FileDelete(lnk)
}


;************************************** Helper FUNCTIONS ****************************************

addToWinClip(lastEntry, extraTip) {
	global
	API.blockMonitoring()
	Hud.Message(Valueof(extraTip))
	if CURSAVE
		try trySetClipboard(ClipFileRead(A_WorkingDir "/" CLIPS_dir "/" lastentry ".avc"))
	Sleep 1000
	Hud.Hide()
	API.blockMonitoring(0)
}

/**
 * makes the shortcut responsible for copy and cut to clipnik
 * status - enabled/disabled
 * @return {void}
 */
copyCutShortcuts(status := 1) {
	global
	if (ini_winClipjump == 1) {
		hkZ("$^c", windows_copy, status), hkZ("$^x", windows_cut, status)
		hkZ("#c", nativeCopy, status), hkZ("#x", nativeCut, status)
	} else {
		hkZ("$^c", nativeCopy, status), hkZ("$^x", nativeCut, status)
	}
}

historyBackfillTick() {
	; two independent bounded scans share one tick: unclassified rows, then old code/text rows SVG
	; detection can now promote. Either one still finding work keeps the tick alive.
	more := historyBackfillKinds(200)
	more := historyReclassifySvg(200) || more
	if more
		SetTimer(historyBackfillTick, -250)
}

; copy toast: message, channel pill, and for a recognized kind its label (and swatch for colors, and an action chip)
showCopyToast(text) {
	global LASTKIND, LASTCLIP
	extra := ""
	if (LASTKIND != "" && LASTKIND != "text") {
		act := ClipType.Primary(LASTKIND, LASTCLIP)
		clip := LASTCLIP
		extra := {label: ClipType.Label(LASTKIND), swatch: LASTKIND = "color" ? ClipType.ColorRgb(LASTCLIP) : ""
			, action: act != "" ? {label: act.short, fn: ClipType_RunLater.Bind(act.id, clip, "")} : ""}
	}
	Toast.Show(text, extra != "" ? 2500 : 900, "info", "copy", extra)
}

; rewrites the just-saved clip (file, in-memory text, LASTCLIP) with a paste format applied
Rules_ApplyTransform(formatName) {
	global PLUGINS, LASTCLIP, CDS, CN, CURSAVE, CLIPS_dir, ONCLIPBOARD
	fn := ""
	for k, v in PLUGINS.pformat
		if (v["name"] = formatName)
			fn := v["*"]
	if (fn = "")
		return
	t := callPformat(fn, LASTCLIP)
	if (t == LASTCLIP || t = "")
		return
	; the clip is rewritten through the clipboard just after a copy, while other programs are still reading it:
	; wait for it rather than silently keep the untransformed clip. The stored clip is made from the text itself,
	; so it always matches what went on the clipboard.
	API.blockMonitoring(1)
	if trySetClipboard(t) {
		ClipFile_Write(CLIPS_dir "/" CURSAVE ".avc", ClipFile_FromText(t))
		CDS[CN.NG][CURSAVE] := t, LASTCLIP := t
	} else
		ONCLIPBOARD := 1 	; nothing was written, so there is no notification of ours to wait for
	API.blockMonitoring(0, 5)
	Critical "On"
}

reloadRules() {
	Rules.Load()
}

changeIcon() {
	global
	try {
		icon := (A_IsCompiled || H_Compiled) ? A_AhkPath : mainIconPath 	; H_Compiled is a user var created if compiled with ahk_h
		if !NOINCOGNITO
			icon := "icons\no_history.ico"
		if !CALLER_STATUS || !CALLER
			icon := "icons\no_monitoring.ico"
		setTrayIcon(icon)
	}
}

; tray icon with its orange satellite dot in the accent color when the file can be recolored, the plain file otherwise.
; Loaded at the system's small and large icon sizes so the tray gets the .ico's hand-drawn small artwork.
; The tray sits on the taskbar rather than on one of our surfaces, so it takes Theme.TrayTint (the accent
; lifted clear of the taskbar background); title bars and Alt+Tab stay on the app accent. The icon cache
; keys on the tint, so the two only cost one extra load when they differ at all.
setTrayIcon(path) {
	trayH := Theme.AccentIcon(path, SysGet(49), Theme.TrayTint())
	h := Theme.AccentIcon(path, SysGet(49))      ; SM_CXSMICON
	hBig := Theme.AccentIcon(path, SysGet(11))   ; SM_CXICON
	Theme.AppIcon := hBig, Theme.AppIconSmall := h
	if trayH
		TraySetIcon("HICON:*" trayH)
	else
		TraySetIcon(path)
	; title bars of windows that already exist
	DetectHiddenWindows true
	for hwnd in WinGetList("ahk_class AutoHotkeyGUI ahk_pid " ProcessExist())
		if h && hBig
			try SendMessage(0x80, 1, hBig, hwnd), SendMessage(0x80, 0, h, hwnd)
	DetectHiddenWindows false
}

oneTime(*) {
	global
	CALLER := false
	onetimeOn := 1
	autoTooltip("One Time Stop " TXT.TIP_activated, 600, 2)
	changeIcon()
}

incognito(*) {
	global
	Options_Tray.ToggleCheck(TXT.TRY_incognito)
	NOINCOGNITO := !NOINCOGNITO
	historyOffByDays := false   ; the user has taken over: Days to store no longer decides
	changeIcon()
}

export(*) {
	global
	if VAULT.ACTIVE
		return
	local temp
	endPastemode()
	loop
		if !FileExist(temp := A_MyDocuments "\export" A_Index ".cnk")
			break
	Toast.Show("{" CN.Name "} Clip " realClipNo " " TXT._exportedto "`n" temp, 2500)
	try FileAppend(ClipboardAll(), temp)
}

editclip_pm(*) {
	global
	if VAULT.ACTIVE
		return
	correctTEMPSAVE()
	editClip(CN.NG, CURSAVE - TEMPSAVE + 1, "pstmd")
}

editClip(cnl, clip, owner := "none") {
; Opens def editor for editing a clip
	global
	local ClipLoc, EditImg, tmpsv, temp_clipboard2 := "", temp_clipboardall := ""
	clipLoc := API.getClipLoc(cnl, clip), tmpsv := API.getChStrength(cnl) - clip + 1
	if (owner != "pstmd")
	{
		API.blockMonitoring(1)
		try_ClipboardfromFile(clipLoc)
		API.blockMonitoring(0)
	}
	temp_clipboard := tryGetClipboard()
	Toast.Show(TXT.TIP_editing, 0, "info", "edit")
	if (owner = "pstmd")
	{
		IScurCBACTIVE := 1
		endPastemode()
	}
	EditImg := 0
	editclip_cancelled := 0

	if !GetClipboardFormat()
	{
		EditImg := 1
		Gdip_CaptureClipboard(A_WorkingDir "\cache\edit.jpg", 100)
		if !FileExist("cache\edit.jpg")
		{
			autoTooltip(TXT.TIP_editnotdone, 800, 10)
			return
		}
		Run(ini_defImgEditor ' "' A_WorkingDir '\cache\edit.jpg"', , , &editclip_pid)
	}
	else {
		try FileDelete("cache\edit.txt")
		FileAppend(temp_clipboard, "cache\edit.txt")
		Run(ini_defEditor ' "' A_WorkingDir '\cache\edit.txt"', , , &editclip_pid)
	}

	hkZ("Esc", editclip_cancel, 1)
	Critical "Off"

	loop {
		if !ProcessExist(editclip_pid)
			break
		Sleep 100
	}
	; however the editor ended: left bound, Esc stayed hijacked system-wide and its next press ran ProcessClose on
	; a PID the editor no longer owns
	hkZ("Esc", editclip_cancel, 0)
	if (editclip_cancelled) {
		editclip_cancelled := 0, autoTooltip(TXT.TIP_editnotdone, 800, 10)
		return
	}

	if EditImg {
		API.blockMonitoring(1)
		Gdip_SetImagetoClipboard(A_WorkingDir "\cache\edit.jpg")
		ClipWait(3, 1)
		try ClipFile_Write(clipLoc, ClipboardAll())   ; replaces the old dump; appending kept the original image
		Gdip_CaptureClipboard(A_WorkingDir "\cache\thumbs" (!cnl ? "" : cnl) "\" tmpsv ".jpg", ini_Quality)
		try FileDelete("cache\edit.jpg")
		API.blockMonitoring(0)
	} else {
		temp_clipboard2 := FileRead("cache\edit.txt")
		API.Text2Binary(temp_clipboard2, &temp_clipboardall)
		try FileDelete(clipLoc)
		FileAppend(temp_clipboardall, clipLoc)
		CDS[cnl][tmpsv] := temp_clipboard2
		ClipType.Store(cnl, tmpsv, ClipType.Detect(temp_clipboard2))   ; the stored kind described the old text
	}

	Toast.Hide("edit")
	autoTooltip(TXT.TIP_editdone, 800, 10)
	if (owner = "pstmd")
		IScurCBACTIVE := false
	STORE.ErrorLevel := 1
	return EditImg ? TXT.HST_viewimage : temp_clipboard2
}

editclip_cancel(*) {
	global
	Critical "On"
	editclip_cancelled := 1
	hkZ("Esc", editclip_cancel, 0)
	try ProcessClose(editclip_pid)
}

windows_copy(*) {
	API.blockMonitoring(1)
	Send("^{vk43}")
	Sleep 100
	makeClipboardAvailable(0)   ;wait till Clipboard is ready
	API.blockMonitoring(0)
}

windows_cut(*) {
	API.blockMonitoring(1)
	Send("^{vk58}")
	Sleep 100
	makeClipboardAvailable(0)
	API.blockMonitoring(0)
}

;Copies text to a var in the script without invoking Clipnik
CopytoVar(clipwait_time := 3, send_macro := "^{vk43}") {
	global
	local oldclip := "", var := ""
	CALLER := 0
	try oldclip := ClipboardAll()
	try trySetClipboard("")
	Send(send_macro)
	ClipWait(clipwait_time)
	try var := A_Clipboard
	try trySetClipboard(oldclip)
	CALLER := CALLER_STATUS
	return var
}

disable_clipjump(*) {
	global
	CLIPJUMP_STATUS := !CLIPJUMP_STATUS
	CALLER := CALLER_STATUS := CLIPJUMP_STATUS
	copyCutShortcuts(CLIPJUMP_STATUS)
	changeIcon()

	hkZ((paste_k ? "$" pstIdentifier paste_k : ""), paste, CLIPJUMP_STATUS)
	if !CLIPJUMP_STATUS
		Options_Tray.Check(TXT.TRY_disable " " PROGNAME)
	else
		Options_Tray.Uncheck(TXT.TRY_disable " " PROGNAME)
	init_actionmode() 			;refresh enable/disable text in action mode
}

routines_Exit() {
	global
	Ini_write("Clipboard_history_window", "partial", history_partial, 0)
	if IsObject(DB) {
		DB.CloseDb()
		DB := ""
	}
	Prefs2Ini()
	updatePluginIncludes()
	DllCall("GDI32.DLL\RemoveFontResourceEx", "Str", GHICON_PATH, "UInt", 0x10, "Int", 0)
}

;#################### COMMUNICATION ##########################################

;The function enables/disables Clipnik with respect to the Communicator.
Act_CjControl(C) {
	MsgBox("Clipnik Controller has been discontinued.", PROGNAME, 48)
}

Receive_WM_COPYDATA(wParam, lParam, *) {
	static k := "API:", cmd := "cmd:"
	a := ""

	D := StrGet(NumGet(lParam, 2 * A_PtrSize, "Ptr"))  ;unicode transfer
	if !IsInteger(D)
		if !InStr(D, k) 	; if both are false and so the input is garbled (chinese)
			D := StrGet(NumGet(lParam, 2 * A_PtrSize, "Ptr"), "UTF-8")  ;ansi conversion
	if InStr(D, k)
		a := Act_API(D, k) 	; done to not cause error if no lib is included
	else
		Act_CjControl(D)

	if !(a is String || a is Number)
		a := "" 	; objects cannot cross the process boundary (v1 wrote an empty string)
	loop 50 {
		if FileExist(A_Temp "\clipnikcom.txt")
			break
		try FileAppend(a, A_Temp "\clipnikcom.txt")
		catch
			Sleep 10
	}

	EmptyMem()
	return 1
}

;##############################################################################

#Include %A_ScriptDir%\lib\v2compat.ahk
#Include %A_ScriptDir%\lib\Searchpastemode.ahk
#Include %A_ScriptDir%\lib\pasteLock.ahk
#Include %A_ScriptDir%\lib\Customizer.ahk
#Include %A_ScriptDir%\lib\API.ahk
#Include %A_ScriptDir%\lib\translations.ahk
#Include %A_ScriptDir%\lib\multi.ahk
#Include %A_ScriptDir%\lib\aboutgui.ahk
#Include %A_ScriptDir%\src\ui\native\Theme.ahk
#Include %A_ScriptDir%\src\ui\native\Toast.ahk
#Include %A_ScriptDir%\src\ui\native\Hud.ahk
#Include %A_ScriptDir%\src\ui\native\RingGeom.ahk
#Include %A_ScriptDir%\src\ui\native\Ring.ahk
#Include %A_ScriptDir%\src\ui\native\SettingsWin.ahk
#Include %A_ScriptDir%\src\ui\native\AboutWin.ahk
#Include %A_ScriptDir%\src\ui\native\IgnoredWindowsWin.ahk
#Include %A_ScriptDir%\src\ui\native\RuleDialog.ahk
#Include %A_ScriptDir%\src\ui\native\TrayMenuWin.ahk
#Include %A_ScriptDir%\src\core\clipboard.ahk
#Include %A_ScriptDir%\src\core\cliptype.ahk
#Include %A_ScriptDir%\src\core\imageclip.ahk
#Include %A_ScriptDir%\src\core\vault.ahk
#Include %A_ScriptDir%\src\core\transforms.ahk
#Include %A_ScriptDir%\src\core\rules.ahk
#Include %A_ScriptDir%\lib\gdiplus.ahk
#Include %A_ScriptDir%\lib\HotkeyParser.ahk
#Include %A_ScriptDir%\lib\anticj_func_labels.ahk
#Include %A_ScriptDir%\src\core\settings.ahk
#Include %A_ScriptDir%\src\core\history.ahk
#Include %A_ScriptDir%\lib\vendor\WebView2\WebView2.ahk
#Include %A_ScriptDir%\lib\vendor\JSON.ahk
#Include %A_ScriptDir%\src\ui\web\WebHost.ahk
#Include %A_ScriptDir%\src\ui\web\WebRing.ahk
#Include %A_ScriptDir%\src\ui\web\WebOverlay.ahk
#Include %A_ScriptDir%\src\ui\web\WebCard.ahk
#Include %A_ScriptDir%\src\ui\web\WebToast.ahk
#Include %A_ScriptDir%\src\ui\web\WebSettings.ahk
#Include %A_ScriptDir%\src\ui\web\WebTray.ahk
#Include %A_ScriptDir%\src\ui\web\HistoryWin.ahk
#Include %A_ScriptDir%\src\ui\web\HelpWin.ahk
#Include %A_ScriptDir%\lib\pluginManager.ahk
#Include %A_ScriptDir%\src\ui\web\OrganizerWin.ahk
#Include %A_ScriptDir%\lib\SQLiteDB\SQLiteDB.ahk
#Include %A_ScriptDir%\lib\settingsHelper.ahk
#Include *i %A_ScriptDir%\plugins\_registry.ahk
