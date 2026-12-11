Unicode true
!include "MUI2.nsh"
!ifndef VERSION
  !define VERSION "0.0.0"
!endif
Name "Vesperial"
OutFile "Vesperal-Instalar.exe"
InstallDir "$LOCALAPPDATA\Programs\Vesperal"
RequestExecutionLevel user
SetCompressor /SOLID lzma
!define MUI_ICON "vesperal.ico"
!define MUI_UNICON "vesperal.ico"
!define MUI_FINISHPAGE_RUN "$INSTDIR\Vesperal.exe"
!insertmacro MUI_PAGE_DIRECTORY
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH
!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES
!insertmacro MUI_LANGUAGE "Spanish"
!insertmacro MUI_LANGUAGE "English"

Section "Vesperal"
  SetOutPath "$INSTDIR"
  File /r "Vesperal\*.*"
  File "vesperal.ico"
  WriteUninstaller "$INSTDIR\Desinstalar.exe"
  CreateDirectory "$SMPROGRAMS\Vesperal"
  CreateShortcut "$SMPROGRAMS\Vesperal\Vesperal.lnk" "$INSTDIR\Vesperal.exe" "" "$INSTDIR\vesperal.ico"
  CreateShortcut "$SMPROGRAMS\Vesperal\Desinstalar.lnk" "$INSTDIR\Desinstalar.exe"
  CreateShortcut "$DESKTOP\Vesperal.lnk" "$INSTDIR\Vesperal.exe" "" "$INSTDIR\vesperal.ico"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal" "DisplayName" "Vesperal"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal" "DisplayVersion" "${VERSION}"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal" "Publisher" "luckicla"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal" "DisplayIcon" "$INSTDIR\vesperal.ico"
  WriteRegStr HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal" "UninstallString" "$INSTDIR\Desinstalar.exe"
SectionEnd

Section "Uninstall"
  RMDir /r "$INSTDIR"
  Delete "$DESKTOP\Vesperal.lnk"
  RMDir /r "$SMPROGRAMS\Vesperal"
  DeleteRegKey HKCU "Software\Microsoft\Windows\CurrentVersion\Uninstall\Vesperal"
SectionEnd
