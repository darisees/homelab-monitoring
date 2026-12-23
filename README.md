# Homelab Monitoring

Homelab berbasis Docker Compose di laptop: Nginx, n8n, PostgreSQL, backup, Prometheus, Grafana, dan MikroTik.

Rencana dan progres: [papan project](https://github.com/users/darisees/projects/2)

## Yang sudah jalan

| Layanan | Tugas | Akses |
|---|---|---|
| Nginx | Reverse proxy, satu-satunya pintu masuk | `https://*.localhost` |
| n8n | Otomatisasi workflow | https://n8n.localhost |
| n8n runner | Menjalankan kode dari Code node secara terpisah | Internal |
| PostgreSQL | Database n8n | Internal |
| Backup | Menyimpan database dan file n8n tiap 24 jam | Internal |
| Grafana | Dashboard | https://grafana.localhost |
| Prometheus | Mengumpulkan dan menyimpan metrik selama 15 hari | Internal |
| node-exporter, cAdvisor, postgres-exporter | Sumber metrik laptop, container, dan PostgreSQL | Internal |
| Alertmanager | Mengirim alert ke Discord | Internal |

- Port 80 dan 443 hanya terbuka di `127.0.0.1`, jadi tidak bisa dibuka dari perangkat lain.
- PostgreSQL ada di jaringan internal. n8n memakai akun yang bukan superuser, dan postgres-exporter memakai akun yang hanya bisa membaca statistik.
- Prometheus tidak punya login, jadi hanya bisa dijangkau dari jaringan monitoring.
- Rahasia ada di `.env`, yang tidak ikut ter-commit.

## Menjalankan

Butuh Docker Engine dan Docker Compose. Di Windows, jalankan dari dalam WSL 2.

```bash
bash scripts/setup.sh
docker compose up -d --wait
```

`setup.sh` membuat `.env` dengan rahasia acak (atau menambahkan variabel yang belum ada) dan sertifikat HTTPS lokal. Browser akan memperingatkan soal sertifikat ini karena dibuat sendiri, bukan oleh lembaga resmi.

Simpan `N8N_ENCRYPTION_KEY` dari `.env` di tempat lain yang aman. Tanpa kunci itu, kredensial yang tersimpan di n8n tidak bisa dibuka lagi.

## Monitoring

Buka https://grafana.localhost, lalu masuk dengan user `admin` dan `GRAFANA_ADMIN_PASSWORD` dari `.env`. Dashboard Homelab langsung tampil. Isinya dibaca dari `grafana/dashboards/homelab.json`, jadi perubahan dilakukan di file itu, bukan lewat tampilan Grafana.

`GRAFANA_ADMIN_PASSWORD` hanya dibaca saat Grafana pertama kali dijalankan. Setelah itu, password diganti di https://grafana.localhost/profile/password.

Angka CPU dan RAM berasal dari Linux di WSL, bukan seluruh Windows. Untuk disk, kapasitas C: dan D: ikut terbaca.

Kalau database sudah ada sebelum monitoring dipasang, buat akun pembaca statistiknya sekali:

```bash
bash scripts/setup.sh
docker compose up -d --wait
docker compose exec postgres sh /docker-entrypoint-initdb.d/20-monitoring.sh
```

## Alert ke Discord

Isi `DISCORD_WEBHOOK_URL` di `.env` dengan webhook channel Discord, lalu jalankan `docker compose up -d --wait`.

| Alert | Muncul saat |
|---|---|
| ContainerMati | Sebuah container hilang lebih dari 1 menit |
| ContainerTidakSehat | Healthcheck gagal lebih dari 3 menit, termasuk saat backup terakhir terlalu lama |
| SumberMetrikMati | Prometheus tidak bisa mengambil metrik lebih dari 2 menit |
| RamHampirPenuh | RAM WSL di atas 90% selama 5 menit |
| DiskHampirPenuh | Disk di atas 90% selama 10 menit |

Aturannya ada di `prometheus/rules/homelab.yml`, dan bentuk pesannya di `alertmanager/discord.tmpl`. Untuk mencoba, matikan satu layanan, tunggu sekitar 2 menit, lalu nyalakan lagi:

```bash
docker compose stop n8n-runner
docker compose start n8n-runner
```

Alert dikirim dari laptop ini juga. Kalau laptop, Prometheus, atau Alertmanager mati, tidak ada pesan yang terkirim.

## Backup dan restore

Container `backup` memeriksa tiap jam dan membuat backup baru kalau yang terakhir sudah lebih dari 24 jam. Cara ini dipakai karena laptop tidak selalu menyala, jadi jadwal jam tetap bisa terlewat. Hasilnya ada di `backups/`, dan 7 backup terbaru disimpan.

```bash
docker compose exec backup backup.sh once   # backup sekarang
./scripts/restore-test.sh                   # uji backup di salinan terpisah
./scripts/restore.sh                        # kembalikan backup terbaru, data sekarang diganti
```

`restore-test.sh` membuat backup baru, memulihkannya ke salinan terpisah, menyalakan n8n dari hasilnya, lalu membandingkan jumlah data dengan aslinya. Data asli tidak disentuh.

Kunci enkripsi n8n sengaja tidak ikut di backup. Restore di komputer lain butuh `N8N_ENCRYPTION_KEY` yang sama di `.env`.

Backup masih berada di laptop yang sama, jadi belum melindungi dari kerusakan disk.
