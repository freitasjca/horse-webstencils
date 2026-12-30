program complete_webstencils;

{$APPTYPE CONSOLE}
{$R *.res}

// ============================================================================
// complete_webstencils — the full feature tour.
// Runs on Delphi 12.2 Athens Update 2 and Delphi 13 Florence, Windows + Linux
// 64-bit cross-compile.  Nav bar in the layout links every route; each page
// explains what feature it demonstrates and shows live output.
//
// Routes:
//   /                   home — feature matrix + nav
//   /primitives         @variable / @obj.prop RTTI interpolation across kinds
//   /collections        @ForEach over a list; @if / @else inside the loop
//   /auth               @LoginRequired + @LoginRequired(role) gates
//   /escape             XSS escape audit across 5 HTML contexts
//   /slots              @ExtraHeader / @RenderHeader + @AddPage / @RenderPages
//   /helpers            upper / lower / trim / toJson / defined custom helpers
//   /before-render      ABeforeRender route-local AddVar
//   /lazy               AddInitVar lazy construction
//   /lookup             AddLookupVar (D13-only)
//   /module             AddModule reflective [WebStencilsVar] registration (D12.2+)
//   /whitelist          AddWhitelistClass (D13-only)
//   /diag               environment self-identification (compiler, platform)
// ============================================================================

uses
  System.SysUtils,
  System.IOUtils,
  System.DateUtils,
  System.Generics.Collections,
  Web.Stencils,
  Horse,
  Horse.WebStencils,
  Horse.WebStencils.Helpers;

type
  // ──────────────────────────────────────────────────────────────────────────
  // View-model types — all published so WebStencils' native RTTI walker can
  // resolve @obj.prop against them.  TPerson is used in multiple demos
  // (primitives, collections, before-render).
  //
  // {$M+} is explicit so the compiler does not warn W1055 "PUBLISHED caused
  // RTTI ($M+) to be added" on every view-model class.  Scoped to this block
  // via {$M-} below so other classes (if any) are unaffected.
  // ──────────────────────────────────────────────────────────────────────────
  {$M+}
  TPerson = class
  private
    FName:  string;
    FEmail: string;
    FAge:   Integer;
    FJoinedOn: TDate;
    FActive: Boolean;
  published
    property Name:     string  read FName     write FName;
    property Email:    string  read FEmail    write FEmail;
    property Age:      Integer read FAge      write FAge;
    property JoinedOn: TDate   read FJoinedOn write FJoinedOn;
    property Active:   Boolean read FActive   write FActive;
  end;

  TPersonList = class
  private
    FPeople: TObjectList<TPerson>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(const AName, AEmail: string; AAge: Integer;
      AJoinedOn: TDate; AActive: Boolean);
  published
    property People: TObjectList<TPerson> read FPeople;
  end;

  // Holder for the @variable escape demo.
  THolder = class
  private
    FValue: string;
  published
    property Value: string read FValue write FValue;
  end;

  // Startup sentinel for OnProcessorConfigure.
  TAppInfo = class
  private
    FName:    string;
    FVersion: string;
  published
    property Name:    string read FName    write FName;
    property Version: string read FVersion write FVersion;
  end;

  // Lazy-init target.  Timestamp captured at construction proves the InitFunc
  // fired on first @greeter.<prop> read rather than at request start.
  TLazyGreeter = class
  private
    FGreeting:  string;
    FBuiltAt:   string;
  published
    property Greeting: string read FGreeting write FGreeting;
    property BuiltAt:  string read FBuiltAt  write FBuiltAt;
  end;

  // Before-render marker.  Route-local AddVar via ABeforeRender.
  TRouteMarker = class
  private
    FRoute:    string;
    FTag:      string;
  published
    property Route: string read FRoute write FRoute;
    property Tag:   string read FTag   write FTag;
  end;

  // Module class for /module route — illustrates [WebStencilsVar] + AddModule.
  // Two published properties carry different attribute shapes:
  //   Author  — [WebStencilsVar] with no args → template var name = member name
  //   Summary — [WebStencilsVar('info')]      → template var name = 'info'
  // WebStencilsOwned defaults to False on both, so the route handler retains
  // ownership and frees them in its own try/finally.
  TModuleDemo = class
  private
    FAuthor:  TPerson;
    FSummary: TAppInfo;
  published
    [WebStencilsVar]
    property Author: TPerson read FAuthor write FAuthor;
    [WebStencilsVar('info')]
    property Summary: TAppInfo read FSummary write FSummary;
  end;

  // Whitelist target.  Three published properties; the whitelist allows only
  // {PublicVal, Internal}.  Secret must render as an empty / filtered value
  // because it is NOT in the allow-list.
  TWhitelistTarget = class
  private
    FPublicVal: string;
    FInternal:  string;
    FSecret:    string;
  published
    property PublicVal: string read FPublicVal write FPublicVal;
    property Internal:  string read FInternal  write FInternal;
    property Secret:    string read FSecret    write FSecret;
  end;

  // Diagnostic — self-identifies compiler + platform for the /diag route.
  TDiagInfo = class
  private
    FCompiler:     string;
    FPlatformName: string;
  published
    property Compiler:     string read FCompiler     write FCompiler;
    property PlatformName: string read FPlatformName write FPlatformName;
  end;
  {$M-}

