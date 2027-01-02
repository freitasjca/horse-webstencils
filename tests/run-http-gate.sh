#!/usr/bin/env bash
#
# horse-webstencils live HTTP gate — the basic sample
#
# What this gate proves (and what it still leaves open):
#   1. @LayoutPage resolution through our OnFile handler
#      → GET /about asserts the layout chrome (<nav>) landed in the body
#   2. @AddVar + RTTI property interpolation
#      → GET /person/alice asserts the computed email landed in the body
#   3. HTML-escape behaviour of @variable output (delphi-webstencils skill §9)
#      → GET /person/<url-encoded-script> inspects the body and reports
#        "raw" / "escaped" / "unknown" — this probe measures, it does NOT
#        assert a direction. The skill currently treats output as raw.
#
# Still NOT gated here (needs sample changes):
#   * @LoginRequired raise + the new UserLoggedIn/UserRoles params (no route
#     in the sample installs @LoginRequired)
#   * Path-traversal containment in ResolveViewFile (no route accepts a
#     user-supplied view name)
#   * OnProcessorConfigure firing (no route exercises it)
#
# Exit codes: 0 PASS, 1 FAIL, 2 SKIP/VOID.
#
# Platform: horse-webstencils is Delphi-only. This script runs from a
# WSL/Linux shell and launches a Windows-built .exe (WSL execs .exe by
# path). Build samples/basic/basic_webstencils.dproj in the Delphi IDE
# first. If the binary isn't present, the gate SKIPs (exit 2).
#
# Override points (env vars):
#   PORT=9000       — bind port (must match the sample's THorse.Listen)
#   EXE=/path/exe   — absolute path to basic_webstencils.exe (overrides auto-detect)

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
PKG=$(cd "$HERE/.." && pwd)
PORT=${PORT:-9000}
BASE="http://localhost:$PORT"
# The tempdir must live on /mnt/c so curl.exe (Windows binary) can write body
# files to it — WSL /tmp is not addressable by Windows binaries. We put it
# beside this script, which is already on /mnt/c because tests/ is checked in.
OUT_WSL=$(mktemp -d "$HERE/.gate-XXXXXX")
LOG="$OUT_WSL/server.log"
PID=""
# Lazily resolved below once we've checked wslpath is on PATH.
OUT_WIN=""

skip() {
  echo "SKIP $*" >&2
  exit 2
}

fail() {
  echo "FAIL $*" >&2
  echo "--- server log ($LOG) ---" >&2
  if [[ -f "$LOG" ]]; then
    if [[ -s "$LOG" ]]; then
      cat "$LOG" >&2
    else
      echo "(log file exists but is empty — server crashed before any output)" >&2
    fi
  else
    echo "(log file does not exist — server never launched)" >&2
  fi
  echo "--- end server log ---" >&2
  if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
    echo "WSL PID $PID still alive" >&2
  else
    echo "WSL PID $PID no longer alive (either exited or never started)" >&2
  fi
  if command -v tasklist.exe >/dev/null 2>&1; then
    echo "--- tasklist for basic_webstencils.exe ---" >&2
    tasklist.exe /FI "IMAGENAME eq basic_webstencils.exe" 2>&1 | sed 's/\r$//' >&2 || true
    echo "--- end tasklist ---" >&2
  fi
  exit 1
}

cleanup() {
  if [[ -n "$PID" ]]; then
    kill "$PID" 2>/dev/null || true
    wait "$PID" 2>/dev/null || true
    if command -v taskkill.exe >/dev/null 2>&1; then
      taskkill.exe /F /IM basic_webstencils.exe >/dev/null 2>&1 || true
    fi
  fi
  rm -rf "$OUT_WSL"
  # Planted outside views/ by probe 26.
  if [[ -n "${GATE_SECRET:-}" ]]; then rm -f "$GATE_SECRET"; fi
}
trap cleanup EXIT

# --- Helper: working-set in KB for the running server exe --------------------
# Uses the image name via tasklist.exe /FO CSV, so it does not need a Windows
# PID. Returns 0 when the process is not found or the reading fails (allowing
# callers to skip delta analysis rather than hard-fail).
ws_kb() {
  local line ws
  # /FO CSV /NH: machine-readable, no header. grep '"' filters the "INFO: no
  # tasks" line tasklist.exe emits when no process matches the filter.
  line=$(tasklist.exe /FI "IMAGENAME eq basic_webstencils.exe" /FO CSV /NH 2>/dev/null \
         | tr -d '\r' | grep '"' | head -1)
  [[ -z "$line" ]] && { echo "0"; return; }
  # 5th CSV field is "NN,NNN K"; extract digits only (strip commas + unit).
  ws=$(echo "$line" | sed 's/.*"\([0-9,]*\) K".*/\1/' | tr -d ',')
  echo "${ws:-0}"
}

# --- Prerequisites -----------------------------------------------------------
# curl.exe (the Windows binary, not WSL's curl) because the sample is a Windows
# console app and WSL2 NAT mode isolates its loopback from Windows's. curl.exe
# runs on the Windows side and reaches Windows localhost natively, which also
# removes any dependency on WSL2 networking-mode selection.
command -v curl.exe >/dev/null 2>&1 \
  || skip "curl.exe (Windows binary) not on PATH — required because WSL2 NAT mode isolates WSL's localhost from the Windows server"
command -v wslpath >/dev/null 2>&1 \
  || skip "wslpath not on PATH — needed to translate /mnt/c paths to Windows form for curl.exe"

OUT_WIN=$(wslpath -w "$OUT_WSL")
echo "tempdir: $OUT_WSL (WSL) = $OUT_WIN (Windows)"

[[ -f "$PKG/samples/basic/basic_webstencils.dpr" ]] \
  || skip "sample sources not found at $PKG/samples/basic — wrong checkout?"
[[ -f "$PKG/samples/basic/views/layout.html" ]] \
  || skip "views/layout.html not found — gate needs the stock sample templates"

EXE=${EXE:-}
# The .dproj ships (by this project's convention) with output set to a shared
# ..\..\bin\$(Platform)\$(Config), mirroring the bench binaries — so the
# auto-detect checks the shared parent bin first.
PARENT_BIN=$(cd "$PKG/.." && pwd)/bin
if [[ -z "$EXE" ]]; then
  for cand in \
    "$PARENT_BIN/Win32/Debug/basic_webstencils.exe" \
    "$PARENT_BIN/Win64/Debug/basic_webstencils.exe" \
    "$PARENT_BIN/Win32/Release/basic_webstencils.exe" \
    "$PARENT_BIN/Win64/Release/basic_webstencils.exe" \
    "$PKG/samples/basic/Win32/Debug/basic_webstencils.exe" \
    "$PKG/samples/basic/Win64/Debug/basic_webstencils.exe" \
    "$PKG/samples/basic/Win32/Release/basic_webstencils.exe" \
    "$PKG/samples/basic/Win64/Release/basic_webstencils.exe"; do
    if [[ -f "$cand" ]]; then EXE="$cand"; break; fi
  done
fi
[[ -n "$EXE" && -f "$EXE" ]] \
  || skip "basic_webstencils.exe not found — build samples/basic/basic_webstencils.dproj in the Delphi IDE first (Debug/Win32 by default). Searched $PARENT_BIN/{Win32,Win64}/{Debug,Release}/ and $PKG/samples/basic/{Win32,Win64}/{Debug,Release}/. Override with EXE=<absolute path>."

echo "launching: $EXE"

# --- Stage views beside the exe ----------------------------------------------
# The sample's .dpr sets ViewPath := TPath.Combine(ExtractFilePath(ParamStr(0)),
# 'views') — i.e. views are looked up next to the exe, not next to the source.
# When the .dproj outputs to the shared parent bin/ (the workspace convention,
# see memory project_bench_binary_output_dir), the source tree's views/ isn't
# where the exe expects. Stage a copy beside the exe for every run.
EXE_DIR=$(dirname "$EXE")
echo "staging views: $PKG/samples/basic/views/ -> $EXE_DIR/views/"
mkdir -p "$EXE_DIR/views"
cp -r "$PKG/samples/basic/views/"* "$EXE_DIR/views/" \
  || fail "could not stage views at $EXE_DIR/views"

