#Requires AutoHotkey v2.0
#SingleInstance Force
if FileExist(A_ScriptDir "\launcher.ico")
    TraySetIcon(A_ScriptDir "\launcher.ico")
A_IconTip := "Password AutoFiller AHK`nHotkey = Ctrl+Shift+Z"

CONFIG_FILE := A_ScriptDir "\generic-ahk-launcher.ini"
USAGE_FILE := A_ScriptDir "\generic-ahk-launcher.data"
picker := 0
lastTextClick := 0
SetTitleMatchMode(3)
OnError(ShowUnexpectedError)

try {
    hotkeyName := IniRead(CONFIG_FILE, "Launcher", "Hotkey")
    Hotkey(hotkeyName, OpenPicker)
    Hotkey("~LButton Up", RememberTextClick)
}
catch {
    ShowError("Could not register the hotkey in generic-ahk-launcher.ini.")
    ExitApp(1)
}
try MigrateAccountUsage()
catch
    ShowNotice("Could not finish moving last-used times to generic-ahk-launcher.data.")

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
    global picker, lastTextClick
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

ShowAccountPicker(target, position := "") {
    global picker
    VerifyWindow(target)
    accounts := ListAccounts(target.config.credentialTarget)
    usage := ReadAccountUsage()
    ; WS_EX_NOACTIVATE preserves focus in the app when the user clicks an account.
    picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox +E0x08000000", "Choose an account for " target.title)
    picker.SetFont("s10", "Segoe UI")
    if !accounts.Length
        picker.AddText("xm", "No saved logins match this app.")
    else {
        picker.AddText("xm w215", "Username")
        picker.AddText("x+8 yp w145", "Last used")
    }
    for account in accounts {
        picker.AddButton("xm w215 h28", StrReplace(account.username, "&", "&&"))
            .OnEvent("Click", FillAccount.Bind(target, account))
        picker.AddText("x+8 yp w145 h28 +0x200", AccountLastUsed(account, usage))
        picker.AddButton("x+8 yp w60 h28", "Edit").OnEvent("Click", OpenEditor.Bind(target, account, 0))
    }
    picker.AddButton("xm w436", "Add login").OnEvent("Click", OpenEditor.Bind(target, 0, 0))
    picker.OnEvent("Close", ClosePicker)
    picker.Show("NA " position)
}

ShowProfileManager(app, position := "") {
    global picker
    if !app.HasOwnProp("accounts")
        app.accounts := ReadManagedAccounts()
    picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "Manage saved logins")
    picker.SetFont("s10", "Segoe UI")

    rows := picker.AddListView("xm w730 r12 -Multi", ["Username", "Target name", "Last used"])
    rows.ModifyCol(1, "170 Sort")
    rows.ModifyCol(2, 395)
    rows.ModifyCol(3, "145 NoSort")
    picker.AddButton("xm w110", "Add login").OnEvent("Click", OpenEditor.Bind(0, 0, app))
    edit := picker.AddButton("x+8 yp w110", "Edit selected")
    edit.OnEvent("Click", EditManagedProfile.Bind(app, rows))
    picker.AddButton("x+8 yp w125", "Add app mapping").OnEvent("Click", AddAppMapping.Bind(app, rows))
    picker.AddButton("x+8 yp w110", "Edit Config").OnEvent("Click", OpenConfig.Bind(false))
    picker.AddButton("x+8 yp w95", Chr(0x21BB) " Refresh").OnEvent("Click", RefreshManagedLogins)
    picker.OnEvent("Escape", ClosePicker)
    picker.OnEvent("Close", ClosePicker)

    PopulateProfileManager(rows, app.accounts, edit)
    picker.Show(position)

    RefreshManagedLogins(*) {
        app.accounts := ReadManagedAccounts()
        PopulateProfileManager(rows, app.accounts, edit)
    }
}

ReadManagedAccounts() {
    accountsByTarget := Map()
    accountsByTarget.CaseSense := "Off"
    for filter in ReadCredentialFilters() {
        try accounts := ListAccounts(filter)
        catch LauncherError
            continue
        for account in accounts
            accountsByTarget[account.target] := account
    }
    return accountsByTarget
}

PopulateProfileManager(rows, accountsByTarget, edit) {
    usage := ReadAccountUsage()
    rows.Delete()
    for _, account in accountsByTarget
        rows.Add("", account.username, account.target, AccountLastUsed(account, usage))
    edit.Enabled := accountsByTarget.Count > 0
}

EditManagedProfile(app, rows, *) {
    row := rows.GetNext()
    if !row {
        ShowError("Select a saved login to edit.")
        return
    }
    OpenEditor(0, app.accounts[rows.GetText(row, 2)], app)
}

AddAppMapping(app, rows, *) {
    row := rows.GetNext()
    OpenMappingEditor(app, row ? rows.GetText(row, 2) : "")
}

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

