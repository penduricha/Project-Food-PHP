# Đồ uống và tráng miệng

Bổ sung hai nhóm thực đơn còn thiếu của chuỗi F&B Nodes (**Đồ uống**, **Tráng miệng**) vào phần món ăn đã có, dùng đúng baseline database V2 (32 sequence, 30 bảng nghiệp vụ + 2 bảng kỹ thuật). Không thêm bảng mới, không đổi khóa hay hợp đồng dữ liệu của các module khác.

## 1. Phạm vi

| Hạng mục | Nội dung |
|---|---|
| Danh mục món (SD-19/SD-20) | Nhóm `DO_UONG`, `TRANG_MIEN`; 8 món đồ uống `DU001-DU008`, 8 món tráng miệng `TM001-TM008` |
| Thực đơn chi nhánh | Bật bán tại mọi chi nhánh `HOAT_DONG` của chuỗi qua `ThucDonChiNhanh` |
| Định mức NVL (SD-22) | 14 nguyên liệu pha chế/làm bánh `NVL009-NVL022`; định mức minh họa cho 5 món |
| Gọi món (SD-25/SD-26) | POS đọc chung `MonAn` + `ThucDonChiNhanh` nên đồ uống/tráng miệng gọi món và gửi bếp được ngay, không cần sửa API |
| Cổng khách hàng | Trang mới `index.php?page=thuc-don` xem thực đơn công khai, không cần đăng nhập |

Ngoài phạm vi (chưa làm, ghi lại để tránh hiểu nhầm là đã có): trạm bar riêng trên màn hình bếp, tùy chọn size/đá/đường, topping, quản lý tồn kho theo ly và báo cáo doanh thu theo nhóm món. Các phần này cần sequence riêng trước khi lập trình.

## 2. Thay đổi database

Migration mới: `database/migrations/007_do_uong_trang_mien.sql` (chạy sau 006, không sửa migration cũ) và
`database/migrations/008_anh_that_do_uong_trang_mien.sql` (ảnh thật + nới cột ảnh + vá luồng CRUD).

1. `INSERT IGNORE` chuỗi `FBN` để migration áp dụng được cả trên database trống lẫn database đang chạy.
2. `NhomMon`: `DO_UONG` (Đồ uống), `TRANG_MIEN` (Tráng miệng) kèm mô tả.
3. `NguyenVatLieu`: 14 nguyên liệu pha chế/làm bánh, đơn vị kg/lit/quả.
4. `MonAn`: 16 món, giá niêm yết 35.000đ–65.000đ, mô tả ngắn; ảnh được migration 008 thay bằng **ảnh thật** (URL Wikimedia Commons).
5. `ThucDonChiNhanh`: bật `DANG_BAN` cho mọi chi nhánh `HOAT_DONG`.
6. `DinhMucNVL`: định mức cho `DU001`, `DU003`, `DU008`, `TM001`, `TM008`; cập nhật `trangThaiDinhMuc='DA_CO'` tương ứng.

Toàn bộ câu lệnh là `INSERT IGNORE`/`UPDATE` có điều kiện nên **chạy lại không nhân đôi dữ liệu** và không ghi đè giá, ảnh, trạng thái mà quản lý đã sửa trên database vận hành. `database/seed.sql` vẫn giữ vai trò dữ liệu mẫu cho 6 món ăn và danh mục chi nhánh; `setup.php` chạy migration trước rồi mới seed, nên database trống vẫn có đủ đồ uống/tráng miệng và được bật bán tại 3 chi nhánh.

### Bảng giá mẫu

| Mã | Nhóm | Tên món | Giá |
|---|---|---|---|
| DU001 | Đồ uống | Cà phê sữa đá | 35.000đ |
| DU002 | Đồ uống | Bạc xỉu | 42.000đ |
| DU003 | Đồ uống | Trà đào cam sả | 55.000đ |
| DU004 | Đồ uống | Trà sen vàng | 49.000đ |
| DU005 | Đồ uống | Nước ép cam tươi | 59.000đ |
| DU006 | Đồ uống | Sinh tố bơ | 65.000đ |
| DU007 | Đồ uống | Soda chanh dây | 55.000đ |
| DU008 | Đồ uống | Nước dừa tươi | 45.000đ |
| TM001 | Tráng miệng | Bánh flan trứng | 35.000đ |
| TM002 | Tráng miệng | Chè ba màu | 35.000đ |
| TM003 | Tráng miệng | Chè khúc bạch | 45.000đ |
| TM004 | Tráng miệng | Kem dừa trái | 55.000đ |
| TM005 | Tráng miệng | Panna cotta chanh dây | 49.000đ |
| TM006 | Tráng miệng | Bánh chuối nướng | 45.000đ |
| TM007 | Tráng miệng | Tàu hũ nước đường | 35.000đ |
| TM008 | Tráng miệng | Xôi xoài | 59.000đ |

### Ảnh thật cho 16 món

