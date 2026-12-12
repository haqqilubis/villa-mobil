<?php

namespace App\Models;

use CodeIgniter\Model;

/**
 * Model tabel villa [Modul Villa - Haqqi]
 * Dipakai untuk insert/update dengan validasi. Query pencarian ada di controller.
 */
class VillaModel extends Model
{
    protected $table         = 'villa';
    protected $primaryKey    = 'id_villa';
    protected $returnType    = 'array';
    protected $useTimestamps = false;

    // Hanya kolom ini yang boleh diisi dari request (rating dan jumlah ulasan diurus trigger)
    protected $allowedFields = [
        'nama_villa', 'tipe_properti', 'id_lokasi', 'id_pemilik',
        'bintang', 'harga_mulai', 'status_aktif',
    ];

    protected $validationRules = [
        'nama_villa'    => 'required|max_length[150]',
        'tipe_properti' => 'required|in_list[Villa,Resort Villa]',
        'id_lokasi'     => 'required|is_natural_no_zero|is_not_unique[lokasi.id_lokasi]',
        'id_pemilik'    => 'permit_empty|is_natural_no_zero|is_not_unique[pengguna.id_pengguna]',
        'bintang'       => 'required|integer|greater_than_equal_to[3]|less_than_equal_to[5]',
        'harga_mulai'   => 'required|numeric|greater_than[0]',
    ];

    protected $validationMessages = [
        'nama_villa'    => ['required' => 'nama_villa wajib diisi'],
        'tipe_properti' => ['in_list'  => 'tipe_properti harus Villa atau Resort Villa'],
        'id_lokasi'     => ['is_not_unique' => 'id_lokasi tidak ditemukan'],
        'id_pemilik'    => ['is_not_unique' => 'id_pemilik tidak ditemukan'],
        'bintang'       => ['greater_than_equal_to' => 'bintang minimal 3',
                            'less_than_equal_to'    => 'bintang maksimal 5'],
        'harga_mulai'   => ['greater_than' => 'harga_mulai harus lebih dari 0'],
    ];
}
