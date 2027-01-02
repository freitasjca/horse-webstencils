unit Horse.WebStencils;

{$IFDEF FPC}
  {$FATAL horse-webstencils requires Delphi RAD Studio 12.2 Athens Update 2 or newer - Web.Stencils is Delphi-only and has no FPC/Lazarus equivalent}
{$ENDIF}

// ============================================================================
//  Horse.WebStencils
//  Delphi WebStencils (Web.Stencils) template engine integration for Horse.
//
//  Requirements:
//    RAD Studio 12.2 Athens Update 2 or newer (Delphi 13 Florence also works).
//    Delphi Professional / Enterprise / Architect.  NOT Community Edition.
//    NOT compatible with FPC/Lazarus (Web.Stencils is Delphi-only).
//
//  Usage:
//    // Once, before THorse.Listen:
//    THorseWebStencilsView.ViewPath := TPath.Combine(AppPath, 'views');
//
//    // Inside a route handler:
//    THorseWebStencilsView.Render(Res, 'home');                              // no data
//    THorseWebStencilsView.Render(Res, 'users', LViewData, Req);             // with data
//    THorseWebStencilsView.Render(Res, 'admin', LViewData, Req, True, 'admin'); // logged-in
//
//  Template file resolution (@Import, @LayoutPage, @AddPage):
//    Every include goes through the processor's OnFile handler (DoOnFile),
//    which resolves names against ViewPath and either supplies the text or
//    raises EHorseException (500).  It never returns "not handled": WebStencils
//    would then open the file with its own loader, which has no containment
//    check.  Each Content call owns a private TWebStencilsEngine whose
//    RootDirectory = ViewPath.
//    To serve includes from elsewhere, assign your own AProcessor.OnFile in
//    OnProcessorConfigure or ABeforeRender; containment is then yours to enforce.
//
//  Per-request customisation (helpers, extra vars, event overrides):
//    Set the class-wide OnProcessorConfigure hook once; it is invoked on every
//    processor after the engine has been attached, OnFile, OnValue and
//    OnProcessorError have been wired, BEFORE Content is called.  Use it to:
//      * register custom helper methods globally
//        (see delphi-webstencils skill section 15 - note the double-checked
//        lock discipline there; TBindingMethodsFactory is a global registry)
//      * add per-request AddVar objects
//      * override OnValue / OnFile / OnError for this processor
//      * mutate LanguageId, DataVarDuplicates, DefaultFileExt
//
//  Per-call customisation (route-specific mutation):
//    Pass ABeforeRender to Render/Content for mutations scoped to this
//    render only.  Fires AFTER the class-level OnProcessorConfigure hook
//    (so route-local overrides win) and immediately before Content.  Typical
//    uses: route-specific AddVar bindings that would be wrong to install
//    globally, per-request processor property tweaks (e.g. LanguageId from
//    an Accept-Language header), temporary OnError overrides.
//
//  ViewData lifetime:
//    TDictionary<string, TObject> is owned by the caller.  Objects added to
//    it are bound with AddVar(..., Owned=False), so the processor never frees
//    them.  Free the dictionary AND any objects you created after Render returns.
// ============================================================================

interface

uses
  Horse.Request,
  Horse.Response,
  Horse.Exception,
  Horse.Commons,
  Web.Stencils,
  {$IF CompilerVersion >= 37.0}
  Web.HTTPApp,   // EWebSecurity (EWebNotAuthenticated + EWebNotAuthorized) in Delphi 13+
  {$IFEND}
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  System.Generics.Collections,
  System.TypInfo;

