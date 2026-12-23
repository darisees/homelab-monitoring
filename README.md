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

- Port 80 dan 443 hanya terbuka di `127.0.0.1`, jadi tidak bisa dibuka dari perangkat lain.
- PostgreSQL ada di jaringan internal. Hanya n8n yang tersambung ke sana, dengan akun yang bukan superuser.
- Rahasia ada di `.env`, yang tidak ikut ter-commit.

## Menjalankan

Butuh Docker Engine dan Docker Compose. Di Windows, jalankan dari dalam WSL 2.

```bash
bash scripts/setup.sh
docker compose up -d --wait
```

`setup.sh` membuat `.env` dengan rahasia acak dan sertifikat HTTPS lokal. Browser akan memperingatkan soal sertifikat ini karena dibuat sendiri, bukan oleh lembaga resmi.

Simpan `N8N_ENCRYPTION_KEY` dari `.env` di tempat lain yang aman. Tanpa kunci itu, kredensial yang tersimpan di n8n tidak bisa dibuka lagi.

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
