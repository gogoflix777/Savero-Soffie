; Savero & Soffie Desktop — One-Click Per-User Windows Installer (NSIS)
; Features:
;   - Zero UAC admin prompt (installs into %LOCALAPPDATA%\SaveroSoffie)
;   - Auto-fetches & installs Microsoft Edge WebView2 Runtime if missing
;   - Supports silent /S auto-update with clean process stop & auto-relaunch
;   - Registers Desktop + Start Menu shortcuts and clean Uninstaller

!include "MUI2.nsh"

!ifndef APP_VERSION
  !define APP_VERSION "0.1.0"
!endif
!ifndef BINARY_PATH
  !define BINARY_PATH "..\target\release\savero-soffie.exe"
!endif
!ifndef OUT_FILE
  !define OUT_FILE "..\dist\SaveroSoffie-Setup-v${APP_VERSION}.exe"
!endif

!define APP_NAME "Savero & Soffie"
!define APP_EXE "savero-soffie.exe"
!define APP_PUBLISHER "Savero & Soffie"
!define UNINST_KEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\SaveroSoffieDesktop"
!define WEBVIEW2_GUID "{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"

Name "${APP_NAME} ${APP_VERSION}"
OutFile "${OUT_FILE}"
InstallDir "$LOCALAPPDATA\SaveroSoffie"
InstallDirRegKey HKCU "${UNINST_KEY}" "InstallLocation"
RequestExecutionLevel user
SetCompressor /SOLID lzma
Unicode true

!define MUI_ICON "..\assets\savero-soffie.ico"
!define MUI_UNICON "..\assets\savero-soffie.ico"
!define MUI_ABORTWARNING
!define MUI_FINISHPAGE_RUN "$INSTDIR\${APP_EXE}"
!define MUI_FINISHPAGE_RUN_TEXT "Buka ${APP_NAME} sekarang"

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "Indonesian"
!insertmacro MUI_LANGUAGE "English"

Function EnsureWebView2
  ; Check HKLM 64-bit / WOW6432Node and HKCU for Evergreen WebView2 Runtime
  SetRegView 64
  ReadRegStr $0 HKLM "SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  StrCmp $0 "" 0 wv2_ok
  ReadRegStr $0 HKLM "SOFTWARE\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  StrCmp $0 "" 0 wv2_ok
  ReadRegStr $0 HKCU "Software\Microsoft\EdgeUpdate\Clients\${WEBVIEW2_GUID}" "pv"
  StrCmp $0 "" 0 wv2_ok

  DetailPrint "WebView2 Runtime belum terpasang — mengunduh otomatis dari Microsoft..."
  nsExec::ExecToLog `powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -UseBasicParsing -Uri 'https://go.microsoft.com/fwlink/p/?LinkId=2124703' -OutFile '$TEMP\MicrosoftEdgeWebview2Setup.exe'"`
  IfFileExists "$TEMP\MicrosoftEdgeWebview2Setup.exe" 0 wv2_fail
  DetailPrint "Memasang Microsoft Edge WebView2 Runtime..."
  nsExec::ExecToLog `"$TEMP\MicrosoftEdgeWebview2Setup.exe" /silent /install`
  Delete "$TEMP\MicrosoftEdgeWebview2Setup.exe"
  Goto wv2_ok

wv2_fail:
  DetailPrint "Peringatan: gagal mengunduh WebView2 otomatis; aplikasi tetap dipasang."
wv2_ok:
FunctionEnd

Section "Install" SecMain
  SetOutPath "$INSTDIR"

  ; Gracefully close any running instance before replacing binary (supports auto-update)
  DetailPrint "Menutup sesi Savero & Soffie yang berjalan..."
  nsExec::ExecToLog 'taskkill /F /IM "${APP_EXE}"'
  Sleep 650

  ; Auto-fetch WebView2 runtime if missing on target Windows PC
  Call EnsureWebView2

  ; Copy compiled Pure Rust executable
  File "/oname=${APP_EXE}" "${BINARY_PATH}"

  ; Copy static runtime icon & vendor assets
  SetOutPath "$INSTDIR\assets"
  File "..\assets\savero-soffie.ico"
  File "..\assets\logo-couple-3d.png"
  SetOutPath "$INSTDIR\assets\chibis"
  File "..\assets\chibis\*.png"
  SetOutPath "$INSTDIR\assets\platforms"
  File "..\assets\platforms\*.png"
  File "..\assets\platforms\*.svg"
  SetOutPath "$INSTDIR\assets\themes\hogwarts"
  File "..\assets\themes\hogwarts\*.svg"
  SetOutPath "$INSTDIR\assets\vendor"
  File "..\assets\vendor\livekit-client.umd.min.js"
  SetOutPath "$INSTDIR"

  ; Create Start Menu & Desktop shortcuts
  CreateDirectory "$SMPROGRAMS\${APP_NAME}"
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\assets\savero-soffie.ico" 0
  CreateShortCut "$SMPROGRAMS\${APP_NAME}\Uninstall ${APP_NAME}.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\assets\savero-soffie.ico" 0
  CreateShortCut "$DESKTOP\${APP_NAME}.lnk" "$INSTDIR\${APP_EXE}" "" "$INSTDIR\assets\savero-soffie.ico" 0

  ; Register Uninstaller in Add/Remove Programs (HKCU)
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayName" "${APP_NAME}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayVersion" "${APP_VERSION}"
  WriteRegStr HKCU "${UNINST_KEY}" "Publisher" "${APP_PUBLISHER}"
  WriteRegStr HKCU "${UNINST_KEY}" "DisplayIcon" "$INSTDIR\assets\savero-soffie.ico"
  WriteRegStr HKCU "${UNINST_KEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr HKCU "${UNINST_KEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINST_KEY}" "NoRepair" 1

  ; When executed silently by the in-app auto-updater (/S), automatically relaunch updated app
  IfSilent 0 done
  Exec '"$INSTDIR\${APP_EXE}"'
done:
SectionEnd

Section "Uninstall"
  nsExec::ExecToLog 'taskkill /F /IM "${APP_EXE}"'
  Sleep 500
  Delete "$DESKTOP\${APP_NAME}.lnk"
  RMDir /r "$SMPROGRAMS\${APP_NAME}"
  RMDir /r "$INSTDIR\assets"
  Delete "$INSTDIR\${APP_EXE}"
  Delete "$INSTDIR\Uninstall.exe"
  RMDir "$INSTDIR"
  DeleteRegKey HKCU "${UNINST_KEY}"
SectionEnd
