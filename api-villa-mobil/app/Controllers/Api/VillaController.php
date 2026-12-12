<?php

namespace App\Controllers\Api;

use CodeIgniter\RESTful\ResourceController;

/**
 * Endpoint modul VILLA [Haqqi]
 *
 * GET    /api/villa            daftar + pencarian (query parameter, lihat index())
 * GET    /api/villa/{id}       detail + fasilitas
 * POST   /api/villa            tambah villa (body JSON)
 * PUT    /api/villa/{id}       ubah villa (body JSON, kirim semua field)
 * DELETE /api/villa/{id}       hapus; jika sudah punya reservasi -> dinonaktifkan
 */
class VillaController extends ResourceController
{
    protected $modelName = 'App\Models\VillaModel';
    protected $format    = 'json';

    // ------------------------------------------------------------------
    // GET /api/villa
    // Query parameter (semua opsional):
    //   q, kabupaten, kecamatan, harga_min, harga_max, bintang_min, rating_min,
    //   fasilitas=1,2,3 (id fasilitas, villa harus punya semuanya),
    //   check_in=YYYY-MM-DD & check_out=YYYY-MM-DD (hanya villa yang kosong),
    //   urut=nama|harga|rating|bintang, arah=asc|desc, page, limit
    // ------------------------------------------------------------------
    public function index()
    {
        $g = $this->request->getGet();

        $b = $this->model->builder()
            ->select('villa.id_villa, villa.nama_villa, villa.tipe_properti, villa.bintang, '
                   . 'villa.rating, villa.jumlah_ulasan, villa.harga_mulai, villa.status_aktif, '
                   . 'lokasi.id_lokasi, lokasi.kecamatan, lokasi.kabupaten')
            ->join('lokasi', 'lokasi.id_lokasi = villa.id_lokasi')
            ->where('villa.status_aktif', true);

        if (! empty($g['q'])) {
            $b->like('villa.nama_villa', $g['q'], 'both', null, true);
        }
        if (! empty($g['kabupaten'])) {
            $b->like('lokasi.kabupaten', $g['kabupaten'], 'none', null, true);
        }
        if (! empty($g['kecamatan'])) {
            $b->like('lokasi.kecamatan', $g['kecamatan'], 'none', null, true);
        }
        foreach (['harga_min', 'harga_max', 'bintang_min', 'rating_min'] as $p) {
            if (isset($g[$p]) && $g[$p] !== '' && ! is_numeric($g[$p])) {
                return $this->failValidationErrors("$p harus berupa angka");
            }
        }
        if (isset($g['harga_min']) && $g['harga_min'] !== '')   $b->where('villa.harga_mulai >=', $g['harga_min']);
        if (isset($g['harga_max']) && $g['harga_max'] !== '')   $b->where('villa.harga_mulai <=', $g['harga_max']);
        if (isset($g['bintang_min']) && $g['bintang_min'] !== '') $b->where('villa.bintang >=', $g['bintang_min']);
        if (isset($g['rating_min']) && $g['rating_min'] !== '')   $b->where('villa.rating >=', $g['rating_min']);

        // Filter fasilitas: villa harus memiliki SEMUA fasilitas yang diminta
        if (! empty($g['fasilitas'])) {
            $ids = array_values(array_unique(array_filter(array_map('intval', explode(',', $g['fasilitas'])))));
            if ($ids) {
                $b->where(
                    'villa.id_villa IN (SELECT id_villa FROM villa_fasilitas WHERE id_fasilitas IN ('
                    . implode(',', $ids) . ') GROUP BY id_villa HAVING COUNT(DISTINCT id_fasilitas) = '
                    . count($ids) . ')',
                    null,
                    false
                );
            }
        }

        // Filter ketersediaan tanggal (aturan BR-01/BR-02: rentang [check_in, check_out) )
        if (! empty($g['check_in']) || ! empty($g['check_out'])) {
            $in  = $g['check_in']  ?? '';
            $out = $g['check_out'] ?? '';
            if (! $this->validDate($in) || ! $this->validDate($out)) {
                return $this->failValidationErrors('check_in dan check_out wajib diisi dengan format YYYY-MM-DD');
            }
            if ($out <= $in) {
                return $this->failValidationErrors('check_out harus setelah check_in');
            }
            // $in/$out sudah divalidasi ketat (hanya angka dan strip), aman disisipkan
            $b->where(
                "NOT EXISTS (SELECT 1 FROM reservasi_villa r WHERE r.id_villa = villa.id_villa "
                . "AND r.status_reservasi <> 'dibatalkan' "
                . "AND r.tanggal_check_in < '$out' AND r.tanggal_check_out > '$in')",
                null,
                false
            );
        }

        // Pengurutan (daftar putih, bukan input mentah)
        $sortMap = [
            'nama'    => 'villa.nama_villa',
            'harga'   => 'villa.harga_mulai',
            'rating'  => 'villa.rating',
            'bintang' => 'villa.bintang',
        ];
        $sortCol = $sortMap[$g['urut'] ?? 'nama'] ?? 'villa.nama_villa';
        $dir     = strtolower($g['arah'] ?? 'asc') === 'desc' ? 'DESC' : 'ASC';

        $page  = max(1, (int) ($g['page'] ?? 1));
        $limit = min(100, max(1, (int) ($g['limit'] ?? 20)));

        $total = $b->countAllResults(false);
        $rows  = $b->orderBy($sortCol, $dir)->orderBy('villa.id_villa', 'ASC')
                   ->limit($limit, ($page - 1) * $limit)->get()->getResultArray();

        return $this->respond([
            'status' => 200,
            'meta'   => [
                'total'      => $total,
                'page'       => $page,
                'limit'      => $limit,
                'total_page' => (int) ceil($total / $limit),
            ],
            'data' => array_map([$this, 'rapikan'], $rows),
        ]);
    }

