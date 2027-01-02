program basic_webstencils;

{$APPTYPE CONSOLE}
{$R *.res}

uses
  System.SysUtils,
  System.Classes,
  System.IOUtils,
  System.Generics.Collections,
  Web.Stencils,
  Horse,
  Horse.WebStencils,
  Horse.WebStencils.Helpers,
  Horse.WebStencils.Session,
  Horse.Session.Types;

type
  // {$M+} explicit so the compiler does not warn W1055 "PUBLISHED caused
  // RTTI ($M+) to be added" on every view-model class.  Scoped via {$M-}
  // below the last published-section class.
  {$M+}
  TPerson = class
  private
    FName:  string;
    FEmail: string;
    FAge:   Integer;
  published
    property Name:  string  read FName  write FName;
    property Email: string  read FEmail write FEmail;
    property Age:   Integer read FAge   write FAge;
  end;

  TStats = class
  private
    FCount:    Integer;
    FBirthday: TDate;
    FActive:   Boolean;
  published
    property Count:    Integer read FCount    write FCount;
    property Birthday: TDate   read FBirthday write FBirthday;
    property Active:   Boolean read FActive   write FActive;
  end;

  THookSentinel = class
  private
    FMarker: string;
  public
    property Marker: string read FMarker write FMarker;
  end;

  TTextHolder = class
  private
    FValue: string;
  public
    property Value: string read FValue write FValue;
  end;

  // Per-request marker for the BeforeRender probe.  Published so RTTI can read
  // it for @br.Marker — no OnValue needed.
  TBeforeRenderMarker = class
  private
    FMarker: string;
  published
    property Marker: string read FMarker write FMarker;
  end;

  // Target for the AddInitVar lazy-registration probe.  Constructed only
  // when the template actually reads a property — the handler never calls
  // Create directly.  Published Message so WebStencils' native RTTI walker
  // can resolve @greeter.Message after lazy init fires.
  TLazyGreeter = class
  private
    FMessage: string;
  published
    property Message: string read FMessage write FMessage;
  end;

  // Module bundle for the AddModule probe.  Two published properties carry
  // different [WebStencilsVar] attribute shapes:
  //   Author — no name arg → template var = member name "Author"
  //   Data   — [WebStencilsVar('stats')] → template var = "stats" (rename)
  TModuleBundle = class
  private
    FAuthor: TPerson;
    FData:   TStats;
  published
    [WebStencilsVar]
    property Author: TPerson read FAuthor write FAuthor;
    [WebStencilsVar('stats')]
    property Data: TStats read FData write FData;
  end;

  // Target class for the D13 Whitelist probe.  Three published properties,
  // of which the whitelist allows only Allowed + Visible.  Blocked must
  // render as an empty / filtered value because it is NOT in the allow-list.
  TWhitelistTarget = class
  private
    FAllowed: string;
    FBlocked: string;
    FVisible: string;
  published
    property Allowed: string read FAllowed write FAllowed;
    property Blocked: string read FBlocked write FBlocked;
    property Visible: string read FVisible write FVisible;
  end;
  {$M-}

  // Error collector for probe 23 — OnProcessorError.  Accumulates the messages
  // that TWebStencilsProcessor.AddError emits for non-fatal template errors
  // (e.g. @nonexistent.prop) so the route can inspect them and return a sentinel.
  // TWebStencilsErrorEvent is "procedure(Sender: TObject; const AMessage: string)
  // of object" — Collect matches that signature exactly (pitfall §20: an
  // anonymous method cannot be assigned here; a real instance method is required).
  TErrorCollector = class
  public
    FErrors: TStringList;
    constructor Create;
    destructor Destroy; override;
    procedure Collect(Sender: TObject; const AMessage: string);
  end;


var
  GSentinel: THookSentinel;

constructor TErrorCollector.Create;
begin
  inherited Create;
  FErrors := TStringList.Create;
end;

destructor TErrorCollector.Destroy;
begin
  FErrors.Free;
  inherited;
end;

procedure TErrorCollector.Collect(Sender: TObject; const AMessage: string);
begin
  FErrors.Add(AMessage);
end;

