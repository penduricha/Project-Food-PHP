
<?php
if (!defined('APP_ENTRY')) {
    http_response_code(404);
    exit;
}

require_permission('menu.view');

$pdo = db();
$maChuoi = 'FBN';
$error = '';

function mon_an_redirect(string $message): never
{
    redirect_to('index.php?page=menu&message=' . rawurlencode($message));
}

function mon_an_duplicate(PDO $pdo, string $maNhom, string $tenMon, ?string $exclude = null): bool
{
    $sql = "SELECT tenMon FROM MonAn WHERE maNhom = ?";
    $params = [$maNhom];

    if ($exclude !== null) {
        $sql .= " AND maMon <> ?";
        $params[] = $exclude;
    }

    $stmt = $pdo->prepare($sql);
    $stmt->execute($params);

    $target = mb_strtolower(preg_replace('/\s+/u', ' ', trim($tenMon)));

    foreach ($stmt->fetchAll() as $row) {
        $existing = mb_strtolower(preg_replace('/\s+/u', ' ', trim($row['tenMon'])));
        if ($existing === $target) {
            return true;
        }
    }

    return false;
}

function mon_an_generate_id(PDO $pdo): string
{
    for ($i = 0; $i < 10; $i++) {
        $id = 'MA' . strtoupper(bin2hex(random_bytes(4)));
        $stmt = $pdo->prepare('SELECT 1 FROM MonAn WHERE maMon = ?');
        $stmt->execute([$id]);

        if (!$stmt->fetchColumn()) {
            return $id;
        }
    }

    throw new RuntimeException('Không thể tạo mã món ăn. Vui lòng thử lại.');
}

/**
 * Gắn món vào thực đơn của mọi chi nhánh đang hoạt động trong chuỗi.
 *
 * POS (modules/goi-mon) và trang thực đơn công khai (modules/thuc-don) chỉ đọc món qua
 * ThucDonChiNhanh. Nếu bỏ qua bước này, món vừa thêm sẽ không xuất hiện ở bất kỳ đâu
 * ngoài màn hình quản lý — đúng lỗi "thêm đồ uống/tráng miệng mà không thấy".
 */
function mon_an_gan_chi_nhanh(PDO $pdo, string $maMon, string $maChuoi): void
{
    $stmt = $pdo->prepare(
        "INSERT IGNORE INTO ThucDonChiNhanh (maChiNhanh, maMon)
         SELECT c.maChiNhanh, ?
         FROM ChiNhanh c
         WHERE c.maChuoi = ? AND c.trangThai = 'HOAT_DONG'"
    );
    $stmt->execute([$maMon, $maChuoi]);
}

