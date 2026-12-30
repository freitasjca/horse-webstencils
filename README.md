# horse-webstencils

Server-side HTML templating for the [Horse](https://github.com/HashLoad/horse) web framework using Delphi WebStencils (`Web.Stencils`).

## Requirements

| Requirement | Detail |
|---|---|
| RAD Studio | Delphi 12.2 Athens Update 2 or Delphi 13 Florence (both verified). WebStencils first ships in the 12.2 cycle. |
| Edition | Professional, Enterprise, or Architect — **not Community Edition** (Community does not ship WebStencils). |
| Horse | `>= 3.3.0` (declared in `boss.json`). |
| FPC / Lazarus | Not supported. `Web.Stencils` is a Delphi-only RTL unit. |

## Installation

```
boss install github.com/freitasjca/horse-webstencils
```

`Web.Stencils` ships with the IDE and does not need a separate Boss install.

## Quick start

```pascal
uses
  Horse,
  Horse.WebStencils,
  System.IOUtils,
  System.Generics.Collections;

type
  TPerson = class
    Name:  string;
    Email: string;
  end;

begin
  // Point to your template directory once, before THorse.Listen.
  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  // Static template — no data.
  THorse.Get('/about',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'about');
    end);

  // Template with data.
  THorse.Get('/person/:name',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LPerson:   TPerson;
      LViewData: TDictionary<string, TObject>;
    begin
      LPerson := TPerson.Create;
      try
        LPerson.Name  := Req.Params['name'];
        LPerson.Email := LPerson.Name.ToLower + '@example.com';

        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('person', LPerson);
          THorseWebStencilsView.Render(Res, 'person', LViewData, Req);
        finally
          LViewData.Free;
        end;
      finally
        LPerson.Free;
      end;
    end);

  // Template with auth state — pass logged-in and roles from your session.
  THorse.Get('/admin',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(
        Res, 'admin', nil, Req,
        {AUserLoggedIn=}SessionIsLoggedIn,
        {AUserRoles=}   SessionRoles);
    end);

  THorse.Listen(9000);
end.
```

`views/person.html`:

```html
@layoutpage layout
<h1>@person.Name</h1>
<p>Email: @person.Email</p>
```

`views/layout.html`:

```html
<!DOCTYPE html>
<html>
<head><title>Demo</title></head>
<body>
  @RenderBody
</body>
</html>
```

`views/admin.html`:

```html
@layoutpage layout
<h1>Admin</h1>
@LoginRequired(admin)
<p>Visible only when UserLoggedIn=True and UserRoles contains "admin".</p>
```

## API

### `THorseWebStencilsView.ViewPath`

Directory that contains your `.html` template files. Set once before `THorse.Listen`. Relative paths resolve from the process working directory; prefer an absolute path built with `ExtractFilePath(ParamStr(0))`. `@Import` and `@LayoutPage` resolve relative to this directory, with path-traversal containment enforced.

Default: `'views'`

### `THorseWebStencilsView.DefaultExtension`

File extension added to view names that have none.

Default: `'html'`

### `THorseWebStencilsView.OnProcessorConfigure`

Optional hook, called once per request after the engine has configured each processor and before `Content` runs. Use it to register custom helper methods (`TBindingMethodsFactory.RegisterMethod`), override `OnValue`/`OnFile`, or add per-request `AddVar` objects — your code has the final word over engine-set defaults.

```pascal
THorseWebStencilsView.OnProcessorConfigure :=
  procedure(const AProcessor: TWebStencilsProcessor)
  begin
    AProcessor.AddVar('site', gSiteInfo, {Owned=}False);
  end;
```

### `THorseWebStencilsView.Content`

```pascal
class function Content(
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject> = nil;
  const ARequest:      THorseRequest                = nil;
  const AUserLoggedIn: Boolean                      = False;
  const AUserRoles:    string                       = ''): string;
```

Renders the named view and returns the HTML as a string. Raises `EHorseException` (HTTP 500) when the template file is not found, when the resolved path escapes `ViewPath`, or when WebStencils reports a template error. Re-raises `EWebStencilsLoginRequired` unchanged so you can redirect to a login page.

`AUserLoggedIn` and `AUserRoles` populate the processor's `UserLoggedIn` and `UserRoles` properties, which the `@LoginRequired` and `@LoginRequired(role)` directives consult.

### `THorseWebStencilsView.Render`

```pascal
class procedure Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject> = nil;
  const ARequest:      THorseRequest                = nil;
  const AUserLoggedIn: Boolean                      = False;
  const AUserRoles:    string                       = '');
```

Calls `Content` and writes the result to `AResponse` with `Content-Type: text/html`. Equivalent to `Res.ContentType('text/html').Send(Content(...))`.

### View data ownership

Objects in `AViewData` are bound with `AddVar(..., Owned=False)`. The processor does **not** free them. Free the dictionary and any objects you created after `Render` returns.

### Path traversal

`Content` resolves `AViewName` against `ViewPath` and refuses any resolved path that escapes it (via `..` segments or an absolute path outside `ViewPath`). The refusal is an `EHorseException` with status 500 and the message `WebStencils view path escapes ViewPath: <input>`. The same containment check applies to `@Import` and `@LayoutPage` file lookups.

## Template syntax

WebStencils uses a Razor-like `@` prefix. Directive dispatch is **case-insensitive** (`@foreach` == `@ForEach`). Core constructs verified against Delphi 12.2 source:

| Construct | Syntax |
|---|---|
| Output a variable | `@variable` |
| Object property (RTTI, public/published) | `@obj.Name` |
| Expression | `@(expression)` |
| Loop (new syntax with local var) | `@ForEach(var x in collection){...}` |
| Conditional | `@if condition {...}` / `@else {...}` |
| Layout | `@LayoutPage layoutname` (top of page) |
| Body slot in layout | `@RenderBody` |
| Include partial | `@Import partialname` |
| Comment | `@* … *@` |
| Literal `@` | `@@` |
| Login guard | `@LoginRequired` |
| Login + role guard | `@LoginRequired(rolename)` |

Output of `@variable` and `@obj.property` is **HTML-entity-escaped by default** (verified with a live XSS probe against Delphi 12.2 on 2026-12-12). Safe for HTML text context (`<td>`, `<p>`). For HTML attribute, URL, JavaScript, or CSS positions, encode untrusted strings explicitly before binding — HTML-entity escape is not sufficient for those positions.

For the full directive inventory (including `@AddPage`, `@ExtraHeader`, `@RenderHeader`, `@RenderPages`, `@Scaffolding`), consult the Delphi 12.2 WebStencils DocWiki: https://docwiki.embarcadero.com/RADStudio/en/WebStencils

## Template directory layout

```
views/
  layout.html          ← base layout with @RenderBody
  index.html           ← @layoutpage layout
  person.html
  partials/
    nav.html           ← @Import partials/nav
```

Set `ViewPath` to the `views/` root. Relative `@Import` and `@LayoutPage` names resolve against `ViewPath` via the engine's `OnFile` handler.

## `@LoginRequired`

`@LoginRequired` raises when `UserLoggedIn=False`; `@LoginRequired(rolename)` additionally raises when the role is not present in `UserRoles` (comma-separated). `THorseWebStencilsView.Content` re-raises the auth exception unchanged so your route handler can redirect.

The exception class differs by compiler version:

| Version | Exception class | Unit |
|---|---|---|
| Delphi 12.2 (CV 36.x) | `EWebStencilsLoginRequired` | `Web.Stencils` |
| Delphi 13+ (CV ≥ 37.0) | `EWebNotAuthenticated` (not logged in) or `EWebNotAuthorized` (wrong role) | `Web.HTTPApp` |

Portable redirect handler:

```pascal
uses
  {$IF CompilerVersion >= 37.0}
  Web.HTTPApp,   // EWebSecurity
  {$ELSE}
  Web.Stencils,  // EWebStencilsLoginRequired
  {$IFEND}
  ...;

try
  THorseWebStencilsView.Render(
    Res, 'admin', LViewData, Req,
    {AUserLoggedIn=}SessionIsLoggedIn,
    {AUserRoles=}   SessionRoles);
except
  {$IF CompilerVersion >= 37.0}
  on E: EWebSecurity do          // EWebNotAuthenticated or EWebNotAuthorized
    Res.RedirectTo('/login');
  {$ELSE}
  on E: EWebStencilsLoginRequired do
    Res.RedirectTo('/login');
  {$IFEND}
end;
```

The template-level guard is a presentation convenience — enforce authorization in your route handler before rendering.

## Sample

`samples/basic/` contains a runnable Horse application that demonstrates:

- `/about` — static template
- `/person/:name` — template bound to a Delphi object
- `/admin?logged=…&role=…` — `@LoginRequired(admin)` with the auth-state params
- `/view?name=…` — view name taken from the query string (used by the gate's traversal probe)
- `/sentinel` — proves the `OnProcessorConfigure` hook fires per-request
- `/escapes?text=…` — renders a value in five HTML contexts (text, attribute, URL, `<script>`, `<style>`)
- `/layout-slots` — demonstrates `@ExtraHeader`/`@RenderHeader` and `@AddPage`/`@RenderPages` layout composition
- `/helpers/:name` — exercises the five custom helpers registered by `Horse.WebStencils.Helpers`

Open `basic_webstencils.dpr` in Delphi, build, and run. Templates are served from the `views/` folder beside the executable.

### Full-featured demo — replicates Embarcadero's WebStencilsDemos

`samples/webstencils-demo/` is a complete Horse application that replicates
the [WebBrokerProject](https://github.com/Embarcadero/WebStencilsDemos/tree/main/WebBrokerProject)
from Embarcadero's official
[WebStencilsDemos](https://github.com/Embarcadero/WebStencilsDemos) repository,
using Horse as the transport instead of TWebModule + Indy.

Feature coverage:

- **Tasks** — in-memory CRUD with pending/done toggle (`⚪` / `✅`)
- **Customers** — paginated FireDAC + SQLite grid with add/edit/delete and a
  1 000-row stress table at `/bigtable`
- **Cookie auth** — login/logout with flash messages; demo credentials
  `admin/admin` and `user/user`

> **Route note:** the login page is at `/auth/login`, not `/login`.

Runs on Windows (open `webstencils_demo.dproj`) and on Linux via Docker
PAServer (see `samples/webstencils-demo/README.md` for the full setup guide,
including the `libsqlite3-dev` requirement for FireDAC SQLite on Linux).

## Live HTTP gate

`tests/run-http-gate.sh` is a bash script that launches the compiled sample and curls it with twenty probes:

1. `@LayoutPage` resolves through the engine's `OnFile` handler
2. `@AddVar` + RTTI property interpolation
3. HTML-entity escape of `@variable` output
4. `@LoginRequired` raises when `UserLoggedIn=False`
5. `@LoginRequired(role)` raises on role mismatch
6. `@LoginRequired(role)` passes on role match
7. `ResolveViewFile` refuses a `../`-style traversal
8. `OnProcessorConfigure` hook fires per request
9. HTML-entity escape across five output contexts (HTML text, attribute, URL, `<script>`, `<style>`)
10. 50 concurrent requests (race-crash smoke)
11. 500 serial requests with working-set memory profile (leak check)
12. `@ExtraHeader`/`@RenderHeader` and `@AddPage`/`@RenderPages` layout composition
13. Custom helpers (`upper`, `lower`, `toJson`, `defined`) via `Horse.WebStencils.Helpers`
14. `OnValue` RTTI type dispatch — `TWebStencilsRenderContext.DoOnValue` resolves `@obj.prop` via `System.Rtti`; `TValueToString` handles Integer, TDate, TDateTime, Boolean, strings, and enumerations
15. `ABeforeRender` per-call hook — trailing optional param on `Render`/`Content`; fires after the class-level `OnProcessorConfigure` and immediately before `LProcessor.Content`; route-local AddVar bindings without touching global state
16. `AddLookupVar` wrapper over Delphi 13's new `TWebStencilsLookupFunc` — lookup-function-backed variables that bypass `OnValue` entirely for `@name.prop` reads. **Delphi 13 Florence only** (the backing 4-arg `TWebStencilsProcessor.AddVar` overload does not exist on 12.2); probe SKIPs cleanly on D12.2.
17. `AddWhitelistClass` wrapper over Delphi 13's class-level `TWebStencilsProcessor.Whitelist` — member allow/block list enforced during RTTI resolution; filters out properties absent from the allow-list. **Delphi 13 Florence only** (the backing class property does not exist on 12.2); probe SKIPs cleanly on D12.2.
18. `AddInitVar` wrapper over Delphi 12.2+ `TWebStencilsProcessor.AddInitFunc` — lazy variable registration; the init function only fires on the first template read. Works on both compilers.
19. Concurrent output-integrity stress — 500 requests at P=50 to `/person/stressN` routes; each response body verified to contain the correct per-request email. Proves no cross-request engine contamination under sustained parallel load.
20. `AddModule` reflective `[WebStencilsVar]` registration — `/module-demo` route calls `THorseWebStencilsView.AddModule(AProcessor, LBundle)`; member-name path (`Author: TPerson` bare attr → sentinel `MODULE_PERSON_a9f3`) and renamed-var path (`Data: TStats` with `[WebStencilsVar('stats')]` → sentinel `stats-count-7`). Works on both D12.2 and D13.

Run from a WSL shell against the Windows-built `basic_webstencils.exe`; the script uses `curl.exe` so it works regardless of WSL2 networking mode.

## Status

| Check | Result |
|---|---|
| Compiles on Delphi 12.2 Win32 | ✅ Verified |
| Compiles on Delphi 13 Florence Win32 | ✅ Verified |
| 20-probe live HTTP gate (12.2 Win32) | ✅ 18 PASS + 2 SKIP (2026-12-30) — probes 16 and 17 are D13-only |
| 20-probe live HTTP gate (13 Florence Win32) | ✅ 20/20 PASS (2026-12-30) — probe 20 AddModule [WebStencilsVar] |
| In-process unit tests (13 cases, DUnitX) | ✅ 13/13 PASS D12.2 Win32 + D13 Win32 (2026-12-30) |
| Thread safety under sustained concurrent load | ✅ Probe 19: 500 concurrent requests, P=50, all correct per-request output (2026-12-30) |

## Roadmap

Items planned but not yet implemented. Items already shipped in v0.2.1 /
v0.2.2 (BeforeRender, AddLookupVar, AddWhitelistClass) are documented in
[CHANGELOG.md](CHANGELOG.md).

### Auth and session

- **`@query` variables on Delphi 13 Florence** — `@query.param` template variables
  are unavailable when `WebRequest` is not assigned (which is required on Delphi 13
  to prevent the engine from overriding `UserLoggedIn`). Enabling `@query` support on
  Delphi 13 requires integrating `ProcessorRequest`, the new Delphi 13 HTTP pipeline
  object introduced in `Web.Stencils`.

- **Session middleware integration** — auth state is currently passed explicitly via
  `AUserLoggedIn`/`AUserRoles` parameters on every `Render`/`Content` call. A thin
  adapter that reads from a Horse-compatible session store (e.g. horse-jwt or a custom
  session middleware) and populates these values automatically would remove the
  per-call boilerplate for apps that have a session layer.

### Type resolution

- **Built-in `OnValue` with rich type dispatch** — WebStencils' native
  `TValue.ToString(FormatSettings)` handles primitives, strings, `TDate` /
  `TDateTime` and `tkEnumeration` cleanly, but emits
  `(ClassName @ hex)` for arbitrary objects and the record type name for
  records. A richer dispatcher would recognise `TField.AsString` for
  dataset columns, `TJsonBaseObject.ToJSON` for JSON documents,
  `Nullable<T>` variants (each guarded with `.HasValue`), ISO8601 date
  formatting, and raise `EWebStencilsException` on unsupported kinds
  rather than emitting a confusing default. **Known architectural blocker**:
  WebStencils' native resolver bypasses `OnValue` for every name registered
  via `AddVar`, so this cannot ship without a parallel registration path
  that forces the OnValue route. See the delphi-webstencils skill §14 and
  the `feedback-webstencils-native-resolution-bypasses-onvalue` memory for
  the full analysis.

- **`ValueOf` helper** — a template-callable wrapper that unwraps a
  `Nullable<T>` (or similar sentinel-bearing record) to its underlying
  string value, registered via `TBindingMethodsFactory.RegisterMethod` the
  same way the existing five helpers in `Horse.WebStencils.Helpers` are.
  Complements `defined`: `@if(defined(x)) { @(ValueOf(x)) }`. Depends on
  the rich-OnValue item above since it would delegate to the same
  type-switch.

### Delphi 13 whitelist — additional overloads

- **`PTypeInfo` and `TObject` whitelist Configure overloads** — `AddWhitelistClass`
  wraps only the `TClass` overload of `IWhitelist.Configure`. The `PTypeInfo` and
  `TObject` overloads remain reachable via `TWebStencilsProcessor.Whitelist.Configure(...)`
  directly. Thin wrappers (e.g. `AddWhitelistType(PTypeInfo, ...)` and
  `AddWhitelistObject(TObject, ...)`) would complete the surface.
  Guard with `{$IF CompilerVersion >= 37.0}`.

### Variable registration

These Web.Stencils APIs exist on Delphi 12.2+ but have no horse-webstencils
wrapper. Users can reach them via the `ABeforeRender` closure
(`AProcessor.AddInitFunc(...)` etc.), so these are convenience exposures,
not capability additions.

- **`AddInitFunc(AName, AInitFunc, AOwned)`** — lazy variable registration.
  The init function is called the first time the template references
  `@name.<anything>`. Useful when building the view-model object is expensive
  and not every view needs it. A horse-webstencils wrapper
  (e.g. `THorseWebStencilsView.AddInitVar(AProcessor, AName, AInitFunc)` on
  the ABeforeRender hook) would mirror the `AddLookupVar` shape.
  Delphi 13 Florence adds a 4-arg overload with a lookup func
  (guard that variant with `{$IF CompilerVersion >= 37.0}`).

- **`AddModule(AModule)` + `[WebStencilsVar]` attribute** — reflects over
  `AModule`'s public/published members and registers every one marked with
  the `[WebStencilsVar]` attribute. The processor calls this automatically
  for its `Owner` when `Engine` is `nil`. Horse-webstencils creates per-request
  processors with `nil` owner, so attribute-driven registration is unused today.
  A wrapper would let callers group related view-model fields on one class and
  register them en masse with one call.

- **`HasVar(AName: string): Boolean`** — introspection: is a name registered on
  the processor or its linked engine. Trivial to expose as
  `THorseWebStencilsView.HasVar(AProcessor, AName)`; useful for middleware that
  wants to conditionally bind only if the name is free.

### Error handling

- **`OnError` event** — fires for every non-fatal processing error (unresolved
  `@variable`, unhandled directive argument, etc.). Horse-webstencils installs
  no handler, so these errors are silently included in the rendered output
  (WebStencils emits the literal `name.prop` text and moves on). A horse-level
  hook could collect them into a per-request list and expose via
  `Res.Headers['X-WebStencils-Errors']` or raise if any occurred, matching
  stricter CSP/audit requirements. Separate concern from the
  `EWebStencilsException` fatal-error path we already wrap.

### Internationalization

- **`OnLanguage` event + `LanguageId: Integer` property** — WebStencils' i18n
  lookup. The processor fires `OnLanguage(ALangId, AName, var AValue)` for
  text keys under the current `LanguageId`; engines can register multiple
  `TFormatSettings` instances for locale-sensitive number/date formatting.
  Horse-webstencils neither wires `OnLanguage` nor exposes `LanguageId`.
  A wrapper would accept a `LanguageId` on `Render` or an `OnLanguage` class
  hook, enabling `Accept-Language`-driven template resource lookup.

### Configuration knobs

- **`DataVarDuplicates`** — `ddIgnore` (default) / `ddReplace` / `ddError`,
  controlling what happens when `AddVar` is called with a name already
  registered. Not exposed today — callers get `ddIgnore` silently.
  A horse-webstencils class property (`THorseWebStencilsView.DuplicateBehavior`)
  applied to every per-request processor would make the choice explicit,
  which matters when `OnProcessorConfigure` + `ABeforeRender` both try to
  register the same name.

- **Per-processor `DefaultFileExt` override** — the class-level
  `THorseWebStencilsView.DefaultExtension` is applied globally via the engine.
  Advanced callers might want a different extension (e.g. `.htm` vs `.html`)
  for specific routes; today they would have to toggle the global class
  property before `Render` and restore after. A per-call `ADefaultExtension`
  parameter, or an `ABeforeRender`-scoped override, would be cleaner.

### Routing

- **`PathTemplate` for `@page.foo` URL-segment variables** —
  `TWebStencilsProcessor.PathTemplate` (see §3a of the `delphi-webstencils`
  skill) parses the request path against a shape like
  `/users/{id}/posts/{slug}` and exposes `@page.id` / `@page.slug` inside
  the template. horse-webstencils never sets `PathTemplate` because Horse
  already routes by `:param` segments visible to the handler. Low priority
  — only useful for apps that want URL-segment variables visible inside
  template expressions in addition to the handler signature.

### Directives

- **`@Scaffolding` directive** — exists in the WebStencils source (`@Scaffolding
  ClassName.Member`) but is not exercised by the sample or the live HTTP gate.
  Requires an `OnScaffolding` event handler or the default scaffolding implementation;
  not yet runtime-validated.

### Engine architecture (longer term)

- **`IViewEngine` interface abstraction** — today `THorseWebStencilsView`
  is tightly bound to `TWebStencilsProcessor`. An `IViewEngine` interface
  with a `Render(AContext, AViewName, AViewData): string` method would
  allow swapping in a different engine (Razor-style, Mustache, raw JSON
  response) without changing route handler code. Deferred — adds
  abstraction cost only justified when a second engine is actually needed.

## License

MIT — see [LICENSE](LICENSE).
