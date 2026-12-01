<?php
declare(strict_types=1);

/**
 * Kiểm tra nhanh dữ liệu Đồ uống & Tráng miệng sau migration 007.
 * Chỉ chạy bằng CLI, chỉ đọc dữ liệu (không INSERT/UPDATE/DELETE):
 *   - Laragon:     php database/verify_do_uong.php
 *   - Docker demo: docker compose exec -T app php database/verify_do_uong.php
 * Mã thoát 0 khi tất cả kiểm tra đạt, 1 khi có lỗi hoặc chưa cấu hình database.
 */

if (PHP_SAPI !== 'cli') {
    http_response_code(404);
    exit;
}

$root = dirname(__DIR__);
$configPath = $root . '/config/database.php';

if (!is_file($configPath)) {
    fwrite(STDERR, "Chưa có config/database.php. Chạy php database/setup.php (hoặc sh docker-demo.sh) trước.\n");
    exit(1);
}

$config = require $configPath;
$pdo = new PDO(
    sprintf('mysql:host=%s;port=%d;dbname=%s;charset=utf8mb4', $config['host'], $config['port'], $config['database']),
    $config['username'],
    $config['password'],
    [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION, PDO::ATTR_DEFAULT_FETCH_MODE => PDO::FETCH_ASSOC]
);

$results = [];
$check = static function (string $label, bool $ok, string $detail = '') use (&$results): void {
    $results[] = ['label' => $label, 'ok' => $ok, 'detail' => $detail];
};

$groupStmt = $pdo->prepare(
    "SELECT maNhom, tenNhom, trangThai FROM NhomMon WHERE maChuoi = 'FBN' AND maNhom IN ('DO_UONG','TRANG_MIEN')"
);
$groupStmt->execute();
$groups = [];
foreach ($groupStmt->fetchAll() as $row) {
    $groups[$row['maNhom']] = $row;
}

foreach (['DO_UONG' => 'Đồ uống', 'TRANG_MIEN' => 'Tráng miệng'] as $maNhom => $tenNhom) {
    $check(
        "Nhóm {$tenNhom} tồn tại và đang hoạt động",
        isset($groups[$maNhom]) && $groups[$maNhom]['trangThai'] === 'HOAT_DONG',
        $groups[$maNhom]['tenNhom'] ?? 'chưa có'
    );
}

$columnStmt = $pdo->query(
    "SELECT CHARACTER_MAXIMUM_LENGTH
     FROM information_schema.COLUMNS
     WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = 'MonAn' AND COLUMN_NAME = 'hinhAnh'"
);
$hinhAnhLength = (int)$columnStmt->fetchColumn();
$check(
    'Cột MonAn.hinhAnh chứa được URL ảnh dài (>= 1000 ký tự)',
    $hinhAnhLength >= 1000,
    $hinhAnhLength . ' ký tự'
);

$dishes = $pdo->query(
    "SELECT m.maMon, m.tenMon, m.donGia, m.hinhAnh, m.trangThai, m.trangThaiDinhMuc, m.maNhom
     FROM MonAn m
     WHERE m.maMon REGEXP '^(DU|TM)[0-9]{3}$'
     ORDER BY m.maMon"
)->fetchAll();

$byGroup = ['DO_UONG' => [], 'TRANG_MIEN' => []];
foreach ($dishes as $dish) {
    $byGroup[$dish['maNhom']][] = $dish;
}

