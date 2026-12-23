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