type
  THorseWebStencilsConfigureProc = reference to procedure(
    const AProcessor: TWebStencilsProcessor);

  // Lazy variable initializer — returns the view-model object on the first
  // template read of @AName.<anything>; cached by the processor for the
  // remaining template passes.  Same signature as Web.Stencils' native
  // TWebStencilsInitFunc; aliased here so callers don't have to reach into
  // Web.Stencils directly.  Works on Delphi 12.2+ (no compiler guard).
  THorseWebStencilsInitFunc = reference to function: TObject;

  {$IF CompilerVersion >= 37.0}
  // Delphi 13 Florence adds a 4th-parameter overload to TWebStencilsProcessor.AddVar
  // that accepts a lookup function. The lookup bypasses OnValue entirely — when
  // the template evaluates @name.prop, WebStencils calls this function directly
  // instead of walking RTTI or firing OnValue.
  //
  // This horse-level alias uses a simpler signature than D13's native
  // TWebStencilsLookupFunc: no TWebStencilsDataVar argument (its .Name is
  // captured as AName so the caller already knows which var is being queried).
  // The trampoline inside AddLookupVar adapts to D13's full signature.
  THorseWebStencilsLookupFunc = reference to function(
    const AName:     string;
    const APropName: string;
    var   AValue:    string): Boolean;
  {$IFEND}

  THorseWebStencilsView = class
  private
    class var FViewPath:               string;
    class var FDefaultExtension:       string;
    class var FOnProcessorConfigure:   THorseWebStencilsConfigureProc;
    class var FOnProcessorError:       TWebStencilsErrorEvent;
    class var FUnauthorizedViewName:   string;
    class var FDuplicateBehavior:      TWebStencilsDataVarDuplicates;
    class var FInstance:               THorseWebStencilsView;
    class procedure SetViewPath(const AValue: string); static;
    class procedure SetDefaultExtension(const AValue: string); static;
    class function  ResolveViewFile(const AViewName: string): string;
    class function  IsPathContained(const ABaseAbs, ACandidateAbs: string): Boolean;
    class function  TryRenderUnauthorizedView(const AResponse: THorseResponse;
      const ARequest: THorseRequest; const AStatus: THTTPStatus): Boolean;
    procedure DoOnFile(Sender: TObject; const AFilename: string;
      var AText: string; var AHandled: Boolean);
  public
    class constructor Create;
    class destructor  Destroy;

    class property ViewPath: string
      read  FViewPath
      write SetViewPath;

    class property DefaultExtension: string
      read  FDefaultExtension
      write SetDefaultExtension;

    class property OnProcessorConfigure: THorseWebStencilsConfigureProc
      read  FOnProcessorConfigure
      write FOnProcessorConfigure;

    // Class-wide handler for non-fatal template processing errors —
    // unresolved @variable, unresolved directive argument, etc.
    // When nil (the default) errors are silently inserted into the rendered
    // output as the literal unresolved name.  Assign to surface them:
    //
    //   THorseWebStencilsView.OnProcessorError := FMyApp.OnStencilsError;
    //
    // TWebStencilsErrorEvent is "procedure(Sender: TObject; AMessage: string)
    // of object" — assign a real instance method (not an anonymous method;
    // see delphi-pitfalls §20).  For anonymous-method style, use the
    // OnProcessorConfigure hook and assign directly to AProcessor.OnError
    // from within the closure.
    //
    // Fires BEFORE the class-level OnProcessorConfigure and per-call
    // ABeforeRender hooks, so either can override LProcessor.OnError for a
    // per-request policy.  Fires on whatever thread Content() runs on.
    class property OnProcessorError: TWebStencilsErrorEvent
      read  FOnProcessorError
      write FOnProcessorError;

    // Template name rendered when @LoginRequired triggers.  Default: 'unauthorized'.
    // If the file exists (resolved against ViewPath + DefaultExtension), Render
    // emits that HTML body with HTTP 401 (not logged in) or HTTP 403 (logged
    // in, but without the role @LoginRequired(role) asks for).  If the file is
    // missing or itself fails to render, Render falls through to the standard
    // EHorseException path (JSON error body — API-friendly default).
    class property UnauthorizedViewName: string
      read  FUnauthorizedViewName
      write FUnauthorizedViewName;

    // How the per-request processor responds when AddVar is called with a name
    // that is already registered on that processor.  Applies to every processor
    // created by Content().  Default: ddIgnore (the WebStencils native default
    // — the second registration is silently dropped).
    //
    // ddIgnore  — later AddVar call is a no-op for that name
    // ddReplace — later AddVar call replaces the previous binding
    // ddError   — later AddVar call raises an exception
    //
    // Set once at app startup; not thread-safe for concurrent writes.
    class property DuplicateBehavior: TWebStencilsDataVarDuplicates
      read  FDuplicateBehavior
      write FDuplicateBehavior;

    // Return True if AName is already registered on AProcessor (or on its
    // linked engine).  Call from inside an ABeforeRender closure to guard
    // duplicate AddVar calls when DuplicateBehavior = ddError.
    //
    // Returns False immediately when AProcessor is nil.
    class function HasVar(
      const AProcessor: TWebStencilsProcessor;
      const AName:      string): Boolean; static;

    // Register a lazy-constructed variable on the given processor.  Call
    // from inside an ABeforeRender closure (each per-request processor
    // gets its own lazy registration).
    //
    // AInitFunc runs on the FIRST template read of @AName.<prop>; the
    // returned object is cached on the processor's DataVars entry and
    // reused for the rest of the template.  If the template never reads
    // @AName, AInitFunc never fires — useful for expensive view-model
    // construction (DB fetches, I/O, computation) that should only happen
    // when the view actually needs it.
    //
    // AOwned=True (the default) means the processor frees the returned
    // object on processor destruction.  Pass False if your code retains
    // ownership of a cached object elsewhere.
    //
    // Resolution of @AName.<prop> after construction goes through
    // WebStencils' native GetObjectProperty + TValue.ToString(FormatSettings)
    // path — same as objects registered via AddVar.
    //
    // Delphi 13 Florence has an additional 4-arg overload of AddInitFunc
    // on TWebStencilsProcessor that accepts a TWebStencilsLookupFunc; that
    // variant is reachable directly via AProcessor.AddInitFunc(name, init,
    // owned, lookupFunc) — not wrapped here to keep the API surface narrow.
    //
    // Example (inside ABeforeRender):
    //   THorseWebStencilsView.AddInitVar(AProcessor, 'currentUser',
    //     function: TObject
    //     begin
    //       Result := UserRepository.FindById(SessionUserId);
    //     end);
    class procedure AddInitVar(
      const AProcessor: TWebStencilsProcessor;
      const AName:      string;
      const AInitFunc:  THorseWebStencilsInitFunc;
      const AOwned:     Boolean = True); static;

    // Register every public/published member of AModule that carries the
    // [WebStencilsVar] attribute on the given processor.
    //
    // Three member shapes are supported:
    //
    //   Field / property (tkClass, public or published):
    //     The object is read at call time and registered via AddVar.
    //     Nil values are silently skipped by the native engine.
    //     Ownership follows WebStencilsVar.WebStencilsOwned (default: False —
    //     the caller keeps ownership).
    //
    //   Method (public, no params, returns tkClass):
    //     Registered as a lazy AddInitFunc — the method is called the first
    //     time the template references @Name.<anything>.
    //     Ownership again follows WebStencilsVar.WebStencilsOwned.
    //
    // Module class requirements:
    //   - Annotated members must be public or published.
    //   - If using published, wrap the class in {$M+} ... {$M-} to suppress
    //     W1055 (see delphi-pitfalls §24).  Public fields work without it.
    //   - Members must be TObject descendants (tkClass kind).
    //
    // Example (inside ABeforeRender):
    //   THorseWebStencilsView.AddModule(AProcessor, LPageData);
    //
    // Available on Delphi 12.2 Athens Update 2 and later.
    class procedure AddModule(
      const AProcessor: TWebStencilsProcessor;
      AModule:          TObject); static;

    {$IF CompilerVersion >= 37.0}
    // Register class-level member whitelist for the given class.  All
    // TWebStencilsProcessor instances in the process share one IWhitelist
    // (declared on TWebStencilsProcessor as a class property, line 442 of
    // D13 Web.Stencils.pas) — call this ONCE at app startup, not per-request.
    //
    // AAllowedMembers — property / method names this template is permitted
    //                   to read on AClass.  Empty / nil means "no allow-list"
    //                   which, per the IWhitelist contract, means ALL members
    //                   remain readable (default-allow for the class).
    // ABlockedMembers — property / method names explicitly denied, regardless
    //                   of allow-list state.
    // AReset          — True: replace any existing entry for AClass with the
    //                   new config.  False: merge with existing entry.
    //
    // D13 ships defaults for TDataSet and TStrings; this call does not
    // touch them unless you pass AReset=True against those classes.
    // Unregistered classes get full default-allow access.
    //
    // Example (Delphi 13 only, at app startup):
    //   THorseWebStencilsView.AddWhitelistClass(TMyViewModel,
    //     ['Name', 'Email'], nil, True);
    //   // Template reading @vm.Password will see an empty / error value.
    //
    // Delphi 13 Florence (CompilerVersion >= 37.0) only.  Not available on
    // Delphi 12.2 — the Whitelist property itself does not exist on 12.2.
    class procedure AddWhitelistClass(
      const AClass:          TClass;
      const AAllowedMembers: TArray<string>;
      const ABlockedMembers: TArray<string>;
      const AReset:          Boolean = False); static;

    // Same as AddWhitelistClass but takes a PTypeInfo — use when the type
    // is not a class (e.g. a record registered via its TypeInfo).
    // Pass TypeInfo(TMyRecord) or TypeInfo(TMyInterface).
    class procedure AddWhitelistType(
      const ATypeInfo:       PTypeInfo;
      const AAllowedMembers: TArray<string>;
      const ABlockedMembers: TArray<string>;
      const AReset:          Boolean = False); static;

    // Same as AddWhitelistClass but takes a live TObject instance — the
    // whitelist entry is keyed on that exact object, not its class.
    class procedure AddWhitelistObject(
      const AObject:         TObject;
      const AAllowedMembers: TArray<string>;
      const ABlockedMembers: TArray<string>;
      const AReset:          Boolean = False); static;

    // Register a lookup-function-backed variable on the given processor.
    // Call from inside an ABeforeRender closure — the per-request processor
    // is the one that needs the binding.
    //
    // ALookup fires once for every @AName.<prop> read in the template.
    // Return True + set AValue when the prop is handled; return False to let
    // WebStencils report an error and render the literal "AName.prop".
    // This path bypasses OnValue (and our RTTI dispatch); use it when the
    // view model is not a TObject with published properties (external store,
    // dynamic key/value map, computed values, etc.).
    //
    // Example (inside ABeforeRender):
    //   THorseWebStencilsView.AddLookupVar(AProcessor, 'config',
    //     function(const AName, APropName: string; var AValue: string): Boolean
    //     begin
    //       if APropName = 'env' then begin AValue := GetEnvVar('APP_ENV'); Result := True; end
    //       else Result := False;
    //     end);
    //
    // Delphi 13 Florence (CompilerVersion >= 37.0) only. Not available on
    // Delphi 12.2 — the OnValue+RTTI path remains the way to resolve custom
    // @obj.prop values on 12.2.
    class procedure AddLookupVar(
      const AProcessor: TWebStencilsProcessor;
      const AName:      string;
      const ALookup:    THorseWebStencilsLookupFunc); static;
    {$IFEND}

    class function Content(
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject>   = nil;
      const ARequest:      THorseRequest                  = nil;
      const AUserLoggedIn: Boolean                        = False;
      const AUserRoles:    string                         = '';
      const ABeforeRender: THorseWebStencilsConfigureProc = nil): string;

    class procedure Render(
      const AResponse:     THorseResponse;
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject>   = nil;
      const ARequest:      THorseRequest                  = nil;
      const AUserLoggedIn: Boolean                        = False;
      const AUserRoles:    string                         = '';
      const ABeforeRender: THorseWebStencilsConfigureProc = nil);
  end;

