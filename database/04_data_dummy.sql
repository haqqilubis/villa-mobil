-- =====================================================================
-- 04_data_dummy.sql   [Bersama]
-- Data DUMMY: pengguna, pemilik, metode bayar, paket, pesanan, reservasi,
-- pembayaran, ulasan. Jalankan SETELAH 01, 02, 03:
--   set PGCLIENTENCODING=UTF8
--   psql -U postgres -h localhost -d villa_mobil_bali -f database\04_data_dummy.sql
--
-- Aman dijalankan ulang. PERINGATAN: semua pesanan yang ada (termasuk yang
-- dibuat lewat API) dan semua pengguna akan dihapus dulu.
-- ASUMSI: tanggal dihitung dari hari script dijalankan, sehingga selalu ada
-- pesanan yang sudah lewat dan yang akan datang.
-- Kata sandi semua akun dummy: rahasia123
-- =====================================================================

\set ON_ERROR_STOP on
SET client_min_messages TO WARNING;

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;     -- untuk hash bcrypt

-- 0. Bersihkan. Jangan TRUNCATE pengguna CASCADE: villa dan mobil ikut terhapus.
TRUNCATE ulasan, pembayaran, reservasi_mobil, reservasi_villa, pesanan RESTART IDENTITY;
DELETE FROM paket;
DELETE FROM metode_pembayaran;
DELETE FROM pengguna;                        -- id_pemilik otomatis jadi NULL

-- 1. Pengguna: 1 admin, 3 pemilik villa, 2 pemilik rental, 19 wisatawan
INSERT INTO pengguna (id_pengguna, nama_lengkap, email, kata_sandi_hash, no_telepon, peran)
SELECT u.id, u.nama,
       lower(replace(u.nama, ' ', '.')) || '@contoh.test',
       crypt('rahasia123', gen_salt('bf', 8)),
       '0800000' || lpad(u.id::text, 4, '0'),
       CASE WHEN u.id = 1  THEN 'admin'
            WHEN u.id <= 4 THEN 'pemilik_villa'
            WHEN u.id <= 6 THEN 'pemilik_rental'
            ELSE 'wisatawan' END
FROM unnest(ARRAY[
    'Admin Sistem','Made Wirawan','Ketut Sari','Nyoman Artha','Wayan Dharma',
    'Putu Lestari','Haqqi','Salmiyah','Andi Pratama','Budi Santoso',
    'Citra Ayu','Dewi Anggraini','Eko Saputra','Fitri Handayani','Gilang Ramadhan',
    'Hana Permata','Indra Wijaya','Joko Susilo','Kartika Putri','Lukman Hakim',
    'Maya Sofia','Nanda Rizki','Oki Firmansyah','Rina Wulandari','Sinta Maharani'
]) WITH ORDINALITY AS u(nama, id);

-- Pemilik dummy untuk villa dan mobil
UPDATE villa SET id_pemilik = 2 + (id_villa % 3);
UPDATE mobil SET id_pemilik = 5 + (right(plat_nomor, 1)::int % 2);

-- 2. Metode pembayaran dan paket
INSERT INTO metode_pembayaran (id_metode, nama_metode) VALUES
    (1, 'Transfer Bank'), (2, 'Kartu Kredit'), (3, 'QRIS'), (4, 'E-Wallet');
INSERT INTO paket (id_paket, nama_paket, persen_diskon, min_malam_villa, min_hari_mobil)
VALUES (1, 'Paket Villa + Mobil Hemat', 10, 2, 2);

-- 3. Rencana 56 pesanan: 1-22 villa, 23-44 mobil, 45-56 paket
CREATE TEMP TABLE rencana ON COMMIT DROP AS
SELECT n,
       CASE WHEN n <= 22 THEN 'villa' WHEN n <= 44 THEN 'mobil' ELSE 'paket' END AS tipe,
       (ARRAY['selesai','selesai','selesai','selesai','selesai','lunas','lunas',
              'dp_dibayar','menunggu_pembayaran','dibatalkan'])[(n - 1) % 10 + 1] AS status
FROM generate_series(1, 56) AS n;

ALTER TABLE rencana ADD mulai DATE, ADD malam INT, ADD dibuat TIMESTAMP;
UPDATE rencana SET
    mulai = CURRENT_DATE + CASE status
                WHEN 'selesai'             THEN -60 + (n % 40)
                WHEN 'lunas'               THEN 8 + (n % 20)
                WHEN 'dp_dibayar'          THEN 15 + (n % 20)
                WHEN 'menunggu_pembayaran' THEN 20 + (n % 10)
                ELSE 14 + (n % 10) END,
    malam = CASE WHEN tipe = 'paket' THEN 2 + (n % 3) ELSE 1 + (n % 4) END;
