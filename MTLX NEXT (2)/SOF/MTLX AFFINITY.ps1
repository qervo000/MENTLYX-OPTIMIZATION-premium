$ErrorActionPreference = 'SilentlyContinue'

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs
    exit
}

$Host.UI.RawUI.WindowTitle = 'Mouse IRQ Affinity | t.me/mentlyx_boost'
$TG = 'https://t.me/mentlyx_boost'
$script:BackupFile = $null

$policyNames = @{
    0 = 'MachineDefault'
    1 = 'AllCloseProcessors'
    2 = 'OneCloseProcessor'
    3 = 'AllProcessorsInMachine'
    4 = 'SpecifiedProcessors'
    5 = 'SpreadMessagesAcrossAllProcessors'
}

$cs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public class CpuCoreInfo { public int Eff; public ulong Mask; }
public static class CpuTopo {
    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool GetLogicalProcessorInformationEx(int relationship, IntPtr buffer, ref int length);
    public static CpuCoreInfo[] Get() {
        int len = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref len);
        List<CpuCoreInfo> list = new List<CpuCoreInfo>();
        if (len <= 0) return list.ToArray();
        IntPtr buf = Marshal.AllocHGlobal(len);
        try {
            if (!GetLogicalProcessorInformationEx(0, buf, ref len)) return list.ToArray();
            int off = 0;
            while (off < len) {
                IntPtr p = new IntPtr(buf.ToInt64() + off);
                int size = Marshal.ReadInt32(p, 4);
                if (size <= 0) break;
                int eff = Marshal.ReadByte(p, 9);
                ulong mask = IntPtr.Size == 8 ? (ulong)Marshal.ReadInt64(p, 32) : (ulong)(uint)Marshal.ReadInt32(p, 32);
                int group = Marshal.ReadInt16(p, 32 + IntPtr.Size);
                if (group == 0) { CpuCoreInfo c = new CpuCoreInfo(); c.Eff = eff; c.Mask = mask; list.Add(c); }
                off += size;
            }
        } finally { Marshal.FreeHGlobal(buf); }
        return list.ToArray();
    }
}
'@

function Show-Banner {
    Clear-Host
    Write-Host ''
    Write-Host '  ======================================================' -ForegroundColor DarkCyan
    Write-Host '     MOUSE IRQ AFFINITY' -ForegroundColor White
    Write-Host '     Telegram: @mentlyx_boost  ->  t.me/mentlyx_boost' -ForegroundColor Cyan
    Write-Host '     Оптимизация Windows' -ForegroundColor Gray
    Write-Host '  ======================================================' -ForegroundColor DarkCyan
    Write-Host ''
}

function Get-DevProp($id, $key) {
    try { (Get-PnpDeviceProperty -InstanceId $id -KeyName $key -ErrorAction Stop).Data } catch { $null }
}

function Get-IrqBase($id) {
    "SYSTEM\CurrentControlSet\Enum\$id\Device Parameters\Interrupt Management"
}

function Get-MaskList([uint64]$mask) {
    $list = @()
    for ($i = 0; $i -lt 64; $i++) {
        if ((($mask -shr $i) -band [uint64]1) -eq 1) { $list += $i }
    }
    $list
}