implementation

uses
  System.Rtti;

// ── Per-request render context ────────────────────────────────────────────────
// Holds a reference to the per-request ViewData so the OnValue fallback can
// look up objects by name and dispatch their property values by RTTI type.
// Lifetime: created just before TWebStencilsProcessor, freed just after.
//
// IMPORTANT (clarified 2026-12-18): WebStencils' native GetObjectProperty
// (Web.Stencils.pas line ~1353) resolves @obj.prop for ANY name registered
// via AddVar entirely by calling LProp.GetValue(LObj).ToString(FormatSettings)
// — BYPASSING OnValue completely for publicly-visible properties.  OnValue
// (and therefore our DoOnValue below) only fires via GetOtherValue when the
// top-level name is NOT in DataVars.  Since Content() AddVar's every
// AViewData entry, DoOnValue effectively never fires for current templates.
// It remains as a safety net for templates that reference a name not passed
// through AViewData.  The probe-14 output ("count:42", "2000", "active:True")
// is produced by WebStencils' native TValue.ToString(FormatSettings), NOT by
// TValueToString below — the two happen to produce identical output for the
// kinds the sample exercises, so the probe was previously misdiagnosed as
// exercising our dispatcher.
type
  TWebStencilsRenderContext = class
  private
    FViewData: TDictionary<string, TObject>;
    class function TValueToString(const AValue: TValue): string; static;
  public
    constructor Create(AViewData: TDictionary<string, TObject>);
    procedure DoOnValue(Sender: TObject; const AObjectName, APropName: string;
      var AReplaceText: string; var AHandled: Boolean);
  end;

