import asyncio
import hashlib
import json
import math
import os
import re
import unicodedata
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

_CEP_REGEX = re.compile(r"\b(\d{5})-?(\d{3})\b")
_NON_ALNUM_REGEX = re.compile(r"[^a-z0-9]+")
_PT_STOPWORDS = frozenset(
    {"de", "da", "do", "das", "dos", "em", "na", "no", "nas", "nos", "e", "a", "o"}
)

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


def _strip_accents(text: str) -> str:
    nfkd = unicodedata.normalize("NFKD", text or "")
    return "".join(ch for ch in nfkd if not unicodedata.combining(ch)).lower()


def parse_search_query(raw_query: str) -> dict[str, Any]:
    """Normaliza a consulta separando tokens e detectando CEP (com ou sem hífen).

    Exemplos:
    - "Santa Rita Caicó" -> tokens=["santa", "rita", "caico"], cep=None
    - "Santa Rita, Caicó" -> tokens=["santa", "rita", "caico"], cep=None
    - "Santa Rita 59300000" -> tokens=["santa", "rita"], cep_digits="59300000", cep_hyphen="59300-000"
    """
    raw = raw_query.strip()
    cep_match = _CEP_REGEX.search(raw)
    cep_digits: str | None = None
    cep_hyphen: str | None = None
    text_without_cep = raw

    if cep_match:
        cep_digits = f"{cep_match.group(1)}{cep_match.group(2)}"
        cep_hyphen = f"{cep_match.group(1)}-{cep_match.group(2)}"
        text_without_cep = (
            raw[: cep_match.start()] + " " + raw[cep_match.end() :]
        ).strip()

    normalized_text = _strip_accents(text_without_cep)
    raw_tokens = [
        t for t in _NON_ALNUM_REGEX.split(normalized_text) if t
    ]

    # Remove stopwords curtas apenas quando há outros termos relevantes
    filtered = [
        t
        for t in raw_tokens
        if (len(t) >= 2 or t.isdigit()) and t not in _PT_STOPWORDS
    ]
    tokens = (filtered or [t for t in raw_tokens if len(t) >= 2])[:8]

    # Para o Photon (OSM), normaliza CEP sem hífen -> XXXXX-XXX e limpa espaços extras
    photon_query = _CEP_REGEX.sub(r"\1-\2", raw)
    photon_query = re.sub(r"\s+", " ", photon_query).strip(" ,;-")

    return {
        "raw": raw,
        "tokens": tokens,
        "cep_digits": cep_digits,
        "cep_hyphen": cep_hyphen,
        "photon_query": photon_query or raw,
    }


def _haversine_km(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371.0
    d_lat = math.radians(lat2 - lat1)
    d_lon = math.radians(lon2 - lon1)
    a = (
        math.sin(d_lat / 2) ** 2
        + math.cos(math.radians(lat1))
        * math.cos(math.radians(lat2))
        * math.sin(d_lon / 2) ** 2
    )
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))


def score_search_result(
    item: dict[str, Any],
    parsed: dict[str, Any],
    lat: float | None,
    lon: float | None,
) -> float:
    """Pontua resultados combinados (Overture + Photon) priorizando cidade, CEP,
    nome correspondente e proximidade."""
    score = 0.0
    addr = item.get("address") or {}

    name_norm = _strip_accents(str(item.get("name") or ""))
    city_norm = _strip_accents(str(addr.get("city") or ""))
    suburb_norm = _strip_accents(str(addr.get("suburb") or ""))
    road_norm = _strip_accents(str(addr.get("road") or ""))
    display_norm = _strip_accents(str(item.get("display_name") or ""))
    postcode_digits = re.sub(r"\D", "", str(addr.get("postcode") or ""))

    cep_digits = parsed.get("cep_digits")
    if cep_digits and postcode_digits:
        if postcode_digits == cep_digits:
            score += 120.0
        elif postcode_digits[:5] == cep_digits[:5]:
            score += 65.0

    tokens: list[str] = parsed.get("tokens") or []
    matched_tokens = 0
    for token in tokens:
        matched_here = False
        if token in name_norm:
            score += 28.0
            matched_here = True
        if token in city_norm or token in suburb_norm:
            score += 34.0
            matched_here = True
        if token in road_norm:
            score += 14.0
            matched_here = True
        if not matched_here and token in display_norm:
            score += 10.0
            matched_here = True
        if matched_here:
            matched_tokens += 1

    if tokens and matched_tokens == len(tokens):
        score += 45.0

    if lat is not None and lon is not None:
        try:
            item_lat = float(item["lat"])
            item_lon = float(item["lon"])
            dist_km = _haversine_km(lat, lon, item_lat, item_lon)
            if dist_km <= 5.0:
                score += 45.0
            elif dist_km <= 25.0:
                score += 30.0
            elif dist_km <= 60.0:
                score += 15.0
            else:
                score -= min(dist_km / 200.0, 20.0)
        except (KeyError, TypeError, ValueError):
            pass

    if item.get("source") == "overture":
        score += 3.0

    return score


