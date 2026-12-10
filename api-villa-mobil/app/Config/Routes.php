<?php

use CodeIgniter\Router\RouteCollection;

/** @var RouteCollection $routes */
$routes->get('/', 'Home::index');
$routes->group('api', ['namespace' => 'App\Controllers\Api'], function ($routes) {
    $routes->get('villa', 'Villa::index');
    $routes->get('villa/(:num)', 'Villa::show/$1');
    $routes->post('villa', 'Villa::create');
    $routes->put('villa/(:num)', 'Villa::update/$1');
    $routes->delete('villa/(:num)', 'Villa::delete/$1');
});