# --- Start the server --------------------------------------------------------
# cwd = samples/basic as a secondary convenience; the sample ignores cwd but
# future variants might read it.
cd "$PKG/samples/basic"
"$EXE" >"$LOG" 2>&1 &
PID=$!

# Give the OS a moment to start the process, then check whether it survived.
sleep 0.5
if ! kill -0 "$PID" 2>/dev/null; then
  fail "server process exited immediately — check the log above for the reason (missing DLL, uncaught unit-init exception, port already bound, etc.)"
fi

# --- Readiness: curl.exe to Windows localhost, lenient on HTTP status --------
# Using curl.exe (Windows binary) sidesteps WSL2 NAT isolation: it runs on the
# Windows side and reaches the server's own loopback natively. No /ping route
# in the current sample, so we probe /about and treat *any* HTTP response
# (even 500) as "server is answering" — startup errors then surface as probe-1
# failures with the actual body, not stuck readiness.
READY_CODE=""
for _ in $(seq 1 40); do
  # NUL is Windows's null device; discarding the body means we don't need any
  # file path here, so the readiness probe stays side-effect-free.
  CODE=$(curl.exe -sS -o NUL -w '%{http_code}' "$BASE/about" 2>/dev/null | tr -d '\r' || true)
  if [[ -n "$CODE" && "$CODE" != "000" ]]; then
    READY_CODE="$CODE"
    break
  fi
  sleep 0.5
done
[[ -n "$READY_CODE" ]] || fail "server did not answer any HTTP within 20s"

# One extra breath for the server to finish initialising routes.
sleep 0.2

HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\about.html" -w '%{http_code}' "$BASE/about" 2>"$OUT_WSL/curl.err" | tr -d '\r')
if [[ -z "$HTTP_CODE" || "$HTTP_CODE" == "000" ]]; then
  fail "curl.exe could not GET /about despite earlier handshake — $(cat "$OUT_WSL/curl.err" 2>/dev/null)"
fi

echo "server up at $BASE (initial /about: HTTP $HTTP_CODE)"

# --- Compiler-version query (informational — not a pass/fail probe) ----------
# GET /version returns the Delphi CompilerVersion constant baked in at build
# time.  Printed before probe 1 so every run log self-documents its toolchain.
COMPILER_VER="unknown"
VER_CODE=$(curl.exe -sS -o "$OUT_WIN\\version.txt" -w '%{http_code}' "$BASE/version" 2>/dev/null | tr -d '\r')
if [[ "$VER_CODE" == "200" ]]; then
  COMPILER_VER=$(cat "$OUT_WSL/version.txt" | tr -d '\r')
fi
echo "compiler: $COMPILER_VER"

# --- Probe 1: @LayoutPage resolution via our OnFile handler ------------------
if [[ "$HTTP_CODE" != "200" ]]; then
  fail "probe 1 — GET /about returned HTTP $HTTP_CODE (expected 200). @LayoutPage resolution likely broken — check that OnFile fires and the containment check isn't rejecting ./views/layout.html"
fi
BODY=$(cat "$OUT_WSL/about.html")
echo "$BODY" | grep -q '<nav>' \
  || fail "probe 1 — /about has no <nav> element; layout.html did not splice. OnFile handler probably not firing."
echo "$BODY" | grep -q 'href="/person/alice"' \
  || fail "probe 1 — /about missing a layout link; layout content did not reach @RenderBody."
echo "PASS probe 1: /about renders with layout chrome (@LayoutPage via OnFile)"

# --- Probe 2: @AddVar + RTTI property interpolation --------------------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\alice.html" -w '%{http_code}' "$BASE/person/alice" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 2 — GET /person/alice returned HTTP $HTTP_CODE (expected 200)"
BODY=$(cat "$OUT_WSL/alice.html")
echo "$BODY" | grep -q 'alice@example.com' \
  || fail "probe 2 — /person/alice did not interpolate @person.Email (no 'alice@example.com' in body). AddVar or RTTI resolution broken."
echo "$BODY" | grep -q '<nav>' \
  || fail "probe 2 — /person/alice missing layout chrome (person.html uses @layoutpage layout too — OnFile may be inconsistent)"
echo "PASS probe 2: /person/alice interpolates @person.Email AND @layoutpage layout"

# --- Probe 3: HTML-escape behaviour (§9 security claim) ----------------------
XSS_PATH='/person/%3Cscript%3Ealert(1)%3C%2Fscript%3E'
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\xss.html" -w '%{http_code}' "$BASE$XSS_PATH" | tr -d '\r')
if [[ "$HTTP_CODE" != "200" ]]; then
  fail "probe 3 — GET $XSS_PATH returned HTTP $HTTP_CODE (expected 200). If 500, the <script> payload may be tripping Horse or WebStencils unexpectedly."
fi
BODY=$(cat "$OUT_WSL/xss.html")
SEC_FINDING="unknown"
if echo "$BODY" | grep -q '<script>alert(1)</script>'; then
  SEC_FINDING="raw"
elif echo "$BODY" | grep -q '&lt;script&gt;alert(1)&lt;/script&gt;'; then
  SEC_FINDING="escaped"
elif echo "$BODY" | grep -qE 'script.*alert'; then
  SEC_FINDING="partial"
fi

case "$SEC_FINDING" in
  raw)
    echo "PROBE 3 FINDING: raw <script> tag in body — WebStencils 12.2 does NOT auto-escape."
    echo "                 Keep delphi-webstencils §9/§11 'treat output as raw HTML' guidance."
    ;;
  escaped)
    echo "PROBE 3 FINDING: HTML-entity-escaped &lt;script&gt; — WebStencils 12.2 DOES auto-escape."
    echo "                 Correct delphi-webstencils §9/§11 — rewrite in the opposite direction."
    ;;
  partial)
    echo "PROBE 3 FINDING: partial match on 'script...alert' but neither exact raw nor escaped."
    echo "                 Inspect $OUT_WSL/xss.html manually (copy before cleanup — path is a tempdir)."
    ;;
  *)
    echo "PROBE 3 FINDING: payload absent from body — route may be swallowing it."
    echo "                 Inspect $OUT_WSL/xss.html; the probe is inconclusive, not failed."
    ;;
esac

# Keep the xss.html body outside the tempdir for later inspection.
KEEP="$HERE/last-xss-probe.html"
cp "$OUT_WSL/xss.html" "$KEEP" 2>/dev/null && echo "                 Body saved to $KEEP" || true

# --- Probe 4: @LoginRequired raises when UserLoggedIn=False ------------------
# /admin?logged=0 → @LoginRequired fires → horse-webstencils wraps the auth
# exception as EHorseException(Status=Unauthorized) → Render() catches it →
# TryRenderUnauthorizedView (401 HTML if the template exists, else 401 JSON).
# Either way the HTTP status is 401, not 500. (Was 500 before v0.2.4 when
# the exception propagated unhandled; updated after first D13 run on new exe.)
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\admin-nologin.html" -w '%{http_code}' "$BASE/admin?logged=0" | tr -d '\r')
[[ "$HTTP_CODE" == "401" ]] \
  || fail "probe 4 — GET /admin?logged=0 returned HTTP $HTTP_CODE (expected 401 — horse-webstencils wraps @LoginRequired as EHorseException.Status=Unauthorized; Render catches it and returns 401)"
# The body must NOT contain the guarded content — the raise must happen before
# the body's @LoginRequired line finishes rendering.
if grep -q 'data-marker="admin-content"' "$OUT_WSL/admin-nologin.html"; then
  fail "probe 4 — /admin?logged=0 leaked admin-marker content past @LoginRequired; the directive did not raise"
