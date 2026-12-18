# syntax=docker/dockerfile:1.6
#
# Dockerfile for horse-webstencils complete sample.
#
# Build strategy: the Delphi IDE (12.2+) cross-compiles complete_webstencils
# to Linux x86_64 via a PAServer connection; drop the resulting ELF binary
# at ./bin/complete_webstencils before `docker build`. See README.md for
# step-by-step Delphi Linux target setup.
#
# Runtime base: debian:bookworm-slim (libc 2.36). Delphi 12.2/13 Linux 64
# targets this ABI cleanly. Delphi's runtime-library .so files bundled with
# the binary (via PAServer `Deploy`) should land in the same directory.
#
# Minimum image deps: libgcc (stack unwinder), libstdc++6 (C++ runtime
# used by some Delphi RTL helpers), libssl3 (if HTTPS is ever added).
# For a pure Horse + WebStencils demo these are usually enough.

FROM debian:bookworm-slim AS runtime

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        libgcc-s1 \
        libstdc++6 \
        libssl3 \
        ca-certificates \
        tini \
 && rm -rf /var/lib/apt/lists/*

# Non-root user so the container follows least-privilege by default.
RUN useradd --system --home-dir /app --shell /usr/sbin/nologin horse

WORKDIR /app

# Stage the pre-built Linux binary + its supporting .so files, plus views.
# Expected layout before `docker build`:
#   samples/complete/
#     ├── bin/
#     │   ├── complete_webstencils          (ELF, 755)
#     │   └── *.so                          (optional — Delphi runtime .so)
#     ├── views/
#     └── Dockerfile                        (this file)
COPY --chown=horse:horse bin/ /app/
COPY --chown=horse:horse views/ /app/views/

# Any .so shipped alongside the binary becomes available via rpath $ORIGIN
# that Delphi Linux emits by default; LD_LIBRARY_PATH is a belt-and-braces
# fallback for hand-deployed binaries that lost their rpath.
ENV LD_LIBRARY_PATH=/app

USER horse
EXPOSE 9000

# tini reaps zombies and forwards signals so Ctrl-C / `docker stop` give
# the Horse shutdown handler a clean SIGTERM.
ENTRYPOINT ["/usr/bin/tini", "--"]
CMD ["/app/complete_webstencils"]