function Find-MouseControllers {
    $map = [ordered]@{}
    $mice = Get-PnpDevice -Class Mouse -PresentOnly | Where-Object { $_.Status -eq 'OK' }
    foreach ($m in $mice) {
        $cur = $m.InstanceId
        $name = $null
        $vidpid = $null
        $depth = 0
        while ($cur -and $cur -notlike 'PCI\*' -and $depth -lt 25) {
            if (-not $vidpid -and $cur -match '^USB\\(VID_[0-9A-F]{4}&PID_[0-9A-F]{4})') {
                $vidpid = $Matches[1]
                $d = Get-DevProp $cur 'DEVPKEY_Device_BusReportedDeviceDesc'
                if ($d) { $name = $d }
            }
            $cur = Get-DevProp $cur 'DEVPKEY_Device_Parent'
            $depth++
        }
        if (-not $cur -or $cur -notlike 'PCI\*') { continue }
        if (-not $name) { $name = $m.FriendlyName }
        if ($vidpid) { $name = "$name ($vidpid)" }
        if (-not $map.Contains($cur)) {
            $ctrlDev = Get-PnpDevice -InstanceId $cur
            $map[$cur] = [pscustomobject]@{
                InstanceId = $cur
                Name       = $ctrlDev.FriendlyName
                Mice       = New-Object System.Collections.Generic.List[string]
            }
        }
        if (-not $map[$cur].Mice.Contains($name)) { $map[$cur].Mice.Add($name) }
    }
    @($map.Values)
}

function Get-UsbDevicesUnder($id) {
    $names = New-Object System.Collections.Generic.List[string]
    $queue = New-Object System.Collections.Queue
    $queue.Enqueue($id)
    $guard = 0
    while ($queue.Count -gt 0 -and $guard -lt 200) {
        $guard++
        $cur = $queue.Dequeue()
        foreach ($ch in @(Get-DevProp $cur 'DEVPKEY_Device_Children')) {
            if (-not $ch -or $ch -notlike 'USB\*') { continue }
            if ($ch -match '^USB\\VID_[0-9A-F]{4}&PID_[0-9A-F]{4}\\') {
                $n = Get-DevProp $ch 'DEVPKEY_Device_BusReportedDeviceDesc'
                if (-not $n) { $n = (Get-PnpDevice -InstanceId $ch).FriendlyName }
                if ($n) { $names.Add($n) }
            }
            $queue.Enqueue($ch)
        }
    }
    ,$names
}

function Get-Topology {
    $result = @()
    $raw = @()
    try {
        Add-Type -TypeDefinition $cs -ErrorAction Stop
        $raw = @([CpuTopo]::Get())
    } catch { $raw = @() }

    if ($raw.Count -gt 0) {
        $effs = @($raw | ForEach-Object { $_.Eff } | Sort-Object -Unique)
        $hybrid = $effs.Count -gt 1
        $maxEff = ($effs | Measure-Object -Maximum).Maximum
        foreach ($c in $raw) {
            $lps = @(Get-MaskList $c.Mask)
            $type = ''
            if ($hybrid) { if ($c.Eff -eq $maxEff) { $type = 'P' } else { $type = 'E' } }
            $result += [pscustomobject]@{ LPs = $lps; Type = $type }
        }
    } else {
        $n = [Environment]::ProcessorCount
        $phys = (Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfCores -Sum).Sum
        $step = 1
        if ($phys -and $n -eq 2 * $phys) { $step = 2 }
        for ($i = 0; $i -lt $n; $i += $step) {
            $last = [Math]::Min($i + $step, $n) - 1
            $result += [pscustomobject]@{ LPs = @($i..$last); Type = '' }
        }
    }

    $result = @($result | Sort-Object { $_.LPs[0] })
    $idx = 0
    foreach ($r in $result) {
        $r | Add-Member -NotePropertyName Index -NotePropertyValue $idx
        $idx++
    }
    $result
}

function Get-Status($id) {
    $base = Get-IrqBase $id
    $s = [pscustomobject]@{ Policy = $null; Mask = $null; Msi = $null; Limit = $null }
    $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$base\Affinity Policy")
    if ($k) {
        $s.Policy = $k.GetValue('DevicePolicy')
        $b = $k.GetValue('AssignmentSetOverride')
        if ($b -is [byte[]] -and $b.Length -gt 0) {
            $buf = New-Object byte[] 8
            [Array]::Copy($b, $buf, [Math]::Min(8, $b.Length))
            $s.Mask = [BitConverter]::ToUInt64($buf, 0)
        }
        $k.Close()
    }
    $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("$base\MessageSignaledInterruptProperties")
    if ($k) {
        $s.Msi = $k.GetValue('MSISupported')
        $s.Limit = $k.GetValue('MessageNumberLimit')
        $k.Close()
    }
    $s
}

