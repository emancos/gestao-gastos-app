import asyncio
import hashlib
import json
import os
from contextlib import asynccontextmanager
from typing import Any

import asyncpg
import httpx
import redis.asyncio as aioredis
from fastapi import FastAPI, Header, HTTPException, Query
from fastapi.middleware.cors import CORSMiddleware

GEO_DB_HOST = os.environ.get("GEO_DB_HOST", "geo-postgis")
GEO_DB_PORT = int(os.environ.get("GEO_DB_PORT", "5432"))
GEO_DB_NAME = os.environ.get("GEO_DB_NAME", "contacerta_geo")
GEO_DB_USER = os.environ.get("GEO_DB_USER", "geo_user")
GEO_DB_PASSWORD = os.environ.get("GEO_DB_PASSWORD", "")
PHOTON_URL = os.environ.get("PHOTON_URL", "http://geo-photon:2322")
GEO_API_KEY = os.environ.get("GEO_API_KEY", "").strip()
CORS_ORIGINS = [
    o.strip()
    for o in os.environ.get("CORS_ORIGINS", "*").split(",")
    if o.strip()
]
REDIS_URL = os.environ.get("REDIS_URL", "").strip()
CACHE_TTL_SECONDS = int(os.environ.get("CACHE_TTL_SECONDS", "86400"))

db_pool: asyncpg.Pool | None = None
http_client: httpx.AsyncClient | None = None
redis_client: aioredis.Redis | None = None


@asynccontextmanager
async def lifespan(_: FastAPI):
    global db_pool, http_client, redis_client
    db_pool = await asyncpg.create_pool(
        host=GEO_DB_HOST,
        port=GEO_DB_PORT,
        user=GEO_DB_USER,
        password=GEO_DB_PASSWORD,
        database=GEO_DB_NAME,
        min_size=2,
        max_size=10,
    )
    http_client = httpx.AsyncClient(timeout=5.0)
    if REDIS_URL:
        try:
            normalized_redis = (
                REDIS_URL
                if REDIS_URL.startswith(("redis://", "rediss://", "unix://"))
                else f"redis://{REDIS_URL}"
            )
            redis_client = aioredis.from_url(
                normalized_redis, decode_responses=True
            )
        except Exception as exc:
            print(f"[geo-api] Aviso: Redis desativado ({exc})")
            redis_client = None
    try:
        yield
    finally:
        if redis_client:
            await redis_client.aclose()
        if http_client:
            await http_client.aclose()
        if db_pool:
            await db_pool.close()


app = FastAPI(title="ContaCerta Geo API (Overture + OSM)", lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS or ["*"],
    allow_credentials=False,
    allow_methods=["GET", "OPTIONS"],
    allow_headers=["X-Api-Key", "Content-Type", "Accept"],
)


def _verify_api_key(x_api_key: str | None) -> None:
    if GEO_API_KEY and x_api_key != GEO_API_KEY:
        raise HTTPException(status_code=401, detail="Invalid API key")


def _cache_key(prefix: str, params: dict[str, Any]) -> str:
    raw = json.dumps(params, sort_keys=True)
    digest = hashlib.sha256(raw.encode()).hexdigest()[:24]
    return f"contacerta:geo:{prefix}:{digest}"


