; ========================================================================================
; Documentation:
; 	https://www.autohotkey.com/docs/v2/
; 	http://ahkscript.org/docs/AutoHotkey.htm
; 	https://www.autohotkey.com/docs/v2/Hotkeys.htm
; 	https://www.autohotkey.com/docs/v2/KeyList.htm
; ========================================================================================


#NoEnv
#InstallKeybdHook
#Persistent
#SingleInstance		FORCE
SetWorkingDir, 		C:\Temp
SetNumLockState,	On
SetScrollLockState,	Off
SetCapsLockState,	Off



; ========================================================================================
; Path definitions
; ========================================================================================

nirCmd		= C:`\Apps`\Misc`\nirCmd.exe
psShutdown	= C:`\Apps`\PSTools`\psShutdown.exe
screenSaver = C:`\windows`\system32`\mystify.scr
autofiller	= C:`\Users`\DL`\Documents`\Github`\AHK`\generic-ahk-launcher.ahk

	
; ========================================================================================
; Sleep via keyboard
; ========================================================================================

; ~NumLock & NumpadDIV::	Run,	%psShutdown% -d -t 0,,Min ; Sleep (old, unused)
~NumLock     & NumpadDIV::	Run,	%nirCmd% monitor off      ; Monitor off
~NumpadSUB   & NumPadMULT::	Run,	%nirCmd% monitor off      ; Monitor off
~NumPadMULT  & NumpadSUB::	Run,	%screenSaver% /s          ; Screen Saver



; ========================================================================================
; Volume control via mouse/keyboard
; ========================================================================================

; commenting this out for now and using Logitech mouse to control sound volume
; ~Volume_Up::
;	Run,	%nirCmd% changesysvolume  5243
;	RETURN
;
; ~Volume_Down::
;	Run,	%nirCmd% changesysvolume -5243
;	RETURN


; ========================================================================================
; Move window with DOWN mouse thumb button
; ========================================================================================

XButton1 UP::
XButton2 UP::
	MOUSEGETPOS, mouseX, mouseY, windowUnderMouseID, winClassUnderMouseID
	WINACTIVATE, ahk_id %windowUnderMouseID%
	SENDINPUT +#{Right}
	RETURN


; ========================================================================================
; Username+Password Autofill Launcher
; ========================================================================================

^+Z::
	Run, %autofiller%






; ========================================================================================
; Activate WhisperTyping with CAPSLOCK 
; 	This doesn't work and I'm not sure why. Oh well.
; ========================================================================================

; CapsLock::
; 	SENDINPUT {LWIN down}{LCONTROL down}
; 	RETURN
; CapsLock UP::
; 	SENDINPUT {LWIN up}{LCONTROL up}
; 	RETURN

