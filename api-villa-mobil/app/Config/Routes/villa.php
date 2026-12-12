<?php

/**
 * Route modul VILLA (Haqqi). File ini di-require dari app/Config/Routes.php
 * di dalam group 'api', jadi URL akhirnya: /api/villa ...
 *
 * @var \CodeIgniter\Router\RouteCollection $routes
 */

$routes->get('villa',               'VillaController::index');     // daftar + pencarian
$routes->get('villa/(:num)',        'VillaController::show/$1');   // detail
$routes->post('villa',              'VillaController::create');    // tambah
$routes->put('villa/(:num)',        'VillaController::update/$1'); // ubah (kirim semua field)
$routes->delete('villa/(:num)',     'VillaController::delete/$1'); // hapus / nonaktifkan
