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

## 4. Expor com HTTPS (Exemplo Nginx + Rate Limit)

Como a `geo-api` escuta apenas em `127.0.0.1:8090`, coloque seu Nginx ou Caddy com SSL (Let's Encrypt) na frente:

```nginx
limit_req_zone $binary_remote_addr zone=geo_limit:10m rate=5r/s;

server {
    listen 443 ssl http2;
    server_name geo.seudominio.com.br;

    # Certificados Let's Encrypt / Certbot
    ssl_certificate     /etc/letsencrypt/live/geo.seudominio.com.br/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/geo.seudominio.com.br/privkey.pem;

    location / {
        limit_req zone=geo_limit burst=15 nodelay;
        proxy_pass http://127.0.0.1:8090;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_read_timeout 10s;
    }
}
```

---

## 5. Monitoramento e Manutenção

- **Conferir consumo real na VPS** (garantindo que os outros 2 sistemas seguem folgados):
  ```bash
  docker stats --no-stream contacerta-geo-postgis contacerta-geo-photon contacerta-geo-api
  ```
- **Atualização trimestral do Overture Maps**: basta atualizar `OVERTURE_RELEASE` com a release mais recente em [docs.overturemaps.org](https://docs.overturemaps.org/) e rodar:
  ```bash
  OVERTURE_RELEASE=2026-03-18.0 ./scripts/import_overture_br.sh
  ```
- **Atualização do Photon (OSM Brasil)**: apague o volume `geo_photon_data` e reinicie o container `geo-photon` de madrugada para baixar o extrato mais novo do Brasil.

---

## 6. Como apontar o app ContaCerta para esta VPS

No arquivo `lib/core/location/location_service.dart`, basta apontar `_nominatimHost` para `geo.seudominio.com.br` (ou ler dinamicamente do Firestore em `app_config/storage`, assim como o Micro-Gateway OCI!), enviar o header `X-Api-Key` e, opcionalmente, passar `lat` e `lon` da posição atual do usuário em `/search` para priorizar lojas da cidade do usuário.
