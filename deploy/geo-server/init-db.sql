-- Extensões geoespaciais e de busca fuzzy (tolerante a acentos e erros)
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;

-- Função imutável para indexar texto normalizado (sem acento e minúsculo)
CREATE OR REPLACE FUNCTION normalize_place_text(input text)
RETURNS text
LANGUAGE sql
IMMUTABLE
PARALLEL SAFE
AS $$
  SELECT lower(unaccent(coalesce(input, '')));
$$;

-- Tabela principal de estabelecimentos/lojas do Overture Maps (recorte Brasil)
CREATE TABLE IF NOT EXISTS overture_places (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  category TEXT,
  address TEXT,
  locality TEXT,
  region TEXT,
  postcode TEXT,
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  confidence REAL DEFAULT 0.0,
  search_text TEXT GENERATED ALWAYS AS (
    normalize_place_text(
      coalesce(name, '') || ' ' ||
      coalesce(address, '') || ' ' ||
      coalesce(locality, '') || ' ' ||
      coalesce(postcode, '')
    )
  ) STORED,
  geom geography(Point, 4326) GENERATED ALWAYS AS (
    ST_SetSRID(ST_MakePoint(longitude, latitude), 4326)::geography
  ) STORED
);

-- Índices criados após a carga inicial (ou mantidos em atualizações)
CREATE INDEX IF NOT EXISTS idx_overture_places_search_trgm
  ON overture_places USING GIN (search_text gin_trgm_ops);

CREATE INDEX IF NOT EXISTS idx_overture_places_geom
  ON overture_places USING GIST (geom);

-- Índice funcional para busca instantânea por CEP com ou sem hífen (ex.: 59300000)
CREATE INDEX IF NOT EXISTS idx_overture_places_postcode_digits
  ON overture_places ((replace(coalesce(postcode, ''), '-', '')));
