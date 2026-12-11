# horse-webstencils

Server-side HTML templating for the [Horse](https://github.com/HashLoad/horse) web framework using Delphi WebStencils (`Web.Stencils`).

## Requirements

| Requirement | Detail |
|---|---|
| RAD Studio | 12.2 Athens Update 2 or newer (Delphi 13 Florence also works) |
| Edition | Professional, Enterprise, or Architect — **not Community Edition** |
| Horse | >= 3.3.0 |
| FPC / Lazarus | Not supported (`Web.Stencils` is Delphi-only) |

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
  // Point to your template directory once, before THorse.Listen
  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  // Static template — no data
  THorse.Get('/about',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'about');
    end);

  // Template with data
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

## API

### `THorseWebStencilsView.ViewPath`

Directory that contains your `.html` template files. Set once before `THorse.Listen`. Relative paths resolve from the process working directory; prefer an absolute path built with `ExtractFilePath(ParamStr(0))`.

Default: `'views'`

### `THorseWebStencilsView.DefaultExtension`

File extension added to view names that have none.

Default: `'html'`

### `THorseWebStencilsView.Content`

```pascal
class function Content(
  const AViewName: string;
  const AViewData: TDictionary<string, TObject> = nil;
  const ARequest:  THorseRequest                = nil): string;
```

Renders the named view and returns the HTML as a string. Raises `EHorseException` (HTTP 500) if the template file is not found or if WebStencils reports a template error. Re-raises `EWebStencilsLoginRequired` unchanged so you can redirect to a login page.

### `THorseWebStencilsView.Render`

```pascal
class procedure Render(
  const AResponse: THorseResponse;
  const AViewName: string;
  const AViewData: TDictionary<string, TObject> = nil;
  const ARequest:  THorseRequest                = nil);
```

Calls `Content` and writes the result to `AResponse` with `Content-Type: text/html`. Equivalent to `Res.ContentType('text/html').Send(Content(...))`.

### View data ownership

Objects in `AViewData` are bound with `AddVar(..., owned=False)`. The processor does **not** free them. Free the dictionary and any objects you created after `Render` returns.

### `ARequest` parameter

Passing `Req` enables `@LoginRequired` / `@if(UserInRole(...))` directives in the template. Omit it (pass `nil`) for templates that have no auth-aware constructs.

## Template syntax

WebStencils uses a Razor-like `@` prefix. Key constructs:

| Construct | Syntax |
|---|---|
| Output a variable | `@variable` |
| Object property | `@obj.Name` |
| Expression | `@(expression)` |
| Loop | `@foreach(var x in collection){...}` |
| Conditional | `@if(condition){...}` |
| Layout | `@layoutpage layoutname` (at top of page template) |
| Body slot (in layout) | `@RenderBody` |
| Include partial | `@import partialname` |
| Login guard | `@LoginRequired` |

Output is HTML-escaped by default.

## Template directory structure

```
views/
  layout.html          ← base layout with @RenderBody
  index.html           ← @layoutpage layout
  person.html
  partials/
    nav.html           ← @import partials/nav
```

Set `ViewPath` to the `views/` root. `@import` and `@layoutpage` resolve relative to `PathTemplate`, which is set to `ViewPath` automatically.

## `@LoginRequired`

When a template contains `@LoginRequired` and you did not pass `ARequest` (or the request has no authenticated session), WebStencils raises `EWebStencilsLoginRequired`. Catch it in the route handler to issue a redirect:

```pascal
try
  THorseWebStencilsView.Render(Res, 'dashboard', LViewData, Req);
except
  on E: EWebStencilsLoginRequired do
    Res.RedirectTo('/login');
end;
```

## Sample

`samples/basic/` contains a runnable Horse application that demonstrates:
- A static template (`/about`)
- A template bound to a Delphi object (`/person/:name`)
- Layout inheritance with `@layoutpage`

Open `basic_webstencils.dpr` in Delphi, build, and run. Templates are served from the `views/` folder beside the executable.

## License

MIT — see [LICENSE](LICENSE).