// Xử lý thêm, cập nhật và ngừng kinh doanh.
if ($_SERVER['REQUEST_METHOD'] === 'POST') {
    require_permission('menu.manage');
    require_csrf();

    $action = post_text('action');

    // Giữ lại dữ liệu đang nhập dở để hiển thị lại khi có lỗi (nhánh "nhập lại" của SD-19/SD-21).
    $formOld = null;

    if ($action === 'add' || $action === 'update') {
        $formOld = [
            'action'  => $action,
            'maMon'   => trim(post_text('maMon')),
            'maNhom'  => trim(post_text('maNhom')),
            'tenMon'  => trim(post_text('tenMon')),
            'donGia'  => trim(post_text('donGia')),
            'hinhAnh' => trim(post_text('hinhAnh')),
            'moTa'    => trim(post_text('moTa')),
        ];
    }

    try {
        if ($action === 'add' || $action === 'update') {
            $maMon = trim(post_text('maMon'));
            $maNhom = trim(post_text('maNhom'));
            $tenMon = trim(post_text('tenMon'));
            $donGia = trim(post_text('donGia'));
            $hinhAnh = trim(post_text('hinhAnh'));
            $moTa = trim(post_text('moTa'));

            if ($tenMon === '' || mb_strlen($tenMon) > 100) {
                throw new RuntimeException('Tên món không được để trống và tối đa 100 ký tự.');
            }

            if (!preg_match('/^\d{1,16}(\.\d{1,2})?$/', $donGia)) {
                throw new RuntimeException('Đơn giá phải là số không âm, tối đa 2 chữ số thập phân.');
            }

            // Cột MonAn.hinhAnh rộng 1000 ký tự (migration 008) để chứa URL ảnh thật dán từ Google.
            if (mb_strlen($hinhAnh) > 1000 || mb_strlen($moTa) > 500) {
                throw new RuntimeException('Đường dẫn hình ảnh tối đa 1000 ký tự, mô tả tối đa 500 ký tự.');
            }

            // Chuẩn hoá URL hình ảnh: chấp nhận http(s) (copy từ Google Images) hoặc assets/ nội bộ.
            $hinhAnhUrl = dish_image_url($hinhAnh);

            if ($hinhAnh !== '' && $hinhAnhUrl === null) {
                throw new RuntimeException('Đường dẫn hình ảnh phải là URL http(s) ảnh thật (chuột phải ảnh trên Google → “Sao chép địa chỉ hình ảnh”) hoặc đường dẫn assets/ nội bộ; tối đa 1000 ký tự và không chứa khoảng trắng.');
            }

            // Kiểm tra nhóm món còn hoạt động.
            $groupStmt = $pdo->prepare(
                "SELECT maNhom FROM NhomMon
                 WHERE maNhom = ? AND maChuoi = ? AND trangThai = 'HOAT_DONG'"
            );
            $groupStmt->execute([$maNhom, $maChuoi]);

            if (!$groupStmt->fetch()) {
                throw new RuntimeException(
                    'Nhóm món "' . $maNhom . '" không tồn tại hoặc đã ngừng hoạt động. '
                    . 'Hãy chạy php database/migrate.php để áp dụng migration 008.'
                );
            }

            // Khi cập nhật, kiểm tra món có tồn tại.
            if ($action === 'update') {
                if ($maMon === '') {
                    throw new RuntimeException('Mã món không hợp lệ.');
                }

                $checkDish = $pdo->prepare(
                    "SELECT 1
                     FROM MonAn m
                     JOIN NhomMon n ON n.maNhom = m.maNhom
                     WHERE m.maMon = ? AND n.maChuoi = ?"
                );
                $checkDish->execute([$maMon, $maChuoi]);

                if (!$checkDish->fetchColumn()) {
                    throw new RuntimeException('Không tìm thấy món ăn cần cập nhật.');
                }
            }

            // Kiểm tra tên món bị trùng trong cùng nhóm.
            if (mon_an_duplicate(
                $pdo,
                $maNhom,
                $tenMon,
                $action === 'update' ? $maMon : null
            )) {
                throw new RuntimeException('Tên món đã tồn tại trong nhóm món này.');
            }

            if ($action === 'add') {
                $maMon = mon_an_generate_id($pdo);

                // Món và dòng thực đơn chi nhánh phải được ghi cùng một transaction:
                // món không có dòng thực đơn sẽ không bán được ở POS/thực đơn công khai.
                $pdo->beginTransaction();

                try {
                    $stmt = $pdo->prepare(
                        "INSERT INTO MonAn
                        (maMon, maNhom, tenMon, donGia, hinhAnh, moTa)
                        VALUES (?, ?, ?, ?, ?, ?)"
                    );

                    $stmt->execute([
                        $maMon,
                        $maNhom,
                        $tenMon,
                        $donGia,
                        $hinhAnhUrl,
                        $moTa !== '' ? $moTa : null
                    ]);

                    mon_an_gan_chi_nhanh($pdo, $maMon, $maChuoi);
                    $pdo->commit();
                } catch (Throwable $e) {
                    if ($pdo->inTransaction()) {
                        $pdo->rollBack();
                    }

                    throw $e;
                }

                mon_an_redirect('added');
            }

            $stmt = $pdo->prepare(
                "UPDATE MonAn
                 SET maNhom = ?, tenMon = ?, donGia = ?, hinhAnh = ?, moTa = ?
                 WHERE maMon = ?"
            );

            $stmt->execute([
                $maNhom,
                $tenMon,
                $donGia,
                $hinhAnhUrl,
                $moTa !== '' ? $moTa : null,
                $maMon
            ]);

            // Bổ sung dòng thực đơn chi nhánh còn thiếu (ví dụ món nhập tay hoặc dữ liệu cũ).
            mon_an_gan_chi_nhanh($pdo, $maMon, $maChuoi);

            mon_an_redirect('updated');
        }

        if ($action === 'disable') {
            $maMon = trim(post_text('maMon'));

            if ($maMon === '') {
                throw new RuntimeException('Mã món không hợp lệ.');
            }

            $pdo->beginTransaction();

            // Kiểm tra món thuộc chuỗi và tồn tại.
            $check = $pdo->prepare(
                "SELECT m.trangThai
                 FROM MonAn m
                 JOIN NhomMon n ON n.maNhom = m.maNhom
                 WHERE m.maMon = ? AND n.maChuoi = ?
                 FOR UPDATE"
            );
            $check->execute([$maMon, $maChuoi]);
            $dish = $check->fetch();

            if (!$dish) {
                throw new RuntimeException('Không tìm thấy món ăn.');
            }

            if ($dish['trangThai'] === 'NGUNG') {
                throw new RuntimeException('Món ăn đã ngừng kinh doanh.');
            }

            // Ngừng kinh doanh món ăn.
            $stmt = $pdo->prepare(
                "UPDATE MonAn
                 SET trangThai = 'NGUNG'
                 WHERE maMon = ?"
            );
            $stmt->execute([$maMon]);

            // Ngừng bán món tại các chi nhánh.
            $stmt = $pdo->prepare(
                "UPDATE ThucDonChiNhanh
                 SET trangThai = 'TAM_NGUNG'
                 WHERE maMon = ?"
            );
            $stmt->execute([$maMon]);

            $pdo->commit();
            mon_an_redirect('disabled');
        }

        throw new RuntimeException('Thao tác không hợp lệ.');

    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }

        if ($e instanceof PDOException) {
            // PDOException kế thừa RuntimeException nên phải kiểm tra trước.
            error_log('MonAn module (PDO): ' . $e->getMessage());
            $error = 'Không lưu được dữ liệu (mã CSDL ' . $e->getCode() . '). '
                . 'Hãy chạy php database/migrate.php để áp dụng migration 008 rồi thử lại.';
        } elseif ($e instanceof RuntimeException) {
            $error = $e->getMessage();
        } else {
            error_log('MonAn module: ' . $e->getMessage());
            $error = 'Có lỗi xảy ra khi xử lý dữ liệu. Vui lòng thử lại.';
        }
    }
}

