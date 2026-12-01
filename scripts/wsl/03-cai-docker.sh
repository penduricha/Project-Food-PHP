#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 03-cai-docker.sh — Cài Docker Engine + Compose plugin TRONG WSL (Ubuntu 26.04/24.04/22.04)
#
#   Chạy bên trong WSL:
#       bash /mnt/<ổ>/.../scripts/wsl/03-cai-docker.sh
#   hoặc:
#       sudo bash 03-cai-docker.sh --user dev
#
#   Script làm:
#     1. Kiểm tra systemd (Docker Engine cần systemd trong WSL: /etc/wsl.conf có "systemd=true").
#     2. Thêm kho chính thức download.docker.com (tự lùi codename nếu Ubuntu mới chưa có repo,
#        ví dụ 26.04 -> dùng codename noble; nếu vẫn lỗi thì cài docker.io từ kho Ubuntu).
#     3. Cài docker-ce, docker-ce-cli, containerd.io, buildx, compose plugin.
#     4. Cấu hình /etc/docker/daemon.json (giới hạn log để không đầy đĩa .vhdx).
#     5. systemctl enable --now docker  +  thêm user vào group docker.
#     6. Kiểm tra bằng `docker run --rm hello-world` và `docker compose version`.
#
#   Sau khi cài: thoát hẳn WSL rồi vào lại (hoặc chạy `wsl --shutdown` trên Windows)
#   để group docker có hiệu lực — nếu không sẽ gặp "permission denied ... docker.sock".
# ---------------------------------------------------------------------------
set -euo pipefail

TARGET_USER="${SUDO_USER:-}"
USE_UBUNTU_REPO=0

usage() {
    cat <<'EOF'
Cách dùng: sudo bash 03-cai-docker.sh [--user <tên>] [--ubuntu-repo]

  --user <tên>     Tài khoản Linux được thêm vào group docker (mặc định: người gọi sudo)
  --ubuntu-repo    Bỏ qua kho download.docker.com, cài docker.io + docker-compose-v2 từ kho Ubuntu
  -h, --help       Hiện trợ giúp
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --user) TARGET_USER="${2:-}"; shift 2 ;;
        --ubuntu-repo) USE_UBUNTU_REPO=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Tham số không hợp lệ: $1" >&2; usage; exit 1 ;;
    esac
done

log()  { printf '\n==> %s\n' "$*"; }
ok()   { printf '    [OK] %s\n' "$*"; }
warn() { printf '    [!]  %s\n' "$*"; }
fail() { printf '    [X]  %s\n' "$*" >&2; }

# ------------------------------------------------------------------ 0. Quyền root
if [ "$(id -u)" -ne 0 ]; then
    fail "Cần quyền root. Chạy: sudo bash $0 ${TARGET_USER:+--user $TARGET_USER}"
    exit 1
fi

if [ -z "${TARGET_USER}" ] || [ "${TARGET_USER}" = "root" ]; then
    # Lấy user thật đầu tiên (uid >= 1000) nếu không suy ra được từ SUDO_USER
    TARGET_USER="$(awk -F: '$3 >= 1000 && $3 < 60000 && $7 !~ /(nologin|false)$/ {print $1; exit}' /etc/passwd || true)"
fi
if [ -z "${TARGET_USER}" ]; then
    fail "Không xác định được user Linux cần thêm vào group docker. Dùng: --user <tên>"
    exit 1
fi
if ! id -u "${TARGET_USER}" >/dev/null 2>&1; then
    fail "User '${TARGET_USER}' không tồn tại trong WSL."
    exit 1
fi

log "Cài Docker Engine cho user '${TARGET_USER}'"

# ------------------------------------------------------------------ 1. Kiểm tra hệ điều hành
if [ ! -f /etc/os-release ]; then
    fail "Không đọc được /etc/os-release — script này dành cho Ubuntu trong WSL."
    exit 1
fi
# shellcheck disable=SC1091
. /etc/os-release
CODENAME="${VERSION_CODENAME:-}"
ARCH="$(dpkg --print-architecture)"

if ! grep -qi '^ID=ubuntu' /etc/os-release; then
    warn "Distro không phải Ubuntu (ID=${ID:-?}). Script chỉ hỗ trợ Ubuntu."
    exit 1
fi
ok "${PRETTY_NAME:-Ubuntu} ($ARCH, codename=${CODENAME:-?})"

# ------------------------------------------------------------------ 2. systemd
if ! pidof systemd >/dev/null 2>&1; then
    fail "systemd chưa chạy trong WSL — Docker Engine cần systemd."
    cat <<'EOF'

    Cách sửa:
      1) Trên Windows (PowerShell):  wsl -d <distro> -u root -- bash -c "printf '[boot]\nsystemd=true\n' >> /etc/wsl.conf"
         (hoặc chạy lại scripts/wsl/01-cai-wsl-ubuntu.ps1 — script đã ghi sẵn systemd=true)
      2) wsl --shutdown
      3) Mở lại WSL và chạy lại script này.

