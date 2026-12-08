# Проверка: запущен ли скрипт от имени администратора
If (-NOT ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "Перезапуск от имени администратора..."
    Start-Process powershell "-ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

# Массив пакетов для удаления
$appList = @(
    "*feedback*",                                      # Обратная связь
    "*Microsoft.GetHelp*",                             # Справка
    "*Microsoft.Microsoft3DViewer*",                   # 3D Viewer
    "*Microsoft.Messaging*",                           # Сообщения
    "*windowscommunicationsapps*",                     # Почта и Календарь
    "*Microsoft.MixedReality.Portal*",                 # Портал смешанной реальности
    "*getstarted*",                                    # Начало работы
    "*people*",                                        # Контакты
    "*windowsmaps*",                                   # Карты
    "*bingfinance*",                                   # Финансы
    "*windowsphone*",                                  # Windows Phone Companion
    "*Microsoft.YourPhone*",                           # Связь с телефоном
    "*Microsoft.Print3D*",                             # Печать 3D
    "*Microsoft.OneConnect*",                          # OneConnect
    "*Microsoft.549981C3F5F10*",                       # Cortana (в старых сборках)
    "*bingsports*",                                    # Спорт
    "*3dbuilder*",                                     # 3D Builder
    "*Microsoft.MicrosoftOfficeHub*",                  # Office (ярлык)
    "*Clipchamp.Clipchamp*",                           # Microsoft Clipchamp
    "*MicrosoftTeams*",                                # Teams (новый)
    "*MSTeams*",                                       # Teams (старый)
    "*Microsoft.BingNews*",                            # Новости
    "*Microsoft.OutlookForWindows*",                   # Новый Outlook
    "*Microsoft.MicrosoftSolitaireCollection*",        # Пасьянс
    "*MicrosoftCorporationII.QuickAssist*",            # Быстрая поддержка
    "*Microsoft.Copilot*",                             # Microsoft Copilot
    "*Microsoft.BingWeather*",                         # Погода
    "*Microsoft.Todos*",                               # Microsoft To Do
    "*Microsoft.BingSearch*"                           # Microsoft Bing
)

# Удаление найденных приложений
foreach ($app in $appList) {
    Get-AppxPackage $app | Remove-AppxPackage -ErrorAction SilentlyContinue
}

# Удаление OneDrive (не Appx, а EXE-деинсталлятор)
$onedrivePaths = Get-ChildItem "$Env:LOCALAPPDATA\Microsoft\OneDrive\" -Recurse -Filter OneDriveSetup.exe -ErrorAction SilentlyContinue
foreach ($onedrive in $onedrivePaths) {
    Start-Process -FilePath $onedrive.FullName -ArgumentList "/uninstall" -NoNewWindow
}

Write-Host "`n✅ Удаление завершено. Закройте окно PowerShell." -ForegroundColor Green