// Thông báo thao tác.
$messages = [
    'added' => 'Thêm món ăn thành công.',
    'updated' => 'Cập nhật món ăn thành công.',
    'disabled' => 'Đã ngừng kinh doanh món ăn.'
];

$messageKey = is_string($_GET['message'] ?? null) ? $_GET['message'] : '';
$success = $messages[$messageKey] ?? '';

// Lấy nhóm món.
$groupStmt = $pdo->prepare(
    "SELECT maNhom, tenNhom
     FROM NhomMon
     WHERE maChuoi = ? AND trangThai = 'HOAT_DONG'
     ORDER BY CASE maNhom WHEN 'KHAI_VI' THEN 1 WHEN 'MON_CHINH' THEN 2
                  WHEN 'TRANG_MIEN' THEN 3 WHEN 'DO_UONG' THEN 4 ELSE 99 END, tenNhom"
);
$groupStmt->execute([$maChuoi]);
$groups = $groupStmt->fetchAll();

// Thiếu nhóm món (thường do chưa chạy migration 007/008) thì CRUD không thể chọn nhóm.
$missingCoreGroups = array_values(array_diff(
    ['KHAI_VI', 'MON_CHINH', 'TRANG_MIEN', 'DO_UONG'],
    array_column($groups, 'maNhom')
));

