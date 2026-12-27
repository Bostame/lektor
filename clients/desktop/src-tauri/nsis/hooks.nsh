!macro NSIS_HOOK_POSTUNINSTALL
  DeleteRegValue HKCU "Software\Microsoft\Windows\CurrentVersion\Run" "Lektor"
  ${If} $DeleteAppDataCheckboxState == 1
    RMDir /r "$APPDATA\io.github.bostame.lektor"
    RMDir /r "$LOCALAPPDATA\io.github.bostame.lektor"
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_gateway.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_gemini.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_claude.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_openai.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_mistral.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_deepl.dev.lektor.desktop'
    Pop $0
    nsExec::Exec '"$SYSDIR\cmdkey.exe" /delete:api_key_custom.dev.lektor.desktop'
    Pop $0
  ${EndIf}
!macroend