async def _search_overture(
    q: str,
    limit: int,
    lat: float | None,
    lon: float | None,
) -> list[dict[str, Any]]:
    assert db_pool is not None
    async with db_pool.acquire() as conn:
        rows: list[asyncpg.Record] = []
        if lat is not None and lon is not None:
            # 1º passo (prioridade local): busca em até 50 km da posição atual
            # usando índice espacial GiST + substring/word_similarity.
            rows = await conn.fetch(
                """
                WITH qnorm AS (SELECT normalize_place_text($1) AS txt)
                SELECT
                  id, name, address, locality, region, postcode,
                  latitude, longitude,
                  ST_Distance(
                    geom,
                    ST_SetSRID(ST_MakePoint($3, $2), 4326)::geography
                  ) AS dist_m
                FROM overture_places, qnorm
                WHERE ST_DWithin(
                  geom,
                  ST_SetSRID(ST_MakePoint($3, $2), 4326)::geography,
                  50000
                )
                  AND (
                    search_text LIKE '%' || qnorm.txt || '%'
                    OR word_similarity(qnorm.txt, search_text) >= 0.45
                  )
                ORDER BY
                  (normalize_place_text(name) LIKE '%' || qnorm.txt || '%') DESC,
                  word_similarity(qnorm.txt, normalize_place_text(name)) DESC,
                  dist_m ASC
                LIMIT $4;
                """,
                q,
                lat,
                lon,
                limit,
            )

        # 2º passo (fallback nacional): só se não completou o limite localmente
        if len(rows) < limit:
            existing_ids = [r["id"] for r in rows]
            remaining = limit - len(rows)
            if lat is not None and lon is not None:
                extra = await conn.fetch(
                    """
                    WITH qnorm AS (SELECT normalize_place_text($1) AS txt)
                    SELECT
                      id, name, address, locality, region, postcode,
                      latitude, longitude,
                      ST_Distance(
                        geom,
                        ST_SetSRID(ST_MakePoint($3, $2), 4326)::geography
                      ) AS dist_m
                    FROM overture_places, qnorm
                    WHERE search_text LIKE '%' || qnorm.txt || '%'
                      AND NOT (id = ANY($5::text[]))
                    ORDER BY
                      (normalize_place_text(name) LIKE '%' || qnorm.txt || '%') DESC,
                      dist_m ASC
                    LIMIT $4;
                    """,
                    q,
                    lat,
                    lon,
                    remaining,
                    existing_ids,
                )
            else:
                extra = await conn.fetch(
                    """
                    WITH qnorm AS (SELECT normalize_place_text($1) AS txt)
                    SELECT
                      id, name, address, locality, region, postcode,
                      latitude, longitude
                    FROM overture_places, qnorm
                    WHERE search_text LIKE '%' || qnorm.txt || '%'
                      AND NOT (id = ANY($3::text[]))
                    ORDER BY
                      (normalize_place_text(name) LIKE '%' || qnorm.txt || '%') DESC,
                      confidence DESC
                    LIMIT $2;
                    """,
                    q,
                    remaining,
                    existing_ids,
                )
            rows = [*rows, *extra]

    results = []
    for r in rows:
        raw_region = (r["region"] or "").strip()
        clean_state = (
            raw_region[3:] if raw_region.upper().startswith("BR-") else raw_region
        ) or None
        parts = [
            p
            for p in [r["address"], r["locality"], clean_state, r["postcode"]]
            if p and str(p).strip()
        ]
        results.append(
            {
                "lat": str(r["latitude"]),
                "lon": str(r["longitude"]),
                "name": r["name"],
                "display_name": ", ".join([r["name"], *parts]) if parts else r["name"],
                "address": {
                    "road": r["address"],
                    "city": r["locality"],
                    "state": clean_state,
                    "postcode": r["postcode"],
                },
                "source": "overture",
            }
        )
    return results


async def _search_photon(
    q: str,
    limit: int,
    lat: float | None,
    lon: float | None,
) -> list[dict[str, Any]]:
    assert http_client is not None
    # Não enviar lang=pt: extratos GraphHopper do Photon 1.3 indexam 'default'
    # (nomes locais em português no Brasil), 'en', 'de' e 'fr'; lang=pt dá HTTP 400.
    params: dict[str, Any] = {"q": q, "limit": limit}
    if lat is not None and lon is not None:
        params["lat"] = lat
        params["lon"] = lon

    try:
        resp = await http_client.get(f"{PHOTON_URL}/api", params=params)
        if resp.status_code != 200:
            return []
        data = resp.json()
    except Exception:
        return []

    results = []
    for feat in data.get("features", []):
        props = feat.get("properties") or {}
        coords = (feat.get("geometry") or {}).get("coordinates") or []
        if len(coords) < 2:
            continue
        lon_v, lat_v = coords[0], coords[1]
        road = props.get("street") or props.get("name")
        house = props.get("housenumber")
        suburb = props.get("district") or props.get("locality")
        city = props.get("city") or props.get("county")
        state = props.get("state")
        postcode = props.get("postcode")
        name = props.get("name")

        display_parts = [
            p for p in [name, road, suburb, city, state, postcode] if p
        ]
        results.append(
            {
                "lat": str(lat_v),
                "lon": str(lon_v),
                "name": name,
                "display_name": ", ".join(dict.fromkeys(display_parts)),
                "address": {
                    "road": road,
                    "house_number": house,
                    "suburb": suburb,
                    "city": city,
                    "state": state,
                    "postcode": postcode,
                },
                "source": "osm_photon",
            }
        )
    return results


@app.get("/health")
async def health():
    return {"status": "ok"}


