#!/usr/bin/env bash
# Goosy pure Goose test suite runner.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
CCW="$ROOT_DIR/scripts/cc-wrapper.sh"

echo "=== 1. Pure Goose engine and compatibility tests ==="
goose build --cc "$CCW" -o /tmp/goosy_test_engine tests/test_goosy.goose
/tmp/goosy_test_engine

echo -e "\n=== 2. Security, fuzz and resource-boundary tests ==="
goose build --cc "$CCW" -o /tmp/goosy_test_security tests/test_security_goose.goose
/tmp/goosy_test_security

echo -e "\n=== 3. Engine throughput benchmarks ==="
goose build --cc "$CCW" -o /tmp/goosy_bench benchmarks/benchmark_engine.goose
/tmp/goosy_bench

echo -e "\n=== ALL GOOSY TEST SUITES PASSED ==="
