#Requires -Version 5.1
<#
.SYNOPSIS
    Mở dịch vụ chạy trong WSL2 ra mạng ngoài (LAN/máy khác, điện thoại) bằng portproxy của
    Windows, đồng thời giữ nguyên http://localhost:<port> trên Windows.

.DESCRIPTION
    WSL2 (chế độ NAT - mặc định trên Windows 10 và Windows 11) nằm sau một card mạng ảo, IP
    đổi sau mỗi lần khởi động lại. Vì vậy:
      - Windows -> WSL qua localhost: do localhostForwarding=true trong .wslconfig (script 01).
      - Máy khác trong LAN -> WSL: phải forward cổng từ card mạng LAN của Windows vào IP WSL.

    Script thực hiện:
      1. Dò IP hiện tại của WSL và IP LAN của Windows.
      2. netsh interface portproxy: <IP-LAN>:<port> -> <IP-WSL>:<port>
         (chỉ bind IP LAN, KHÔNG bind 0.0.0.0, để không tranh cổng với localhostForwarding).
      3. Tạo Windows Firewall rule cho từng cổng (profile Private/Domain).
      4. Đăng ký Scheduled Task chạy lại mỗi lần đăng nhập Windows, vì IP WSL thay đổi
         sau reboot -> nếu không refresh, portproxy sẽ trỏ vào IP cũ và mất kết nối.

.PARAMETER Ports
    Danh sách cổng cần mở. Mặc định chỉ 8080 (web demo).
    Lưu ý: docker-compose.yml bind MySQL vào 127.0.0.1:3206 (chỉ localhost). Muốn mở MySQL
    ra LAN phải sửa compose (bỏ 127.0.0.1:) rồi thêm 3206 vào đây - KHÔNG khuyến nghị.

.PARAMETER ListenAddress
    Địa chỉ lắng nghe trên Windows. Bỏ trống = tự dò IP LAN.
    Dùng 0.0.0.0 nếu muốn mọi card mạng (khi đó nên tắt localhostForwarding để tránh tranh cổng).

.PARAMETER Remove
    Gỡ toàn bộ portproxy + firewall rule + scheduled task do script này tạo.

.EXAMPLE
    # PowerShell (Run as administrator) tại thư mục scripts\wsl
    powershell -ExecutionPolicy Bypass -File .\02-mang-ngoai.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\02-mang-ngoai.ps1 -Ports 8080,8090

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\02-mang-ngoai.ps1 -Remove
#>
[CmdletBinding()]
param(
    [string]$Distro        = 'Ubuntu-26.04',
    [int[]] $Ports         = @(8080),
    [string]$ListenAddress = '',
    [switch]$Remove,
    [switch]$NoTask,
    [switch]$ForcePortProxy
)

$ErrorActionPreference = 'Stop'

function Write-Step { param([string]$Message) Write-Host "`n==> $Message" -ForegroundColor Cyan }
function Write-Ok   { param([string]$Message) Write-Host "    [OK] $Message" -ForegroundColor Green }
function Write-Warn2{ param([string]$Message) Write-Host "    [!]  $Message" -ForegroundColor Yellow }
function Write-Fail { param([string]$Message) Write-Host "    [X]  $Message" -ForegroundColor Red }

$TaskName   = 'FBN-WSL-PortProxy'
$RulePrefix = 'WSL PortProxy'

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Fail 'Cần quyền Administrator để sửa portproxy + firewall. Chạy PowerShell với "Run as administrator".'
    exit 1
}

# ---------------------------------------------------------------- Chọn distro
$installed = @()
try {
    $installed = (& wsl.exe --list --quiet) 2>$null |
        ForEach-Object { ($_ -replace "`0", '').Trim() } |
        Where-Object { $_ }
} catch { }