constructor TWebStencilsRenderContext.Create(AViewData: TDictionary<string, TObject>);
begin
  inherited Create;
  FViewData := AViewData;
end;

class function TWebStencilsRenderContext.TValueToString(const AValue: TValue): string;
begin
  Result := '';
  if AValue.IsEmpty then
    Exit;
  if AValue.IsObject then
  begin
    if AValue.AsObject = nil then
      Exit;
    Result := AValue.AsObject.ToString;
    Exit;
  end;
  case AValue.Kind of
    tkInteger:
      Result := AValue.AsInteger.ToString;
    tkInt64:
      Result := AValue.AsInt64.ToString;
    tkFloat:
      begin
        if AValue.TypeInfo.Name = 'TDateTime' then
          Result := DateTimeToStr(AValue.AsExtended)
        else if AValue.TypeInfo.Name = 'TDate' then
          Result := DateToStr(AValue.AsExtended)
        else
          Result := FloatToStr(AValue.AsExtended);
      end;
    tkString, tkUString, tkWString, tkLString:
      Result := AValue.AsString;
    tkChar, tkWChar:
      Result := AValue.ToString;
    tkEnumeration:
      Result := AValue.ToString;
  else
    Result := AValue.ToString;
  end;
end;

procedure TWebStencilsRenderContext.DoOnValue(Sender: TObject;
  const AObjectName, APropName: string;
  var AReplaceText: string; var AHandled: Boolean);
