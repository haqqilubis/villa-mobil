@echo off
REM =====================================================================
REM impor_mobil.bat - jalankan 03_import_mobil.sql dengan pengecekan
REM Letakkan file ini di D:\client_server\villa-mobil\ lalu klik 2x
REM atau jalankan dari cmd: impor_mobil.bat
REM =====================================================================
setlocal
cd /d "%~dp0"
set "PATH=D:\PostgreSQL\18\bin;%PATH%"
set "PGCLIENTENCODING=UTF8"
set "PGHOST=127.0.0.1"
set "PGUSER=postgres"
set "PGDATABASE=villa_mobil_bali"

echo [1/4] Cek file...
for %%F in (database\03_import_mobil.sql data\merek.csv data\model_mobil.csv data\mobil.csv) do (
    if not exist "%%F" (
        echo    GAGAL: %%F tidak ditemukan di %CD%
        goto :selesai
    )
    echo    OK  %%F
)

echo.
echo [2/4] Password user postgres
set /p "PGPASSWORD=   Ketik password lalu Enter: "

echo.
echo [3/4] Tes koneksi...
psql -X -q -t -c "select 'Koneksi OK: ' || current_database() || ' / ' || version()"
if errorlevel 1 (
    echo    GAGAL konek. Password salah atau service PostgreSQL mati.
    echo    Cek service: sc query state= all ^| findstr /i postgres
    goto :selesai
)

echo.
echo [4/4] Impor data mobil...
psql -X -f database\03_import_mobil.sql
if errorlevel 1 (
    echo.
    echo    IMPOR GAGAL - semua perubahan di-rollback. Salin pesan ERROR di atas.
) else (
    echo.
    echo    IMPOR SELESAI - cek tabel verifikasi di atas.
)

:selesai
set "PGPASSWORD="
endlocal
echo.
pause