fi
echo "PASS probe 4: /admin?logged=0 raises → 401 and the guarded content stays hidden"

# --- Probe 5: @LoginRequired(role) rejects when role mismatches --------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\admin-wrongrole.html" -w '%{http_code}' "$BASE/admin?logged=1&role=user" | tr -d '\r')
# 403 since v0.3.4; v0.3.3 and older answered 401.
[[ "$HTTP_CODE" == "403" ]] \
  || fail "probe 5 — GET /admin?logged=1&role=user returned HTTP $HTTP_CODE (expected 403 — logged in but wrong role. A 401 means the exe was built from v0.3.3 or older)"
if grep -q 'data-marker="admin-content"' "$OUT_WSL/admin-wrongrole.html"; then
  fail "probe 5 — wrong-role request leaked admin-marker content; role check not firing"
fi
echo "PASS probe 5: /admin?logged=1&role=user raises → 403 and guarded content stays hidden"

# --- Probe 6: @LoginRequired(role) passes with the correct role --------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\admin-ok.html" -w '%{http_code}' "$BASE/admin?logged=1&role=admin" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 6 — GET /admin?logged=1&role=admin returned HTTP $HTTP_CODE (expected 200 — correct role should pass)"
BODY=$(cat "$OUT_WSL/admin-ok.html")
echo "$BODY" | grep -q 'data-marker="admin-content"' \
  || fail "probe 6 — /admin?logged=1&role=admin missing admin-marker content; role check passed but render didn't reach the guarded block"
echo "PASS probe 6: /admin?logged=1&role=admin → 200 with guarded content rendered"

# --- Probe 7: ResolveViewFile path-traversal reject --------------------------
# Escape ViewPath via ?name=../../Windows/win.ini.  ResolveViewFile's
# containment check should refuse with a 500 and a diagnostic body.
TRAV='/view?name=..%2F..%2FWindows%2Fwin.ini'
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\trav.html" -w '%{http_code}' "$BASE$TRAV" | tr -d '\r')
[[ "$HTTP_CODE" == "500" ]] \
  || fail "probe 7 — GET $TRAV returned HTTP $HTTP_CODE (expected 500 — path should fail IsPathContained in ResolveViewFile)"
BODY=$(cat "$OUT_WSL/trav.html")
echo "$BODY" | grep -q 'escapes ViewPath' \
  || fail "probe 7 — 500 body did not contain 'escapes ViewPath'; traversal guard may have fired a different error path"
echo "PASS probe 7: /view?name=../../Windows/win.ini blocked by ResolveViewFile containment check"

# --- Probe 8: OnProcessorConfigure hook fires per-request --------------------
# The sample registers a hook that AddVar's a module-level sentinel object
# whose Marker property contains a value only this program emits.  If the
# body contains the marker, the hook ran before Content on this request.
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\sentinel.html" -w '%{http_code}' "$BASE/sentinel" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 8 — GET /sentinel returned HTTP $HTTP_CODE (expected 200)"
grep -q 'HOOK_ACTIVE_c0ffee' "$OUT_WSL/sentinel.html" \
  || fail "probe 8 — /sentinel missing the hook marker; OnProcessorConfigure is NOT firing (or AddVar inside the hook isn't reaching the template)"
echo "PASS probe 8: /sentinel renders the OnProcessorConfigure-added @hookSentinel.Marker"

# --- Probe 9: context-specific escaping measurement --------------------------
# One template renders @holder.Value in five positions.  Payload is `evil"xss`
# (URL-encoded: evil%22xss).  For each position the probe reports whether the
# `"` was escaped to `&quot;` (SAFE in that context) or left raw (POTENTIALLY
# UNSAFE — varies by context, since browsers do not HTML-decode inside <script>
# or <style>, so raw `"` still breaks the JS/CSS literal).
PAYLOAD='evil%22xss'
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\escapes.html" -w '%{http_code}' "$BASE/escapes?text=$PAYLOAD" | tr -d '\r')
if [[ "$HTTP_CODE" != "200" ]]; then
  echo "--- probe 9 response body (for diagnostics) ---"
  cat "$OUT_WSL/escapes.html" 2>/dev/null || echo "(body file missing)"
  echo "--- end probe 9 response body ---"
  fail "probe 9 — GET /escapes?text=$PAYLOAD returned HTTP $HTTP_CODE (expected 200)"
fi
KEEP9="$HERE/last-escape-probe.html"
cp "$OUT_WSL/escapes.html" "$KEEP9" 2>/dev/null && echo "probe 9 body saved to $KEEP9" || true

classify_ctx() {
  local ALINE="$1"
  local ALABEL="$2"
  if echo "$ALINE" | grep -q 'evil&quot;xss'; then
    echo "  $ALABEL : ESCAPED (contains &quot;)"
  elif echo "$ALINE" | grep -q 'evil"xss'; then
    echo "  $ALABEL : RAW (contains literal \")"
  else
    echo "  $ALABEL : UNKNOWN (neither &quot; nor raw \" found) — inspect $KEEP9"
  fi
}

CTX_HTML_LINE=$(grep 'id="ctx-html"' "$OUT_WSL/escapes.html" || true)
CTX_ATTR_LINE=$(grep 'id="ctx-attr"' "$OUT_WSL/escapes.html" || true)
CTX_URL_LINE=$(grep  'id="ctx-url"'  "$OUT_WSL/escapes.html" || true)
CTX_JS_LINE=$(grep   'JS_VAR'        "$OUT_WSL/escapes.html" || true)
CTX_CSS_LINE=$(grep  'content:'      "$OUT_WSL/escapes.html" || true)

echo "PROBE 9 FINDINGS (context-specific escape of '\"' in @holder.Value):"
classify_ctx "$CTX_HTML_LINE" "HTML text   (<p>...)"
classify_ctx "$CTX_ATTR_LINE" "HTML attr   (title=\"...\")"
classify_ctx "$CTX_URL_LINE"  "URL href    (href=\"?q=...\")"
classify_ctx "$CTX_JS_LINE"   "JavaScript  (<script>var=\"...\")"
classify_ctx "$CTX_CSS_LINE"  "CSS content (<style>.c{content:\"...\"})"

# The probe itself passes on HTTP 200 + a rendered body; the findings are
# informational — see the lines above for which contexts escape.
echo "PASS probe 9: /escapes rendered; per-context escape findings above"

# --- Probe 10: concurrency smoke — many parallel requests, all must return 200
# Fires 50 requests across the Indy worker threads via xargs -P 20.  Catches
# race-crashes (the server exiting or returning garbage) but does NOT prove
# the absence of leaks; that needs an external profiler.  The server stays up
# for subsequent probes, so this runs after the auth / traversal probes.
echo "probe 10: firing 50 parallel GETs via xargs -P 20..."
CONC_LOG="$OUT_WSL/concurrency.log"
seq 1 50 \
  | xargs -I{} -P 20 -n1 bash -c 'curl.exe -sS -o NUL -w "%{http_code}\n" "'"$BASE"'/person/alice{}" 2>/dev/null | tr -d "\r"' \
  > "$CONC_LOG" || true

CONC_TOTAL=$(wc -l < "$CONC_LOG" | tr -d ' ')
CONC_OK=$(grep -c '^200$' "$CONC_LOG" || true)
CONC_OK=${CONC_OK:-0}
if [[ "$CONC_TOTAL" != "50" ]]; then
  fail "probe 10 — expected 50 responses, got $CONC_TOTAL (xargs or server misbehaved; see $CONC_LOG)"
fi
if [[ "$CONC_OK" != "50" ]]; then
  echo "--- $CONC_LOG (non-200 lines) ---" >&2
  grep -v '^200$' "$CONC_LOG" >&2 || true
  fail "probe 10 — $CONC_OK/50 returned 200; concurrency exposed a race or Indy worker crash"