OpenMappingEditor(app, credentialTarget) {
    global picker
    position := PickerPosition()
    ClosePicker()
    picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", "Add app mapping")
    picker.SetFont("s10", "Segoe UI")
    picker.AddText("xm", "Window title (optional)")
    titleBox := picker.AddEdit("xm w500", app.title)
    picker.AddText("xm", "Executable")
    exeBox := picker.AddEdit("xm w500", app.executable)
    picker.AddText("xm", "Credential target")
    targetBox := picker.AddEdit("xm w500", credentialTarget)
    picker.AddButton("xm w90 Default", "Save").OnEvent("Click", SaveMappingEditor.Bind(app, titleBox, exeBox, targetBox))
    picker.AddButton("x+8 yp w90", "Cancel").OnEvent("Click", ReturnToPicker.Bind(0, app))
    picker.OnEvent("Escape", ReturnToPicker.Bind(0, app))
    picker.OnEvent("Close", ReturnToPicker.Bind(0, app))
    picker.Show(position)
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
    if InStr(executable, "*") || InStr(SubStr(executable, SubStr(executable, 1, 4) = "\\?\" ? 5 : 1), "?")
        throw LauncherError("Enter one executable path without wildcards.")
    if !RegExMatch(executable, "i)\.exe\z")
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

NormalizeExecutablePath(path) {
    path := Trim(path, ' `t`r`n"' Chr(0x201C) Chr(0x201D))
    if InStr(path, "%")
        path := ComObject("WScript.Shell").ExpandEnvironmentStrings(path)
    return StrReplace(path, "/", "\")
}

OpenEditor(target, account, app, *) {
    global picker
    position := PickerPosition()
    ClosePicker()
    picker := Gui("+AlwaysOnTop -MinimizeBox -MaximizeBox", account ? "Edit login" : "Add login")
    picker.SetFont("s10", "Segoe UI")
    filter := target ? target.config.credentialTarget : ""
    defaultTarget := SubStr(filter, -1) = "*" ? SubStr(filter, 1, -1) : filter
    picker.AddText("xm", "Target name")
    targetName := picker.AddEdit("xm w330", account ? account.target : defaultTarget)
    picker.AddText("xm", "Username")
    username := picker.AddEdit("xm w330", account ? account.username : "")
    picker.AddText("xm", account ? "Password (leave blank to keep the current password)" : "Password")
    password := picker.AddEdit("xm w330 Password")
    mappingOption := 0
    if !target && !account && app.executable != "" {
        label := app.title
        if label = ""
            SplitPath(app.executable, &label)
        mappingOption := picker.AddCheckBox("xm", "Also add an app mapping for " label)
    }
    picker.AddButton("xm w90 Default", "Save")
        .OnEvent("Click", SaveEditor.Bind(target, account, app, targetName, username, password, mappingOption))
    picker.AddButton("x+8 yp w90", "Cancel").OnEvent("Click", ReturnToPicker.Bind(target, app))
    picker.OnEvent("Escape", ReturnToPicker.Bind(target, app))
    picker.OnEvent("Close", ReturnToPicker.Bind(target, app))
    picker.Show(position)
}

SaveEditor(target, account, app, targetBox, usernameBox, passwordBox, mappingOption, *) {
    global picker
    picker.Opt("+OwnDialogs")
    name := Trim(targetBox.Value)
    username := Trim(usernameBox.Value)
    password := passwordBox.Value
    if name = "" || username = "" || (!account && password = "") {
        ShowError("Enter a target name, username, and password.")
        return
    }
    if InStr(name, "*") {
        ShowError("Enter a literal target name. The * wildcard is only for the app mapping.")
        return
    }
    try SaveAccount(account, name, username, password)
    catch LauncherError as err {
        ShowError(err.Message)
        return
    } catch {
        ShowError("Could not save the login in Windows Credential Manager.")
        return
    }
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

PickerPosition() {
    if !picker
        return ""
    picker.GetPos(&x, &y)
    return "x" x " y" y
}

ClosePicker(*) {
    global picker
    if picker {
        picker.Destroy()
        picker := 0
    }
}

FillAccount(target, account, *) {
    stage := "Reading the selected credential from Windows Credential Manager"
    try {
        ClosePicker()
        VerifyWindow(target, true)
        credential := ReadAccount(account)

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
        try UpdateAccountUsage(account.target)
        catch
            ShowNotice("Could not save the last-used time.")
    } catch LauncherError as err {
        ShowError(err.Message)
    } catch as err {
        ShowError("Autofill stopped while " StrLower(stage) ". (" Type(err) ")")
    }
}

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
    temporary := USAGE_FILE ".tmp"
    try {
        file := FileOpen(temporary, "w", "UTF-8-RAW")
        try {
            if file.Write(content) != StrPut(content, "UTF-8") - 1
                throw LauncherError("Could not write all last-used times.")
        } finally file.Close()
        if !DllCall("MoveFileExW", "Str", temporary, "Str", USAGE_FILE, "UInt", 0x9)
            throw LauncherError("Could not replace the last-used file. Windows error " A_LastError ".")
    } finally {
        if FileExist(temporary)
            try FileDelete(temporary)
    }
}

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

SaveAccount(account, name, username, password) {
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
        if !DllCall("Advapi32\CredWriteW", "Ptr", credential, "UInt", 0, "Int")
            throw LauncherError("Windows Credential Manager could not save the login. Windows error " A_LastError ".")

        ; Windows has no supported rename operation. Keep the old entry if the new write fails.
        if renamed && !DllCall("Advapi32\CredDeleteW", "Str", account.target, "UInt", 1, "UInt", 0, "Int")
            throw LauncherError("The new login was saved, but Windows could not remove the old target. Both entries still exist.")
    } finally {
        if original
            DllCall("Advapi32\CredFree", "Ptr", original)
    }
}

ReadStringPointer(address, offset) {
    stringPtr := NumGet(address, offset, "Ptr")
    return stringPtr ? StrGet(stringPtr, "UTF-16") : ""
}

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
