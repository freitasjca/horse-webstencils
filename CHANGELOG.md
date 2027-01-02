# Changelog

All notable changes are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [0.3.4] - 2027-01-02

### Security

- **`@Import`, `@LayoutPage` and `@AddPage` could read files outside
  `ViewPath`.** `DoOnFile` detected the escape but returned
  `AHandled = False`, and WebStencils then opened the file with its own loader,
  which has no containment check. It is exploitable when a template takes the
  include name from request data, as in `@Import @(query.page)`. `DoOnFile` now
  either supplies the text or raises `EHorseException` (500). Affects 0.1.0 to
  0.3.3 on Delphi 12.2 and 13.
- On Linux and macOS the containment check is now case-sensitive, so
  `/app/Views` no longer counts as inside `/app/views`.

### Changed

- **A logged-in user without the required role now gets 403 instead of 401.**
  `Render` sends the `UnauthorizedViewName` template for both, with the matching
  status. Code that tests `E.Status = THTTPStatus.Unauthorized` to catch a role
  failure must also test `THTTPStatus.Forbidden`.
- **horse-session is no longer a dependency in `boss.json`.** It pulled in the
  CrossSocket provider and Delphi-Cross-Socket for every user. If you use
  `Horse.WebStencils.Session`, run
  `boss install github.com/freitasjca/horse-session`.
- A missing include now fails with `WebStencils include not found: <name>`
  instead of WebStencils' own file error. Apps that relied on the native loader
  to find includes outside `ViewPath` must assign their own `OnFile`.

### Fixed

- **v0.3.3 does not compile.** `Horse.WebStencils.pas` listed `System.TypInfo`
  in both the interface and implementation `uses` clauses, which Delphi rejects.
  Skip v0.3.3 and use this version.
- README: the login redirect example caught exception classes that `Content` has
  not raised since 0.2.4. Also corrected the method signatures, status table and
  roadmap.

### Tests

- Gate probe 26 (include containment); probe 5 now expects 403.
- Five DUnitX cases for includes; the two auth-failure cases now check the
  status code, not only the exception class.
- Delphi 12.2 and Delphi 13, Win32: DUnitX 18/18 on both; gate 26/26 on 13 and
  23 PASS + 3 SKIP on 12.2. The include tests fail on the 0.3.3 source.

## [0.3.3] - 2026-12-31

> **Broken release: does not compile.** Use 0.3.4. The gate results below came
> from a build made before the tagged source.

### Added

- **`THorseWebStencilsView.HasVar`** — class function that returns `True` if a
  name is already registered on a given `TWebStencilsProcessor` (or on its
  linked engine).  Delegates directly to `AProcessor.HasVar`.  Returns `False`
  when `AProcessor` is nil.  Call from inside an `ABeforeRender` closure to
  guard duplicate `AddVar` calls when `DuplicateBehavior = ddError`.

- **`THorseWebStencilsView.DuplicateBehavior: TWebStencilsDataVarDuplicates`**
  — class property that controls how the per-request processor responds when
  `AddVar` is called with a name already registered.  Applied to every processor
  created by `Content()`.  Valid values: `ddIgnore` (default — later call is a
  no-op), `ddReplace` (later call replaces the earlier binding), `ddError`
  (later call raises).  Set once at app startup.

- **`THorseWebStencilsView.AddWhitelistType`** (Delphi 13 only) — same as
  `AddWhitelistClass` but accepts a `PTypeInfo` parameter.  Use when the type
  is not a class (record, interface).  Pass `TypeInfo(TMyRecord)`.

- **`THorseWebStencilsView.AddWhitelistObject`** (Delphi 13 only) — same as
  `AddWhitelistClass` but accepts a live `TObject` instance.  The whitelist
  entry is keyed on that specific object, not its class.

- **Probe 24** in the HTTP gate — runtime validation of `HasVar`:
  `GET /has-var` checks `HasVar` returns `False` before and `True` after a
  manual `AddVar` inside `ABeforeRender`; response body carries
  `HAS_VAR_OK_7a2b1c`.  Also added `has-var.html` to `samples/basic/views/`.

