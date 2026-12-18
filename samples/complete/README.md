# horse-webstencils — Complete Sample

End-to-end tour of every documented capability of `horse-webstencils`,
browsable from a single Horse application. Dockerised for deployment on
Linux.

## What's demonstrated

| Route | Feature |
|---|---|
| `/` | Home + feature matrix |
| `/diag` | Compiler + platform self-ID |
| `/primitives` | `@variable` / `@obj.prop` RTTI across kinds |
| `/collections` | `@ForEach` + `@if`/`@else` inside the loop |
| `/auth` | `@LoginRequired` + `@LoginRequired(role)` |
| `/escape` | HTML escape across 5 contexts |
| `/slots` | `@ExtraHeader` / `@AddPage` composition |
| `/helpers/:name` | `upper`, `lower`, `trim`, `toJson`, `defined` |
| `/before-render` | Per-call `ABeforeRender` hook |
| `/lazy` | `AddInitVar` lazy construction |
| `/lookup` | `AddLookupVar` (Delphi 13 only) |
| `/whitelist` | `AddWhitelistClass` (Delphi 13 only) |

Nav bar in the layout links every page; each page explains what it
demonstrates and shows live output plus example query strings.

---

## Hard constraint — Delphi only

`Web.Stencils` is Embarcadero's closed-source RTL unit. There is no FPC or
Lazarus port and no plan for one. `horse-webstencils` source itself emits
`{$FATAL ...}` under `{$IFDEF FPC}` to halt FPC compilation with a clear
message. **You cannot build this sample inside a Linux container.** You
compile it on a Windows host with Delphi, then deploy the binary into the
container.

Three deployment paths exist. This README documents **Delphi Linux
cross-compile** as the primary path; it produces a native Linux ELF that
runs inside `debian:bookworm-slim` with no emulation overhead.

Fallbacks (out of scope for this README — adapt the Dockerfile as needed):

- **Wine in a Linux container** — build the Windows `.exe`, deploy it into
  a Wine-enabled image. Slower but doesn't require the Delphi Linux target.
- **Windows container** — needs Windows Server Core base + Windows Docker
  daemon. Most friction.

---

## Prerequisites

- Delphi 12.2 Athens Update 2 or Delphi 13 Florence
- Delphi Linux 64-bit target installed (RAD Studio installer → Platform
  Manager → add **Linux 64-bit**). Not available on Community Edition.
- PAServer 14.2+ running on a Linux machine (WSL2 counts). Hosts the
  cross-build + deploys the ELF back to Windows.
- `boss install` executed in the project root so Horse and dependencies
  are present under `modules/`.
- Docker 20.10+ or Docker Desktop with WSL2 integration for the final
  container run.

See `.claude/skills/delphi-linux/SKILL.md` for PAServer setup, SONAME
quirks, and library packaging.

---

## Build — Delphi IDE → Linux 64 → ELF

1. Open `complete_webstencils.dproj` in Delphi IDE.
   > The `.dproj` is not checked in here — create it via
   > `File → New → VCL Application` pointing at the `.dpr`, then add the
   > Delphi-Linux source paths. The `.dpr` should compile untouched.

2. In the Project Manager, **right-click Target Platforms → Add Platform →
   Linux 64-bit**. Set the Linux 64-bit platform as the active target.

3. Configure a PAServer connection (`Tools → Options → Deployment →
   Connection Profile Manager → Add`) that points at a reachable Linux
   host running `paserver`.

4. **Project → Build Configuration → Release**.

5. **Project → Build** (Shift+F9). Delphi cross-compiles, uploads the
   intermediate objects to PAServer, links on the Linux side, and pulls the
   resulting ELF back to Windows. Output path for a stock project:
   `Linux64\Release\complete_webstencils`.

6. Deploy the Delphi RTL `.so` files that the binary depends on. Delphi
   IDE's **Deploy** feature produces a staging directory with the required
   `.so` files alongside the binary — check `Project → Deployment` for the
   exact list. On a typical Horse + WebStencils build these include at
   least `libborlandmemorymgr.so`.

7. Copy the binary + its `.so` runtimes into `samples/complete/bin/` next
   to this README:
   ```
   samples/complete/
     ├── bin/
     │   ├── complete_webstencils      # ELF, chmod 755
     │   └── *.so                      # Delphi RTL + Horse + WebStencils
     ├── views/                        # already present in the repo
     ├── Dockerfile
     └── docker-compose.yml
   ```

---

## Build + run the container

From `samples/complete/`:

```bash
# Via Docker directly:
docker build -t horse-webstencils-complete:latest .
docker run --rm -p 9000:9000 horse-webstencils-complete:latest

# Or via compose (adds a healthcheck + read-only FS + capability drop):
docker compose up --build
```

Open `http://localhost:9000/` in a browser. Click through the nav bar.

Shut down with `Ctrl-C` (compose) or `docker stop horse-webstencils-demo`.
Horse's signal handler on Linux honours SIGTERM; tini in the entrypoint
forwards it correctly.

---

## Smoke test from the shell

```bash
curl -sS http://localhost:9000/ | head -20
curl -sS http://localhost:9000/diag
curl -sS http://localhost:9000/primitives | grep '@person.Name'
curl -sS 'http://localhost:9000/auth?logged=1&role=admin' | grep 'admin'
curl -sS 'http://localhost:9000/lazy?name=Docker' | grep 'Hello, Docker'
```

The last one proves the pre-built binary, the views, and the container
networking are all wired correctly.

---

## Troubleshooting

### Binary runs locally on Linux but fails in the container
Usually a missing shared library. Run `ldd bin/complete_webstencils` on
the Linux host — anything flagged `not found` must be either copied into
`bin/` or installed in the `Dockerfile`'s `apt install` line.

### `Web.Stencils not found` at Delphi compile time
The Linux 64-bit target wasn't installed. Re-run the RAD Studio installer,
tick **Platform Manager → Linux 64-bit**, then retry the build.

### `@app.Name` renders as literal text in the footer
The class-level `OnProcessorConfigure` hook was overwritten or never set.
Grep the `.dpr` for `OnProcessorConfigure :=` — should be exactly one
assignment, right before `RegisterRoutes`.

### `/lookup` and `/whitelist` show "not available" pages
You're running a Delphi 12.2 build. Those routes require the Delphi 13
Florence RTL additions (`TWebStencilsLookupFunc`, class-level
`TWebStencilsProcessor.Whitelist`). Rebuild with Delphi 13 and redeploy
the binary.

### `/primitives` renders `@person.Age` as literal text (no interpolation)
The processor can't find `person` in `DataVars`. Either `AViewData` is
`nil`, or the dictionary value has the wrong key. Check the route handler's
`LViewData.Add('person', ...)` call matches the template reference.

---

## License

MIT — see repository `LICENSE`.
