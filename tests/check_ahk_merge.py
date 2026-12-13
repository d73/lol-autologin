"""Validate ahk.ahk and exercise its file helpers without activating live hotkeys."""

import argparse
import re
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
LEGACY_HOTKEYS = {
    "~numlock & numpaddiv",
    "~numpadsub & numpadmult",
    "~numpadmult & numpadsub",
    "xbutton1 up",
    "xbutton2 up",
    "^+z",
}


def hotkeys(source):
    return [
        " ".join(match.group(1).lower().split())
        for match in re.finditer(r"^(?!\s*;)([^\r\n]+?)::", source, flags=re.MULTILINE)
    ]


def function(source, name):
    pattern = rf"^{re.escape(name)}\([^\n]*\)\s*\{{\n.*?^\}}"
    return re.search(pattern, source, flags=re.MULTILINE | re.DOTALL).group()


def run_ahk(executable, path, *switches):
    result = subprocess.run(
        [str(executable), "/ErrorStdOut=UTF-8", *switches, str(path)],
        cwd=path.parent,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=15,
        creationflags=subprocess.CREATE_NO_WINDOW,
    )
    if result.returncode or result.stdout.strip() or result.stderr.strip():
        raise RuntimeError(f"AutoHotkey {path.name}: {result.returncode}\n{result.stdout}{result.stderr}")


def make_fixture(source):
    helpers = [
        "RegisterConfiguredLauncherHotkey", "LauncherHotkeyBinding", "IsReservedLauncherHotkey",
        "ReadAccountUsage", "ImportLegacyUsage", "KeepNewestUsage", "UpdateAccountUsage",
        "WriteAccountUsage", "WriteLauncherFile", "ReadLoginOptions", "WriteLoginOptions",
    ]
    functions = "\n\n".join(function(source, name) for name in helpers)
    # Record intended registrations instead of installing hooks on the desktop.
    functions = re.sub(r"\bHotkey\(", "RecordHotkey(", functions)
    return r'''
#Requires AutoHotkey v2.0
#NoTrayIcon
#Warn VarUnset, StdOut
#Warn Unreachable, StdOut
CONFIG_FILE := A_ScriptDir "\generic-ahk-launcher.ini"
USAGE_FILE := A_ScriptDir "\generic-ahk-launcher.data"
OPTIONS_FILE := A_ScriptDir "\generic-ahk-launcher.options"
registered := []
notices := []

RegisterConfiguredLauncherHotkey()
Assert(registered.Length = 0 && notices.Length = 0, "Missing config must leave the default binding")
IniWrite("+^z", CONFIG_FILE, "Launcher", "Hotkey")
RegisterConfiguredLauncherHotkey()
Assert(registered.Length = 0 && notices.Length = 0, "Do not duplicate Ctrl+Shift+Z")
for hotkeyName in ["XButton1 UP", "XButton2 up", "~NumLock & NumpadDiv", "NumpadSub & NumpadMult",
                   "NumpadMult & NumpadSub", "LButton up", "*z", "^+z up"] {
    IniWrite(hotkeyName, CONFIG_FILE, "Launcher", "Hotkey")
    noticesBefore := notices.Length
    RegisterConfiguredLauncherHotkey()
    Assert(registered.Length = 0 && notices.Length = noticesBefore + 1,
           "Reserved bindings must be kept and the conflict reported")
}
IniWrite("^!F9", CONFIG_FILE, "Launcher", "Hotkey")
RegisterConfiguredLauncherHotkey()
Assert(registered.Length = 1 && registered[1] = "^!F9", "Retain a distinct configured hotkey")

Assert(ReadAccountUsage().Count = 0, "No data file means empty usage")
fixture := "fixture-login=2025-01-02 03:04:05" Chr(13) Chr(10)
fixture .= "fixture-destination=2024-01-02 03:04:05" Chr(13) Chr(10)
FileAppend(fixture, USAGE_FILE, "UTF-8-RAW")
usage := ReadAccountUsage(&needsRewrite)
Assert(!needsRewrite && usage.Count = 2, "Canonical data must not migrate")
Assert(usage["FIXTURE-LOGIN"] = "20250102030405", "Usage lookup must remain case insensitive")
Assert(FileRead(USAGE_FILE, "UTF-8") = fixture, "Reading usage must not rewrite the file")
UpdateAccountUsage("fixture-destination", "fixture-login")
Assert(FileRead(USAGE_FILE, "UTF-8") = "fixture-destination=2025-01-02 03:04:05" Chr(13) Chr(10),
       "Rename must keep the latest timestamp and the exact data format")
Assert(!FileExist(USAGE_FILE ".tmp"), "Atomic write must remove its temporary file")
Assert(ReadAccountUsage()["fixture-destination"] = "20250102030405", "Read back renamed usage")

Assert(ReadLoginOptions().Count = 0, "Missing options means no overrides")
settings := Map("fixture-destination", true)
WriteLoginOptions(settings)
Assert(FileRead(OPTIONS_FILE, "UTF-8") = "fixture-destination=0" Chr(13) Chr(10),
       "Send Enter preference must keep its exact file format")
Assert(ReadLoginOptions().Has("FIXTURE-DESTINATION"), "Read back saved login preferences")
Assert(!FileExist(OPTIONS_FILE ".tmp"), "Atomic options write must remove its temporary file")
ExitApp

Assert(passed, message) {
    if !passed {
        FileAppend(message, "**")
        ExitApp(1)
    }
}

RecordHotkey(name, *) {
    global registered
    registered.Push(name)
}

ShowNotice(message) {
    global notices
    notices.Push(message)
}

OpenLauncher(*) {
    throw Error("The fixture must never open a picker.")
}

LookupCredential(*) {
    throw Error("The fixture must never open Windows Credential Manager.")
}

ReadStringPointer(*) {
    throw Error("The fixture contains no credentials.")
}

class LauncherError extends Error {
}
''' + "\n" + functions + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("autohotkey", type=Path, help="Path to the AutoHotkey v2 executable")
    parser.add_argument("scratch", type=Path, help="Directory for temporary synthetic test files")
    parser.add_argument("--legacy-ref", help="Optional git revision of Derek's pre-merge script")
    args = parser.parse_args()

    executable = args.autohotkey.resolve(strict=True)
    source_path = ROOT / "ahk.ahk"
    source = source_path.read_text(encoding="utf-8-sig")
    current = hotkeys(source)
    assert set(current) == LEGACY_HOTKEYS and len(current) == len(LEGACY_HOTKEYS), current
    assert re.search(r"^\^\+Z::\s*OpenLauncher\(\)$", source, re.MULTILINE | re.IGNORECASE)
    if args.legacy_ref:
        before = subprocess.check_output(
            ["git", "show", f"{args.legacy_ref}:ahk.ahk"], cwd=ROOT,
            text=True, encoding="utf-8", creationflags=subprocess.CREATE_NO_WINDOW,
        )
        print("Before:", ", ".join(hotkeys(before)))
        assert hotkeys(before) == current

    print("After: ", ", ".join(current))
    run_ahk(executable, source_path, "/validate")
    with tempfile.TemporaryDirectory(prefix="ahk-merge-check-", dir=args.scratch) as temporary:
        fixture = Path(temporary) / "check.ahk"
        fixture.write_text(make_fixture(source), encoding="utf-8")
        run_ahk(executable, fixture)

    print("PASS: hidden v2 syntax, hotkey inventory and conflicts, and synthetic usage and options")


if __name__ == "__main__":
    main()