fi
# Verify the server is still responsive AFTER the burst.
POST_CODE=$(curl.exe -sS -o NUL -w '%{http_code}' "$BASE/about" | tr -d '\r')
[[ "$POST_CODE" == "200" ]] \
  || fail "probe 10 — server unhealthy after 50-request burst (post-burst /about = HTTP $POST_CODE)"
echo "PASS probe 10: 50/50 concurrent /person/aliceN requests returned 200 and server still healthy"

# --- Probe 11: sustained-load memory profile ---------------------------------
# 500 serial GETs; working-set measured before and after via tasklist.exe.
# Hard-fails only on catastrophic growth (>50 MB = ~100 KB/req). Warns
# above 5 MB. Does not replace a full Delphi profiler; catches runaway leaks.
#
# Serial execution (-P 1) is deliberate: parallel requests can mask per-request
# leaks that the runtime GC would otherwise have freed in-between.
SUSTAINED_N=500
SUSTAINED_FAIL_KB=51200     # 50 MB hard-fail threshold
SUSTAINED_WARN_KB=5120      # 5 MB soft-warn threshold
SUSTAINED_VERDICT="SKIP (working-set unavailable)"
WS_BEFORE=0
WS_AFTER=0
WS_DELTA=0

echo "probe 11: sustained-load memory profile (${SUSTAINED_N} serial GETs)..."

# Warm up 20 requests so runtime libraries and template caches stabilise
# before we take the baseline memory reading.
echo "  warm-up: 20 requests (not measured)..."
for i in $(seq 1 20); do
  curl.exe -sS -o NUL -w '' "$BASE/person/alice${i}" 2>/dev/null | tr -d '\r' || true
done

WS_BEFORE=$(ws_kb)
if [[ "$WS_BEFORE" -gt "0" ]]; then
  echo "  baseline working-set: ${WS_BEFORE} KB"
else
  echo "  WARNING: could not read working-set via tasklist.exe — delta analysis will be skipped"
fi

# Serial sustained run.
SUS_LOG="$OUT_WSL/sustained.log"
echo "  firing ${SUSTAINED_N} serial requests..."
seq 1 ${SUSTAINED_N} \
  | xargs -I{} -P 1 -n1 bash -c \
    'curl.exe -sS -o NUL -w "%{http_code}\n" "'"$BASE"'/person/alice{}" 2>/dev/null | tr -d "\r"' \
  > "$SUS_LOG" || true

SUS_TOTAL=$(wc -l < "$SUS_LOG" | tr -d ' ')
SUS_OK=$(grep -c '^200$' "$SUS_LOG" || true)
SUS_OK=${SUS_OK:-0}

if [[ "$SUS_TOTAL" != "$SUSTAINED_N" ]]; then
  fail "probe 11 — expected ${SUSTAINED_N} responses, got ${SUS_TOTAL}"
fi
if [[ "$SUS_OK" != "$SUSTAINED_N" ]]; then
  echo "--- $SUS_LOG (non-200 lines) ---" >&2
  grep -v '^200$' "$SUS_LOG" >&2 || true
  fail "probe 11 — ${SUS_OK}/${SUSTAINED_N} returned 200 during sustained run"
fi

# Post-run memory reading and delta analysis.
WS_AFTER=$(ws_kb)
if [[ "$WS_BEFORE" -gt "0" && "$WS_AFTER" -gt "0" ]]; then
  echo "  final working-set:    ${WS_AFTER} KB"
  WS_DELTA=$(( WS_AFTER - WS_BEFORE ))
  if [[ "$WS_DELTA" -lt "0" ]]; then
    # Negative delta = OS paged memory back; treat as no growth.
    WS_DELTA=0
  fi
  WS_PER_REQ_TENTHS=$(( WS_DELTA * 10 / SUSTAINED_N ))
  echo "  delta: ${WS_DELTA} KB over ${SUSTAINED_N} requests ($(( WS_PER_REQ_TENTHS / 10 )).$(( WS_PER_REQ_TENTHS % 10 )) KB/req)"
  if [[ "$WS_DELTA" -gt "$SUSTAINED_FAIL_KB" ]]; then
    fail "probe 11 — working-set grew ${WS_DELTA} KB ($((WS_DELTA / 1024)) MB) over ${SUSTAINED_N} requests — likely leak. Threshold: $((SUSTAINED_FAIL_KB / 1024)) MB."
  elif [[ "$WS_DELTA" -gt "$SUSTAINED_WARN_KB" ]]; then
    echo "  WARNING: growth of ${WS_DELTA} KB ($((WS_DELTA / 1024)) MB) is above the soft ${SUSTAINED_WARN_KB} KB threshold — investigate with a Delphi profiler."
    SUSTAINED_VERDICT="PASS (growth noted, see above)"
  else
    SUSTAINED_VERDICT="PASS"
  fi
else
  SUSTAINED_VERDICT="PASS (correctness only — working-set unavailable)"
fi

# Post-burst health check.
POST_SUS_CODE=$(curl.exe -sS -o NUL -w '%{http_code}' "$BASE/about" | tr -d '\r')
[[ "$POST_SUS_CODE" == "200" ]] \
  || fail "probe 11 — server unhealthy after sustained run (/about = HTTP ${POST_SUS_CODE})"
echo "PASS probe 11: ${SUSTAINED_N}/${SUSTAINED_N} serial requests 200; WS delta ${WS_DELTA} KB; ${SUSTAINED_VERDICT}"

# --- Probe 12: layout-composition directives --------------------------------
# GET /layout-slots renders layout-slots.html which uses:
#   @ExtraHeader { ... }   — extra content inserted at layout's @RenderHeader
#   @AddPage layout-slot-fragment — file added at layout's @RenderPages
# Asserts:
#   * 200 response
#   * <meta name="page-specific"> in body  — proves @ExtraHeader → @RenderHeader
#   * data-marker="addpage-content" in body — proves @AddPage → @RenderPages
#   * data-marker="slot-content" in body    — proves @RenderBody still works
#   * <nav> in body                         — proves @LayoutPage layout still fires
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\layout-slots.html" -w '%{http_code}' "$BASE/layout-slots" | tr -d '\r')
KEEP12="$HERE/last-layout-probe.html"
cp "$OUT_WSL/layout-slots.html" "$KEEP12" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 12 — GET /layout-slots returned HTTP $HTTP_CODE (expected 200). Error body saved to $KEEP12 (look for 'WebStencils error' message)."
BODY=$(cat "$OUT_WSL/layout-slots.html")
echo "$BODY" | grep -q '<nav>' \
  || fail "probe 12 — /layout-slots missing <nav>; @LayoutPage layout is not resolving"
echo "$BODY" | grep -q 'name="page-specific"' \
  || fail "probe 12 — /layout-slots missing page-specific meta tag; @ExtraHeader or @RenderHeader not working"
echo "$BODY" | grep -q 'data-marker="slot-content"' \
  || fail "probe 12 — /layout-slots missing slot-content marker; @RenderBody not rendering the child body"
echo "$BODY" | grep -q 'data-marker="addpage-content"' \
  || fail "probe 12 — /layout-slots missing addpage-content marker; @AddPage or @RenderPages not working"
echo "PASS probe 12: /layout-slots @ExtraHeader/@RenderHeader + @AddPage/@RenderPages + @RenderBody all rendered"

