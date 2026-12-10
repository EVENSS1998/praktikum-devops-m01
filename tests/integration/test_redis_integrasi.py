import concurrent.futures
import pytest

from app import app

pytestmark = pytest.mark.integration


def test_post_tersimpan_di_redis(client_nyata, redis_nyata):
    r = client_nyata.post("/kunjungan/beranda")
    assert r.status_code == 200
    assert r.get_json()["total"] == 1
    assert redis_nyata.get("sentra:kunjungan:beranda") == "1"


def test_get_membaca_nilai_dari_redis(client_nyata, redis_nyata):
    redis_nyata.set("sentra:kunjungan:produk", "42")
    r = client_nyata.get("/kunjungan/produk")
    assert r.status_code == 200
    assert r.get_json()["total"] == 42


def test_data_terbaca_oleh_koneksi_lain(client_nyata, redis_nyata):
    client_nyata.post("/kunjungan/kontak")
    client_nyata.post("/kunjungan/kontak")
    assert redis_nyata.get("sentra:kunjungan:kontak") == "2"


def test_incr_atomik_pada_akses_bersamaan(client_nyata, redis_nyata):
    def kirim(_):
        with app.test_client() as c:
            for _ in range(20):
                assert c.post("/kunjungan/ramai").status_code == 200

    with concurrent.futures.ThreadPoolExecutor(max_workers=10) as pool:
        list(pool.map(kirim, range(10)))

    assert redis_nyata.get("sentra:kunjungan:ramai") == "200"