function Get-IrqMode($id) {
    $irqs = @(Get-CimInstance -ClassName Win32_PnPAllocatedResource |
        Where-Object { $null -ne $_.Antecedent.IRQNumber -and $_.Dependent.DeviceID -eq $id } |
        ForEach-Object { [int64]$_.Antecedent.IRQNumber })

    if ($irqs.Count -eq 0) {
        $modeText = 'нет данных'
    } elseif (@($irqs | Where-Object { $_ -ge 2147483648 -or $_ -lt 0 }).Count -gt 0) {
        $modeText = "MSI (сообщений: $($irqs.Count))"
    } else {
        $modeText = "Line-based (IRQ $($irqs -join ', '))"
    }

    $sup = Get-DevProp $id 'DEVPKEY_PciDevice_InterruptSupport'
    $parts = @()
    if ($null -ne $sup) {
        if ($sup -band 1) { $parts += 'Line' }
        if ($sup -band 2) { $parts += 'MSI' }
        if ($sup -band 4) { $parts += 'MSI-X' }
    }
    $supText = 'нет данных'
    if ($parts.Count) { $supText = $parts -join ' / ' }

    [pscustomobject]@{ Mode = $modeText; Support = $supText }
}

function Backup-Keys($id) {
    if ($script:BackupFile) { return }
    $dir = $PSScriptRoot
    if (-not $dir) { $dir = [Environment]::GetFolderPath('Desktop') }
    $file = Join-Path $dir ("irq_backup_{0}.reg" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    & reg.exe export "HKLM\SYSTEM\CurrentControlSet\Enum\$id\Device Parameters" "$file" /y 2>&1 | Out-Null
    if (Test-Path -LiteralPath $file) { $script:BackupFile = $file }
}

function Set-Affinity($id, [int[]]$cpus) {
    try {
        [uint64]$mask = 0
        foreach ($c in $cpus) { $mask = $mask -bor ([uint64]1 -shl $c) }
        $k = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey("$(Get-IrqBase $id)\Affinity Policy")
        $k.SetValue('DevicePolicy', 4, [Microsoft.Win32.RegistryValueKind]::DWord)
        $k.SetValue('AssignmentSetOverride', [byte[]][BitConverter]::GetBytes($mask), [Microsoft.Win32.RegistryValueKind]::Binary)
        $k.Close()
        $true
    } catch { $false }
}

function Reset-Affinity($id) {
    try {
        $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey((Get-IrqBase $id), $true)
        if ($k) {
            $k.DeleteSubKeyTree('Affinity Policy', $false)
            $k.Close()
        }
        $true
    } catch { $false }
}

function Set-Msi($id, [int]$value) {
    try {
        $k = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey("$(Get-IrqBase $id)\MessageSignaledInterruptProperties")
        $k.SetValue('MSISupported', $value, [Microsoft.Win32.RegistryValueKind]::DWord)
        $k.Close()
        $true
    } catch { $false }
}

function Select-Controller {
    if ($controllers.Count -eq 1) { return $controllers[0] }
    while ($true) {
        Show-Banner
        Write-Host '  Найдено несколько контроллеров с мышами:' -ForegroundColor Yellow
        Write-Host ''
        for ($i = 0; $i -lt $controllers.Count; $i++) {
            Write-Host ("  [{0}] {1}" -f ($i + 1), ($controllers[$i].Mice -join ' | ')) -ForegroundColor White
            Write-Host ("      {0}" -f $controllers[$i].Name) -ForegroundColor Gray
        }
        Write-Host ''
        $sel = Read-Host '  Номер'
        if ($sel -match '^\d+$' -and [int]$sel -ge 1 -and [int]$sel -le $controllers.Count) {
            return $controllers[[int]$sel - 1]
        }
    }
}

Show-Banner
Write-Host '  Поиск мыши и анализ процессора...' -ForegroundColor Gray

$controllers = @(Find-MouseControllers)
$cores = @(Get-Topology)
$allLPs = @($cores | ForEach-Object { $_.LPs })
$cpuName = (Get-CimInstance Win32_Processor | Select-Object -First 1).Name
if ($cpuName) { $cpuName = $cpuName.Trim() } else { $cpuName = 'неизвестно' }

if ($controllers.Count -eq 0) {
    Show-Banner
    Write-Host '  USB-мышь не найдена.' -ForegroundColor Red
    Write-Host ''
    Write-Host "  $TG" -ForegroundColor Cyan
    Read-Host '  Enter для выхода' | Out-Null
    exit
}

$ctrl = Select-Controller
$mode = Get-IrqMode $ctrl.InstanceId
$usbDevs = Get-UsbDevicesUnder $ctrl.InstanceId
$changed = $false
$msg = $null
$msgColor = 'Green'

while ($true) {
    $st = Get-Status $ctrl.InstanceId
    $assigned = @()
    if ($st.Policy -eq 4 -and $st.Mask) { $assigned = @(Get-MaskList $st.Mask) }

    if ($null -eq $st.Policy) {
        $affText = 'не задана (по умолчанию)'
    } else {
        $pn = $policyNames[[int]$st.Policy]
        if (-not $pn) { $pn = 'Unknown' }
        $affText = "$pn ($($st.Policy))"
        if ($assigned.Count) { $affText += ' -> CPU ' + ($assigned -join ', ') }
    }

    if ($null -eq $st.Msi) { $msiText = 'не задано' }
    elseif ($st.Msi -eq 1) { $msiText = 'включен (1)' }
    else { $msiText = "выключен ($($st.Msi))" }
    if ($null -ne $st.Limit) { $msiText += "   MessageNumberLimit: $($st.Limit)" }

    Show-Banner

    Write-Host '  МЫШЬ' -ForegroundColor Yellow
    foreach ($m in $ctrl.Mice) { Write-Host "    $m" -ForegroundColor White }
    Write-Host ''

    Write-Host '  КОНТРОЛЛЕР' -ForegroundColor Yellow
    Write-Host "    $($ctrl.Name)" -ForegroundColor White
    Write-Host "    $($ctrl.InstanceId)" -ForegroundColor DarkGray
    if ($usbDevs.Count -gt 0) {
        Write-Host '    Устройства на контроллере:' -ForegroundColor Gray
        foreach ($d in $usbDevs) { Write-Host "      - $d" -ForegroundColor Gray }
    }
    Write-Host ''

    Write-Host '  ТЕКУЩИЙ СТАТУС' -ForegroundColor Yellow
    Write-Host "    Привязка       : $affText" -ForegroundColor White
    Write-Host "    MSI (реестр)   : $msiText" -ForegroundColor White
    Write-Host "    Режим сейчас   : $($mode.Mode)" -ForegroundColor White
    Write-Host "    Поддержка      : $($mode.Support)" -ForegroundColor White
    if ($changed) { Write-Host '    Изменения применятся после перезагрузки' -ForegroundColor Magenta }
    Write-Host ''

    Write-Host "  ПРОЦЕССОР: $cpuName" -ForegroundColor Yellow
    Write-Host ("    Физических ядер: {0}   Логических процессоров: {1}" -f $cores.Count, $allLPs.Count) -ForegroundColor Gray
    foreach ($c in $cores) {
        $hit = @($c.LPs | Where-Object { $assigned -contains $_ }).Count -gt 0
        $lpText = (@($c.LPs) | ForEach-Object { "CPU $_" }) -join '   '
        $typeText = ''
        if ($c.Type) { $typeText = "[$($c.Type)]" }
        $line = "    Ядро {0,-4}{1,-5}{2}" -f $c.Index, $typeText, $lpText
        if ($hit) { Write-Host ($line + '   <- мышь') -ForegroundColor Green }
        else { Write-Host $line -ForegroundColor Gray }
    }
    Write-Host ''

    Write-Host '  К КАКОМУ ЯДРУ ПРИВЯЗАТЬ МЫШЬ?' -ForegroundColor Yellow
    Write-Host '    [номер CPU]  привязать (несколько через запятую: 4,5)' -ForegroundColor White
    Write-Host '    [R]  сбросить привязку' -ForegroundColor White
    Write-Host '    [M]  включить MSI        [N]  выключить MSI' -ForegroundColor White
    if ($controllers.Count -gt 1) { Write-Host '    [C]  выбрать другой контроллер' -ForegroundColor White }
    Write-Host '    [T]  открыть канал t.me/mentlyx_boost' -ForegroundColor Cyan
    Write-Host '    [Q]  выход' -ForegroundColor White

    if ($msg) {
        Write-Host ''
        Write-Host "  $msg" -ForegroundColor $msgColor
        $msg = $null
    }
    Write-Host ''

    $in = Read-Host '  >'
    if ($null -eq $in) { $in = '' }
    $in = $in.Trim().ToUpper()

    if ($in -eq 'Q') {
        break
    } elseif ($in -eq 'T') {
        Start-Process $TG
    } elseif ($in -eq 'R') {
        Backup-Keys $ctrl.InstanceId
        if (Reset-Affinity $ctrl.InstanceId) { $changed = $true; $msg = 'Привязка сброшена.'; $msgColor = 'Green' }
        else { $msg = 'Ошибка записи в реестр.'; $msgColor = 'Red' }
    } elseif ($in -eq 'M' -or $in -eq 'N') {
        Backup-Keys $ctrl.InstanceId
        $val = 0
        if ($in -eq 'M') { $val = 1 }
        if (Set-Msi $ctrl.InstanceId $val) {
            $changed = $true
            if ($val -eq 1) { $msg = 'MSI включен.' } else { $msg = 'MSI выключен.' }
            $msgColor = 'Green'
        } else { $msg = 'Ошибка записи в реестр.'; $msgColor = 'Red' }
    } elseif ($in -eq 'C' -and $controllers.Count -gt 1) {
        $ctrl = Select-Controller
        $mode = Get-IrqMode $ctrl.InstanceId
        $usbDevs = Get-UsbDevicesUnder $ctrl.InstanceId
        $script:BackupFile = $null
    } elseif ($in -match '^\d+([\s,;]+\d+)*$') {
        $nums = @($in -split '[\s,;]+' | Where-Object { $_ -ne '' } | ForEach-Object { [int]$_ } | Sort-Object -Unique)
        $bad = @($nums | Where-Object { $allLPs -notcontains $_ })
        if ($bad.Count -gt 0) {
            $msg = "Нет такого CPU: $($bad -join ', ')"
            $msgColor = 'Red'
        } else {
            Backup-Keys $ctrl.InstanceId
            if (Set-Affinity $ctrl.InstanceId $nums) {
                $changed = $true
                $msg = "Мышь привязана к CPU $($nums -join ', ')."
                if ($script:BackupFile) { $msg += "  Бэкап: $script:BackupFile" }
                $msgColor = 'Green'
            } else { $msg = 'Ошибка записи в реестр.'; $msgColor = 'Red' }
        }
    } elseif ($in -ne '') {
        $msg = 'Неизвестная команда.'
        $msgColor = 'Red'
    }
}

Show-Banner
if ($changed) {
    Write-Host '  Для применения изменений нужна перезагрузка.' -ForegroundColor Yellow
    if ($script:BackupFile) { Write-Host "  Бэкап реестра: $script:BackupFile" -ForegroundColor DarkGray }
    Write-Host ''
    $r = Read-Host '  Перезагрузить сейчас? (Y/N)'
    if ($r -match '^[YyДд]') { Restart-Computer -Force }
}
Write-Host '  mentlyx_boost' -ForegroundColor Cyan
Start-Sleep -Seconds 2
