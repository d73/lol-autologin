; ========================================================================================
; Documentation:
; 	https://www.autohotkey.com/docs/v2/
; 	http://ahkscript.org/docs/AutoHotkey.htm
; 	https://www.autohotkey.com/docs/v2/Hotkeys.htm
; 	https://www.autohotkey.com/docs/v2/KeyList.htm
; ========================================================================================


#Requires AutoHotkey v2.0
#SingleInstance		FORCE
InstallKeybdHook()
Persistent()
try SetWorkingDir	"C:\Temp"
SetNumLockState		"On"
SetScrollLockState	"Off"
SetCapsLockState	"Off"



; ========================================================================================
; Path definitions
; ========================================================================================

nirCmd			:= "C:\Apps\Misc\nirCmd.exe"
psShutdown		:= "C:\Apps\PSTools\psShutdown.exe"
screenSaver		:= "C:\windows\system32\mystify.scr"

CONFIG_FILE		:= A_ScriptDir "\generic-ahk-launcher.ini"
USAGE_FILE		:= A_ScriptDir "\generic-ahk-launcher.data"
OPTIONS_FILE	:= A_ScriptDir "\generic-ahk-launcher.options"



; ========================================================================================
; Username+Password Autofill Launcher setup
; ========================================================================================

if FileExist(A_ScriptDir "\lightning_bolt.ico")
	TraySetIcon(A_ScriptDir "\lightning_bolt.ico")
A_IconTip := "AHK Automation" Chr(10) "Hotkey = Ctrl+Shift+Z"

picker			:= 0
accountPicker	:= 0
fillInProgress	:= false
lastTextClick	:= 0
SetTitleMatchMode(3)
OnError(ShowUnexpectedError)

Hotkey("~LButton Up", RememberTextClick)
RegisterPickerHotkeys()
RegisterConfiguredLauncherHotkey()cd



; ========================================================================================
; Sleep via keyboard
; ========================================================================================

; ~NumLock & NumpadDIV::	Run(psShutdown " -d -t 0", , "Min") ; Sleep (old, unused)
~NumLock     & NumpadDIV::	Run(nirCmd " monitor off")      ; Monitor off
~NumpadSUB   & NumPadMULT::	Run(nirCmd " monitor off")      ; Monitor off
~NumPadMULT  & NumpadSUB::	Run(screenSaver " /s")          ; Screen Saver



; ========================================================================================
; Volume control via mouse/keyboard
; ========================================================================================

; commenting this out for now and using Logitech mouse to control sound volume
; ~Volume_Up::
;	Run(nirCmd " changesysvolume  5243")
;	RETURN
;
; ~Volume_Down::
;	Run(nirCmd " changesysvolume -5243")
;	RETURN


; ========================================================================================
; Move window with DOWN mouse thumb button
; ========================================================================================

XButton1 UP::
XButton2 UP::
{
	MOUSEGETPOS(&mouseX, &mouseY, &windowUnderMouseID, &winClassUnderMouseID)
	try WINACTIVATE("ahk_id " windowUnderMouseID)
	SENDINPUT("+#{Right}")
}



; ========================================================================================
; Username+Password Autofill Launcher
; ========================================================================================

^+Z::	OpenLauncher()



; ========================================================================================
; Activate WhisperTyping with CAPSLOCK 
; 	This doesn't work and I'm not sure why. Oh well.
; ========================================================================================

; CapsLock::
; 	SENDINPUT("{LWIN down}{LCONTROL down}")
; 	RETURN
; CapsLock UP::
; 	SENDINPUT("{LWIN up}{LCONTROL up}")
; 	RETURN



; ========================================================================================
; Launcher hotkey registration and entry point
; ========================================================================================

RegisterConfiguredLauncherHotkey()
{
	global CONFIG_FILE

	hotkeyName := Trim(IniRead(CONFIG_FILE, "Launcher", "Hotkey", ""))
	if hotkeyName = ""
		return

	try {
		binding := LauncherHotkeyBinding(hotkeyName)
		if binding = "^+z" && !RegExMatch(hotkeyName, "[~$*<>]")
			return
		if IsReservedLauncherHotkey(binding, InStr(hotkeyName, "*")) {
			ShowNotice("Launcher hotkey conflicts with an existing binding. Ctrl+Shift+Z opens the picker.")
			return
		}
		Hotkey(hotkeyName, OpenLauncher)
	} catch {
		ShowNotice("Could not register the configured launcher hotkey. Ctrl+Shift+Z opens the picker.")
	}
}

LauncherHotkeyBinding(hotkeyName)
{
	; Ignore hook prefixes and modifier order when comparing against the existing hotkeys.
	keyUp := RegExMatch(hotkeyName, "i)\s+up$")
	chord := ""
	for part in StrSplit(RegExReplace(hotkeyName, "i)\s+up$"), "&") {
		if !RegExMatch(Trim(part), "^([~$*<>^+!#]*)(.+)$", &key)
			return ""
		modifiers := ""
		for symbol in StrSplit("^+!#")
			if InStr(key[1], symbol)
				modifiers .= symbol
		name := GetKeyName(key[2])
		chord .= (chord = "" ? "" : " & ") modifiers (name = "" ? key[2] : name)
	}
	return StrLower(chord (keyUp ? " up" : ""))
}

IsReservedLauncherHotkey(binding, wildcard := false)
{
	if RegExMatch(binding, "^(?:\^\+z|xbutton[12]|numlock & numpaddiv|numpadsub & numpadmult|numpadmult & numpadsub)(?: up)?$")
		return true
	return binding = "lbutton up" || (wildcard && RegExMatch(binding, "^[\^+]*z(?: up)?$"))
}

OpenLauncher(*)
{
	global CONFIG_FILE
	static initialized := false

	if !FileExist(CONFIG_FILE) {
		ShowError("Could not find generic-ahk-launcher.ini.")
		return
	}

	; The stand-alone launcher performed the legacy cleanup at launch.
	; Opening the launcher for the first time keeps that timing separate from script reloads.
	if !initialized {
		initialized := true
		try MigrateAccountUsage()
		catch
			ShowNotice("Could not finish moving last-used times to generic-ahk-launcher.data.")
	}
	OpenPicker()
}



