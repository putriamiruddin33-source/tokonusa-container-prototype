#!/usr/bin/env bash
# Pengukuran otomatis untuk Bagian C laporan (Tabel 6-9). Jalankan dari folder proyek: ./ukur.sh
# Hasil: hasil/hasil-pengukuran.txt (+ hasil/trivy-*.json). Setiap pengukuran diulang 3x, dilaporkan median.
set -eEuo pipefail
cd "$(dirname "$0")"
trap 'echo "GAGAL di baris $LINENO. Lihat hasil/build.log untuk detail."' ERR
N=3
mkdir -p hasil
OUT=hasil/hasil-pengukuran.txt
LOG=hasil/build.log
: > "$LOG"
./siapkan.sh >/dev/null
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

now() { date +%s.%N; }
elapsed() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%.1f", b-a}'; }
median() { printf '%s\n' "$@" | sort -n | awk '{a[NR]=$1} END{print a[int((NR+1)/2)]}'; }
say() { echo "$@" | tee -a "$OUT"; }
mb() { awk -v b="$1" 'BEGIN{printf "%.0f", b/1000000}'; }
size() { docker image inspect --format '{{.Size}}' "$1"; }
build() { docker build "$@" >>"$LOG" 2>&1; }   # log lengkap di hasil/build.log

: > "$OUT"
say "=== HASIL PENGUKURAN TOKONUSA ($(date '+%F %T')) ==="
say ""
say "## Spesifikasi mesin (isi di C.4)"
say "CPU    : $(lscpu | awk -F: '/Model name/{gsub(/^ +/,"",$2); print $2}') ($(nproc) core terlihat oleh WSL)"
say "RAM    : $(free -h | awk '/Mem:/{print $2}') (dialokasikan ke WSL)"
say "OS     : $(. /etc/os-release; echo "$PRETTY_NAME") di $(uname -r)"
say "Docker : $(docker version --format '{{.Server.Version}}' 2>/dev/null) ; Compose $(docker compose version --short)"
say "Disk   : isi manual (SSD/HDD pada laptop kelompok)"
say ""

echo ">> Build image (pertama kali mengunduh base image, bisa beberapa menit)..."
docker pull -q node:22.12.0 >/dev/null; docker pull -q node:22.12.0-alpine3.21 >/dev/null
docker pull -q postgres:16.4-alpine >/dev/null; docker pull -q redis:7.4-alpine >/dev/null
build -t tokonusa-web:v1 -f web/Dockerfile.naive web/
build -t tokonusa-web:v2 -f web/Dockerfile.alpine web/
build -t tokonusa-web:1.0.0 web/
build -t tokonusa-worker:1.0.0 worker/

say "## Tabel 6. Ukuran image (MB, desimal; dari 'docker image inspect')"
S1=$(size tokonusa-web:v1); S2=$(size tokonusa-web:v2); S3=$(size tokonusa-web:1.0.0); SW=$(size tokonusa-worker:1.0.0)
pct() { awk -v a="$1" -v b="$2" 'BEGIN{printf "%+.0f%%", (a-b)/b*100}'; }
say "V1 single-stage, root (node:22.12.0)      : $(mb $S1) MB  (baseline)"
say "V2 single-stage, alpine                   : $(mb $S2) MB  ($(pct $S2 $S1) vs V1)"
say "V3 multi-stage + non-root (final)         : $(mb $S3) MB  ($(pct $S3 $S1) vs V1)"
say "Worker (final)                            : $(mb $SW) MB"
say "(Ukuran = docker image inspect .Size; ringkasan docker images ada di bawah)"
say "$(docker images --format 'table {{.Repository}}:{{.Tag}}\t{{.Size}}' | grep -E 'REPOSITORY|tokonusa-(web|worker):(v1|v2|1.0.0)')"
say ""

