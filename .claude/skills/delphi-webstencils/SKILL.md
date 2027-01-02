---
name: delphi-webstencils
description: >
  Delphi WebStencils (Web.Stencils, RAD Studio 12.2+) traps and patterns for
  standalone use — TWebStencilsProcessor lifecycle, AddVar ownership,
  WebRequest requirement, template syntax (@foreach/@layoutpage/@import),
  threading safety, EWebStencilsException/EWebStencilsLoginRequired handling,
  security (XSS escaping, path traversal), and integration with Horse.
  Use BEFORE writing any unit that references Web.Stencils.
user-invocable: true
allowed-tools:
  - Read
  - Grep
---

# delphi-webstencils skill

WebStencils is Embarcadero's server-side template engine (`Web.Stencils`).
Key class for standalone use: `TWebStencilsProcessor`.

---

## 1  Availability traps — check these first

| Fact | Detail |
|---|---|
| **Minimum version** | RAD Studio 12.2 Athens Update 2 (Delphi 13 Florence also works). **Not 12.0 or 12.1.** |
| **Editions** | Professional, Enterprise, Architect. **Not Community Edition.** |
| **FPC / Lazarus** | **Never.** `Web.Stencils` is closed-source, Delphi-only. |
| **Guard define** | DMVCF uses `{$DEFINE WEBSTENCILS}` gated on `RTLVersion >= 37` (12.2). A standalone package just lets a missing `Web.Stencils` unit cause a compile error — the right signal for "you don't have it". |

---

## 2  Instantiation and lifecycle

`TWebStencilsProcessor` descends from `TCustomContentProducer`, so it is a
`TComponent` subclass and can be either owned or standalone:

```pascal
uses Web.Stencils;

var
  LProcessor: TWebStencilsProcessor;
begin
  LProcessor := TWebStencilsProcessor.Create(nil);  // nil owner — no WebModule needed
  try
    // ... configure, then call Content
  finally
    LProcessor.Free;
  end;
end;
```

**Rule:** One processor per request. Never share a processor across threads or requests. `Content` is not thread-safe on the same instance.

---

## 2a  `TWebStencilsEngine` — shared-config component (often skipped, often wanted)

A `TWebStencilsEngine` is a component that holds **shared configuration for
multiple processors**: `DataVars`, `OnValue`, `OnFile`, `OnError`,
`RootDirectory`, `DefaultFileExt`, path-template routing. Each processor can
link to one via its published `Engine` property.

**When a processor's event handler is unset, the processor falls through to
the engine's handler.** Same for shared data variables — processor and engine
`DataVars` are both consulted. This lets you register per-process helpers
and global view-model objects once, and still create per-request processors
that inherit them.

```pascal
// Once at process start:
gEngine := TWebStencilsEngine.Create(nil);
gEngine.RootDirectory := FViewPath;   // base dir for template file lookup
gEngine.OnValue       := GlobalOnValue;
gEngine.AddVar('site', gSiteInfo, {Owned=}False);

// Per request:
LProcessor := TWebStencilsProcessor.Create(nil);
try
  LProcessor.Engine        := gEngine;
  LProcessor.InputFileName := LViewFile;
  Result := LProcessor.Content;
finally
  LProcessor.Free;
end;
```

**horse-webstencils today (v0.2.7+):** `THorseWebStencilsView` creates a
**per-request `TWebStencilsEngine`** local to each `Content()` call. The engine
is created, assigned `RootDirectory` and `DefaultFileExt` from the read-only
class vars, and freed in the same `finally` block as the processor. The old
class-var `FEngine` was removed in v0.2.7 to eliminate a data race on
`FEngine.FFreeNotifies` (a `TList` modified by `FreeNotification` /
`RemoveFreeNotification` from arbitrary concurrent threads under sustained load).
The per-request engine has negligible overhead — it is a lightweight config holder.
`@AddPage` / `@RenderPages` / `@ExtraHeader` / `@RenderHeader` still resolve
fragment files correctly because the per-request engine's `RootDirectory` is set
before any processing (those directives bypass the processor's `OnFile` and read
through `Engine.RootDirectory` directly). **Thread-safety validated by probe 19
(2026-12-30): 500 concurrent requests at P=50, all correct per-request output.**

**⚠️ Shared-engine pattern is a data race.** If you write your own WebStencils
integration and choose to share one `TWebStencilsEngine` across requests, guard
all access with a lock. `LProcessor.Engine := gEngine` calls
`gEngine.FreeNotification(LProcessor)` on the calling thread; `LProcessor.Free`
calls `gEngine.RemoveFreeNotification(LProcessor)` — both modify
`gEngine.FFreeNotifies` (a plain `TList`) from arbitrary concurrent threads.
The per-request engine pattern is safer and costs nothing measurable.

---

## 3  Content inputs and template-file resolution

The processor has **four** ways to receive template text — pick one:

| Property / method | Input kind | Notes |
|---|---|---|
| `InputFileName: string` (published) | File path | Full resolved path to the template file. Relative paths resolve against the process working directory — always pass an absolute path |
| `InputLines: TStrings` (published) | In-memory text | Used when `InputFileName` is empty |
| `ContentFromStream(AStream: TStream): string` | Stream | Alternative entry point — overrides `InputFileName`/`InputLines` for this call |
| `ContentFromString(const AString: string): string` | String literal | Alternative entry point — same behaviour |
| `ContentFromFile(const AFileName: string): string` | File path | Alternative entry point — overrides `InputFileName` |

**Template file resolution for `@Import` / `@LayoutPage`:**

This is **NOT** controlled by a processor property called `PathTemplate` — that
name is a different feature (§3a). File lookup for included/layout templates
goes through, in order:

1. The processor's `OnFile` event if `AHandled := True` (§7). You own the path.
2. Otherwise the engine's `OnFile` event if linked.
3. Otherwise the processor's internal file loader, which uses
   `Engine.RootDirectory` as the base (or the process cwd if no engine).

So to control the template search root **without** installing `OnFile`, assign
a `TWebStencilsEngine` and set its `RootDirectory`. If you stay engine-less,
install `OnFile` and compute the full path yourself (see §7).

```pascal
LViewFile := TPath.Combine(FViewPath, AViewName);
if TPath.GetExtension(LViewFile) = '' then
  LViewFile := TPath.ChangeExtension(LViewFile, 'html');
if not TFile.Exists(LViewFile) then
  raise EFileNotFoundException.CreateFmt('View not found: %s', [LViewFile]);
LProcessor.InputFileName := LViewFile;
// Do NOT set PathTemplate here — see §3a. Install OnFile (§7) or wire an Engine
// with RootDirectory = FViewPath if you need @Import/@LayoutPage to resolve.
```

**Security:** never derive `InputFileName` from an untrusted URL segment without
stripping traversal sequences (`..`, absolute paths). Validate that the resolved
path is under `FViewPath` before assigning.

### Other published properties worth knowing about

| Property | Default | Purpose |
|---|---|---|
| `DefaultFileExt: string` | `.html` | Extension auto-appended when `@Import`/`@LayoutPage` names have none |
| `DataVarDuplicates: TWebStencilsDataVarDuplicates` | `ddIgnore` | Behaviour for duplicate `AddVar` names: `ddIgnore` / `ddReplace` / `ddError` |
| `LanguageId: Integer` | `0` | Picks a `TFormatSettings` registered on the engine (for `OnLanguage` lookups and locale-sensitive formatting) |

---

## 3a  `PathTemplate` is NOT a template search root — correction

The processor has a published property literally named `PathTemplate: string`.
**Do not use it as a template directory setting.** Its real purpose:

> "Path template used to parse the **request path** and extract variables. A
> template is a request path starting with `/` and may include `{name}` as a
> variable marker. For example `/mysite/{filename}/{arg1}`. The variables are
> accessible using `@page.<variable name>`."

So `PathTemplate` is for **request-path routing** when the processor is used
as a post-processor behind a file dispatcher — it maps URL segments into
`@page.foo` variables. It has nothing to do with locating `@Import` /
`@LayoutPage` files.

An earlier version of this skill (pre-2026-12-11 audit) conflated `PathTemplate`
with the template search root. That was **wrong**; §3 is now correct.

---

## 4  Binding variables

```pascal
// Objects (RTTI property access in templates):
LProcessor.AddVar('user',    LUserObject,    {Owned=}False);
LProcessor.AddVar('orders',  LOrderList,     False);
```

### ⚠️ Default-ownership trap

The signature is:

```pascal
procedure AddVar(const AName: string; AObject: TObject; AOwned: Boolean = True);
```

**The default is `AOwned = True`.** A bare `AddVar('x', obj)` without the
third argument means the processor **takes ownership and frees `obj`** on
processor destruction. If you then free it yourself — double free, AV. If
you share one `TPerson` across two processors with the default — double free
again (both processors own it).

**Rule:** always pass the third argument explicitly for objects you own. Use
`False` for everything bound from a caller-owned view model:

```pascal
LProcessor.AddVar('user', LUserObject, False);   // caller frees
LProcessor.AddVar('tmp',  LSomeTemp,   True);    // processor frees in its own .Free
```

horse-webstencils' `THorseWebStencilsView.Content` already passes `False`
(see `Horse.WebStencils.pas` `AddVar(LPair.Key, LPair.Value, False)`), so the
view-data dictionary stays caller-owned. Keep that contract when extending.

### Alternative variable-registration APIs

The processor also exposes:

