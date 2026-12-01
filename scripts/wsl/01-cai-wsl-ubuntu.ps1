#Requires -Version 5.1
<#
.SYNOPSIS
    Cài WSL2 + Ubuntu 26.04 LTS (tự lùi về 24.04/22.04 nếu máy chưa có) trên Windows 10/11,
    tạo user Linux với mật khẩu 123 và bật systemd (cần cho Docker Engine).

.DESCRIPTION
    Script chạy bằng quyền Administrator, thực hiện:
      1. Kiểm tra phiên bản Windows (WSL2 cần build >= 19041) và ảo hoá CPU.
      2. Bật feature "Windows Subsystem for Linux" + "Virtual Machine Platform".
      3. Cập nhật WSL/kernel, đặt mặc định WSL2.
      4. Dò distro Ubuntu có sẵn (Ubuntu-26.04 -> Ubuntu-24.04 -> Ubuntu-22.04) và cài.
      5. Tạo user Linux (mặc định dev/123), thêm vào group sudo, ghi /etc/wsl.conf
         (default user + systemd=true) bằng quyền root -> không cần nhập tay lúc first-run.
      6. Ghi %USERPROFILE%\.wslconfig: RAM/CPU/swap + localhostForwarding=true
         => Windows truy cập dịch vụ trong WSL qua http://localhost:<port>.
      7. Khởi động lại WSL và in kết quả kiểm tra.

.PARAMETER Mirrored
    Bật networkingMode=mirrored (CHỈ Windows 11 22H2, build >= 22621). Khi bật, WSL dùng
    chung card mạng với Windows: localhost và IP LAN truy cập trực tiếp, không cần portproxy.
    Windows 10 không hỗ trợ -> script tự bỏ qua và dùng NAT (kèm script 02-mang-ngoai.ps1).

.EXAMPLE
    # Mở PowerShell bằng "Run as administrator" tại thư mục scripts\wsl
    powershell -ExecutionPolicy Bypass -File .\01-cai-wsl-ubuntu.ps1

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\01-cai-wsl-ubuntu.ps1 -LinuxUser dev -LinuxPassword 123 -MemoryGB 8 -Processors 6

.NOTES
    Mật khẩu 123 chỉ dùng cho máy demo. Đổi bằng: wsl -d Ubuntu-26.04 -u root -- passwd dev
#>
[CmdletBinding()]
param(
    [string]$Distro         = 'Ubuntu-26.04',
    [string]$FallbackDistro = 'Ubuntu-24.04',
    [string]$LinuxUser      = 'dev',
    [string]$LinuxPassword  = '123',
    [int]   $MemoryGB       = 6,
    [int]   $Processors     = 4,
    [int]   $SwapGB         = 2,
    [switch]$Mirrored
)

$ErrorActionPreference = 'Stop'

function Write-Step { param([string]$Message) Write-Host "`n==> $Message" -ForegroundColor Cyan }
function Write-Ok   { param([string]$Message) Write-Host "    [OK] $Message" -ForegroundColor Green }
function Write-Warn2{ param([string]$Message) Write-Host "    [!]  $Message" -ForegroundColor Yellow }
function Write-Fail { param([string]$Message) Write-Host "    [X]  $Message" -ForegroundColor Red }

# ---------------------------------------------------------------- 0. Quyền admin
$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Fail 'Cần quyền Administrator: chuột phải PowerShell -> "Run as administrator" rồi chạy lại.'
    exit 1
}

# ---------------------------------------------------------------- 1. Môi trường
$currentBuild = [int](Get-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name CurrentBuildNumber).CurrentBuildNumber
$osCaption    = (Get-CimInstance Win32_OperatingSystem).Caption
Write-Step "Môi trường: $osCaption (build $currentBuild)"

if ($currentBuild -lt 19041) {
    Write-Fail 'WSL2 cần Windows 10 build 19041 (20H1) trở lên, hoặc Windows 11. Hãy cập nhật Windows.'
    exit 1
}
if ($currentBuild -lt 22000) {
    Write-Warn2 'Windows 10: WSL2 chỉ dùng NAT + portproxy (script 02). localhostForwarding vẫn hoạt động mặc định.'
}

