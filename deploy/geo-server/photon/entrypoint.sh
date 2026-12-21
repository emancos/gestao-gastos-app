#!/usr/bin/env bash
set -euo pipefail

DATA_DIR="/photon/photon_data"

has_index() {
  [ -d "${DATA_DIR}/node_1" ] || [ -d "${DATA_DIR}/opensearch" ]
}

if ! has_index; then
  echo "[photon] Índice não encontrado em ${DATA_DIR}. Procurando extrato 1.0 (Brasil)..."
  mkdir -p "${DATA_DIR}"

  CANDIDATE_URLS=(
    "${PHOTON_INDEX_URL:-}"
    "https://download1.graphhopper.com/public/south-america/brazil/photon-db-brazil-1.0-latest.tar.bz2"
    "https://download1.graphhopper.com/public/south-america/photon-db-south-america-1.0-latest.tar.bz2"
  )

  SELECTED_URL=""
  for url in "${CANDIDATE_URLS[@]}"; do
    [ -z "${url}" ] && continue
    echo "[photon] Testando URL: ${url}"
    if curl -fsIL --connect-timeout 10 "${url}" >/dev/null 2>&1; then
      SELECTED_URL="${url}"
      break
    fi
  done

  if [ -z "${SELECTED_URL}" ]; then
    echo "[photon] ERRO: Nenhuma URL de extrato 1.0 encontrada."
    echo "[photon] Defina PHOTON_INDEX_URL no docker-compose.yml."
    exit 1
  fi

  echo "[photon] Baixando e extraindo: ${SELECTED_URL}"
  curl -fSL "${SELECTED_URL}" | pbzip2 -cd | tar -x -C /photon
  echo "[photon] Extrato instalado com sucesso."
fi

echo "[photon] Iniciando servidor Photon 1.0 (${JAVA_OPTS:--Xms2g -Xmx4g})..."
exec java ${JAVA_OPTS:--Xms2g -Xmx4g} -jar /photon/photon.jar serve \
  -data-dir /photon \
  -listen-ip 0.0.0.0 \
  -listen-port 2322
