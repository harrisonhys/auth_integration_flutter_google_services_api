#!/usr/bin/env bash
# Jalankan di Chrome dengan port tetap (harus cocok dengan Authorized
# JavaScript origins di Google Cloud). Pakai: ./run_web.sh [PORT]
set -e
PORT="${1:-5000}"
exec flutter run -d chrome --web-hostname=localhost --web-port="$PORT"