# --- Probe 13: custom helper functions ---------------------------------------
# GET /helpers/Alice exercises the five helpers registered by
# Horse.WebStencils.Helpers (upper, lower, trim, toJson, defined).
# Asserts:
#   * 200 response
#   * ">ALICE<" in body — upper(person.Name) where Name="Alice" → "ALICE"
#   * ">alice<" in body — lower(person.Name) → "alice"
#   * 'email' in body — toJson(person) serializes TPerson to JSON; TJson uses
#                       camelCase so 'Email' → 'email'; output is HTML-escaped
#                       so quotes appear as &quot; in the body
#   * "defined(person): True" — defined(person) returns True for a live object
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\helpers-demo.html" -w '%{http_code}' "$BASE/helpers/Alice" | tr -d '\r')
KEEP13="$HERE/last-helpers-probe.html"
cp "$OUT_WSL/helpers-demo.html" "$KEEP13" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 13 — GET /helpers/Alice returned HTTP $HTTP_CODE (expected 200). If 500, check that Horse.WebStencils.Helpers is in the sample's uses clause and the sample was rebuilt."
BODY=$(cat "$OUT_WSL/helpers-demo.html")
echo "$BODY" | grep -q '>ALICE<' \
  || fail "probe 13 — /helpers/Alice missing '>ALICE<'; upper() helper not working (or helpers unit not in uses)"
echo "$BODY" | grep -q '>alice<' \
  || fail "probe 13 — /helpers/Alice missing '>alice<'; lower() helper not working"
echo "$BODY" | grep -q 'email' \
  || fail "probe 13 — /helpers/Alice missing 'email' in toJson() output; toJson() helper not working or REST.Json serialization returned an empty object (TJson.ObjectToJsonString uses camelCase: Email→email; output is HTML-escaped so quotes appear as &quot;)"
echo "$BODY" | grep -q 'defined(person): True' \
  || fail "probe 13 — /helpers/Alice missing 'defined(person): True'; defined() helper not returning True for a live object"
echo "PASS probe 13: /helpers/Alice upper() lower() toJson() defined() all produced expected output"

# --- Probe 14: OnValue RTTI type dispatch ------------------------------------
# GET /type-dispatch passes a TStats object (Integer Count, TDate Birthday,
# Boolean Active) via ViewData.  The DoOnValue handler in Horse.WebStencils
# resolves each property via System.Rtti and dispatches by TTypeKind:
#   tkInteger   → IntToStr  → "42"
#   tkFloat/TDate → DateToStr → locale date containing the year "2000"
#   tkEnumeration → TValue.ToString → "True"
# Without DoOnValue, WebStencils renders TDate as a raw float (~36357) and
# may leave Boolean as an integer or empty string.
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\type-dispatch.html" -w '%{http_code}' "$BASE/type-dispatch" | tr -d '\r')
KEEP14="$HERE/last-type-dispatch-probe.html"
cp "$OUT_WSL/type-dispatch.html" "$KEEP14" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 14 — GET /type-dispatch returned HTTP $HTTP_CODE (expected 200). If 500, check that TStats is published and the sample was rebuilt after adding the route."
BODY=$(cat "$OUT_WSL/type-dispatch.html")
echo "$BODY" | grep -q 'count:42' \
  || fail "probe 14 — /type-dispatch missing 'count:42'; Integer property not rendered via OnValue"
echo "$BODY" | grep -q '2000' \
  || fail "probe 14 — /type-dispatch missing '2000' in body; TDate not rendered via DateToStr (DoOnValue not firing, or TDate dispatch path broken — raw float would be ~36357)"
echo "$BODY" | grep -q 'active:True' \
  || fail "probe 14 — /type-dispatch missing 'active:True'; Boolean not rendered via OnValue enum dispatch"
echo "PASS probe 14: /type-dispatch Integer/TDate/Boolean all rendered via DoOnValue RTTI dispatch"

# --- Probe 15: ABeforeRender per-call hook -----------------------------------
# GET /before-render?tag=BR_f33dface exercises the ABeforeRender trailing
# parameter on Render.  The route's anonymous procedure AddVar's a TBeforeRenderMarker
# with Marker = query['tag'], then the template renders @br.Marker.  The tag
# value only this request emits must appear in the body, proving:
#   * the per-call hook fires between OnProcessorConfigure and Content
#   * closure capture of the route-local marker reaches the processor
# The template also renders @hookSentinel.Marker — asserting its presence
# proves both hooks coexist (class-level fires AND per-call fires on the
# same request).
BR_TAG='BR_f33dface'
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\before-render.html" -w '%{http_code}' "$BASE/before-render?tag=$BR_TAG" | tr -d '\r')
KEEP15="$HERE/last-before-render-probe.html"
cp "$OUT_WSL/before-render.html" "$KEEP15" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 15 — GET /before-render?tag=$BR_TAG returned HTTP $HTTP_CODE (expected 200). If 500, the ABeforeRender param may not be wired on Content/Render."
BODY=$(cat "$OUT_WSL/before-render.html")
echo "$BODY" | grep -q "$BR_TAG" \
  || fail "probe 15 — /before-render missing tag '$BR_TAG'; ABeforeRender closure did not AddVar the per-request marker (or @br.Marker not rendering via RTTI)"
echo "$BODY" | grep -q 'HOOK_ACTIVE_c0ffee' \
  || fail "probe 15 — /before-render missing class-hook marker; OnProcessorConfigure stopped firing when ABeforeRender is also passed"
echo "PASS probe 15: /before-render ABeforeRender injected per-request @br.Marker AND class-level @hookSentinel.Marker both rendered"

# --- Probe 16: AddLookupVar (Delphi 13 Florence only) ------------------------
# GET /lookup-var?tag=LV_cafebabe exercises THorseWebStencilsView.AddLookupVar,
# a thin wrapper over D13's TWebStencilsProcessor.AddVar 4-arg overload (D13
# native TWebStencilsLookupFunc path).  The sample's route uses ABeforeRender
# to install a lookup for 'config' that resolves env/version/tag; the template
# renders @config.env, @config.version, @config.tag.
#
# Asserts (D13 only):
#   * env=production         — fixed string from the lookup closure
#   * version=CV 37.0        — Format(CompilerVersion) baked in at D13 build
#   * tag=LV_cafebabe        — query param reaches the lookup closure via capture
#
# SKIPs on D12.2 — the route is registered under {$IF CompilerVersion >= 37.0}
# and the AddLookupVar class method is D13-guarded too.  Gate still exits 0
# with a skip verdict.
PROBE16_VERDICT="SKIP"
if echo "$COMPILER_VER" | grep -qE 'CV 37\.|Florence'; then
  LV_TAG='LV_cafebabe'
  HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\lookup-var.html" -w '%{http_code}' "$BASE/lookup-var?tag=$LV_TAG" | tr -d '\r')
  KEEP16="$HERE/last-lookup-var-probe.html"
  cp "$OUT_WSL/lookup-var.html" "$KEEP16" 2>/dev/null || true
  [[ "$HTTP_CODE" == "200" ]] \
    || fail "probe 16 (D13) — GET /lookup-var?tag=$LV_TAG returned HTTP $HTTP_CODE (expected 200). If 404, AddLookupVar's D13 guard may be mis-set or the route isn't registered. If 500, the lookup-func closure raised — check the body ($KEEP16)."
  BODY=$(cat "$OUT_WSL/lookup-var.html")
  echo "$BODY" | grep -q 'env=production' \
    || fail "probe 16 (D13) — /lookup-var missing 'env=production'; AddLookupVar wired but the env branch of the closure didn't fire (D13 TWebStencilsLookupFunc trampoline broken, or @config.env not reaching the lookup path)"
  echo "$BODY" | grep -q 'version=CV 37.0' \
    || fail "probe 16 (D13) — /lookup-var missing 'version=CV 37.0'; CompilerVersion string not emitted via lookup (should be baked into the closure body at D13 build time)"
  echo "$BODY" | grep -q "tag=$LV_TAG" \
    || fail "probe 16 (D13) — /lookup-var missing 'tag=$LV_TAG'; closure capture of route-local LTag did not reach the lookup func"
  PROBE16_VERDICT="PASS"
  echo "PASS probe 16: /lookup-var AddLookupVar (D13 native TWebStencilsLookupFunc) resolved env/version/tag via the lookup closure"
