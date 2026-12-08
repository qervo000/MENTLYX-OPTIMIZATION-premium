# Скрипт для отключения списка служб Windows (без Bluetooth и Принтеров)
# ВАЖНО: Запускать от имени Администратора!

$servicesToDisable = @(
    "SharedAccess", "BDESVC", "WpnService", "Themes", "TabletInputService", 
    "MapsBroker", "lfsvc", "QWAVE", "RemoteAccess", "SensorDataService", 
    "SensrSvc", "SensorService", "SCardSvr", "SSDPSRV", "ScDeviceEnum", 
    "WalletService", "SEMgrSvc", "DiagTrack", "WSearch",
    "XblAuthManager", "XblGameSave", "BcastDVRUserService",
    "FrameServer", "stisvc",
    "PhoneSvc", "CscService", "RmSvc", "ShellHWDetection", "icssvc", "upnphost"
)

Write-Host "Начинаем отключение служб..." -ForegroundColor Cyan
Write-Host "----------------------------" -ForegroundColor Cyan

foreach ($svc in $servicesToDisable) {
    if (Get-Service -Name $svc -ErrorAction SilentlyContinue) {
        try {
            Stop-Service -Name $svc -Force -ErrorAction SilentlyContinue
            Set-Service -Name $svc -StartupType Disabled -ErrorAction Stop
            Write-Host "[✔ УСПЕХ] Служба отключена: $svc" -ForegroundColor Green
        } catch {
            Write-Host "[✖ ОШИБКА] Не удалось отключить: $svc. Возможно, нет прав или защита системы." -ForegroundColor Red
        }
    } else {
        Write-Host "[⚠ ИНФО] Служба не найдена в этой версии Windows: $svc" -ForegroundColor Yellow
    }
}

Write-Host "----------------------------" -ForegroundColor Cyan
Write-Host "Готово! Рекомендуется перезагрузить компьютер." -ForegroundColor Cyan
Pause