| API | Purpose |
|---|---|
| `AddInitFunc(const AName: string; const AInitFunc: TWebStencilsInitFunc; AOwned: Boolean = True)` | Lazy registration — the init function is called the first time the template references `@Name.<anything>`. Useful when building the object is expensive and some views don't need it |
| `AddModule(AModule: TObject)` | Reflects over `AModule` and registers every public/published member marked with the `[WebStencilsVar]` attribute. Called automatically for the processor's `Owner` when `Engine` is `nil` |
| `HasVar(const AName: string): Boolean` | True if a name is registered either on the processor or on its linked engine |
| `[WebStencilsVar]` attribute | Declarative registration — on a field/property/method of a module class, optionally with `AName` and `AWebStencilsOwned` |

Same `Owned` rules apply to all of the above.

---

## 5  WebRequest — optional, needed for auth/session features

```pascal
// Optional — enables @LoginRequired, UserRoles
if Assigned(ARequest) then
  LProcessor.WebRequest := ARequest.RawWebRequest;
```

On Horse, `THorseRequest.RawWebRequest` returns a `TWebRequest` subclass regardless of transport:
- **Indy path** → `TIdHTTPAppRequest`
- **CrossSocket path** → `TRawWebRequest` (PATCH-REQ-8)
- **mORMot, ICS, nghttp2** → their respective adapters

All are `TWebRequest` subclasses ✓. Set `WebRequest` BEFORE `UserLoggedIn`/`UserRoles`.

```pascal
// If you manage your own auth session:
if UserIsLoggedIn then
begin
  LProcessor.UserLoggedIn := True;
  LProcessor.UserRoles := 'admin,editor';  // comma-separated
end;
```

`EWebStencilsLoginRequired` (a subclass of `EWebStencilsException`) is raised
when a template contains `@LoginRequired` and `UserLoggedIn = False`. Catch it
separately to redirect to a login page.

---

## 6  OnValue event — custom property resolution

Fires when WebStencils cannot auto-resolve `ObjectName.PropName` via RTTI.
Use an anonymous method to capture your view data:

```pascal
LProcessor.OnValue :=
  procedure(Sender: TObject; const AObjectName, APropName: string;
            var AReplaceText: string; var AHandled: Boolean)
  var
    LObj: TObject;
  begin
    if Assigned(AViewData) and AViewData.TryGetValue(AObjectName, LObj) then
    begin
      // custom resolution here
      AReplaceText := LObj.SomeProperty;
      AHandled := True;
    end
    else
      AHandled := False;  // let WebStencils try its own RTTI
  end;
```

**Delphi 12.2+ required** — anonymous methods capturing `const` params (E2555)
are safe here because 12.2+ is the minimum version for `Web.Stencils`.

---

## 7  OnFile event — virtual file loading

Fires for each `@import filename` and `@layoutpage filename`.
Use it to implement virtual paths or in-memory templates:

```pascal
LProcessor.OnFile :=
  procedure(Sender: TObject; const AFilename: string;
            var AText: string; var AHandled: Boolean)
  var
    LFullPath: string;
  begin
    if TPath.IsRelativePath(AFilename) then
    begin
      LFullPath := TPath.Combine(FViewPath,
                     TPath.ChangeExtension(AFilename, FDefaultExtension));
      AText    := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
      AHandled := True;
    end
    else
      AHandled := False;
  end;
```

**⚠️ `AHandled = False` is not a refusal.** WebStencils then runs
`DoFile(QualifyFileName(name))`, which joins the name to `Engine.RootDirectory`
and opens it with no containment check. A handler that spots `../` and just
exits has blocked nothing. Raise instead. Include names can be dynamic
(`@Import @(query.page)`) on both 12.2 (`ParseFileName`) and 13 (`ParseValue`),
so this is reachable from request data. `@Import`, `@LayoutPage` and `@AddPage`
all call `OnFile` first. SOURCE-VALIDATED on both versions 2027-01-02;
horse-webstencils 0.3.4 makes `DoOnFile` raise. RUNTIME-VALIDATED 2027-01-02:
DUnitX `TestInclude_*` fail on the 0.3.3 source (12.2: the outside file came
back) and pass on 0.3.4 (12.2 and 13). Gate probe 26 passes on both.

On 12.2 a *literal* include name cannot start with `..` (the tokenizer stops
early), so test traversal through a variable.

---

## 8  Calling Content and handling errors

**Exception class change — Delphi 13 Florence (CompilerVersion >= 37.0):**

| Version | Not logged in | Wrong role | Source unit |
|---|---|---|---|
| Delphi 12.2 (CV 36.x) | `EWebStencilsLoginRequired` | `EWebStencilsLoginRequired` | `Web.Stencils` |
| Delphi 13+ (CV >= 37.0) | `EWebNotAuthenticated` | `EWebNotAuthorized` | `Web.HTTPApp` |

Both Delphi 13 classes inherit from `EWebSecurity` → `EWebBrokerException`. Catch
`EWebSecurity` to handle both in one handler on 13+. Add `Web.HTTPApp` to the
`interface` uses clause for Delphi 13 builds.

```pascal
{$IF CompilerVersion >= 37.0}
uses Web.HTTPApp;  // EWebSecurity, EWebNotAuthenticated, EWebNotAuthorized
{$IFEND}

try
  Result := LProcessor.Content;
except
  // horse-webstencils 0.3.4 maps these to EHorseException: 401 not logged in,
  // 403 wrong role (on 12.2, told apart by LProcessor.UserLoggedIn).
  {$IF CompilerVersion >= 37.0}
  on E: EWebSecurity do   // Delphi 13+: EWebNotAuthenticated or EWebNotAuthorized
    raise;
  {$ELSE}
  on E: EWebStencilsLoginRequired do
    raise;
  {$IFEND}
  on E: EWebStencilsException do
    raise EHorseException.New
      .Error(Format('Template error in view "%s": %s', [AViewName, E.Message]))
      .Status(THTTPStatus.InternalServerError);
end;
```

**Delphi 13 auth override trap** — `TWebStencilsProcessor.Content()` in Delphi 13 resets `UserLoggedIn` from `WebRequest.AuthUserName`/session when `WebRequest != nil` and no session user exists (source L2776–2783). A plain GET with no HTTP Basic Auth header → `AuthUserName` is empty → `UserLoggedIn` forced `False`, overriding the caller's `True`. `Horse.WebStencils` works around this by skipping the `WebRequest` assignment on `{$IF CompilerVersion >= 37.0}` and setting `ProcessorRequest` instead.

**Delphi 13 `ProcessorRequest` required trap** — Once `TWebPostProcessorRequest` is referenced anywhere in the binary (even in an unused code path), D13's WebStencils switches to a "new pipeline mode" that unconditionally dereferences `ProcessorRequest` during `Content()`. If `ProcessorRequest` is `nil`, this is an access violation that bypasses the route handler's `try/except`, propagates to CrossSocket, and returns `Internal Application Error` (HTTP 500). **Fix**: always create `TWebPostProcessorRequest` on D13+, even for routes that have no `ARequest` (empty `Vars`, no `GetLoggedUserFunc`). Set `ProcessorRequest.Vars` from `ARequest.Query.Dictionary` when a request exists — this enables `@query.param` in templates. Set `GetLoggedUserFunc` only when `AUserLoggedIn=True` to preserve the auth state without a `WebRequest`. RUNTIME-VALIDATED probe 21 (`/query-demo?search=hello&page=2`, D13-only); gate 21/21 PASS (2026-12-31).

**Never swallow** `EWebStencilsException`. Re-raise with the view name so the
developer knows which template failed. In production, log the original
message but send only a generic error to the client.

---

## 9  Template syntax (Razor-like `@` prefix)

Directive dispatch is **case-insensitive** (`SameText`): `@foreach` ==
`@ForEach` == `@FOREACH`. The directive names below are the ones the parser
compares against — use whichever casing you like, but pick one and stick to
it per project.

### Full directive inventory (12.2, verified against `Web.Stencils.pas`)

| Directive | Shape | Purpose |
|---|---|---|
| `@variable` | `@name` | Output the string value of a registered variable |
| `@obj.property` | `@name.sub.sub` | RTTI public/published property traversal |
| `@(expression)` | `@(a + b)` | Bindings-evaluator expression |
| `@@` | literal | Emit a literal `@` character (`DoubleAtSymbol` helper) |
| `@*` | `@* ... *@` (comment) | Parser skips the span — use for template comments |
| `@ForEach` | `@ForEach(var x in coll){...}` (new) or `@ForEach coll{...}` (old, exposes a `loop` var) | Iteration |
| `@if` | `@if cond {...}` / `@if not cond {...}` | Conditional; supports `else` |
| `@else` | `@else {...}` | Else branch (follows `@if` block) |
| `@LayoutPage` | `@LayoutPage layoutfile` | Set this template's layout (file must exist; `@LoginRequired` and `@RenderBody` live in the layout) |
| `@Import` | `@Import partialfile` | Include another template; optional `{aliases}` block to alias variables inside the partial |
| `@RenderBody` | `@RenderBody` | **In a layout**, marks where the child page's body is inserted |
| `@RenderHeader` | `@RenderHeader` | **In a layout**, marks where `@ExtraHeader` content from the child page is inserted |
| `@RenderPages` | `@RenderPages` | **In a layout**, inserts all `@AddPage` content collected from children |
| `@AddPage` | `@AddPage pagefile` | In a child page: append a file to the layout's `@RenderPages` collection |
| `@ExtraHeader` | `@ExtraHeader { ... }` | In a child page: block inserted at the layout's `@RenderHeader` |
| `@Scaffolding` | `@Scaffolding ClassName.Member` | Framework-generated HTML for a given class (via `OnScaffolding` or the default implementation) |
| `@LoginRequired` | `@LoginRequired` or `@LoginRequired(rolename)` | Delphi 12.2: raises `EWebStencilsLoginRequired`. Delphi 13+: raises `EWebNotAuthenticated` (not logged in) or `EWebNotAuthorized` (wrong role) — both from `Web.HTTPApp`, both under `EWebSecurity`. See §8. |
| `@page` | `@page.foo` (reserved) | Variables extracted from `PathTemplate` request-path matching (§3a) |