else
  echo "SKIP probe 16: /lookup-var is a Delphi 13 Florence feature (TWebStencilsLookupFunc / 4-arg AddVar). Compiler is '$COMPILER_VER' — not D13. Route is gated out at build time."
fi

# --- Probe 17: AddWhitelistClass (Delphi 13 Florence only) -------------------
# GET /whitelist exercises the class-level TWebStencilsProcessor.Whitelist
# (IWhitelist from System.Bindings.EvalProtocol) wired via
# THorseWebStencilsView.AddWhitelistClass at app startup.  TWhitelistTarget
# has three published properties; the whitelist allows only {Allowed, Visible}.
# Template reads @target.Allowed, @target.Visible, @target.Blocked.
#
# Asserts (D13 only):
#   * body contains WL_allowed_value  — permitted property rendered normally
#   * body contains WL_visible_value  — permitted property rendered normally
#   * body does NOT contain WL_blocked_value — Validate returned False and
#     TWebStencilsProcessor.ResolveObjectProperty nulled the property
#
# SKIPs on D12.2 — the Whitelist class-property does not exist on 12.2's
# TWebStencilsProcessor and the route + AddWhitelistClass call are gated out.
PROBE17_VERDICT="SKIP"
if echo "$COMPILER_VER" | grep -qE 'CV 37\.|Florence'; then
  HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\whitelist.html" -w '%{http_code}' "$BASE/whitelist" | tr -d '\r')
  KEEP17="$HERE/last-whitelist-probe.html"
  cp "$OUT_WSL/whitelist.html" "$KEEP17" 2>/dev/null || true
  [[ "$HTTP_CODE" == "200" ]] \
    || fail "probe 17 (D13) — GET /whitelist returned HTTP $HTTP_CODE (expected 200). If 404, AddWhitelistClass compile guard may be wrong or the route isn't registered. Body saved to $KEEP17."
  BODY=$(cat "$OUT_WSL/whitelist.html")
  echo "$BODY" | grep -q 'WL_allowed_value' \
    || fail "probe 17 (D13) — /whitelist missing 'WL_allowed_value'; Allowed property not rendered even though it's in the allow-list (whitelist misconfigured or TPropery resolution broken)"
  echo "$BODY" | grep -q 'WL_visible_value' \
    || fail "probe 17 (D13) — /whitelist missing 'WL_visible_value'; Visible property not rendered even though it's in the allow-list"
  if echo "$BODY" | grep -q 'WL_blocked_value'; then
    fail "probe 17 (D13) — /whitelist LEAKED 'WL_blocked_value'; the whitelist did NOT filter the Blocked property (AddWhitelistClass didn't register, AReset=False masked the change, or the allow-list is wrong). Body saved to $KEEP17."
  fi
  PROBE17_VERDICT="PASS"
  echo "PASS probe 17: /whitelist filters @target.Blocked (not in allow-list) while rendering @target.Allowed + @target.Visible (D13 class-level Whitelist via AddWhitelistClass)"
else
  echo "SKIP probe 17: /whitelist is a Delphi 13 Florence feature (TWebStencilsProcessor.Whitelist class property + IWhitelist). Compiler is '$COMPILER_VER' — not D13. Route and AddWhitelistClass are gated out at build time."
fi

# --- Probe 18: AddInitVar lazy variable registration (both toolchains) -------
# GET /lazy-init?name=Delphi exercises THorseWebStencilsView.AddInitVar, a
# thin wrapper over TWebStencilsProcessor.AddInitFunc.  The route's
# ABeforeRender closure captures LName from the query string and registers
# an InitFunc that returns a TLazyGreeter whose Message reads "Hello, X!".
# TLazyGreeter is published, so after lazy construction WebStencils'
# native GetObjectProperty resolves @greeter.Message to the formatted
# string via TValue.ToString(FormatSettings).
#
# Asserts (both D12.2 and D13):
#   * body contains "Hello, Delphi!" — lazy init fired and Message read
# Uses a tag only this probe emits so it won't collide with other routes.
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\lazy-init.html" -w '%{http_code}' "$BASE/lazy-init?name=Delphi" | tr -d '\r')
KEEP18="$HERE/last-lazy-init-probe.html"
cp "$OUT_WSL/lazy-init.html" "$KEEP18" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 18 — GET /lazy-init?name=Delphi returned HTTP $HTTP_CODE (expected 200). If 500 the InitFunc closure raised or the template failed to resolve @greeter.Message. Body saved to $KEEP18."
BODY=$(cat "$OUT_WSL/lazy-init.html")
echo "$BODY" | grep -q 'Hello, Delphi!' \
  || fail "probe 18 — /lazy-init missing 'Hello, Delphi!'; AddInitVar didn't construct the greeter or query capture didn't reach the closure. Body saved to $KEEP18."
echo "PASS probe 18: /lazy-init AddInitVar fired on first @greeter.Message read; closure captured query param reached template"

# --- Probe 19: concurrent output-integrity stress ----------------------------
# 500 parallel requests across 50 workers; each request hits a unique person
# URL whose response must contain that person's unique email (name@example.com).
# Verifies:
#   (a) all 500 responses are HTTP 200                 — no crash under load
#   (b) each response body contains the CORRECT email  — no cross-request output mixing
# A shared mutable TWebStencilsEngine would let concurrent processors corrupt
# each other's FreeNotification list (AV) or accumulate each other's render
# state (@RenderPages page list), producing wrong output or a crash.
# Per-request engine (the design after the v0.2.7 fix) eliminates this race.
STRESS_N=500
STRESS_P=50
STRESS_FAIL=0
STRESS_BODY_DIR="$OUT_WSL/stress"
mkdir -p "$STRESS_BODY_DIR"

echo "probe 19: concurrent output-integrity stress ($STRESS_N reqs, P=$STRESS_P)..."

# Step 1: fire all requests, write each body to a numbered file.
# xargs -P fires up to STRESS_P concurrent subshells, each of which calls curl.exe
# and writes both the HTTP code and the body file.  We use the Windows-side OUT_WIN
# path for body files so curl.exe (Windows binary) can write them.
STRESS_BODY_WIN=$(wslpath -w "$STRESS_BODY_DIR")
STRESS_CODE_LOG="$OUT_WSL/stress_codes.log"

seq 1 $STRESS_N \
  | xargs -I{} -P "$STRESS_P" -n1 bash -c \
    'N="{}"; curl.exe -sS -o "'"$STRESS_BODY_WIN"'\\req${N}.html" -w "%{http_code}\n" "'"$BASE"'/person/stress${N}" 2>/dev/null | tr -d "\r"' \
  > "$STRESS_CODE_LOG" || true

# Step 2: count HTTP 200 responses.
STRESS_TOTAL=$(wc -l < "$STRESS_CODE_LOG" | tr -d ' ')
STRESS_OK=$(grep -c '^200$' "$STRESS_CODE_LOG" || true)
STRESS_OK=${STRESS_OK:-0}

if [[ "$STRESS_TOTAL" != "$STRESS_N" ]]; then
  fail "probe 19 — expected $STRESS_N HTTP codes, got $STRESS_TOTAL (xargs or server misbehaved)"
fi
if [[ "$STRESS_OK" != "$STRESS_N" ]]; then
  echo "--- $STRESS_CODE_LOG (non-200 lines) ---" >&2
  grep -v '^200$' "$STRESS_CODE_LOG" >&2 || true
  fail "probe 19 — $STRESS_OK/$STRESS_N returned 200; server crashed or errored under concurrent load"
fi

