<?php

namespace App\Controllers\Api;

use App\Controllers\BaseController;
use CodeIgniter\API\ResponseTrait;

class Villa extends BaseController
{
    use ResponseTrait;

    // GET /api/villa?q=&kabupaten=&bintang=&harga_min=&harga_max=&rating_min=&id_fasilitas=&urut=&page=&limit=
    public function index()
    {
        $db  = db_connect();
        $req = $this->request;

        $b = $db->table('villa v')
            ->select('v.id_villa, v.nama_villa, v.tipe_properti, v.bintang, v.rating, v.jumlah_ulasan, v.harga_mulai, l.kecamatan, l.kabupaten')
            ->join('lokasi l', 'l.id_lokasi = v.id_lokasi');

        // Filter (semua lewat query builder, nilainya otomatis di-escape)
        if ($q = $req->getGet('q'))         $b->like('v.nama_villa', $q, 'both', null, true);
        if ($k = $req->getGet('kabupaten')) $b->like('l.kabupaten', $k, 'both', null, true);
        if ($v = $req->getGet('bintang'))     $b->where('v.bintang', (int) $v);
        if ($v = $req->getGet('harga_min'))   $b->where('v.harga_mulai >=', (float) $v);
        if ($v = $req->getGet('harga_max'))   $b->where('v.harga_mulai <=', (float) $v);
        if ($v = $req->getGet('rating_min'))  $b->where('v.rating >=', (float) $v);
        if ($v = $req->getGet('id_fasilitas')) {
            $b->where('v.id_villa IN (SELECT vf.id_villa FROM villa_fasilitas vf WHERE vf.id_fasilitas = '
                . $db->escape((int) $v) . ')', null, false);
        }

        // Urutan (whitelist supaya aman)
        $urutOk = [
            'harga_asc'   => ['v.harga_mulai', 'ASC'],
            'harga_desc'  => ['v.harga_mulai', 'DESC'],
            'rating_desc' => ['v.rating', 'DESC'],
        ];
        $urut = $urutOk[$req->getGet('urut')] ?? ['v.id_villa', 'ASC'];

        // Pagination
        $page   = max(1, (int) ($req->getGet('page') ?? 1));
        $limit  = min(100, max(1, (int) ($req->getGet('limit') ?? 10)));
        $offset = ($page - 1) * $limit;

        $total = $b->countAllResults(false);
        $data  = $b->orderBy($urut[0], $urut[1])->limit($limit, $offset)->get()->getResultArray();

        return $this->respond([
            'status' => 'sukses',
            'meta'   => ['page' => $page, 'limit' => $limit, 'total' => $total],
            'data'   => $data,
        ]);
    }

    // GET /api/villa/{id}
    public function show($id = null)
    {
        $db = db_connect();

        $villa = $db->table('villa v')
            ->select('v.*, l.kecamatan, l.kabupaten')
            ->join('lokasi l', 'l.id_lokasi = v.id_lokasi')
            ->where('v.id_villa', (int) $id)
            ->get()->getRowArray();

        if (!$villa) {
            return $this->failNotFound("Villa dengan id {$id} tidak ditemukan.");
        }

        $villa['fasilitas'] = $db->table('villa_fasilitas vf')
            ->select('f.id_fasilitas, f.nama_fasilitas')
            ->join('fasilitas f', 'f.id_fasilitas = vf.id_fasilitas')
            ->where('vf.id_villa', (int) $id)
            ->orderBy('f.nama_fasilitas')
            ->get()->getResultArray();

        return $this->respond(['status' => 'sukses', 'data' => $villa]);
    }

        // Validasi input villa. ASUMSI: rating dan jumlah_ulasan diurus trigger, bukan input
    private function validasi(array $d): ?array
    {
        $v = service('validation');
        $v->setRules([
            'nama_villa'    => 'required|max_length[200]',
            'tipe_properti' => 'required|in_list[Villa,Resort Villa]',
            'id_lokasi'     => 'required|is_natural_no_zero',
            'bintang'       => 'required|integer|greater_than_equal_to[3]|less_than_equal_to[5]',
            'harga_mulai'   => 'required|numeric|greater_than[0]',
        ]);
        return $v->run($d) ? null : $v->getErrors();
    }