$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
if ($cpu.VirtualizationFirmwareEnabled -eq $false) {
    Write-Warn2 'CPU chưa bật ảo hoá (VT-x/AMD-V) trong BIOS/UEFI -> WSL2 sẽ không khởi động được.'
}

# ---------------------------------------------------------------- 2. Bật feature
Write-Step 'Bật Windows Subsystem for Linux + Virtual Machine Platform'
& dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart | Out-Null
$dismWsl = $LASTEXITCODE
& dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart | Out-Null
$dismVmp = $LASTEXITCODE

$rebootNeeded = ($dismWsl -eq 3010) -or ($dismVmp -eq 3010)
if ($dismWsl -notin 0, 3010) { Write-Warn2 "Bật feature WSL trả mã $dismWsl - chạy lại sau khi khởi động lại máy." }
if ($dismVmp -notin 0, 3010) { Write-Warn2 "Bật VirtualMachinePlatform trả mã $dismVmp - chạy lại sau khi khởi động lại máy." }
Write-Ok 'Đã bật feature (nếu Windows vừa bật lần đầu, nên khởi động lại máy).'

# ---------------------------------------------------------------- 3. WSL + kernel
Write-Step 'Cập nhật WSL và kernel'
$wslVersionOk = $false
try {
    & wsl.exe --version *> $null
    $wslVersionOk = ($LASTEXITCODE -eq 0)
} catch {
    $wslVersionOk = $false
}

if (-not $wslVersionOk) {
    Write-Warn2 'Chưa có WSL bản Store, thử cài/cập nhật tự động…'
    try { & wsl.exe --update --web-download *> $null } catch { }
    try { & wsl.exe --install --no-distribution *> $null } catch { }
    try { & wsl.exe --update --web-download *> $null } catch { }
}

try { & wsl.exe --set-default-version 2 *> $null } catch { }
Write-Ok "WSL sẵn sàng (default version = 2)"

# ---------------------------------------------------------------- 4. Chọn distro
Write-Step 'Dò danh sách distro Ubuntu'

$installed = @()
try {
    $installed = (& wsl.exe --list --quiet) 2>$null |
        ForEach-Object { ($_ -replace "`0", '').Trim() } |
        Where-Object { $_ }
} catch { }

$online = @()
try {
    $online = (& wsl.exe --list --online) 2>$null |
        ForEach-Object { (($_ -split '\s{2,}')[0]).Trim() -replace "`0", '' } |
        Where-Object { $_ -match '^[A-Za-z0-9][A-Za-z0-9._-]*$' -and $_ -ne 'NAME' }
} catch { }

$candidates = @($Distro, $FallbackDistro, 'Ubuntu-24.04', 'Ubuntu-22.04') | Select-Object -Unique
$target = $null

foreach ($candidate in $candidates) {
    if ($installed -contains $candidate) { $target = $candidate; break }
}
if (-not $target) {
    foreach ($candidate in $candidates) {
        if ($online -contains $candidate) { $target = $candidate; break }
    }
}
if (-not $target -and $online.Count -gt 0) {
    $target = $online | Where-Object { $_ -like 'Ubuntu*' } | Select-Object -First 1
}
if (-not $target) { $target = $Distro }

Write-Ok "Distro đích: $target"

# ---------------------------------------------------------------- 5. Cài distro
if ($installed -notcontains $target) {
    $helpText = ''
    try { $helpText = (& wsl.exe --help) 2>&1 | Out-String } catch { }

    $wslArgs = @('--install', '-d', $target)
    if ($helpText -match '--no-launch') { $wslArgs += '--no-launch' }

    Write-Step "Cài $target (tải vài trăm MB, có thể mất vài phút)…"
    & wsl.exe @wslArgs

    if ($LASTEXITCODE -ne 0) {
        Write-Warn2 "wsl --install trả mã $LASTEXITCODE. Nếu cửa sổ Ubuntu vừa mở, cứ đóng nó lại - bước sau sẽ tạo user tự động."
    }
} else {
    Write-Ok "$target đã có trên máy, bỏ qua bước cài."
}

# ---------------------------------------------------------------- 6. Tạo user + systemd
Write-Step "Tạo user Linux '$LinuxUser' (mật khẩu: $LinuxPassword) + bật systemd"

$setupBash = @"
set -e
if ! id -u '$LinuxUser' >/dev/null 2>&1; then
    useradd -m -s /bin/bash -G sudo '$LinuxUser'