- **Probe 25** in the HTTP gate — runtime validation of `DuplicateBehavior`:
  `GET /dup-var` saves/sets `ddReplace`, registers `greeting` twice with
  different `TBeforeRenderMarker` objects; template `dup-var.html` renders
  `@greeting.Marker`; response body carries `DUP_VAR_OK_b5e82f` and
  `SECOND_93a1`, proving the second `AddVar` won.  Also added `dup-var.html`
  to `samples/basic/views/`.

## [0.3.2] - 2026-12-31

### Added

- **`THorseWebStencilsView.OnProcessorError: TWebStencilsErrorEvent`** — class
  property that wires a handler for non-fatal template processing errors
  (unresolved `@variable`, unhandled directive argument, etc.).  Previously
  such errors were silently rendered as the literal unresolved name; now
  callers can assign an instance method to log or collect them.  Wired in
  `Content()` before the `OnProcessorConfigure` hook and `ABeforeRender`, so
  either can override per-request.  Anonymous methods cannot be assigned
  directly (Delphi `procedure of object` constraint — see delphi-pitfalls §20).
- **Probe 23** in the HTTP gate — runtime validation of `OnProcessorError`:
  `GET /error-event` renders `error-event.html` (contains `@nonexistent.prop`)
  with a `TErrorCollector` installed as the class-level handler; response body
  carries `ERROR_EVENT_FIRED_b4f9e2:…` on BOTH Delphi 13 Florence (23/23 PASS)
  and Delphi 12.2 Athens (20 PASS + 3 SKIP).  Also added `error-event.html` to
  `samples/basic/views/`.

## [0.3.1] - 2026-12-31

### Added

- **`boss.json` dependency on horse-session `>= 0.1.0-alpha.4`** — declared
  as a regular dep since `Horse.WebStencils.Session.pas` (shipped in v0.3.0)
  uses `Horse.Session.Types` in its interface.  Projects that only use
  `Horse.WebStencils.pas` are unaffected; horse-session is not compiled unless
  `Horse.WebStencils.Session` is in a project's `uses` clause.
- **`/session-demo` route in `samples/basic/`** and **probe 22** in the HTTP
  gate — end-to-end validation of `THorseWebStencilsSessionView.Render`:
  route creates `TPrincipal(IsAuthenticated=True, Roles=['admin'])`, calls
  `SetPrincipal`, renders with `THorseWebStencilsSessionView`; template guards
  `@LoginRequired(admin)` before a unique sentinel.  Gate: 22/22 D13 PASS,
  19 PASS + 3 SKIP D12.2 (2026-12-31).

## [0.3.0] - 2026-12-31

### Added

- **`Horse.WebStencils.Session.pas`** — thin bridge unit that reads auth state
  from horse-session's `TPrincipal` and forwards it to
  `THorseWebStencilsView.Render`/`Content` automatically.  Routes use
  `THorseWebStencilsSessionView.Render(Res, 'view', nil, Req)` instead of
  `THorseWebStencilsView.Render(..., True, 'admin')` — no explicit
  `AUserLoggedIn`/`AUserRoles` arguments.  Requires horse-session
  >= 0.1.0-alpha.4 on the project search path; `Horse.WebStencils.pas` itself
  gains no dependency.  The companion unit only links in when explicitly added
  to a project's `uses` clause.

## [0.2.9] - 2026-12-31

### Fixed

- **`@query.*` template variables on Delphi 13 Florence** (`Horse.WebStencils.pas`).
  Previously, `@query.param` was unavailable on Delphi 13 because:
  1. Assigning `WebRequest` triggered an internal auth-override (Content() L2776–2783
     reads `WebRequest.AuthUserName`; empty on plain GETs → forces `UserLoggedIn=False`).
  2. Merely referencing `TWebPostProcessorRequest` in the binary activates D13's new
     pipeline mode, which unconditionally dereferences `ProcessorRequest` — causing an
     access violation when it was nil (routes with `ARequest=nil`, e.g. `/escapes`).
  The fix: on Delphi 13+, `ProcessorRequest` is **always** created (even when
  `ARequest=nil`). `ProcessorRequest.Vars` is populated from `ARequest.Query.Dictionary`
  when a request is present; `GetLoggedUserFunc` is set when `AUserLoggedIn=True` to
  preserve the caller's auth state without a `WebRequest`. On Delphi 12.2 the existing
  `WebRequest` path is unchanged. Gate: probe 21 (`/query-demo?search=hello&page=2`,
  D13-only). D13 gate: **21/21 PASS**.