    // Simpan daftar fasilitas villa (hapus lama, isi baru)
    private function simpanFasilitas($db, int $idVilla, array $ids): void
    {
        $db->query('DELETE FROM villa_fasilitas WHERE id_villa = ?', [$idVilla]);
        foreach (array_unique($ids) as $f) {
            $db->query('INSERT INTO villa_fasilitas (id_villa, id_fasilitas) VALUES (?, ?)', [$idVilla, (int) $f]);
        }
    }

    // POST /api/villa
    public function create()
    {
        $d = $this->request->getJSON(true) ?? [];
        if ($err = $this->validasi($d)) return $this->failValidationErrors($err);

        $db = db_connect();
        if (!$db->table('lokasi')->where('id_lokasi', (int) $d['id_lokasi'])->countAllResults()) {
            return $this->failValidationErrors(['id_lokasi' => 'Lokasi tidak ditemukan.']);
        }

        $db->transBegin();
        try {
            $row = $db->query(
                'INSERT INTO villa (nama_villa, tipe_properti, id_lokasi, bintang, harga_mulai)
                 VALUES (?, ?, ?, ?, ?) RETURNING id_villa',
                [$d['nama_villa'], $d['tipe_properti'], (int) $d['id_lokasi'], (int) $d['bintang'], $d['harga_mulai']]
            )->getRowArray();

            if (!empty($d['fasilitas']) && is_array($d['fasilitas'])) {
                $this->simpanFasilitas($db, (int) $row['id_villa'], $d['fasilitas']);
            }
            $db->transCommit();
        } catch (\Throwable $e) {
            $db->transRollback();
            return $this->failServerError('Gagal menyimpan villa: ' . $e->getMessage());
        }

        return $this->respondCreated(['status' => 'sukses', 'id_villa' => (int) $row['id_villa']]);
    }

    // PUT /api/villa/{id}
    public function update($id = null)
    {
        $db = db_connect();
        if (!$db->table('villa')->where('id_villa', (int) $id)->countAllResults()) {
            return $this->failNotFound("Villa dengan id {$id} tidak ditemukan.");
        }

        $d = $this->request->getJSON(true) ?? [];
        if ($err = $this->validasi($d)) return $this->failValidationErrors($err);

        $db->transBegin();
        try {
            $db->query(
                'UPDATE villa SET nama_villa = ?, tipe_properti = ?, id_lokasi = ?, bintang = ?, harga_mulai = ?
                 WHERE id_villa = ?',
                [$d['nama_villa'], $d['tipe_properti'], (int) $d['id_lokasi'], (int) $d['bintang'], $d['harga_mulai'], (int) $id]
            );
            if (isset($d['fasilitas']) && is_array($d['fasilitas'])) {
                $this->simpanFasilitas($db, (int) $id, $d['fasilitas']);
            }
            $db->transCommit();
        } catch (\Throwable $e) {
            $db->transRollback();
            return $this->failServerError('Gagal mengubah villa: ' . $e->getMessage());
        }

        return $this->respond(['status' => 'sukses', 'pesan' => 'Villa diperbarui.']);
    }

    // DELETE /api/villa/{id}
    public function delete($id = null)
    {
        $db = db_connect();
        if (!$db->table('villa')->where('id_villa', (int) $id)->countAllResults()) {
            return $this->failNotFound("Villa dengan id {$id} tidak ditemukan.");
        }

        $db->transBegin();
        try {
            $db->query('DELETE FROM villa_fasilitas WHERE id_villa = ?', [(int) $id]);
            $db->query('DELETE FROM villa WHERE id_villa = ?', [(int) $id]);
            $db->transCommit();
        } catch (\Throwable $e) {
            $db->transRollback();
            // Paling sering: villa masih dipakai reservasi/ulasan (foreign key)
            return $this->failResourceExists('Villa tidak bisa dihapus karena masih dipakai data reservasi atau ulasan.');
        }

        return $this->respondDeleted(['status' => 'sukses', 'pesan' => 'Villa dihapus.']);
    }
}