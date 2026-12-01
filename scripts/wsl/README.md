# Chạy dự án trên Windows bằng WSL2 + Docker (Windows 10/11)

Bộ script này dựng môi trường **WSL2 + Ubuntu 26.04 LTS** trên Windows 10/11, cài **Docker Engine ngay trong WSL**
(không cần Docker Desktop), rồi mở cổng ra LAN để máy khác/điện thoại truy cập web demo — trong khi
`http://localhost` trên Windows vẫn vào được container.

```
Windows 10/11
└─ PowerShell (Admin) 01-cai-wsl-ubuntu.ps1 ──► WSL2 + Ubuntu 26.04, user dev/123, systemd
   └─ Ubuntu (WSL)     03-cai-docker.sh     ──► Docker Engine + compose plugin, user ∈ group docker
      └─ docker-demo.sh                     ──► MySQL 8.4 + PHP 8.3/Apache, migrate 001→008
   └─ PowerShell (Admin) 02-mang-ngoai.ps1   ──► portproxy IP-LAN:8080 → IP-WSL:8080 + firewall
```

| Tệp | Chạy ở đâu | Việc nó làm |
|---|---|---|
| `01-cai-wsl-ubuntu.ps1` | PowerShell **Admin** (Windows) | Bật WSL/VirtualMachinePlatform, cài Ubuntu 26.04 (fallback 24.04/22.04), tạo user **dev / 123**, thêm `sudo`, ghi `/etc/wsl.conf` (`systemd=true`), ghi `.wslconfig` (RAM/CPU/swap + `localhostForwarding=true`) |
| `02-mang-ngoai.ps1` | PowerShell **Admin** (Windows) | `netsh portproxy` `IP-LAN:8080 → IP-WSL:8080`, mở Windows Firewall, tạo Scheduled Task refresh vì IP WSL đổi sau reboot |
| `03-cai-docker.sh` | **Trong WSL** (`sudo`) | Thêm kho Docker chính thức, cài `docker-ce` + compose plugin, cấu hình log, `systemctl enable --now docker`, thêm user vào group `docker` |

---

## 0. Yêu cầu

- Windows 10 **22H2 build 19045+** hoặc Windows 11. Kiểm tra: `winver` (WSL2 cần build ≥ 19041).
- CPU đã bật ảo hoá **VT-x / AMD-V** trong BIOS/UEFI (Task Manager → Performance → CPU → *Virtualization: Enabled*).
- Trống ~10 GB đĩa (Ubuntu ~1.5 GB + image Docker MySQL/PHP ~1.2 GB + dữ liệu).
- Có Internet (tải distro, Docker, image).
- Tài khoản Windows **có quyền Administrator**.

> **Ubuntu 26.04**: script tự dò `wsl --list --online`. Nếu máy bạn chưa có `Ubuntu-26.04` (một số bản Windows 10
> chỉ thấy 24.04/22.04), script tự lùi về `Ubuntu-24.04` và **vẫn chạy đúng** — dự án không phụ thuộc phiên bản.
> Muốn xem danh sách: `wsl --list --online`.

---

## 1. Cài WSL2 + Ubuntu (một lần)

Mở **PowerShell với quyền Administrator**, `cd` vào thư mục `scripts\wsl` của repo, rồi:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\01-cai-wsl-ubuntu.ps1
```

Tuỳ chọn hay dùng:

```powershell
# Đổi user/mật khẩu hoặc cấp thêm RAM cho WSL
.\01-cai-wsl-ubuntu.ps1 -LinuxUser dev -LinuxPassword 123 -MemoryGB 8 -Processors 6