procedure RegisterRoutes;
begin
  // Compiler-version route — returns the Delphi version baked in at compile
  // time.  The gate queries this before any functional probe so the run log
  // self-documents which toolchain produced the binary.
  THorse.Get('/version',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      {$IF CompilerVersion >= 37.0}
      Res.Send(Format('Delphi 13 Florence (CV %.1f)', [CompilerVersion]));
      {$ELSE}
      Res.Send(Format('Delphi 12.x Athens (CV %.1f)', [CompilerVersion]));
      {$ENDIF}
    end);

  // Static template — no data
  THorse.Get('/about',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'about');
    end);

  // Template with a single object bound as a named variable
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
        LPerson.Age   := 30;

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

  // Home page — both Req and ViewData passed
  THorse.Get('/',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'index', nil, Req);
    end);

  // Admin route — drives the @LoginRequired probes.  Query params let the
  // gate script flip the session state without needing a real auth backend:
  //   /admin?logged=0            — not logged in → 401
  //   /admin?logged=1&role=user  — logged but wrong role → 403
  //   /admin?logged=1&role=admin — logged + correct role → 200 with admin content
  THorse.Get('/admin',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LLoggedIn: Boolean;
      LRoles:    string;
    begin
      LLoggedIn := Req.Query['logged'] = '1';
      LRoles    := Req.Query['role'];
      THorseWebStencilsView.Render(Res, 'admin', nil, Req, LLoggedIn, LRoles);
    end);

  // View route — the view name comes straight from the query string so the
  // gate can probe the path-traversal reject in ResolveViewFile with a
  // `?name=../something` payload.  Defaults to 'about' when the query is
  // empty so the route has a happy path for manual exploration too.
  THorse.Get('/view',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LView: string;
    begin
      LView := Req.Query['name'];
      if LView = '' then
        LView := 'about';
      THorseWebStencilsView.Render(Res, LView);
    end);

  // Include route — drives probe 26.  import-dynamic.html runs
  // @Import @(holder.Value), so the query string picks the included file.
  // That is exactly what an app should NOT do; it is here so the gate can
  // prove that DoOnFile refuses a name that escapes ViewPath.
  THorse.Get('/import',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LHolder:   TTextHolder;
      LViewData: TDictionary<string, TObject>;
    begin
      LHolder := TTextHolder.Create;
      try
        LHolder.Value := Req.Query['file'];
        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('holder', LHolder);
          THorseWebStencilsView.Render(Res, 'import-dynamic', LViewData, Req);
        finally
          LViewData.Free;
        end;
      finally
        LHolder.Free;
      end;
    end);

  // Sentinel route — proves OnProcessorConfigure fires per-request.  The hook
  // registered in the main block AddVar's the global GSentinel; the template
  // renders @hookSentinel.Marker.  If the body contains the marker string,
  // the hook ran before Content.
  THorse.Get('/sentinel',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'sentinel');
    end);

  // Escape-contexts route — renders the same @holder.Value in HTML text,
  // HTML attribute, URL, inline JavaScript, and inline CSS positions.  The
  // gate's context-escape probe inspects the body to find out which contexts
  // escape a `"` character and which leave it raw.
  THorse.Get('/escapes',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LHolder:   TTextHolder;
      LViewData: TDictionary<string, TObject>;
    begin
      LHolder := TTextHolder.Create;
      try
        LHolder.Value := Req.Query['text'];
        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('holder', LHolder);
          THorseWebStencilsView.Render(Res, 'escape-contexts', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LHolder.Free;
      end;
    end);

  // Layout-slots route — drives the @AddPage/@ExtraHeader/@RenderHeader/
  // @RenderPages probes.  The template uses all four layout-composition
  // directives so the gate can assert each one contributed to the response.
  THorse.Get('/layout-slots',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'layout-slots');
    end);

  // Type-dispatch route — drives the OnValue RTTI probe.  TStats has an
  // Integer, a TDate, and a Boolean property.  Without the DoOnValue handler,
  // TDate renders as a raw floating-point number.  With it, DateToStr() is
  // applied and the birthday reads as a locale-aware date string.
  THorse.Get('/type-dispatch',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LStats:    TStats;
      LViewData: TDictionary<string, TObject>;
    begin
      LStats := TStats.Create;
      try
        LStats.Count    := 42;
        LStats.Birthday := EncodeDate(2000, 6, 15);
        LStats.Active   := True;
        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('stats', LStats);
          THorseWebStencilsView.Render(Res, 'type-dispatch', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LStats.Free;
      end;
    end);

  // Before-render route — drives the ABeforeRender per-call hook probe.
  // The handler builds a TBeforeRenderMarker, then passes an anonymous
  // procedure as the trailing BeforeRender param on Render.  The closure
  // AddVar's the marker on the per-request processor just before Content.
  // This proves the per-call hook can inject route-scoped bindings without
  // mutating any global state — distinct from OnProcessorConfigure which
  // is app-wide.  The tag query param is echoed back so each gate run
  // asserts against a value only this request emitted.
  THorse.Get('/before-render',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LMarker: TBeforeRenderMarker;
      LTag:    string;
    begin
      LTag := Req.Query['tag'];
      if LTag = '' then
        LTag := 'default';
      LMarker := TBeforeRenderMarker.Create;
      try
        LMarker.Marker := LTag;
        THorseWebStencilsView.Render(
          Res, 'before-render', nil, Req, False, '',
          procedure(const AProcessor: TWebStencilsProcessor)
          begin
            AProcessor.AddVar('br', LMarker, {Owned=}False);
          end);
      finally
        LMarker.Free;
      end;
    end);

  // Whitelist route (Delphi 13 Florence only) — proves the member whitelist
  // filters out the Blocked property.  The whitelist is configured ONCE at
  // app startup (see main block) with ['Allowed', 'Visible']; the route here
  // just renders a template that tries to read all three properties.
  {$IF CompilerVersion >= 37.0}
  THorse.Get('/whitelist',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LTarget:   TWhitelistTarget;
      LViewData: TDictionary<string, TObject>;
    begin
      LTarget := TWhitelistTarget.Create;
      try
        LTarget.Allowed := 'WL_allowed_value';
        LTarget.Blocked := 'WL_blocked_value';
        LTarget.Visible := 'WL_visible_value';
        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('target', LTarget);
          THorseWebStencilsView.Render(Res, 'whitelist-demo', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LTarget.Free;
      end;
    end);
  {$IFEND}

  // Lookup-var route (Delphi 13 Florence only) — drives the ABeforeRender
  // hook paired with THorseWebStencilsView.AddLookupVar.  The route builds a
  // per-request lookup function that resolves specific keys (env, version,
  // tag) and leaves others undefined.  Template renders @config.env,
  // @config.version, @config.tag.  Proves the D13 native lookup-func path
  // (bypasses OnValue) wires correctly through the horse-level wrapper.
  // Not registered on D12.2 — the gate probe skips on that compiler.
  {$IF CompilerVersion >= 37.0}
  THorse.Get('/lookup-var',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LTag: string;
    begin
      LTag := Req.Query['tag'];
      if LTag = '' then
        LTag := 'default';
      THorseWebStencilsView.Render(
        Res, 'lookup-var', nil, Req, False, '',
        procedure(const AProcessor: TWebStencilsProcessor)
        begin
          THorseWebStencilsView.AddLookupVar(AProcessor, 'config',
            function(const AName, APropName: string; var AValue: string): Boolean
            begin
              Result := True;
              if APropName = 'env' then
                AValue := 'production'
              else if APropName = 'version' then
                AValue := Format('CV %.1f', [CompilerVersion])
              else if APropName = 'tag' then
                AValue := LTag
              else
                Result := False;
            end);
        end);
    end);
  {$IFEND}

  // Lazy-init route — drives the AddInitVar probe.  The closure captures
  // LName from the query string and returns a TLazyGreeter whose Message
  // depends on LName.  The TLazyGreeter object is only constructed when
  // the template actually reads @greeter.<prop>; if the template ignored
  // @greeter the InitFunc would never fire.
  //
  // AOwned=True → processor frees the greeter on processor destruction
  // (which happens inside Content() right after the render).  The handler
  // doesn't need its own try/finally for the greeter.
  //
  // Works on both D12.2 and D13 — AddInitFunc is Delphi 12.2+ native.
  THorse.Get('/lazy-init',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LName: string;
    begin
      LName := Req.Query['name'];
      if LName = '' then
        LName := 'World';
      THorseWebStencilsView.Render(
        Res, 'lazy-init', nil, Req, False, '',
        procedure(const AProcessor: TWebStencilsProcessor)
        begin
          THorseWebStencilsView.AddInitVar(AProcessor, 'greeter',
            function: TObject
            var
              LGreeter: TLazyGreeter;
            begin
              LGreeter := TLazyGreeter.Create;
              LGreeter.Message := Format('Hello, %s!', [LName]);
              Result := LGreeter;
            end, {Owned=}True);
        end);
    end);

  // Module-demo route — drives the AddModule probe.  TModuleBundle groups
  // two view-model objects, each property annotated with [WebStencilsVar].
  // One uses the member name ("Author"); the other uses a renamed var
  // ([WebStencilsVar('stats')]).  The gate checks both rendered values to
  // confirm that member-name and renamed-var registration both work.
  THorse.Get('/module-demo',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LAuthor: TPerson;
      LData:   TStats;
      LBundle: TModuleBundle;
    begin
      LAuthor        := TPerson.Create;
      LAuthor.Name   := 'MODULE_PERSON_a9f3';
      LAuthor.Email  := 'module@example.com';
      LAuthor.Age    := 42;
      LData          := TStats.Create;
      LData.Count    := 7;
      LData.Active   := True;
      LBundle        := TModuleBundle.Create;
      LBundle.Author := LAuthor;
      LBundle.Data   := LData;
      try
        THorseWebStencilsView.Render(
          Res, 'module-demo', nil, Req, False, '',
          procedure(const AProcessor: TWebStencilsProcessor)
          begin
            THorseWebStencilsView.AddModule(AProcessor, LBundle);
          end);
      finally
        LAuthor.Free;
        LData.Free;
        LBundle.Free;
      end;
    end);

  // Helpers-demo route — drives the custom helper probes (upper, lower,
  // toJson, defined).  The :name segment is the input so the gate can verify
  // case transformation against a known value.
  // Probe 21 — @query.* template variables via ProcessorRequest (D13+)
  // On Delphi 13+ the engine reads @query.* from ProcessorRequest.Vars,
  // populated from ARequest.Query.Dictionary in Horse.WebStencils.Content().
  // On Delphi 12.2 the same vars come from WebRequest.QueryFields — both paths
  // exercise the same template so the probe can run on either compiler.
  THorse.Get('/query-demo',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'query-demo', nil, Req);
    end);

  // /session-demo — gate probe 22.  Creates a TPrincipal with
  // IsAuthenticated=True and role='admin', calls SetPrincipal, then renders
  // with THorseWebStencilsSessionView to verify auth state flows into the
  // template via PrincipalOf.
  THorse.Get('/session-demo',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LPrincipal: TPrincipal;
      LRoles:     TArray<string>;
      LScopes:    TArray<string>;
    begin
      SetLength(LRoles, 1);
      LRoles[0] := 'admin';
      SetLength(LScopes, 0);
      LPrincipal := TPrincipal.Create('probe-user', '', LRoles, LScopes, nil, True);
      SetPrincipal(Req, LPrincipal);
      THorseWebStencilsSessionView.Render(Res, 'session-demo', nil, Req);
    end);

  // Error-event probe — drives OnProcessorError class property (v0.3.2).
  // Saves the class-level handler, installs a TErrorCollector, renders
  // error-event.html which contains @nonexistent.prop (deliberately
  // unresolved), then restores the previous handler.
  //
  // WebStencils calls AddError → FOnError when a @obj.prop name is not in
  // DataVars and OnValue returns AHandled=False (SWebStencilsDotValNotFound,
  // Web.Stencils.pas line 1562).  With our collector installed, the error is
  // captured and the response body carries the sentinel:
  //   ERROR_EVENT_FIRED_b4f9e2:<message>
  // If no errors are collected the body reads ERROR_EVENT_NOT_FIRED.
  //
  // Note: OnProcessorError is a class-level (process-global) hook.  Saving
  // and restoring around this probe is correct for sequential gate requests
  // but NOT safe for concurrent use — a parallel request during the probe
  // would see the collector installed as the global handler.  Gate probes
  // are sequential, so this is fine here.
  THorse.Get('/error-event',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LCollector:  TErrorCollector;
      LSavedError: TWebStencilsErrorEvent;
    begin
      LCollector := TErrorCollector.Create;
      try
        LSavedError := THorseWebStencilsView.OnProcessorError;
        THorseWebStencilsView.OnProcessorError := LCollector.Collect;
        try
          THorseWebStencilsView.Content('error-event');
        finally
          THorseWebStencilsView.OnProcessorError := LSavedError;
        end;
        if LCollector.FErrors.Count > 0 then
          Res.Send('ERROR_EVENT_FIRED_b4f9e2:' + LCollector.FErrors[0])
        else
          Res.Send('ERROR_EVENT_NOT_FIRED');
      finally
        LCollector.Free;
      end;
    end);

  // HasVar probe — drives THorseWebStencilsView.HasVar (v0.3.3).
  // Checks HasVar before and after a manual AddVar inside ABeforeRender:
  //   before AddVar → False; after AddVar → True.
  // Returns HAS_VAR_OK_7a2b1c if both assertions hold.
  THorse.Get('/has-var',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBeforeAdd: Boolean;
      LAfterAdd:  Boolean;
    begin
      LBeforeAdd := False;
      LAfterAdd  := False;
      THorseWebStencilsView.Content('has-var', nil, nil, False, '',
        procedure(const AProcessor: TWebStencilsProcessor)
        begin
          LBeforeAdd := not THorseWebStencilsView.HasVar(AProcessor, 'hvTest');
          AProcessor.AddVar('hvTest', GSentinel, {Owned=}False);
          LAfterAdd := THorseWebStencilsView.HasVar(AProcessor, 'hvTest');
        end);
      if LBeforeAdd and LAfterAdd then
        Res.Send('HAS_VAR_OK_7a2b1c')
      else
        Res.Send('HAS_VAR_FAIL');
    end);

  // DuplicateBehavior probe — drives THorseWebStencilsView.DuplicateBehavior
  // (v0.3.3).  Saves/sets ddReplace, registers 'greeting' twice inside
  // ABeforeRender (FIRST_93a1 then SECOND_93a1), renders dup-var.html which
  // emits @greeting.Marker.  With ddReplace the second registration wins →
  // body contains SECOND_93a1.  Restores the saved policy on exit.
  //
  // Note: DuplicateBehavior is process-global.  Sequential gate only.
  THorse.Get('/dup-var',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LFirst:  TBeforeRenderMarker;
      LSecond: TBeforeRenderMarker;
      LSaved:  TWebStencilsDataVarDuplicates;
      LBody:   string;
    begin
      LFirst  := TBeforeRenderMarker.Create;
      LSecond := TBeforeRenderMarker.Create;
      try
        LFirst.Marker  := 'FIRST_93a1';
        LSecond.Marker := 'SECOND_93a1';
        LSaved := THorseWebStencilsView.DuplicateBehavior;
        THorseWebStencilsView.DuplicateBehavior := ddReplace;
        try
          LBody := THorseWebStencilsView.Content('dup-var', nil, nil, False, '',
            procedure(const AProcessor: TWebStencilsProcessor)
            begin
              AProcessor.AddVar('greeting', LFirst,  {Owned=}False);
              AProcessor.AddVar('greeting', LSecond, {Owned=}False);
            end);
        finally
          THorseWebStencilsView.DuplicateBehavior := LSaved;
        end;
        if LBody.Contains('SECOND_93a1') and not LBody.Contains('FIRST_93a1') then
          Res.Send('DUP_VAR_OK_b5e82f:' + LBody)
        else
          Res.Send('DUP_VAR_FAIL:' + LBody);
      finally
        LFirst.Free;
        LSecond.Free;
      end;
    end);

  THorse.Get('/helpers/:name',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LPerson:   TPerson;
      LViewData: TDictionary<string, TObject>;
    begin
      LPerson := TPerson.Create;
      try
        LPerson.Name  := Req.Params['name'];
        LPerson.Email := LPerson.Name.ToLower + '@example.com';
        LPerson.Age   := 30;

        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('person', LPerson);
          THorseWebStencilsView.Render(Res, 'helpers-demo', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LPerson.Free;
      end;
    end);
end;

begin
  // Instantiate the hook sentinel BEFORE registering the hook or starting
  // THorse.Listen.  The marker is a value only this program emits so the
  // gate's assertion on the response body is tight.  Object leaks on
  // shutdown — acceptable for a demo; the OS reclaims memory on exit.
  GSentinel := THookSentinel.Create;
  GSentinel.Marker := 'HOOK_ACTIVE_c0ffee';

  // Register a per-request configuration hook.  Runs after the engine has
  // installed OnFile and set UserLoggedIn/UserRoles, and before Content.
  THorseWebStencilsView.OnProcessorConfigure :=
    procedure(const AProcessor: TWebStencilsProcessor)
    begin
      AProcessor.AddVar('hookSentinel', GSentinel, {Owned=}False);
    end;

  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  // D13 Whitelist configuration — class-level, process-global, ONCE at
  // startup.  Allows only {Allowed, Visible} on TWhitelistTarget.  Blocked
  // is implicitly denied (not in the allow-list).  Not touching TDataSet
  // or TStrings; those keep the defaults wired by TWebStencilsProcessor's
  // class constructor.
  {$IF CompilerVersion >= 37.0}
  THorseWebStencilsView.AddWhitelistClass(TWhitelistTarget,
    ['Allowed', 'Visible'], nil, {Reset=}True);
  // AddWhitelistType / AddWhitelistObject are proven callable by compilation.
  // No startup call: a whitelist on TStats would block Active and break probe 14.
  {$IFEND}

  RegisterRoutes;

  Writeln('Listening on http://localhost:9000');
  THorse.Listen(9000);
end.
