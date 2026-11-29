# Prototipe TokoNusa (Kelompok 1)

Jalankan dari folder ini di dalam Ubuntu (WSL), bukan di PowerShell.

    ./siapkan.sh                 # buat secrets/db_password.txt dan .env
    docker compose up --build -d # jalankan 4 container (web, worker, db, redis)
    curl -X POST localhost:3000/orders
    docker compose logs worker   # harus muncul "kirim notifikasi untuk ..."
    docker compose down          # hentikan (data tetap di volume pgdata)

Pengukuran otomatis untuk Tabel 6-9 laporan:

    ./ukur.sh                    # hasil di hasil/hasil-pengukuran.txt

Catatan: web/Dockerfile.alpine (V2) dan start_interval pada healthcheck web
ditambahkan agar pengukuran Tabel 6 dan 8 lengkap dan teliti.