var
  LObj:   TObject;
  LCtx:   TRttiContext;
  LType:  TRttiType;
  LProp:  TRttiProperty;
  LValue: TValue;
begin
  if AHandled then Exit;
  if (FViewData = nil) or (AObjectName = '') or (APropName = '') then Exit;
  if not FViewData.TryGetValue(AObjectName, LObj) then Exit;
  if LObj = nil then Exit;
  LCtx := TRttiContext.Create;
  try
    LType := LCtx.GetType(LObj.ClassType);
    if LType = nil then Exit;
    LProp := LType.GetProperty(APropName);
    if LProp = nil then Exit;
    try
      LValue := LProp.GetValue(LObj);
    except
      Exit;
    end;
    AReplaceText := TValueToString(LValue);
    AHandled := True;
  finally
    LCtx.Free;
  end;
end;

{ THorseWebStencilsView }

class constructor THorseWebStencilsView.Create;
begin
  FViewPath             := 'views';
  FDefaultExtension     := 'html';
  FUnauthorizedViewName := 'unauthorized';
  FInstance             := THorseWebStencilsView.Create;
end;

class destructor THorseWebStencilsView.Destroy;
begin
  FInstance.Free;
  FInstance := nil;
end;

class procedure THorseWebStencilsView.SetViewPath(const AValue: string);
begin
  FViewPath := AValue;
end;

class procedure THorseWebStencilsView.SetDefaultExtension(const AValue: string);
begin
  FDefaultExtension := AValue;
end;

class function THorseWebStencilsView.IsPathContained(
  const ABaseAbs, ACandidateAbs: string): Boolean;
var
  LBase: string;
begin
  LBase := ABaseAbs;
  if (LBase <> '') and (LBase[Length(LBase)] <> TPath.DirectorySeparatorChar) then
    LBase := LBase + TPath.DirectorySeparatorChar;
  // Ignore case only where the file system does.  On Linux /app/Views and
  // /app/views are different directories.
  {$IFDEF MSWINDOWS}
  Result := ACandidateAbs.StartsWith(LBase, {IgnoreCase=}True);
  {$ELSE}
  Result := ACandidateAbs.StartsWith(LBase, {IgnoreCase=}False);
  {$ENDIF}
end;

class function THorseWebStencilsView.ResolveViewFile(
  const AViewName: string): string;
var
  LBase:    string;
  LBaseAbs: string;
begin
  LBase := TPath.Combine(FViewPath, AViewName);
  if TPath.GetExtension(LBase) = '' then
    LBase := TPath.ChangeExtension(LBase, FDefaultExtension);

  Result   := TPath.GetFullPath(LBase);
  LBaseAbs := TPath.GetFullPath(FViewPath);

  if not IsPathContained(LBaseAbs, Result) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils view path escapes ViewPath: %s', [AViewName]));
end;

procedure THorseWebStencilsView.DoOnFile(Sender: TObject; const AFilename: string;
  var AText: string; var AHandled: Boolean);
var
  LViewPathAbs: string;
  LResolved:    string;
  LFullPath:    string;
