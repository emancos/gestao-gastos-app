# ContaCerta Geo Server — Implantação Overture Maps + OSM (Brasil)

Stack Docker 100% compatível com **ARM64 (`aarch64`)** para hospedar busca de **lojas/estabelecimentos locais (Overture Maps Places)** + **ruas, endereços e CEPs (OpenStreetMap via Photon)** na sua VPS **Oracle Always Free**.

---

## 1. Análise de Sustentabilidade da Carga de Trabalho (Oracle Free Tier)

**Hardware da VPS:** 4 vCPUs ARM64 (Ampere A1) • 24 GB RAM • 200 GB disco • Ubuntu 26.04  
**Carga existente:** 2 sistemas + PostgreSQL + Redis

### Veredito: **SIM, é sustentável**, desde que respeite os limites de container e o recorte exclusivo do Brasil.

| Recurso | Orçamento do Geo Server (com limites no Docker) | Sobra para SO + seus 2 sistemas + Postgres + Redis | Avaliação |
| :--- | :---: | :---: | :--- |
| **RAM** | **~6 a 9,5 GB máx.** (`geo-photon`: 5 GB • `geo-postgis`: 4 GB • `geo-api`: 512 MB) | **~14,5 GB livres** | **Confortável**, desde que seus outros 2 sistemas + Postgres/Redis usem até ~10–12 GB no pico. |
| **Disco** | **~22 a 28 GB** (Photon Brasil ~15 GB + PostGIS Overture Brasil ~5 GB + imagens ~4 GB) | **~170 GB livres** (menos de 15% do disco) | **Muito folgado.** |
| **CPU (operação normal)** | **5% a 15%** de 4 cores ARM64 (com cache Redis) | **> 85% livre** | **Excelente** — buscas levam ~15–40 ms. |
| **CPU/IO (importação inicial)** | Pico de 2 cores / 3 GB RAM por ~15–30 min | 2 cores garantidos livres (`--cpus=2.0`) | **Seguro** se executado de madrugada. |

### Pontos de atenção importantes na convivência com os outros 2 sistemas
1. **Nunca remova `mem_limit` e `cpus`** do [docker-compose.yml](docker-compose.yml): eles impedem que o Photon (Java/OpenSearch) ou o PostGIS roubem memória dos seus outros 2 sistemas em caso de pico.
2. **Use o recorte exclusivo do Brasil** (nunca o planeta inteiro, que exige >80 GB de RAM).
3. **Ative o cache no Redis existente** (`REDIS_URL` no `.env`): como muitas buscas se repetem (ex.: mercados e shoppings da mesma cidade) e a geocodificação reversa arredonda coordenadas, o cache em Redis derruba o uso de CPU em mais de **80%**.
4. **Atualização trimestral de madrugada**: o script [import_overture_br.sh](scripts/import_overture_br.sh) faz carga via tabela temporária (`staging_overture`) em transação única (zero downtime), e já roda limitado a `--memory=3g --cpus=2.0`.

---

## 2. Arquitetura do Stack

```text
App ContaCerta (Flutter)
   │  GET /search?q=padaria&lat=-23.56&lon=-46.65
   │  GET /reverse?lat=-23.56&lon=-46.65
   ▼
Nginx / Caddy (HTTPS + Rate Limit)
   ▼
geo-api (FastAPI • 512 MB RAM • 127.0.0.1:8090)
   ├── Cache opcional no Redis da VPS (TTL 24h)
   ├── geo-postgis (PostGIS + pg_trgm • Overture Maps Places Brasil)  ──► Lojas/comércios locais
   └── geo-photon  (OpenSearch • Extrato OSM Brasil)                  ──► Ruas, números, bairros e CEPs
```

A `geo-api` devolve o **mesmo formato JSON do Nominatim (`jsonv2`)**, facilitando a troca da URL no `LocationService` do app sem reescrever o parser!

---

## 3. Passo a Passo de Implantação (Ubuntu 26.04 ARM64)

### Passo 1 — Pré-requisitos na VPS
Verifique se Docker e Docker Compose v2 estão instalados:
```bash
docker --version
docker compose version
free -h
df -h
```

### Passo 2 — Copiar os arquivos e configurar `.env`
```bash
mkdir -p /opt/contacerta-geo
# Copie a pasta deploy/geo-server/ para /opt/contacerta-geo
cd /opt/contacerta-geo

cp .env.example .env
nano .env
```
Preencha `GEO_DB_PASSWORD` e `GEO_API_KEY` (gere uma chave forte com `openssl rand -hex 32`).  
Se quiser aproveitar o Redis que já roda na VPS (ex.: banco `3` isolado), informe `REDIS_URL=redis://host.docker.internal:6379/3` (ou o IP da bridge Docker `172.17.0.1`).