    // ------------------------------------------------------------------
    // GET /api/villa/{id}
    // ------------------------------------------------------------------
    public function show($id = null)
    {
        $row = $this->model->builder()
            ->select('villa.*, lokasi.kecamatan, lokasi.kabupaten')
            ->join('lokasi', 'lokasi.id_lokasi = villa.id_lokasi')
            ->where('villa.id_villa', (int) $id)
            ->get()->getRowArray();

        if (! $row) {
            return $this->failNotFound('Villa tidak ditemukan');
        }

        $fasilitas = $this->model->db->table('villa_fasilitas vf')
            ->select('f.id_fasilitas, f.nama_fasilitas')
            ->join('fasilitas f', 'f.id_fasilitas = vf.id_fasilitas')
            ->where('vf.id_villa', (int) $id)
            ->orderBy('f.nama_fasilitas')
            ->get()->getResultArray();

        $data              = $this->rapikan($row);
        $data['fasilitas'] = array_map(static function ($f) {
            $f['id_fasilitas'] = (int) $f['id_fasilitas'];
            return $f;
        }, $fasilitas);

        return $this->respond(['status' => 200, 'data' => $data]);
    }

    // ------------------------------------------------------------------
    // POST /api/villa   (body JSON)
    // ------------------------------------------------------------------
    public function create()
    {
        $data = $this->ambilJson();
        if ($data === null) {
            return $this->fail('Body harus berupa JSON yang valid', 400);
        }
        $data = $this->bersihkan($data);

        $id = $this->model->insert($data, true);
        if ($id === false) {
            return $this->failValidationErrors($this->model->errors());
        }

        return $this->respondCreated([
            'status'  => 201,
            'message' => 'Villa berhasil ditambahkan',
            'id_villa' => (int) $id,
        ]);
    }

    // ------------------------------------------------------------------
    // PUT /api/villa/{id}   (body JSON, kirim semua field wajib)
    // ------------------------------------------------------------------
    public function update($id = null)
    {
        if (! $this->model->find((int) $id)) {
            return $this->failNotFound('Villa tidak ditemukan');
        }
        $data = $this->ambilJson();
        if ($data === null) {
            return $this->fail('Body harus berupa JSON yang valid', 400);
        }
        $data = $this->bersihkan($data);

        if (! $this->model->update((int) $id, $data)) {
            return $this->failValidationErrors($this->model->errors());
        }

        return $this->respond(['status' => 200, 'message' => 'Villa berhasil diubah']);
    }

    // ------------------------------------------------------------------
    // DELETE /api/villa/{id}
    // Villa yang sudah pernah dipesan tidak dihapus (menjaga riwayat), tapi dinonaktifkan.
    // ------------------------------------------------------------------
    public function delete($id = null)
    {
        $id = (int) $id;
        if (! $this->model->find($id)) {
            return $this->failNotFound('Villa tidak ditemukan');
        }

        $adaReservasi = $this->model->db->table('reservasi_villa')
            ->where('id_villa', $id)->countAllResults() > 0;

        if ($adaReservasi) {
            $this->model->update($id, ['status_aktif' => false]);
            return $this->respond([
                'status'  => 200,
                'message' => 'Villa sudah punya riwayat reservasi, jadi dinonaktifkan (tidak dihapus)',
            ]);
        }

        $this->model->delete($id);
        return $this->respondDeleted(['status' => 200, 'message' => 'Villa berhasil dihapus']);
    }

    // ==================================================================
    // Fungsi bantu
    // ==================================================================

    /** Baca body JSON; kembalikan null jika bukan JSON objek yang valid. */
    private function ambilJson(): ?array
    {
        try {
            $data = $this->request->getJSON(true);
        } catch (\Throwable $e) {
            return null;
        }
        return is_array($data) ? $data : null;
    }

    /** Format tanggal YYYY-MM-DD yang benar-benar ada di kalender. */
    private function validDate(string $d): bool
    {
        if (! preg_match('/^(\d{4})-(\d{2})-(\d{2})$/', $d, $m)) {
            return false;
        }
        return checkdate((int) $m[2], (int) $m[3], (int) $m[1]);
    }

    /** Ambil hanya field yang dikenal dari body JSON. */
    private function bersihkan(array $data): array
    {
        $boleh = ['nama_villa', 'tipe_properti', 'id_lokasi', 'id_pemilik',
                  'bintang', 'harga_mulai', 'status_aktif'];
        $data = array_intersect_key($data, array_flip($boleh));
        if (isset($data['status_aktif'])) {
            $data['status_aktif'] = filter_var($data['status_aktif'], FILTER_VALIDATE_BOOLEAN);
        }
        if (array_key_exists('id_pemilik', $data) && $data['id_pemilik'] === '') {
            $data['id_pemilik'] = null;
        }
        return $data;
    }

    /** PostgreSQL mengembalikan semua nilai sebagai teks; ubah ke tipe yang benar. */
    private function rapikan(array $r): array
    {
        foreach (['id_villa', 'id_lokasi', 'id_pemilik', 'bintang', 'jumlah_ulasan', 'jumlah_ulasan_awal'] as $k) {
            if (array_key_exists($k, $r) && $r[$k] !== null) $r[$k] = (int) $r[$k];
        }
        foreach (['rating', 'rating_awal', 'harga_mulai'] as $k) {
            if (array_key_exists($k, $r) && $r[$k] !== null) $r[$k] = (float) $r[$k];
        }
        if (array_key_exists('status_aktif', $r)) {
            $r['status_aktif'] = in_array($r['status_aktif'], [true, 't', 'true', '1', 1], true);
        }
        return $r;
    }
}