@app.get("/search")
async def search(
    q: str = Query(..., min_length=3, max_length=120),
    limit: int = Query(8, ge=1, le=20),
    lat: float | None = Query(None),
    lon: float | None = Query(None),
    x_api_key: str | None = Header(default=None),
):
    """Retorna lista no formato compatível com Nominatim jsonv2 (Overture + OSM)."""
    _verify_api_key(x_api_key)

    rounded_lat = round(lat, 2) if lat is not None else None
    rounded_lon = round(lon, 2) if lon is not None else None
    key = _cache_key(
        "search", {"q": q.strip().lower(), "limit": limit, "lat": rounded_lat, "lon": rounded_lon}
    )

    if redis_client:
        try:
            cached = await redis_client.get(key)
            if cached:
                return json.loads(cached)
        except Exception:
            pass

    overture_res, photon_res = await asyncio.gather(
        _search_overture(q, limit, lat, lon),
        _search_photon(q, limit, lat, lon),
    )

    # Intercala lojas (Overture) e endereços (OSM Photon) evitando duplicatas próximas
    merged: list[dict[str, Any]] = []
    seen: set[str] = set()
    for item in [*overture_res[:5], *photon_res[:5], *overture_res[5:], *photon_res[5:]]:
        sig = f"{(item.get('name') or '').lower()}|{round(float(item['lat']), 3)}|{round(float(item['lon']), 3)}"
        if sig in seen:
            continue
        seen.add(sig)
        merged.append(item)
        if len(merged) >= limit:
            break

    if redis_client and merged:
        try:
            await redis_client.setex(key, CACHE_TTL_SECONDS, json.dumps(merged))
        except Exception:
            pass

    return merged


@app.get("/reverse")
async def reverse(
    lat: float = Query(...),
    lon: float = Query(...),
    x_api_key: str | None = Header(default=None),
):
    """Geocodificação reversa combinando endereço OSM + loja Overture em até 35m."""
    _verify_api_key(x_api_key)

    key = _cache_key("reverse", {"lat": round(lat, 4), "lon": round(lon, 4)})
    if redis_client:
        try:
            cached = await redis_client.get(key)
            if cached:
                return json.loads(cached)
        except Exception:
            pass

    assert http_client is not None
    assert db_pool is not None

    async def _photon_reverse():
        try:
            r = await http_client.get(
                f"{PHOTON_URL}/reverse", params={"lat": lat, "lon": lon}
            )
            if r.status_code == 200:
                feats = r.json().get("features", [])
                return feats[0] if feats else None
        except Exception:
            return None
        return None

    async def _nearest_overture():
        async with db_pool.acquire() as conn:
            # Raio restrito (15m) para só identificar loja quando o usuário está
            # dentro do estabelecimento, sem confundir com lojas em avenidas vizinhas.
            return await conn.fetchrow(
                """
                SELECT name, address, locality, region, postcode
                FROM overture_places
                WHERE ST_DWithin(
                  geom,
                  ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography,
                  15
                )
                ORDER BY ST_Distance(
                  geom,
                  ST_SetSRID(ST_MakePoint($2, $1), 4326)::geography
                ) ASC
                LIMIT 1;
                """,
                lat,
                lon,
            )

    photon_feat, nearest_place = await asyncio.gather(
        _photon_reverse(), _nearest_overture()
    )

    props = (photon_feat or {}).get("properties") or {}
    raw_overture_region = (
        (nearest_place["region"] or "").strip() if nearest_place else ""
    )
    clean_overture_state = (
        raw_overture_region[3:]
        if raw_overture_region.upper().startswith("BR-")
        else raw_overture_region
    ) or None

    address = {
        "road": props.get("street") or (nearest_place["address"] if nearest_place else None),
        "house_number": props.get("housenumber"),
        "suburb": props.get("district") or props.get("locality"),
        "city": props.get("city") or props.get("county") or (nearest_place["locality"] if nearest_place else None),
        "state": props.get("state") or clean_overture_state,
        "postcode": props.get("postcode") or (nearest_place["postcode"] if nearest_place else None),
    }

    name = (nearest_place["name"] if nearest_place else None) or props.get("name")
    display_parts = [p for p in [name, address["road"], address["suburb"], address["city"], address["state"], address["postcode"]] if p]

    payload = {
        "lat": str(lat),
        "lon": str(lon),
        "name": name,
        "display_name": ", ".join(dict.fromkeys(display_parts)),
        "address": address,
    }

    if redis_client:
        try:
            await redis_client.setex(key, CACHE_TTL_SECONDS, json.dumps(payload))
        except Exception:
            pass

    return payload
