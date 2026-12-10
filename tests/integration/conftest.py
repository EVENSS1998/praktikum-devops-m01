import os
import pytest
import redis

from app import app


@pytest.fixture
def redis_nyata():
    db = os.getenv("REDIS_DB", "0")
    if db != "15":
        pytest.fail(
            f"integration test wajib memakai REDIS_DB=15, bukan REDIS_DB={db}"
        )

    klien = redis.Redis(
        host=os.getenv("REDIS_HOST", "127.0.0.1"),
        port=int(os.getenv("REDIS_PORT", "16379")),
        db=15,
        socket_timeout=2,
        decode_responses=True,
    )
    try:
        klien.ping()
    except redis.exceptions.ConnectionError as exc:
        pytest.fail(f"Redis uji tidak dapat dijangkau: {exc}")

    klien.flushdb()
    yield klien
    klien.flushdb()


@pytest.fixture
def client_nyata(redis_nyata):
    app.config["TESTING"] = True
    app.config["REDIS_KLIEN"] = None
    yield app.test_client()
    app.config["REDIS_KLIEN"] = None
