# Changelog

All notable changes are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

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