begin
  // Fail closed: every path out of this handler either supplies the text or
  // raises.  Leaving AHandled=False makes WebStencils open the file itself
  // (DoFile(QualifyFileName(...))) with no containment check, and the name can
  // come from request data: @Import @(query.page) is valid template syntax.
  AHandled := False;
  if AFilename = '' then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error('WebStencils include has an empty file name');

  LViewPathAbs := TPath.GetFullPath(FViewPath);

  LResolved := AFilename;
  if TPath.GetExtension(LResolved) = '' then
    LResolved := TPath.ChangeExtension(LResolved, FDefaultExtension);

  if TPath.IsRelativePath(LResolved) then
    LFullPath := TPath.GetFullPath(TPath.Combine(LViewPathAbs, LResolved))
  else
    LFullPath := TPath.GetFullPath(LResolved);

  if not IsPathContained(LViewPathAbs, LFullPath) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils include path escapes ViewPath: %s', [AFilename]));

  if not TFile.Exists(LFullPath) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils include not found: %s', [AFilename]));

  AText    := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
  AHandled := True;
end;

class function THorseWebStencilsView.Content(
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const AUserLoggedIn: Boolean;
  const AUserRoles:    string;
  const ABeforeRender: THorseWebStencilsConfigureProc): string;
var
  LViewFile:   string;
  LProcessor:  TWebStencilsProcessor;
  LEngine:     TWebStencilsEngine;
  LRenderCtx:  TWebStencilsRenderContext;
  LPair:       TPair<string, TObject>;
  LConfigure:  THorseWebStencilsConfigureProc;
  {$IF CompilerVersion >= 37.0}
  LProcReq:   TWebPostProcessorRequest;
  LQueryPair: TPair<string, string>;
  {$IFEND}
begin
  LViewFile := ResolveViewFile(AViewName);

  if not TFile.Exists(LViewFile) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils view not found: %s', [LViewFile]));

  LConfigure := FOnProcessorConfigure;

  LRenderCtx := TWebStencilsRenderContext.Create(AViewData);
  // Per-request engine: each Content() call owns its own TWebStencilsEngine.
  // A single shared engine would race on its internal FreeNotification list
  // when LProcessor.Engine is assigned and released from concurrent threads.
  // Cost is negligible — the engine is a lightweight config holder.
  LEngine    := TWebStencilsEngine.Create(nil);
  LProcessor := TWebStencilsProcessor.Create(nil);
  try
    LEngine.RootDirectory  := FViewPath;        // read-only class vars — safe
    LEngine.DefaultFileExt := FDefaultExtension;
    LProcessor.Engine        := LEngine;  // RootDirectory lets @AddPage/@RenderPages find fragments
    LProcessor.InputFileName := LViewFile;
    LProcessor.OnFile        := FInstance.DoOnFile;  // processor OnFile takes priority over engine
    LProcessor.OnValue       := LRenderCtx.DoOnValue;
    if Assigned(FOnProcessorError) then
      LProcessor.OnError     := FOnProcessorError;
    LProcessor.DataVarDuplicates := FDuplicateBehavior;

    {$IF CompilerVersion < 37.0}
    if ARequest <> nil then
      LProcessor.WebRequest := ARequest.RawWebRequest;
    {$ELSE}
    // Delphi 13+: assigning WebRequest causes Content() to override
    // AUserLoggedIn from WebRequest.AuthUserName (empty on plain GET
    // requests → forces UserLoggedIn False, clobbering our value).
    // Web.Stencils ~L2776-2783.  Fix: always set ProcessorRequest instead:
    //   Vars              → @query.* template variables (empty when ARequest=nil)
    //   GetLoggedUserFunc → bypasses the WebRequest auth-override path
    // ProcessorRequest must be set even when ARequest=nil: TWebPostProcessorRequest
    // is used in this unit, and its class constructor switches D13's pipeline to a
    // mode where Content() unconditionally dereferences ProcessorRequest.
    LProcReq := TWebPostProcessorRequest.Create;
    if ARequest <> nil then
      for LQueryPair in ARequest.Query.Dictionary do
        LProcReq.Vars.Add(LQueryPair.Key + '=' + LQueryPair.Value);
    if AUserLoggedIn then
      LProcReq.GetLoggedUserFunc :=
        function(out ARoles: string): Boolean
        begin
          ARoles := AUserRoles;
          Result := True;
        end;
    LProcessor.ProcessorRequest := LProcReq;
    {$IFEND}

    LProcessor.UserLoggedIn := AUserLoggedIn;
    LProcessor.UserRoles    := AUserRoles;

    if Assigned(AViewData) then
      for LPair in AViewData do
        if Assigned(LPair.Value) then
          LProcessor.AddVar(LPair.Key, LPair.Value, False);

    if Assigned(LConfigure) then
      LConfigure(LProcessor);

    // Per-call BeforeRender fires AFTER the class-level hook so route-local
    // mutations win over app-wide defaults — the common ordering for
    // layered configuration.
    if Assigned(ABeforeRender) then
      ABeforeRender(LProcessor);

    try
      Result := LProcessor.Content;
    except
      on E: EHorseException do
        raise;   // from DoOnFile or an app hook: already carries its own status
      // 401 = not logged in, 403 = logged in without the required role.
      {$IF CompilerVersion >= 37.0}
      on E: EWebNotAuthorized do
        raise EHorseException.New
          .Status(THTTPStatus.Forbidden)
          .Error(Format('Insufficient role for view "%s"', [AViewName]));
      on E: EWebSecurity do   // EWebNotAuthenticated
        raise EHorseException.New
          .Status(THTTPStatus.Unauthorized)
          .Error(Format('Authentication required for view "%s"', [AViewName]));
      {$ELSE}
      // Delphi 12.2 raises one class for both cases.  A logged-in user can
      // only get here through the role check.
      on E: EWebStencilsLoginRequired do
        if LProcessor.UserLoggedIn then
          raise EHorseException.New
            .Status(THTTPStatus.Forbidden)
            .Error(Format('Insufficient role for view "%s"', [AViewName]))
        else
          raise EHorseException.New
            .Status(THTTPStatus.Unauthorized)
            .Error(Format('Authentication required for view "%s"', [AViewName]));
      {$IFEND}
      on E: EWebStencilsException do
        raise EHorseException.New
          .Status(THTTPStatus.InternalServerError)
          .Error(Format('WebStencils error in view "%s": %s', [AViewName, E.Message]));
      on E: Exception do
        raise EHorseException.New
          .Status(THTTPStatus.InternalServerError)
          .Error(Format('WebStencils unexpected %s in view "%s": %s',
            [E.ClassName, AViewName, E.Message]));
    end;
  finally
    LProcessor.Free;
    LEngine.Free;
    LRenderCtx.Free;
    {$IF CompilerVersion >= 37.0}
    LProcReq.Free;
    {$IFEND}
  end;