# Windows 11 22H2+: dùng mirrored networking (không cần portproxy, LAN vào trực tiếp)
.\01-cai-wsl-ubuntu.ps1 -Mirrored
```

Script in ra `==================== WSL SẴN SÀNG ====================` là xong. Nếu đây là lần đầu bật feature
WSL, hãy **khởi động lại Windows** một lần.

Kiểm tra nhanh (PowerShell thường):

```powershell
wsl -l -v
wsl -d Ubuntu-26.04 -- bash -lc "whoami; . /etc/os-release; echo \$PRETTY_NAME; systemctl is-system-running"
```

Kỳ vọng: `dev`, `Ubuntu 26.04 LTS`, `running` (hoặc `degraded` — vẫn dùng được).

---

## 2. Cài Docker trong WSL

Mở Ubuntu (Start menu → *Ubuntu 26.04 LTS* hoặc `wsl -d Ubuntu-26.04`), rồi:

```bash
# Đường dẫn repo trong WSL nằm dưới /mnt/<ổ>/...
cd /mnt/c/Users/<TenBan>/.../Project-Food-PHP/scripts/wsl
sudo bash 03-cai-docker.sh --user dev
```

Script in `==================== DOCKER SẴN SÀNG ====================`.
**Bắt buộc** làm một lần để dùng `docker` không cần `sudo` (group mới chỉ có hiệu lực ở phiên đăng nhập mới):

```bash
exit                # thoát WSL
```
```powershell
wsl --shutdown      # trong PowerShell
wsl -d Ubuntu-26.04
```

Kiểm tra trong WSL:

```bash
docker --version && docker compose version && docker run --rm hello-world
```

Nếu kho Docker chưa có codename của Ubuntu 26.04, script tự dùng `noble`; nếu vẫn lỗi mạng thì tự chuyển sang
gói `docker.io` + `docker-compose-v2` của Ubuntu. Có thể chủ động: `sudo bash 03-cai-docker.sh --ubuntu-repo`.

---

## 3. Chạy dự án

```bash
cd /mnt/c/Users/<TenBan>/.../Project-Food-PHP
sh docker-demo.sh
```

Kết thúc bằng `KẾT QUẢ: N/N kiểm tra đạt. Đồ uống và tráng miệng đã sẵn sàng.` và `DEMO SẴN SÀNG`.
- Windows: <http://localhost:8080/restaurant-chain/login.php>
- Thực đơn khách: <http://localhost:8080/restaurant-chain/index.php?page=thuc-don>

> Thư mục repo nên nằm trên ổ Windows (`/mnt/c/...`). Nếu đặt trong `~/` của WSL thì cũng được, nhưng
> `docker-demo.sh` copy source vào image nên cả hai đều chạy; chỉ khác tốc độ đọc file.

---

## 4. Cho máy khác / điện thoại truy cập

WSL2 mặc định ở chế độ **NAT**: máy ảo có IP riêng (`172.x.x.x`) và **đổi sau mỗi lần reboot**.
Windows vào được qua `localhost` nhờ `localhostForwarding=true`, nhưng máy khác trong LAN thì không.
Vì vậy cần forward cổng:

```powershell
# PowerShell Admin, tại scripts\wsl
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\02-mang-ngoai.ps1
```

Script tự:
1. Dò `IP-WSL` (`wsl ... hostname -I`) và `IP-LAN` của Windows (card mạng có default gateway).
2. `netsh interface portproxy add v4tov4 listenaddress=<IP-LAN> listenport=8080 connectaddress=<IP-WSL> connectport=8080`
   — cố tình **bind IP LAN** chứ không bind `0.0.0.0`, để không tranh cổng với `localhostForwarding`.
3. Tạo rule firewall `WSL PortProxy 8080` cho profile **Private/Domain**.
4. Đăng ký Scheduled Task `FBN-WSL-PortProxy` chạy lúc đăng nhập Windows để cập nhật lại IP WSL mới.

Kết quả:

| Từ đâu | URL |
|---|---|
| Windows | `http://localhost:8080/restaurant-chain/` |
| Máy khác / điện thoại cùng Wi-Fi | `http://<IP-LAN>:8080/restaurant-chain/` (script in ra IP này) |

Tuỳ chọn:

```powershell
.\02-mang-ngoai.ps1 -Ports 8080,8090           # mở thêm cổng (ví dụ đổi APP_PORT)
.\02-mang-ngoai.ps1 -ListenAddress 0.0.0.0     # bind mọi card mạng (xem cảnh báo bên dưới)
.\02-mang-ngoai.ps1 -Remove                    # gỡ portproxy + firewall + task
```

**Về MySQL 3206:** `docker-compose.yml` bind `127.0.0.1:3206:3306` — chỉ máy Windows truy cập được, đúng chủ đích
bảo mật. Muốn mở ra LAN phải sửa compose (bỏ `127.0.0.1:`) rồi thêm `3206` vào `-Ports`; **không khuyến nghị** vì
đó là root MySQL của môi trường demo.

### Nếu dùng Windows 11 22H2+ với `-Mirrored`

`networkingMode=mirrored` cho WSL dùng chung card mạng với Windows: máy khác vào thẳng `http://<IP-LAN>:8080`
mà **không cần** `02-mang-ngoai.ps1` (script sẽ tự bỏ qua và báo). Khi đó chỉ cần cho phép cổng trong Windows
Firewall (`New-NetFirewallRule -DisplayName "WSL 8080" -Direction Inbound -Protocol TCP -LocalPort 8080 -Action Allow -Profile Private`).

---

## 5. Kiểm tra tổng thể

```powershell
# Trên Windows
wsl -l -v
netsh interface portproxy show v4tov4
Invoke-WebRequest -UseBasicParsing http://localhost:8080/restaurant-chain/login.php | Select-Object -Expand StatusCode
```

```bash
# Trong WSL
docker ps
curl -sI http://localhost:8080/restaurant-chain/login.php | head -1
php --version 2>/dev/null || true
```