Migration 008 thay toàn bộ ảnh vẽ SVG bằng ảnh chụp thật lấy từ Wikimedia Commons. Mỗi ảnh dùng URL thumbnail 330px
(URL dài nhất 244 ký tự), cột `MonAn.hinhAnh` được nới từ 255 lên **1000 ký tự** để chấp nhận cả URL dán trực tiếp
từ Google Images. Ảnh tải lỗi sẽ tự ẩn và hiện chữ cái đại diện (xem `dish_thumb_html()`), giao diện không vỡ.

| Mã | Tên món | Tập tin Wikimedia Commons | Tác giả | Giấy phép |
|---|---|---|---|---|
| DU001 | Cà phê sữa đá | `Ca Phe Sua Da.jpg` | Clarin | CC BY 2.5 |
| DU002 | Bạc xỉu | `A small cup of coffee.JPG` | Julius Schorzman | CC BY-SA 2.0 |
| DU003 | Trà đào cam sả | `Peach iced tea with orange slices.jpg` | Baoothersks | CC BY-SA 4.0 |
| DU004 | Trà sen vàng | `Tra sen - Vietnamese Lotus Tea.JPG` | VuThiAnh | Public domain |
| DU005 | Nước ép cam tươi | `Orange juice 1 edit1.jpg` | USDA / Arad | Public domain |
| DU006 | Sinh tố bơ | `Avocado lamaw, Philippines 04.jpg` | Obsidian Soul | CC0 |
| DU007 | Soda chanh dây | `Cocktail of passion fruit juice and watermelon juice in a glass.jpg` | B722N | CC BY-SA 4.0 |
| DU008 | Nước dừa tươi | `Tender coconut 3.jpg` | Raksha.1234 | CC BY-SA 4.0 |
| TM001 | Bánh flan trứng | `Homemade Flan.jpg` | Cary Bass | CC BY-SA 2.5 |
| TM002 | Chè ba màu | `Chè bà ba.jpg` (chè ba màu miền Nam, cùng nhóm ba màu) | Zxcvasdfqwer888 | CC BY-SA 3.0 |
| TM003 | Chè khúc bạch | `Chè khúc bạch ở quán Thảo Vy 2020 09 06.jpg` | Phương Huy | CC BY-SA 4.0 |
| TM004 | Kem dừa trái | `Mint and coconut ice cream.jpg` | Lyndadelz | CC BY-SA 4.0 |
| TM005 | Panna cotta chanh dây | `Panna Cotta with cream and garnish.jpg` | hiro | CC BY-SA 2.0 |
| TM006 | Bánh chuối nướng | `Banana cake slices.jpg` | ProjectManhattan | CC BY-SA 3.0 |
| TM007 | Tàu hũ nước đường | `Peanut Douhua.jpg` | Battlesnake1 | CC0 |
| TM008 | Xôi xoài | `Mango sticy rice (3859549574).jpg` | Dennis Wong | CC BY 2.0 |

Quản lý có thể thay ảnh bằng ô “Đường dẫn hình ảnh” trong màn hình **Quản lý món ăn**: dán URL http(s) của ảnh thật
(chuột phải ảnh trên Google → “Sao chép địa chỉ hình ảnh”) hoặc dùng đường dẫn `assets/...` nội bộ.

### Vá lỗi CRUD (migration 008 + `modules/mon-an/index.php`)

Bản trước có 3 điểm làm thao tác thêm/sửa/ngừng kinh doanh đồ uống – tráng miệng "không ăn":

1. Món thêm mới chỉ ghi vào `MonAn`, **không** ghi `ThucDonChiNhanh`, nên không xuất hiện ở POS và trang thực đơn công khai.
   Nay `mon_an_gan_chi_nhanh()` gắn món vào mọi chi nhánh `HOAT_DONG` ngay trong cùng transaction với lệnh INSERT.
2. Cột `hinhAnh` chỉ 255 ký tự, URL ảnh Google thường dài hơn nên bị từ chối. Nay cột 1000 ký tự, validate và thông báo lỗi cập nhật theo.
3. Thiếu nhóm `DO_UONG`/`TRANG_MIEN` (chưa chạy migration) chỉ báo lỗi chung. Nay trang quản lý hiện cảnh báo rõ nhóm nào thiếu và lệnh cần chạy.

Ngoài ra lỗi `PDOException` được log lại và hiển thị kèm mã CSDL để dễ chẩn đoán thay vì thông báo chung chung.

## 3. Thay đổi giao diện

### Trang thực đơn công khai — `index.php?page=thuc-don`