UPDATE rencana SET dibuat = CASE
    WHEN status = 'menunggu_pembayaran'
        THEN LOCALTIMESTAMP - make_interval(hours => n % 5 + 1)   -- belum kedaluwarsa
    ELSE LEAST((mulai - 10) + TIME '10:00', LOCALTIMESTAMP - INTERVAL '1 day') END;

-- Induk pesanan (harga diisi di langkah 6)
INSERT INTO pesanan (id_pesanan, kode_pesanan, id_pengguna, id_paket, tipe_pesanan,
                     status_pesanan, dibuat_pada)
SELECT n,
       'ORD-' || to_char(dibuat, 'YYYYMMDD') || '-' || lpad(n::text, 4, '0'),
       7 + (n % 19),                                   -- wisatawan id 7..25
       CASE WHEN tipe = 'paket' THEN 1 END,
       tipe, status, dibuat
FROM rencana;

-- 4. Reservasi villa (34 baris). Tiap pesanan memakai villa berbeda.
INSERT INTO reservasi_villa (id_pesanan, id_villa, tanggal_check_in, tanggal_check_out,
                             jumlah_tamu, harga_per_malam, status_reservasi)
SELECT r.n, v.id_villa, r.mulai, r.mulai + r.malam, 2 + (r.n % 3), v.harga_mulai,
       CASE r.status WHEN 'selesai' THEN 'selesai'
                     WHEN 'dibatalkan' THEN 'dibatalkan' ELSE 'aktif' END
FROM rencana r
JOIN villa v ON v.id_villa = (r.n * 7) % 120 + 1
WHERE r.tipe IN ('villa', 'paket')
ORDER BY r.n;

-- 5. Reservasi mobil (34 baris). Unit dipilih lewat urutan plat nomor (sama di
--    semua laptop). Pada paket, hari sewa = jumlah malam (di dalam masa inap).
WITH unit AS (
    SELECT id_mobil, tarif_per_hari, tarif_sopir_per_hari,
           row_number() OVER (ORDER BY plat_nomor COLLATE "C") AS urut
    FROM mobil WHERE status = 'tersedia'
), butuh AS (
    SELECT *, row_number() OVER (ORDER BY n) AS ke, (n % 3 = 0) AS sopir
    FROM rencana WHERE tipe IN ('mobil', 'paket')
)
INSERT INTO reservasi_mobil (id_pesanan, id_mobil, tanggal_mulai, tanggal_selesai,
                             dengan_sopir, tarif_per_hari, tarif_sopir_per_hari,
                             status_reservasi)
SELECT b.n, u.id_mobil, b.mulai, b.mulai + b.malam - 1, b.sopir, u.tarif_per_hari,
       CASE WHEN b.sopir THEN u.tarif_sopir_per_hari ELSE 0 END,
       CASE b.status WHEN 'selesai' THEN 'selesai'
                     WHEN 'dibatalkan' THEN 'dibatalkan' ELSE 'aktif' END
FROM butuh b
JOIN unit u ON u.urut = b.ke * 37
ORDER BY b.n;

-- 6. Hitung harga pesanan (rumus sama dengan yang akan dipakai hitung_pesanan)
WITH jumlah AS (
    SELECT id_pesanan, sum(subtotal) AS total
    FROM (SELECT id_pesanan, subtotal FROM reservasi_villa
          UNION ALL
          SELECT id_pesanan, subtotal FROM reservasi_mobil) x
    GROUP BY id_pesanan
), hitung AS (
    SELECT p.id_pesanan, j.total,
           COALESCE(round(j.total * k.persen_diskon / 100), 0) AS diskon,
           s.persen_ppn
    FROM pesanan p
    JOIN jumlah j      ON j.id_pesanan = p.id_pesanan
    LEFT JOIN paket k  ON k.id_paket = p.id_paket
    CROSS JOIN pengaturan s
)
UPDATE pesanan p SET
    total_sebelum_diskon = h.total,
    diskon      = h.diskon,
    persen_ppn  = h.persen_ppn,
    ppn         = round((h.total - h.diskon) * h.persen_ppn / 100),
    total_bayar = h.total - h.diskon + round((h.total - h.diskon) * h.persen_ppn / 100)
FROM hitung h
WHERE h.id_pesanan = p.id_pesanan;

-- 7. Pembayaran
--    selesai/lunas: genap = bayar penuh, ganjil = DP + pelunasan
--    dp_dibayar   : DP saja ; dibatalkan: DP dikembalikan (batal >= 7 hari)
INSERT INTO pembayaran (id_pesanan, id_metode, jenis_pembayaran, jumlah,
                        status_pembayaran, tanggal_bayar, nomor_referensi)
SELECT p.id_pesanan, 1 + (p.id_pesanan % 4), b.jenis, b.jumlah,
       CASE WHEN p.status_pesanan = 'dibatalkan' THEN 'dikembalikan' ELSE 'berhasil' END,
       p.dibuat_pada + make_interval(mins => 30 * b.urut),
       'BYR-' || lpad(p.id_pesanan::text, 4, '0') || '-' || b.urut