end;

class procedure THorseWebStencilsView.AddInitVar(
  const AProcessor: TWebStencilsProcessor;
  const AName:      string;
  const AInitFunc:  THorseWebStencilsInitFunc;
  const AOwned:     Boolean);
begin
  if AProcessor = nil then Exit;
  if not Assigned(AInitFunc) then Exit;
  // THorseWebStencilsInitFunc and TWebStencilsInitFunc share a signature
  // (reference to function: TObject) but are declared as distinct types
  // under Delphi's rules for anonymous-method typedefs — direct assignment
  // triggers E2010.  Wrap in a trampoline closure so the compiler sees a
  // literal anonymous method matching the native type at the call site.
  AProcessor.AddInitFunc(AName,
    function: TObject
    begin
      Result := AInitFunc();
    end,
    AOwned);
end;

class procedure THorseWebStencilsView.AddModule(
  const AProcessor: TWebStencilsProcessor;
  AModule:          TObject);
begin
  if AProcessor = nil then Exit;
  if AModule = nil then Exit;
  AProcessor.AddModule(AModule);
end;

class function THorseWebStencilsView.HasVar(
  const AProcessor: TWebStencilsProcessor;
  const AName:      string): Boolean;
begin
  if AProcessor = nil then Exit(False);
  Result := AProcessor.HasVar(AName);
end;

{$IF CompilerVersion >= 37.0}
class procedure THorseWebStencilsView.AddWhitelistClass(
  const AClass:          TClass;
  const AAllowedMembers: TArray<string>;
  const ABlockedMembers: TArray<string>;
  const AReset:          Boolean);
begin
  // TWebStencilsProcessor.Whitelist is a class property (shared IWhitelist
  // across all instances).  Initialised at unit init time with TDataSet +
  // TStrings defaults, so it is non-nil on D13 always.
  if AClass = nil then Exit;
  TWebStencilsProcessor.Whitelist.Configure(
    AClass, AAllowedMembers, ABlockedMembers, AReset);
end;