fi
echo '${LinuxUser}:${LinuxPassword}' | chpasswd
usermod -aG sudo '$LinuxUser'
cat > /etc/wsl.conf <<'WSLCONF'
[user]
default=$LinuxUser

[boot]
systemd=true

[interop]
appendWindowsPath=true
WSLCONF
chmod 0644 /etc/wsl.conf
echo "user=$LinuxUser uid=`$(id -u '$LinuxUser')"
"@ -replace "`r`n", "`n"

# Truyền script qua base64 để không vướng dấu nháy khi đi qua wsl.exe
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($setupBash))
& wsl.exe -d $target -u root -- bash -lc "echo $b64 | base64 -d | bash"
if ($LASTEXITCODE -ne 0) {
    Write-Fail "Không tạo được user. Kiểm tra: wsl -d $target -u root -- bash"
    exit 1
}
Write-Ok "Đã tạo user $LinuxUser, thêm vào group sudo, /etc/wsl.conf đặt default user + systemd=true."

# ---------------------------------------------------------------- 7. .wslconfig
Write-Step 'Ghi %USERPROFILE%\.wslconfig'
$cfgPath = Join-Path $env:USERPROFILE '.wslconfig'
if (Test-Path $cfgPath) {
    $backup = "$cfgPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item $cfgPath $backup -Force
    Write-Ok "Đã sao lưu cấu hình cũ: $backup"
}

$lines = @(
    '# Sinh bởi scripts/wsl/01-cai-wsl-ubuntu.ps1',
    '[wsl2]',
    "memory=${MemoryGB}GB",
    "processors=$Processors",
    "swap=${SwapGB}GB"
)

$mirroredSupported = $currentBuild -ge 22621
if ($Mirrored -and $mirroredSupported) {
    $lines += 'networkingMode=mirrored'
    $lines += 'hostAddressLoopback=true'
    $lines += 'dnsTunneling=true'
    $lines += 'autoProxy=true'
    Write-Ok 'Đã bật networkingMode=mirrored (Windows 11 22H2+) - không cần portproxy.'
} else {
    $lines += 'localhostForwarding=true'
    if ($Mirrored) {
        Write-Warn2 'Mirrored cần Windows 11 22H2 (build 22621+). Dùng NAT + script 02-mang-ngoai.ps1 để mở ra LAN.'
    }
}

Set-Content -Path $cfgPath -Value ($lines -join "`r`n") -Encoding ASCII
Write-Ok $cfgPath

# ---------------------------------------------------------------- 8. Khởi động lại + kiểm tra
Write-Step 'Khởi động lại WSL và kiểm tra'
& wsl.exe --shutdown *> $null
Start-Sleep -Seconds 3

& wsl.exe -d $target -u $LinuxUser -- bash -lc 'echo Shell OK: $(whoami)@$(hostname); . /etc/os-release; echo Distro: $PRETTY_NAME; systemctl is-system-running 2>/dev/null; echo systemd-check-done'

Write-Host ''
Write-Host '==================== WSL SẴN SÀNG ====================' -ForegroundColor Green
Write-Host "Distro:            $target"
Write-Host "User / mật khẩu:   $LinuxUser / $LinuxPassword   (sudo dùng mật khẩu này)"
Write-Host "RAM/CPU cấp cho WSL: ${MemoryGB}GB / $Processors vCPU, swap ${SwapGB}GB"
Write-Host ''
Write-Host 'Bước tiếp theo:'
Write-Host "  1) Vào WSL:            wsl -d $target"
Write-Host '  2) Cài Docker:         bash /mnt/<o>/.../scripts/wsl/03-cai-docker.sh   (xem README.md)'
Write-Host '  3) Mở cổng ra LAN:     (PowerShell admin) .\02-mang-ngoai.ps1  -> script tự cấu hình portproxy + firewall'
Write-Host ''
if ($rebootNeeded) {
    Write-Warn2 'Windows vừa bật feature lần đầu: hãy KHỞI ĐỘNG LẠI máy nếu lệnh wsl báo lỗi kernel/virtualization.'
}
if (-not $mirroredSupported) {
    Write-Host 'Windows 10/11 (NAT): Windows truy cập WSL qua http://localhost:<port> nhờ localhostForwarding.' -ForegroundColor DarkGray
}
