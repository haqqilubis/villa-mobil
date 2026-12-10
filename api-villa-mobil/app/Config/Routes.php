<?php

use CodeIgniter\Router\RouteCollection;

/** @var RouteCollection $routes */
$routes->get('/', 'Home::index');
// ===== API (modul villa: Haqqi) =====
$routes->group('api', ['namespace' => 'App\Controllers\Api'], function ($routes) {
    $routes->get('villa', 'Villa::index');          // daftar + pencarian
    $routes->get('villa/(:num)', 'Villa::show/$1'); // detail
});