# Step 3: output-integrity check — each body file must contain the correct email.
# The /person/<name> route constructs email as "<name>@example.com".
# A per-request output contamination (mixed engine state) would produce a body
# with a DIFFERENT number's email.
echo "  checking output integrity for all $STRESS_N responses..."
for N in $(seq 1 $STRESS_N); do
  BODY_FILE="$STRESS_BODY_DIR/req${N}.html"
  if [[ ! -f "$BODY_FILE" ]]; then
    STRESS_FAIL=$(( STRESS_FAIL + 1 ))
    echo "  MISSING body file for req $N" >&2
    continue
  fi
  EXPECTED="stress${N}@example.com"
  if ! grep -q "$EXPECTED" "$BODY_FILE"; then
    STRESS_FAIL=$(( STRESS_FAIL + 1 ))
    if [[ "$STRESS_FAIL" -le 5 ]]; then
      echo "  OUTPUT MISMATCH req $N: expected '$EXPECTED' not found in body" >&2
      head -5 "$BODY_FILE" >&2 || true
    fi
  fi
done

if [[ "$STRESS_FAIL" -gt "0" ]]; then
  fail "probe 19 — $STRESS_FAIL/$STRESS_N output-integrity failures; shared engine state likely leaking between concurrent requests (race on TWebStencilsEngine)"
fi

# Post-stress health check.
POST_STRESS_CODE=$(curl.exe -sS -o NUL -w '%{http_code}' "$BASE/about" | tr -d '\r')
[[ "$POST_STRESS_CODE" == "200" ]] \
  || fail "probe 19 — server unhealthy after stress ($STRESS_N reqs) — /about = HTTP $POST_STRESS_CODE"

echo "PASS probe 19: $STRESS_N/$STRESS_N concurrent requests — all HTTP 200 AND correct per-request output (no cross-request engine contamination)"

# --- Probe 20: AddModule reflective [WebStencilsVar] registration -------------
# GET /module-demo exercises THorseWebStencilsView.AddModule.
# TModuleBundle has two published properties:
#   Author — [WebStencilsVar] with no name arg → registered as "Author"
#   Data   — [WebStencilsVar('stats')]          → registered as "stats" (rename)
# The template renders @Author.Name and stats-count-@stats.Count.
#
# Asserts (both D12.2 and D13):
#   * HTTP 200
#   * body contains 'MODULE_PERSON_a9f3' — Author.Name via member-name registration
#   * body contains 'stats-count-7'      — stats.Count via renamed-var registration
# A failure on the second assert but not the first would indicate the rename
# path of AddModule is broken.  A failure on both indicates AddModule itself
# did not register any vars (or the route raised an exception).
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\module-demo.html" -w '%{http_code}' "$BASE/module-demo" | tr -d '\r')
KEEP20="$HERE/last-module-demo-probe.html"
cp "$OUT_WSL/module-demo.html" "$KEEP20" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 20 — GET /module-demo returned HTTP $HTTP_CODE (expected 200). If 404 the route is not registered; if 500 AddModule raised (check TModuleBundle visibility or [WebStencilsVar] attribute RTTI). Body saved to $KEEP20."
BODY=$(cat "$OUT_WSL/module-demo.html")
echo "$BODY" | grep -q 'MODULE_PERSON_a9f3' \
  || fail "probe 20 — /module-demo missing 'MODULE_PERSON_a9f3'; @Author.Name not rendered. AddModule did not register the Author property (member-name registration broken, or [WebStencilsVar] attribute not found in RTTI). Body saved to $KEEP20."
echo "$BODY" | grep -q 'stats-count-7' \
  || fail "probe 20 — /module-demo missing 'stats-count-7'; @stats.Count not rendered. The [WebStencilsVar('stats')] rename registration is broken (Data property not registered as 'stats', or stats.Count RTTI not resolving). Body saved to $KEEP20."
echo "PASS probe 20: /module-demo AddModule registered @Author.Name (member name) and @stats.Count (renamed var) — both shapes resolved"

# --- Probe 21 ----------------------------------------------------------------
# @query.* variables via ProcessorRequest.Vars (D13+) / WebRequest.QueryFields (D12.2)
#
# GET /query-demo?search=hello&page=2
# Template renders: search-@query.search  and  page-@query.page
#
# On Delphi 13+ this exercises the ProcessorRequest.Vars path added in v0.2.9.
# On Delphi 12.2 the same query params come from WebRequest.QueryFields -- but
# the probe is guarded D13-only because fixing the D13 path was the motivation.
#
# Asserts (D13 only -- SKIP on D12.2):
#   * HTTP 200
#   * body contains 'search-hello'  -- @query.search resolved
#   * body contains 'page-2'        -- @query.page resolved
if echo "$COMPILER_VER" | grep -qE 'CV 37\.|Florence'; then
  HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\query-demo.html" -w '%{http_code}' \
    "$BASE/query-demo?search=hello&page=2" | tr -d '\r')
  KEEP21="$HERE/last-query-demo-probe.html"
  cp "$OUT_WSL/query-demo.html" "$KEEP21" 2>/dev/null || true
  [[ "$HTTP_CODE" == "200" ]] \
    || fail "probe 21 -- GET /query-demo returned HTTP $HTTP_CODE (expected 200). Body saved to $KEEP21."
  BODY=$(cat "$OUT_WSL/query-demo.html")
  echo "$BODY" | grep -q 'search-hello' \
    || fail "probe 21 -- /query-demo missing 'search-hello'; @query.search not resolved. ProcessorRequest.Vars not populated from query string. Body saved to $KEEP21."
  echo "$BODY" | grep -q 'page-2' \
    || fail "probe 21 -- /query-demo missing 'page-2'; @query.page not resolved. ProcessorRequest.Vars missing 'page' key. Body saved to $KEEP21."
  echo "PASS probe 21: /query-demo @query.search and @query.page both resolved via ProcessorRequest.Vars"
  PROBE21_VERDICT="PASS"
else
  echo "SKIP probe 21: @query.* via ProcessorRequest.Vars -- D13 Florence only (this is D12.2)"
  PROBE21_VERDICT="SKIP (D12.2)"
fi

# --- Probe 22 ----------------------------------------------------------------
# THorseWebStencilsSessionView.Render — auth state flows from SetPrincipal
# through PrincipalOf into the template processor.
#
# GET /session-demo
# Route: creates TPrincipal(IsAuthenticated=True, Roles=['admin']), calls
#         SetPrincipal, then renders via THorseWebStencilsSessionView.
# Template: @LoginRequired(admin) guards SESSION_AUTH_PASS_b3e7c1 sentinel.
#
# Asserts:
#   * HTTP 200  (non-200 means auth did not flow; template raised EWebSecurity)
#   * body contains SESSION_AUTH_PASS_b3e7c1
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\session-demo.html" -w '%{http_code}' \
  "$BASE/session-demo" | tr -d '\r')
KEEP22="$HERE/last-session-demo-probe.html"
cp "$OUT_WSL/session-demo.html" "$KEEP22" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 22 -- GET /session-demo returned HTTP $HTTP_CODE (expected 200). Auth did not flow from SetPrincipal through PrincipalOf into THorseWebStencilsSessionView. Body saved to $KEEP22."
BODY=$(cat "$OUT_WSL/session-demo.html")
echo "$BODY" | grep -q 'SESSION_AUTH_PASS_b3e7c1' \
  || fail "probe 22 -- /session-demo missing SESSION_AUTH_PASS_b3e7c1; @LoginRequired(admin) blocked the content, so either UserLoggedIn=False or UserRoles does not contain 'admin'. ExtractAuth did not propagate the principal. Body saved to $KEEP22."
echo "PASS probe 22: /session-demo THorseWebStencilsSessionView.Render reads TPrincipal via PrincipalOf, sets UserLoggedIn+UserRoles, @LoginRequired(admin) passes"

