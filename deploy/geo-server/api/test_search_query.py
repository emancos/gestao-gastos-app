import importlib.util
import sys
import types
import unittest
from pathlib import Path


def _load_main_module():
    """Carrega main.py isoladamente para testar parser e ranqueamento sem DB/Redis."""
    for mod_name in (
        "asyncpg",
        "httpx",
        "redis",
        "redis.asyncio",
        "fastapi",
        "fastapi.middleware",
        "fastapi.middleware.cors",
    ):
        if mod_name not in sys.modules:
            sys.modules[mod_name] = types.ModuleType(mod_name)

    asyncpg_mod = sys.modules["asyncpg"]
    if not hasattr(asyncpg_mod, "Pool"):
        asyncpg_mod.Pool = object
        asyncpg_mod.Connection = object
        asyncpg_mod.Record = dict

    httpx_mod = sys.modules["httpx"]
    if not hasattr(httpx_mod, "AsyncClient"):
        httpx_mod.AsyncClient = object

    redis_async_mod = sys.modules["redis.asyncio"]
    if not hasattr(redis_async_mod, "Redis"):
        redis_async_mod.Redis = object
    sys.modules["redis"].asyncio = redis_async_mod

    fastapi_mod = sys.modules["fastapi"]
    if not hasattr(fastapi_mod, "FastAPI"):
        class _DummyFastAPI:
            def __init__(self, *args, **kwargs):
                pass

            def add_middleware(self, *args, **kwargs):
                pass

            def get(self, *args, **kwargs):
                return lambda fn: fn

        fastapi_mod.FastAPI = _DummyFastAPI
        fastapi_mod.Header = lambda *a, **kw: None
        fastapi_mod.HTTPException = Exception
        fastapi_mod.Query = lambda *a, **kw: None

    cors_mod = sys.modules["fastapi.middleware.cors"]
    if not hasattr(cors_mod, "CORSMiddleware"):
        cors_mod.CORSMiddleware = object

    main_path = Path(__file__).with_name("main.py")
    spec = importlib.util.spec_from_file_location("geo_api_main", main_path)
    module = importlib.util.module_from_spec(spec)
    assert spec and spec.loader
    spec.loader.exec_module(module)
    return module


geo_main = _load_main_module()


class SearchQueryAndScoringTest(unittest.TestCase):
    def test_parse_city_without_comma(self):
        parsed = geo_main.parse_search_query("Santa Rita Caicó")
        self.assertEqual(parsed["tokens"], ["santa", "rita", "caico"])
        self.assertIsNone(parsed["cep_digits"])
        self.assertEqual(parsed["photon_query"], "Santa Rita Caicó")

    def test_parse_city_with_comma_and_stopwords(self):
        parsed = geo_main.parse_search_query("Santa Rita, Caicó - RN")
        self.assertEqual(parsed["tokens"], ["santa", "rita", "caico", "rn"])
        self.assertIsNone(parsed["cep_digits"])

    def test_parse_cep_without_hyphen(self):
        parsed = geo_main.parse_search_query("Santa Rita 59300000")
        self.assertEqual(parsed["tokens"], ["santa", "rita"])
        self.assertEqual(parsed["cep_digits"], "59300000")
        self.assertEqual(parsed["cep_hyphen"], "59300-000")
        self.assertEqual(parsed["photon_query"], "Santa Rita 59300-000")

    def test_parse_cep_with_hyphen(self):
        parsed = geo_main.parse_search_query("59300-000")
        self.assertEqual(parsed["tokens"], [])
        self.assertEqual(parsed["cep_digits"], "59300000")
        self.assertEqual(parsed["cep_hyphen"], "59300-000")

    def test_scoring_prioritizes_matching_city_and_cep(self):
        parsed = geo_main.parse_search_query("Santa Rita Caicó 59300000")
        caico_item = {
            "lat": "-6.4589",
            "lon": "-37.0978",
            "name": "Farmácia Santa Rita",
            "display_name": "Farmácia Santa Rita, Av. Coronel Martinho, Caicó, RN, 59300-000",
            "address": {
                "road": "Av. Coronel Martinho",
                "city": "Caicó",
                "state": "RN",
                "postcode": "59300-000",
            },
            "source": "overture",
        }
        other_city_item = {
            "lat": "-7.1153",
            "lon": "-34.9781",
            "name": "Santa Rita",
            "display_name": "Santa Rita, PB, 58300-000",
            "address": {
                "road": None,
                "city": "Santa Rita",
                "state": "PB",
                "postcode": "58300-000",
            },
            "source": "osm_photon",
        }
        score_caico = geo_main.score_search_result(caico_item, parsed, None, None)
        score_other = geo_main.score_search_result(other_city_item, parsed, None, None)
        self.assertGreater(score_caico, score_other)


if __name__ == "__main__":
    unittest.main()