EOF
    exit 1
fi
ok "systemd đang chạy"

# ------------------------------------------------------------------ 3. Gỡ bản docker cũ
if dpkg -l 2>/dev/null | grep -Eq '^ii\s+(docker|docker-engine|docker\.io|containerd|runc)\s'; then
    log "Gỡ các gói Docker cũ (nếu có) để tránh xung đột"
    apt-get remove -y docker docker-engine docker.io containerd runc >/dev/null 2>&1 || true
    ok "Đã dọn gói cũ"
fi

log "Cập nhật chỉ mục gói"
apt-get update -y >/dev/null

# ------------------------------------------------------------------ 4. Cài đặt
install_from_ubuntu_repo() {
    log "Cài docker.io + docker-compose-v2 từ kho Ubuntu"
    DEBIAN_FRONTEND=noninteractive apt-get install -y docker.io docker-compose-v2
}

install_from_docker_repo() {
    log "Thêm kho chính thức download.docker.com (codename=${CODENAME})"
    DEBIAN_FRONTEND=noninteractive apt-get install -y ca-certificates curl gnupg >/dev/null

    install -m 0755 -d /etc/apt/keyrings
    if [ ! -s /etc/apt/keyrings/docker.asc ]; then
        curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
        chmod a+r /etc/apt/keyrings/docker.asc
    fi

    local repo_codename="${CODENAME}"
    if ! curl -fsSL --max-time 20 "https://download.docker.com/linux/ubuntu/dists/${repo_codename}/Release" >/dev/null 2>&1; then
        warn "Kho Docker chưa có '${repo_codename}' (Ubuntu quá mới) — dùng 'noble' thay thế."
        repo_codename="noble"
    fi

    printf 'deb [arch=%s signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu %s stable\n' \
        "${ARCH}" "${repo_codename}" > /etc/apt/sources.list.d/docker.list
    chmod 0644 /etc/apt/sources.list.d/docker.list

    apt-get update -y >/dev/null

    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

if [ "${USE_UBUNTU_REPO}" -eq 1 ]; then
    install_from_ubuntu_repo
else
    if ! install_from_docker_repo; then
        warn "Cài từ kho Docker thất bại — chuyển sang kho Ubuntu."
        rm -f /etc/apt/sources.list.d/docker.list
        apt-get update -y >/dev/null
        install_from_ubuntu_repo
    fi
fi
ok "Đã cài Docker: $(docker --version 2>/dev/null || echo '?')"

# ------------------------------------------------------------------ 5. daemon.json
log "Cấu hình /etc/docker/daemon.json (giới hạn log)"
mkdir -p /etc/docker
if [ ! -f /etc/docker/daemon.json ]; then
    cat > /etc/docker/daemon.json <<'JSON'
{
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "features": { "buildkit": true }
}
JSON
    ok "Đã tạo daemon.json"
else
    warn "/etc/docker/daemon.json đã tồn tại — giữ nguyên, không ghi đè."
fi

# ------------------------------------------------------------------ 6. Bật service + group
log "Bật Docker service"
systemctl enable --now docker >/dev/null 2>&1 || systemctl restart docker
sleep 2
ok "docker.service: $(systemctl is-active docker)"

log "Thêm '${TARGET_USER}' vào group docker"
usermod -aG docker "${TARGET_USER}"
ok "'${TARGET_USER}' ∈ group docker"

# ------------------------------------------------------------------ 7. Kiểm tra
log "Kiểm tra hoạt động"
if docker info >/dev/null 2>&1; then
    ok "root chạy được docker"
else
    fail "docker info lỗi — xem: systemctl status docker ; journalctl -u docker -n 50"
fi

if docker run --rm hello-world >/dev/null 2>&1; then
    ok "docker run hello-world: thành công"
else
    warn "hello-world thất bại (có thể do mạng chặn Docker Hub). Thử: sudo docker run --rm hello-world"
fi

if docker compose version >/dev/null 2>&1; then
    ok "$(docker compose version)"
else
    warn "Thiếu Docker Compose plugin."
fi

cat <<EOF

==================== DOCKER SẴN SÀNG ====================
Docker:      $(docker --version 2>/dev/null || echo '?')
Compose:     $(docker compose version --short 2>/dev/null || echo '?')
User:        ${TARGET_USER}  (đã ở trong group docker)

BẮT BUỘC làm 1 lần để dùng docker KHÔNG cần sudo:
    exit                         # thoát WSL hiện tại
    wsl --shutdown               # (trong PowerShell trên Windows)
    wsl -d ${WSL_DISTRO_NAME:-Ubuntu}  # mở lại
hoặc tạm thời trong shell hiện tại:
    newgrp docker

Bước tiếp theo (chạy dự án):
    cd /mnt/<ổ>/.../Project-Food-PHP
    sh docker-demo.sh

Kiểm tra cổng web sau khi chạy:
    curl -I http://localhost:8080/restaurant-chain/login.php
========================================================
EOF