async def _fetch_overture_rows(
    conn: asyncpg.Connection,
    tokens: list[str],
    cep_digits: str | None,
    cep_hyphen: str | None,
    limit: int,
    lat: float | None,
    lon: float | None,
    local_only: bool,
    exclude_ids: list[str],
) -> list[asyncpg.Record]:
    conditions: list[str] = []
    args: list[Any] = []

    def add_arg(val: Any) -> str:
        args.append(val)
        return f"${len(args)}"

    if local_only and lat is not None and lon is not None:
        lon_p = add_arg(lon)
        lat_p = add_arg(lat)
        conditions.append(
            f"ST_DWithin(geom, ST_SetSRID(ST_MakePoint({lon_p}, {lat_p}), 4326)::geography, 50000)"
        )

    for token in tokens:
        t_p = add_arg(f"%{token}%")
        conditions.append(f"search_text LIKE {t_p}")

    if cep_digits and cep_hyphen:
        cep_d_p = add_arg(cep_digits)
        cep_h_p = add_arg(f"%{cep_hyphen}%")
        conditions.append(
            f"(replace(coalesce(postcode, ''), '-', '') = {cep_d_p} OR search_text LIKE {cep_h_p})"
        )

    if exclude_ids:
        ex_p = add_arg(exclude_ids)
        conditions.append(f"NOT (id = ANY({ex_p}::text[]))")

    if not conditions:
        return []

    where_clause = " AND ".join(conditions)

    # Prioriza match no nome (usando o primeiro token) e proximidade/confiança
    first_token_p = add_arg(f"%{tokens[0]}%") if tokens else None
    name_order = (
        f"(normalize_place_text(name) LIKE {first_token_p}) DESC, "
        if first_token_p
        else ""
    )

    if lat is not None and lon is not None:
        ord_lon_p = add_arg(lon)
        ord_lat_p = add_arg(lat)
        dist_expr = (
            f"ST_Distance(geom, ST_SetSRID(ST_MakePoint({ord_lon_p}, {ord_lat_p}), 4326)::geography)"
        )
        order_clause = f"{name_order}{dist_expr} ASC"
    else:
        order_clause = f"{name_order}confidence DESC"

    limit_p = add_arg(limit)
    sql = f"""
        SELECT id, name, address, locality, region, postcode, latitude, longitude
        FROM overture_places
        WHERE {where_clause}
        ORDER BY {order_clause}
        LIMIT {limit_p};
    """
    return await conn.fetch(sql, *args)


async def _search_overture(
    parsed: dict[str, Any],
    limit: int,
    lat: float | None,
    lon: float | None,
) -> list[dict[str, Any]]:
    assert db_pool is not None
    tokens: list[str] = parsed["tokens"]
    cep_digits: str | None = parsed["cep_digits"]
    cep_hyphen: str | None = parsed["cep_hyphen"]

    if not tokens and not cep_digits:
        return []

    async with db_pool.acquire() as conn:
        rows: list[asyncpg.Record] = []

        # 1º passo (prioridade local até 50 km, quando há lat/lon)
        if lat is not None and lon is not None:
            rows = await _fetch_overture_rows(
                conn,
                tokens=tokens,
                cep_digits=cep_digits,
                cep_hyphen=cep_hyphen,
                limit=limit,
                lat=lat,
                lon=lon,
                local_only=True,
                exclude_ids=[],
            )

        # 2º passo (busca nacional com os mesmos tokens/CEP)
        if len(rows) < limit:
            existing_ids = [r["id"] for r in rows]
            extra = await _fetch_overture_rows(
                conn,
                tokens=tokens,
                cep_digits=cep_digits,
                cep_hyphen=cep_hyphen,
                limit=limit - len(rows),
                lat=lat,
                lon=lon,
                local_only=False,
                exclude_ids=existing_ids,
            )
            rows = [*rows, *extra]

        # 3º passo (fallback suave: se buscou nome + CEP e o Overture não tinha
        # postcode preenchido na loja, tenta pelos tokens perto de lat/lon)
        if not rows and cep_digits and tokens:
            rows = await _fetch_overture_rows(
                conn,
                tokens=tokens,
                cep_digits=None,
                cep_hyphen=None,
                limit=limit,
                lat=lat,
                lon=lon,
                local_only=lat is not None and lon is not None,
                exclude_ids=[],
            )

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
    parsed: dict[str, Any],
    limit: int,
    lat: float | None,
    lon: float | None,
) -> list[dict[str, Any]]:
    assert http_client is not None
    # Não enviar lang=pt: extratos GraphHopper do Photon 1.3 indexam 'default'
    # (nomes locais em português no Brasil), 'en', 'de' e 'fr'; lang=pt dá HTTP 400.
    params: dict[str, Any] = {"q": parsed["photon_query"], "limit": limit}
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

    parsed = parse_search_query(q)
    rounded_lat = round(lat, 2) if lat is not None else None
    rounded_lon = round(lon, 2) if lon is not None else None
    key = _cache_key(
        "v2:search",
        {
            "tokens": parsed["tokens"],
            "cep": parsed["cep_digits"],
            "limit": limit,
            "lat": rounded_lat,
            "lon": rounded_lon,
        },
    )

    if redis_client:
        try:
            cached = await redis_client.get(key)
            if cached:
                return json.loads(cached)
        except Exception:
            pass

    fetch_limit = max(limit, 10)
    overture_res, photon_res = await asyncio.gather(
        _search_overture(parsed, fetch_limit, lat, lon),
        _search_photon(parsed, fetch_limit, lat, lon),
    )

    # Deduplica e ordena pela pontuação de relevância (cidade + CEP + nome + distância)
    candidates: list[tuple[float, dict[str, Any]]] = []
    seen: set[str] = set()
    for item in [*overture_res, *photon_res]:
        sig = f"{(item.get('name') or '').lower()}|{round(float(item['lat']), 3)}|{round(float(item['lon']), 3)}"
        if sig in seen:
            continue
        seen.add(sig)
        candidates.append((score_search_result(item, parsed, lat, lon), item))

    candidates.sort(key=lambda pair: pair[0], reverse=True)
    merged = [item for _, item in candidates[:limit]]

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
    """Geocodificação reversa combinando endereço OSM + loja Overture em até 15m."""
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