### User-role check — correction

Earlier versions of this skill listed `@if(UserInRole("admin")){...}` as the
role-check pattern. **There is no `UserInRole` function in `Web.Stencils.pas`.**
The role check is a positional argument of `@LoginRequired`:

```html
@LoginRequired(admin)       ← raises EWebStencilsLoginRequired if not logged in OR not in role
```

Internally this is `HasRole(ARole)` against the comma-separated `UserRoles`
property. There is no built-in syntax for "if role, else other role" — gate
the whole template/partial with `@LoginRequired(role)` and use `@if` for the
non-auth branches.

### HTML escaping — runtime-validated 2026-12-12

**Output `@variable` and `@obj.property` IS HTML-entity-escaped in every
position** on Delphi 12.2 (probes 3 and 9 of `run-http-gate.sh`).

- Probe 3 injected `<script>alert(1)</script>` and observed
  `&lt;script&gt;alert(1)&lt;/script&gt;` in the body (`<` / `>` / `&`
  escape, no raw `<script>`).
- Probe 9 injected `evil"xss` and observed `evil&quot;xss` in **all five**
  output positions tested: HTML text, HTML attribute, URL href, inline
  `<script>`, and inline `<style>`. The `"` character is escaped
  regardless of position.

This **contradicts** an earlier source-grep audit of `Web.Stencils.pas` that
found zero matches for the obvious entity-replacement helpers
(`HtmlEscape`/`HTMLEncode`/`EscapeHtml`/`'<'→'&lt;'`). The escape mechanism
lives in a less-grep-obvious code path (candidate: `System.NetEncoding`,
character-by-character emitter, or a path that uses symbolic constants) —
not re-audited yet. **Behaviour is confirmed in both directions; mechanism
is not.** If you need to *disable* escaping for a specific output, no
built-in opt-out has been identified; reach for a custom helper method
(§15) that returns raw string if you really need it.

### What escaping covers vs what still needs discipline

Browsers do **not** HTML-decode content inside `<script>` or `<style>`
elements. That means `&quot;` written inside `<script>var x = "@value";…`
renders as the literal six characters `&quot;`, and the JS string literal
cannot be closed by the injected content. Same for CSS. So the engine's
uniform HTML-entity escaping *does* prevent quote-break XSS across all five
positions I tested.

What escaping does **not** cover:
- **URL-scheme attacks** — `<a href="@untrusted">` with
  `@untrusted = 'javascript:alert(1)'` ships `href="javascript:alert(1)"`
  unchanged. HTML-escape does nothing against dangerous schemes. Validate
  schemes before binding into `href`.
- **Unquoted insertion** — `<script>var x = @value;</script>` without
  surrounding quotes is still dangerous: a payload like `1;alert(1)` lands
  as raw JS. Always wrap values in a quoted literal.
- **Attribute-name / tag-name positions** — the engine escapes the *value*,
  not the structural position. Don't bind untrusted content as a tag or
  attribute name.

---

## 10  Thread safety

`TWebStencilsProcessor` instances are **not** thread-safe — create one per
request and free it before the request handler returns.

Global state: `TBindingMethodsFactory.RegisterMethod` (from
`System.Bindings.Methods`) writes to a global registry. If you register
custom helper functions, guard with a double-checked lock:

```pascal
var
  gHelperInit: Boolean = False;
  gHelperLock: TObject;  // created in initialization

if not gHelperInit then
begin
  TMonitor.Enter(gHelperLock);
  try
    if not gHelperInit then
    begin
      // register helpers
      gHelperInit := True;
    end;
  finally
    TMonitor.Exit(gHelperLock);
  end;
end;
```

---

## 11  Security checklist

- **Path traversal**: validate that `TPath.Combine(FViewPath, userInput)` resolves inside `FViewPath` before using as `InputFileName`.
- **XSS — default `@variable` output IS HTML-entity-escaped** in every output position (runtime-validated 2026-12-12, probe 9 of `run-http-gate.sh`). The `"` character becomes `&quot;` in HTML text, HTML attribute, URL href, inline `<script>`, and inline `<style>` positions. That prevents **quote-break** attacks across all five contexts — including inside `<script>` and `<style>`, which browsers do not HTML-decode, so `&quot;` in those positions renders as the literal 6-char sequence and the JS/CSS string literal never closes on the injected quote. What's still **your responsibility**:
    - URL schemes — `href="@untrusted"` with `@untrusted="javascript:alert(1)"` passes through unchanged. HTML-escape doesn't block `javascript:` or `data:` schemes. Validate URL schemes before binding into `href`.
    - Unquoted insertion — `<script>var x = @untrusted;</script>` (no surrounding quotes) is still dangerous. Always render untrusted values inside a quoted literal.
    - Attribute names and tag positions — don't bind an untrusted value where it becomes an attribute *name* or a tag *name*. The engine escapes the *value*, not the structural position.
  - No built-in opt-out mechanism has been found; if you ever introduce raw-HTML output, do it via an explicit custom helper (§15) and name it so the risk is visible at the call site.
- **Forms**: validate all POST fields server-side; include CSRF tokens; never trust hidden fields for authorization.
- **Login guard**: `@LoginRequired` is a template-level hint, not a security boundary — enforce access control in the route handler before rendering. The optional role argument (`@LoginRequired(admin)`) checks `UserRoles` for membership but still depends on *you* having correctly set `UserLoggedIn`/`UserRoles` from a verified session.
- **Don't put database infrastructure in templates**: pass a prepared view model, not a live query or connection.

---

## 12  Template directory convention

```
views/
  layouts/
    base.html          ← @RenderBody goes here
  pages/
    home.html          ← @layoutpage layouts/base
    users.html
  partials/
    nav.html           ← @import partials/nav
```

Set `PathTemplate` to the `views/` root so that `@import` and `@layoutpage`
resolve relative paths from there.

---

## 13  Debugging checklist

1. Confirm RAD Studio 12.2+; confirm `Web.Stencils` is in the library path.
2. Print `LViewFile` to the log before assigning `InputFileName` — missing file AV is silent.
3. Verify `PathTemplate` is the directory containing the layouts/partials.
4. Check `@import`/`@layoutpage` names have no extension (processor adds it) OR match what you set in `PathTemplate`.
5. Reduce to literal HTML and add `@` constructs one at a time.
6. `EWebStencilsException.Message` often includes the offending template line.
7. `Browser-valid HTML ≠ valid WebStencils source` — a stray `@` in a URL causes a parse error.

---

## 14  Nullable / record / `TField` rendering — the default engine can't