FROM pesanan p
CROSS JOIN pengaturan s
CROSS JOIN LATERAL (SELECT ceil(p.total_bayar * s.persen_dp / 100) AS dp) d
CROSS JOIN LATERAL (VALUES
    (1, 'lunas', p.total_bayar,
        p.status_pesanan IN ('selesai','lunas') AND p.id_pesanan % 2 = 0),
    (1, 'dp', d.dp,
        p.status_pesanan IN ('dp_dibayar','dibatalkan')
        OR (p.status_pesanan IN ('selesai','lunas') AND p.id_pesanan % 2 = 1)),
    (2, 'pelunasan', p.total_bayar - d.dp,
        p.status_pesanan IN ('selesai','lunas') AND p.id_pesanan % 2 = 1)
) AS b(urut, jenis, jumlah, dipakai)
WHERE b.dipakai
ORDER BY p.id_pesanan, b.urut;

-- 8. Ulasan: hanya reservasi selesai, sebagian sengaja belum diulas (untuk demo)
INSERT INTO ulasan (id_reservasi_villa, rating, komentar, tanggal_ulasan)
SELECT id_reservasi_villa, 3 + (id_pesanan % 3),
       (ARRAY['Cukup nyaman.','Bersih dan sesuai foto.','Sangat puas, ingin kembali.'])[id_pesanan % 3 + 1],
       LEAST(tanggal_check_out + TIME '18:00', LOCALTIMESTAMP)
FROM reservasi_villa
WHERE status_reservasi = 'selesai' AND id_pesanan % 7 <> 0;

INSERT INTO ulasan (id_reservasi_mobil, rating, komentar, tanggal_ulasan)
SELECT id_reservasi_mobil, 3 + (id_pesanan % 3),
       (ARRAY['Mobil cukup baik.','Mobil bersih dan irit.','Pelayanan sangat memuaskan.'])[id_pesanan % 3 + 1],
       LEAST(tanggal_selesai + TIME '18:00', LOCALTIMESTAMP)
FROM reservasi_mobil
WHERE status_reservasi = 'selesai' AND id_pesanan % 7 <> 0;

-- 9. Rating gabungan (nanti otomatis lewat trigger di 05)
UPDATE villa SET rating = rating_awal, jumlah_ulasan = jumlah_ulasan_awal;
UPDATE villa v SET
    rating = round((v.rating_awal * v.jumlah_ulasan_awal + x.total)
                   / (v.jumlah_ulasan_awal + x.banyak), 1),
    jumlah_ulasan = v.jumlah_ulasan_awal + x.banyak
FROM (SELECT r.id_villa, sum(u.rating) AS total, count(*) AS banyak
      FROM ulasan u JOIN reservasi_villa r USING (id_reservasi_villa)
      GROUP BY r.id_villa) x
WHERE x.id_villa = v.id_villa;

UPDATE mobil SET rating = 0, jumlah_ulasan = 0;
UPDATE mobil m SET rating = x.rata, jumlah_ulasan = x.banyak
FROM (SELECT r.id_mobil, round(avg(u.rating), 1) AS rata, count(*) AS banyak
      FROM ulasan u JOIN reservasi_mobil r USING (id_reservasi_mobil)
      GROUP BY r.id_mobil) x
WHERE x.id_mobil = m.id_mobil;

-- 10. Geser sequence karena ID diisi manual
SELECT setval(pg_get_serial_sequence('pengguna','id_pengguna'), (SELECT max(id_pengguna) FROM pengguna));
SELECT setval(pg_get_serial_sequence('metode_pembayaran','id_metode'), (SELECT max(id_metode) FROM metode_pembayaran));
SELECT setval(pg_get_serial_sequence('paket','id_paket'), (SELECT max(id_paket) FROM paket));
SELECT setval(pg_get_serial_sequence('pesanan','id_pesanan'), (SELECT max(id_pesanan) FROM pesanan));

COMMIT;

-- ---------------------------------------------------------------------
-- VERIFIKASI
-- ---------------------------------------------------------------------
SELECT 'pengguna' AS tabel, count(*) AS jumlah, 25 AS seharusnya FROM pengguna
UNION ALL SELECT 'pesanan',         count(*), 56 FROM pesanan
UNION ALL SELECT 'pesanan paket',   count(*), 12 FROM pesanan WHERE tipe_pesanan = 'paket'
UNION ALL SELECT 'reservasi_villa', count(*), 34 FROM reservasi_villa
UNION ALL SELECT 'reservasi_mobil', count(*), 34 FROM reservasi_mobil
UNION ALL SELECT 'villa',           count(*), 120 FROM villa
UNION ALL SELECT 'mobil',           count(*), 1393 FROM mobil;

SELECT status_pesanan, count(*) AS jumlah, sum(total_bayar) AS total_bayar
FROM pesanan GROUP BY status_pesanan ORDER BY status_pesanan;
