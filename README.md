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

  // Template with auth state — explicit form (any session source):
  THorse.Get('/admin',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(
        Res, 'admin', nil, Req,
        {AUserLoggedIn=}SessionIsLoggedIn,
        {AUserRoles=}   SessionRoles);
    end);

  // Template with auth state — automatic form (horse-session middleware):
  // uses Horse.WebStencils.Session;
  THorse.Use(HorseSession);
  THorse.Get('/dashboard',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsSessionView.Render(Res, 'dashboard', nil, Req);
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
  const AUserRoles:    string                       = '';
  const ABeforeRender: THorseWebStencilsConfigureProc = nil): string;
```

Renders the named view and returns the HTML as a string. Every failure is an `EHorseException`; check `E.Status`:

| Status | Cause |
|---|---|
| 401 | `@LoginRequired` and the user is not logged in |
| 403 | `@LoginRequired(role)` and the logged-in user lacks the role (401 before v0.3.4) |
| 500 | template or include not found, path escapes `ViewPath`, or a WebStencils template error |

`AUserLoggedIn` and `AUserRoles` populate the processor's `UserLoggedIn` and `UserRoles` properties, which the `@LoginRequired` and `@LoginRequired(role)` directives consult.

### `THorseWebStencilsView.Render`

```pascal
class procedure Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject> = nil;
  const ARequest:      THorseRequest                = nil;
  const AUserLoggedIn: Boolean                      = False;
  const AUserRoles:    string                       = '';
  const ABeforeRender: THorseWebStencilsConfigureProc = nil);
```

Calls `Content` and sends the result as `text/html; charset=utf-8`.

On a 401 or 403 it first tries to render `UnauthorizedViewName` with that status. If that template does not exist, the `EHorseException` propagates and Horse sends its JSON error body.

### Other `THorseWebStencilsView` members

| Member | Purpose |
|---|---|
| `UnauthorizedViewName` | Template sent with a 401 or 403. Default `'unauthorized'`; set to `''` to disable |
| `OnProcessorError` | Handler for non-fatal template errors such as an unresolved `@variable`. Must be an object method, not an anonymous method |
| `DuplicateBehavior` | What a second `AddVar` with the same name does: `ddIgnore` (default), `ddReplace` or `ddError` |
| `HasVar` | Whether a name is already registered on a processor |
| `AddInitVar` | Registers an object that is only created when the template first reads it |
| `AddModule` | Registers every member marked `[WebStencilsVar]` |
| `AddLookupVar` | Resolves `@name.prop` through a function (Delphi 13) |
| `AddWhitelistClass`, `AddWhitelistType`, `AddWhitelistObject` | Limits which members templates can read; call once at startup (Delphi 13) |

`HasVar`, `AddInitVar`, `AddModule` and `AddLookupVar` take the processor, so call them from `ABeforeRender` or `OnProcessorConfigure`.

### `THorseWebStencilsSessionView` — horse-session adapter

Companion unit `Horse.WebStencils.Session` (v0.3.0). Reads auth state from
horse-session's `TPrincipal` automatically so routes don't pass `AUserLoggedIn`/`AUserRoles` explicitly.

```pascal
uses
  Horse.Session,              // horse-session middleware
  Horse.WebStencils.Session;  // companion unit

// At startup:
THorse.Use(HorseSession);

// In a route:
THorseWebStencilsSessionView.Render(Res, 'dashboard', nil, Req);
```

If `PrincipalOf(Req)` returns `nil` or the principal is not authenticated, the render proceeds with `UserLoggedIn=False` and `UserRoles=''` — the same behaviour as the explicit form for anonymous requests.

**Peer dependency**: this unit needs horse-session `>= 0.1.0-alpha.4`. It is deliberately not in `boss.json`, because horse-session brings in the CrossSocket provider and most users of this package don't need either. Install it yourself if you use this unit:

```
boss install github.com/freitasjca/horse-session
```

### View data ownership

Objects in `AViewData` are bound with `AddVar(..., Owned=False)`. The processor does **not** free them. Free the dictionary and any objects you created after `Render` returns.

### Path traversal

`Content` resolves `AViewName` against `ViewPath` and refuses any resolved path that escapes it (via `..` segments or an absolute path outside `ViewPath`). The refusal is an `EHorseException` with status 500 and the message `WebStencils view path escapes ViewPath: <input>`. The same check applies to `@Import`, `@LayoutPage` and `@AddPage`, with the message `WebStencils include path escapes ViewPath: <input>`.

> **Fixed in v0.3.4.** Earlier versions did not enforce this for includes: an escaping name was handed to WebStencils' own loader, which opened it. Upgrade if any template takes an include name from a variable, as in `@Import @(query.page)`.

Even with the check, avoid include names that come from request data: a visitor could still pick any file under `ViewPath`. If you assign your own `OnFile` handler, containment is yours to enforce; always set `AHandled := True` or raise.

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

`@LoginRequired` fails when `UserLoggedIn=False`. `@LoginRequired(rolename)` also fails when the role is not in `UserRoles` (comma-separated). Both surface as an `EHorseException` with status 401 (not logged in) or 403 (wrong role), on Delphi 12.2 and 13 alike. You don't need to catch the WebStencils exception classes.

`Render` handles these for you by sending the `UnauthorizedViewName` template. To redirect to a login page instead, call `Content` so that template is not sent first:

```pascal
uses
  Horse.Commons,     // THTTPStatus
  Horse.Exception;   // EHorseException

