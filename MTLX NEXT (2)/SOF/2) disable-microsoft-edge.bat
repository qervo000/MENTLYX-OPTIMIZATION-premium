@echo off

for %%a in (MicrosoftEdgeUpdate WidgetService Widgets msedge msedgewebview2) do taskkill /f /im %%a.exe

reg add "HKLM\SOFTWARE\Microsoft\EdgeUpdate" /v "DoNotUpdateToEdgeWithChromium" /t REG_DWORD /d "1" /f
reg add "HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdateDev" /v "AllowUninstall" /t REG_SZ /f

rd /s /q "%programfiles(x86)%\Microsoft\EdgeUpdate"

pause >nul