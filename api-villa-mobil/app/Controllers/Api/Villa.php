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
}