if ($installed -notcontains $Distro) {
    $ubuntu = $installed | Where-Object { $_ -like 'Ubuntu*' } | Select-Object -First 1
    if ($ubuntu) {
        Write-Warn2 "Không thấy '$Distro', dùng '$ubuntu'."
        $Distro = $ubuntu
    } else {
        Write-Fail "Không tìm thấy distro WSL nào. Cài trước bằng 01-cai-wsl-ubuntu.ps1."
        exit 1
    }
}

# ---------------------------------------------------------------- Chế độ mạng
$cfgPath  = Join-Path $env:USERPROFILE '.wslconfig'
$mirrored = $false
if (Test-Path $cfgPath) {
    $mirrored = ((Get-Content $cfgPath -Raw) -match '(?m)^\s*networkingMode\s*=\s*mirrored')
}
if ($mirrored -and -not $ForcePortProxy -and -not $Remove) {
    Write-Warn2 'Đang bật networkingMode=mirrored: WSL dùng chung mạng với Windows.'
    Write-Host  '    => Máy khác trong LAN truy cập trực tiếp IP LAN của Windows, KHÔNG cần portproxy.' -ForegroundColor DarkGray
    Write-Host  '    => Nếu vẫn muốn tạo portproxy, thêm -ForcePortProxy.' -ForegroundColor DarkGray
    exit 0
}

# ---------------------------------------------------------------- Dò IP
function Get-LanIp {
    $configs = Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object {
        $_.NetAdapter.Status -eq 'Up' -and
        $_.IPv4DefaultGateway -ne $null -and
        $_.InterfaceAlias -notmatch 'vEthernet|Loopback|WSL'
    }
    foreach ($cfg in $configs) {
        if ($cfg.IPv4Address -and $cfg.IPv4Address.Count -gt 0) { return $cfg.IPv4Address[0].IPAddress }
    }
    return $null
}

function Get-WslIp {
    param([string]$DistroName)
    $raw = ''
    try { $raw = (& wsl.exe -d $DistroName -- hostname -I) 2>$null | Out-String } catch { }
    $ip = ($raw -split '\s+') | Where-Object { $_ -match '^\d{1,3}(\.\d{1,3}){3}$' } | Select-Object -First 1
    return $ip
}

# ---------------------------------------------------------------- Gỡ cấu hình
if ($Remove) {
    Write-Step 'Gỡ cấu hình portproxy / firewall / scheduled task'

    foreach ($port in $Ports) {
        foreach ($listen in (@($ListenAddress, (Get-LanIp), '0.0.0.0') | Where-Object { $_ })) {
            & netsh.exe interface portproxy delete v4tov4 listenport=$port listenaddress=$listen *> $null
        }
        $ruleName = "$RulePrefix $port"
        if (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue) {
            Remove-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue
        }
        Write-Ok "Đã gỡ cổng $port"
    }

    if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
        Write-Ok "Đã xoá scheduled task $TaskName"
    }
    exit 0
}

# ---------------------------------------------------------------- Lấy IP
$wslIp = Get-WslIp -DistroName $Distro
if (-not $wslIp) {
    Write-Fail "Không lấy được IP của WSL. Kiểm tra WSL đang chạy: wsl -d $Distro -- hostname -I"
    exit 1
}

$listen = $ListenAddress
if (-not $listen) { $listen = Get-LanIp }
if (-not $listen) {
    Write-Warn2 'Không dò được IP LAN (máy chưa nối mạng có gateway). Tạm dùng 0.0.0.0.'
    $listen = '0.0.0.0'
}

Write-Step 'Thông tin mạng'
Write-Ok "WSL ($Distro): $wslIp"
Write-Ok "Windows LAN : $listen"
if ($listen -eq '0.0.0.0') {
    Write-Warn2 'Bind 0.0.0.0 có thể tranh cổng với localhostForwarding của WSL. Nếu localhost hỏng, đổi ListenAddress thành IP LAN cụ thể.'
}