; ========================================================================================
; Account picker and keyboard shortcuts
; ========================================================================================

RememberTextClick(*) {
	global lastTextClick
	lastTextClick := 0
	if A_Cursor != "IBeam"
		return
	MouseGetPos(, , &hwnd)
	if hwnd && WinActive(hwnd)
		lastTextClick := {hwnd: hwnd, pid: WinGetPID(hwnd)}
}

OpenPicker(*) {
	global picker, lastTextClick, fillInProgress
	if fillInProgress
		return
	try {
		if picker {
			picker.Show("NA")
			return
		}
		click := lastTextClick
		lastTextClick := 0
		hwnd := WinExist("A")
		title := hwnd ? WinGetTitle(hwnd) : ""
		processPath := ""
		if hwnd
			try processPath := WinGetProcessPath(hwnd)

		appConfig := processPath = "" ? false : ReadAppConfig(title, processPath)
		if !appConfig {
			ShowProfileManager({title: title, executable: processPath})
			return
		}
		target := {hwnd: hwnd, title: title, pid: WinGetPID(hwnd), config: appConfig}
		if !click || click.hwnd != hwnd || click.pid != target.pid
			throw LauncherError("Click the username text box in " title ", then press the launcher hotkey again.")
		ShowAccountPicker(target)
	} catch LauncherError as err {
		ClosePicker()
		ShowError(err.Message)
	} catch as err {
		ClosePicker()
		ShowError("Could not open the account picker. (" Type(err) ")")
	}
}

ShowAccountPicker(target, position := "", accounts := 0, page := 1) {
	global picker, accountPicker
	VerifyWindow(target)
	if !accounts
		accounts := ListAccounts(target.config.credentialTarget)
	pageSize := PickerPageSize(target)
	pageCount := Max(1, Ceil(accounts.Length / pageSize))
	page := Min(page, pageCount)
	offset := (page - 1) * pageSize
	visibleAccounts := []
	Loop Min(pageSize, accounts.Length - offset)
		visibleAccounts.Push(accounts[offset + A_Index])
	usage := ReadAccountUsage()
	; WS_EX_NOACTIVATE preserves focus in the app when the user clicks an account.
	picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox +E0x08000000", "Choose an account for " target.title)
	picker.SetFont("s10", "Segoe UI")
	accountPicker := {target: target, accounts: visibleAccounts,
		shortcutCount: visibleAccounts.Length > 1 ? Min(9, visibleAccounts.Length) : 0}
	if !accounts.Length
		picker.AddText("xm", "No saved logins match this app.")
	else {
		picker.AddText("xm w215", "Username")
		picker.AddText("x+8 yp w145", "Last Used")
	}
	for row, account in visibleAccounts {
		label := StrReplace(account.username, "&", "&&")
		if row <= accountPicker.shortcutCount
			label := "[" row "] " label
		picker.AddButton("xm w215 h28", label).OnEvent("Click", SelectPickerAccount.Bind(accountPicker, row))
		picker.AddText("x+8 yp w145 h28 +0x200", AccountLastUsed(account, usage))
		AddIconButton(picker, "x+8 yp w36 h28", Chr(0xE70F), "Edit login",
			OpenEditor.Bind(target, account, 0))
	}
	if pageCount > 1 {
		previous := AddIconButton(picker, "xm w36 h28", Chr(0xE76B), "Previous page",
			ChangePickerPage.Bind(accountPicker, accounts, page - 1))
		previous.Enabled := page > 1
		picker.AddText("x+8 yp w120 h28 +0x200 Center", "Page " page " of " pageCount)
		next := AddIconButton(picker, "x+8 yp w36 h28", Chr(0xE76C), "Next page",
			ChangePickerPage.Bind(accountPicker, accounts, page + 1))
		next.Enabled := page < pageCount
	}
	hint := accountPicker.shortcutCount ? "Press 1–" accountPicker.shortcutCount " to fill · " : ""
	picker.AddText("xm", hint "Esc to cancel")
	picker.AddButton("xm w412", "Add Login").OnEvent("Click", OpenEditor.Bind(target, 0, 0))
	picker.OnEvent("Close", ClosePicker)
	picker.Show("NA " position)
}

ChangePickerPage(state, accounts, page, *) {
	global accountPicker
	if accountPicker != state
		return
	position := PickerPosition()
	ClosePicker()
	ShowAccountPicker(state.target, position, accounts, page)
}

PickerPageSize(target) {
	height := A_ScreenHeight
	monitor := DllCall("MonitorFromWindow", "Ptr", target.hwnd, "UInt", 2, "Ptr")
	info := Buffer(40, 0) ; MONITORINFO
	NumPut("UInt", info.Size, info)
	if monitor && DllCall("GetMonitorInfoW", "Ptr", monitor, "Ptr", info)
		height := NumGet(info, 32, "Int") - NumGet(info, 24, "Int")
	; Reserve space for the title, heading, page controls, and footer at the GUI's DPI.
	return Max(1, Floor((height * 96 / A_ScreenDPI - 185) / 38))
}

RegisterPickerHotkeys() {
	HotIf(PickerHotkeyApplies)
	try {
		Loop 9 {
			Hotkey("$" A_Index, PickWithShortcut.Bind(A_Index), "I1")
			Hotkey("$Numpad" A_Index, PickWithShortcut.Bind(A_Index), "I1")
		}
		Hotkey("$Esc", ClosePickerShortcut, "I1")
	} finally HotIf()
}

PickerHotkeyApplies(hotkeyName) {
	global accountPicker
	active := accountPicker
	if !active
		return false
	if RegExMatch(hotkeyName, "[1-9]$", &slot) && Integer(slot[0]) > active.shortcutCount
		return false
	; The active HWND and its PID must still belong to the original app.
	try return WinActive(active.target.hwnd) && WinGetPID(active.target.hwnd) = active.target.pid
	catch
		return false
}