### Added

- **`/query-demo` route in `samples/basic/`** — demonstrates `@query.search` and
  `@query.page` resolved via `ProcessorRequest.Vars` (D13). The gate proves both
  parameters reach the template. D12.2 uses `WebRequest.QueryFields` automatically.

## [0.2.8] - 2026-12-30

### Added

- **`THorseWebStencilsView.AddModule`** (`Horse.WebStencils.pas`).
  Thin wrapper over `TWebStencilsProcessor.AddModule` (Delphi 12.2+).
  Registers all published properties of a module object that are annotated
  with `[WebStencilsVar]` as template variables. The bare attribute uses the
  property name as the variable name; `[WebStencilsVar('alias')]` renames it.
  Requires a `{$M+}` scope on the module class (or inherit from `TPersistent`)
  so the published section exposes RTTI.

- **`/module-demo` route in `samples/basic/`** — demonstrates `AddModule` with
  a `TModuleBundle` whose `Author: TPerson` (bare `[WebStencilsVar]`) resolves
  as `@Author.Name` and `Data: TStats` with `[WebStencilsVar('stats')]` resolves
  as `@stats.Count`.

- **`/module` route in `samples/complete/`** — `AddModule` demo in the complete
  sample, linked from the navigation bar.

- **Probe 20** in `tests/run-http-gate.sh`: verifies `AddModule` reflective
  `[WebStencilsVar]` registration — member-name path (sentinel
  `MODULE_PERSON_a9f3`) and renamed-var path (sentinel `stats-count-7`).
  **VALIDATED 2026-12-30: D12.2 Athens Update 2 Win32 Debug: 18 PASS + 2 SKIP;
  D13 Florence Win32 Debug: 20/20 PASS.**

## [0.2.7] - 2026-12-30

### Fixed

- **Gate probes 4 and 5 assertions corrected** (`tests/run-http-gate.sh`).
  Probes 4 and 5 had been asserting HTTP 500 for `@LoginRequired` failures.
  v0.2.4 changed the behavior so that horse-webstencils wraps the auth exception
  as `EHorseException.Status(Unauthorized)` → HTTP 401. The gate was written before
  v0.2.4 and had not been re-run against the v0.2.4+ binary until this session.
  Assertions updated to expect HTTP 401. No code change — gate-only fix.

- **Thread safety: `TWebStencilsEngine` race eliminated** (`Horse.WebStencils.pas`).
  Previously a single `class var FEngine` was shared across all concurrent requests.
  `TWebStencilsProcessor.Engine := FEngine` and the subsequent `LProcessor.Free` both
  call into `FEngine`'s internal `FreeNotification` / `RemoveFreeNotification` chain,
  which modifies `FEngine.FFreeNotifies` (a `TList`) from arbitrary concurrent threads
  — a data race under sustained load.  Fix: create a fresh `TWebStencilsEngine`
  per `Content()` call, set `RootDirectory` and `DefaultFileExt` from the
  read-only class vars, then free it in the same `finally` block.  The class-var
  `FEngine` field is removed; `SetViewPath` / `SetDefaultExtension` now update
  only the class-var cache.  `@AddPage` / `@RenderPages` / `@ExtraHeader` /
  `@RenderHeader` are unaffected — the per-request engine carries the same
  `RootDirectory` as before.

### Added

- **Probe 19** in `tests/run-http-gate.sh`: 500 concurrent requests at P=50
  with output-integrity check — each response is verified to contain the
  correct per-request email (not output from a different concurrent request).
  Catches shared-engine contamination and crash under sustained parallel load.
  **VALIDATED 2026-12-30: D12.2 Athens Update 2 Win32 Debug: 17 PASS + 2 SKIP;
  D13 Florence Win32 Debug: 19/19 PASS.** Working-set delta for
  probe 11 (500 serial): 96 KB (0.1 KB/req) — no memory leak from per-request engine
  creation.

## [0.2.6] - 2026-12-30

### Added

