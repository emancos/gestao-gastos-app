# ContaCerta Web (PWA) — Deploy Docker + Nginx Proxy Manager (NPM)

Este diretório empacota o build estático do **ContaCerta Web** (`flutter build web --release`) em um container Nginx mínimo (~15 MB de RAM, compatível com `linux/arm64` / Oracle Cloud Free Tier).

- O container interno cuida apenas de servir os arquivos estáticos, o fallback de rotas SPA (`try_files`) e `/healthz`.
- **SSL, cache, compressão e cabeçalhos de segurança** ficam centralizados no **Nginx Proxy Manager (NPM)**.

---

## 1. Deploy Automático na VPS (`/opt/conta-certa`)

Ao fazer `git push` na branch `main` (ou acionar manualmente na aba **Actions**), o workflow [.github/workflows/deploy.yml](../../.github/workflows/deploy.yml):
1. Executa `flutter analyze` e `flutter test`.
2. Compila `flutter build web --release` e publica a imagem `linux/arm64` no GHCR (`ghcr.io/emancos/gestao-gastos-app-web:latest`).
3. Copia `deploy/web/docker-compose.yml` para `/opt/conta-certa/docker-compose.yml` na VPS, atualiza o `.env`, faz `docker compose pull` e sobe o container na porta **`8095`**.

Teste rápido na VPS após o deploy:

```bash
curl -i http://127.0.0.1:8095/healthz
# HTTP/1.1 200 OK
# ok
```

> **Deploy manual (opcional):** caso queira rodar localmente sem CI/CD:
> ```bash
> flutter build web --release
> rm -rf deploy/web/dist && cp -r build/web deploy/web/dist
> cd deploy/web && docker compose up -d --build
> ```

---

## 2. Configuração Básica no Nginx Proxy Manager (NPM)

No painel do NPM, vá em **Hosts → Proxy Hosts → Add Proxy Host**:

### Aba **Details**
- **Domain Names:** `contacerta.integrasistemas.tec.br` *(ou o domínio desejado)*
- **Scheme:** `http`
- **Forward Hostname / IP:** `172.27.0.1` *(gateway da rede Docker usado nos seus demais serviços)*
- **Forward Port:** `8095`
- **Cache Assets:** **Desligado** *(importante: o cache seletivo correto fica na aba Advanced abaixo, para evitar que o navegador fique preso em versões antigas do `index.html` / `flutter_bootstrap.js`)*
- **Block Common Exploits:** **Ligado**
- **Websockets Support:** **Ligado**

### Aba **SSL**
- **SSL Certificate:** *Request a new SSL Certificate* (Let's Encrypt)
- **Force SSL:** **Ligado**
- **HTTP/2 Support:** **Ligado**
- **HSTS Enabled:** **Ligado**

---

## 3. Configuração Avançada no Nginx Proxy Manager (NPM)

Na aba **Advanced → Custom Nginx Configuration**, cole o bloco abaixo. Ele configura:
- **Gzip** para os bundles JS/WASM/JSON/CSS do Flutter Web;
- **Zero cache** no entrypoint (`index.html`, `flutter_bootstrap.js`, `manifest.json`, `version.json`) para entregas imediatas após cada deploy;
- **Cache longo (30 dias)** para assets estáticos (`wasm`, `js`, `png`, fontes);
- **Cabeçalhos de segurança** com `Cross-Origin-Opener-Policy: same-origin-allow-popups` (obrigatório para o **Login com Google** e **Backup no Google Drive** via popup funcionarem sem bloqueio do navegador).

```nginx
# Compressão Gzip para bundles do Flutter Web
gzip on;
gzip_vary on;
gzip_proxied any;
gzip_comp_level 6;
gzip_min_length 1024;
gzip_types
    text/plain
    text/css
    text/javascript
    application/javascript
    application/json
    application/manifest+json
    application/wasm
    image/svg+xml;

# Cabeçalhos de segurança (compatíveis com Firebase Auth / Google Drive OAuth Popup)
add_header X-Content-Type-Options "nosniff" always;
add_header Referrer-Policy "strict-origin-when-cross-origin" always;
add_header X-Frame-Options "SAMEORIGIN" always;
add_header Cross-Origin-Opener-Policy "same-origin-allow-popups" always;

# Entrypoint e service worker: NUNCA cachear (atualização imediata após deploy)
location ~* ^/(|index\.html|flutter_bootstrap\.js|flutter_service_worker\.js|version\.json|manifest\.json)$ {
    proxy_pass $forward_scheme://$server:$port;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    add_header Cache-Control "no-cache, no-store, must-revalidate" always;
    add_header Pragma "no-cache" always;
    add_header Cross-Origin-Opener-Policy "same-origin-allow-popups" always;
}

# Assets estáticos do Flutter Web: cache longo no navegador
location ~* \.(js|css|wasm|png|jpg|jpeg|gif|ico|svg|woff|woff2|ttf|otf)$ {
    proxy_pass $forward_scheme://$server:$port;
    proxy_set_header Host $host;
    proxy_set_header X-Real-IP $remote_addr;
    proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
    proxy_set_header X-Forwarded-Proto $scheme;
    expires 30d;
    add_header Cache-Control "public, max-age=2592000, immutable" always;
    add_header X-Content-Type-Options "nosniff" always;
}
```

> **Dica:** após salvar, teste no navegador com `Ctrl + Shift + R` e verifique na aba **Network (DevTools)** que `index.html` retorna `Cache-Control: no-cache, no-store, must-revalidate` e `main.dart.js` retorna `content-encoding: gzip`.

---

## 4. Checklist Obrigatório (Firebase & APIs)

1. **Firebase Console → Authentication → Settings → Authorized domains:**
   - Adicione o domínio configurado no NPM (ex.: `contacerta.integrasistemas.tec.br`) para liberar **Login com Google** e **Backup no Google Drive**.
2. **ContaCerta Geo API (`contacerta-geo`):**
   - Certifique-se de rodar a versão atualizada de `deploy/geo-server/api/main.py` (que inclui `CORSMiddleware`).
   - Opcionalmente, restrinja no `.env` da geo-api: `CORS_ORIGINS=https://contacerta.integrasistemas.tec.br`.
3. **Micro-Gateway OCI (Comprovantes/Recibos):**
   - Caso utilize upload/visualização de recibos na Web, garanta que o proxy do gateway responda CORS (`Access-Control-Allow-Origin`, `Authorization`, `Content-Type`, métodos `GET, PUT, DELETE, OPTIONS`).
