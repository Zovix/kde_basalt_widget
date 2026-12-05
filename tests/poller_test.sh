#!/usr/bin/env bash
# Exercises package/contents/ui/MetricsPoller.qml (the real production file)
# against a canned /metrics payload plus a dead port.
#
# Read-only: it never contacts the Basalt server and never starts/stops it.
#   ./tests/poller_test.sh
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"; kill "$SERVER" 2>/dev/null || true' EXIT

CXXFLAGS="${CXXFLAGS:-$(pkg-config --cflags Qt6Qml Qt6Gui 2>/dev/null || echo '-I/usr/include/qt6')}"
LDFLAGS="${LDFLAGS:-$(pkg-config --libs Qt6Qml Qt6Gui 2>/dev/null || echo '-lQt6Qml -lQt6Gui -lQt6Core')}"
c++ -fPIC -O0 "$ROOT/qml_probe.cpp" -o "$OUT/qml_probe" $CXXFLAGS $LDFLAGS

FIXTURE='{"engine":{"model":"FixtureModel-9","quant":"NVFP4"},"live":{"state":"idle","tok_s":null,"prefill_tok_s_mean":null,"queued":0,"prompt_tokens":null,"generated":null,"elapsed_s":null,"slots":{"total":2,"active":1}},"requests":[{"decode_tok_s":66.0,"prompt_tokens":500,"reused":100,"prompt_ms":400,"ttft_s":0.27,"hit_rate":0.925,"output_tokens":305,"drafts_offered":543,"drafts_accepted":371,"draft_len":2.31}],"best":{"prefill":{"tok_s":10155.1},"decode":{"tok_s":372.0}}}'

python3 -c 'import http.server, json, sys
port = int(sys.argv[1])
payload = json.dumps(json.loads(sys.argv[2])).encode()
class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(payload)
    def log_message(self, *args):
        pass
http.server.HTTPServer(("127.0.0.1", port), Handler).serve_forever()' 18099 "$FIXTURE" &
SERVER=$!
sleep 0.7

OUT2="$(QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-minimal}" "$OUT/qml_probe" "$ROOT/poller_test.qml")"
printf '%s\n' "$OUT2"
printf '%s\n' "$OUT2" | grep -q 'ALL PASS' || { echo "TEST FAILED"; exit 1; }