// Số món theo từng nhóm (không phụ thuộc bộ lọc đang xem) để hiển thị trên tab.
$countStmt = $pdo->prepare(
    "SELECT n.maNhom, COUNT(m.maMon) AS soMon
     FROM NhomMon n
     LEFT JOIN MonAn m ON m.maNhom = n.maNhom
     WHERE n.maChuoi = ? AND n.trangThai = 'HOAT_DONG'
     GROUP BY n.maNhom"
);
$countStmt->execute([$maChuoi]);
$groupCounts = [];
foreach ($countStmt->fetchAll() as $countRow) {
    $groupCounts[$countRow['maNhom']] = (int)$countRow['soMon'];
}
$allDishCount = array_sum($groupCounts);

// Tìm kiếm và lọc nhóm món.
$keyword = trim(is_string($_GET['q'] ?? null) ? $_GET['q'] : '');
$selectedGroup = trim(is_string($_GET['group'] ?? null) ? $_GET['group'] : '');

$sql = "SELECT m.maMon, m.tenMon, m.donGia, m.hinhAnh, m.moTa,
               m.trangThai, m.trangThaiDinhMuc,
               n.tenNhom, n.maNhom
        FROM MonAn m
        JOIN NhomMon n ON n.maNhom = m.maNhom
        WHERE n.maChuoi = ?";

$params = [$maChuoi];

if ($keyword !== '') {
    $sql .= " AND (m.maMon LIKE ? OR m.tenMon LIKE ?)";
    $params[] = '%' . $keyword . '%';
    $params[] = '%' . $keyword . '%';
}

if ($selectedGroup !== '') {
    $sql .= " AND m.maNhom = ?";
    $params[] = $selectedGroup;
}

$sql .= " ORDER BY m.trangThai ASC,
              CASE n.maNhom WHEN 'KHAI_VI' THEN 1 WHEN 'MON_CHINH' THEN 2
                   WHEN 'TRANG_MIEN' THEN 3 WHEN 'DO_UONG' THEN 4 ELSE 99 END, m.tenMon";

$listStmt = $pdo->prepare($sql);
$listStmt->execute($params);
$dishes = $listStmt->fetchAll();

// Xem chi tiết món ăn.
$detail = null;
$detailId = trim(is_string($_GET['detail'] ?? null) ? $_GET['detail'] : '');

if ($detailId !== '') {
    $stmt = $pdo->prepare(
        "SELECT m.*, n.tenNhom
         FROM MonAn m
         JOIN NhomMon n ON n.maNhom = m.maNhom
         WHERE m.maMon = ? AND n.maChuoi = ?"
    );
    $stmt->execute([$detailId, $maChuoi]);
    $detail = $stmt->fetch() ?: null;
}

$canManage = can('menu.manage');

// Lấy món cần cập nhật.
$editDish = null;
$editId = trim(is_string($_GET['edit'] ?? null) ? $_GET['edit'] : '');

// Khi POST lỗi, mở lại form với đúng dữ liệu đang nhập dở.
$formValues = null;

if (isset($formOld) && is_array($formOld)) {
    $formValues = $formOld;

    if ($formValues['action'] === 'add') {
        $editId = '';
    } else {
        $editId = $formValues['maMon'];
    }
}

if ($editId !== '' && $canManage) {
    $stmt = $pdo->prepare(
        "SELECT m.*
         FROM MonAn m
         JOIN NhomMon n ON n.maNhom = m.maNhom
         WHERE m.maMon = ? AND n.maChuoi = ?"
    );
    $stmt->execute([$editId, $maChuoi]);
    $editDish = $stmt->fetch() ?: null;
}

// Chỉ mở form khi người dùng chọn thêm hoặc cập nhật (hoặc quay lại form sau lỗi).
$addMode = ($_GET['add'] ?? '') === '1';

if ($formValues !== null) {
    $addMode = $formValues['action'] === 'add';
}

$showForm = $addMode || $editId !== '';