### Passo 3 — Subir os containers (PostGIS + Photon Brasil + API)
```bash
chmod +x photon/entrypoint.sh scripts/import_overture_br.sh
docker compose up -d --build
```
> **Primeira inicialização do Photon:** o container `geo-photon` baixará automaticamente o índice pré-compilado do Brasil (`~15 GB` descompactado). Acompanhe o progresso com:
> ```bash
> docker logs -f contacerta-geo-photon
> ```

### Passo 4 — Importar as lojas do Brasil (Overture Maps Places)
Após o `contacerta-geo-postgis` estar saudável (`docker ps`), execute a importação (idealmente fora do horário de pico dos outros sistemas):
```bash
./scripts/import_overture_br.sh
```
O script usa **DuckDB** com leitura remota filtrada no S3 do Overture Maps (baixa **somente** os POIs do Brasil, não o planeta inteiro), importa no PostGIS e apaga o CSV temporário ao final.

### Passo 5 — Testar localmente na VPS
```bash
# Health check
curl http://127.0.0.1:8090/health

# Buscar loja próxima a uma coordenada (ex: São Paulo)
curl -H "X-Api-Key: SUA_CHAVE" \
  "http://127.0.0.1:8090/search?q=padaria&lat=-23.5614&lon=-46.6558&limit=5"

# Geocodificação reversa (identifica endereço + loja em até 35m)
curl -H "X-Api-Key: SUA_CHAVE" \
  "http://127.0.0.1:8090/reverse?lat=-23.5614&lon=-46.6558"
```

---

## 4. Expor com HTTPS via Nginx Proxy Manager (ou Nginx)

Se você usa **Nginx Proxy Manager (NPM)** em Docker na mesma VPS:
1. No `docker-compose.yml`, certifique-se de que a porta da `geo-api` aceita o tráfego interno do Docker (`"${GEO_API_PORT:-8090}:8000"`, mantendo a porta `8090` fechada no firewall/Security List da Oracle).
2. No painel do NPM (**Proxy Hosts → Add Proxy Host**):
   - **Domain Names**: `geo-api.integrasistemas.tec.br`
   - **Scheme**: `http`
   - **Forward Hostname / IP**: IP da gateway Docker (ex.: `172.27.0.1`) ou `contacerta-geo-api` (se estiverem na mesma rede Docker)
   - **Forward Port**: `8090` (ou `8000` se na mesma rede Docker)
   - **SSL**: Let's Encrypt + *Force SSL* + *HTTP/2*

Se preferir Nginx tradicional diretamente no host:

```nginx
limit_req_zone $binary_remote_addr zone=geo_limit:10m rate=5r/s;

server {
    listen 443 ssl http2;
    server_name geo-api.integrasistemas.tec.br;

    # Certificados Let's Encrypt / Certbot
    ssl_certificate     /etc/letsencrypt/live/geo-api.integrasistemas.tec.br/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/geo-api.integrasistemas.tec.br/privkey.pem;

    location / {
        limit_req zone=geo_limit burst=15 nodelay;
        proxy_pass http://127.0.0.1:8090;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_read_timeout 12s;
    }
}
```

---

## 5. Monitoramento e Manutenção

- **Conferir consumo real na VPS** (garantindo que os outros 2 sistemas seguem folgados):
  ```bash
  docker stats --no-stream contacerta-geo-postgis contacerta-geo-photon contacerta-geo-api
  ```
- **Atualização trimestral do Overture Maps** (schema v2.0+ com `taxonomy.primary` / `basic_category`, via `python:3.12-slim` + `duckdb` nativo ARM64):
  ```bash
  OVERTURE_RELEASE=2026-12-16.0 ./scripts/import_overture_br.sh
  ```
- **Atualização do Photon 1.3 (OSM Brasil — OpenSearch 3.5+)**: apague o volume `geo_photon_data` e reinicie o container `geo-photon` de madrugada para baixar o extrato mais novo em `https://download1.graphhopper.com/public/south-america/brazil/photon-db-brazil-1.0-latest.tar.bz2`.

---

## 6. Integração com o App ContaCerta (via Firestore `app_config/geo`)

O aplicativo já está integrado com esta API em `lib/core/location/location_service.dart` (usando busca com prioridade espacial local de 50 km + fallback automático para o OpenStreetMap Nominatim público caso a VPS fique fora do ar).

Para ativar sem precisar gerar um novo APK, basta criar o documento **`app_config/geo`** no Firestore Database:

```json
{
  "baseUrl": "https://geo-api.integrasistemas.tec.br",
  "apiKey": "SUA_GEO_API_KEY",
  "enabled": true
}
```

> As regras em `firestore.rules` (`match /app_config/{docId}`) já permitem leitura apenas para usuários autenticados e bloqueiam escrita pelo app.
