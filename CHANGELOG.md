# Changelog

All notable changes are documented here.
Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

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
