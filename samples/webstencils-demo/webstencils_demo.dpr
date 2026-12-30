program webstencils_demo;

{$APPTYPE CONSOLE}
{$R *.res}

// ============================================================================
// webstencils_demo — Horse + horse-webstencils equivalent of the official
// Embarcadero WebStencilsDemos/WebBrokerProject.
//
// Demonstrates how to migrate a TIdHTTPWebBrokerBridge / TWebModule app to
// a plain Horse console server using THorseWebStencilsView for rendering.
//
// Routes               WebBrokerProject equivalent
// ──────────────────────────────────────────────────────────────────────────
// GET  /               task list (index)
// POST /tasks/add      create task
// GET  /tasks/edit     edit form  (?id=N)
// POST /tasks/update   save task
// POST /tasks/toggle   toggle completed (?id=N)
// POST /tasks/delete   delete task (?id=N)
// POST /tasks/reset    restore defaults
// GET  /customers      paginated list  (?q=search&page=N)
// GET  /customers/add  add form
// POST /customers      create customer
// GET  /customers/edit edit form  (?id=N)
// POST /customers/update  save customer
// POST /customers/delete  delete  (?id=N)
// GET  /bigtable       all customers, no paging
// GET  /auth/login     login form
// POST /auth/login     authenticate
// GET  /auth/logout    clear session
//
// Key differences from WebBrokerProject:
//   * No TIdHTTPWebBrokerBridge — Horse owns the HTTP listener
//   * No TWebModule — routes registered directly via THorse.Get/Post
//   * No TWebFormsAuthenticator — demo auth via signed cookie (Utils.Auth)
//   * No TWebSessionManager — flash messages via short-lived cookie (Utils.Flash)
//   * No TWebFileDispatcher — static assets served by /assets catch-all route
//   * PUT/DELETE from forms → separate POST routes with intent in URL
//   * Template path: resources/html/  (same env-var override: APP_SERVER_RESOURCESPATH)
//   * Database path: resources/data/database.sqlite3
//   * Credentials: demo/demo123 (user) | admin/admin123 (admin)
// ============================================================================

uses
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  Web.Stencils,
  Horse,
  Horse.Request,
  Horse.WebStencils in '..\..\src\Horse.WebStencils.pas',
  // FireDAC registration units — the linker strips these if not referenced
  // directly, but their initialization blocks must run to populate the
  // class-factory registry (§8 of delphi-firedac skill).
  FireDAC.DApt,
  FireDAC.DApt.Intf,
  FireDAC.Stan.Async,
  FireDAC.Stan.ExprFuncs,
  FireDAC.ConsoleUI.Wait,
  Utils.Config in 'Utils.Config.pas',
  Utils.Auth in 'Utils.Auth.pas',
  Utils.Flash in 'Utils.Flash.pas',
  Utils.FormParser in 'Utils.FormParser.pas',
  Utils.ViewHelper in 'Utils.ViewHelper.pas',
  Models.Tasks in 'Models.Tasks.pas',
  Models.Customers in 'Models.Customers.pas',
  Routes.Tasks in 'Routes.Tasks.pas',
  Routes.Customers in 'Routes.Customers.pas',
  Routes.Auth in 'Routes.Auth.pas';

// ---------------------------------------------------------------------------
//  TEnvInfo — global view variable exposed as @env.Version etc. in templates
// ---------------------------------------------------------------------------
type
  {$M+}
  TEnvInfo = class
  private
    FVersion: string;
    FEdition: string;
  published
    property Version: string read FVersion;
    property Edition: string read FEdition;
  end;
  {$M-}

var
  GEnvInfo: TEnvInfo;

// ---------------------------------------------------------------------------
//  Path helpers (same logic as Utils.Config.pas description)
// ---------------------------------------------------------------------------

function AppPath: string;
begin
  Result := ExtractFilePath(ParamStr(0));
end;

function ResourcesPath: string;
begin
  Result := TAppConfig.ReadString('Server', 'ResourcesPath', '');
  if Result = '' then
    Result := GetEnvironmentVariable('APP_RESOURCES_PATH');
  if Result = '' then
  begin
    // Default: look for a resources/ folder relative to the exe.
    // When running from Win32\Debug, walk up three levels to reach the sample root.
    Result := TPath.GetFullPath(TPath.Combine(AppPath, '..\..\..\resources'));
    if not TDirectory.Exists(Result) then
      Result := TPath.Combine(AppPath, 'resources');
  end;
