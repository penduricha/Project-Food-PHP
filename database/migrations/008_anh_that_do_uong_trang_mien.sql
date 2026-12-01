-- 008: Ảnh thật cho đồ uống/tráng miệng, nới cột hinhAnh và bảo đảm CRUD món mới hiển thị.
--
-- Bối cảnh: migration 007 tạo nhóm/món đồ uống và tráng miệng nhưng dùng ảnh minh hoạ SVG
-- (assets/images/menu/*.svg). Yêu cầu nghiệp vụ: ảnh món phải là ảnh thật, tham chiếu từ
-- Google Images / Wikimedia Commons. Đồng thời cột MonAn.hinhAnh chỉ rộng 255 ký tự nên
-- nhiều URL ảnh dán trực tiếp từ Google Images bị từ chối khi thêm/sửa món.
--
-- Migration này:
--   1) Nới MonAn.hinhAnh lên 1000 ký tự để nhận URL ảnh thật dài.
--   2) Bảo đảm 2 nhóm DO_UONG/TRANG_MIEN tồn tại và đang HOAT_DONG (CRUD thêm/sửa món cần).
--   3) Thay 16 ảnh SVG bằng ảnh thật (Wikimedia Commons, có ghi nguồn/giấy phép).
--   4) Bổ sung dòng ThucDonChiNhanh còn thiếu để món hiện trên thực đơn công khai và POS.
--
-- An toàn khi chạy lại: ALTER MODIFY idempotent; UPDATE ảnh chỉ áp dụng cho bản ghi còn dùng
-- ảnh SVG/để trống nên không ghi đè ảnh người dùng đã chọn; INSERT IGNORE không nhân bản dòng.

ALTER TABLE MonAn MODIFY COLUMN hinhAnh VARCHAR(1000) NULL;

INSERT IGNORE INTO NhomMon (maNhom, maChuoi, tenNhom, moTa) VALUES
('DO_UONG','FBN','Đồ uống','Cà phê, trà, nước ép, sinh tố và đồ uống giải khát'),
('TRANG_MIEN','FBN','Tráng miệng','Bánh, chè, kem và món ngọt dùng sau bữa ăn');

UPDATE NhomMon SET trangThai = 'HOAT_DONG' WHERE maChuoi = 'FBN' AND maNhom IN ('DO_UONG','TRANG_MIEN');

-- Ảnh thật cho 8 món đồ uống và 8 món tráng miệng.
-- Nguồn: Wikimedia Commons — đường dẫn thumbnail 330px, xem trang mô tả tập tin để biết giấy phép.
-- DU001: Ca Phe Sua Da — Clarin — CC BY 2.5
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/e/ec/Ca_Phe_Sua_Da.jpg/330px-Ca_Phe_Sua_Da.jpg' WHERE maMon='DU001' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU002: A small cup of coffee — Julius Schorzman — CC BY-SA 2.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/4/45/A_small_cup_of_coffee.JPG/330px-A_small_cup_of_coffee.JPG' WHERE maMon='DU002' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU003: Peach iced tea with orange slices — Baoothersks — CC BY-SA 4.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/6/6b/Peach_iced_tea_with_orange_slices.jpg/330px-Peach_iced_tea_with_orange_slices.jpg' WHERE maMon='DU003' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU004: Tra sen - Vietnamese Lotus Tea — VuThiAnh — Public domain
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/b/b4/Tra_sen_-_Vietnamese_Lotus_Tea.JPG/330px-Tra_sen_-_Vietnamese_Lotus_Tea.JPG' WHERE maMon='DU004' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU005: Orange juice 1 edit1 — USDA / Arad — Public domain
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/6/67/Orange_juice_1_edit1.jpg/330px-Orange_juice_1_edit1.jpg' WHERE maMon='DU005' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU006: Avocado lamaw, Philippines 04 — Obsidian Soul — CC0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/e/e8/Avocado_lamaw_%28Avocado_in_milk_and_sugar%2C_chilled_or_with_ice%29%2C_Philippines_04.jpg/330px-Avocado_lamaw_%28Avocado_in_milk_and_sugar%2C_chilled_or_with_ice%29%2C_Philippines_04.jpg' WHERE maMon='DU006' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU007: Cocktail of passion fruit juice and watermelon juice in a glass — B722N — CC BY-SA 4.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/1/14/Cocktail_of_passion_fruit_juice_and_watermelon_juice_in_a_glass.jpg/330px-Cocktail_of_passion_fruit_juice_and_watermelon_juice_in_a_glass.jpg' WHERE maMon='DU007' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- DU008: Tender coconut 3 — Raksha.1234 — CC BY-SA 4.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/c/ce/Tender_coconut_3.jpg/330px-Tender_coconut_3.jpg' WHERE maMon='DU008' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM001: Homemade Flan — Cary Bass — CC BY-SA 2.5
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/4/43/Homemade_Flan.jpg/330px-Homemade_Flan.jpg' WHERE maMon='TM001' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM002: Chè bà ba — Zxcvasdfqwer888 — CC BY-SA 3.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/c/c3/Ch%C3%A8_b%C3%A0_ba.jpg/330px-Ch%C3%A8_b%C3%A0_ba.jpg' WHERE maMon='TM002' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM003: Chè khúc bạch ở quán Thảo Vy 2020 09 06 — Phương Huy — CC BY-SA 4.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/6/68/Ch%C3%A8_kh%C3%BAc_b%E1%BA%A1ch_%E1%BB%9F_qu%C3%A1n_Th%E1%BA%A3o_Vy_2020_09_06.jpg/330px-Ch%C3%A8_kh%C3%BAc_b%E1%BA%A1ch_%E1%BB%9F_qu%C3%A1n_Th%E1%BA%A3o_Vy_2020_09_06.jpg' WHERE maMon='TM003' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM004: Mint and coconut ice cream — Lyndadelz — CC BY-SA 4.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/9/90/Mint_and_coconut_ice_cream.jpg/330px-Mint_and_coconut_ice_cream.jpg' WHERE maMon='TM004' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM005: Panna Cotta with cream and garnish — hiro — CC BY-SA 2.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/8/80/Panna_Cotta_with_cream_and_garnish.jpg/330px-Panna_Cotta_with_cream_and_garnish.jpg' WHERE maMon='TM005' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM006: Banana cake slices — ProjectManhattan — CC BY-SA 3.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/2/2e/Banana_cake_slices.jpg/330px-Banana_cake_slices.jpg' WHERE maMon='TM006' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM007: Peanut Douhua — Battlesnake1 — CC0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/1/13/Peanut_Douhua.jpg/330px-Peanut_Douhua.jpg' WHERE maMon='TM007' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- TM008: Mango sticy rice (3859549574) — Dennis Wong — CC BY 2.0
UPDATE MonAn SET hinhAnh='https://thumb.wikimedia.org/wikipedia/commons/thumb/5/5d/Mango_sticy_rice_%283859549574%29.jpg/330px-Mango_sticy_rice_%283859549574%29.jpg' WHERE maMon='TM008' AND (hinhAnh IS NULL OR hinhAnh='' OR hinhAnh LIKE 'assets/images/menu/%');
-- Bảo đảm mọi món đồ uống/tráng miệng đều có dòng thực đơn ở các chi nhánh đang hoạt động.
INSERT IGNORE INTO ThucDonChiNhanh (maChiNhanh, maMon)
SELECT c.maChiNhanh, m.maMon
FROM ChiNhanh c
JOIN MonAn m ON m.maNhom IN ('DO_UONG','TRANG_MIEN')
WHERE c.maChuoi = 'FBN' AND c.trangThai = 'HOAT_DONG';