> **Clean-room boundary.** This section describes the *problem* and the
> `TWebStencilsProcessor.OnValue` **API contract** (which is Embarcadero's,
> not anyone's creative work). The sample code below is an independently
> written minimal sketch. DMVCF solves the same problem with
> `TMVCWebStencilsViewEngine.OnGetValue` + `GetTValueVarAsString`
> (Apache-2.0); do **not** copy DMVCF source into horse-webstencils. If
> horse-webstencils wants this capability, implement it from the Embarcadero
> `OnValue` signature and Delphi RTTI docs — or take a declared dependency
> on DMVCF with the NOTICE/attribution it requires.

`TWebStencilsProcessor` resolves `@obj.prop` via RTTI on *published* properties.
That covers primitive types (string, integer, float, enum) cleanly. It does
**not** handle:

| Type | What happens by default | What you probably wanted |
|---|---|---|
| `Nullable<T>` (record) | Record `.ToString` or compile-time error | Empty string when no value; the inner value otherwise |
| `TField` (dataset column) | Object `.ToString` → `TField(...)` class name | `AField.AsString` |
| `TJsonBaseObject` / `TJsonArray` | `.ToString` → class name | `.ToJSON` serialisation |
| `TDateTime` / `TDate` / `Currency` | Locale-dependent string | A deliberate ISO8601 or fixed format |

**Fix:** install `TWebStencilsProcessor.OnValue` and route the conversion
yourself. The event signature is fixed by `Web.Stencils`:

```pascal
// Embarcadero API contract — the signature is dictated by Web.Stencils,
// not original to anyone. Body below is a trivial placeholder.
LProcessor.OnValue :=
  procedure(Sender: TObject; const AObjectName, APropName: string;
            var AReplaceText: string; var AHandled: Boolean)
  begin
    // 1. Look up AObjectName in your own view-model store.
    // 2. Convert the value to string for the given APropName.
    // 3. Set AReplaceText + AHandled=True on success; AHandled=False
    //    to delegate back to the default RTTI resolver.
    AHandled := False;
  end;
```

Writing the type-switch body is the non-trivial part. It is **your own**
implementation effort — base it on the Delphi RTTI unit documentation
(`System.Rtti`, `System.TypInfo`, `TValue`), the published `TField` /
`TDataSet` API, and whatever JSON/Nullable types your view models expose.
Do not transliterate DMVCF's `GetTValueVarAsString` branch-by-branch; that
produces derivative work.

**horse-webstencils today (corrected 2026-12-18):** `THorseWebStencilsView`
installs `TWebStencilsRenderContext.DoOnValue` on `LProcessor.OnValue` and
has a `TValueToString` dispatcher for primitives/TDate/Boolean. BUT this
hook **never fires for AddVar'd names** — every AViewData entry is
registered via `LProcessor.AddVar`, which routes through WebStencils'
native `GetObjectProperty` (D13 Web.Stencils.pas line 1374). Native path
calls `LProp.GetValue(LObj).ToString(GetFormatSettings^)` and emits the
result directly; OnValue (via `GetOtherValue`, line 1862) is only
consulted when the top-level name is NOT in `DataVars`. So for the typical
use pattern — pass a view-model via `AViewData`, read `@name.prop` in the
template — `TValue.ToString(FormatSettings)` is what produces the output.
This is fine for primitives, `TDate`/`TDateTime`, `Boolean`, enumerations,
and anything else `TValue.ToString` handles natively; it emits
`(ClassName @ hex)` for arbitrary objects and record-type-names for
records, which IS a limitation but not one our hook can fix without
bypassing `AddVar`. A Nullable record passed as a published property of an
AddVar'd object renders via `TValue.ToString` — which for records prints
the record type name, not the value. Workarounds: (a) expose a view-model
class whose published properties are already primitive, or (b) inject the
view-model through a path that bypasses `AddVar` — e.g., don't add it to
`AViewData`, instead register it in a lookup that fires via OnValue (no
built-in support today; would be a future feature requiring a new API).

---

## 15  Custom helper methods — `TBindingMethodsFactory.RegisterMethod`

> **Clean-room boundary.** The `TBindingMethodsFactory.RegisterMethod` +
> `TMethodDescription.Create` + `MakeInvokable` surface is Embarcadero's
> public API in `System.Bindings.Methods` / `System.Bindings.EvalProtocol`
> and is free to use. Which *specific helpers* to ship (names, descriptions,
> internal semantics) is a product decision — DMVCF ships its own curated
> trio, and copying those names + descriptions + bodies into
> horse-webstencils would produce derivative work of Apache-2.0 code
> without the NOTICE/attribution it requires. Pick your own helper set,
> choose your own names, write your own bodies. Read DMVCF for inspiration,
> not for text to paste.

WebStencils evaluates `@(foo(x))` through the `System.Bindings` evaluator.
Registering a helper is a **process-wide, one-off** global init — guard it.

The Embarcadero API shape (minimum viable example — one neutral helper):

```pascal
uses
  System.Bindings.Methods, System.Bindings.EvalProtocol;

// Trivial placeholder: an `upper` helper. Your real helpers will have
// different names, parameter counts and bodies — this just shows the
// RegisterMethod call pattern.
procedure RegisterUpperHelper;
begin
  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      begin
        Result := TValueWrapper.Create(
                    UpperCase(Args[0].GetValue.AsString));
      end),
      'upper',        // name bound in templates
      'upper',        // alias
      '',             // unit
      True,           // IsPublic
      'Uppercase a string',
      nil));
end;
```

Template usage:

```html
<span>@(upper(user.name))</span>
```

**What helpers make sense is a design question for horse-webstencils.**
Candidates a designer might consider (not copying DMVCF — these are
general categories): a pretty-printing helper, a null-unwrapping helper
for your chosen Nullable type, a view-model-membership check, a date
formatter. Decide names, arities and semantics as part of your own
engine design.

**Init discipline — double-checked lock (covered in §10):**

```pascal
if not gHelpersInit then
begin
  TMonitor.Enter(gHelpersLock);
  try
    if not gHelpersInit then
    begin
      RegisterWebStencilsHelpers;
      gHelpersInit := True;
    end;
  finally
    TMonitor.Exit(gHelpersLock);
  end;
end;
```

Call this from your `initialization` block or from the first request that
constructs a processor. Do **not** call it from every request — `RegisterMethod`
writes into a global registry.

**horse-webstencils today:** five helpers are registered in
`Horse.WebStencils.Helpers.pas` — `upper`, `lower`, `trim`, `toJson`,
`defined` — from an `initialization` block (RUNTIME-VALIDATED probe 13,
2026-12-16). `toJson` uses `REST.Json.TJson.ObjectToJsonString`, which
requires `published` properties and applies camelCase (e.g. `Email` →
`"email"`). WebStencils HTML-entity-escapes ALL helper output, so JSON
quotes appear as `&quot;` in the body. The
`OnProcessorConfigure` class-property hook (probe 8) lets app code
`AddVar` extras or set `UserLoggedIn`/`UserRoles` per request.

**Per-call `ABeforeRender` (probe 15, 2026-12-17):**
`THorseWebStencilsView.Content` and `.Render` accept an optional trailing
`ABeforeRender: THorseWebStencilsConfigureProc` — the SAME type as
`OnProcessorConfigure` (deliberate: one anonymous-method type across both
hooks, not two). Firing order inside `Content`:
1. engine attach + `OnFile` + `OnValue` wiring
2. `UserLoggedIn`/`UserRoles` + ViewData `AddVar`s
3. class-level `OnProcessorConfigure` hook
4. per-call `ABeforeRender`
5. `LProcessor.Content`

Route-local wins over app-wide default. Use `ABeforeRender` for bindings
that would be wrong to install globally (route-specific `AddVar`, per-
request processor property tweaks like `LanguageId` from Accept-Language,
temporary `OnError` overrides). Existing call sites stay compatible — the
param defaults to `nil`. Closure captures of route-local objects are safe
because `BeforeRender` fires synchronously inside `Content`, which returns
before the handler's `try/finally` tears the object down.

---

## 16  Official sources and 12.2 → 13 feature matrix

| Resource | Why |
|---|---|
| https://docwiki.embarcadero.com/RADStudio/Florence/en/WebStencils | Primary reference; check the version selector for 12.2 vs 13 |
| https://github.com/Embarcadero/WebStencilsDemos | Authoritative demo (WebBroker + RAD Server). Current main targets RAD 13 |
| https://blogs.embarcadero.com/webstencils-and-htmx-guide-v2-now-updated-for-rad-studio-13/ | HTMX guide v2 — up-to-date patterns |
| https://wsdemo.embarcadero.com/ | Live demo — useful to see rendered output before writing templates |

### Feature availability (audited against the 12.2 source on 2026-12-11)

| Feature | 12.2 | 13 |
|---|---|---|
| `@ForEach`, `@if/@else`, `@Import`, `@LayoutPage`, `@RenderBody` / `@RenderHeader` / `@RenderPages` | yes | yes |
| `@AddPage`, `@ExtraHeader`, `@Scaffolding`, `@*` (comment), `@@` (literal `@`) | yes | yes |
| `TWebStencilsProcessor.OnValue` / `OnFile` / `OnError` / `OnLanguage` / `OnScaffolding` events | yes | yes |
| `TWebStencilsEngine` (shared-config component) + processor fall-through | yes | yes |
| `@LoginRequired` and `@LoginRequired(role)` (requires `UserLoggedIn`/`UserRoles` set from your session) | yes | yes |
| **Dataset property access** (`TWebStencilsDataVarKind` includes `rdikDataset` in 12.2) | **yes** | yes |
| Path-template request-path routing (`PathTemplate` with `{filename}` variables, §3a) | yes | yes |
| `@switch` directive | **no** (not in 12.2 source) | yes (per Embarcadero) |
| Session integration (`TWebStencilsSession` and friends) | **no** | yes |
| Global / extra script variables (processor-wide `AddVar` scope) | limited | expanded |
| Whitelist controls (expose-only-listed members, `TWebStencilsProcessor.Whitelist` class property + `IWhitelist` from `System.Bindings.EvalProtocol`) | **no** (source-verified absent in Studio/23.0/Web.Stencils.pas) | yes (**RUNTIME-VALIDATED** 2026-12-17 via horse-webstencils probe 17) |
| Session authentication/authorisation hooks | **no** | yes |

**Rule:** never assume a feature from the DocWiki exists on 12.2 just because
it's in the current docs — the DocWiki shows Florence (13) by default. Flip
the version selector or verify against a 12.2 install before using `@switch`,
session APIs, or whitelist features. The 12.2 rows above are **source-audit
confirmed** (file `Web.Stencils.pas` shipped with RAD Studio 12.2). The 13-only
rows were initially from Embarcadero release notes; they are now
**RUNTIME-VALIDATED** via horse-webstencils gate probes run against a Delphi 13
Florence Win32 install (CV 37.0): AddLookupVar (probe 16, 2026-12-17),
AddWhitelistClass (probe 17, 2026-12-17), @query.* via ProcessorRequest (probe
21, 2026-12-31). D13 gate: 23/23 PASS (2026-12-31).

---

## 17  `Horse.WebStencils.Session` — horse-session adapter (v0.3.0)

A companion unit (`Horse.WebStencils.Session.pas`) that reads auth state from
horse-session's `TPrincipal` and forwards it automatically to
`THorseWebStencilsView.Render`/`Content`.  Avoids repeating explicit
`AUserLoggedIn`/`AUserRoles` arguments on every render call when
horse-session middleware is running.

### When to use

```
horse-session middleware running?
├── YES → use THorseWebStencilsSessionView  (this unit)
└── NO  → use THorseWebStencilsView directly (explicit AUserLoggedIn/AUserRoles)
```

### API

```pascal
uses
  Horse.WebStencils.Session;    // adds THorseWebStencilsSessionView

// In a route handler that uses horse-session:
THorseWebStencilsSessionView.Render(Res, 'dashboard', nil, Req);

// Or to get the HTML string:
LHtml := THorseWebStencilsSessionView.Content('dashboard', nil, Req);
```

The two methods have the same parameter shape as `THorseWebStencilsView`, but
**without** `AUserLoggedIn` and `AUserRoles` — those are read from the session:

```pascal
class procedure Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>   = nil;
  const ARequest:      THorseRequest                  = nil;
  const ABeforeRender: THorseWebStencilsConfigureProc = nil);

class function Content(
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>   = nil;
  const ARequest:      THorseRequest                  = nil;
  const ABeforeRender: THorseWebStencilsConfigureProc = nil): string;
```

### How auth is extracted

```
PrincipalOf(ARequest)
  → nil                    →  ALoggedIn=False, ARoles=''
  → not IsAuthenticated    →  ALoggedIn=False, ARoles=''
  → IsAuthenticated=True   →  ALoggedIn=True,  ARoles=string.Join(',', Roles)
```

`PrincipalOf` returns `nil` when no horse-session middleware ran (unauthenticated
request, or middleware not installed).  `THorseWebStencilsView` then receives
`AUserLoggedIn=False` and `AUserRoles=''`, which is the same as the explicit
form for the anonymous case — no AV, no silent auth escalation.

### Dependency notes

- Requires **horse-session >= 0.1.0-alpha.4** (unit `Horse.Session.Types`,
  `PrincipalOf` function, `TPrincipal` class).
- **Not** declared in `horse-webstencils/boss.json` as a hard dep — it is an
  explicit peer dep the consumer wires up. `Horse.WebStencils.pas` itself
  gains no dependency.
- The unit is in the same `src/` directory as `Horse.WebStencils.pas`.  Because
  `boss.json` has `"mainsrc": "src/"`, the unit is on the search path
  automatically.  It only compiles into a binary when explicitly `uses`'d.
- **Delphi-only** — the same `{$FATAL}` guard as the main unit applies.

### Full usage example

```pascal
program MyApp;

uses
  Horse,
  Horse.Session,                  // session middleware
  Horse.WebStencils,              // base view
  Horse.WebStencils.Session;      // session adapter

begin
  THorseWebStencilsView.ViewPath := TPath.Combine(
    TPath.GetDirectoryName(ParamStr(0)), 'views');

  THorse.Use(HorseSession);       // horse-session middleware

  THorse.Get('/dashboard',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      // No AUserLoggedIn / AUserRoles — read from session automatically
      THorseWebStencilsSessionView.Render(Res, 'dashboard', nil, Req);
    end);

  THorse.Listen(9000);
end.
```

### Validation status

**RUNTIME-VALIDATED** (probe 22, 2026-12-31) on **Delphi 13 Florence Win32
AND Delphi 12.2 Athens Win32** — `/session-demo` route creates a
`TPrincipal(IsAuthenticated=True, Roles=['admin'])`, calls `SetPrincipal`,
renders with `THorseWebStencilsSessionView.Render`; template guards
`SESSION_AUTH_PASS_b3e7c1` with `@LoginRequired(admin)`; body contains sentinel
on both compilers. D13 gate: 23/23 PASS (2026-12-31). D12.2 gate: 20 PASS + 3
SKIP (2026-12-31).

---

## 18  `OnProcessorError` — class-level non-fatal error handler (v0.3.2)

```pascal
class property OnProcessorError: TWebStencilsErrorEvent
  read  FOnProcessorError
  write FOnProcessorError;
```

`TWebStencilsErrorEvent = procedure(Sender: TObject; const AMessage: string) of object`

Wires a process-wide handler for non-fatal template processing errors —
unresolved `@variable`, unresolved directive argument, etc.  When `nil`
(the default), WebStencils silently inserts the literal unresolved name
into the rendered output.

### Fire path

1. Template evaluates `@nonexistent.prop`
2. `nonexistent` is not in `DataVars` → `GetOtherValue` path
3. Our `DoOnValue` returns `AHandled := False`
4. WebStencils calls `AddError(SWebStencilsDotValNotFound, [APropName, AObjectName])`
5. `AddError` calls `FOnError(Self, AMessage)` on the per-request processor
6. If `FOnError` is nil, falls through to `TWebStencilsEngine.AddError`

Same fire path applies to unresolved directive arguments and other non-fatal
parse errors; the caller sees `AMessage` with the error text.

### Assignment constraint — pitfall §20

`TWebStencilsErrorEvent` is a `procedure … of object` type.  It **cannot**
accept an anonymous method (pitfall §20: E2010 Incompatible types).  Assign
a real instance method:

```pascal
// WRONG — E2010
THorseWebStencilsView.OnProcessorError :=
  procedure(Sender: TObject; const AMessage: string)
  begin
    Log(AMessage);  // anonymous method: does not compile
  end;

// RIGHT — instance method on a persistent object
procedure TMyApp.OnStencilsError(Sender: TObject; const AMessage: string);
begin
  FErrorLog.Add(AMessage);
end;

// At startup:
THorseWebStencilsView.OnProcessorError := FMyApp.OnStencilsError;
```

For anonymous-method style, use `OnProcessorConfigure` and assign directly
to `AProcessor.OnError` from inside the closure — that field accepts a
`TWebStencilsErrorEvent` reference, same constraint applies, but you can
close over a per-request collector there.

### Ordering

`OnProcessorError` is wired to the per-request processor in `Content()` BEFORE
`OnProcessorConfigure` and `ABeforeRender`.  Either hook can override
`LProcessor.OnError` per-request, taking precedence over the class-level handler.

### Thread safety

`OnProcessorError` is a class-level (process-global) `class var`.  Saving and
restoring around a single sequential request is safe; concurrent requests that
write to it simultaneously race.  The gate probe uses save/restore precisely
because it modifies a global hook during the probe.

### Validation status

**RUNTIME-VALIDATED** (probe 23, 2026-12-31) on **Delphi 13 Florence Win32
AND Delphi 12.2 Athens Win32** — `/error-event` route creates a
`TErrorCollector`, saves/sets/restores the class-level hook, renders
`error-event.html` which contains `@nonexistent.prop` (deliberately unresolved).
`WebStencils` fires `AddError → FOnError` via `SWebStencilsDotValNotFound`
(Web.Stencils.pas line 1562). Collector fires, response body contains
`ERROR_EVENT_FIRED_b4f9e2:…`. D13 gate: 23/23 PASS (2026-12-31). D12.2 gate:
20 PASS + 3 SKIP (2026-12-31). Both compilers: probe 23 PASS.

---

## Validation status

Sixteen validation gates passed so far:
1. **Source audit of `Web.Stencils.pas`** (Copyright 1995-2024, from the user's local 12.2 install at `/mnt/c/Program Files (x86)/Embarcadero/Studio/23.0/source/internet/`) on 2026-12-11 — promoted API-fact sections from UNVALIDATED to **SOURCE-VALIDATED**.
2. **First clean compile of horse-webstencils' `Horse.WebStencils.pas` on Delphi 12.2 Win32** on 2026-12-11 — the user's `dcc32` accepted every API-fact claim listed below as valid against their installation. API-fact sections promote to **COMPILE-VALIDATED**.
3. **First green run of `tests/run-http-gate.sh` (probes 1–3) against `basic_webstencils.exe` on Delphi 12.2 Win32** on 2026-12-11 — `@LayoutPage` resolution through our `OnFile`, `@AddVar` + RTTI property interpolation, and `@variable` HTML-entity escaping all confirmed. The escape direction is the OPPOSITE of what the source grep suggested — mechanism not re-audited, but behaviour is fact.
4. **Auth and traversal probes (4–7) green on 2026-12-12** — `@LoginRequired` raise when not logged in (500, guarded content stays hidden), `@LoginRequired(role)` reject on wrong role (500), `@LoginRequired(role)` pass on correct role (200 with guarded content rendered), and `ResolveViewFile` path-traversal containment reject with `?name=../../Windows/win.ini` (500 with "escapes ViewPath" body).
5. **Hook + context-escape + concurrency probes (8–10) green on 2026-12-12** — `OnProcessorConfigure` hook fires per-request and the AddVar'd sentinel reaches the template; `"` is HTML-entity-escaped in **all five** output positions (HTML text, HTML attribute, URL href, inline `<script>`, inline `<style>`); 50 parallel GETs via `xargs -P 20 curl.exe` all return 200 with the server healthy after the burst (race-crash smoke test, not a leak profile).
6. **Layout-composition + custom-helpers probes (12–13) green on Delphi 12.2 Win32, 2026-12-16** — Probe 12: `@ExtraHeader`/`@RenderHeader` injects `<meta name="page-specific">` from the child template into the layout's `<head>` slot; `@AddPage slot_fragment`/`@RenderPages` inserts `data-marker="addpage-content"` from the fragment file. The `TWebStencilsEngine` link to each per-request processor is required for file resolution; `OnFile` alone is not consulted by `@AddPage`. Fragment filenames must match `[a-zA-Z0-9_]+` — hyphens cause the tokenizer to stop at the first `-` character (use underscores). Probe 13: `upper`/`lower`/`toJson`/`defined` helpers all produce expected output via `@(helper(var))`. `TJson.ObjectToJsonString` applies camelCase (`Email`→`email`); output is HTML-entity-escaped (quotes as `&quot;`). `@if defined(x)` does **not** invoke registered helpers — use `@(defined(x))` for inline helper calls.
7. **~~OnValue RTTI type-dispatch probe (14)~~ CORRECTED 2026-12-18** — probe 14 (`/type-dispatch`) passes on both D12.2 and D13 Florence, but **not for the reason originally claimed**. The outputs `count:42`, `2000` (TDate year), `active:True` come from WebStencils' **native** `TWebStencilsProcessor.GetObjectProperty` (D13 line 1374 of `Web.Stencils.pas`), which calls `LProp.GetValue(LObj).ToString(GetFormatSettings^)` for any publicly-visible property on an AddVar'd object. `TValue.ToString(FormatSettings)` handles `tkFloat/TDate` via `DateToStr` and `tkEnumeration/Boolean` as `'True'/'False'` — identical to our `TValueToString` output for those kinds. **The probe's assertions cannot distinguish which path fired, and native fires first for AddVar'd names.** `TWebStencilsRenderContext.DoOnValue` is NOT exercised by any current template because every AViewData entry is AddVar'd, which routes through native resolution — `OnValue` only fires via `GetOtherValue` for names not in `DataVars` (D13 line 1862). DoOnValue remains in the code as a safety net for templates that reference a name not passed through AViewData.
13. **`THorseWebStencilsSessionView.Render` session-auth-flow probe (22) green on BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32, 2026-12-31** — `/session-demo` route creates `TPrincipal.Create('probe-user', '', ['admin'], [], nil, True)`, calls `SetPrincipal(Req, LPrincipal)`, then renders with `THorseWebStencilsSessionView.Render(Res, 'session-demo', nil, Req)`. Template guards `SESSION_AUTH_PASS_b3e7c1` sentinel with `@LoginRequired(admin)`. Probe 22 asserts HTTP 200 AND sentinel present on BOTH compilers. This confirms: `PrincipalOf(Req)` returns the stored `TPrincipal`; `ExtractAuth` reads `IsAuthenticated=True` and `Roles=['admin']`; the joined roles string `'admin'` reaches `THorseWebStencilsView.Render` as `AUserRoles`; `@LoginRequired(admin)` sees `UserRoles` and passes. D13 gate: 22/22 PASS. D12.2 gate: 19 PASS + 3 SKIP (probes 16, 17, 21 D13-only). `Horse.WebStencils.Session.pas` has no `{$IF CompilerVersion}` guard — the session adapter is fully cross-toolchain (Delphi 12.2+). The boss.json adds `github.com/freitasjca/horse-session >= 0.1.0-alpha.4` as a declared dep (since `Horse.WebStencils.Session.pas` uses `Horse.Session.Types` in its interface). Shipped as v0.3.1.

12. **AddInitVar wrapper over D12.2+ `TWebStencilsProcessor.AddInitFunc` probe (18) green on BOTH Delphi 12.2 Win32 AND Delphi 13 Florence Win32, 2026-12-18** — `GET /lazy-init?name=Delphi` registers a lazy-constructed `TLazyGreeter` via ABeforeRender closure; the init function only runs when `@greeter.Message` is first read. Body contains `Hello, Delphi!`, proving (a) lazy construction fired on template access, (b) the route-local closure's captured query param reached the constructed object, (c) `TLazyGreeter.Message` resolved through WebStencils' native `GetObjectProperty` + `TValue.ToString(FormatSettings)` path after construction (same path AddVar'd objects use — no OnValue trap). Horse wrapper uses a trampoline closure to convert `THorseWebStencilsInitFunc` → `TWebStencilsInitFunc` (identical signatures but distinct types under Delphi's reference-to-function rules — direct assignment would trigger E2010). Also demonstrated the §23 pitfall (E2003 on `AddInitVar` because the `.pas` wasn't cp'd alongside the `.dpr`); fast-triage pattern in the new §23 identified the cause in one grep.

11. **AddWhitelistClass wrapper over D13 class-level `TWebStencilsProcessor.Whitelist` probe (17) green on Delphi 13 Florence Win32, cleanly SKIPs on Delphi 12.2 Win32, 2026-12-17 #4** — `GET /whitelist` reads three published properties of `TWhitelistTarget`. App startup registers `['Allowed', 'Visible']` via `AddWhitelistClass`. On D13 body contains `WL_allowed_value` + `WL_visible_value` but NOT `WL_blocked_value` — the class-level `IWhitelist.Validate` returned False for `Blocked` and `TWebStencilsProcessor.ResolveObjectProperty` nulled the property (source-verified behaviour at `Studio/37.0/source/internet/Web.Stencils.pas:1334`). Key lessons: the whitelist is **class-level** (`class property`, shared across all instances); configure ONCE at app startup, not per-request. Unregistered classes get default-allow (verified — `TPerson`, `THookSentinel`, etc. all still render normally in the same test run). `TWebStencilsProcessor.Whitelist` is non-nil by construction on D13 (initialized at unit init with `TDataSet`/`TStrings` defaults, source-verified L1137). The memory sketch of the API got the method name right but missed the class-level/global scope.

10. **AddLookupVar wrapper over D13 native `TWebStencilsLookupFunc` probe (16) green on Delphi 13 Florence Win32, cleanly SKIPs on Delphi 12.2 Win32, 2026-12-17 #3** — `GET /lookup-var?tag=LV_cafebabe` installs a per-request lookup via `THorseWebStencilsView.AddLookupVar(AProcessor, 'config', ALookup)` from inside the `ABeforeRender` closure. Body contains `env=production`, `version=CV 37.0`, `tag=LV_cafebabe` — the trampoline from our simpler signature to D13's native `TWebStencilsLookupFunc(AVar; APropName; var AValue)` via `AVar.Name` works. **API-surface verified by direct grep against both Studio installs**: D12.2 (`Studio/23.0/source/internet/Web.Stencils.pas`) has exactly one `AddVar` overload (3-arg) and **no** `TWebStencilsLookupFunc` type; D13 (`Studio/37.0/source/internet/Web.Stencils.pas`) has two `AddVar` overloads (3-arg + 4-arg) and declares `TWebStencilsLookupFunc` at line 76. The `{$IF CompilerVersion >= 37.0}` guard is the only honest option — the feature literally has no backing in 12.2. Gate probe 16 SKIP on D12.2 is a planned absence, not a failure.

9. **ABeforeRender per-call hook probe (15) green on BOTH Delphi 12.2 Win32 AND Delphi 13 Florence Win32, 2026-12-17 #2** — `GET /before-render?tag=BR_f33dface` passes an inline anonymous procedure as the trailing `ABeforeRender` param on `Render`; the closure captures a route-local `TBeforeRenderMarker` and calls `AProcessor.AddVar('br', LMarker, False)`. Body contains both `BR_f33dface` (per-call hook fired) AND `HOOK_ACTIVE_c0ffee` (class-level `OnProcessorConfigure` still fires — both hooks are sequential, neither replaces the other). Reused `THorseWebStencilsConfigureProc` for both slots (same `reference to procedure(const AProcessor: TWebStencilsProcessor)` signature). Confirmed on both toolchains via each run's `GET /version` self-ID (`CV 36.0` on D12.2, `CV 37.0` on D13). No `{$IF CompilerVersion}` guard needed — identical API and behaviour.
8. **Full 14/14 gate green on Delphi 13 Florence Win32, 2026-12-17** — confirmed by compiler self-identification: `GET /version` returned `Delphi 13 Florence (CV 37.0)`. The same run confirmed auth (probes 4–6 via D13's `EWebNotAuthenticated`/`EWebNotAuthorized`), layout-composition (probe 12), helpers (probe 13), and the sample's /type-dispatch route (probe 14) all pass on Florence. D12.2 run from the same session returned `Delphi 12.x Athens (CV 36.0)` — both toolchains now self-document every gate run. **Note (corrected 2026-12-18):** probe 14's outputs `count:42`, `2000`, `active:True` come from WebStencils' native `TValue.ToString(FormatSettings)` path, not our `DoOnValue` — see corrected item 7 above. The probe still validates end-to-end rendering of the sample, just not the specific dispatcher we initially thought.

14. **`OnProcessorError` class property (probe 23) green on BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32, 2026-12-31** — `GET /error-event` saves the class-level `OnProcessorError`, installs a `TErrorCollector` (instance method satisfies `TWebStencilsErrorEvent = procedure of object` — pitfall §20: anonymous methods cannot be assigned), renders `error-event.html` with `@nonexistent.prop`, then restores the previous handler. `WebStencils` calls `AddError → FOnError` via `SWebStencilsDotValNotFound` (Web.Stencils.pas line 1562). Response body: `ERROR_EVENT_FIRED_b4f9e2:…`. Proves the class-level `FOnProcessorError` is wired to `LProcessor.OnError` in `Content()`. Ordering confirmed: `OnProcessorError` fires first; `OnProcessorConfigure` and `ABeforeRender` can override per-request. D13 gate: 23/23 PASS. D12.2 gate: 20 PASS + 3 SKIP (probes 16, 17, 21 D13-only). Both compilers: probe 23 PASS. Shipped as v0.3.2.

15. **`HasVar` probe (24) green on BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32, 2026-12-31** — `GET /has-var` calls `THorseWebStencilsView.HasVar(AProcessor, 'hvTest')` inside `ABeforeRender`, first before `AddVar` (expects False), then after (expects True). Response body: `HAS_VAR_OK_7a2b1c`. §19 VALIDATED on both compilers. D13 gate: 25/25 PASS. D12.2 gate: 22 PASS + 3 SKIP (2026-12-31). Shipped as v0.3.3.

16. **`DuplicateBehavior` probe (25) green on BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32, 2026-12-31** — `GET /dup-var` saves `DuplicateBehavior`, sets `ddReplace`, registers `greeting` twice in `ABeforeRender` (FIRST_93a1 then SECOND_93a1), renders `@greeting.Marker`; second AddVar wins. Response body: `DUP_VAR_OK_b5e82f:…SECOND_93a1…`. §20 VALIDATED on both compilers. D13 gate: 25/25 PASS. D12.2 gate: 22 PASS + 3 SKIP (2026-12-31). Shipped as v0.3.3.

Still UNVALIDATED: §13 debugging checklist. §10 thread-safety has a smoke test but not a sustained concurrency profile.

| § | Content | Status |
|---|---|---|
| 1 | 12.2+ baseline, editions, FPC-never | **COMPILE-VALIDATED** — horse-webstencils' Delphi-only `uses Web.Stencils` compiled on the user's 12.2 install 2026-12-11; "Update 2 specifically" still unknown without the About-dialog patch number |
| 2 | `TWebStencilsProcessor.Create` + `TCustomContentProducer` ancestry | **COMPILE-VALIDATED** — `TWebStencilsProcessor.Create(nil)` + `.Free` compiled green |
| 2a | `TWebStencilsEngine` shared-config pattern + event fall-through | **RUNTIME-VALIDATED** (probe 12, 2026-12-16) — `FEngine` class-var wired into every per-request processor; required for `@AddPage`/`@RenderPages` file resolution (which reads from `Engine.RootDirectory` directly, bypassing `OnFile`) |
| 2b | `OnProcessorConfigure` class-property hook — per-request processor mutation after engine defaults, before `Content` | **RUNTIME-VALIDATED** (probe 8: sample hook `AddVar`s a sentinel; template renders the marker; body contains it → the hook fires every request before the template render begins) |
| 2c | `ABeforeRender: THorseWebStencilsConfigureProc` trailing param on `Content`/`Render` — per-call route-local hook; fires AFTER class-level `OnProcessorConfigure` and immediately before `LProcessor.Content` | **RUNTIME-VALIDATED** (probe 15, 2026-12-17 #2) on **BOTH Delphi 12.2 Win32 AND Delphi 13 Florence Win32** — route passes inline anonymous procedure; closure's `AddVar` reaches the template; probe asserts BOTH hooks coexist (per-call marker + class-level sentinel both in body). Reused `THorseWebStencilsConfigureProc` (one anonymous-method type shared with class hook). Closure capture of route-local objects is safe — `BeforeRender` is called synchronously from `Content`. No `{$IF CompilerVersion}` guard needed — identical API on both toolchains. |
| 3 | `InputFileName` + alternative content entry points + `DefaultFileExt` + `DataVarDuplicates` | **COMPILE-VALIDATED** (`InputFileName`); **SOURCE-VALIDATED** (others — present in source L386–435, not yet wired) |
| 3a | `PathTemplate` is request-path routing, NOT template search root | **SOURCE-VALIDATED** — corrects earlier skill claim; removing it from horse-webstencils compiled green |
| 4 | `AddVar` signature + **`AOwned = True` default** + `AddInitFunc` / `AddModule` / `HasVar` / `[WebStencilsVar]` | **RUNTIME-VALIDATED** (probe 20, 2026-12-30): `AddModule` + `[WebStencilsVar]` wired; `GET /module-demo` returns both `@Author.Name` (member-name registration) and `@stats.Count` (renamed via `[WebStencilsVar('stats')]`) in body. Both shapes resolve on **D12.2 and D13** (probe 20 not gated). `[WebStencilsVar]` attribute requires `{$M+}` in the same program block (W1055 otherwise). |
| 4b-init | **`AddInitFunc(AName, AInitFunc, AOwned)` — lazy variable registration (D12.2+)** — stored in `DataVars` as `rdikObject` with a deferred `TWebStencilsInitFunc = reference to function: TObject`. The init fires on the FIRST template read of `@AName.<prop>` and the returned object is cached for the remainder of the processor's lifetime. If the template never references the name, the init never fires. Horse wrapper: `THorseWebStencilsView.AddInitVar(AProcessor, AName, ALookup, AOwned)` using `THorseWebStencilsInitFunc` (same signature, horse-namespaced alias) trampolining to the native type to work around Delphi's distinct-reference-to-function-types rule. After construction, resolution of `@AName.<prop>` goes through the same native `GetObjectProperty` + `TValue.ToString(FormatSettings)` path as AddVar'd objects — no OnValue trap | **RUNTIME-VALIDATED** (probe 18, 2026-12-18) on BOTH Delphi 12.2 Win32 AND Delphi 13 Florence Win32 — route `/lazy-init?name=Delphi` registers via ABeforeRender closure; body contains `Hello, Delphi!`. D13 adds a 4-arg overload of `AddInitFunc` (with a lookup func) which is reachable via `AProcessor.AddInitFunc(name, init, owned, lookup)` directly — not wrapped by `AddInitVar` to keep the API surface narrow. |
| 4a | **D13 4-arg `AddVar` overload with `TWebStencilsLookupFunc`** — `procedure AddVar(const AName: string; AObject: TObject; AOwned: Boolean; const ALookupFunc: TWebStencilsLookupFunc)`; bypasses `OnValue` entirely for the registered name, calling the func directly for every `@name.prop` read. Lookup signature: `reference to function(AVar: TWebStencilsDataVar; const APropName: string; var AValue: string): Boolean`. **Delphi 13 Florence (CV >= 37.0) only.** Horse wrapper: `THorseWebStencilsView.AddLookupVar(AProcessor, AName, ALookup)` with a simpler signature (`const AName, APropName: string; var AValue: string`) trampolining via `AVar.Name` | **RUNTIME-VALIDATED** (probe 16, 2026-12-17 #3) on Delphi 13 Florence; **SOURCE-VERIFIED absent** on Delphi 12.2 by grep of `Studio/23.0/source/internet/Web.Stencils.pas` (one `AddVar` overload only, no `TWebStencilsLookupFunc` type). Probe 16 SKIPs on D12.2 — route is `{$IF CompilerVersion >= 37.0}`-guarded at build time. On D13 the lookup resolves `env`→`production`, `version`→`CV 37.0`, `tag`→route-closure-captured query param, all surfacing in the body. |
| 4b | **D13 `TWebStencilsProcessor.Whitelist` class property** (`IWhitelist` from `System.Bindings.EvalProtocol`, transitively visible via `Web.Stencils`'s interface uses). Three `Configure` overloads: `(PTypeInfo, AAllowed, ABlocked, AReset)`, `(AClass, AAllowed, ABlocked, AReset)`, `(AObject, AAllowed, ABlocked, AReset)`. Default-allow for unregistered classes per the `IWhitelist` contract. Ships defaults for `TDataSet` and `TStrings` wired in the processor's class constructor. When `Validate` returns False, `ResolveObjectProperty` nulls `LProp` and the template emits the empty/error path. Whitelist is **class-level/process-global** — one shared `IWhitelist` across every `TWebStencilsProcessor` instance; configure ONCE at app startup, not per-request. Horse wrappers (D13 Florence only, all in `{$IF CompilerVersion >= 37.0}`): `AddWhitelistClass(AClass, ...)` (TClass overload, v0.3.0); `AddWhitelistType(ATypeInfo, ...)` (PTypeInfo overload, v0.3.3); `AddWhitelistObject(AObject, ...)` (TObject overload, v0.3.3). | **RUNTIME-VALIDATED** (probe 17, 2026-12-17 #4) on Delphi 13 Florence; **SOURCE-VERIFIED absent** on Delphi 12.2 by grep of `Studio/23.0/source/internet/Web.Stencils.pas` (no `Whitelist` class property, no `ValidateMemberAccess`). Probe 17 SKIPs on D12.2 — route, class method, and startup call are all `{$IF CompilerVersion >= 37.0}`-guarded at build time. On D13 the probe asserts the allow-list enforces (`WL_allowed_value` + `WL_visible_value` present, `WL_blocked_value` absent); unregistered classes in the same run (`TPerson`, `THookSentinel`, `TBeforeRenderMarker`, `TStats`, `TTextHolder`) continue to render normally — default-allow confirmed. `AddWhitelistType` + `AddWhitelistObject` added v0.3.3 — **COMPILE-VALIDATED** (the startup call was removed to avoid blocking probe 14's `TStats.Active`; the methods compile and are reachable but have no dedicated gate probe). |
| 4c | **D13 `ProcessorRequest: TWebPostProcessorRequest` + `@query.*` via `ProcessorRequest.Vars`** — On D13, `ProcessorRequest` **must always be set** (see §8 "Delphi 13 ProcessorRequest required trap"). Set `Vars` from `ARequest.Query.Dictionary` to surface `@query.param` in templates. Set `GetLoggedUserFunc` only when `AUserLoggedIn=True` to preserve auth state. For routes with no request (`ARequest=nil`), create `TWebPostProcessorRequest` with empty `Vars` and no `GetLoggedUserFunc`. **D13 Florence only** (`TWebPostProcessorRequest` declared in `Web.HTTPApp`). | **RUNTIME-VALIDATED** (probe 21, 2026-12-31) on Delphi 13 Florence — `GET /query-demo?search=hello&page=2` returns body with `search-hello` and `page-2`; probe 21 SKIPs on D12.2 (D12.2 uses `WebRequest.QueryFields` automatically). Gate 21/21 D13 PASS (2026-12-31). |
| 5 | `WebRequest: TWebRequest` property | **COMPILE-VALIDATED** — `LProcessor.WebRequest := ARequest.RawWebRequest` compiled green |
| 6 | `OnValue(Sender, AObjectName, APropName, var AReplaceText, var AHandled)` signature | **COMPILE-VALIDATED** — `TWebStencilsRenderContext.DoOnValue` compiles and is wired via `LProcessor.OnValue := LRenderCtx.DoOnValue`. **NOT runtime-validated by probe 14** (corrected 2026-12-18): native `GetObjectProperty` fires before `OnValue` for every AddVar'd name, so DoOnValue is never exercised by current templates. When OnValue does fire (name not in `DataVars`), the documented signature behaviour is still true — `AObjectName` is the top-level name, `APropName` the next segment; returned strings are HTML-entity-escaped. |
| 7 | `OnFile(Sender, AFilename, var AText, var AHandled)` signature AND our handler resolves relative paths against `ViewPath` | **RUNTIME-VALIDATED** — probe 1 (GET /about) returns 200 with layout chrome spliced in, proving our `DoOnFile` fires and `@LayoutPage layout` resolves against `ViewPath` |
| 8 | `Content: string` + `EWebStencilsException` / `EWebStencilsLoginRequired` (12.2) / `EWebSecurity`+`EWebNotAuthenticated`+`EWebNotAuthorized` (Delphi 13+, `Web.HTTPApp`) hierarchy + `@LoginRequired` raise behaviour | Delphi 12.2: **RUNTIME-VALIDATED** — probes 4 (`UserLoggedIn=False`), 5 (`UserRoles` mismatch), and 6 (`UserRoles` match) all behave as spec'd. Delphi 13: **RUNTIME-VALIDATED** — 21/21 gate on Delphi 13 Florence Win32 (2026-12-31); `{$IF CompilerVersion >= 37.0}` guard + auth probes 4–6 all green; layout-composition (probe 12), helpers (probe 13), OnValue RTTI dispatch (probe 14), ABeforeRender (probe 15), AddLookupVar (probe 16), Whitelist (probe 17), AddInitVar (probe 18), concurrent output integrity (probe 19), AddModule (probe 20), @query.* via ProcessorRequest (probe 21) all confirmed on Florence |
| 9 | Full directive inventory + case-insensitive dispatch + `@LoginRequired(role)` + `@page` reserved var + **HTML-entity escape of `@variable` output in every position** | **SOURCE-VALIDATED** (inventory, source L1929–2134); **RUNTIME-VALIDATED** — HTML-entity escape of `<`/`>` (probe 3: 2 `&lt;script&gt;` / 0 raw), of `"` across all five contexts (probe 9: HTML text / attribute / URL / `<script>` / `<style>` all ESCAPED), `@LoginRequired(role)` role check (probes 5 + 6), and layout-composition directives `@ExtraHeader`/`@RenderHeader`/`@AddPage`/`@RenderPages` (probe 12, 2026-12-16). Fragment filename tokenizer stops at `-` (use `_`). The escape mechanism is not located in source yet — behaviour is fact, mechanism is open |
| 10 | Thread-safety claim (per-request processor instances) | **SMOKE-VALIDATED** — probe 10 runs 50 parallel GETs via `xargs -P 20 curl.exe`, all 50 return 200 and the server is healthy after; catches race-crashes, not leaks. No sustained-load profile yet |
| 11 | Security checklist: default output is HTML-entity-escaped (prevents quote-break in all five tested contexts), path-traversal containment, URL-scheme and unquoted-insertion still need developer discipline | **RUNTIME-VALIDATED** — escape coverage per §9 (uniform across all tested contexts), path-traversal reject per probe 7. The "URL-scheme attacks still your responsibility" and "unquoted-insertion still dangerous" caveats are design claims documented here, not tested — any `href="@schemed"` route in production should validate scheme first |
| 12 | Template directory convention | **UNVALIDATED** — practical advice |
| 13 | Debugging checklist | **UNVALIDATED** — practical advice |
| 14 | `OnValue` RTTI type-dispatch via `TWebStencilsRenderContext` (clean-room — DMVCF is reference only) | **COMPILE-VALIDATED ONLY** (corrected 2026-12-18) — code compiles and TValueToString's per-kind dispatch is syntactically sound, but probe 14 does NOT exercise it. WebStencils' native `GetObjectProperty` resolves AddVar'd objects via `TValue.ToString(FormatSettings)` before OnValue fires; the native output for `tkInteger`, `tkFloat/TDate`, `tkEnumeration/Boolean` is identical to our TValueToString output, so probe 14 cannot distinguish paths. Any real validation of DoOnValue would require a template referencing a name NOT passed through AViewData. Published properties being RTTI-accessible without `{$M+}` IS correct (that's a Delphi RTTI fact), but probe 14 doesn't actually exercise our access path. |
| 15 | `TBindingMethodsFactory.RegisterMethod` API + neutral `upper` example (clean-room — helper set is a horse-webstencils design decision, do not copy DMVCF names/bodies) | **RUNTIME-VALIDATED** (probe 13, 2026-12-16) — `upper`, `lower`, `trim`, `toJson`, `defined` registered in `Horse.WebStencils.Helpers.pas`. `@(helper(var))` works; `@if helper(var)` does NOT invoke helpers. `toJson` requires `published` properties + camelCase key names; output is HTML-escaped |
| 16 | Official-sources URLs + 12.2 vs 13 feature matrix | URLs **VALIDATED** reachable 2026-12; 12.2 rows **SOURCE-VALIDATED** by audit; 13-only rows **RUNTIME-VALIDATED** via D13 Florence gate probes 16/17/21 (2026-12-17 and 2026-12-31) |
| 17 | `Horse.WebStencils.Session` companion unit — `THorseWebStencilsSessionView`, `ExtractAuth`, horse-session peer dep | **RUNTIME-VALIDATED** (probe 22, 2026-12-31) on **Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32** — `/session-demo` route creates `TPrincipal(IsAuthenticated=True, Roles=['admin'])`, calls `SetPrincipal`, renders via `THorseWebStencilsSessionView.Render`; template guards `SESSION_AUTH_PASS_b3e7c1` with `@LoginRequired(admin)`; body contains sentinel on both compilers. D13 gate: 23/23 PASS (2026-12-31). D12.2 gate: 20 PASS + 3 SKIP (2026-12-31). |
| 18 | `THorseWebStencilsView.OnProcessorError: TWebStencilsErrorEvent` class property — wires a process-wide handler for non-fatal template errors (unresolved `@variable`, directive argument, etc.). Fire path: `AddError → FOnError` via `SWebStencilsDotValNotFound` (Web.Stencils.pas line 1562) when `@obj.prop` is not in DataVars and OnValue returns AHandled=False. `TWebStencilsErrorEvent = procedure of object` — cannot accept anonymous methods (pitfall §20). Wired BEFORE `OnProcessorConfigure` and `ABeforeRender`; either hook can override per-request. | **RUNTIME-VALIDATED** (probe 23, 2026-12-31) on **BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32** — `GET /error-event` saves/sets/restores `OnProcessorError`, renders `error-event.html` with `@nonexistent.prop`; response body contains `ERROR_EVENT_FIRED_b4f9e2:…` on both compilers. D13 gate: 23/23 PASS. D12.2 gate: 20 PASS + 3 SKIP (2026-12-31). Shipped as v0.3.2. |
| 19 | `THorseWebStencilsView.HasVar(AProcessor, AName): Boolean` class function — delegates to `AProcessor.HasVar(AName)`; returns False when AProcessor is nil. Useful inside `ABeforeRender` to guard duplicate `AddVar` calls when `DuplicateBehavior = ddError`. | **RUNTIME-VALIDATED** (probe 24, 2026-12-31) on **BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32** — `GET /has-var` checks HasVar=False before `AddVar`, True after; body `HAS_VAR_OK_7a2b1c`. D13 gate: 25/25 PASS. D12.2 gate: 22 PASS + 3 SKIP. Shipped as v0.3.3. |
| 20 | `THorseWebStencilsView.DuplicateBehavior: TWebStencilsDataVarDuplicates` class property — controls how per-request processor responds to duplicate `AddVar` names (`ddIgnore`/`ddReplace`/`ddError`). Applied to every processor in `Content()` via `LProcessor.DataVarDuplicates := FDuplicateBehavior`. Default: `ddIgnore`. Set once at app startup. | **RUNTIME-VALIDATED** (probe 25, 2026-12-31) on **BOTH Delphi 13 Florence Win32 AND Delphi 12.2 Athens Win32** — `GET /dup-var` saves/sets `ddReplace`, registers `greeting` twice (FIRST_93a1 then SECOND_93a1) in `ABeforeRender`, renders `@greeting.Marker`; body contains `DUP_VAR_OK_b5e82f` + `SECOND_93a1`, not `FIRST_93a1`. D13 gate: 25/25 PASS. D12.2 gate: 22 PASS + 3 SKIP. Shipped as v0.3.3. |
