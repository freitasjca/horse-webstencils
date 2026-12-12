# horse-webstencils

Server-side HTML templating for the [Horse](https://github.com/HashLoad/horse) web framework using Delphi WebStencils (`Web.Stencils`).

## Requirements

| Requirement | Detail |
|---|---|
| RAD Studio | Delphi 12.2 Athens or newer. WebStencils first ships in the 12.2 cycle; Delphi 13 Florence has not yet been verified against this package. |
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

`@LoginRequired` raises `EWebStencilsLoginRequired` (a subclass of `EWebStencilsException`) when `UserLoggedIn=False`. `@LoginRequired(rolename)` additionally raises when the role is not present in `UserRoles` (comma-separated). `THorseWebStencilsView.Content` re-raises `EWebStencilsLoginRequired` unchanged so your route handler can redirect:

```pascal
try
  THorseWebStencilsView.Render(
    Res, 'admin', LViewData, Req,
    {AUserLoggedIn=}SessionIsLoggedIn,
    {AUserRoles=}   SessionRoles);
except
  on E: EWebStencilsLoginRequired do
    Res.RedirectTo('/login');
end;
```

The template-level guard is a presentation convenience — enforce authorization in your route handler before rendering.

## Sample

`samples/basic/` contains a runnable Horse application that demonstrates:

- `/about` — static template
- `/person/:name` — template bound to a Delphi object
- `/admin?logged=…&role=…` — `@LoginRequired(admin)` with the auth-state params
- `/view?name=…` — view name taken from the query string (used by the gate's traversal probe)

Open `basic_webstencils.dpr` in Delphi, build, and run. Templates are served from the `views/` folder beside the executable.

## Live HTTP gate

`tests/run-http-gate.sh` is a bash script that launches the compiled sample and curls it with seven probes:

1. `@LayoutPage` resolves through the engine's `OnFile` handler
2. `@AddVar` + RTTI property interpolation
3. HTML-entity escape of `@variable` output
4. `@LoginRequired` raises when `UserLoggedIn=False`
5. `@LoginRequired(role)` raises on role mismatch
6. `@LoginRequired(role)` passes on role match
7. `ResolveViewFile` refuses a `../`-style traversal

Run from a WSL shell against the Windows-built `basic_webstencils.exe`; the script uses `curl.exe` so it works regardless of WSL2 networking mode. All seven probes pass against Delphi 12.2 Win32 (2026-12-12).

## Status

| Check | Result |
|---|---|
| Compiles on Delphi 12.2 Win32 | ✅ Verified |
| Compiles on Delphi 13 Florence | Not yet verified |
| 7-probe live HTTP gate (12.2 Win32) | ✅ 7/7 PASS |
| In-process unit tests | Not yet added |
| Thread safety under concurrent load | Not yet exercised |

## License

MIT — see [LICENSE](LICENSE).
