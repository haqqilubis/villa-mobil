-- =====================================================================
-- 03_import_mobil.sql   [Mobil - Salmiyah]
-- Impor merek, kategori_mobil, model_mobil, mobil ke villa_mobil_bali.
--
-- Sumber: data\merek.csv (11), data\model_mobil.csv (20), data\mobil.csv (1393)
-- hasil olahan Vehicle_Rental_Company_Financial_Transactions.csv (leasing
-- armada Brasil). Plat nomor dibiarkan sesuai data asli.
--
-- Jalankan dari folder ROOT repo:
--   set PGCLIENTENCODING=UTF8
--   psql -U postgres -h localhost -d villa_mobil_bali -f database\03_import_mobil.sql
--
-- ASUMSI NAMA KOLOM (belum dicek ke \d; jika error "column ... does not
-- exist", sesuaikan bagian LANGKAH 3 saja):
--   merek          (id_merek, nama_merek)
--   kategori_mobil (id_kategori, nama_kategori)
--   model_mobil    (id_model, id_merek, id_kategori, nama_model,
--                   kapasitas_penumpang, transmisi)
--
-- ASUMSI NILAI (tidak ada di dataset, dihitung dari data asli):
--   tahun_produksi       : rasio harga_jual_asli/harga_beli_asli (0,44-0,80)
--                          dipetakan linear ke 2018-2024 (rasio tinggi = baru)
--   tarif_per_hari       : tarif model (Hatchback 350rb, Sedan 450rb,
--                          Pickup 600rb, SUV 650rb) x (1 + 5% x (tahun-2018)),
--                          dibulatkan ke Rp 25.000
--   tarif_sopir_per_hari : Rp 300.000 untuk Pickup, Rp 250.000 lainnya
--   id_pemilik           : NULL (diisi di 04_data_dummy.sql)
--
-- PERINGATAN: TRUNCATE ... CASCADE juga mengosongkan tabel yang punya FK ke
-- tabel mobil (mis. reservasi_mobil). Jalankan 04_data_dummy.sql sesudahnya.
-- =====================================================================

\set ON_ERROR_STOP on
SET client_min_messages TO WARNING;

BEGIN;

TRUNCATE mobil, model_mobil, kategori_mobil, merek RESTART IDENTITY CASCADE;

-- ---------------------------------------------------------------------
-- LANGKAH 1. Staging (semua TEXT)
-- ---------------------------------------------------------------------
CREATE TEMP TABLE stg_merek (id_merek TEXT, nama_merek TEXT);
CREATE TEMP TABLE stg_model (id_model TEXT, id_merek TEXT, nama_model TEXT,
                             kategori TEXT, kapasitas_penumpang TEXT,
                             transmisi TEXT, tarif_per_hari TEXT);
CREATE TEMP TABLE stg_mobil (plat_nomor TEXT, id_model TEXT, status TEXT,
                             harga_beli_asli TEXT, harga_jual_asli TEXT,
                             sewa_bulanan_asli TEXT);

-- ---------------------------------------------------------------------
-- LANGKAH 2. Baca CSV
-- ---------------------------------------------------------------------
\copy stg_merek FROM 'data/merek.csv'       WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')
\copy stg_model FROM 'data/model_mobil.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')
\copy stg_mobil FROM 'data/mobil.csv'       WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')

-- ---------------------------------------------------------------------
-- LANGKAH 3. Pindahkan ke tabel asli (urutan sesuai FK)
-- OVERRIDING SYSTEM VALUE: aman untuk identity ALWAYS maupun BY DEFAULT.
-- ---------------------------------------------------------------------
INSERT INTO merek (id_merek, nama_merek)
OVERRIDING SYSTEM VALUE
SELECT trim(id_merek)::int, trim(nama_merek)
FROM stg_merek;

-- 4 kategori dari kolom teks model_mobil.csv, ID dibuat otomatis
INSERT INTO kategori_mobil (nama_kategori)
SELECT k
FROM (VALUES (1, 'Hatchback'), (2, 'Sedan'), (3, 'SUV'), (4, 'Pickup')) AS t(urut, k)
WHERE k IN (SELECT DISTINCT trim(kategori) FROM stg_model)
ORDER BY urut;

INSERT INTO model_mobil (id_model, id_merek, id_kategori, nama_model,
                         kapasitas_penumpang, transmisi)
OVERRIDING SYSTEM VALUE
SELECT trim(s.id_model)::int,
       trim(s.id_merek)::int,
       k.id_kategori,
       trim(s.nama_model),
       trim(s.kapasitas_penumpang)::smallint,
       lower(trim(s.transmisi))   -- CHECK ck_model_transmisi: 'manual' / 'otomatis'