end;

function DatabasePath: string;
begin
  Result := TAppConfig.ReadString('Database', 'File', '');
  if Result = '' then
    Result := GetEnvironmentVariable('APP_DB_FILE');
  if Result = '' then
    Result := TPath.Combine(ResourcesPath,
      TPath.Combine('data', 'database.sqlite3'));
end;

// ---------------------------------------------------------------------------
//  Static asset serving — /assets/{path} → resources/assets/{path}
// ---------------------------------------------------------------------------

procedure ServeStaticFile(const ARes: THorseResponse; const AFilePath: string);
var
  LExt:  string;
  LMime: string;
begin
  if not TFile.Exists(AFilePath) then
  begin
    ARes.Status(404).Send('Not found');
    Exit;
  end;
  LExt := LowerCase(TPath.GetExtension(AFilePath));
  if      LExt = '.css'  then LMime := 'text/css'
  else if LExt = '.js'   then LMime := 'application/javascript'
  else if LExt = '.png'  then LMime := 'image/png'
  else if LExt = '.jpg'  then LMime := 'image/jpeg'
  else if LExt = '.ico'  then LMime := 'image/x-icon'
  else if LExt = '.svg'  then LMime := 'image/svg+xml'
  else if LExt = '.woff2' then LMime := 'font/woff2'
  else                        LMime := 'application/octet-stream';

  ARes.ContentType(LMime);
  ARes.Send(TFile.ReadAllBytes(AFilePath));
end;

// ---------------------------------------------------------------------------
//  Main
// ---------------------------------------------------------------------------
var
  LPort:         Integer;
  LResPath:      string;
  LAssetsRoot:   string;
  LDbPath:       string;
begin
  try
  LPort    := TAppConfig.ReadInteger('Server', 'Port', 8080);
  LResPath := ResourcesPath;
  LDbPath  := DatabasePath;

  // Ensure the data directory exists so SQLite can create the database file.
  if not TDirectory.Exists(TPath.GetDirectoryName(LDbPath)) then
    TDirectory.CreateDirectory(TPath.GetDirectoryName(LDbPath));

  // Boot the customer repo (opens SQLite connection + creates/seeds the table).
  InitCustomerRepo(LDbPath);

  // Set the template root directory once at startup.
  THorseWebStencilsView.ViewPath :=
    TPath.Combine(LResPath, 'html');

  // Register the app-wide 'env' view variable on every new processor.
  GEnvInfo         := TEnvInfo.Create;
  GEnvInfo.FVersion := '1.0.0';
  GEnvInfo.FEdition := 'Horse + WebStencils';

  THorseWebStencilsView.OnProcessorConfigure :=
    procedure(const AProcessor: TWebStencilsProcessor)
    begin
      AProcessor.AddVar('env', GEnvInfo, {Owned=}False);
    end;

  // Static files: GET /assets/:file → resources/assets/
  LAssetsRoot := TPath.Combine(LResPath, 'assets');
  THorse.Get('/assets/:file',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LFileName: string;
      LFullPath: string;
    begin
      LFileName := Req.Params['file'];
      // Reject path traversal
      if LFileName.Contains('..') or LFileName.Contains('/') or LFileName.Contains('\') then
      begin
        Res.Status(400).Send('Bad request');
        Exit;
      end;
      LFullPath := TPath.Combine(LAssetsRoot, LFileName);
      ServeStaticFile(Res, LFullPath);
    end);

  // Register all route groups.
  RegisterAuthRoutes;
  RegisterTaskRoutes;
  RegisterCustomerRoutes;

  Writeln('horse-webstencils demo');
  Writeln('  port:      ', LPort);
  Writeln('  resources: ', LResPath);
  Writeln('  templates: ', THorseWebStencilsView.ViewPath);
  Writeln('  database:  ', LDbPath);
  Writeln;
  Writeln('  Open http://localhost:', LPort, '/ in your browser.');
  Writeln('  Credentials: demo/demo123 (user) | admin/admin123 (admin)');
  Writeln('  Ctrl+C to stop.');

  THorse.Listen(LPort);
  GEnvInfo.Free;
  except
    on E: Exception do
    begin
      Writeln('STARTUP ERROR: ', E.ClassName, ': ', E.Message);
      Writeln('Press Enter to close.');
      Readln;
      raise;
    end;
  end;
end.