{ TPersonList }

constructor TPersonList.Create;
begin
  inherited;
  FPeople := TObjectList<TPerson>.Create({AOwnsObjects=}True);
end;

destructor TPersonList.Destroy;
begin
  FPeople.Free;
  inherited;
end;

procedure TPersonList.Add(const AName, AEmail: string; AAge: Integer;
  AJoinedOn: TDate; AActive: Boolean);
var
  LP: TPerson;
begin
  LP := TPerson.Create;
  LP.Name     := AName;
  LP.Email    := AEmail;
  LP.Age      := AAge;
  LP.JoinedOn := AJoinedOn;
  LP.Active   := AActive;
  FPeople.Add(LP);
end;

var
  GAppInfo: TAppInfo;

function CompilerString: string;
begin
  {$IF CompilerVersion >= 37.0}
  Result := Format('Delphi 13 Florence (CV %.1f)', [CompilerVersion]);
  {$ELSE}
  Result := Format('Delphi 12.x Athens (CV %.1f)', [CompilerVersion]);
  {$IFEND}
end;

function PlatformString: string;
begin
  {$IF DEFINED(LINUX64) or DEFINED(LINUX)}
  Result := 'Linux x86_64';
  {$ELSEIF DEFINED(WIN64)}
  Result := 'Windows x86_64';
  {$ELSE}
  Result := 'Windows x86_32';
  {$IFEND}
end;

