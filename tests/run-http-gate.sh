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
}
trap cleanup EXIT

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
# /admin?logged=0 → EWebStencilsLoginRequired re-raised by horse-webstencils
# → unhandled → Horse's default 500.
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\admin-nologin.html" -w '%{http_code}' "$BASE/admin?logged=0" | tr -d '\r')
[[ "$HTTP_CODE" == "500" ]] \
  || fail "probe 4 — GET /admin?logged=0 returned HTTP $HTTP_CODE (expected 500 from @LoginRequired raising EWebStencilsLoginRequired)"
# The body must NOT contain the guarded content — the raise must happen before
# the body's @LoginRequired line finishes rendering.
if grep -q 'data-marker="admin-content"' "$OUT_WSL/admin-nologin.html"; then
  fail "probe 4 — /admin?logged=0 leaked admin-marker content past @LoginRequired; the directive did not raise"
fi
echo "PASS probe 4: /admin?logged=0 raises → 500 and the guarded content stays hidden"

# --- Probe 5: @LoginRequired(role) rejects when role mismatches --------------
HTTP_CODE=$(curl.exe -sS -o "$OUT_WIN\\admin-wrongrole.html" -w '%{http_code}' "$BASE/admin?logged=1&role=user" | tr -d '\r')
[[ "$HTTP_CODE" == "500" ]] \
  || fail "probe 5 — GET /admin?logged=1&role=user returned HTTP $HTTP_CODE (expected 500 — logged in but wrong role should still raise EWebStencilsLoginRequired)"
if grep -q 'data-marker="admin-content"' "$OUT_WSL/admin-wrongrole.html"; then
  fail "probe 5 — wrong-role request leaked admin-marker content; role check not firing"
fi
echo "PASS probe 5: /admin?logged=1&role=user raises → 500 and guarded content stays hidden"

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

# --- Summary -----------------------------------------------------------------
echo "---"
echo "SUMMARY ($(date -u +%Y-%m-%dT%H:%M:%SZ))"
echo "  probe 1 @LayoutPage via OnFile       : PASS"
echo "  probe 2 @AddVar + RTTI               : PASS"
echo "  probe 3 HTML-escape finding          : $SEC_FINDING"
echo "  probe 4 @LoginRequired not-logged-in : PASS"
echo "  probe 5 @LoginRequired(role) wrong   : PASS"
echo "  probe 6 @LoginRequired(role) correct : PASS"
echo "  probe 7 path-traversal reject        : PASS"
echo "PASS"
exit 0
