#!/usr/bin/env bash
# shellcheck disable=SC2329
set -u

TAG="sentra:$(git rev-parse --short HEAD 2>/dev/null || echo local)"
REDIS_UJI_AKTIF=0
HASIL=()
GAGAL=0

bersihkan() {
    docker rm -f sentra-smoke >/dev/null 2>&1 || true
    if [[ "$REDIS_UJI_AKTIF" -eq 1 ]]; then
        docker compose -f compose.test.yaml down -v >/dev/null 2>&1 || true
        REDIS_UJI_AKTIF=0
    fi
}
trap bersihkan EXIT

siapkan_venv() {
    [[ -d .venv ]] || python3 -m venv .venv || return 1
    .venv/bin/pip install -q -r requirements.txt -r requirements-dev.txt || return 1
}

lint() {
    shellcheck ci.sh || return 1
    python3 -m py_compile src/app.py || return 1
}

test_unit() {
    rm -f laporan-test.xml coverage.xml
    siapkan_venv || return 1
    .venv/bin/python -m pytest -q \
        --junitxml=laporan-test.xml \
        --cov=src \
        --cov-report=term-missing \
        --cov-report=xml:coverage.xml \
        tests/unit || return 1
}

test_integrasi() {
    rm -f laporan-integrasi.xml
    siapkan_venv || return 1
    REDIS_UJI_AKTIF=1
    docker compose -f compose.test.yaml up -d --wait || return 1
    REDIS_HOST=127.0.0.1 REDIS_PORT="${PORT_REDIS:-16379}" REDIS_DB=15 \
        .venv/bin/python -m pytest -q -m integration \
        --junitxml=laporan-integrasi.xml \
        tests/integration || return 1
    docker compose -f compose.test.yaml down -v >/dev/null 2>&1 || true
    REDIS_UJI_AKTIF=0
}

build_image() {
    docker build -t "$TAG" . || return 1
}

smoke_test() {
    docker rm -f sentra-smoke >/dev/null 2>&1 || true
    docker run -d --rm --name sentra-smoke -p 127.0.0.1:18080:5000 \
        -e HOST=0.0.0.0 -e PORT=5000 "$TAG" >/dev/null || return 1
    local ok=0
    for _ in $(seq 1 15); do
        if curl -fsS http://127.0.0.1:18080/health >/dev/null 2>&1; then
            ok=1
            break
        fi
        sleep 1
    done
    docker rm -f sentra-smoke >/dev/null 2>&1 || true
    [[ "$ok" -eq 1 ]]
}

jalankan_tahap() {
    local nama="$1"
    local fungsi="$2"
    local mulai selesai dur
    echo ""
    echo "==> [$nama]"
    mulai=$(date +%s)
    if "$fungsi"; then
        selesai=$(date +%s)
        dur=$((selesai - mulai))
        HASIL+=("$(printf '%-12s %-6s %ss' "$nama" "LULUS" "$dur")")
    else
        selesai=$(date +%s)
        dur=$((selesai - mulai))
        HASIL+=("$(printf '%-12s %-6s %ss' "$nama" "GAGAL" "$dur")")
        GAGAL=1
        return 1
    fi
}

TAHAP=("$@")
if [[ "${#TAHAP[@]}" -eq 0 ]]; then
    TAHAP=(lint test integration build smoke)
fi

for t in "${TAHAP[@]}"; do
    case "$t" in
        lint)        jalankan_tahap lint lint || break ;;
        test)        jalankan_tahap test test_unit || break ;;
        integration) jalankan_tahap integration test_integrasi || break ;;
        build)       jalankan_tahap build build_image || break ;;
        smoke)       jalankan_tahap smoke smoke_test || break ;;
        *)
            echo "Tahap tidak dikenal: $t" >&2
            exit 2
            ;;
    esac
done

echo ""
echo "===== RINGKASAN PIPELINE ($TAG) ====="
for baris in "${HASIL[@]}"; do
    echo "$baris"
done

if [[ "$GAGAL" -eq 0 ]]; then
    echo "Pipeline LULUS."
    exit 0
else
    echo "Pipeline GAGAL."
    exit 1
fi