foreach ($byGroup as $maNhom => $list) {
    $check(
        'Có đủ 8 món nhóm ' . $maNhom,
        count($list) >= 8,
        count($list) . ' món'
    );

    $active = array_filter($list, static fn(array $dish): bool => $dish['trangThai'] === 'HOAT_DONG');
    $check('Tất cả món nhóm ' . $maNhom . ' đang kinh doanh', count($active) === count($list), count($active) . '/' . count($list));

    $badPrice = array_filter($list, static fn(array $dish): bool => (float)$dish['donGia'] <= 0);
    $check('Giá niêm yết nhóm ' . $maNhom . ' lớn hơn 0', $badPrice === [], count($badPrice) . ' món lỗi');

    $badImage = array_filter($list, static function (array $dish) use ($root): bool {
        $path = trim((string)$dish['hinhAnh']);
        if ($path === '') {
            return false;
        }
        if (preg_match('#^https?://#i', $path)) {
            return false;
        }

        return !is_file($root . '/' . ltrim($path, '/'));
    });
    $check('Ảnh nội bộ nhóm ' . $maNhom . ' tồn tại trên đĩa', $badImage === [], count($badImage) . ' món lỗi');

    // Yêu cầu nghiệp vụ: ảnh đồ uống/tráng miệng phải là ảnh thật (URL http(s)), không dùng ảnh vẽ.
    $notPhoto = array_filter($list, static function (array $dish): bool {
        $url = trim((string)$dish['hinhAnh']);

        return !preg_match('#^https?://\S+$#i', $url) || mb_strlen($url) > 1000;
    });
    $check('Ảnh nhóm ' . $maNhom . ' là URL ảnh thật http(s) (migration 008)', $notPhoto === [], count($notPhoto) . ' món chưa đạt');
}

$branchStmt = $pdo->query("SELECT maChiNhanh FROM ChiNhanh WHERE maChuoi = 'FBN' AND trangThai = 'HOAT_DONG'");
$branches = array_column($branchStmt->fetchAll(), 'maChiNhanh');

if ($branches === []) {
    $check('Có chi nhánh đang hoạt động để bán món', false, 'chưa có chi nhánh');
} else {
    $placeholders = implode(',', array_fill(0, count($branches), '?'));
    $soldStmt = $pdo->prepare(
        "SELECT td.maMon, COUNT(*) AS soChiNhanh
         FROM ThucDonChiNhanh td
         WHERE td.trangThai = 'DANG_BAN' AND td.maChiNhanh IN ($placeholders)
         GROUP BY td.maMon"
    );
    $soldStmt->execute($branches);
    $sold = array_column($soldStmt->fetchAll(), 'soChiNhanh', 'maMon');

    foreach ($byGroup as $maNhom => $list) {
        $missing = array_filter($list, static fn(array $dish): bool => (int)($sold[$dish['maMon']] ?? 0) < count($branches));
        $check(
            'Món nhóm ' . $maNhom . ' được bán tại tất cả ' . count($branches) . ' chi nhánh',
            $missing === [],
            count($missing) . ' món thiếu'
        );
    }
}

$bomStmt = $pdo->query(
    "SELECT m.maMon, COUNT(d.maNVL) AS soNVL
     FROM MonAn m
     LEFT JOIN DinhMucNVL d ON d.maMon = m.maMon
     WHERE m.maMon REGEXP '^(DU|TM)[0-9]{3}$' AND m.trangThaiDinhMuc = 'DA_CO'
     GROUP BY m.maMon"
);
$missingBom = array_filter($bomStmt->fetchAll(), static fn(array $row): bool => (int)$row['soNVL'] === 0);
$check('Món đánh dấu DA_CO đều có định mức NVL', $missingBom === [], count($missingBom) . ' món thiếu');

$failed = 0;
foreach ($results as $result) {
    if (!$result['ok']) {
        $failed++;
    }
    printf(
        "%s %s%s\n",
        $result['ok'] ? '[ĐẠT ]' : '[LỖI ]',
        $result['label'],
        $result['detail'] !== '' ? ' — ' . $result['detail'] : ''
    );
}

echo "\n";
if ($failed === 0) {
    echo 'KẾT QUẢ: ' . count($results) . '/' . count($results) . " kiểm tra đạt. Đồ uống và tráng miệng đã sẵn sàng.\n";
    exit(0);
}

echo 'KẾT QUẢ: ' . $failed . '/' . count($results) . " kiểm tra lỗi. Kiểm tra lại migration 007_do_uong_trang_mien.sql và seed.sql.\n";
exit(1);