# --- Waktu build: V1 vs V3 ---
timed_build() { # tag, args...
  local t0 t1; t0=$(now); build "$@"; t1=$(now); elapsed "$t0" "$t1"
}
bench() { # nama, tag, dockerfile-args(lokasi build copy)
  local name=$1 tag=$2 df=$3 dir=$WORK/$1
  rm -rf "$dir"; cp -r web "$dir"
  local args=(-t "$tag"); [ -n "$df" ] && args+=(-f "$dir/$df"); args+=("$dir")
  local a=() b=() c=() i
  for i in $(seq $N); do a+=("$(timed_build "${args[@]}" --no-cache)"); done
  build "${args[@]}"                       # isi ulang cache
  for i in $(seq $N); do echo "// ubah-$i-$RANDOM" >> "$dir/src/server.js"; b+=("$(timed_build "${args[@]}")"); done
  for i in $(seq $N); do sed -i "s/\"description\": \".*\"/\"description\": \"uji-$i-$RANDOM\"/" "$dir/package.json"; c+=("$(timed_build "${args[@]}")"); done
  echo "$(median "${a[@]}") $(median "${b[@]}") $(median "${c[@]}")"
}
echo ">> Mengukur waktu build V1 lalu V3 (3x per skenario, bisa 10-20 menit)..."
read -r A1 B1 C1 <<<"$(bench v1 tokonusa-web:bench-v1 Dockerfile.naive)"
read -r A3 B3 C3 <<<"$(bench v3 tokonusa-web:bench-v3 "")"
say "## Tabel 7. Waktu build (detik, median dari $N kali)"
say "Build pertama tanpa cache (--no-cache)         : V1=$A1  V3=$A3"
say "Rebuild setelah mengubah kode sumber           : V1=$B1  V3=$B3"
say "Rebuild setelah mengubah package.json          : V1=$C1  V3=$C3"
say ""

# --- Waktu start ---
echo ">> Mengukur waktu start..."
docker compose down >>"$LOG" 2>&1 || true
ST=()
for i in $(seq $N); do
  docker compose down >>"$LOG" 2>&1
  t0=$(now); docker compose up -d --wait >>"$LOG" 2>&1; t1=$(now); ST+=("$(elapsed "$t0" "$t1")")
done
WT=()
for i in $(seq $N); do
  docker compose stop web >>"$LOG" 2>&1; docker compose rm -f web >>"$LOG" 2>&1
  t0=$(now); docker compose up -d --wait web >>"$LOG" 2>&1; t1=$(now); WT+=("$(elapsed "$t0" "$t1")")
done
say "## Tabel 8. Waktu start (detik, median dari $N kali, image sudah ada di cache)"
say "Container web hingga healthy (db & redis sudah jalan) : $(median "${WT[@]}")"
say "Seluruh stack (docker compose up -d --wait)           : $(median "${ST[@]}")"
say "Boot VM cloud (orde menit) dan VM TokoNusa 20-30 menit : dari literatur/data kasus, bukan ukuran sendiri"
say ""

# --- Uji fungsional ---
say "## Bukti uji fungsional (alur web -> db -> redis -> worker)"
say "\$ curl -X POST localhost:3000/orders"
say "$(curl -s -X POST localhost:3000/orders)"
sleep 2
say "\$ docker compose logs worker"
say "$(docker compose logs --no-log-prefix worker 2>&1 | tail -3)"
say "\$ docker compose exec web id   (harus bukan root)"
say "$(docker compose exec -T web id)"
say "\$ docker ps (status healthy)"
say "$(docker compose ps --format 'table {{.Service}}\t{{.Status}}')"
say ""

# --- Trivy ---
echo ">> Pemindaian Trivy..."
trivy() { docker run --rm -v "$PWD/hasil:/out" -v trivy-cache:/root/.cache aquasec/trivy:latest "$@"; }
scan() { # tag nama
  docker save "$1" -o "hasil/$2.tar"
  trivy image --quiet --input "/out/$2.tar" --scanners vuln -f json -o "/out/trivy-$2.json" >>"$LOG" 2>&1
  rm -f "hasil/$2.tar"
  local f=hasil/trivy-$2.json c
  c() { grep -c "\"Severity\": \"$1\"" "$f" || true; }
  printf '%-22s Critical=%s High=%s Medium=%s Low=%s\n' "$2" "$(c CRITICAL)" "$(c HIGH)" "$(c MEDIUM)" "$(c LOW)"
}
say "## Tabel 9. Ringkasan pemindaian Trivy (tanggal: $(date +%F))"
say "$(scan tokonusa-web:v1 web-v1)"
say "$(scan tokonusa-web:1.0.0 web-v3)"
say "$(scan tokonusa-worker:1.0.0 worker)"
say ""
say "## Temuan root pada baseline V1 (misconfig)"
say "$(trivy image --quiet --scanners misconfig tokonusa-web:v1 2>&1 | grep -iE 'DS-0002|root|USER' | head -5 || echo '(tidak ada keluaran; cek manual dengan: trivy image --scanners misconfig,vuln tokonusa-web:v1)')"
say ""
say "Contoh CVE untuk Tabel 10 (ambil dari file hasil/trivy-web-v1.json atau jalankan:"
say "  docker run --rm -v \$PWD/hasil:/out aquasec/trivy:latest convert --severity HIGH,CRITICAL -f table /out/trivy-web-v3.json )"
echo
echo "SELESAI. Lihat hasil/hasil-pengukuran.txt (log build: hasil/build.log)"