- Khai báo `'public' => true` trong `config/pages.php`; `page_is_public()` trong `includes/functions.php` là nguồn duy nhất để `index.php`, `includes/auth.php`, `layouts/footer.php` và `login.php` nhận biết trang khách. Không còn danh sách `['booking','tracking']` rải rác.
- Truy vấn `MonAn` + `NhomMon` + `ThucDonChiNhanh` + `ChiNhanh`, chỉ hiển thị món `HOAT_DONG`, nhóm `HOAT_DONG`, đang bán tại chi nhánh `HOAT_DONG`.
- Bộ lọc `?nhom=DO_UONG|TRANG_MIEN|KHAI_VI|MON_CHINH`, tìm kiếm `?q=` theo tên/mô tả (đã escape `%` `_`), phân trang không cần vì thực đơn nhỏ.
- Hiển thị giá thấp nhất trong các chi nhánh (`COALESCE(giaBan, donGia)`) và số chi nhánh đang bán.
- Hai thẻ “Bộ sưu tập” dẫn nhanh tới Đồ uống và Tráng miệng; CTA đặt bàn ở cuối trang.
- Dùng lại header/footer khách (`layouts/customer-shell.php`), CSS riêng `assets/css/thuc-don.css`; trang không nạp sidebar quản trị.

### Quản lý món ăn — `index.php?page=menu`

- Tab nhóm món hiển thị số món: `Đồ uống (8)`, `Tráng miệng (8)`.
- Danh sách sắp theo thứ tự phục vụ Khai vị → Món chính → Tráng miệng → Đồ uống thay vì theo mã nhóm.
- Thêm nút **Xem thực đơn công khai** mở tab mới.
- Form thêm/cập nhật món dùng chung: chọn nhóm Đồ uống/Tráng miệng, nhập giá, mô tả, ảnh.

### POS gọi món — `index.php?page=pos`

- Tab nhóm và danh sách món sắp cùng thứ tự trên; món đồ uống/tráng miệng gửi bếp qua luồng `send_kitchen` hiện có (kiểm tra `MonAn`, `NhomMon`, `ThucDonChiNhanh` như món ăn).

## 4. Chạy và kiểm tra

### Laragon

```bash
php database/migrate.php        # áp dụng 007, 008 (và các migration còn thiếu)
php database/setup.php          # nếu là máy mới: tạo DB + seed + tài khoản demo
php database/verify_do_uong.php # kiểm tra chỉ đọc: nhóm, 16 món, ảnh, chi nhánh, định mức
```

Mở `http://localhost/restaurant-chain/index.php?page=thuc-don` để xem trang khách, `index.php?page=menu` để quản lý, `index.php?page=pos` để gọi món.

### Docker (không cần Laragon, không dùng .env)

```bash
sh docker-demo.sh
```

Script tự build image, chạy migration 001 → 008, setup + seed, **kiểm tra dữ liệu đồ uống/tráng miệng**, mở khóa đăng nhập và in sẵn URL thực đơn. Cấu hình MySQL/PHP nằm trong `docker-compose.yml` và biến môi trường của compose; dự án không cần tệp `.env`.

```bash
docker compose exec -T app php database/verify_do_uong.php
docker compose exec -T db mysql -uroot -pfbn_demo_root restaurant_chain_scope_v2 \
  -e "SELECT n.tenNhom, COUNT(*) soMon FROM MonAn m JOIN NhomMon n ON n.maNhom=m.maNhom WHERE n.maNhom IN ('DO_UONG','TRANG_MIEN') GROUP BY n.maNhom;"
```

### Kết quả mong đợi

`verify_do_uong.php` in các dòng `[ĐẠT ]` (13 kiểm tra khi có đủ 3 chi nhánh) và kết thúc bằng `KẾT QUẢ: 13/13 kiểm tra đạt`. Nếu có dòng `[LỖI ]`:

| Thông báo | Cách xử lý |
|---|---|
| Nhóm Đồ uống/Tráng miệng chưa có | Chạy `php database/migrate.php` (hoặc `sh docker-demo.sh`) |
| Thiếu món / thiếu ảnh | Chạy `php database/migrate.php` (cần 007 và 008) rồi `php database/verify_do_uong.php` |
| Món chưa bán tại đủ chi nhánh | Chạy lại setup/seed hoặc kiểm tra `ThucDonChiNhanh` |
| Món `DA_CO` thiếu định mức | Kiểm tra `DinhMucNVL` sau migration 007 |

## 5. Quy ước khi mở rộng

- Không sửa migration 001→008 đã chia sẻ; thay đổi tiếp theo tạo `009_*.sql`.
- Mã món mới giữ tiền tố `DU` (đồ uống) hoặc `TM` (tráng miệng) và duy nhất trong `MonAn`.
- Muốn ngừng bán: dùng chức năng **Ngừng kinh doanh** trong module món ăn (cập nhật `MonAn.trangThai` và `ThucDonChiNhanh.trangThai`), không xóa dòng để giữ lịch sử đơn.
- Giá theo chi nhánh: ghi `ThucDonChiNhanh.giaBan`; để `NULL` thì dùng giá niêm yết `MonAn.donGia`.
- Trang khách mới: thêm `'public' => true` trong `config/pages.php` và dùng `page_is_public()` khi cần kiểm tra; không hard-code danh sách trang công khai.
