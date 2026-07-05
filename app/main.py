"""Max Weather API — thin forecast service backed by the public Open-Meteo APIs.

Endpoints:
  GET /healthz          liveness probe (no dependencies)
  GET /readyz           readiness probe
  GET /v1/forecast      forecast by ?city= or ?lat=&lon=
  GET /v1/burn          CPU-burn helper used only for HPA load testing

The service is stateless; if the upstream public API is unreachable it degrades
to a clearly-marked synthetic response so the platform demo never hard-fails.
"""

import hashlib
import json
import logging
import os
import sys
import time

import httpx
from fastapi import FastAPI, HTTPException, Query, Request

APP_NAME = os.getenv("APP_NAME", "weather-api")
APP_ENV = os.getenv("APP_ENV", "local")
GEOCODING_URL = os.getenv("GEOCODING_URL", "https://geocoding-api.open-meteo.com/v1/search")
FORECAST_URL = os.getenv("FORECAST_URL", "https://api.open-meteo.com/v1/forecast")
UPSTREAM_TIMEOUT = float(os.getenv("UPSTREAM_TIMEOUT_SECONDS", "5"))


class JsonFormatter(logging.Formatter):
    """One JSON object per line so fluent-bit ships parseable events to CloudWatch."""

    def format(self, record: logging.LogRecord) -> str:
        entry = {
            "ts": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname,
            "app": APP_NAME,
            "env": APP_ENV,
            "msg": record.getMessage(),
        }
        if hasattr(record, "extra_fields"):
            entry.update(record.extra_fields)
        return json.dumps(entry)


handler = logging.StreamHandler(sys.stdout)
handler.setFormatter(JsonFormatter())
log = logging.getLogger(APP_NAME)
log.setLevel(logging.INFO)
log.addHandler(handler)
log.propagate = False

app = FastAPI(title="Max Weather API", version="1.0.0")


@app.middleware("http")
async def access_log(request: Request, call_next):
    started = time.perf_counter()
    response = await call_next(request)
    if request.url.path not in ("/healthz", "/readyz"):
        log.info(
            "request",
            extra={
                "extra_fields": {
                    "method": request.method,
                    "path": request.url.path,
                    "status": response.status_code,
                    "duration_ms": round((time.perf_counter() - started) * 1000, 2),
                    "client_id": request.headers.get("x-auth-client-id", "-"),
                }
            },
        )
    return response


@app.get("/healthz")
async def healthz():
    return {"status": "ok"}


@app.get("/readyz")
async def readyz():
    return {"status": "ready"}


async def _geocode(client: httpx.AsyncClient, city: str) -> dict:
    resp = await client.get(GEOCODING_URL, params={"name": city, "count": 1})
    resp.raise_for_status()
    results = resp.json().get("results") or []
    if not results:
        raise HTTPException(status_code=404, detail=f"Unknown city: {city}")
    top = results[0]
    return {"name": top["name"], "country": top.get("country"), "lat": top["latitude"], "lon": top["longitude"]}


def _fallback(place: dict) -> dict:
    """Deterministic synthetic forecast used when the public upstream is unreachable."""
    seed = int(hashlib.sha256(json.dumps(place, sort_keys=True).encode()).hexdigest(), 16)
    return {
        "source": "fallback",
        "current": {"temperature_c": 20 + seed % 15, "wind_speed_kmh": seed % 30, "weather_code": seed % 4},
        "daily": [
            {"day_offset": d, "temp_max_c": 22 + (seed >> d) % 12, "temp_min_c": 15 + (seed >> d) % 6}
            for d in range(3)
        ],
    }


@app.get("/v1/forecast")
async def forecast(
    city: str | None = Query(default=None, description="City name, e.g. Singapore"),
    lat: float | None = Query(default=None),
    lon: float | None = Query(default=None),
):
    if city is None and (lat is None or lon is None):
        raise HTTPException(status_code=400, detail="Provide ?city= or both ?lat= and ?lon=")

    async with httpx.AsyncClient(timeout=UPSTREAM_TIMEOUT) as client:
        try:
            place = await _geocode(client, city) if city else {"name": None, "lat": lat, "lon": lon}
        except HTTPException:
            raise
        except Exception as exc:  # network failure — degrade, don't 500 the demo
            log.warning("geocoding upstream failed", extra={"extra_fields": {"error": str(exc)}})
            place = {"name": city, "lat": lat or 0.0, "lon": lon or 0.0}

        try:
            resp = await client.get(
                FORECAST_URL,
                params={
                    "latitude": place["lat"],
                    "longitude": place["lon"],
                    "current": "temperature_2m,weather_code,wind_speed_10m",
                    "daily": "temperature_2m_max,temperature_2m_min,precipitation_probability_max",
                    "forecast_days": 3,
                    "timezone": "auto",
                },
            )
            resp.raise_for_status()
            data = resp.json()
            payload = {"source": "open-meteo", "current": data.get("current"), "daily": data.get("daily")}
        except Exception as exc:
            log.warning("forecast upstream failed", extra={"extra_fields": {"error": str(exc)}})
            payload = _fallback(place)

    return {"place": place, "forecast": payload, "served_by": os.getenv("HOSTNAME", "unknown"), "env": APP_ENV}


@app.get("/v1/burn")
def burn(ms: int = Query(default=100, ge=1, le=2000)):
    """Load-test helper: busy-hash for ~`ms` milliseconds. Used to demonstrate HPA scaling.

    Deliberately sync (no `async`): FastAPI runs it in the threadpool, so the
    event loop keeps answering /healthz and /readyz while the CPU burns.
    Declared async, sustained load starves the probes -> pods go unready ->
    the HPA reports <unknown> and never scales.
    """
    deadline = time.perf_counter() + ms / 1000
    digest, rounds = b"seed", 0
    while time.perf_counter() < deadline:
        digest = hashlib.sha256(digest).digest()
        rounds += 1
    return {"burned_ms": ms, "rounds": rounds, "served_by": os.getenv("HOSTNAME", "unknown")}