PickWithShortcut(row, hotkeyName) {
	global accountPicker
	active := accountPicker
	if active && PickerHotkeyApplies(hotkeyName)
		SelectPickerAccount(active, row)
}

ClosePickerShortcut(hotkeyName) {
	if PickerHotkeyApplies(hotkeyName)
		ClosePicker()
}

SelectPickerAccount(state, row, *) {
	global accountPicker, fillInProgress
	previousCritical := Critical("On")
	try {
		if accountPicker != state || fillInProgress
			return
		ClosePicker()
		fillInProgress := true
	} finally Critical(previousCritical)
	try FillAccount(state.target, state.accounts[row])
	finally fillInProgress := false
}



; ========================================================================================
; Saved login manager
; ========================================================================================

ShowProfileManager(app, position := "") {
	global picker
	if !app.HasOwnProp("accounts") {
		app.accounts := ReadManagedAccounts()
		try PruneLoginOptions()
		catch
			ShowNotice("Could not clean up the saved Send Enter preferences.")
	}
	picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "Manage Saved Logins")
	picker.SetFont("s10", "Segoe UI")

	filter := picker.AddEdit("xm w449 h28")
	static cue := "Filter by username, executable, or target..."
	SendMessage(0x1501, 1, StrPtr(cue), filter) ; EM_SETCUEBANNER
	picker.AddButton("x+8 yp w105 h28", "Add Login").OnEvent("Click", OpenEditor.Bind(0, 0, app))
	edit := AddIconButton(picker, "x+8 yp w34 h28", Chr(0xE70F), "Edit selected",
		(*) => EditManagedProfile(app, rows, rows.GetNext()))
	AddIconButton(picker, "x+6 yp w34 h28", Chr(0xE71B), "Add app mapping", (*) => AddAppMapping(app, rows))
	AddIconButton(picker, "x+6 yp w34 h28", Chr(0xE713), "Edit config", OpenConfig.Bind(false))
	AddIconButton(picker, "x+6 yp w34 h28", Chr(0xE72C), "Refresh", RefreshManagedLogins)
	rows := picker.AddListView("xm w730 r12 -Multi", ["Username", "Executable", "Cred Target", "Last Used"])
	rows.ModifyCol(1, "145 Sort")
	rows.ModifyCol(2, 245)
	rows.ModifyCol(3, 194)
	rows.ModifyCol(4, "140 NoSort")
	footer := picker.AddText("xm w730", "")
	selectedExecutable := picker.AddText("xm w730 +0x180 +0x4000", "") ; SS_NOTIFY | SS_NOPREFIX | SS_ENDELLIPSIS
	rows.OnEvent("DoubleClick", EditManagedProfile.Bind(app))
	rows.OnEvent("ItemSelect", UpdateSelection)
	filter.OnEvent("Change", Populate)
	picker.OnEvent("Escape", ClosePicker)
	picker.OnEvent("Close", ClosePicker)
	paths := ReadMappedExecutables()
	Populate()
	picker.Show(position)

	Populate(*) {
		usage := ReadAccountUsage()
		query := Trim(filter.Value)
		rows.Delete()
		for _, account in app.accounts {
			mappedPaths := AccountExecutablePaths(account.target, paths)
			executables := ExecutableNames(mappedPaths)
			if query != "" && !InStr(account.username, query) && !InStr(executables, query)
				&& !InStr(account.target, query) && !InStr(StrReplace(mappedPaths, "`n", "; "), query)
				continue
			rows.Add("", account.username, executables, account.target, AccountLastUsed(account, usage))
		}
		count := rows.GetCount()
		footer.Text := count (count = 1 ? " saved login" : " saved logins")
			. " · Double-click a row to edit · Esc to close"
		UpdateSelection()
	}

	UpdateSelection(*) {
		row := rows.GetNext()
		edit.Enabled := row != 0
		content := row ? rows.GetText(row, 2) : ""
		selectedExecutable.Text := content
		SetControlTooltip(selectedExecutable, content)
	}

	RefreshManagedLogins(*) {
		app.accounts := ReadManagedAccounts(app.accounts)
		paths := ReadMappedExecutables()
		Populate()
	}
}

ReadManagedAccounts(previous := 0) {
	accountsByTarget := Map()
	accountsByTarget.CaseSense := "Off"
	for filter in ReadCredentialFilters() {
		try accounts := ListAccounts(filter)
		catch LauncherError
			continue
		for account in accounts
			accountsByTarget[account.target] := account
	}
	; Retain known launcher logins if their mappings were removed during this session.
	if previous {
		for name, account in previous {
			if accountsByTarget.Has(name)
				continue
			try accounts := ListAccounts(name)
			catch LauncherError {
				accountsByTarget[name] := account
				continue
			}
			if accounts.Length
				accountsByTarget[name] := accounts[1]
		}
	}
	return accountsByTarget
}

ReadMappedExecutables() {
	paths := []
	for section in StrSplit(IniRead(CONFIG_FILE), "`n", "`r") {
		if section = "Launcher"
			continue
		filter := IniRead(CONFIG_FILE, section, "CredentialTarget", "")
		try ValidateTargetFilter(filter)
		catch LauncherError
			continue
		executable := NormalizeExecutablePath(IniRead(CONFIG_FILE, section, "Executable", ""))
		if IsAbsoluteExecutable(executable) && !HasExecutableWildcards(executable)
			paths.Push({filter: filter, path: executable})
	}
	return paths
}

AccountExecutablePaths(target, mappings) {
	matched := ""
	for mapping in mappings {
		if MatchesCredentialTarget(target, mapping.filter)
			matched .= mapping.path "`n"
	}
	return Sort(RTrim(matched, "`n"), "U")
}

ExecutableNames(paths) {
	if paths = ""
		return "(unmapped)"
	names := Map()
	names.CaseSense := "Off"
	display := ""
	for path in StrSplit(paths, "`n") {
		SplitPath(path, &filename)
		if names.Has(filename)
			continue
		names[filename] := true
		display .= (display = "" ? "" : "; ") filename
	}
	return display
}