# --- Probe 23: OnProcessorError class property (v0.3.2) ----------------------
# GET /error-event exercises THorseWebStencilsView.OnProcessorError.
# The route saves the class-level handler, installs a TErrorCollector, renders
# 'error-event' which contains @nonexistent.prop (deliberately unresolved),
# then restores the previous handler.
#
# WebStencils fires AddError → FOnError when @obj.prop cannot be resolved
# (SWebStencilsDotValNotFound, Web.Stencils.pas line 1562): name not in
# DataVars, OnValue returns AHandled=False, then AddError fires.  With our
# collector installed, the route returns:
#   ERROR_EVENT_FIRED_b4f9e2:<message>
# Without a handler the body would read ERROR_EVENT_NOT_FIRED.
#
# Asserts (both D12.2 and D13):
#   * HTTP 200
#   * body contains ERROR_EVENT_FIRED_b4f9e2
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\error-event.txt" -w '%{http_code}' \
  "$BASE/error-event" | tr -d '\r')
KEEP23="$HERE/last-error-event-probe.txt"
cp "$OUT_WSL/error-event.txt" "$KEEP23" 2>/dev/null || true
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 23 -- GET /error-event returned HTTP $HTTP_CODE (expected 200). The route raised before returning the sentinel. Body saved to $KEEP23."
BODY=$(cat "$OUT_WSL/error-event.txt")
echo "$BODY" | grep -q 'ERROR_EVENT_FIRED_b4f9e2' \
  || fail "probe 23 -- /error-event returned '$BODY'; OnProcessorError did NOT fire. Causes: (1) FOnProcessorError not wired to LProcessor.OnError in Content(); (2) @nonexistent.prop fired OnValue (AHandled=True) instead of AddError; (3) views/error-event.html not staged beside the exe. Body saved to $KEEP23."
echo "PASS probe 23: /error-event OnProcessorError class property fired for unresolved @nonexistent.prop — TWebStencilsErrorEvent wired through Content()"

# ---------------------------------------------------------------------------
# Probe 24: HasVar — returns False before AddVar, True after
# ---------------------------------------------------------------------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\has-var.txt" -w '%{http_code}' \
  "$BASE/has-var" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 24 -- GET /has-var returned HTTP $HTTP_CODE (expected 200)."
BODY=$(cat "$OUT_WSL/has-var.txt")
echo "$BODY" | grep -q 'HAS_VAR_OK_7a2b1c' \
  || fail "probe 24 -- /has-var returned '$BODY'; HasVar did not behave correctly (expected False before AddVar, True after). Check THorseWebStencilsView.HasVar delegates to AProcessor.HasVar."
echo "PASS probe 24: /has-var HasVar returned False before AddVar and True after"

# ---------------------------------------------------------------------------
# Probe 25: DuplicateBehavior — ddReplace makes second AddVar win
# ---------------------------------------------------------------------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\dup-var.txt" -w '%{http_code}' \
  "$BASE/dup-var" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 25 -- GET /dup-var returned HTTP $HTTP_CODE (expected 200)."
BODY=$(cat "$OUT_WSL/dup-var.txt")
echo "$BODY" | grep -q 'DUP_VAR_OK_b5e82f' \
  || fail "probe 25 -- /dup-var returned '$BODY'; DuplicateBehavior=ddReplace did not let the second AddVar win. Check LProcessor.DataVarDuplicates := FDuplicateBehavior in Content()."
echo "$BODY" | grep -q 'SECOND_93a1' \
  || fail "probe 25 -- /dup-var body missing SECOND_93a1 — second AddVar marker not in rendered output."
echo "PASS probe 25: /dup-var DuplicateBehavior=ddReplace — second AddVar overrode first"

# ---------------------------------------------------------------------------
# Probe 26: include containment (v0.3.4)
# ---------------------------------------------------------------------------
# import-dynamic.html runs @Import @(holder.Value) with the name taken from
# ?file=.  A file planted beside views/ (so, outside ViewPath) must be refused
# by DoOnFile.  Up to v0.3.3 DoOnFile declined it and WebStencils' own loader
# then opened it and returned the secret with a 200.
#   26a  a name inside ViewPath still renders
#   26b  ../<planted file> -> 500 'escapes ViewPath', secret absent
GATE_SECRET="$EXE_DIR/gate_outside_secret.html"
# BOM: WebStencils' native loader rejects files it does not detect as UTF-8,
# which would hide the defect when this probe runs against an old exe.
printf '\xEF\xBB\xBF<p>OUTSIDE_SECRET_d41c7e</p>\n' > "$GATE_SECRET"

HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\import-ok.html" -w '%{http_code}' \
  "$BASE/import?file=slot_fragment.html" | tr -d '\r')
[[ "$HTTP_CODE" == "200" ]] \
  || fail "probe 26a -- GET /import?file=slot_fragment.html returned HTTP $HTTP_CODE (expected 200)."
grep -q 'data-marker="addpage-content"' "$OUT_WSL/import-ok.html" \
  || fail "probe 26a -- the fragment inside ViewPath did not render; 26b would prove nothing."

HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\import-escape.html" -w '%{http_code}' \
  "$BASE/import?file=..%2Fgate_outside_secret.html" | tr -d '\r')
if grep -q 'OUTSIDE_SECRET_d41c7e' "$OUT_WSL/import-escape.html"; then
  fail "probe 26b -- @Import read a file OUTSIDE ViewPath (HTTP $HTTP_CODE). DoOnFile must raise, not return AHandled=False."
fi
[[ "$HTTP_CODE" == "500" ]] \
  || fail "probe 26b -- escaping include returned HTTP $HTTP_CODE (expected 500)."
grep -q 'escapes ViewPath' "$OUT_WSL/import-escape.html" \
  || fail "probe 26b -- 500 body has no 'escapes ViewPath'; the include failed for some other reason."
echo "PASS probe 26: @Import renders inside ViewPath and refuses ../ with 500"

# --- Summary -----------------------------------------------------------------
echo "---"
echo "SUMMARY ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
echo "  compiler                                   : $COMPILER_VER"
echo "  probe  1 @LayoutPage via OnFile            : PASS"
echo "  probe  2 @AddVar + RTTI                    : PASS"
echo "  probe  3 HTML-text escape                  : $SEC_FINDING"
echo "  probe  4 @LoginRequired not-logged-in      : PASS"
echo "  probe  5 @LoginRequired(role) wrong        : PASS"
echo "  probe  6 @LoginRequired(role) correct      : PASS"
echo "  probe  7 path-traversal reject             : PASS"
echo "  probe  8 OnProcessorConfigure fires        : PASS"
echo "  probe  9 context escape findings           : (see per-context lines above)"
echo "  probe 10 concurrency smoke (50 reqs)       : PASS"
echo "  probe 11 sustained load (500 serial)       : ${SUSTAINED_VERDICT}"
echo "  probe 12 @ExtraHeader/@AddPage/@RenderPages: PASS"
echo "  probe 13 custom helpers (upper/lower/toJson): PASS"
echo "  probe 14 OnValue RTTI dispatch (Int/TDate/Bool): PASS"
echo "  probe 15 ABeforeRender per-call hook         : PASS"
echo "  probe 16 AddLookupVar (D13-only)             : ${PROBE16_VERDICT}"
echo "  probe 17 AddWhitelistClass (D13-only)        : ${PROBE17_VERDICT}"
echo "  probe 18 AddInitVar lazy registration        : PASS"
echo "  probe 19 concurrent output-integrity ($STRESS_N reqs, P=$STRESS_P): PASS"
echo "  probe 20 AddModule [WebStencilsVar] registration             : PASS"
  echo "  probe 21 @query.* via ProcessorRequest.Vars (D13-only)       : ${PROBE21_VERDICT}"
echo "  probe 22 THorseWebStencilsSessionView.Render auth flow        : PASS"
echo "  probe 23 OnProcessorError class property (v0.3.2)           : PASS"
echo "  probe 24 HasVar before/after AddVar                          : PASS"
echo "  probe 25 DuplicateBehavior=ddReplace second AddVar wins      : PASS"
echo "  probe 26 @Import containment (inside ok, ../ refused)        : PASS"
echo "PASS"
exit 0
