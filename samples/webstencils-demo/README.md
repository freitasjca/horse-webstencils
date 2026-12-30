# webstencils-demo

A full-featured Horse + horse-webstencils demo that replicates the
[Embarcadero WebStencilsDemos](https://github.com/Embarcadero/WebStencilsDemos)
(WebBrokerProject) using Horse as the HTTP transport and horse-webstencils as
the template engine integration.

## What it demonstrates

| Route | Feature |
|---|---|
| `GET /` | Task list — in-memory CRUD with status toggle |
| `POST /tasks/add` | Add a task |
| `GET  /tasks/edit?id=…` | Edit form |
| `POST /tasks/update` | Save edit |
| `POST /tasks/toggle` | Toggle completed flag |
| `POST /tasks/delete` | Delete a task |
| `POST /tasks/reset` | Reset to 7 default tasks |
| `GET  /customers` | Paginated customer grid (FireDAC + SQLite) |
| `GET  /customers/new` | New customer form |
| `POST /customers/create` | Save new customer |
| `GET  /customers/edit?id=…` | Edit customer |
| `POST /customers/update` | Save edit |
| `POST /customers/delete` | Delete customer |
| `GET  /bigtable` | 1 000-row stress table |
| `GET  /auth/login` | Login form (cookie-based demo auth) |
| `POST /auth/login` | Authenticate |
| `GET  /auth/logout` | Clear session cookie |

## Building

| Project file | IDE | Targets |
|---|---|---|
| `webstencils_demo.dproj` | Delphi 12.2 Athens | Win32, Win64 |
| `webstencils_demo_D13.dproj` | Delphi 13 Florence | Win32, Win64, **Linux 64-bit** |

Use `webstencils_demo_D13.dproj` to deploy to the Docker container — it is the
only project that includes the Linux 64-bit target needed for PAServer deployment.

Search paths required (`.dproj` already includes them):

```
..\..\..\horse\src
..\..\src
```

## Running on Windows

The binary reads resources from `APP_SERVER_RESOURCESPATH` (or the path
configured in `Utils.Config.pas`). Pass the absolute path to the `resources/`
folder beside the `.dpr`:

```
set APP_SERVER_RESOURCESPATH=C:\lang\Repo\horse-webstencils\samples\webstencils-demo\resources
set APP_SERVER_PORT=8080
webstencils_demo.exe
```

Browse to `http://localhost:8080/`.

## Running on Linux — Docker (PAServer)

The `.devcontainer/` folder contains a ready-to-use Docker Compose stack:

```
.devcontainer/
  Dockerfile        # radstudio/paserver:florence + libsqlite3-dev
  compose.yml       # dev (PAServer) + nginx (reverse proxy)
  .env              # PA_SERVER_PASSWORD=...
  LinuxPAServer37.0.tar.gz  # copy from your IDE's linuxlaunch folder
```

### One-time setup — PAServer tarball and password

`LinuxPAServer37.0.tar.gz` is excluded from git (Embarcadero proprietary). Copy
it from your IDE installation **before** the first `docker compose up --build`:

**WSL / Linux shell:**
```bash
cp "/mnt/c/Program Files (x86)/Embarcadero/Studio/23.0/linuxlaunch/LinuxPAServer37.0.tar.gz" \
   samples/webstencils-demo/.devcontainer/
```

**Windows CMD / PowerShell:**
```
copy "C:\Program Files (x86)\Embarcadero\Studio\23.0\linuxlaunch\LinuxPAServer37.0.tar.gz" samples\webstencils-demo\.devcontainer\
```

> For Delphi 13 Florence the path uses Studio `23.0`; for Delphi 12.2 use
> Studio `22.0` and the matching `LinuxPAServer36.0.tar.gz` (also update the
> `COPY` line in `Dockerfile`).

Set the PAServer password in `.devcontainer/.env` (leave blank for no password):

```
PA_SERVER_PASSWORD=
```

> **Important:** Docker Compose skips empty `env_file` values when the base
> image already defines `PA_SERVER_PASSWORD`. If the container shows an
> unexpected password (`docker exec <ctr> env | grep PA_`), override it
> explicitly in `compose.yml`'s `environment:` block:
> `PA_SERVER_PASSWORD: ""`

### Starting the stack

```bash
cd .devcontainer
docker compose up --build -d
```

Services:
- `dev` — PAServer on `127.0.0.1:64211`, Horse on `127.0.0.1:9000`
- `nginx` — reverse proxy on `http://localhost:8090`

### Connecting from the IDE

**Tools → Options → Connection Profile Manager → Add**

| Field | Value |
|---|---|
| Platform | Linux 64-bit |
| Host name | 127.0.0.1 |
| Port | 64211 |
| Password | *(same as `PA_SERVER_PASSWORD` in `.env`)* |

If `PA_SERVER_PASSWORD` is empty in `.env`, override it in `compose.yml`'s
`environment:` block; Docker Compose skips empty `env_file` values when the
base image already sets the variable.

Build target: **Linux 64-bit** → Run (F9).

## Testing the routes

### Task list

`http://localhost:8090/`

Add, edit, toggle and delete tasks. "Reset to defaults" restores the 7
seed tasks. The toggle button shows ⚪ (pending) / ✅ (done).

### Customers (FireDAC + SQLite)

`http://localhost:8090/customers`

20 seed customers are auto-inserted on first run. The database file is
configured via `APP_DATABASE_FILE` (defaults to
`scratch-dir/webstencils_demo.sqlite3` on Linux). Test pagination, search,
add, edit and delete.

`http://localhost:8090/bigtable` renders 1 000 rows as a performance smoke test.

### Authentication

> **Note:** the login route is `/auth/login`, not `/login`.

`http://localhost:8090/auth/login`

Demo credentials (defined in `Routes.Auth.pas`):

| Username | Password | Role |
|---|---|---|
| `admin` | `admin` | admin |
| `user` | `user` | user |

After login, a base64 session cookie is set. Logout at
`http://localhost:8090/auth/logout`.

This is a demonstration-only cookie scheme — not for production use.

## Environment variables

| Variable | Default | Purpose |
|---|---|---|
| `APP_SERVER_PORT` | `8080` | HTTP listen port |
| `APP_SERVER_RESOURCESPATH` | `''` | Absolute path to the `resources/` folder |
| `APP_DATABASE_FILE` | `''` | Absolute path to the SQLite database file |

## Relationship to Embarcadero's WebStencilsDemos

This sample replicates the structure of the
[WebBrokerProject](https://github.com/Embarcadero/WebStencilsDemos/tree/main/WebBrokerProject)
demo from Embarcadero's official WebStencilsDemos repository:

- **Tasks** — same in-memory CRUD with pending/done toggle
- **Customers** — same FireDAC + SQLite grid with pagination
- **Cookie auth** — same login/logout pattern
- **Flash messages** — same one-shot message cookie

The key difference is the transport: WebBrokerProject uses `TWebModule` +
Indy HTTP server; this demo uses Horse (`THorse.Listen`) with
horse-webstencils rendering the same WebStencils templates.

## Linux-specific requirements

FireDAC SQLite on Linux requires `libsqlite3-dev`:

```dockerfile
RUN apt-get install -y libsqlite3-dev
```

The package provides the unversioned `libsqlite3.so` symlink that
FireDAC's `dlopen` looks for. `libsqlite3-0` (runtime-only) installs
`libsqlite3.so.0` but not the symlink, causing a SIGSEGV at address `0x4`.
