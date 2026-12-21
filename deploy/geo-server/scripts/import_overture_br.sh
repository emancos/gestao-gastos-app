#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# Importa os estabelecimentos/lojas do BRASIL do Overture Maps (Places)
# usando DuckDB (leitura remota filtrada por bounding box — baixa apenas Brasil)
# e carrega em lote no PostGIS (contacerta-geo-postgis).
#
# Compatível com Ubuntu 26.04 ARM64 (Oracle Always Free).
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
DATA_DIR="${ROOT_DIR}/data"
CSV_FILE="${DATA_DIR}/overture_places_br.csv"

# Release do Overture Maps (verifique a mais recente em https://docs.overturemaps.org/)
OVERTURE_RELEASE="${OVERTURE_RELEASE:-2026-12-16.0}"
MIN_CONFIDENCE="${MIN_CONFIDENCE:-0.5}"

if [ -f "${ROOT_DIR}/.env" ]; then
  # shellcheck disable=SC1091
  source "${ROOT_DIR}/.env"
fi

GEO_DB_NAME="${GEO_DB_NAME:-contacerta_geo}"
GEO_DB_USER="${GEO_DB_USER:-geo_user}"

mkdir -p "${DATA_DIR}"

echo "[1/4] Extraindo Overture Maps Places (Brasil, release ${OVERTURE_RELEASE}) via DuckDB..."
echo "      (usa leitura remota S3 por bounding box — não baixa o planeta inteiro)"

# Usa python:3.12-slim (já em cache local e nativo ARM64) + duckdb Python
docker run --rm \
  --memory=3g \
  --cpus=2.0 \
  -e OVERTURE_RELEASE="${OVERTURE_RELEASE}" \
  -e MIN_CONFIDENCE="${MIN_CONFIDENCE}" \
  -v "${DATA_DIR}:/data" \
  python:3.12-slim \
  bash -c '
    set -euo pipefail
    pip install --no-cache-dir -q duckdb
    python3 - << "PY"
import os
import duckdb

release = os.environ["OVERTURE_RELEASE"]
min_conf = float(os.environ["MIN_CONFIDENCE"])

con = duckdb.connect()
con.execute("INSTALL spatial; LOAD spatial;")
con.execute("INSTALL httpfs; LOAD httpfs;")
con.execute("SET s3_region=\x27us-west-2\x27;")
con.execute("SET memory_limit=\x272500MB\x27;")
con.execute("SET threads=2;")

query = f"""
COPY (
  SELECT
    id,
    names.primary AS name,
    COALESCE(taxonomy.primary, basic_category) AS category,
    addresses[1].freeform AS address,
    addresses[1].locality AS locality,
    addresses[1].region AS region,
    addresses[1].postcode AS postcode,
    ST_Y(geometry) AS latitude,
    ST_X(geometry) AS longitude,
    confidence
  FROM read_parquet(
    \x27s3://overturemaps-us-west-2/release/{release}/theme=places/type=place/*.parquet\x27,
    filename=true,
    hive_partitioning=1
  )
  WHERE bbox.xmin BETWEEN -74.0 AND -34.7
    AND bbox.ymin BETWEEN -33.8 AND 5.3
    AND addresses[1].country = \x27BR\x27
    AND names.primary IS NOT NULL
    AND length(trim(names.primary)) >= 2
    AND confidence >= {min_conf}
) TO \x27/data/overture_places_br.csv\x27 (HEADER, FORMAT CSV);
"""
con.execute(query)
print("Extração concluída com sucesso.")
PY
  '

echo "[2/4] Arquivo extraído: $(du -h "${CSV_FILE}" | cut -f1)"
echo "[3/4] Carregando em lote no PostgreSQL/PostGIS (tabela overture_places)..."

# Carrega via staging table para troca atômica (zero downtime nas buscas!)
docker exec -i contacerta-geo-postgis psql -U "${GEO_DB_USER}" -d "${GEO_DB_NAME}" <<'SQL'
BEGIN;

CREATE TEMP TABLE staging_overture (
  id TEXT,
  name TEXT,
  category TEXT,
  address TEXT,
  locality TEXT,
  region TEXT,
  postcode TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  confidence REAL
);

COPY staging_overture (
  id, name, category, address, locality, region, postcode, latitude, longitude, confidence
) FROM '/import/overture_places_br.csv' WITH (FORMAT csv, HEADER true);

TRUNCATE TABLE overture_places;

INSERT INTO overture_places (
  id, name, category, address, locality, region, postcode, latitude, longitude, confidence
)
SELECT DISTINCT ON (id)
  id, name, category, address, locality, region, postcode, latitude, longitude, confidence
FROM staging_overture
WHERE latitude IS NOT NULL AND longitude IS NOT NULL;

COMMIT;

ANALYZE overture_places;
SELECT count(*) AS total_lojas_brasil FROM overture_places;
SQL

echo "[4/4] Limpando arquivo temporário para economizar disco..."
rm -f "${CSV_FILE}"

echo "Concluído! Overture Maps Places (Brasil) pronto para buscas."