var
  LHtml: string;
begin
  try
    LHtml := THorseWebStencilsView.Content(
      'admin', LViewData, Req,
      {AUserLoggedIn=}SessionIsLoggedIn,
      {AUserRoles=}   SessionRoles);
  except
    on E: EHorseException do
    begin
      if E.Status <> THTTPStatus.Unauthorized then
        raise;                       // 403, 500: not a login problem
      Res.RedirectTo('/login');
      Exit;
    end;
  end;
  Res.ContentType('text/html; charset=utf-8').Send(LHtml);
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

`tests/run-http-gate.sh` is a bash script that launches the compiled sample and curls it with 26 probes:

1. `@LayoutPage` resolves through the engine's `OnFile` handler
2. `@AddVar` + RTTI property interpolation
3. HTML-entity escape of `@variable` output
4. `@LoginRequired` answers 401 when `UserLoggedIn=False`
5. `@LoginRequired(role)` answers 403 on role mismatch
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
21. `@query.*` variables via `ProcessorRequest` — `/query-demo?search=hello&page=2`; body must contain `search-hello` and `page-2`. Delphi 13 Florence only (probe SKIPs cleanly on D12.2, which uses `WebRequest.QueryFields` automatically).
22. `THorseWebStencilsSessionView` reads the horse-session principal
23. `OnProcessorError` fires for an unresolved `@variable`
24. `HasVar` before and after `AddVar`
25. `DuplicateBehavior = ddReplace` lets the second `AddVar` win
26. `@Import` renders a file inside `ViewPath` and refuses one outside it

Run from a WSL shell against the Windows-built `basic_webstencils.exe`; the script uses `curl.exe` so it works regardless of WSL2 networking mode.

## Status

| Check | Result |
|---|---|
| Compiles on Delphi 12.2 Win32 | ✅ Verified |
| Compiles on Delphi 13 Florence Win32 | ✅ Verified |
| Live HTTP gate, v0.3.3 (12.2 Win32) | ✅ 22 PASS + 3 SKIP of 25 (2026-12-31) — probes 16, 17, 21 are D13-only |
| Live HTTP gate, v0.3.3 (13 Florence Win32) | ✅ 25/25 PASS (2026-12-31) |
| v0.3.3 as published | ❌ Does not compile (duplicate `System.TypInfo`). The v0.3.3 gate results above came from a build made before the tagged source. Use v0.3.4 |
| Live HTTP gate, v0.3.4 (12.2 Win32) | ✅ 23 PASS + 3 SKIP of 26 (2027-01-02) — probes 16, 17, 21 are D13-only |
| Live HTTP gate, v0.3.4 (13 Florence Win32) | ✅ 26/26 PASS (2027-01-02) |
| In-process unit tests, v0.3.3 (DUnitX) | ✅ 13/13 PASS D12.2 Win32 + D13 Win32 (2026-12-30) |
| In-process unit tests, v0.3.4 (DUnitX) | ✅ 18/18 PASS D12.2 Win32 + D13 Win32 (2027-01-02) |
| Win64 and Linux64 | Neither suite has been run on these targets |
| Thread safety under sustained concurrent load | ✅ Probe 19: 500 concurrent requests, P=50, all correct per-request output (2026-12-30) |

## Roadmap

Items planned but not yet implemented. See [CHANGELOG.md](CHANGELOG.md) for shipped items.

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

### Internationalization

- **`OnLanguage` event + `LanguageId: Integer` property** — WebStencils' i18n
  lookup. The processor fires `OnLanguage(ALangId, AName, var AValue)` for
  text keys under the current `LanguageId`; engines can register multiple
  `TFormatSettings` instances for locale-sensitive number/date formatting.
  Horse-webstencils neither wires `OnLanguage` nor exposes `LanguageId`.
  A wrapper would accept a `LanguageId` on `Render` or an `OnLanguage` class
  hook, enabling `Accept-Language`-driven template resource lookup.

### Configuration knobs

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