procedure RegisterRoutes;
begin
  // ── / — home, feature matrix ──────────────────────────────────────────────
  THorse.Get('/',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'home', nil, Req);
    end);

  // ── /diag — compiler + platform self-ID ───────────────────────────────────
  THorse.Get('/diag',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LDiag: TDiagInfo;
      LData: TDictionary<string, TObject>;
    begin
      LDiag := TDiagInfo.Create;
      try
        LDiag.Compiler     := CompilerString;
        LDiag.PlatformName := PlatformString;
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('diag', LDiag);
          THorseWebStencilsView.Render(Res, 'diag', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LDiag.Free;
      end;
    end);

  // ── /primitives — @variable / @obj.prop across kinds ──────────────────────
  THorse.Get('/primitives',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LP: TPerson;
      LData: TDictionary<string, TObject>;
    begin
      LP := TPerson.Create;
      try
        LP.Name     := 'Grace Hopper';
        LP.Email    := 'grace@example.com';
        LP.Age      := 85;
        LP.JoinedOn := EncodeDate(1943, 12, 7);
        LP.Active   := True;
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('person', LP);
          THorseWebStencilsView.Render(Res, 'primitives', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LP.Free;
      end;
    end);

  // ── /collections — @ForEach + @if inside the loop ─────────────────────────
  THorse.Get('/collections',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LList: TPersonList;
      LData: TDictionary<string, TObject>;
    begin
      LList := TPersonList.Create;
      try
        LList.Add('Alan Turing',    'alan@example.com',  41, EncodeDate(1936, 5, 28), True);
        LList.Add('Ada Lovelace',   'ada@example.com',   36, EncodeDate(1843, 10, 12), True);
        LList.Add('Edsger Dijkstra','edsger@example.com',72, EncodeDate(1959, 3, 15), True);
        LList.Add('Niklaus Wirth',  'niklaus@example.com',89,EncodeDate(1968, 11, 1), False);
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('list', LList);
          THorseWebStencilsView.Render(Res, 'collections', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LList.Free;
      end;
    end);

  // ── /auth — @LoginRequired + @LoginRequired(role) via query ───────────────
  // Query params: ?logged=1&role=admin
  THorse.Get('/auth',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LLoggedIn: Boolean;
      LRoles:    string;
    begin
      LLoggedIn := Req.Query['logged'] = '1';
      LRoles    := Req.Query['role'];
      THorseWebStencilsView.Render(Res, 'auth', nil, Req, LLoggedIn, LRoles);
    end);

  // ── /escape — XSS escape audit across HTML contexts ───────────────────────
  // Query param: ?text=<payload>
  THorse.Get('/escape',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LH: THolder;
      LData: TDictionary<string, TObject>;
    begin
      LH := THolder.Create;
      try
        LH.Value := Req.Query['text'];
        if LH.Value = '' then
          LH.Value := '<script>evil"xss</script>';
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('holder', LH);
          THorseWebStencilsView.Render(Res, 'escape', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LH.Free;
      end;
    end);

  // ── /slots — @ExtraHeader + @AddPage composition ──────────────────────────
  THorse.Get('/slots',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'slots', nil, Req);
    end);

  // ── /helpers — 5 custom helpers from Horse.WebStencils.Helpers ────────────
  THorse.Get('/helpers/:name',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LP: TPerson;
      LData: TDictionary<string, TObject>;
    begin
      LP := TPerson.Create;
      try
        LP.Name     := Req.Params['name'];
        LP.Email    := LP.Name.ToLower + '@example.com';
        LP.Age      := 30;
        LP.JoinedOn := Today;
        LP.Active   := True;
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('person', LP);
          THorseWebStencilsView.Render(Res, 'helpers', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LP.Free;
      end;
    end);

  // ── /before-render — ABeforeRender per-call AddVar ────────────────────────
  // The marker is route-local; only this route's processor sees it.
  THorse.Get('/before-render',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LMarker: TRouteMarker;
      LTag: string;
    begin
      LTag := Req.Query['tag'];
      if LTag = '' then
        LTag := 'default-tag';
      LMarker := TRouteMarker.Create;
      try
        LMarker.Route := '/before-render';
        LMarker.Tag   := LTag;
        THorseWebStencilsView.Render(Res, 'before-render', nil, Req, False, '',
          procedure(const AProcessor: TWebStencilsProcessor)
          begin
            AProcessor.AddVar('marker', LMarker, {Owned=}False);
          end);
      finally
        LMarker.Free;
      end;
    end);

  // ── /lazy — AddInitVar (D12.2+) ───────────────────────────────────────────
  // The TLazyGreeter is constructed only when the template actually reads
  // @greeter.Greeting (or @greeter.BuiltAt).  BuiltAt captures the moment
  // construction happened — making lazy evaluation visibly observable.
  THorse.Get('/lazy',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LName: string;
    begin
      LName := Req.Query['name'];
      if LName = '' then
        LName := 'World';
      THorseWebStencilsView.Render(Res, 'lazy', nil, Req, False, '',
        procedure(const AProcessor: TWebStencilsProcessor)
        begin
          THorseWebStencilsView.AddInitVar(AProcessor, 'greeter',
            function: TObject
            var
              LG: TLazyGreeter;
            begin
              LG := TLazyGreeter.Create;
              LG.Greeting := Format('Hello, %s!', [LName]);
              LG.BuiltAt  := FormatDateTime('yyyy-mm-dd hh:nn:ss.zzz', Now);
              Result := LG;
            end, {Owned=}True);
        end);
    end);

  // ── /lookup — AddLookupVar (D13 Florence only) ────────────────────────────
  {$IF CompilerVersion >= 37.0}
  THorse.Get('/lookup',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LTag: string;
    begin
      LTag := Req.Query['tag'];
      if LTag = '' then
        LTag := 'default';
      THorseWebStencilsView.Render(Res, 'lookup', nil, Req, False, '',
        procedure(const AProcessor: TWebStencilsProcessor)
        begin
          THorseWebStencilsView.AddLookupVar(AProcessor, 'env',
            function(const AName, APropName: string; var AValue: string): Boolean
            begin
              Result := True;
              if APropName = 'compiler' then
                AValue := CompilerString
              else if APropName = 'platform' then
                AValue := PlatformString
              else if APropName = 'tag' then
                AValue := LTag
              else if APropName = 'now' then
                AValue := DateTimeToStr(Now)
              else
                Result := False;
            end);
        end);
    end);
  {$ELSE}
  // D12.2: route still registered so the nav link doesn't 404 — serves a
  // "not available on this compiler" explanation.
  THorse.Get('/lookup',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'lookup-unavailable', nil, Req);
    end);
  {$IFEND}

  // ── /whitelist — AddWhitelistClass (D13 Florence only) ────────────────────
  THorse.Get('/whitelist',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LT: TWhitelistTarget;
      LData: TDictionary<string, TObject>;
    begin
      {$IF CompilerVersion < 37.0}
      THorseWebStencilsView.Render(Res, 'whitelist-unavailable', nil, Req);
      Exit;
      {$IFEND}
      LT := TWhitelistTarget.Create;
      try
        LT.PublicVal := 'anyone-can-see';
        LT.Internal  := 'team-only';
        LT.Secret    := 'credentials-123';   // filtered by whitelist on D13
        LData := TDictionary<string, TObject>.Create;
        try
          LData.Add('target', LT);
          THorseWebStencilsView.Render(Res, 'whitelist', LData, Req);
        finally
          LData.Free;
        end;
      finally
        LT.Free;
      end;
    end);

  // ── /module — AddModule reflective registration (D12.2+) ─────────────────
  // Demonstrates [WebStencilsVar] attribute + AddModule: two published
  // properties on TModuleDemo register both view-model objects in one call
  // instead of two separate AddVar calls.
  THorse.Get('/module',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LAuthor:  TPerson;
      LSummary: TAppInfo;
      LModule:  TModuleDemo;
    begin
      LAuthor        := TPerson.Create;
      LAuthor.Name   := 'Ada Lovelace';
      LAuthor.Email  := 'ada@example.com';
      LAuthor.Age    := 36;
      LAuthor.Active := True;
      LSummary         := TAppInfo.Create;
      LSummary.Name    := 'module-demo';
      LSummary.Version := '1.0';
      LModule         := TModuleDemo.Create;
      LModule.Author  := LAuthor;
      LModule.Summary := LSummary;
      try
        THorseWebStencilsView.Render(Res, 'module', nil, Req, False, '',
          procedure(const AProcessor: TWebStencilsProcessor)
          begin
            THorseWebStencilsView.AddModule(AProcessor, LModule);
          end);
      finally
        LAuthor.Free;
        LSummary.Free;
        LModule.Free;
      end;
    end);
end;

begin
  // Instantiate the app-info sentinel used by the OnProcessorConfigure hook.
  // Lifetime = process (leaks on shutdown, which is fine for a demo).
  GAppInfo := TAppInfo.Create;
  GAppInfo.Name    := 'horse-webstencils complete sample';
  GAppInfo.Version := 'v0.2.3';

  // Class-wide hook: runs on every per-request processor AFTER the engine is
  // attached and BEFORE Content.  Adds @app.Name / @app.Version so every
  // layout can show a footer without each handler wiring AddVar manually.
  THorseWebStencilsView.OnProcessorConfigure :=
    procedure(const AProcessor: TWebStencilsProcessor)
    begin
      AProcessor.AddVar('app', GAppInfo, {Owned=}False);
    end;

  // Delphi 13 Florence: configure the class-level member whitelist ONCE at
  // startup.  Only Public_ + Internal are reachable; Secret is filtered.
  // On D12.2 the Whitelist class property doesn't exist; skip.
  {$IF CompilerVersion >= 37.0}
  THorseWebStencilsView.AddWhitelistClass(TWhitelistTarget,
    ['PublicVal', 'Internal'], nil, {Reset=}True);
  {$IFEND}

  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  RegisterRoutes;

  Writeln('horse-webstencils complete sample');
  Writeln('  compiler: ', CompilerString);
  Writeln('  platform: ', PlatformString);
  Writeln('  views:    ', THorseWebStencilsView.ViewPath);
  Writeln('  listen:   http://0.0.0.0:9000');
  Writeln('Open http://localhost:9000/ in a browser.');
  THorse.Listen(9000);
end.
