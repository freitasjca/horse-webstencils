---
name: delphi-pitfalls
description: Compile-time gotchas from Delphi and FPC hit during Horse provider development. Grep by error code (E2003/E2009/E2035/E2036/E2291) or by symptom keyword to find the root cause + fix pattern. Growing knowledge base — add new entries at the top when you hit a new class of error.
user-invocable: true
allowed-tools:
  - Read
  - Grep
  - Glob
---

Compile-error catalogue for Delphi/FPC when writing Horse providers and FFI code. Each entry names the compiler error code, the surface symptom, the actual root cause, and the exact fix pattern.

**How to use**: when a build fails, grep this file for the error code (e.g. `E2036`) or the failing identifier. The pattern is almost always one of these — the specific line varies, but the class is small.

**How to grow**: when a new class of compile error survives investigation, add an entry at the top of the numbered list. Include a real error message, not just prose — future searches key off exact text.

---

## Index

28. **Anonymous method parameter modifier mismatch (`const`/`var`/`out` omitted or added) → E2010 Incompatible types: '<ReferenceType>' and 'Procedure'** — `reference to procedure(const X: T)` and an anonymous method `procedure(X: T)` are distinct types; exact signature match including modifiers is required. Fix: add the missing modifier to the anonymous method literal.
27. **`TStringList` / `TStream` / `TComponent` / `TObject` (or any VCL-RTL class) → E2003 Undeclared identifier** in a `.dpr` or `.pas` that never `uses System.Classes`** — `System.Classes` is NOT pulled in automatically; it must appear in the `uses` clause of every file that declares or uses `TStringList`, `TStringStream`, `TComponent`, `TDataModule`, `TThread`, etc.
26. **`string.Join` / `string.IsEmpty` / any `TStringHelper` class method → E2029 '(' expected but '.' found** — `TStringHelper` is defined in `System.SysUtils`; without it in the unit's own `uses` clause, the compiler sees `string` as the primitive type keyword and parses `.Join(...)` as a type-cast that takes no `.` argument. Fix: add `System.SysUtils` to the `implementation` uses clause (or `System.StrUtils`, which on some configurations brings the helper into scope transitively — but `System.SysUtils` is the authoritative location). Hit in `Horse.WebStencils.Session.pas` on `string.Join(',', LPrincipal.Roles)` 2026-12-31.
25. **`TPath` / `TDirectory` / `TFile` used in a `.dpr` or `.pas` without `System.IOUtils`** → **E2003 Undeclared identifier: 'TPath'** — `System.IOUtils` is NOT pulled in transitively by `System.SysUtils`; must be listed explicitly in every unit that uses it, including `.dpr` files.
24. **`published` on a plain `TObject` descendant** → **W1055 PUBLISHED caused RTTI ($M+) to be added to type 'TXxx'** — a warning per view-model class. Silence by making the intent explicit: wrap the view-model block in `{$M+} ... {$M-}` OR inherit from `TPersistent` (already `$M+`). Do NOT just drop `published` — WebStencils' native RTTI walker needs the published RTTI to resolve `@obj.prop`.
23. **`E2003 Undeclared identifier` on a class method or type that IS declared in the referenced unit** — not a code bug; the compiler is reading an older build artefact or a different source file than the one you edited. Four causes: (a) you forgot to `cp` the `.pas` into the repo you're compiling (local-container `patches/` edit vs Windows-repo build target); (b) stale `.dcu` in the project's output / DCU search path; (c) Boss `modules/<pkg>` caches an older copy that the `.dproj` search path finds first; (d) multiple copies of the same unit on disk and the search path picks the wrong one
22. **Class property accessor is an instance setter** (`class property X: T read FX write SetX;` where `SetX` is a plain `procedure(const AValue: T)` on the type's class-var state) → **E2355 Class property accessor must be a class field or class static method**
21. **Stock `Winapi.WinSock2`**: calling `FD_SET(sock, set)` → **E2029 ')' expected but ',' found** — `FD_SET` is the record TYPE in the stock unit, not a helper procedure (DCS's own `Net.Winsock2` renames it to free the name; stock unit does not)
1. `Assigned(property_getter)` → **E2036 Variable required**
20. **Anonymous method** (`procedure(...) begin...end`) assigned to a VCL/RTL **event** (`procedure(...) of object`) → **E2010 Incompatible types: '<TEventType>' and 'Procedure'**
19. **FPC 3.2.2**: `THorseJsonRpcInvokable<T>.Create` or `TValue.From<T>` inside a generic method → **Global Generic template references static symtable**
2. `class procedure` → `procedure of object` → **E2009 Incompatible types**
3. `class procedure` → plain `procedure` type → **E2009 Incompatible types**
4. `THorseResponse.Create` with no args → **E2035 Not enough actual parameters**
5. `mtOptions` (or other Horse.Commons enum member) → **E2003 Undeclared identifier**
6. Pointer type `Pxxx` missing declaration → **E2003 Undeclared identifier + E2017 Pointer type required**
7. Interface method missing from implementation → **E2291 Missing implementation of interface method**
8. sed/awk anchors against Windows-committed files (CRLF + em-dash) → silent no-op, tests pass but nothing changed
9. **Delphi Linux (64-bit cross-compile)**: `Pointer(NativeUInt(x))` or `Pointer(THandle)` → **E2010 Incompatible types: 'UInt64' and 'Pointer'**
10. **Delphi POSIX**: `setsockopt(sock, level, name, @value, sizeof)` → **E2036 Variable required** (POSIX signature uses `const value` untyped-const, not a pointer)
11. **Delphi RTL types in interface declarations**: `TComponent` / `TStream` etc. used in a class field/method signature → **E2003 Undeclared identifier: 'TComponent'** (unit needs `System.Classes` in the **interface** uses clause, not implementation)
12. **Delphi service (`Vcl.SvcMgr`)**: uncaught **`Exception` at process start = 0x0EEDFADE = SCM error 1067**. Two causes: unit `initialization` that calls `THorse.Get`/route registration (register AFTER `Vcl.SvcMgr.Application.Initialize`), or a missing `GetServiceController` override (abstract in `TService`; raises on the SCM thread before `OnStart`, invisible to every handler)
13. **Backtick (`` ` ``, #$60) or `{$directive}` inside a `{ }` block comment** → **E2038 Illegal character in input file: '`' (#$60)** on the backtick line (comment closed early by the `}` in the directive; backticks are now bare code)
14. **Custom attribute class with shorthand `class(TCustomAttribute);` (no `end`) OR declaring unit missing `{$M+}`** → **W1074 Unknown custom attribute** at every `[Attr]` use-site (attribute compiles but doesn't emit RTTI, so `TRttiProperty.GetAttributes` returns empty at runtime and RTTI-driven serializers silently miss every field)
15. **`shr` on a signed integer** — Delphi `shr` is LOGICAL (zero-fill), NOT arithmetic. `Int32(-1) shr 31` returns `1`, not `$FFFFFFFF`. Breaks ZigZag encoding, sign-extension idioms, and any port of C code that assumes arithmetic-shift semantics. No compile error — silently wrong result for negative values.
16. **`TypeInfo(T)^.Name` inside a generic method** — `TypeInfo(T)` in a generic body returns **untyped `Pointer`**, so `TypeInfo(T)^` fails with **E2018 Record, object or class type required**. Cast to `PTypeInfo` first (`PTypeInfo(TypeInfo(T))^.Name`), or (usually cleaner) avoid the deref: use `LRttiType.Name` from `LCtx.GetType(TypeInfo(T))`. Cascade of E2029/E2066/E2037 errors on unrelated lines is the parser losing sync.
18. **`EReadError: Error reading <Svc>.Margins.Left: Property Margins.Left does not exist`** at service start (also `ClientHeight`, `Color`, `Font.*`) → the IDE designed a `TService` descendant **as a form** and saved form properties into its `.dfm`; restore the `.dfm` from git and build without opening the unit in the designer
17. **`.dfm` root keyword `inherited` over a code-only base class** (a `TForm`/`TService`/`TDataModule` subclass declared in a `.pas` with no `.dfm` of its own) → IDE designer: **Error creating form: Ancestor for 'TBaseClass' not found** on opening the project or unit. Fix: first word of the descendant `.dfm` is `object`, not `inherited`.

---

## 28. Anonymous method parameter modifier mismatch → E2010 Incompatible types: '<ReferenceType>' and 'Procedure'

**Error line reads:**
```
[dcc32 Error] basic_webstencils.dpr(560): E2010 Incompatible types: 'THorseWebStencilsConfigureProc' and 'Procedure'
```
at a call that passes an inline anonymous method to a `reference to procedure(const ...)` parameter.

**Root cause**: Delphi's `reference to procedure` types require an **exact** signature match — parameter names don't matter, but **modifiers** (`const`, `var`, `out`) do. `reference to procedure(const AProcessor: TWebStencilsProcessor)` and `procedure(AProcessor: TWebStencilsProcessor)` (no `const`) are not the same type. The compiler reports the anonymous method as bare `'Procedure'` and flags it as incompatible.

This is a *separate* case from §20 (anonymous method → `procedure of object`) — here both sides are anonymous-method / reference-to types; only the modifier is wrong.

**Anti-pattern (missing `const`):**
```pascal
THorseWebStencilsView.Content('view', nil, nil, False, '',
  procedure(AProcessor: TWebStencilsProcessor)   // ERROR: no `const`
  begin
    AProcessor.AddVar('x', LObj, False);
  end);
```

**Fix: match the declared modifier exactly:**
```pascal
THorseWebStencilsView.Content('view', nil, nil, False, '',
  procedure(const AProcessor: TWebStencilsProcessor)   // `const` matches declaration
  begin
    AProcessor.AddVar('x', LObj, False);
  end);
```

**How to find the required signature quickly:**
```bash
grep -n 'THorseWebStencilsConfigureProc\b' /path/to/Horse.WebStencils.pas
```
The type declaration line shows the full parameter list including modifiers.

**Where it hit (2026-12-31)**: `patches/horse-webstencils/samples/basic/basic_webstencils.dpr` probes 24 and 25 — both `Content(...)` calls passed `procedure(AProcessor: ...)` (no `const`) where `THorseWebStencilsConfigureProc = reference to procedure(const AProcessor: TWebStencilsProcessor)`. Fixed by adding `const` to both anonymous method literals.

---

## 27. `TStringList` / `TStream` / `TComponent` without `System.Classes` → E2003 Undeclared identifier

**Error line reads:**
```
[dcc32 Error] basic_webstencils.dpr(116): E2003 Undeclared identifier: 'TStringList'
```
(also fires for `TStringStream`, `TMemoryStream`, `TComponent`, `TDataModule`, `TThread`, `TStringBuilder`, etc.)

**Root cause**: `TStringList`, `TStream` and their kin are declared in `System.Classes`. Unlike `System.SysUtils` (which is dragged in by almost everything), `System.Classes` is **not** automatically visible. It must appear explicitly in the `uses` clause of every unit or program file that declares or references those types — including `.dpr` files that just define a type inline.

This catches people who mentally bundle `TStringList` with the RTL "basics" and assume it is always available.

**Fix: add `System.Classes` to the `uses` clause:**
```pascal
uses
  System.SysUtils,
  System.Classes,       // TStringList, TStream, TMemoryStream, TComponent, TThread, ...
  System.IOUtils,
  ...;
```

Add to the **interface** `uses` when a public method signature or field type uses a `System.Classes` type. Add to **implementation** `uses` when the type is only used internally.

**Common types that need `System.Classes`** (non-exhaustive):
`TStringList`, `TStringStream`, `TMemoryStream`, `TFileStream`, `TBytesStream`, `TComponent`, `TDataModule`, `TThread`, `TStringBuilder`, `IInterface` (the RTL base interface type — though usually auto-available).

**Where it hit (2026-12-31)**: `patches/horse-webstencils/samples/basic/basic_webstencils.dpr` line 116 — `TErrorCollector.FErrors: TStringList`, with `System.Classes` absent from the program's `uses` clause. Fixed by adding `System.Classes`.

---

## 26. `string.Join` / `string.IsEmpty` / `TStringHelper` class methods → E2029 '(' expected but '.' found

**Error line reads:**
```
[dcc32 Error] Horse.WebStencils.Session.pas(74): E2029 '(' expected but '.' found
```
at a call like `ARoles := string.Join(',', LPrincipal.Roles);`.

**Root cause**: `TStringHelper` is a **record helper** for the primitive `string` type, declared in `System.SysUtils`. Record helpers are only visible when their declaring unit is listed in the **current unit's own** `uses` clause (interface or implementation). They are NOT pulled in transitively: even if `System.SysUtils` is already used by every unit in the dependency chain, the compiler only scans helpers that are reachable from the calling unit's own uses list.

When `System.SysUtils` (or any other unit that declares a string helper) is absent from the calling unit's uses, the compiler sees `string` as the keyword for the built-in string type. `string(x)` is a valid type-cast expression; `string.Join(...)` is not, because `.` is not a valid token after a type-cast opening. Hence **E2029 '(' expected but '.' found**.

The same error fires for any `TStringHelper` member: `string.IsEmpty`, `string.Contains`, `string.StartsWith`, `string.TrimLeft`, etc.

**Anti-pattern (missing System.SysUtils in implementation uses):**
```pascal
unit Horse.WebStencils.Session;
interface
uses
  Horse.Request,
  Horse.Session.Types,          // Roles: TArray<string>
  System.Generics.Collections;
  // System.SysUtils NOT listed
implementation
// ...
ARoles := string.Join(',', LPrincipal.Roles);  // E2029 here
```

**Fix: add `System.SysUtils` to the implementation `uses` clause:**
```pascal
implementation

uses
  System.SysUtils;              // TStringHelper (string.Join, string.IsEmpty, ...)
// ...
ARoles := string.Join(',', LPrincipal.Roles);  // now OK
```

Add to the **implementation** `uses` when the helper is only called from implementation procedures (no interface declaration depends on it). Add to the **interface** `uses` only when a public method signature needs to return or accept types from `System.SysUtils` directly.

**Note**: `System.StrUtils` can also unblock the error on some Delphi configurations (because it may bring `System.SysUtils` into scope via its own transitive uses), but `System.SysUtils` is the **authoritative** location of `TStringHelper` and is the correct unit to add.

**Where it hit (2026-12-31)**: `patches/horse-webstencils/src/Horse.WebStencils.Session.pas` line 74 — `string.Join(',', LPrincipal.Roles)` where `Roles: TArray<string>`, with `System.SysUtils` absent from the implementation uses clause. Fixed by adding `System.SysUtils`.

---

## 25. `TPath` / `TDirectory` / `TFile` without `System.IOUtils` → E2003 Undeclared identifier: 'TPath'

**Error line reads:**
```
[dcc32 Error] Horse.WebStencils.Tests.dpr(56): E2003 Undeclared identifier: 'TPath'
```
at a call like `TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'results.xml')`.

**Root cause**: `System.IOUtils` is **not** transitively imported by `System.SysUtils`. The three path/file/directory helpers — `TPath`, `TFile`, `TDirectory` — all live in `System.IOUtils` and require an explicit `uses` entry in every unit (or program file) that calls them, including the `.dpr` runner.

This catches developers (and LLM assistants) who mentally group `TPath` with `System.SysUtils` path helpers (`ExtractFilePath`, `ChangeFileExt`, `IncludeTrailingPathDelimiter` etc.) — those ARE in `System.SysUtils`. `TPath` is the class-based OOP API added later in `System.IOUtils`.

**Anti-pattern (.dpr missing the import):**
```pascal
program MyTests;
uses
  System.SysUtils,          // TPath NOT here
  DUnitX.TestFramework;
// ...
  LNUnitPath := TPath.Combine(...);   // E2003 Undeclared identifier: 'TPath'
```

**Fix: add `System.IOUtils` to the `uses` clause:**
```pascal
program MyTests;
uses
  System.SysUtils,
  System.IOUtils,           // TPath, TDirectory, TFile
  DUnitX.TestFramework;
```

Same fix for `.pas` units: add `System.IOUtils` to the **interface** uses clause when `TPath`/`TFile`/`TDirectory` appear in public signatures, or to the **implementation** uses clause when they are used only internally.

**FPC note**: on FPC, the equivalent unit is `SysUtils` (which includes `TPath` / `TDirectory` / `TFile` from Lazarus `lazutils` package); the same explicit `uses` rule applies. Files shared between Delphi and FPC must guard:
```pascal
{$IF DEFINED(FPC)}
uses SysUtils, LazFileUtils;   // FPC path of TPath equivalents
{$ELSE}
uses System.SysUtils, System.IOUtils;
{$IFEND}
```

**Where it hit (2026-12-30)**: `patches/horse-webstencils/tests/Horse.WebStencils.Tests.dpr` line 56 — `TPath.Combine` / `TPath.GetDirectoryName` for the NUnit results XML path, with `System.IOUtils` absent from the `.dpr` uses clause. Fixed by adding `System.IOUtils`.

---

## 24. `published` section on a plain `TObject` descendant → W1055 PUBLISHED caused RTTI ($M+) to be added

**Symptom** (hit 2026-12-19 compiling `horse-webstencils/samples/complete/complete_webstencils.dpr`):
```
[dcc32 Warning] complete_webstencils.dpr(50): W1055 PUBLISHED caused RTTI ($M+) to be added to type 'TPerson'
```
One warning per view-model class with a `published` section. The code compiles and runs fine — the warning clutters the build log and scrolls past legitimate findings.

**Root cause**: `TObject` is declared with `{$M-}` (minimum RTTI). When a descendant opens a `published` section, the compiler must upgrade the class to `{$M+}` (extended RTTI, so the fields are discoverable via `TypInfo`/`TRttiContext`). Delphi warns whenever this upgrade is *implicit* — i.e., the programmer didn't ask for extended RTTI explicitly, they just wrote `published` because they wanted the properties visible to a serializer / template engine / ORM.

The warning does NOT fire for classes that are already `$M+`:
- `TPersistent` descendants (`TComponent`, `TStrings`, `TCollection`, `TDataModule`, `TForm`, ...) — `TPersistent` is `{$M+}` itself
- Classes under an explicit `{$M+}` directive at unit/block scope

**Fix option 1 — explicit `{$M+}` scope (preferred for view-model-only blocks):**

```pascal
type
  // View-model types — WebStencils' native RTTI walker needs published RTTI
  // to resolve @obj.prop.  {$M+} explicit so W1055 doesn't fire per class.
  {$M+}
  TPerson = class
  private
    FName: string;
  published
    property Name: string read FName write FName;
  end;

  THolder = class
  ...
  end;
  {$M-}
```

`{$M+}` / `{$M-}` is unit-scope but can be bracketed around a block of declarations. Keep the scope tight so unrelated utility classes in the same unit don't get surprise RTTI bloat.

**Fix option 2 — inherit from `TPersistent`:**

```pascal
uses System.Classes;

type
  TPerson = class(TPersistent)   // TPersistent is already {$M+}
  private
    FName: string;
  published
    property Name: string read FName write FName;  // no W1055
  end;
```

Use this when the class already needs `TPersistent`'s capabilities (`Assign`, streaming) or when the unit already uses `System.Classes` for other reasons. Avoid in a `program` or a minimal console unit that otherwise has no `System.Classes` dependency.

**Why the warning exists**: a careless `published` in a serialization-heavy codebase can bloat RTTI tables (every published property contributes TypeInfo), expose fields the author didn't mean to expose (`TJSON.ObjectToJsonString` walks `$M+` RTTI), and pin the class in the final binary. Delphi wants you to opt in on purpose.

**Do NOT just drop `published`**: `public` properties on a `$M-` class are invisible to `GetPropList`, `TRttiContext.GetType(T).GetProperties`, `Web.Stencils.TWebStencilsProcessor` (the engine's native resolver walks published properties), and any JSON codec that uses classic RTTI. The warning is about making the intent explicit, not about avoiding RTTI altogether.

**Reference**: `patches/horse-webstencils/samples/basic/basic_webstencils.dpr` and `patches/horse-webstencils/samples/complete/complete_webstencils.dpr` — both wrap view-model types in `{$M+} ... {$M-}` as of 2026-12-19.

---

## 23. `E2003 Undeclared identifier` on a class method or type that visibly IS declared

**Symptom** (hit 2026-12-18 adding `AddInitVar` to `THorseWebStencilsView`):
```
[dcc32 Error] basic_webstencils.dpr(366): E2003 Undeclared identifier: 'AddInitVar'
```

The method / type / constant is right there in the unit's `interface` section, correctly placed in `public`, no syntax error elsewhere in the file. The compiler still reports it as undeclared from a call site that `uses` the unit.

**This is not a code bug — it's a build-artefact or search-path mismatch.** Four causes, in rough order of frequency when editing in `patches/` and compiling in the Windows repo:

### (a) The `.pas` wasn't actually copied into the repo you're compiling

When you edit under `/workspaces/<proj>/patches/<pkg>/src/File.pas` and build under `/mnt/c/lang/Repo/<pkg>/src/File.pas`, those are two different files. A `cp` is required per file, every time. If you forgot one — most commonly you remember the `.dpr` (where you see the new call site) but forget the companion `.pas` (where the declaration lives) — the compiler opens the old `.pas`, finds no `AddInitVar`, and reports E2003 at the call site.

**Diagnostic:**
```bash
grep -cE 'class procedure ([A-Za-z_]+\.)?AddInitVar' /mnt/c/lang/Repo/<pkg>/src/File.pas
```
Expect `2` (interface declaration + implementation body). `0` → forgot to cp. `1` → one of the two is missing; something went wrong mid-edit.

**Fix:** `cp` the `.pas` again. Always sanity-check with the grep above before blaming the code.

### (b) Stale `.dcu` from a previous build

Delphi caches compiled units as `.dcu` files. Normally a `.pas` change triggers a rebuild of its `.dcu`. But with Boss-managed dependencies, parallel builds, or projects whose output path puts the `.dcu` in a directory shared with other projects, the IDE sometimes picks up an older `.dcu` whose interface doesn't yet contain the new declaration.

**Diagnostic:**
```bash
find /mnt/c/lang/Repo/<pkg> -name '<unit>.dcu' -ls
find /mnt/c/lang/Repo/bin  -name '<unit>.dcu' -ls
# and for Boss cache:
find /mnt/c/lang/Repo/<pkg>/modules -name '<unit>.dcu' -ls 2>/dev/null
```
Compare `.dcu` timestamps to the `.pas` timestamp. If any `.dcu` is NEWER than or EQUAL to the `.pas` after your edit, it's being used.

**Fix:** delete every stale `.dcu` for the unit, then rebuild (not "compile" — the IDE's "Project → Build" rebuilds all units, "compile" uses existing `.dcu`s).

### (c) Boss `modules/<pkg>` shadowing the local `src/`

Boss installs packages under `modules/<pkg>/` with their own `src/`. If a `.dproj`'s search path has `modules\<pkg>\src` ordered BEFORE the local `src\`, the compiler reads the Boss-installed (likely older) copy and misses your local edits entirely.

**Diagnostic:** inspect the `.dproj`'s `DCC_UnitSearchPath` entries:
```bash
grep -A2 UnitSearchPath /mnt/c/lang/Repo/<pkg>/samples/*/*.dproj
```
If `modules\...` appears before the local `src`, that's the shadow.

**Fix:** reorder the search path so the local `src` wins, OR `rm -rf modules/<pkg>` to force the local copy, OR run `boss update` to refresh `modules/<pkg>` to the latest. This recurs whenever `boss install` runs.

### (d) Multiple copies on disk with the same unit name

If a unit named `File.pas` exists in two places both reachable from the search path (e.g., a `src/` and a `src/legacy/` subdir), the compiler picks one and ignores the other. Which one wins depends on search-path order.

**Diagnostic:**
```bash
find /mnt/c/lang/Repo -name 'File.pas' -ls
```
Multiple results → look at what's in each and decide which should win.

**Fix:** either delete the duplicate, or pin the search path to exclude one of them.

### Fast triage script

```bash
grep -c 'class procedure <Method>' /mnt/c/lang/Repo/<pkg>/src/<Unit>.pas  # (a)
find /mnt/c/lang/Repo/<pkg> -name '<Unit>.dcu' -ls                        # (b)
find /mnt/c/lang/Repo/<pkg> -type d -name modules                         # (c)
find /mnt/c/lang/Repo -name '<Unit>.pas' -ls                              # (d)
```
One of the four will tell you which cause it is. **Don't start debugging the code** until this script comes back clean; the code is almost certainly fine.

**Related**: `feedback_delphi_dcu_cache_project_defines.md` memory — `{$DEFINE}` in a `.dpr` does not invalidate DCUs; file-timestamp-based rebuild usually does but can be bypassed.

---

## 22. Class property setter as instance method → `E2355 Class property accessor must be a class field or class static method`

**Symptom** (hit 2026-12-16 wiring `TWebStencilsEngine.SetViewPath` / `SetDefaultExtension` on `THorseWebStencilsView`):
```
[dcc32 Error] Horse.WebStencils.pas(NN): E2355 Class property accessor 'SetViewPath' must be a class field or class static method
```

**Root cause**: a *class property* (`class property`, backed by `class var` state) reads and writes shared state. Its getter/setter has no `Self`-instance to receive; it must either read/write a `class var` field directly or go through a method that also has no instance `Self` — i.e. `class procedure Foo(...); static;`. A plain `class procedure` (non-`static`) still has an implicit `Self: TClass`; an instance method has `Self: TObject`. Neither is acceptable as a class-property accessor.

```pascal
// WRONG — E2355
type
  THorseWebStencilsView = class
    class var FViewPath: string;
    class procedure SetViewPath(const AValue: string);  // class method, not static
    class property ViewPath: string read FViewPath write SetViewPath;  // E2355
  end;

class procedure THorseWebStencilsView.SetViewPath(const AValue: string);
begin
  FViewPath := AValue;
  FEngine.RootDirectory := AValue;   // needs to also mutate FEngine
end;
```

**Fix**: add `static;` to both the declaration and the implementation.

```pascal
// RIGHT — compiles
class procedure SetViewPath(const AValue: string); static;
// ...
class procedure THorseWebStencilsView.SetViewPath(const AValue: string); static;
begin
  FViewPath := AValue;
  FEngine.RootDirectory := AValue;
end;
```

**Shortcut when the setter does no extra work**: just write to the `class var` directly from the property:
```pascal
class property ViewPath: string read FViewPath write FViewPath;
```
No setter method needed. Use the `static` setter form only when the write path has side effects (cascading to another class-var, firing a notification, validating, etc.).

**Related**: `class property` getters have the same rule — `class function GetX: T; static;` is required if the getter does work beyond "return FX". The getter form is rarer in practice; most getters just read the `class var` directly, which bypasses the issue.

**Reference**: `patches/horse-webstencils/src/Horse.WebStencils.pas` (2026-12-16 initial wiring of `TWebStencilsEngine` — noted in `horse-webstencils/CHANGELOG.md` §0.2.0 Notes).

---

## 21. Stock `Winapi.WinSock2`: `FD_SET(sock, set)` → `E2029 ')' expected but ',' found`

**Symptom** (hit 2026-08-14 adding `SocketWaitReadable` to `Nghttp2.Socket.pas`):
```
[dcc32 Error] Nghttp2.Socket.pas(NN): E2029 ')' expected but ',' found
```
at a call like `FD_SET(ASock, LFDSet);`.

**Root cause**: in Delphi's stock `Winapi.WinSock2`, `FD_SET` is declared as the **record type name** (`TFDSet = FD_SET`), not a procedure. So `FD_SET(ASock, LFDSet)` parses as a type-cast expression `TypeName(expr)` — which accepts a single argument. The second arg produces E2029.

**Why confusion is easy**: Delphi-Cross-Socket (DCS) *does* call `FD_SET(sock, set)` successfully — but only because it bundles its own `Net.Winsock2` unit that renames the type to lowercase `fd_set` to free the uppercase name for a helper procedure. The source carries the comment `// due to name conflict with procedure FD_SET`. Copying DCS's idiom into a unit that uses stock `Winapi.WinSock2` does not compile.

**Fix**: populate the one-socket set by hand — no helper required.

```pascal
// WRONG — E2029 in a unit that uses stock Winapi.WinSock2
FD_SET(ASock, LFDSet);

// RIGHT
LFDSet.fd_count    := 1;
LFDSet.fd_array[0] := ASock;   // exactly what FD_ZERO + FD_SET would produce
```

Windows `fd_set` is a count plus a handle array (not a POSIX bitmask), so a single socket is safe at any handle value and no `FD_SETSIZE` guard is needed on Windows.

**Other platforms are unaffected** and keep normal helpers:
- Delphi POSIX (`Posix.SysSelect`): `FD_ZERO` + `_FD_SET` (underscore prefix), type `fd_set`
- FPC/Unix (`BaseUnix`): `fpFD_ZERO` + `fpFD_SET` + `fpSelect`

POSIX `fd_set` *is* a fixed-width bitmask, so those branches need an `fd >= FD_SETSIZE` guard before `FD_SET` — precisely in the high-connection-count regime a poll loop exists to serve, or they corrupt the stack.

**Rule of thumb**: when a Winsock idiom "works in DCS" but breaks in your unit, check which winsock unit each is using. The DCS rename pattern is local to its own code.

---

## 20. Anonymous method assigned to a VCL/RTL event → `E2010 Incompatible types: '<TEventType>' and 'Procedure'`

**Symptom** (observed 2026-12-11 wiring `TWebStencilsProcessor.OnFile` in `horse-webstencils`):
```
[dcc32 Error] Horse.WebStencils.pas(196): E2010 Incompatible types: 'TWebStencilsFileEvent' and 'Procedure'
```

**Root cause**: VCL/RTL events are declared as `procedure(...) of object` — a *method pointer* (`TMethod` = `Code + Data` where `Data` is an instance `Self`). An anonymous method is `reference to procedure(...)` — an interface-backed closure, a different internal layout. The compiler refuses the assignment outright. The "'Procedure'" in the error message is the compiler's name for the closure type.

The confusion happens because the body looks assignable:

```pascal
// WRONG — E2010
type
  TWebStencilsFileEvent = procedure(Sender: TObject; const AFilename: string;
    var AText: string; var AHandled: Boolean) of object;

LProcessor.OnFile :=
  procedure(Sender: TObject; const AFilename: string;
            var AText: string; var AHandled: Boolean)
  begin
    ...  // closure body — refused: anonymous method, not method pointer
  end;
```

**Fix**: install a real method (instance or class) with a matching signature.

Option A — **instance method on a singleton** (preferred when the wiring class is static-class-style with only `class` methods):

```pascal
type
  THorseWebStencilsView = class
  private
    class var FInstance: THorseWebStencilsView;
    procedure DoOnFile(Sender: TObject; const AFilename: string;
      var AText: string; var AHandled: Boolean);  // real instance method
  public
    class constructor Create;    // allocates FInstance
    class destructor  Destroy;   // frees FInstance
    class function Content(...): string;
  end;

class function THorseWebStencilsView.Content(...): string;
begin
  ...
  LProcessor.OnFile := FInstance.DoOnFile;   // method pointer → compiles
  ...
end;
```

Option B — **class static method** (still a method pointer; works only if the signature's `Self` discipline allows it). Prefer Option A unless you need the method callable as plain-proc too (see §2 and §3).

**Why not capture locals in an anonymous method and pass it via a cast?** The TMethod layout is different (Code+Data vs the closure's interface vtable+Self); any cast is undefined behaviour.

**Captures and `const` params**: since a real method replaces the closure, the `const` parameter capture trap (`E2555` on older Delphi when an anonymous method captures a `const` string param — see §19 for a related generic-template version) disappears automatically. For a method, parameters are not captured; they're arguments on each call.

**Watch for**:
- Any event on a VCL/RTL/third-party component ending in `Event` or named `On*` is a method pointer. `TNotifyEvent`, `TWebStencilsFileEvent`, `TWebStencilsValueEvent`, `TWebRequestHandler` etc. are all `of object`.
- Anonymous methods ARE accepted by `reference to`-typed slots — `TProc<T>`, user-defined `reference to procedure(...)` types, and the generic callbacks in `System.Threading`. Don't mix the two.
- If you're adding a new API surface and want to accept either, declare the slot as `reference to procedure(...)` — then anonymous methods work directly and callers with a method pointer can wrap via a lambda (`callback := procedure(X: T) begin FObj.Handle(X); end;`).

---

## 18. Service `.dfm` rewritten as a form → `EReadError … Margins.Left does not exist`

**Message (the service exe, at start or `/install`, before any service code runs):**
```
Exception EReadError in module HorseNghttp2ServiceDemo.exe at 0000000000127493.
Error reading HorseDemoSvc.Margins.Left: Property Margins.Left does not exist.
```

**Root cause (observed, 2026-10-09).** After the project was opened and built in the Delphi 12 IDE, the service unit's `.dfm` had been rewritten with **VCL form** properties and its `TService` property dropped:
```
object HorseDemoSvc: THorseDemoSvc
  Left = 0
  Top = 0
  Margins.Left = 2          <- TForm/TControl properties
  ...
  ClientHeight = 683
  Color = clBtnFace
  Font.Name = 'Segoe UI'
  TextHeight = 11           <- and DisplayName = '...' is GONE
end
```
`TService` descends from `TDataModule`, which has none of these, so streaming the `.dfm` raises `EReadError` in `Application.CreateForm` — before `GetServiceController` or `OnStart` could matter. The IDE designed the module as a form; both hits were services whose class descends from a provider base (`THorseNghttp2Service`, and `MyHorseService.dfm` in the mORMot sample tree), with `{%CLASSGROUP 'Vcl.Controls.TControl'}` in the unit. Suspected trigger: the designer does not know the intermediate base class as a custom module, so it falls back to the form designer — not confirmed.

**Fix.** Close the IDE without saving, `git checkout --` the `.dfm` (and the `.pas` — the same save adds a UTF-8 BOM), check the first lines show `object …` + `DisplayName = …` and no `Margins`, then build without opening the service unit in the designer (close its design tab, answer **No** to save). Re-check the `.dfm` after every IDE session before trusting a service run.

**Detector:**
```bash
grep -l "Margins\.\|ClientHeight\|TextHeight" $(git ls-files '*.dfm')
```
Then check each hit: if the class it declares is a `TService`/`TDataModule` descendant, this is the bug.

## 17. `inherited` root in a `.dfm` over a code-only base → "Ancestor for 'X' not found"

**Message (IDE form designer, on opening the project or the form unit):**
```
Error creating form in Main.Form.dfm: Ancestor for 'TfrmHorseMormotVCLHost' not found.
```

**Not a compiler error.** The designer raises it before any build. The descendant code is fine.

**Root cause.** The first word of a `.dfm` tells the streaming system and the designer whether the parent class has its own form resource:

| First word | Means | Use when the parent class... |
|---|---|---|
| `object` | "read this stream on its own" | has **no** `.dfm`: `TForm`, `TService`, `TDataModule`, or a base class written purely in code |
| `inherited` | "load the parent's `.dfm` first, then apply this as a delta" | **has** its own `.dfm` (visual form inheritance, base form also in the project) |

A provider's convenience base class (`TfrmHorseMormotVCLHost = class(TForm)`, `THorseMormotService = class(TService)`, CrossSocket's `TfrmHorseVCLHost`, `THorseCrossSocketService`) is code-only: it adds a constructor and event wiring, never a `.dfm`. A descendant `.dfm` that starts with `inherited` sends the designer looking for an ancestor form that does not exist.

**Fix: change only the first word.**
```
// WRONG — the base is code-only
inherited frmHorseMormotTestVCL: TfrmHorseMormotTestVCL
  ...
end

// RIGHT
object frmHorseMormotTestVCL: TfrmHorseMormotTestVCL
  ...
end
```
Nested child components (`object lblStatus: TLabel`) stay as they are. At run time both spellings stream (`InitInheritedComponent` skips ancestors with no resource), which is why the wrong keyword can survive in a sample that "ran": it only bites when someone opens it in the IDE.

**When the dialog appears:** press **Cancel**, File → Close All **without saving** (otherwise the IDE may rewrite the `.dfm`/`.dproj`), fix the first word, reopen.

**`inherited` is legitimate when the base HAS a `.dfm`.** If the base class gets its own `.dfm` and the IDE can resolve it (the base is listed in the `.dpr` with `{Name: TService}`, or registered by a design-only package with `RegisterCustomModule(Base, TCustomModule)`), descendants use `inherited`. For services this is the REQUIRED form: the validated recipe is the `delphi-service-dfm` skill §1. The base has its own `.dfm`, the service `.dfm` starts with `inherited`, both units have `: TService` in the `.dpr` and `<DesignClass>TService</DesignClass>` in the `.dproj`. An `object` root over such a base makes the IDE fall back to the form designer.

**Grep before shipping a sample:** every `.dfm` whose class descends from a code-only base must start with `object`:
```bash
grep -l "^inherited " $(git ls-files '*.dfm')
```
Then check that each hit's parent class really has a `.dfm`; if not, the hit is this bug.

**Where it hit (2026-10-09):** `horse-provider-mormot/samples/tests/Delphi/VCL/Main.Form.dfm` (over `TfrmHorseMormotVCLHost`) on the first ever IDE open of the mORMot VCL sample; `WinService/MyHorseMormotService.dfm` (over `THorseMormotService`) had the same root and was fixed in the same pass (SAMPLE-DEFINE-1, `docs/patches-inventory.md`). The CrossSocket VCL sample (`Delphi/VCL/Main.Form.dfm`) hit the same error on 2026-10-12 and got the same fix (VCL-DFM-1, v1.0.30); its WinService `.dfm` correctly uses `inherited`, because `THorseCrossSocketService` has had its own `.dfm` since v1.0.29. **Fix VALIDATED 2026-10-09:** with the first word changed to `object`, the mORMot VCL project opened cleanly in the Delphi 12 IDE, built, and passed 131/131. The error can also appear when opening a *different* project while the IDE still holds the broken form (project group or open editor tab): Close All without saving before blaming the second project.

---

## 16. `TypeInfo(T)^.Name` inside a generic method → E2018 Record, object or class type required

```pascal
class procedure THorseGrpc.RegisterService<T: IInvokable>(const AImpl: T);
begin
  raise Exception.CreateFmt('T=%s', [string(TypeInfo(T)^.Name)]);   // E2018
end;
```

**Cause.** Inside a generic body, `TypeInfo(T)` returns the intrinsic result as untyped `Pointer` (not `PTypeInfo`) because the compiler has to plug in a different type at each instantiation. `^` on an untyped pointer isn't legal — the compiler needs a record/object/class type on the left to know the field layout.

**The cascade is the tell.** A single E2018 like this often produces 5+ errors on later, unrelated lines (E2029 "END expected", E2066 "Missing operator or semicolon", E2037 "Declaration differs", E2003 "Undeclared identifier" on class vars). The parser lost sync at the E2018 and can no longer match `begin`/`end`. Fix the E2018 first and the cascade disappears.

**Fixes** (in order of preference):

```pascal
// Best: use the RTTI type object's Name property — string, no deref needed
LRttiType := LCtx.GetType(TypeInfo(T));
raise Exception.CreateFmt('T=%s', [LRttiType.Name]);

// Also works: explicit PTypeInfo cast tells the compiler the record layout
raise Exception.CreateFmt('T=%s', [string(PTypeInfo(TypeInfo(T))^.Name)]);

// Often you don't need the name at all — `LCtx.GetType(TypeInfo(T)) as TRttiSomething`
// raises EInvalidCast on mismatch with a helpful message. Drop the nil-check
// and the T-name-in-error entirely.
```

**Related:** classic-RTTI code that uses `TypeInfo(SomeSpecificType)^.Name` (non-generic) works fine — the compiler knows the type at parse. This is specific to generics where T is only bound at instantiation.

**Discovered:** 2026-08-10 during M4c `RegisterService<T: IInvokable>` implementation — 11 cascade errors from one E2018.

---

## 15. `shr` on a signed integer is LOGICAL, not arithmetic — silently wrong

**Symptom**: bit-twiddling code that "should" produce a sign-extended mask instead produces `1` for any negative input. Tests round-trip fine for positive values, fail on negative.

Common surfaces:
- **ZigZag encoding** (protobuf sint32/sint64) — formula `(n shl 1) xor (n sar N-1)` needs arithmetic shift; Delphi's `shr` breaks it for negatives
- **Sign-extending narrower types to wider** — `Int32(x) shr 31` doesn't give a sign mask
- **Ports of C code using `>>` on signed integers** — C's `>>` is IMPLEMENTATION-DEFINED but on every mainstream compiler (GCC, MSVC, Clang) is arithmetic. Pascal is not.

**Anti-pattern (silently wrong)**:
```pascal
function ZigZagEncode32(AValue: Int32): UInt32;
begin
  // Assumes shr is arithmetic — WRONG on Delphi (and FPC in mode Delphi)
  Result := UInt32((AValue shl 1) xor (AValue shr 31));
end;
```

Test: `ZigZagEncode32(-1)` returns `$FFFFFFFF` (correct answer is `1`). Positive values encode correctly, so tests that only cover 0 and positive won't catch this.

**Fix — build the sign mask explicitly**:
```pascal
function ZigZagEncode32(AValue: Int32): UInt32;
var LSignMask: UInt32;
begin
  if AValue < 0 then LSignMask := UInt32($FFFFFFFF) else LSignMask := 0;
  Result := (UInt32(AValue) shl 1) xor LSignMask;
end;
```

Same pattern for 64-bit: `if AValue < 0 then LSignMask := UInt64($FFFFFFFFFFFFFFFF) else LSignMask := 0;`

**Alternative — `System.Math.SarLongint`** (Delphi has this since XE):
```pascal
uses System.Math;
// ...
Result := UInt32((AValue shl 1) xor UInt32(SarLongint(AValue, 31)));
```
`SarLongint` (and `SarSmallint`) do arithmetic shift-right. FPC's Math unit also exports these. Cleaner if the unit already uses Math; the explicit-if pattern is more explicit if not.

**Rules to internalise**:
- `shr` on ANY Delphi/FPC integer is logical (zero-fill), regardless of signed vs unsigned
- Test your bit-twiddling with negative inputs, zero, MaxInt, and Low(IntXX) — not just positive
- When porting C code with `>>`, examine every occurrence: if it's on a signed integer and the result matters for negatives, replace with `SarLongint` / `SarInt64` or the explicit sign-mask pattern

**Reference**: `patches/Delphi-nghttp2/src/Nghttp2.Protobuf.pas` `ZigZagEncode32/64` (2026-08-07 fix) — first shipped with the wrong pattern, caught by `Nghttp2ProtobufTests.dpr` TestZigZag §01 (6 of 42 tests failed with `ZigZagEncode32(-1) = 1` mismatch). Fixed by switching to the explicit sign-mask pattern.

---

## 14. Custom attribute not resolved → W1074 Unknown custom attribute

**Warning line reads:**
```
[dcc32 Warning] SomeConsumer.pas(N): W1074 Unknown custom attribute
```
appearing at EVERY `[YourAttr]` use-site in the consumer unit.

**Why this matters more than a "warning" implies**: the code compiles, but Delphi did NOT emit the attribute into the class's RTTI. At runtime, `TRttiProperty.GetAttributes` returns an empty array — every attribute-driven serializer/dispatcher (protobuf codec, DI container, ORM, etc.) sees zero fields and silently misbehaves.

### 14a. ROOT CAUSE (most common) — using `[Name]` when the class is `TNameAttribute`

**Delphi strips ONLY the `Attribute` suffix from attribute-class names — NOT the `T` prefix.**

If your class is `TGrpcMessageAttribute`, Delphi accepts these attribute forms:
- `[TGrpcMessage]` — **correct** (Attribute suffix stripped, T kept)
- `[TGrpcMessageAttribute]` — also correct (full class name)

Delphi does NOT accept:
- `[GrpcMessage]` — **W1074** (Delphi doesn't infer T prefix)
- `[GrpcMessageAttribute]` — **W1074** (still missing T)

**Anti-pattern (breaks — W1074 at every use site):**
```pascal
// Declaration
type
  TGrpcMessageAttribute = class(TCustomAttribute) end;

// Usage — WRONG
[GrpcMessage]
TUserMessage = class
  ...
end;
```

**Fix option 1 — use the T-prefixed form at the call site (recommended):**
```pascal
[TGrpcMessage]
TUserMessage = class
  ...
end;
```

**Fix option 2 — drop the T from the class name (unusual for Delphi):**
```pascal
type
  GrpcMessageAttribute = class(TCustomAttribute) end;  // no T prefix

// Then [GrpcMessage] resolves
```

Delphi conventions favour `T`-prefixed classes, so option 1 is idiomatic. Some other-language communities (Java-style `@GrpcMessage`) prefer option 2 for aesthetic parity.

**Reference**: `patches/Delphi-nghttp2/src/Nghttp2.Protobuf.pas` + `tests/Nghttp2ProtobufTests.dpr` — the M1b fix (2026-08-07) uses option 1 (`[TGrpcMessage]`, `[TProtoMember(N)]`).

### 14b. Historic red herrings that DIDN'T fix this (for future debugging efficiency)

While debugging W1074 on 2026-08-07, these hypotheses were tried and did NOT fix it — save yourself the time:

- **Adding `end` to empty-body attribute class** (`class(TCustomAttribute) end;` vs `class(TCustomAttribute);`) — doesn't affect W1074 on the CONSUMER side. Both forms declare a valid class.
- **Adding `{$M+}` at the declaring unit's top** — doesn't affect W1074 on the CONSUMER side. `TCustomAttribute` descendants are always discoverable regardless of `{$M+}` scope.
- **Adding explicit `constructor Create;` to empty attributes** — doesn't help. Inherited `TCustomAttribute.Create` is sufficient for `[TAttr]` resolution.
- **Adding `System.Rtti` to the consumer's uses clause** — doesn't help. `TCustomAttribute` is in `System`, not `System.Rtti`.

The ONE thing that fixes W1074 is fixing the name at the call site — see 14a.

**Full rule** — see `delphi-standards` SKILL §11.

---

## 13. Backtick or `{$directive}` inside a `{ }` block comment → E2038

**Error line reads something like:**
```
[dcc32 Error] SomeUnit.pas(113): E2038 Illegal character in input file: '`' (#$60)
[dcc32 Error] SomeUnit.pas(114): E2038 Illegal character in input file: '`' (#$60)
```

**Root cause**: `{ }` block comments **do not nest** in Delphi. The `}` at the end of a `{$M+}`, `{$IFDEF X}`, or any other directive/annotation INSIDE the comment terminates the outer block early. Everything after that closing brace becomes bare code, and any backticks in the prose ("markdown-style") become illegal characters.

**Asymmetry — only `}` is dangerous, not `{`**: inside a `{ ... }` block, the opening `{` is already consumed; further `{` characters are plain content (the scanner is in "seek `}`" mode). So `{ some text { more } tail }` closes at the FIRST `}` — leaving `{ some text { more }` as the comment and ` tail }` as code. The second `{` doesn't help; it's just part of the content. Rule: treat `{ ... }` as "everything up to the first `}`". Any literal `}`, any directive ending in `}`, any example HTML snippet, any brace-containing identifier closes the comment.

**Anti-pattern (breaks)**:
```pascal
{ Callers MUST enable `{$M+}` and put fields in `published`.
  Raises EProtoRttiError if `[ProtoMember]` is missing. }
class function GetTypeInfo(AClass: TClass): TProtoTypeInfo;
```

The `}` in `{$M+}` (line 1) closes the outer comment. The `` `published` `` backticks and the `[ProtoMember]` text become code → E2038 on the backticks, likely followed by cascade errors.

**Fix — three options**:

1. **Use `(* *)` block comments** — they're closed only by `*)`, not by `}`:
   ```pascal
   (* Callers MUST enable {$M+} and put fields in published.
      Raises EProtoRttiError if [ProtoMember] is missing. *)
   ```
2. **Use `//` line comments** — end at newline, always safe:
   ```pascal
   // Callers MUST enable {$M+} and put fields in published.
   // Raises EProtoRttiError if [ProtoMember] is missing.
   ```
3. **Remove backticks + directive fragments from prose**:
   ```pascal
   { Callers MUST enable the M+ directive and put fields in published.
     Raises EProtoRttiError if the ProtoMember attribute is missing. }
   ```

**Anti-anti-pattern warning**: backticks are ILLEGAL Delphi source characters period. Even inside a well-formed comment, backticks are technically "safe" only because the comment shields them. If the comment ever breaks (edited later, wrapped differently), the backticks become E2038 errors. **Just don't use backticks in Pascal source.** Use `TSomeClass` or 'quoted' or plain prose for doc references.

**Reference memory**: `feedback_delphi_brace_comment_nesting.md` — the original workspace hit.
**Real-world hit**: `patches/Delphi-nghttp2/src/Nghttp2.Protobuf.Rtti.pas` lines 111-114 (2026-08-07), fixed by switching the block to `(* *)`.

**Full rule** — see `delphi-standards` SKILL §10.

---

## 1. `Assigned()` on a property getter

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2036 Variable required
```

**Root cause**: `Assigned()` is a Delphi intrinsic that requires an *lvalue* (variable, field, `Self`, class var). Property getters compute and return a value — that's an *rvalue*. Even when the returned value is a pointer, the compiler refuses.

**Fix**: use `<> nil` comparison for anything that isn't obviously a plain field.

```pascal
// WRONG — property getters
if Assigned(Req.RawWebRequest) then ...       // E2036
if Assigned(AHorseRes.ContentStream) then ... // E2036

// RIGHT
if Req.RawWebRequest <> nil then ...
if AHorseRes.ContentStream <> nil then ...

// STILL OK — plain field/class-var
if Assigned(FStream) then ...     // FStream is a field
if Assigned(FServer) then ...     // class var
if Assigned(FOnRequest) then ...  // method-pointer field
```

**It CASCADES, and the follow-on errors name innocent lines.** Hit inside an
anonymous method, one E2036 produced two bogus
`E2250 There is no overloaded version of 'Get' that can be called with these
arguments` on the `THorse.Get('/ping', ...)` registrations *below* it — route
registrations that were correct and had compiled before:

```
HorseCSDrainTest.dpr(223) Error: E2036 Variable required
HorseCSDrainTest.dpr(245) Error: E2250 There is no overloaded version of 'Get' ...
HorseCSDrainTest.dpr(255) Error: E2250 There is no overloaded version of 'Get' ...
```

Fixing line 223 alone cleared all three. Diagnose the FIRST error and rebuild
before believing anything about the rest — chasing the E2250s would have meant
rewriting working callback signatures.

**Safe default**: reach for `<> nil` first; use `Assigned()` only for local vars and known plain fields.

---

## 2. Class procedure assigned to `procedure of object`

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2009 Incompatible types: 'method pointer and regular procedure'
```

**Root cause**: `class procedure X.Y` and `procedure of object` are distinct method-pointer types even though both are TMethod-shaped internally — the first has implicit `Self` = `TClass`, the second has implicit `Self` = `TObject`. The compiler refuses to unify them.

**Fix**: introduce a plain unit-scope trampoline procedure that forwards to the class method.

```pascal
// WRONG
type TCallback = procedure(X: Integer) of object;
class procedure TFoo.Handle(X: Integer);

var CB: TCallback;
CB := TFoo.Handle;   // E2009

// RIGHT
type TCallback = procedure(X: Integer);   // plain proc, not "of object"

procedure HandleTrampoline(X: Integer);
begin
  TFoo.Handle(X);
end;

var CB: TCallback;
CB := HandleTrampoline;   // compiles
```

Or use `static` on the class method so it's typed as a plain procedure directly:
```pascal
class procedure TFoo.Handle(X: Integer); static;   // no implicit Self
```

---

## 3. Class procedure assigned to plain `procedure` type

**Symptom**: mirror of §2 — the same E2009 but wearing:
```
E2009 Incompatible types: 'regular procedure and method pointer'
```

**Root cause**: same as §2 from the other direction. Any non-`static` class method is a method pointer (with `Self` = `TClass`), incompatible with a plain-proc type.

**Fix**: either add `static;` to the class method, or wrap in a unit-scope trampoline that forwards.

**Also watch for**: `Server.OnRequest := SomeInstance.Method` when `OnRequest` is a plain `procedure` type — same failure. Move the state-dependent logic into a class method with `class var` access, and use plain-proc trampolines only at the API boundary.

---

## 4. `THorseResponse.Create` with no arguments

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2035 Not enough actual parameters
```

**Root cause**: `THorseResponse` in Horse 3.3.0 has only one constructor:
```pascal
constructor Create(const AWebResponse: TWebResponse);   // (or TResponse on FPC)
```
It has no parameterless overload (`THorseRequest` does, added in the same 3.3.0 sync — the asymmetry is easy to miss).

**Fix**: pass `nil` from context pools; the bridge injects a real `TWebResponse` later via `SetCSRawWebResponse`.

```pascal
constructor THorseContext.Create;
begin
  inherited Create;
  FRequest  := THorseRequest.Create;         // no-arg overload exists
  FResponse := THorseResponse.Create(nil);   // MUST pass nil
end;
```

This matches the CrossSocket pool idiom (`patches/horse-provider-crosssocket/src/Horse.Provider.CrossSocket.Pool.pas`).

---

## 5. `mtOptions` or other assumed-but-missing enum member

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2003 Undeclared identifier: 'mtOptions'
```

**Root cause**: `Horse.Commons.TMethodType` = `(mtAny, mtGet, mtPut, mtPost, mtHead, mtDelete, mtPatch, mtQuery)`. There is **no `mtOptions`** — Horse doesn't route by OPTIONS through the enum. Horse.CORS middleware intercepts OPTIONS preflight via string comparison and raises `EHorseCallbackInterrupted` after sending 204.

**Fix**: map OPTIONS to `mtAny` in the request bridge. Horse.CORS still gets to run.

```pascal
if      SameText(LMethod, 'GET')     then LMethodType := mtGet
else if SameText(LMethod, 'POST')    then LMethodType := mtPost
// ... other methods ...
else                                      LMethodType := mtAny;   // covers OPTIONS
```

**General rule**: never assume an enum has an obvious member. Grep the actual declaration:
```bash
grep -A5 "TypeName\s*=\s*(" horse/src/Horse.Commons.pas
```

---

## 6. Pointer type `Pxxx` missing declaration

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2003 Undeclared identifier: 'Pnghttp2_data_source'
[dcc32 Error] Unit.pas(NNN): E2017 Pointer type required
```

**Root cause**: declaring the record type `Txxx` doesn't implicitly create the pointer type `Pxxx`. If you cast `Pxxx(somePointer)` anywhere in code, `Pxxx` must exist as a distinct type.

**Fix**: declare `Pxxx = ^Txxx;` BEFORE the record. Convention for FFI units — declare the pointer form even for record types you might only reference by name, since callback trampolines commonly need to cast `source: Pointer` back to the record pointer.

```pascal
type
  // WRONG — only the record, not the pointer
  Tnghttp2_data_source = record ... end;
  
  // RIGHT — declare pointer type too
  Pnghttp2_data_source = ^Tnghttp2_data_source;
  Tnghttp2_data_source = record ... end;
```

**Sanity script** for any FFI unit:
```bash
# Every Pxxx used in the codebase should be declared as ^Txxx somewhere
comm -23 \
  <(grep -rhoE 'Pnghttp2_[a-z_]+' *.pas | sort -u) \
  <(grep -oE '^\s*Pnghttp2_[a-z_]+\s*=\s*\^' Native.pas | awk '{print $1}' | sort -u)
```

Any output is a missing declaration.

---

## 7. Interface implementation missing a method

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2291 Missing implementation of interface method IXxx.MethodName
```

**Root cause**: the interface declares a method your class doesn't implement. Common when you follow an example (guide, sample code) that omits an interface method — the *actual* interface declaration is authoritative.

**Fix**: `grep -A30` the interface definition, cross-check every `function`/`procedure` against your impl.

```bash
awk '/IHorseRawRequest = interface/,/^  end;/' \
  horse/src/Horse.Provider.RawInterfaces.pas | \
  grep -E "^\s*(function|procedure)"
```

Then implement any that's missing. **Don't trust example code** in design guides for interface-completeness — they're prose summaries, not enumerations.

**Common example**: the `building-a-new-provider.md` guide historically omitted `PopulateHeaders` from its `IHorseRawRequest` sample block.

---

## 8. sed/awk text-processing anchors silently no-op on Windows files

**Symptom**: script exits 0, post-check says "N mentions inserted", but eyeballing the diff shows only some hooks landed. Silent failure of specific anchors.

**Root cause 1 — CRLF line endings**: files committed from Windows have `\r\n`. Anchors using `$` (end-of-line) match immediately *before* the `\n`, but the `\r` sits at that position:
```
{$IF DEFINED(FPC)}\r\n
                 ^^-- $ matches here, but the character before is \r not }
```
Regex `/^\{\$IF DEFINED\(FPC\)\}$/` doesn't match because `\r` sits between `}` and end-of-line.

**Root cause 2 — Multi-byte chars vs `.`**: em-dash `—` is U+2014 = 3 UTF-8 bytes (0xE2 0x80 0x94). `.` in awk/sed regex matches a *single* byte in the C locale. So `/^\{ Rule 2 . cross-platform/` fails against `{ Rule 2 — cross-platform` because `.` matches only 0xE2, leaving 0x80 0x94 unmatched.

**Fix** — normalise line endings at the top of the script:
```bash
HAD_CRLF=0
if head -1 "$TARGET" | grep -q $'\r'; then
  HAD_CRLF=1
  sed -i 's/\r$//' "$TARGET"
fi
# ... apply all hooks ...
if [[ "$HAD_CRLF" == "1" ]]; then
  sed -i 's/$/\r/' "$TARGET"   # restore
fi
```

And use `.*` (not `.`) around multi-byte characters:
```bash
# WRONG
awk '/^\{ Rule 2 . cross-platform/ { ... }'
# RIGHT
awk '/^\{ Rule 2 .* cross-platform/ { ... }'
```

**Post-check pattern**: don't trust "N > threshold" as validation. Use sentinel-based checks — one sentinel string per hook, `grep -qF` each, restore backup on any miss.

---

## 9. Delphi Linux (64-bit): `Pointer(x)` where `x` is `UInt64` / `NativeUInt` / `THandle`

**Symptom**:
```
[DCC Error] Unit.pas(NNN): E2010 Incompatible types: 'UInt64' and 'Pointer'
```

Fires ONLY on the Linux cross-compile target. The same code compiles cleanly on Delphi Win32 and Win64.

**Root cause**: on Delphi 64-bit Linux, `THandle = UInt64` and `Pointer = UInt64` — the bit representations are identical, but the type system refuses to convert between them directly, EVEN through a `NativeUInt` intermediate. `Pointer` is a distinct type that accepts casts only to/from other **pointer types** (`PByte`, `PAnsiChar`, `PObject`, etc.), never from arbitrary ordinal types. Windows compilers accept the direct cast as a historical concession, but the Linux compiler is stricter.

**Fix**: **Do NOT use `Posix.Dlfcn` directly.** Use `System.SysUtils`'s cross-platform DLL wrappers — `SafeLoadLibrary`, `GetProcAddress`, `FreeLibrary` — which work on Windows AND Linux AND macOS without any per-platform type acrobatics. Every cast-based workaround around `Posix.Dlfcn` fails:

- `Pointer(x)` / `Pointer(NativeUInt(x))` — E2010
- `PPointer(@x)^` — E2010 via `inline` propagation
- `Move(x, result, SizeOf(result))` — E2010 (even non-inline)
- `type TDllHandle = Pointer` on POSIX + direct assignment — E2010 (because `Posix.Dlfcn` declares dlopen/dlsym with some type wrinkle that doesn't unify with plain `Pointer` on Delphi Linux)

The clean solution:

```pascal
uses
{$IF DEFINED(FPC)}
  SysUtils, {$IFDEF MSWINDOWS}Windows{$ELSE}DynLibs{$ENDIF};
{$ELSE}
  { Delphi (all targets — Windows, Linux, macOS): everything we need is in
    System.SysUtils. NO Posix.Dlfcn, NO Winapi.Windows for DLL loading. }
  System.SysUtils;
{$IFEND}

type
  TDllHandle = HMODULE;    // native handle type — THandle on Win, NativeUInt on POSIX

const
  HANDLE_ZERO: TDllHandle = 0;    // matches both platforms (ordinal 0)

function DoLoadLib(const AName: string): TDllHandle;
begin
  Result := SafeLoadLibrary(AName);   // works on Windows AND POSIX
end;

function DoGetSym(ALib: TDllHandle; const AName: string): Pointer;
begin
  Result := GetProcAddress(ALib, PAnsiChar(AnsiString(AName)));   // cross-platform
end;

procedure DoUnloadLib(ALib: TDllHandle);
begin
  if ALib = HANDLE_ZERO then Exit;
  FreeLibrary(ALib);   // cross-platform
end;
```

**Why other approaches fail:** direct `Posix.Dlfcn.dlopen` has a declared return type on Delphi Linux that doesn't cleanly unify with `Pointer` OR `THandle` under the compiler's type check — even though it's obviously pointer-sized. The system's own `SafeLoadLibrary` wrapper handles the impedance mismatch internally.

```pascal
// Type alias — declare ONCE, matches the FFI's expected type per platform
{$IF DEFINED(MSWINDOWS)}
type
  TDllHandle = THandle;      // LoadLibrary/GetProcAddress/FreeLibrary use this
const
  HANDLE_ZERO: TDllHandle = 0;
{$ELSE}
type
  TDllHandle = Pointer;      // dlopen/dlsym/dlclose use this
const
  HANDLE_ZERO: TDllHandle = nil;
{$IFEND}

// Storage vars: use TDllHandle, not THandle
var
  GLibSSL:    TDllHandle;
  GLibCrypto: TDllHandle;

// Helpers: use TDllHandle everywhere → zero casts at call sites
function DoLoadLib(const AName: string): TDllHandle;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := LoadLibrary(PChar(AName));       // returns THandle = TDllHandle
{$ELSE}
  Result := dlopen(PAnsiChar(AnsiString(AName)), RTLD_LAZY or RTLD_LOCAL);
                                             // returns Pointer = TDllHandle
{$IFEND}
end;

// Comparisons — use HANDLE_ZERO, not literal 0 (0 doesn't compile against Pointer on POSIX)
if GLibSSL = HANDLE_ZERO then ...
GLibSSL := HANDLE_ZERO;
```

**Why this is the ONLY reliable fix**: Delphi Linux's type system aggressively rejects cross-category conversions (Pointer ↔ ordinal) at every layer — direct cast, intermediate cast, memory reinterpret, `Move`. Trying to defeat that with clever code fails. The type alias sidesteps the problem entirely: on POSIX, the handle IS a Pointer, so no conversion is ever attempted; on Windows, it IS a THandle, matching the WinAPI signature. Compile-time cost: zero. Runtime cost: zero. Cognitive cost: the caller has to use `HANDLE_ZERO` instead of `0` for the "unloaded" comparison.

**Where it typically hits**: `dlopen`/`dlsym`/`dlclose` FFI wrappers, `LoadLibrary`/`GetProcAddress` porting, custom thread-primitive wrappers. Anywhere a `THandle` needs to cross into an FFI signature that takes `Pointer`.

---

## 10. Delphi POSIX: `setsockopt(sock, level, name, @value, sizeof)` fails

**Symptom**:
```
[DCC Error] Unit.pas(NNN): E2036 Variable required
```

At a `setsockopt` (or `getsockopt`) call site that works cleanly on Delphi Win32/Win64. Only fires on Delphi Linux / Delphi macOS cross-compile.

**Root cause**: signature difference between Winsock and Posix.SysSocket. Winsock's `setsockopt` takes the option value as `PAnsiChar` (a pointer), so `@LReuse` is correct. Posix.SysSocket declares it with `const option_value` — an **untyped const parameter** that wants the VARIABLE itself, not its address. Passing `@LReuse` (a pointer) triggers "Variable required" because the compiler expects an lvalue.

**Fix**: use platform-specific branches. Pass the pointer on Windows, pass the variable directly on POSIX:

```pascal
LReuse := 1;
{$IFDEF MSWINDOWS}
setsockopt(LSock, SOL_SOCKET, SO_REUSEADDR, @LReuse, SizeOf(LReuse));
{$ELSE}
setsockopt(LSock, SOL_SOCKET, SO_REUSEADDR, LReuse, SizeOf(LReuse));
{$ENDIF}
```

If the file already has a `{$IFDEF MSWINDOWS} / {$ELSE}` block for socket code (as is common), just make sure the POSIX branch drops the `@`.

**Related**: `getsockopt`, `send`/`recv` flags parameter (also `const` on POSIX in some overloads). Any Winsock↔Posix.SysSocket function that takes an option-value or flags argument.

---

## 11. `TComponent` / `TStream` / `TStrings` etc. used in interface declaration → E2003

**Symptom**:
```
[dcc32 Error] Unit.pas(NNN): E2003 Undeclared identifier: 'TComponent'
[dcc32 Error] Unit.pas(MMM): E2005 'TComponent' is not a type identifier
```

Where the identifier is a standard Delphi RTL type: `TComponent`, `TStream`, `TStrings`, `TDateTime`, `TNotifyEvent`, etc.

**Root cause**: the type is used in a public method signature, class field, property declaration, or public constant in the `interface` section — but its declaring unit is in the `implementation` uses clause (or missing entirely). Delphi requires every type used at interface-visibility to have its unit in the interface uses.

Common trap: writing implementation code first (which works with unit in implementation uses), then later adding a constructor override or a class field of type `TComponent` in the interface section — now `implementation`-scoped visibility isn't enough.

**Fix**: move the required unit to the `interface` uses clause. Which unit contains which type:

| Type | Unit (Delphi) | Unit (FPC) |
|---|---|---|
| `TComponent`, `TStream`, `TStrings`, `TStringList`, `TNotifyEvent`, `TThread` | `System.Classes` | `Classes` |
| `TDateTime`, `Exception`, `TObject`, `Format` | `System.SysUtils` (usually auto-included via `System`) | `SysUtils` |
| `TCriticalSection`, `TEvent` | `System.SyncObjs` | `SyncObjs` |
| `TList<T>`, `TDictionary<K,V>` | `System.Generics.Collections` | `Generics.Collections` |
| `GetCurrentProcessId`, `GetModuleName`, `HMODULE` | `Winapi.Windows` (Delphi Windows only) | `Windows` (FPC Windows only) |
| `TForm`, `TApplication` (VCL) | `Vcl.Forms` | (no FPC equivalent — use LCL) |
| `TService`, `TServiceApplication` | `Vcl.SvcMgr` | (no FPC equivalent) |

Example that fails:
```pascal
interface
uses SysUtils;   // TComponent NOT in here

type
  TMyService = class(THorseNghttp2Service)
    constructor Create(AOwner: TComponent); override;   // E2003 — TComponent unknown
  end;

implementation
uses Classes;   // too late — interface already failed
```

Fix:
```pascal
interface
uses SysUtils, Classes;   // TComponent visible here
type
  TMyService = class(THorseNghttp2Service)
    constructor Create(AOwner: TComponent); override;   // OK
  end;
```

---

## 12. Delphi service (`Vcl.SvcMgr`) crash at start = SCM error 1067 = exception 0x0EEDFADE

**Symptom**:

Event Viewer → Application log:
```
Faulting application name: MyService.exe
Faulting module name: KERNELBASE.dll
Exception code: 0x0EEDFADE
```

`sc start MyService` returns:
```
[SC] StartService FAILED 1067:
The process terminated unexpectedly.
```

Same exe runs fine as a console app (or the service was working previously) — only fails when SCM launches it.

**Root cause**: `0x0EEDFADE` is Embarcadero's magic exception code for an **uncaught Delphi language-level `Exception`**. The process gets past static-linking (DLLs load successfully) and starts executing Delphi code, but SOMETHING raises `Exception` before the SCM's `SetServiceStatus(SERVICE_RUNNING)` call, and the exception propagates out to KERNELBASE.

The classic trigger: calling **`THorse.Get(...)`** (or any Horse route-registration API) in a unit's `initialization` block. In a `Vcl.SvcMgr` app, unit initializers run **BEFORE** `Vcl.SvcMgr.Application.Initialize` — and Horse's singleton isn't ready to accept routes until Application.Initialize has set up its own state. `THorse.Get` raises an internal `Exception`; nothing catches it; process dies; SCM reports 1067.

**Confusingly**: this is NOT reported as a DLL-load failure (which would be `0xC0000135` STATUS_DLL_NOT_FOUND). The `0x0EEDFADE` code is the giveaway that the DLLs loaded fine and it's a Delphi Exception.

**Fix**: register routes AFTER `Application.Initialize` runs. Two safe places:

1. **Override the service class constructor** (fires from `Vcl.SvcMgr.Application.CreateForm`, which runs AFTER `Initialize`):
```pascal
type
  TMyHorseService = class(THorseNghttp2Service)
  public
    constructor Create(AOwner: TComponent); override;
  end;

constructor TMyHorseService.Create(AOwner: TComponent);
begin
  inherited;   // base class Create — Application already initialized by now
  THorse.Get('/ping', GetPing);   // safe
  THorse.Get('/status', GetStatus);
end;
```

2. **In the `.dfm`'s `OnCreate` handler**, if wired via the Object Inspector:
```
object MyHorseSvc: TMyHorseService
  OnCreate = ServiceCreate     // this line MUST be present in the DFM
  ...
end
```
```pascal
procedure TMyHorseService.ServiceCreate(Sender: TObject);
begin
  THorse.Get('/ping', GetPing);
end;
```

Warning about approach 2: Delphi's form designer sometimes strips `OnCreate` bindings during unrelated edits. Approach 1 (constructor override) is more robust — you cannot accidentally "unwire" a constructor in the designer.

**Definitely WRONG (will crash 1067 every time)**:
```pascal
implementation

procedure GetPing(...); begin ... end;

initialization
  THorse.Get('/ping', GetPing);   // WRONG — fires before Application.Initialize
end.
```

**Second cause, same signature — missing `GetServiceController` (SVC-CTRL-1, hit 2026-10-09).** `TService.GetServiceController` is **abstract**. `TService.Main` calls it on the thread the SCM creates for `ServiceMain` — after `Application.Run`, before `OnStart` — so a descendant without the override raises `EAbstractError` on a thread Delphi never wrapped: process dies, 0x0EEDFADE in KERNELBASE.dll, SCM 1067, and **no** `try/except` in your service or `.dpr` logs anything. Tell-tale in a diagnostic log: the last line is "Application.Run (StartServiceCtrlDispatcher)" and `OnStart` never logs entry. `THorseMormotService` implements it since horse-provider-mormot **v1.0.17** (SVC-CTRL-2: a unit-level instance variable set in `Create` + a `stdcall` forwarder; validated with a sample that declares no override). Since 2026-10-12 every provider base implements it: `THorseCrossSocketService` (v1.0.29), `THorseNghttp2Service` (1.12.0), `THorseICSService` (v1.0.13). A service on an OLDER base, or directly on `TService`, **must** declare it itself:
```pascal
type
  TMyService = class(THorseMormotService)
  public
    function GetServiceController: TServiceController; override;
  end;
var
  MyService: TMyService;            // the instance Application.CreateForm fills

implementation

procedure ServiceController(CtrlCode: DWord); stdcall;
begin
  MyService.Controller(CtrlCode);
end;

function TMyService.GetServiceController: TServiceController;
begin
  Result := ServiceController;
end;
```
The IDE's File → New → Service Application template writes this pair for you; it gets lost when a service unit is hand-rewritten (the mORMot test sample lost it in a diagnostics rewrite and could never start; IDE `__history` still had it). Grep any service unit for `GetServiceController` before the first `sc start`. **Fix VALIDATED 2026-10-09:** with the pair restored the mORMot service went START_PENDING -> RUNNING, the diag log reached "MyStart entered" -> "THorse.Listen returned", and port 9010 listened under the service PID. The nghttp2 `samples/service/DemoService.pas` lacks it too (its `__history` ~2~ had it).

**Diagnostic**: if you see 1067 on service start, always check Event Viewer FIRST for the exception code:
- `0x0EEDFADE` → Delphi Exception at start → check initialization blocks + constructor bodies
- `0xC0000135` → STATUS_DLL_NOT_FOUND → check the exe's folder + `SysWOW64` for missing DLLs (nghttp2.dll, libssl-3.dll, VC++ runtime)
- `0xC0000139` → STATUS_ENTRYPOINT_NOT_FOUND → wrong DLL version (e.g. loading old libssl-1_1.dll from `SysWOW64` instead of local libssl-3.dll)

---

## Scope boundary — compile-time vs runtime

---

## 19. FPC 3.2.2: instantiating a global generic with a type parameter from an enclosing generic → "Global Generic template references static symtable"

**Error line reads:**
```
Horse.JsonRpc.Rtti.pas(346,4) Error: Global Generic template references static symtable
Horse.JsonRpc.Rtti.pas(402,4) Error: Global Generic template references static symtable
```
(Usually reported at the method's closing `end;`, not the actual offending line.)

**Root cause.** FPC 3.2.2 cannot instantiate a *global* generic template using a type parameter `T` that comes from a *local* (static) symbol table — either the enclosing generic class's type parameter, or the current generic method's type parameter. Two common surfaces:

```pascal
// BREAKS on FPC 3.2.2 — TValue.From<T> is a global template; T comes from
// the containing class THorseJsonRpcInvokable<T>
function THorseJsonRpcInvokable<T>.Invoke(...);
begin
  LResult := FMethod.Invoke(TValue.From<T>(FIntf), LArgs);  // Error here
end;

// BREAKS on FPC 3.2.2 — THorseJsonRpcInvokable<T> is a global template; T
// comes from the containing method RegisterService<T>
class procedure THorseJsonRpcRtti.RegisterService<T>(...);
begin
  LWrapper := THorseJsonRpcInvokable<T>.Create(...);         // Error here
end;
```

FPC trunk (3.3.1+) handles this correctly. The error is FPC-specific; Delphi compiles both patterns with no warnings.

**Fix: remove the generic parameter from the holder class; store type info explicitly.**

Replace `FIntf: T` + `TValue.From<T>(FIntf)` with `FIntf: IInvokable` + `FIntfTypeInfo: PTypeInfo` + `TValue.Make(@FIntf, FIntfTypeInfo, LIntfVal)`. The `TValue.Make` approach works because:
- `TValue.Make` is NOT a generic method — no "global template" instantiation
- `TypeInfo(T)` is a compiler intrinsic resolved at the CALL SITE, not a generic template instantiation — FPC 3.2.2 accepts it inside a generic method

```pascal
// WRONG — generic class, two FPC 3.2.2 errors
THorseJsonRpcInvokable<T: IInvokable> = class(THorseJsonRpcMethod)
strict private
  FIntf: T;
public
  ...
  function Invoke(...): TJsonNode; override;
end;

function THorseJsonRpcInvokable<T>.Invoke(...): TJsonNode;
begin
  LResult := FMethod.Invoke(TValue.From<T>(FIntf), LArgs);   // error
end;

class procedure THorseJsonRpcRtti.RegisterService<T>(...);
var LWrapper: THorseJsonRpcInvokable<T>;   // error
begin
  LWrapper := THorseJsonRpcInvokable<T>.Create(AImpl, ...);  // error
end;

// RIGHT — non-generic class, TypeInfo stored explicitly
THorseJsonRpcInvokable = class(THorseJsonRpcMethod)
strict private
  FIntf: IInvokable;
  FIntfTypeInfo: PTypeInfo;
public
  constructor Create(const AIntf: IInvokable; const AIntfTypeInfo: PTypeInfo; ...);
  function Invoke(...): TJsonNode; override;
end;

function THorseJsonRpcInvokable.Invoke(...): TJsonNode;
var LIntfVal: TValue;
begin
  TValue.Make(@FIntf, FIntfTypeInfo, LIntfVal);               // OK — not generic
  LResult := FMethod.Invoke(LIntfVal, LArgs);
end;

class procedure THorseJsonRpcRtti.RegisterService<T>(...);
var LWrapper: THorseJsonRpcInvokable;                          // OK — not generic
begin
  LWrapper := THorseJsonRpcInvokable.Create(IInvokable(AImpl), TypeInfo(T), ...);
end;
```

**Why `TValue.Make` with `TypeInfo(T)` satisfies FPC's Invoke type check**: FPC validates that the `TValue` passed as `Self` to Invoke carries the TypeInfo of the *declaring* interface (ICalculator, not IUnknown). `TValue.Make(@FIntf, TypeInfo(ICalculator), ...)` builds exactly that — a TValue typed as ICalculator, holding the actual ICalculator pointer — without any generic instantiation.

**Reference**: `patches/horse-jsonrpc/src/Horse.JsonRpc.Rtti.pas` — discovered 2026-11-13, first FPC build. Same class of fix as `FIX-GRPC-FPC-INVOKE-1` in `Nghttp2.Grpc.Registry.pas`. Cross-reference: `delphi-fpc-compat` §20.

---

This skill covers failures the **compiler** reports. For failures that only appear at **run time** —
SIGSEGV, nil RTTI lookups, `EInvocationError`, VMT/interface dispatch, thread-driver errors, stale
binaries — use `delphi-fpc-debugging`, which carries the GDB evidence-chain methodology
(backtrace → disassembly → registers → VMT → return value → source).

---

## Meta — adding new entries

1. Fresh compile error survives 5+ minutes of investigation → add here
2. Copy the exact error message text (compilers version their messages carefully; searchers grep on strings)
3. Root-cause explanation must reveal WHY the fix works, not just WHAT to type
4. Fix code should be minimal, before/after paired
5. Add the entry at the TOP of the numbered list (newest failures most likely to be needed)
6. Update the Index accordingly

This file is grep-first, read-linear-second. Optimise for both.