FROM stg_model s
JOIN kategori_mobil k ON k.nama_kategori = trim(s.kategori);

-- Tahun produksi dihitung sekali di CTE, lalu dipakai untuk tarif
INSERT INTO mobil (plat_nomor, id_model, id_pemilik, tahun_produksi,
                   tarif_per_hari, tarif_sopir_per_hari, status)
WITH dasar AS (
    SELECT upper(trim(m.plat_nomor))                       AS plat_nomor,
           trim(m.id_model)::int                           AS id_model,
           lower(trim(m.status))                           AS status,
           trim(s.kategori)                                AS kategori,
           trim(s.tarif_per_hari)::numeric                 AS tarif_model,
           LEAST(2024, GREATEST(2018,
               2018 + round(
                   (trim(m.harga_jual_asli)::numeric
                    / NULLIF(trim(m.harga_beli_asli)::numeric, 0) - 0.44)
                   / (0.80 - 0.44) * 6)::int))             AS tahun
    FROM stg_mobil m
    JOIN stg_model s ON trim(s.id_model) = trim(m.id_model)
)
SELECT plat_nomor,
       id_model,
       NULL,
       tahun::smallint,
       round(tarif_model * (1 + 0.05 * (tahun - 2018)) / 25000) * 25000,
       CASE WHEN kategori = 'Pickup' THEN 300000 ELSE 250000 END,
       CASE WHEN status IN ('tersedia', 'perawatan', 'nonaktif')
            THEN status ELSE 'tersedia' END
FROM dasar;

-- ---------------------------------------------------------------------
-- LANGKAH 4. Geser sequence agar INSERT berikutnya tidak bentrok ID
-- ---------------------------------------------------------------------
SELECT setval(pg_get_serial_sequence('merek', 'id_merek'),
              COALESCE((SELECT MAX(id_merek) FROM merek), 1),
              (SELECT COUNT(*) > 0 FROM merek));
SELECT setval(pg_get_serial_sequence('kategori_mobil', 'id_kategori'),
              COALESCE((SELECT MAX(id_kategori) FROM kategori_mobil), 1),
              (SELECT COUNT(*) > 0 FROM kategori_mobil));
SELECT setval(pg_get_serial_sequence('model_mobil', 'id_model'),
              COALESCE((SELECT MAX(id_model) FROM model_mobil), 1),
              (SELECT COUNT(*) > 0 FROM model_mobil));
SELECT setval(pg_get_serial_sequence('mobil', 'id_mobil'),
              COALESCE((SELECT MAX(id_mobil) FROM mobil), 1),
              (SELECT COUNT(*) > 0 FROM mobil));

COMMIT;

-- ---------------------------------------------------------------------
-- VERIFIKASI
-- ---------------------------------------------------------------------
SELECT 'merek' AS tabel, COUNT(*) AS jumlah, 11 AS seharusnya FROM merek
UNION ALL SELECT 'kategori_mobil', COUNT(*), 4    FROM kategori_mobil
UNION ALL SELECT 'model_mobil',    COUNT(*), 20   FROM model_mobil
UNION ALL SELECT 'mobil',          COUNT(*), 1393 FROM mobil;

-- Sebaran per kategori: jumlah unit, rentang tahun, rentang tarif
SELECT k.nama_kategori,
       COUNT(*)                 AS unit,
       MIN(mb.tahun_produksi)   AS tahun_min,
       MAX(mb.tahun_produksi)   AS tahun_max,
       MIN(mb.tarif_per_hari)   AS tarif_min,
       MAX(mb.tarif_per_hari)   AS tarif_max,
       MAX(mb.tarif_sopir_per_hari) AS tarif_sopir
FROM mobil mb
JOIN model_mobil mm   ON mm.id_model = mb.id_model
JOIN kategori_mobil k ON k.id_kategori = mm.id_kategori
GROUP BY k.nama_kategori
ORDER BY tarif_min;

-- Contoh 5 mobil
SELECT mb.id_mobil, mb.plat_nomor, me.nama_merek, mm.nama_model,
       mb.tahun_produksi, mb.tarif_per_hari, mb.tarif_sopir_per_hari, mb.status
FROM mobil mb
JOIN model_mobil mm ON mm.id_model = mb.id_model
JOIN merek me       ON me.id_merek = mm.id_merek
ORDER BY mb.id_mobil
LIMIT 5;