Từ điện thoại: mở `http://<IP-LAN>:8080/restaurant-chain/index.php?page=thuc-don`.

---

## 6. Xử lý sự cố

| Hiện tượng | Nguyên nhân & cách xử lý |
|---|---|
| `WslRegisterDistribution failed with error: 0x80370102` | Chưa bật ảo hoá trong BIOS hoặc thiếu feature `VirtualMachinePlatform`. Bật lại trong BIOS → chạy lại `01` → reboot. |
| `WSL 2 requires an update to its kernel component` | Chạy `wsl --update` (hoặc tải *WSL2 Linux kernel update package* cho Windows 10). |
| `wsl --install` báo không có `--no-launch` | Bản WSL cũ: script vẫn cài được, chỉ cần đóng cửa sổ Ubuntu vừa mở; bước tạo user chạy sau đó bằng `-u root`. |
| `localhost:8080` không vào được từ Windows | Kiểm tra `.wslconfig` có `localhostForwarding=true`; chạy `wsl --shutdown` rồi mở lại. Nếu vừa đổi `ListenAddress` sang `0.0.0.0` thì đổi lại IP LAN cụ thể. |
| Máy khác vào không được | (1) `netsh interface portproxy show v4tov4` xem IP WSL còn đúng không → chạy lại `02`; (2) card mạng Windows đang ở profile **Public** → đổi sang Private; (3) firewall bên thứ ba (Kaspersky/ESET) chặn. |
| Mất kết nối sau khi reboot | IP WSL đổi. Task `FBN-WSL-PortProxy` tự chạy khi đăng nhập; nếu tắt, chạy tay `.\02-mang-ngoai.ps1`. |
| `permission denied while trying to connect to the Docker daemon socket` | Chưa đăng nhập lại sau `usermod -aG docker`. Thoát WSL → `wsl --shutdown` → vào lại, hoặc `newgrp docker`. |
| `System has not been booted with systemd` | `/etc/wsl.conf` thiếu `systemd=true` hoặc chưa `wsl --shutdown`. Chạy lại `01` (script ghi sẵn) rồi `wsl --shutdown`. |
| Docker cài xong nhưng `docker compose` không có | Dùng kho Ubuntu: `sudo bash 03-cai-docker.sh --ubuntu-repo` (cài `docker-compose-v2`). |
| `docker compose up` báo cổng 8080 đang dùng | `APP_PORT=8090 sh docker-demo.sh`, rồi thêm 8090 vào `.\02-mang-ngoai.ps1 -Ports 8080,8090`. |
| Ổ C sắp đầy | WSL chiếm `.vhdx` (không tự co). Xoá image thừa: `docker system prune -af --volumes`; nén lại: `wsl --shutdown` + `diskpart` → `compact vdisk`. |

---

## 7. Bảo mật (quan trọng)

- Mật khẩu **123** chỉ dùng cho máy demo. Đổi ngay nếu máy nối mạng chung:
  `wsl -d Ubuntu-26.04 -u root -- passwd dev`.
- Script 01 **không** đặt `sudo` không mật khẩu: `sudo` vẫn hỏi mật khẩu (123).
- Chỉ mở đúng cổng cần thiết (`8080`), firewall rule giới hạn profile **Private/Domain** — mạng công cộng
  (quán cà phê, sân bay) sẽ không vào được.
- Không mở MySQL `3206` ra LAN; nếu buộc phải mở, đổi mật khẩu root trước (`MYSQL_ROOT_PASSWORD=... sh docker-demo.sh`).

---

## 8. Gỡ cài đặt

```powershell
# 1. Gỡ cổng/firewall/task
.\02-mang-ngoai.ps1 -Remove

# 2. Gỡ distro (XÓA toàn bộ dữ liệu trong WSL, gồm image Docker)
wsl --unregister Ubuntu-26.04

# 3. (tuỳ chọn) tắt feature WSL
dism.exe /online /disable-feature /featurename:Microsoft-Windows-Subsystem-Linux /norestart
dism.exe /online /disable-feature /featurename:VirtualMachinePlatform /norestart
```

Trong WSL, trước khi gỡ có thể dọn ổ đĩa: `docker system prune -af --volumes`.

---

## 9. Liên hệ với phần còn lại của dự án

Sau khi Docker chạy, quy trình dữ liệu vẫn như tài liệu chính:

```bash
sh docker-demo.sh                              # migrate 001→008 + seed + verify
docker compose exec -T app php database/verify_do_uong.php
```

Chi tiết nghiệp vụ đồ uống/tráng miệng, ảnh thật và bản vá CRUD: [`../../docs/do-uong-trang-mien/README.md`](../../docs/do-uong-trang-mien/README.md).
Tổng quan dự án và demo Docker: [`../../README.md`](../../README.md).