AddExecutablePathsField(gui, label, paths, width) {
	gui.AddText("xm", label)
	if paths = ""
		paths := "(unmapped)"
	pathCount := StrSplit(paths, "`n").Length
	options := "xm w" width " r" Min(pathCount, 3) " ReadOnly"
	if pathCount > 1
		options .= " Multi VScroll HScroll"
	gui.AddEdit(options, paths)
}

EditManagedProfile(app, rows, row) {
	if row
		OpenEditor(0, app.accounts[rows.GetText(row, 3)], app)
}

AddAppMapping(app, rows) {
	row := rows.GetNext()
	target := row ? rows.GetText(row, 3) : ""
	paths := row ? AccountExecutablePaths(target, ReadMappedExecutables()) : ""
	OpenMappingEditor(app, target, paths)
}

AddIconButton(gui, options, icon, description, action) {
	button := gui.AddButton(options, icon)
	button.SetFont("s11", "Segoe MDL2 Assets")
	SetControlTooltip(button, description)
	button.OnEvent("Click", action)
	return button
}

SetControlTooltip(control, description) {
	gui := control.Gui
	if !gui.HasOwnProp("tooltipHwnd") {
		gui.tooltipHwnd := DllCall("CreateWindowExW", "UInt", 0x8, "Str", "tooltips_class32",
			"Ptr", 0, "UInt", 0x80000003, "Int", 0, "Int", 0, "Int", 0, "Int", 0,
			"Ptr", gui.Hwnd, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
		gui.tooltipText := Map()
		if gui.tooltipHwnd
			DllCall("SendMessageW", "Ptr", gui.tooltipHwnd, "UInt", 0x418, "Ptr", 0, "Ptr", 680)
	}
	if !gui.tooltipHwnd
		return

	; TOOLINFOW. The tooltip window belongs to this GUI and shares its lifetime.
	info := Buffer(24 + 6 * A_PtrSize, 0)
	NumPut("UInt", info.Size, "UInt", 0x11, "Ptr", gui.Hwnd, "Ptr", control.Hwnd, info)
	content := Buffer(StrPut(description, "UTF-16") * 2)
	StrPut(description, content, "UTF-16")
	NumPut("Ptr", content.Ptr, info, 24 + 3 * A_PtrSize)
	message := gui.tooltipText.Has(control.Hwnd) ? 0x439 : 0x432 ; TTM_UPDATETIPTEXTW / TTM_ADDTOOLW
	DllCall("SendMessageW", "Ptr", gui.tooltipHwnd, "UInt", message, "Ptr", 0, "Ptr", info)
	gui.tooltipText[control.Hwnd] := content
}



; ========================================================================================
; Launcher configuration and app mappings
; ========================================================================================

OpenConfig(loginSaved, *) {
	global picker
	try Run('notepad.exe "' CONFIG_FILE '"')
	catch {
		ShowError(loginSaved ? "Login saved, but generic-ahk-launcher.ini could not be opened in Notepad."
			: "Could not open generic-ahk-launcher.ini in Notepad.")
		return false
	}
	if picker
		picker.Opt("-AlwaysOnTop")
	return true
}

OpenMappingEditor(app, credentialTarget, existingPaths := "") {
	global picker
	position := PickerPosition()
	ClosePicker()
	picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox +OwnDialogs", "Add App Mapping")
	picker.SetFont("s10", "Segoe UI")
	picker.AddText("xm w200", "Executable")
	picker.AddText("x+0 yp w300 Right", "Full path to .exe")
	exeBox := picker.AddEdit("xm w456 h27", app.executable)
	AddIconButton(picker, "x+8 yp w36 h27", Chr(0xE838), "Browse for an executable", BrowseExecutable.Bind(exeBox))
	picker.AddText("xm w175", "Window Title")
	picker.AddText("x+0 yp w325 Right", "Optional — leave blank for any window")
	titleBox := picker.AddEdit("xm w500", app.title)
	picker.AddText("xm w200", "Credential Target")
	picker.AddText("x+0 yp w300 Right", "Exact target or prefix*")
	targetBox := picker.AddEdit("xm w500", credentialTarget)
	if existingPaths != ""
		AddExecutablePathsField(picker, "Existing Mappings", existingPaths, 500)
	picker.AddText("xm", "Saves a new section to generic-ahk-launcher.ini and returns to the list.")
	picker.AddButton("xm+312 w90", "Cancel").OnEvent("Click", ReturnToPicker.Bind(0, app))
	picker.AddButton("x+8 yp w90 Default", "Save").OnEvent("Click", SaveMappingEditor.Bind(app, titleBox, exeBox, targetBox))
	picker.OnEvent("Escape", ReturnToPicker.Bind(0, app))
	picker.OnEvent("Close", ReturnToPicker.Bind(0, app))
	picker.Show(position)
}

BrowseExecutable(exeBox, *) {
	file := FileSelect(3, NormalizeExecutablePath(exeBox.Value), "Choose an executable", "Executables (*.exe)")
	if file != ""
		exeBox.Value := file
}

SaveMappingEditor(app, titleBox, exeBox, targetBox, *) {
	try SaveAppMapping(Trim(titleBox.Value), exeBox.Value, Trim(targetBox.Value))
	catch LauncherError as err {
		ShowError(err.Message)
		return
	} catch {
		ShowError("Could not save the app mapping in generic-ahk-launcher.ini.")
		return
	}
	ReturnToPicker(0, app)
}

SaveAppMapping(title, executable, credentialTarget) {
	executable := NormalizeExecutablePath(executable)
	if !RegExMatch(executable, "i)^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+\\)")
		throw LauncherError("Enter an absolute path to the executable, including the drive or network share.")
	if RegExMatch(executable, "i)\.lnk$") {
		try FileGetShortcut(executable, &executable)
		catch
			throw LauncherError("Could not read the shortcut. Enter its target executable path.")
		executable := NormalizeExecutablePath(executable)
	}
	if HasExecutableWildcards(executable)
		throw LauncherError("Enter one executable path without wildcards.")
	if !IsAbsoluteExecutable(executable)
		throw LauncherError("Enter the executable file path ending in .exe.")
	if !(attributes := FileExist(executable)) || InStr(attributes, "D")
		throw LauncherError("The executable could not be found or accessed:`n" executable)
	ValidateTargetFilter(credentialTarget)
	if FindAppMapping(title, executable, title = "") != ""
		throw LauncherError(title = "" ? "A mapping already exists for this executable with no window title."
			: "A mapping already exists for this window title and executable.")

	sections := Map()
	sections.CaseSense := "Off"
	for name in StrSplit(IniRead(CONFIG_FILE), "`n", "`r")
		sections[name] := true
	base := title
	if base = ""
		SplitPath(executable, &base)
	base := Trim(RegExReplace(base, "[\[\]]", " "))
	if base = ""
		base := "App"
	section := base
	suffix := 1
	while sections.Has(section) {
		suffix += 1
		section := base " (" suffix ")"
	}
	IniWrite("WindowTitle=" title "`nExecutable=" executable "`nCredentialTarget=" credentialTarget,
		CONFIG_FILE, section)
}

IsAbsoluteExecutable(path) {
	return RegExMatch(path, "i)^(?:[a-z]:\\|\\\\[^\\]+\\[^\\]+\\).*\.exe\z")
}

HasExecutableWildcards(path) {
	return InStr(path, "*") || InStr(SubStr(path, SubStr(path, 1, 4) = "\\?\" ? 5 : 1), "?")
}

NormalizeExecutablePath(path) {
	path := Trim(path, ' `t`r`n"' Chr(0x201C) Chr(0x201D))
	if InStr(path, "%")
		path := ComObject("WScript.Shell").ExpandEnvironmentStrings(path)
	return StrReplace(path, "/", "\")
}



; ========================================================================================
; Saved login editor
; ========================================================================================

OpenEditor(target, account, app, *) {
	global picker
	position := PickerPosition()
	ClosePicker()
	picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", account ? "Edit Login" : "Add Login")
	picker.SetFont("s10", "Segoe UI")
	filter := target ? target.config.credentialTarget : ""
	defaultTarget := SubStr(filter, -1) = "*" ? SubStr(filter, 1, -1) : filter
	picker.AddText("xm w170", "Credential Target")
	picker.AddText("x+0 yp w210 Right", "Exact name (no * wildcard)")
	targetName := picker.AddEdit("xm w380", account ? account.target : defaultTarget)
	if account
		AddExecutablePathsField(picker, "Mapped Executables", AccountExecutablePaths(account.target, ReadMappedExecutables()), 380)
	picker.AddText("xm", "Username")
	username := picker.AddEdit("xm w380", account ? account.username : "")
	picker.AddText("xm w150", "Password")
	if account
		picker.AddText("x+0 yp w230 Right", "Leave blank to keep current")
	password := picker.AddEdit("xm w336 h27 Password")
	AddIconButton(picker, "x+8 yp w36 h27", Chr(0xE7B3), "Show password", TogglePassword.Bind(password))
	try sendEnter := !account || !ReadLoginOptions().Has(account.target)
	catch {
		ClosePicker()
		ShowError("Could not read the saved Send Enter preferences.")
		ReturnToPicker(target, app)
		return
	}
	enterOption := picker.AddCheckBox("xm Checked" Integer(sendEnter), "Send Enter after password")
	mappingOption := 0
	if !target && !account && app.executable != "" {
		label := app.title
		if label = ""
			SplitPath(app.executable, &label)
		mappingOption := picker.AddCheckBox("xm", "Also add an app mapping for " label)
	}
	picker.AddButton("xm+192 w90", "Cancel").OnEvent("Click", ReturnToPicker.Bind(target, app))
	picker.AddButton("x+8 yp w90 Default", "Save")
		.OnEvent("Click", SaveEditor.Bind(target, account, app, targetName, username, password, enterOption, mappingOption))
	picker.OnEvent("Escape", ReturnToPicker.Bind(target, app))
	picker.OnEvent("Close", ReturnToPicker.Bind(target, app))
	picker.Show(position)
}

TogglePassword(password, button, *) {
	masked := SendMessage(0xD2, 0, 0, password) != 0 ; EM_GETPASSWORDCHAR
	SendMessage(0xCC, masked ? 0 : 0x25CF, 0, password) ; EM_SETPASSWORDCHAR
	DllCall("InvalidateRect", "Ptr", password.Hwnd, "Ptr", 0, "Int", true)
	button.Text := Chr(masked ? 0xED1A : 0xE7B3)
	SetControlTooltip(button, masked ? "Hide password" : "Show password")
}

SaveEditor(target, account, app, targetBox, usernameBox, passwordBox, enterOption, mappingOption, *) {
	global picker
	picker.Opt("+OwnDialogs")
	name := Trim(targetBox.Value)
	username := Trim(usernameBox.Value)
	password := passwordBox.Value
	if name = "" || username = "" || (!account && password = "") {
		ShowError("Enter a target name, username, and password.")
		return
	}
	if InStr(name, "`r") || InStr(name, "`n") {
		ShowError("The credential target must fit on one line.")
		return
	}
	if InStr(name, "*") {
		ShowError("Enter a literal target name. The * wildcard is only for the app mapping.")
		return
	}
	try cleanedOldOption := SaveLoginWithOptions(account, name, username, password, enterOption.Value)
	catch LauncherError as err {
		ShowError(err.Message)
		return
	} catch {
		ShowError("Could not save the login in Windows Credential Manager.")
		return
	}
	if !cleanedOldOption
		ShowError("Login saved, but the previous target’s Send Enter preference could not be removed.")
	if account && account.target !== name {
		try UpdateAccountUsage(name, account.target)
		catch
			ShowError("Login saved, but the last-used time could not be moved to the new target name.")
	}
	if !target && app.HasOwnProp("accounts") {
		try accounts := ListAccounts(name)
		catch
			accounts := []
		if accounts.Length {
			if account && app.accounts.Has(account.target)
				app.accounts.Delete(account.target)
			app.accounts[name] := accounts[1]
		}
	}
	if mappingOption && mappingOption.Value {
		OpenMappingEditor(app, name)
		return
	}
	if !target && account {
		ReturnToPicker(target, app)
		if OpenConfig(true) && !IsMappedCredential(name)
			ShowNotice("Update the app's CredentialTarget to show this login in the picker.")
		return
	}
	if (target && !MatchesCredentialTarget(name, target.config.credentialTarget))
		|| (!target && !IsMappedCredential(name)) {
		message := target ? "Login saved. Update this app's CredentialTarget in generic-ahk-launcher.ini to show it in the picker."
			: "Login saved. Add an app mapping for its credential target to show it here."
		MsgBox(message, "Login Launcher", "Iconi")
		ReturnToPicker(target, app)
		return
	}
	ReturnToPicker(target, app)
}

ReturnToPicker(target, app, *) {
	try {
		position := PickerPosition()
		ClosePicker()
		if target
			ShowAccountPicker(target, position)
		else
			ShowProfileManager(app, position)
	} catch LauncherError as err {
		ClosePicker()
		ShowError(err.Message)
	} catch {
		ClosePicker()
		ShowError("Could not reopen the account picker.")
	}
}

ReadAppConfig(title, processPath) {
	section := FindAppMapping(title, processPath)
	if section = ""
		return false
	credentialTarget := IniRead(CONFIG_FILE, section, "CredentialTarget", "")
	if credentialTarget = ""
		throw LauncherError("Set a CredentialTarget for [" section "] in generic-ahk-launcher.ini.")
	ValidateTargetFilter(credentialTarget)
	return {executable: processPath, credentialTarget: credentialTarget}
}

FindAppMapping(title, processPath, allowFallback := true) {
	titleMatches := []
	executableMatches := []
	for name in StrSplit(IniRead(CONFIG_FILE), "`n", "`r") {
		if name = "Launcher" || NormalizeExecutablePath(IniRead(CONFIG_FILE, name, "Executable", "")) != processPath
			continue
		titles := Trim(IniRead(CONFIG_FILE, name, "WindowTitles", ""))
		exactTitle := Trim(IniRead(CONFIG_FILE, name, "WindowTitle", ""))
		if titles = "" && exactTitle = "" {
			if allowFallback
				executableMatches.Push(name)
		} else if title != "" && (titles != "" ? MatchesTitle(title, titles) : title = exactTitle)
			titleMatches.Push(name)
	}
	if titleMatches.Length > 1
		throw LauncherError("Multiple app mappings match '" title "'.")
	if titleMatches.Length
		return titleMatches[1]
	if executableMatches.Length > 1
		throw LauncherError("Multiple app mappings with no window title match '" processPath "'.")
	return executableMatches.Length ? executableMatches[1] : ""
}

ValidateTargetFilter(credentialTarget) {
	if credentialTarget = "" || credentialTarget = "*"
		throw LauncherError("Enter a credential target or a non-empty prefix ending with *.")
	if InStr(SubStr(credentialTarget, 1, -1), "*")
		throw LauncherError("CredentialTarget only supports a wildcard at the end of a prefix.")
}

MatchesTitle(title, configuredTitles) {
	for name in StrSplit(configuredTitles, ",") {
		if title = Trim(name)
			return true
	}
	return false
}



; ========================================================================================
; Picker window and autofill
; ========================================================================================

PickerPosition() {
	if !picker
		return ""
	picker.GetPos(&x, &y)
	return "x" x " y" y
}

ClosePicker(*) {
	global picker, accountPicker
	accountPicker := 0
	gui := picker
	picker := 0
	if gui
		gui.Destroy()
}

FillAccount(target, account, *) {
	stage := "Reading the selected credential from Windows Credential Manager"
	try {
		VerifyWindow(target, true)
		credential := ReadAccount(account)
		stage := "Reading the Send Enter preference"
		sendEnter := !ReadLoginOptions().Has(account.target)

		stage := "Filling the username"
		VerifyWindow(target, true)
		SendText(account.username)
		Sleep(100)

		stage := "Tabbing to the password box"
		VerifyWindow(target, true)
		SendInput("{Tab}")
		Sleep(100)

		stage := "Filling the password"
		VerifyWindow(target, true)
		SendText(credential)
		if sendEnter {
			stage := "Submitting the login"
			VerifyWindow(target, true)
			SendInput("{Enter}")
		}
		try UpdateAccountUsage(account.target)
		catch
			ShowNotice("Could not save the last-used time.")
	} catch LauncherError as err {
		ShowError(err.Message)
	} catch as err {
		ShowError("Autofill stopped while " StrLower(stage) ". (" Type(err) ")")
	}
}



; ========================================================================================
; Last-used times and login options
; ========================================================================================

AccountLastUsed(account, usage) {
	stamp := usage.Get(account.target, "")
	if RegExMatch(stamp, "^\d{14}$") {
		try {
			formatted := FormatTime(stamp, "MM/dd/yyyy HH:mm")
			if formatted != ""
				return formatted
		}
	}
	return "No recorded use"
}

MigrateAccountUsage() {
	previousCritical := Critical("On")
	try {
		usage := ReadAccountUsage(&needsRewrite)
		keys := ImportLegacyUsage(IniRead(CONFIG_FILE, "Launcher"), usage)
		if needsRewrite || keys.Length
			WriteAccountUsage(usage)
		for key in keys
			IniDelete(CONFIG_FILE, "Launcher", key)
	} finally Critical(previousCritical)
}

ReadAccountUsage(&needsRewrite := false) {
	usage := Map()
	usage.CaseSense := "Off"
	needsRewrite := false
	if !FileExist(USAGE_FILE)
		return usage
	content := FileRead(USAGE_FILE, "UTF-8")
	if legacySection := RegExMatch(content, "m)^\[LastUsed\]\r?$") {
		ImportLegacyUsage(SubStr(content, legacySection), usage)
		content := SubStr(content, 1, legacySection - 1)
		needsRewrite := true
	}
	for line in StrSplit(content, "`n", "`r") {
		if RegExMatch(line, "^(.+)=([0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2})\z", &entry)
			KeepNewestUsage(usage, entry[1], RegExReplace(entry[2], "[- :]", ""))
		else if RegExMatch(line, "^(.+)=([0-9]{14})\z", &entry) {
			KeepNewestUsage(usage, entry[1], entry[2])
			needsRewrite := true
		}
	}
	return usage
}

ImportLegacyUsage(content, usage) {
	keys := []
	for line in StrSplit(content, "`n", "`r") {
		if !RegExMatch(line, "i)^(LastUsed_((?:[0-9A-F]{6})+)_[0-9A-F]*)=([0-9]{14})\z", &entry)
			continue
		encoded := entry[2]
		target := ""
		Loop StrLen(encoded) // 6
			target .= Chr(Integer("0x" SubStr(encoded, 6 * A_Index - 5, 6)))
		item := 0
		try item := LookupCredential(target)
		if item {
			try target := ReadStringPointer(item, 8)
			finally DllCall("Advapi32\CredFree", "Ptr", item)
		}
		KeepNewestUsage(usage, target, entry[3])
		keys.Push(entry[1])
	}
	return keys
}

KeepNewestUsage(usage, target, stamp) {
	if StrCompare(stamp, usage.Get(target, "")) > 0
		usage[target] := stamp
}

UpdateAccountUsage(target, oldTarget := "") {
	if InStr(target, "`r") || InStr(target, "`n")
		throw LauncherError("The credential target must fit on one line.")
	previousCritical := Critical("On")
	try {
		usage := ReadAccountUsage()
		if oldTarget = "" {
			if usage.Has(target)
				usage.Delete(target)
			usage[target] := A_Now
		} else {
			if !usage.Has(oldTarget)
				return
			stamp := usage.Delete(oldTarget)
			if usage.Has(target) {
				existing := usage.Delete(target)
				if StrCompare(existing, stamp) > 0
					stamp := existing
			}
			usage[target] := stamp
		}
		WriteAccountUsage(usage)
	} finally Critical(previousCritical)
}

WriteAccountUsage(usage) {
	content := ""
	for target, stamp in usage
		content .= target "=" FormatTime(stamp, "yyyy-MM-dd HH:mm:ss") "`r`n"
	WriteLauncherFile(USAGE_FILE, content)
}

WriteLauncherFile(path, content) {
	temporary := path ".tmp"
	try {
		file := FileOpen(temporary, "w", "UTF-8-RAW")
		try {
			if file.Write(content) != StrPut(content, "UTF-8") - 1
				throw LauncherError("Could not write all launcher data.")
		} finally file.Close()
		if !DllCall("MoveFileExW", "Str", temporary, "Str", path, "UInt", 0x9)
			throw LauncherError("Could not replace the launcher data file. Windows error " A_LastError ".")
	} finally {
		if FileExist(temporary)
			try FileDelete(temporary)
	}
}

ReadLoginOptions() {
	options := Map()
	options.CaseSense := "Off"
	try content := FileRead(OPTIONS_FILE, "UTF-8")
	catch OSError as err {
		if err.Number = 2 ; ERROR_FILE_NOT_FOUND
			return options
		throw err
	}
	for line in StrSplit(content, "`n", "`r") {
		if RegExMatch(line, "^(.+)=0\z", &entry)
			options[entry[1]] := true
	}
	return options
}

WriteLoginOptions(options) {
	content := ""
	for target in options
		content .= target "=0`r`n"
	WriteLauncherFile(OPTIONS_FILE, content)
}

WriteCredentialWithOptions(credential, name, oldTarget, sendEnter) {
	original := ReadLoginOptions()
	updated := original.Clone()
	changed := SetLoginOption(updated, name, sendEnter)
	if changed {
		try WriteLoginOptions(updated)
		catch
			throw LauncherError("Could not save the Send Enter preference. The login was not changed.")
	}
	if !DllCall("Advapi32\CredWriteW", "Ptr", credential, "UInt", 0, "Int") {
		errorCode := A_LastError
		if changed {
			try WriteLoginOptions(original)
			catch
				throw LauncherError("The login could not be saved, and the previous Send Enter preference could not be restored.")
		}
		throw LauncherError("Windows Credential Manager could not save the login. Windows error " errorCode ".")
	}

	; A failed delete leaves both credentials and both preferences intact.
	if oldTarget != "" {
		if !DllCall("Advapi32\CredDeleteW", "Str", oldTarget, "UInt", 1, "UInt", 0, "Int")
			throw LauncherError("The new login was saved, but Windows could not remove the old target. Both entries still exist.")
		if updated.Has(oldTarget) {
			updated.Delete(oldTarget)
			try WriteLoginOptions(updated)
			catch
				return false
		}
	}
	return true
}

SetLoginOption(options, name, sendEnter) {
	if sendEnter {
		if !options.Has(name)
			return false
		options.Delete(name)
		return true
	}
	if options.Has(name) {
		for savedName in options {
			if savedName = name {
				if savedName == name
					return false
				options.Delete(savedName)
				break
			}
		}
	}
	options[name] := true
	return true
}

PruneLoginOptions() {
	previousCritical := Critical("On")
	try {
		options := ReadLoginOptions()
		orphans := []
		for target in options {
			try item := LookupCredential(target)
			catch LauncherError
				continue
			if item
				DllCall("Advapi32\CredFree", "Ptr", item)
			else
				orphans.Push(target)
		}
		if !orphans.Length
			return
		for target in orphans
			options.Delete(target)
		WriteLoginOptions(options)
	} finally Critical(previousCritical)
}



; ========================================================================================
; Window checks and Windows Credential Manager
; ========================================================================================

VerifyWindow(target, requireActive := false) {
	hwnd := target.hwnd
	if !WinExist(hwnd) || WinGetPID(hwnd) != target.pid || WinGetTitle(hwnd) != target.title
		throw LauncherError("The original app window closed or changed.")
	if WinGetProcessPath(hwnd) != target.config.executable
		throw LauncherError("The active window's executable does not match its app mapping.")
	if requireActive && !WinActive(hwnd)
		throw LauncherError("Autofill stopped because the selected app lost focus.")
}

ReadCredentialFilters() {
	filters := Map()
	filters.CaseSense := "Off"
	for section in StrSplit(IniRead(CONFIG_FILE), "`n", "`r") {
		if section = "Launcher"
			continue
		filter := IniRead(CONFIG_FILE, section, "CredentialTarget", "")
		if filter != ""
			filters[filter] := true
	}
	return filters
}

IsMappedCredential(name) {
	for filter in ReadCredentialFilters() {
		try ValidateTargetFilter(filter)
		catch LauncherError
			continue
		if MatchesCredentialTarget(name, filter)
			return true
	}
	return false
}

ListAccounts(targetFilter) {
	accounts := []
	ValidateTargetFilter(targetFilter)
	if SubStr(targetFilter, -1) != "*" {
		item := LookupCredential(targetFilter)
		if item {
			try AddAccountMetadata(accounts, item)
			finally DllCall("Advapi32\CredFree", "Ptr", item)
		}
		return accounts
	}

	if !DllCall("Advapi32\CredEnumerateW", "Str", targetFilter,
		"UInt", 0, "UInt*", &count := 0, "Ptr*", &items := 0, "Int") {
		if A_LastError = 1168 ; ERROR_NOT_FOUND
			return accounts
		throw LauncherError("Could not list accounts in Windows Credential Manager. Windows error " A_LastError ".")
	}
	try {
		Loop count {
			item := NumGet(items, (A_Index - 1) * A_PtrSize, "Ptr")
			if NumGet(item, 4, "UInt") != 1 ; CRED_TYPE_GENERIC
				continue
			AddAccountMetadata(accounts, item)
		}
	} finally DllCall("Advapi32\CredFree", "Ptr", items)
	return accounts
}

AddAccountMetadata(accounts, item) {
	username := ReadStringPointer(item, 24 + A_PtrSize * 6)
	if username != ""
		accounts.Push({target: ReadStringPointer(item, 8), username: username, lastWritten: CredentialStamp(item)})
}

MatchesCredentialTarget(name, filter) {
	if SubStr(filter, -1) != "*"
		return name = filter
	return InStr(name, SubStr(filter, 1, -1)) = 1
}

CredentialStamp(item) {
	return NumGet(item, 8 + A_PtrSize * 2, "Int64")
}

LookupCredential(name) {
	if DllCall("Advapi32\CredReadW", "Str", name, "UInt", 1, "UInt", 0, "Ptr*", &item := 0, "Int")
		return item
	if A_LastError = 1168 ; ERROR_NOT_FOUND
		return 0
	throw LauncherError("Could not read the Windows credential. Windows error " A_LastError ".")
}

ReadAccount(account) {
	item := LookupCredential(account.target)
	if !item
		throw LauncherError("The selected login no longer exists.")
	try {
		if CredentialStamp(item) != account.lastWritten
			throw LauncherError("The saved login changed. Open the account picker again.")
		bytes := NumGet(item, 16 + A_PtrSize * 2, "UInt")
		password := NumGet(item, 16 + A_PtrSize * 3, "Ptr")
		if !password || !bytes || Mod(bytes, 2)
			throw LauncherError("The saved credential does not contain a UTF-16 password.")
		value := StrGet(password, bytes // 2, "UTF-16")
		if value = ""
			throw LauncherError("The saved credential has an empty password.")
		return value
	} finally DllCall("Advapi32\CredFree", "Ptr", item)
}

SaveLoginWithOptions(account, name, username, password, sendEnter) {
	previousCritical := Critical("On")
	original := 0
	renamed := account && account.target != name
	try {
		if account {
			original := LookupCredential(account.target)
			if !original || CredentialStamp(original) != account.lastWritten
				throw LauncherError("The saved login changed. Reopen the editor before saving.")
		}
		if !account || renamed {
			conflict := LookupCredential(name)
			if conflict {
				DllCall("Advapi32\CredFree", "Ptr", conflict)
				throw LauncherError("That target name already belongs to a saved login.")
			}
		}

		; Preserve the original credential's metadata and password when editing.
		credential := Buffer(24 + A_PtrSize * 7, 0)
		if original
			DllCall("ntdll\RtlMoveMemory", "Ptr", credential, "Ptr", original, "UPtr", credential.Size)
		else {
			NumPut("UInt", 1, credential, 4) ; CRED_TYPE_GENERIC
			NumPut("UInt", 2, credential, 16 + A_PtrSize * 4) ; CRED_PERSIST_LOCAL_MACHINE
		}
		NumPut("Ptr", StrPtr(name), credential, 8)
		NumPut("Ptr", StrPtr(username), credential, 24 + A_PtrSize * 6)
		if password != "" {
			NumPut("UInt", StrLen(password) * 2, credential, 16 + A_PtrSize * 2)
			NumPut("Ptr", StrPtr(password), credential, 16 + A_PtrSize * 3)
		}
		; Windows has no supported rename operation. Write the new entry before deleting the old one.
		return WriteCredentialWithOptions(credential, name, renamed ? account.target : "", sendEnter)
	} finally {
		if original
			DllCall("Advapi32\CredFree", "Ptr", original)
		Critical(previousCritical)
	}
}

ReadStringPointer(address, offset) {
	stringPtr := NumGet(address, offset, "Ptr")
	return stringPtr ? StrGet(stringPtr, "UTF-16") : ""
}



; ========================================================================================
; Launcher feedback
; ========================================================================================

ShowNotice(message) {
	ToolTip(message)
	SetTimer(ToolTip, -4500)
}

ShowError(message) {
	SetTimer(ToolTip, 0)
	ToolTip()
	MsgBox(message, "Login Launcher Error", 0x40010) ; MB_TOPMOST | MB_ICONERROR
}

ShowUnexpectedError(err, *) {
	ShowError("Unexpected launcher error on line " err.Line ". (" Type(err) ")")
	return true
}

class LauncherError extends Error {
}