class procedure THorseWebStencilsView.AddLookupVar(
  const AProcessor: TWebStencilsProcessor;
  const AName:      string;
  const ALookup:    THorseWebStencilsLookupFunc);
begin
  if AProcessor = nil then Exit;
  if not Assigned(ALookup) then Exit;
  // Trampoline from D13's TWebStencilsLookupFunc signature
  // (AVar: TWebStencilsDataVar; APropName; var AValue): Boolean
  // to our simpler signature (AName, APropName; var AValue): Boolean.
  // AVar.Name is read-only and matches the AName we're registering with,
  // so each AddLookupVar call captures its own AName via the closure.
  AProcessor.AddVar(AName, nil, {Owned=}False,
    function(AVar: TWebStencilsDataVar; const APropName: string;
             var AValue: string): Boolean
    begin
      Result := ALookup(AVar.Name, APropName, AValue);
    end);
end;

class procedure THorseWebStencilsView.AddWhitelistType(
  const ATypeInfo:       PTypeInfo;
  const AAllowedMembers: TArray<string>;
  const ABlockedMembers: TArray<string>;
  const AReset:          Boolean);
begin
  if ATypeInfo = nil then Exit;
  TWebStencilsProcessor.Whitelist.Configure(
    ATypeInfo, AAllowedMembers, ABlockedMembers, AReset);
end;

class procedure THorseWebStencilsView.AddWhitelistObject(
  const AObject:         TObject;
  const AAllowedMembers: TArray<string>;
  const ABlockedMembers: TArray<string>;
  const AReset:          Boolean);
begin
  if AObject = nil then Exit;
  TWebStencilsProcessor.Whitelist.Configure(
    AObject, AAllowedMembers, ABlockedMembers, AReset);
end;
{$IFEND}

class procedure THorseWebStencilsView.Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const AUserLoggedIn: Boolean;
  const AUserRoles:    string;
  const ABeforeRender: THorseWebStencilsConfigureProc);
begin
  // charset=utf-8 is explicit so the transport encodes the UTF-16 body as
  // UTF-8 bytes AND declares them on the wire.  Without charset, Horse
  // defaults to ISO-8859-1 (an Indy inheritance) which silently drops any
  // character outside Latin-1 to '?' — em-dashes, middots, accented Unicode
  // in template files all mojibake.  Templates are UTF-8 on disk by project
  // convention (delphi-encoding §1), so matching here closes the loop.
  try
    AResponse.ContentType('text/html; charset=utf-8').Send(
      Content(AViewName, AViewData, ARequest, AUserLoggedIn, AUserRoles,
              ABeforeRender));
  except
    on E: EHorseException do
    begin
      // Only intercept 401/403 — all other EHorseExceptions (500 from
      // template errors, other Horse-raised statuses) propagate unchanged.
      if (E.Status <> THTTPStatus.Unauthorized) and
         (E.Status <> THTTPStatus.Forbidden) then
        raise;
      if not TryRenderUnauthorizedView(AResponse, ARequest, E.Status) then
        raise;   // template missing/failed → Horse renders the original JSON error
    end;
  end;
end;

class function THorseWebStencilsView.TryRenderUnauthorizedView(
  const AResponse: THorseResponse;
  const ARequest:  THorseRequest;
  const AStatus:   THTTPStatus): Boolean;
var
  LBody: string;
begin
  // The unauthorized template renders with AUserLoggedIn=True so any
  // @LoginRequired INSIDE the template passes (prevents recursion).  It
  // should NOT use @layoutpage against a layout that gates content — on
  // Delphi 13+ the inner processor forked by @renderbody doesn't inherit
  // our True reliably, and @LoginRequired in the layout path re-raises.
  // The convention is: the unauthorized template is self-contained, no
  // @layoutpage.  See `views/unauthorized.html` in the complete sample.
  Result := False;
  if FUnauthorizedViewName = '' then
    Exit;
  if not FileExists(ResolveViewFile(FUnauthorizedViewName)) then
    Exit;
  try
    LBody := Content(FUnauthorizedViewName, nil, ARequest, True, '', nil);
  except
    // If the unauthorized template itself fails to render, fall through to
    // the caller's raise — do NOT mask the auth failure with a
    // template-rendering exception, that's a worse diagnostic.
    Exit(False);
  end;
  AResponse.Status(AStatus)
           .ContentType('text/html; charset=utf-8')
           .Send(LBody);
  Result := True;
end;

end.