// Form đang ở chế độ nào: thêm hay cập nhật (ưu tiên dữ liệu nhập dở sau lỗi).
$isEdit = $formValues !== null ? $formValues['action'] === 'update' : $editDish !== null;

// Giá trị hiển thị trong form: ưu tiên dữ liệu nhập dở, sau đó dữ liệu trong DB.
$formValue = static function (string $key) use ($formValues, $editDish): string {
    $source = $formValues ?? ($editDish !== null ? [
        'maNhom'  => $editDish['maNhom'] ?? '',
        'tenMon'  => $editDish['tenMon'] ?? '',
        'donGia'  => (string)($editDish['donGia'] ?? ''),
        'hinhAnh' => $editDish['hinhAnh'] ?? '',
        'moTa'    => $editDish['moTa'] ?? '',
    ] : []);

    return (string)($source[$key] ?? '');
};
?>

<div class="screen-content menu-management">

    <div class="section-head">
        <div>
            <span class="eyebrow accent">THỰC ĐƠN TOÀN CHUỖI</span>
            <h2 class="title title-md">Danh sách món ăn</h2>
        </div>

        <div class="management-actions">
            <a class="btn btn-secondary"
               href="<?= e(page_url('thuc-don')) ?>" target="_blank" rel="noopener">
                Xem thực đơn công khai ↗
            </a>

            <?php if ($canManage): ?>
                <a href="<?= e(page_url('menu')) ?>&add=1#form-mon-an"
                   class="btn btn-primary">
                    + Thêm món ăn
                </a>
            <?php endif; ?>
        </div>
    </div>

    <?php if ($success !== ''): ?>
        <div class="success-banner"><?= e($success) ?></div>
    <?php endif; ?>

    <?php if ($error !== ''): ?>
        <div class="alert-box"><?= e($error) ?></div>
    <?php endif; ?>

    <?php if ($missingCoreGroups): ?>
        <div class="alert-box">
            Cơ sở dữ liệu còn thiếu nhóm món: <strong><?= e(implode(', ', $missingCoreGroups)) ?></strong>.
            Đồ uống/tráng miệng cần migration 007 và 008 — chạy
            <code>php database/migrate.php</code> (Docker: <code>docker compose exec -T app php database/migrate.php</code>)
            rồi tải lại trang.
        </div>
    <?php endif; ?>

    <?php if ($detailId !== ''): ?>
        <div class="card" style="padding:20px;margin-bottom:20px;">
            <h3>Chi tiết món ăn</h3>

            <?php if ($detail): ?>
                <?php $detailImage = dish_image_url($detail['hinhAnh'] ?? null); ?>
                <div class="dish-detail-visual">
                    <?= dish_thumb_html($detail['tenMon'], $detail['hinhAnh'] ?? null, 'dish-detail-thumb') ?>
                </div>
                <p><strong>Mã món:</strong> <?= e($detail['maMon']) ?></p>
                <p><strong>Tên món:</strong> <?= e($detail['tenMon']) ?></p>
                <p><strong>Nhóm món:</strong> <?= e($detail['tenNhom']) ?></p>
                <p><strong>Đơn giá:</strong> <?= number_format((float)$detail['donGia'], 0, ',', '.') ?>đ</p>
                <p><strong>Mô tả:</strong> <?= e($detail['moTa'] ?? '') ?></p>
                <p><strong>Hình ảnh:</strong>
                    <?php if ($detailImage !== null): ?>
                        <a href="<?= e($detailImage) ?>" target="_blank" rel="noopener noreferrer nofollow"><?= e($detail['hinhAnh']) ?></a>
                    <?php elseif (!empty($detail['hinhAnh'])): ?>
                        <?= e($detail['hinhAnh']) ?> <small>(đường dẫn không hợp lệ)</small>
                    <?php else: ?>
                        Chưa có
                    <?php endif; ?>
                </p>
                <p><strong>Định mức nguyên vật liệu:</strong> <?= e($detail['trangThaiDinhMuc']) ?></p>
                <p><strong>Trạng thái:</strong> <?= e($detail['trangThai']) ?></p>

                <?php if ($canManage): ?>
                    <a class="btn btn-primary"
                       href="<?= e(page_url('menu')) ?>&edit=<?= rawurlencode($detail['maMon']) ?>">
                        Cập nhật món ăn
                    </a>
                <?php endif; ?>
            <?php else: ?>
                <p>Không tìm thấy món ăn.</p>
            <?php endif; ?>

            <a class="btn btn-ghost" href="<?= e(page_url('menu')) ?>">
                Quay lại danh sách
            </a>
        </div>
    <?php endif; ?>

    <div class="catalog">
        <div class="catalog-tools">

            <form method="get" action="index.php" class="search-wide">
                <input type="hidden" name="page" value="menu">
                <input class="control" type="text" name="q"
                       value="<?= e($keyword) ?>"
                       placeholder="Tìm món ăn, mã món...">
                <button type="submit" class="btn btn-primary">
                    Tìm kiếm
                </button>
            </form>

            <div class="category-tabs">
                <a class="btn <?= $selectedGroup === '' ? 'btn-primary' : 'btn-ghost' ?>"
                   href="<?= e(page_url('menu')) ?>">
                    Tất cả (<?= $allDishCount ?>)
                </a>

                <?php foreach ($groups as $group): ?>
                    <a class="btn <?= $selectedGroup === $group['maNhom'] ? 'btn-primary' : 'btn-ghost' ?>"
                       href="<?= e(page_url('menu')) ?>&group=<?= rawurlencode($group['maNhom']) ?>">
                        <?= e($group['tenNhom']) ?> (<?= $groupCounts[$group['maNhom']] ?? 0 ?>)
                    </a>
                <?php endforeach; ?>
            </div>
        </div>

        <div class="menu-grid">
            <?php if (!$dishes): ?>
                <div class="card" style="padding:20px;">
                    Không tìm thấy món ăn phù hợp.
                </div>
            <?php endif; ?>

            <?php foreach ($dishes as $dish): ?>
                <div class="card menu-card <?= $dish['trangThai'] === 'NGUNG' ? 'disabled-card' : '' ?>">

                    <?= dish_thumb_html($dish['tenMon'], $dish['hinhAnh'] ?? null) ?>

                    <div class="menu-info">

                        <?php if ($dish['trangThai'] === 'HOAT_DONG'): ?>
                            <span class="badge badge-success">Đang kinh doanh</span>
                        <?php else: ?>
                            <span class="badge badge-danger">Ngừng kinh doanh</span>
                        <?php endif; ?>

                        <strong style="display:block; white-space:normal; overflow:visible; overflow-wrap:anywhere; word-break:normal; line-height:1.5;">
                            <?= e($dish['tenMon']) ?>
                        </strong>

                        <span><?= e($dish['tenNhom']) ?></span>

                        <b><?= number_format((float)$dish['donGia'], 0, ',', '.') ?>đ</b>

                        <small><?= e($dish['maMon']) ?></small>

                        <a class="btn btn-ghost"
                           href="<?= e(page_url('menu')) ?>&detail=<?= rawurlencode($dish['maMon']) ?>">
                            Xem chi tiết
                        </a>

                        <?php if ($canManage): ?>
                            <a class="btn btn-secondary"
                               href="<?= e(page_url('menu')) ?>&edit=<?= rawurlencode($dish['maMon']) ?>">
                                Cập nhật
                            </a>

                            <?php if ($dish['trangThai'] === 'HOAT_DONG'): ?>
                                <form method="post"
                                      onsubmit="return confirm('Bạn có chắc muốn ngừng kinh doanh món này?');">
                                    <?= csrf_input() ?>
                                    <input type="hidden" name="action" value="disable">
                                    <input type="hidden" name="maMon" value="<?= e($dish['maMon']) ?>">
                                    <button type="submit" class="btn btn-danger">
                                        Ngừng kinh doanh
                                    </button>
                                </form>
                            <?php endif; ?>
                        <?php endif; ?>

                    </div>
                </div>
            <?php endforeach; ?>
        </div>
    </div>

    <?php if ($canManage && $showForm): ?>
        <div class="card" id="form-mon-an" style="padding:20px;margin-top:24px;">

            <h3><?= $isEdit ? 'Cập nhật món ăn' : 'Thêm món ăn mới' ?></h3>

            <?php if ($editId !== '' && !$editDish && $formValues === null): ?>
                <p>Không tìm thấy món ăn cần cập nhật.</p>
            <?php else: ?>

                <form method="post">
                    <?= csrf_input() ?>

                    <input type="hidden" name="action"
                           value="<?= $isEdit ? 'update' : 'add' ?>">

                    <?php if ($isEdit): ?>
                        <input type="hidden" name="maMon"
                               value="<?= e($formValues['maMon'] ?? ($editDish['maMon'] ?? '')) ?>">
                    <?php endif; ?>

                    <div class="form-grid">

                        <div class="field">
                            <label class="field-label" for="tenMon">Tên món ăn</label>
                            <input class="control" type="text" name="tenMon" id="tenMon"
                                   maxlength="100" required
                                   value="<?= e($formValue('tenMon')) ?>">
                        </div>

                        <div class="field">
                            <label class="field-label" for="maNhom">Nhóm món</label>
                            <select class="control" name="maNhom" id="maNhom" required>
                                <option value="">-- Chọn nhóm món --</option>

                                <?php foreach ($groups as $group): ?>
                                    <option value="<?= e($group['maNhom']) ?>"
                                        <?= $formValue('maNhom') === $group['maNhom'] ? 'selected' : '' ?>>
                                        <?= e($group['tenNhom']) ?>
                                    </option>
                                <?php endforeach; ?>

                            </select>
                        </div>

                        <div class="field">
                            <label class="field-label" for="donGia">Đơn giá (VNĐ)</label>
                            <input class="control" type="number" name="donGia" id="donGia"
                                   min="0" step="0.01" required
                                   value="<?= e($formValue('donGia')) ?>">
                        </div>

                        <div class="field">
                            <label class="field-label" for="hinhAnh">Đường dẫn hình ảnh (nếu có)</label>
                            <input class="control" type="text" name="hinhAnh" id="hinhAnh"
                                   maxlength="1000" inputmode="url"
                                   placeholder="https://... (copy image address từ Google Images)"
                                   value="<?= e($formValue('hinhAnh')) ?>"
                                   data-dish-image-input>
                            <div class="hinh-anh-tools">
                                <a class="btn btn-secondary btn-compact" data-google-image-search
                                   href="https://www.google.com/search?tbm=isch&amp;q=<?= rawurlencode($formValue('tenMon') !== '' ? $formValue('tenMon') . ' món ăn' : 'món ăn') ?>"
                                   target="_blank" rel="noopener noreferrer">
                                    Tìm ảnh trên Google ↗
                                </a>
                                <span class="muted">Mở Google Images → chuột phải vào ảnh → “Sao chép địa chỉ hình ảnh” → dán vào ô trên.</span>
                            </div>
                            <div class="dish-image-preview" data-dish-image-preview aria-live="polite"></div>
                        </div>

                        <div class="field">
                            <label class="field-label" for="moTa">Mô tả</label>
                            <textarea class="control textarea" name="moTa" id="moTa"
                                      maxlength="500"><?= e($formValue('moTa')) ?></textarea>
                        </div>

                    </div>

                    <div class="modal-actions">
                        <button type="submit" class="btn btn-primary">
                            <?= $isEdit ? 'Lưu cập nhật' : 'Thêm món ăn' ?>
                        </button>

                        <a href="<?= e(page_url('menu')) ?>" class="btn btn-ghost">
                            Hủy
                        </a>
                    </div>

                </form>

            <?php endif; ?>
        </div>
    <?php endif; ?>

</div>

<?php if ($formValues !== null): ?>
<script>document.getElementById('form-mon-an')?.scrollIntoView({ block: 'start' });</script>
<?php endif; ?>
