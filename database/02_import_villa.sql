-- =====================================================================
-- 02_import_villa.sql   [Villa - Haqqi]
-- Impor 4 CSV villa hasil pembersihan ke database villa_mobil_bali.
--
-- Letakkan file di folder data\ :
--   data\lokasi.csv           (id_lokasi, kecamatan, kabupaten)
--   data\fasilitas.csv        (id_fasilitas, nama_fasilitas)
--   data\villa.csv            (id_villa, nama_villa, tipe_properti, id_lokasi,
--                              bintang, rating, jumlah_ulasan, harga_mulai)
--   data\villa_fasilitas.csv  (id_villa, id_fasilitas)
--
-- Jalankan dari folder ROOT repo (path 'data/...' relatif terhadap folder tempat
-- psql dijalankan):
--   set PGCLIENTENCODING=UTF8
--   psql -U postgres -h localhost -d villa_mobil_bali -f database\02_import_villa.sql
--
-- Pemisah kolom CSV diasumsikan koma (,). Kalau CSV-mu memakai titik koma,
-- ganti DELIMITER ',' menjadi DELIMITER ';' pada 4 perintah \copy di bawah.
--
-- PERINGATAN: script ini mengosongkan tabel villa, fasilitas, lokasi (dan tabel
-- yang bergantung padanya, mis. reservasi_villa) sebelum impor. Jika dijalankan
-- ulang, jalankan juga 03_data_dummy.sql sesudahnya.
-- =====================================================================

\set ON_ERROR_STOP on
SET client_min_messages TO WARNING;

BEGIN;

TRUNCATE villa_fasilitas, villa, fasilitas, lokasi RESTART IDENTITY CASCADE;

-- Tabel sementara (semua TEXT) supaya format angka bisa dibersihkan dulu
CREATE TEMP TABLE stg_lokasi        (id_lokasi TEXT, kecamatan TEXT, kabupaten TEXT);
CREATE TEMP TABLE stg_fasilitas     (id_fasilitas TEXT, nama_fasilitas TEXT);
CREATE TEMP TABLE stg_villa         (id_villa TEXT, nama_villa TEXT, tipe_properti TEXT,
                                     id_lokasi TEXT, bintang TEXT, rating TEXT,
                                     jumlah_ulasan TEXT, harga_mulai TEXT);
CREATE TEMP TABLE stg_villa_fas     (id_villa TEXT, id_fasilitas TEXT);

-- Baca CSV (header dilewati, UTF-8)
\copy stg_lokasi    FROM 'data/lokasi.csv'          WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')
\copy stg_fasilitas FROM 'data/fasilitas.csv'       WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')
\copy stg_villa     FROM 'data/villa.csv'           WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')
\copy stg_villa_fas FROM 'data/villa_fasilitas.csv' WITH (FORMAT csv, HEADER true, DELIMITER ',', ENCODING 'UTF8')

-- Pindahkan ke tabel asli (urutan mengikuti dependensi FK)
INSERT INTO lokasi (id_lokasi, kecamatan, kabupaten)
SELECT trim(id_lokasi)::int, trim(kecamatan), trim(kabupaten)
FROM stg_lokasi;

INSERT INTO fasilitas (id_fasilitas, nama_fasilitas)
SELECT trim(id_fasilitas)::int, trim(nama_fasilitas)
FROM stg_fasilitas;

-- rating dan jumlah_ulasan dari CSV disalin ke kolom *_awal (data asli Tiket.com)
-- sekaligus ke kolom tampil (rating, jumlah_ulasan). id_pemilik diisi nanti (dummy).
INSERT INTO villa (id_villa, nama_villa, tipe_properti, id_lokasi, bintang,
                   rating_awal, jumlah_ulasan_awal, rating, jumlah_ulasan, harga_mulai)
SELECT trim(id_villa)::int,
       trim(nama_villa),
       trim(tipe_properti),
       trim(id_lokasi)::int,
       trim(bintang)::numeric::smallint,
       replace(trim(rating), ',', '.')::numeric(2,1),
       trim(jumlah_ulasan)::numeric::int,
       replace(trim(rating), ',', '.')::numeric(2,1),
       trim(jumlah_ulasan)::numeric::int,
       replace(trim(harga_mulai), ',', '.')::numeric(12,2)
FROM stg_villa;

INSERT INTO villa_fasilitas (id_villa, id_fasilitas)
SELECT DISTINCT trim(id_villa)::int, trim(id_fasilitas)::int
FROM stg_villa_fas;

-- Karena ID diisi manual dari CSV, geser penghitung ID agar INSERT berikutnya
-- (tanpa menyebut ID) tidak bentrok.
SELECT setval(pg_get_serial_sequence('lokasi','id_lokasi'),
              COALESCE((SELECT MAX(id_lokasi) FROM lokasi), 1),
              (SELECT COUNT(*) > 0 FROM lokasi));
SELECT setval(pg_get_serial_sequence('fasilitas','id_fasilitas'),
              COALESCE((SELECT MAX(id_fasilitas) FROM fasilitas), 1),
              (SELECT COUNT(*) > 0 FROM fasilitas));
SELECT setval(pg_get_serial_sequence('villa','id_villa'),
              COALESCE((SELECT MAX(id_villa) FROM villa), 1),
              (SELECT COUNT(*) > 0 FROM villa));

COMMIT;

-- ---------------------------------------------------------------------
-- Pemeriksaan hasil: bandingkan kolom jumlah dengan kolom seharusnya
-- ---------------------------------------------------------------------
SELECT 'lokasi'          AS tabel, COUNT(*) AS jumlah, 23   AS seharusnya FROM lokasi
UNION ALL
SELECT 'fasilitas',        COUNT(*), 28   FROM fasilitas
UNION ALL
SELECT 'villa',            COUNT(*), 120  FROM villa
UNION ALL
SELECT 'villa_fasilitas',  COUNT(*), 1789 FROM villa_fasilitas;

-- Contoh isi (5 villa termurah)
SELECT v.id_villa, v.nama_villa, v.bintang, v.rating, v.harga_mulai,
       l.kecamatan, l.kabupaten
FROM villa v JOIN lokasi l ON l.id_lokasi = v.id_lokasi
ORDER BY v.harga_mulai
LIMIT 5;