# ---------------------------------------------------------------- Dịch vụ cần thiết
$iphlpsvc = Get-Service -Name iphlpsvc -ErrorAction SilentlyContinue
if ($iphlpsvc -and $iphlpsvc.Status -ne 'Running') {
    Write-Step 'Khởi động dịch vụ iphlpsvc (cần cho netsh portproxy)'
    Start-Service iphlpsvc
    Write-Ok 'iphlpsvc: Running'
}

# ---------------------------------------------------------------- Portproxy
Write-Step 'Tạo portproxy'
foreach ($port in $Ports) {
    & netsh.exe interface portproxy delete v4tov4 listenport=$port listenaddress=$listen *> $null

    $added = $false
    try {
        $null = & netsh.exe interface portproxy add v4tov4 listenport=$port listenaddress=$listen connectport=$port connectaddress=$wslIp 2>&1
        $added = ($LASTEXITCODE -eq 0)
    } catch {
        Write-Fail "Cổng ${port}: $($_.Exception.Message)"
        continue
    }

    if (-not $added) {
        Write-Fail "Cổng ${port}: netsh trả mã $LASTEXITCODE (kiểm tra IP LAN '$listen' có trên máy không)"
        continue
    }
    Write-Ok "$listen`:$port  ->  $wslIp`:$port"
}

# ---------------------------------------------------------------- Firewall
Write-Step 'Tạo Windows Firewall rule'
foreach ($port in $Ports) {
    $ruleName = "$RulePrefix $port"
    if (Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue) {
        Write-Ok "$ruleName (đã có)"
    } else {
        New-NetFirewallRule -DisplayName $ruleName `
            -Direction Inbound -Action Allow -Protocol TCP -LocalPort $port `
            -Profile Private,Domain `
            -Description 'Cho phep may khac trong LAN truy cap dich vu trong WSL2 (scripts/wsl/02-mang-ngoai.ps1)' | Out-Null
        Write-Ok "$ruleName (đã tạo)"
    }
}

# ---------------------------------------------------------------- Scheduled task
if (-not $NoTask) {
    Write-Step 'Đăng ký scheduled task refresh IP WSL mỗi lần đăng nhập'
    $scriptPath = $PSCommandPath
    $arguments  = "-NoProfile -ExecutionPolicy Bypass -File `"$scriptPath`" -Distro $Distro -Ports $($Ports -join ',') -ListenAddress `"$listen`""
    $action     = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arguments
    $trigger    = New-ScheduledTaskTrigger -AtLogOn
    $settings   = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Settings $settings -RunLevel Highest -Force | Out-Null
    Write-Ok "Task '$TaskName' (chạy lúc đăng nhập Windows)"
}

# ---------------------------------------------------------------- Kiểm tra + tổng kết
Write-Step 'Kiểm tra portproxy hiện tại'
& netsh.exe interface portproxy show v4tov4

Write-Host ''
Write-Host '==================== ĐÃ MỞ CỔNG RA LAN ====================' -ForegroundColor Green
foreach ($port in $Ports) {
    Write-Host ("  Máy khác/điện thoại: http://{0}:{1}/restaurant-chain/" -f $listen, $port)
}
Write-Host ("  Trên Windows:        http://localhost:{0}/restaurant-chain/   (nhờ localhostForwarding)" -f $Ports[0])
Write-Host ''
Write-Host 'Lưu ý:' -ForegroundColor DarkGray
Write-Host '  - IP WSL đổi sau mỗi lần "wsl --shutdown"/reboot -> chạy lại script này (task đăng nhập đã tự làm).' -ForegroundColor DarkGray
Write-Host '  - Mạng đang để "Public" trong Windows sẽ chặn: đổi card mạng sang Private hoặc thêm rule cho profile Public.' -ForegroundColor DarkGray
Write-Host "  - Kiểm tra nhanh từ máy khác:  curl http://${listen}:$($Ports[0])/restaurant-chain/login.php" -ForegroundColor DarkGray
