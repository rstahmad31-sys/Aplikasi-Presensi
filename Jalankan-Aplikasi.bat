@echo off
title Server Presensi SMPN 6 Bathin Solapan
cd /d "%~dp0"
echo ========================================================================
echo   SISTEM INFORMASI PRESENSI - SMPN 6 BATHIN SOLAPAN
echo ========================================================================
echo   Menyalakan server lokal pada http://127.0.0.1:8765 ...
echo   Jangan tutup jendela ini selama aplikasi digunakan.
echo   Browser akan terbuka otomatis dalam beberapa detik.
echo ========================================================================
start "" powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Sleep -Seconds 2; Start-Process 'http://127.0.0.1:8765'"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0server.ps1" -Port 8765
pause
