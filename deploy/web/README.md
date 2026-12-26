# ContaCerta Web (PWA) — Deploy Docker + Nginx (CLI)

Este diretório empacota o build estático do **ContaCerta Web** (`flutter build web --release`) em um container Nginx mínimo (~15 MB de RAM, compatível com `linux/arm64` / Oracle Cloud Free Tier).

O próprio container já entrega:
- Compressão **Gzip** para bundles JS/WASM/CSS/JSON do Flutter Web;
- **Zero cache** em `index.html`, `flutter_bootstrap.js`, `flutter_service_worker.js`, `manifest.json` e `version.json`;
- **Cache longo (30d)** para assets estáticos (`wasm`, `js`, imagens e fontes);
- **Fallback SPA** (`try_files $uri $uri/ /index.html;`) para todas as rotas do GoRouter;
- Cabeçalhos de segurança com `Cross-Origin-Opener-Policy: same-origin-allow-popups` (obrigatório para o **Login com Google** e **Backup no Google Drive** via popup).

---

## 1. Deploy Automático na VPS (`/opt/conta-certa`)

Ao fazer `git push` na branch `main` (ou acionar manualmente na aba **Actions**), o workflow [.github/workflows/deploy.yml](../../.github/workflows/deploy.yml):
1. Executa `flutter analyze` e `flutter test`.
2. Compila `flutter build web --release` e publica a imagem `linux/arm64` no GHCR (`ghcr.io/emancos/gestao-gastos-app-web:latest`).
3. Copia `deploy/web/docker-compose.yml` para `/opt/conta-certa/docker-compose.yml`, salva `CONTACERTA_WEB_IMAGE` em `/opt/conta-certa/.env`, faz `docker compose pull` e sobe o container na porta **`8095`**.

Teste local na VPS:

```bash
curl -i http://127.0.0.1:8095/healthz
# HTTP/1.1 200 OK
# ok
```

---

## 2. Configuração do Nginx na VPS (linha de comando)

Crie o arquivo de site `/etc/nginx/sites-available/contacerta`:

```bash
sudo nano /etc/nginx/sites-available/contacerta
```

Cole a configuração abaixo (substituindo `contacerta.integrasistemas.tec.br` pelo seu domínio):

```nginx
server {
    listen 80;
    listen [::]:80;
    server_name contacerta.integrasistemas.tec.br;

    location / {
        proxy_pass http://127.0.0.1:8095;
        proxy_http_version 1.1;

        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;

        # Preserva cabeçalhos de cache e segurança enviados pelo container
        proxy_buffering off;
        proxy_read_timeout 60s;
    }
}
```

Ative o site, valide a sintaxe e recarregue o Nginx:

```bash
sudo ln -sf /etc/nginx/sites-available/contacerta /etc/nginx/sites-enabled/contacerta
sudo nginx -t
sudo systemctl reload nginx
```

Emita e configure o certificado SSL (Let's Encrypt) com redirecionamento automático para HTTPS:

```bash
sudo certbot --nginx -d contacerta.integrasistemas.tec.br --redirect
```

> **Verificação após HTTPS:**
> ```bash
> curl -I https://contacerta.integrasistemas.tec.br/
> ```
> Confirme os cabeçalhos `Cache-Control: no-cache, no-store, must-revalidate` e `Cross-Origin-Opener-Policy: same-origin-allow-popups`.

---

## 3. Checklist Obrigatório (Firebase & APIs)

1. **Firebase Console → Authentication → Settings → Authorized domains:**
   - Adicione `contacerta.integrasistemas.tec.br` para liberar **Login com Google** e **Backup no Google Drive**.
2. **ContaCerta Geo API (`contacerta-geo`):**
   - Certifique-se de rodar a versão atualizada de `deploy/geo-server/api/main.py` (com `CORSMiddleware`).
   - Opcionalmente, defina no `.env` da geo-api: `CORS_ORIGINS=https://contacerta.integrasistemas.tec.br`.
3. **Micro-Gateway OCI (Comprovantes/Recibos):**
   - Garanta que o proxy do gateway responda aos cabeçalhos CORS (`Access-Control-Allow-Origin`, `Authorization`, `Content-Type`, métodos `GET, PUT, DELETE, OPTIONS`).