- **`tests/Horse.WebStencils.TestCase.pas`** — 13-case DUnitX in-process
  test fixture. **VALIDATED 2026-12-30: 13/13 PASS on Delphi 12.2 Win32.**
  Covers: class property read-back (`ViewPath`, `DefaultExtension`);
  `Content` RTTI binding and Unicode pass-through (`{$M+}` trap documented);
  file-not-found and path-traversal refusal (both raise `EHorseException`);
  `@LoginRequired` / role guard raising and passing; `OnProcessorConfigure`
  called exactly once per `Content` call; `AddInitVar` lazy initializer
  fires exactly once. No HTTP server required.

## [0.2.5] - 2026-12-30

### Added

- **`samples/webstencils-demo/`** — full-featured Horse application that
  replicates the
  [WebBrokerProject](https://github.com/Embarcadero/WebStencilsDemos/tree/main/WebBrokerProject)
  from Embarcadero's official WebStencilsDemos repository, using Horse as
  the transport and horse-webstencils for template rendering.
  - **Tasks** — in-memory CRUD with pending/done status toggle (⚪ / ✅);
    seven seed tasks; reset-to-defaults
  - **Customers** — paginated FireDAC + SQLite grid (add, edit, delete);
    20 seed rows auto-inserted on first run; `/bigtable` renders 1 000 rows
    as a performance smoke test
  - **Cookie auth** — login/logout with flash messages; demo credentials
    `admin/admin` and `user/user`; auth routes under `/auth/` prefix
  - **Docker PAServer stack** — `.devcontainer/` with `Dockerfile` (based on
    `radstudio/paserver:florence`) + nginx reverse proxy; `libsqlite3-dev`
    added so FireDAC SQLite resolves `libsqlite3.so` on Linux (the runtime
    package `libsqlite3-0` only ships the versioned `.so.0` and causes a
    SIGSEGV at address `0x4` without the `-dev` symlink)
  - **README** with full route table, env var reference, PAServer tarball
    copy step, IDE connection-profile setup, and the `/auth/login` route note

### Fixed

- **Task toggle icon** — `TTaskItem.CheckIcon` previously returned the
  HTML entity strings `&#9898;` / `&#9989;`, which WebStencils HTML-escapes
  to literal text. Changed to the actual Unicode characters `#$26AA` (⚪)
  and `#$2705` (✅).

## [0.2.4] - 2026-12-19

### Fixed

- **UTF-8 mojibake in rendered templates** — `Render` now sets
  `Content-Type: text/html; charset=utf-8` instead of plain `text/html`.
  Without the charset parameter Horse defaulted to `ISO-8859-1` (inherited
  from Indy's response info), which silently dropped em-dashes, middots and
  any non-Latin-1 UTF-8 characters from UTF-8 template files to `?`. Every
  deployment serving non-ASCII content was shipping mojibake. One-line fix
  in `Horse.WebStencils.pas`.
- **`@LoginRequired` returned HTTP 500 instead of 401** — `Render` caught
  `EWebStencilsLoginRequired` (Delphi 12.2) / `EWebNotAuthenticated`
  (Delphi 13+) and re-raised the raw exception. Horse's default error
  handler converted it to `500 Internal Application Error`. Now converted
  to `EHorseException.Status(Unauthorized)` for a proper 401 response.

### Added

- **`THorseWebStencilsView.UnauthorizedViewName` class property** — name of
  the template rendered when `@LoginRequired` triggers. Default:
  `'unauthorized'`. If the file exists (resolved against `ViewPath` +
  `DefaultExtension`), `Render` emits HTTP 401 with that HTML body. If the
  file is missing or itself fails to render, `Render` falls through to the
  standard `EHorseException` path (JSON `Authentication required` body —
  API-friendly default). Consumers choose per-app: drop an
  `unauthorized.html` for a browser-friendly sign-in page, leave it off for
  a JSON API.
- **`unauthorized.html` sample view** in the `complete` demo. Standalone
  (no `@layoutpage`), self-contained styles, links back to the two
  signed-in variants. Literal `@LoginRequired` text in prose uses the HTML
  entity `&#64;` so WebStencils treats it as literal, not as a directive —
  a non-obvious trap when authoring a template that documents directives
  by name.

### Changed

- **Sample `.dpr` view-model types opt in to `{$M+}` explicitly** so the
  compiler stops warning `W1055 PUBLISHED caused RTTI ($M+) to be added to
  type 'TPerson'` once per class. Scoped with `{$M-}` after the last
  view-model so unrelated utility classes aren't affected.
- **`views/auth.html` explainer refreshed** — the old text described
  `@LoginRequired` as producing a `500`. With the 401 fix in place the
  prose now describes the 401 + `UnauthorizedViewName` fallback path.

### Verified

- **Delphi 13 Florence, 64-bit Linux cross-compile via PAServer 37.0**,
  2026-12-19 — `complete_webstencils` deployed to Ubuntu 22.04. Three
  curl probes in `/auth`:
  - `?logged=0` → `HTTP/1.1 401 Unauthorized`, `Content-Type: text/html;
    charset=utf-8`, body contains `<h1>Sign in required</h1>`.
  - `?logged=1&role=user` → `HTTP/1.1 401 Unauthorized` (wrong role for
    `@LoginRequired(admin)`), same HTML body.
  - `?logged=1&role=admin` → `HTTP/1.1 200 OK`, auth content renders.
- **UTF-8 bytes confirmed on the wire** — `WebStencils — Complete`
  layout title renders with em-dash bytes `e2 80 94`, not stripped to `?`.

## [0.2.3] - 2026-12-18

### Added

- **`THorseWebStencilsView.AddInitVar` class method** — thin wrapper over
  Delphi 12.2+ native `TWebStencilsProcessor.AddInitFunc`. Registers a
  variable whose value object is lazily constructed on the first template
  read of `@AName.<prop>`. If the template never references the name,
  the init function never fires — useful for expensive view-model
  construction (DB fetches, I/O, computation) that should only run when
  the view actually needs it.
  - Signature: `AddInitVar(AProcessor: TWebStencilsProcessor; AName: string;
    AInitFunc: THorseWebStencilsInitFunc; AOwned: Boolean = True)`.
  - New type: `THorseWebStencilsInitFunc = reference to function: TObject`
    (same signature as Web.Stencils' native `TWebStencilsInitFunc`; aliased
    so callers don't have to reach into `Web.Stencils` directly).
  - Call from inside an `ABeforeRender` closure — each per-request
    processor gets its own lazy registration.
  - `AOwned=True` means the processor frees the constructed object on
    processor destruction (immediately after the render); callers don't
    need their own cleanup. Pass `False` only if you keep the object
    cached elsewhere.
  - Works on both Delphi 12.2 and Delphi 13 Florence. The D13-only 4-arg
    overload of `AddInitFunc` (with a `TWebStencilsLookupFunc`) is
    reachable via `AProcessor.AddInitFunc(name, init, owned, lookupFunc)`
    directly — not wrapped here to keep the API surface narrow.
- **Sample route `/lazy-init?name=X`** — demonstrates the hook. Handler
  captures the query param via closure; `AddInitVar` registers a
  `TLazyGreeter` returned on first access, whose `Message` reads
  `"Hello, <name>!"`. Template renders `@greeter.Message`.
- **Gate expanded to 18 probes** — probe 18 asserts the greeting reaches
  the body on both toolchains (no `{$IF CompilerVersion}` guard, since
  `AddInitFunc` is Delphi 12.2+ native).

### Verified

- **Delphi 12.2 Athens Update 2 Win32** — 16 PASS + 2 SKIP (probes 16 and
  17 remain D13-only; probe 18 PASSES), 2026-12-18.
- **Delphi 13 Florence Win32** — 18/18 PASS including `AddInitVar` lazy
  construction + `@greeter.Message` native resolution, 2026-12-18.

## [0.2.2] - 2026-12-17

### Added

- **`THorseWebStencilsView.AddWhitelistClass` (Delphi 13 Florence only)** —
  thin class method over Delphi 13's new `TWebStencilsProcessor.Whitelist`
  class property (`IWhitelist` from `System.Bindings.EvalProtocol`). Forwards
  to `Configure(AClass, AAllowedMembers, ABlockedMembers, AReset)`. The
  whitelist is **process-global** (class property, shared across all
  processor instances) and should be configured ONCE at app startup, not
  per-request. Unregistered classes get full default-allow access per
  `IWhitelist` contract. Guarded `{$IF CompilerVersion >= 37.0}`; absent
  on Delphi 12.2 (the backing class property doesn't exist). Gate probe 17
  validates on D13 (`Allowed` + `Visible` render, `Blocked` filtered);
  SKIPs cleanly on D12.2.
  - Escape hatch for the `PTypeInfo` and `TObject` Configure overloads not
    wrapped by `AddWhitelistClass`: call `TWebStencilsProcessor.Whitelist.Configure(...)`
    directly — it's a public class property.
- **Gate expanded to 17 probes** — probe 17 (AddWhitelistClass on D13,
  SKIP on D12.2).

### Verified

- **Delphi 12.2 Athens Update 2 Win32** — 15/15 PASS + 2 SKIP (probes 16
  and 17 are D13-only, correctly gated out at build time), 2026-12-17.
- **Delphi 13 Florence Win32** — 17/17 PASS including `AddWhitelistClass`
  wrapping D13's class-level `TWebStencilsProcessor.Whitelist`, 2026-12-17.
  Default-allow for unregistered classes verified in the same run — all
  existing probes continue to render their view-model classes normally.

## [0.2.1] - 2026-12-17

### Added

- **`ABeforeRender` trailing parameter on `Render` / `Content`** — optional
  `THorseWebStencilsConfigureProc` (same type as `OnProcessorConfigure`) that
  fires immediately before `TWebStencilsProcessor.Content`. Ordering is
  class-hook first, per-call hook second, so route-local mutations win over
  app-wide defaults. Use for route-scoped `AddVar` bindings, per-request
  property tweaks (e.g. `LanguageId` from an `Accept-Language` header), or
  temporary `OnError` overrides without touching the global hook. Existing
  call sites compile unchanged — the parameter defaults to `nil`.
- **`GET /version` route in `basic_webstencils`** — returns the Delphi
  version baked in at compile time (`Delphi 12.x Athens (CV 36.0)` or
  `Delphi 13 Florence (CV 37.0)`). The gate queries it before any functional
  probe so each run log self-documents the toolchain that produced the exe.
- **`GET /before-render?tag=X` sample route** — demonstrates the per-call
  hook. The handler passes an anonymous procedure as the trailing
  `BeforeRender` argument; the closure `AddVar`s a `TBeforeRenderMarker`
  so the template can render `@br.Marker` with route-scoped state.
- **Gate grown to 15 probes** — probe 15 asserts the `ABeforeRender` closure
  fires AND the class-level `OnProcessorConfigure` still fires on the same
  request (both markers present in the body).
- **FPC build-time guard** — `{$IFDEF FPC} {$FATAL ...} {$ENDIF}` at the top
  of `Horse.WebStencils.pas` and `Horse.WebStencils.Helpers.pas` halts FPC
  compilation with a clear "Delphi-only; no FPC/Lazarus equivalent" message
  instead of letting FPC fail with a cryptic missing-unit error on
  `Web.Stencils` / `REST.Json` / `System.Bindings.Methods`.
- **`THorseWebStencilsView.AddLookupVar` (Delphi 13 Florence only)** — thin
  wrapper over D13's new `TWebStencilsProcessor.AddVar` 4-arg overload. Accepts
  a `THorseWebStencilsLookupFunc` with a simplified signature
  (`function(const AName, APropName: string; var AValue: string): Boolean`);
  the wrapper trampolines to D13's native `TWebStencilsLookupFunc` via
  `TWebStencilsDataVar.Name`. Bypasses the `OnValue` round-trip entirely —
  when the template evaluates `@name.prop`, WebStencils calls the lookup
  function directly instead of walking RTTI. Call from inside an
  `ABeforeRender` closure. Guarded `{$IF CompilerVersion >= 37.0}`;
  unavailable on Delphi 12.2 (the `OnValue`+RTTI path remains the way to
  resolve custom `@obj.prop` values on 12.2). Sample route `/lookup-var?tag=X`
  demonstrates the wire-up; gate probe 16 validates it on D13 and cleanly
  skips on D12.2.
- **`samples/basic/views/type-dispatch.html`** — template for the existing
  probe 14 (OnValue RTTI dispatch), inadvertently omitted from v0.2.0's tag.

### Verified

- **Delphi 12.2 Athens Update 2 Win32** — `basic_webstencils.dpr` compiles;
  live HTTP gate is 15/15 PASS + 1 SKIP (probe 16 is D13-only, correctly
  gated out at build time), 2026-12-17.
- **Delphi 13 Florence Win32** — `basic_webstencils.dpr` compiles; live HTTP
  gate is 16/16 PASS including `AddLookupVar` wrapping D13's native
  `TWebStencilsLookupFunc`, 2026-12-17.

## [0.2.0] - 2026-12-16

### Added

- **`Horse.WebStencils.Helpers`** unit — registers five template helpers via
  `TBindingMethodsFactory.RegisterMethod` from an `initialization` block:
  `upper`, `lower`, `trim`, `toJson`, `defined`. Call them with `@(upper(var))`
  in templates. Note: `@if defined(x)` does NOT invoke registered helpers —
  use `@(defined(x))` for inline helper calls.
  - `toJson` serializes any `TObject` via `REST.Json.TJson.ObjectToJsonString`.
    Requires `published` properties on the target class; applies camelCase to
    property names (e.g. `Email` → `"email"`). WebStencils HTML-entity-escapes
    all output, so JSON quotes appear as `&quot;` in the page body.
- **`TWebStencilsEngine` wired** — `THorseWebStencilsView` now creates a shared
  `TWebStencilsEngine` (class-var `FEngine`) in the class constructor and wires
  it to each per-request processor via `LProcessor.Engine := FEngine`. This is
  required for `@AddPage`/`@RenderPages`/`@ExtraHeader`/`@RenderHeader` layout
  composition — these directives resolve files through `Engine.RootDirectory`
  directly, bypassing `OnFile`. Without a wired engine, `@AddPage` silently
  finds no files and `@RenderPages` renders nothing.
- **Sample expanded** — `samples/basic/basic_webstencils.dpr` gains four new routes:
  - `/sentinel` — proves the `OnProcessorConfigure` hook fires per-request
  - `/escapes?text=…` — renders a value in five HTML contexts (text, attribute, URL, `<script>`, `<style>`)
  - `/layout-slots` — demonstrates `@ExtraHeader`/`@AddPage`/`@RenderPages` with `layout-slots.html` and `slot_fragment.html`
  - `/helpers/:name` — exercises the five helpers in `Horse.WebStencils.Helpers`
- **Gate grown to 13 probes** — adds (12) layout-composition assertions and
  (13) helper assertions to `tests/run-http-gate.sh`.

### Notes

- Fragment filenames in `@AddPage` must match `[a-zA-Z0-9_]+`. Hyphens cause
  the WebStencils tokenizer to stop at the first `-` character. Use underscores
  (e.g. `@AddPage slot_fragment`, not `@AddPage slot-fragment`).
- `TWebStencilsEngine.SetViewPath` and `SetDefaultExtension` class-property
  accessors require `static` on the setter declaration (Delphi E2355: class
  property accessor must be a class field or class static method).

### Verified

- **Delphi 12.2 Win32** — full 13/13 live HTTP gate (2026-12-16). `upper`,
  `lower`, `toJson`, `defined` helpers confirmed. `@ExtraHeader`/`@RenderHeader`
  + `@AddPage`/`@RenderPages` confirmed. `TWebStencilsEngine` wiring confirmed.

## [0.1.1] - 2026-12-12

### Fixed

- **Delphi 13 Florence compilation** — `EWebStencilsLoginRequired` does not
  exist in Delphi 13 (CompilerVersion >= 37.0). The engine now raises
  `EWebNotAuthenticated` (not logged in) and `EWebNotAuthorized` (wrong role)
  from `Web.HTTPApp` instead. Both are subclasses of `EWebSecurity`.
  `Horse.WebStencils.pas` now carries a `{$IF CompilerVersion >= 37.0}` guard
  in the `uses` clause (`Web.HTTPApp`) and in the `except` handler
  (`EWebSecurity` on 13+, `EWebStencilsLoginRequired` on 12.2).
- **Delphi 13 auth override** — `TWebStencilsProcessor.Content()` in Delphi 13
  resets `UserLoggedIn` from `WebRequest.AuthUserName` when no session is
  present, clobbering manually-set values. `Horse.WebStencils.pas` now skips
  the `WebRequest` assignment on Delphi 13+; auth state flows correctly through
  `TWebStencilsFakeSession` instead. Known limitation: `@query` template
  variables are unavailable in Delphi 13 (they require `ProcessorRequest`, a
  new Delphi 13 pipeline object not yet integrated).
- **Catch-all exception handler** — unexpected exceptions from
  `TWebStencilsProcessor.Content` are now wrapped in `EHorseException` HTTP 500
  with the exception class name and message
  (`WebStencils unexpected EXxx in view "name": message`) rather than
  propagating to Horse's generic `Internal Application Error` handler.

### Verified

- **Delphi 13 Florence Win32** — `basic_webstencils.dpr` compiles and the
  full 11-probe live HTTP gate passes 11/11 (2026-12-12). Auth probes verified:
  `@LoginRequired` not-logged-in (500), `@LoginRequired(role)` wrong-role (500),
  and `@LoginRequired(role)` correct-role (200 with guarded content rendered).
  `EWebNotAuthenticated` / `EWebNotAuthorized` / `EWebSecurity` hierarchy
  behaviour confirmed at runtime.

## [0.1.0] - 2026-12-12

First tagged release. Delphi-only Horse middleware that wraps
`TWebStencilsProcessor` (Delphi 12.2+) behind a `THorseWebStencilsView`
class-method API.

### Added

- `THorseWebStencilsView.Content` / `.Render` class-method API wrapping
  `TWebStencilsProcessor`:
  - `AViewData: TDictionary<string, TObject>` — bindings via
    `AddVar(..., Owned=False)`; dictionary and its objects stay caller-owned.
  - `ARequest: THorseRequest` — optional, forwards the underlying
    `TWebRequest` to the processor.
  - `AUserLoggedIn: Boolean` + `AUserRoles: string` — populate the
    processor's `UserLoggedIn`/`UserRoles` properties so `@LoginRequired`
    and `@LoginRequired(role)` work without a session middleware dependency.
- `THorseWebStencilsView.OnProcessorConfigure` class property — per-request
  hook invoked after the engine's default configuration and before
  `Content`. Use it to register custom helper methods via
  `TBindingMethodsFactory.RegisterMethod`, override `OnValue`/`OnFile`, or
  add extra `AddVar` objects.
- Engine-installed `OnFile` handler — resolves `@Import` and `@LayoutPage`
  relative paths against `ViewPath`, with path-traversal containment: any
  resolved path outside `ViewPath` is silently not handled so the
  processor's default resolver (which fails) surfaces the attempt.
- `ResolveViewFile` path-traversal guard — an `AViewName` that resolves
  outside `ViewPath` raises `EHorseException` HTTP 500 with the message
  `WebStencils view path escapes ViewPath: <input>`.
- `EWebStencilsLoginRequired` re-raise — the `Content` try/except re-raises
  this exception unchanged so route handlers can redirect on login
  requirement; other `EWebStencilsException` descendants are wrapped in
  `EHorseException` HTTP 500 with the view name in the message.
- `samples/basic/` — runnable Horse app with five routes (`/`, `/about`,
  `/person/:name`, `/admin`, `/view`) and five templates (`layout.html`,
  `index.html`, `about.html`, `person.html`, `admin.html`) demonstrating
  static rendering, data binding, layout inheritance,
  `@LoginRequired(role)`, and query-driven view-name resolution.
- `tests/run-http-gate.sh` — bash live HTTP gate with seven probes.
  Launches the Windows-built sample from a WSL shell via `curl.exe`
  (independent of WSL2 networking mode). Probes cover `@LayoutPage` via
  `OnFile`, `@AddVar` + RTTI interpolation, `@variable` HTML-entity
  escaping, both `@LoginRequired` negative cases, the positive role-match
  case, and `ResolveViewFile` path-traversal reject.

### Verified

- **Delphi 12.2 Win32** — `basic_webstencils.dpr` compiles and the 7-probe
  live HTTP gate passes 7/7 (2026-12-12).

### Not yet verified

- Delphi 13 Florence (compile or runtime).
- Thread safety under concurrent load.
- Context-specific escaping — only HTML text context is proven; HTML
  attribute, URL, JavaScript, and CSS positions still need targeted probes
  before being claimed safe.
- `OnProcessorConfigure` hook firing — no probe in the sample installs one.
