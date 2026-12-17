unit Horse.WebStencils;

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
//    A shared TWebStencilsEngine with RootDirectory = ViewPath is wired into
//    every processor.  The processor's own OnFile handler takes priority and
//    resolves relative paths against ViewPath with path-traversal containment.
//    @AddPage / @RenderPages use the engine's RootDirectory as a fallback when
//    they do not go through the processor OnFile chain.
//
//  Per-request customisation (helpers, extra vars, event overrides):
//    Set the class-wide OnProcessorConfigure hook once; it is invoked on every
//    processor after the engine has been attached and OnFile set, BEFORE
//    Content is called.  Use it to:
//      * register custom helper methods globally
//        (see delphi-webstencils skill section 15 - note the double-checked
//        lock discipline there; TBindingMethodsFactory is a global registry)
//      * add per-request AddVar objects
//      * override OnValue / OnFile / OnError
//      * mutate LanguageId, DataVarDuplicates, DefaultFileExt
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
  System.Generics.Collections;

type
  THorseWebStencilsConfigureProc = reference to procedure(
    const AProcessor: TWebStencilsProcessor);

  THorseWebStencilsView = class
  private
    class var FViewPath:            string;
    class var FDefaultExtension:    string;
    class var FOnProcessorConfigure: THorseWebStencilsConfigureProc;
    class var FInstance:            THorseWebStencilsView;
    class var FEngine:              TWebStencilsEngine;
    class procedure SetViewPath(const AValue: string); static;
    class procedure SetDefaultExtension(const AValue: string); static;
    class function  ResolveViewFile(const AViewName: string): string;
    class function  IsPathContained(const ABaseAbs, ACandidateAbs: string): Boolean;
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

    class function Content(
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject> = nil;
      const ARequest:      THorseRequest                = nil;
      const AUserLoggedIn: Boolean                      = False;
      const AUserRoles:    string                       = ''): string;

    class procedure Render(
      const AResponse:     THorseResponse;
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject> = nil;
      const ARequest:      THorseRequest                = nil;
      const AUserLoggedIn: Boolean                      = False;
      const AUserRoles:    string                       = '');
  end;

implementation

{ THorseWebStencilsView }

class constructor THorseWebStencilsView.Create;
begin
  FViewPath         := 'views';
  FDefaultExtension := 'html';
  FInstance         := THorseWebStencilsView.Create;
  FEngine           := TWebStencilsEngine.Create(nil);
  FEngine.RootDirectory  := FViewPath;
  FEngine.DefaultFileExt := FDefaultExtension;
end;

class destructor THorseWebStencilsView.Destroy;
begin
  FEngine.Free;
  FEngine := nil;
  FInstance.Free;
  FInstance := nil;
end;

class procedure THorseWebStencilsView.SetViewPath(const AValue: string);
begin
  FViewPath := AValue;
  FEngine.RootDirectory := AValue;
end;

class procedure THorseWebStencilsView.SetDefaultExtension(const AValue: string);
begin
  FDefaultExtension := AValue;
  FEngine.DefaultFileExt := AValue;
end;

class function THorseWebStencilsView.IsPathContained(
  const ABaseAbs, ACandidateAbs: string): Boolean;
var
  LBase: string;
begin
  LBase := ABaseAbs;
  if (LBase <> '') and (LBase[Length(LBase)] <> TPath.DirectorySeparatorChar) then
    LBase := LBase + TPath.DirectorySeparatorChar;
  Result := ACandidateAbs.StartsWith(LBase, {IgnoreCase=}True);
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
  AHandled := False;
  if AFilename = '' then
    Exit;

  LViewPathAbs := TPath.GetFullPath(FViewPath);

  LResolved := AFilename;
  if TPath.GetExtension(LResolved) = '' then
    LResolved := TPath.ChangeExtension(LResolved, FDefaultExtension);

  if TPath.IsRelativePath(LResolved) then
    LFullPath := TPath.GetFullPath(TPath.Combine(LViewPathAbs, LResolved))
  else
    LFullPath := TPath.GetFullPath(LResolved);

  if not IsPathContained(LViewPathAbs, LFullPath) then
    Exit;

  if not TFile.Exists(LFullPath) then
    Exit;

  AText    := TFile.ReadAllText(LFullPath, TEncoding.UTF8);
  AHandled := True;
end;

class function THorseWebStencilsView.Content(
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const AUserLoggedIn: Boolean;
  const AUserRoles:    string): string;
var
  LViewFile:  string;
  LProcessor: TWebStencilsProcessor;
  LPair:      TPair<string, TObject>;
  LConfigure: THorseWebStencilsConfigureProc;
begin
  LViewFile := ResolveViewFile(AViewName);

  if not TFile.Exists(LViewFile) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils view not found: %s', [LViewFile]));

  LConfigure := FOnProcessorConfigure;

  LProcessor := TWebStencilsProcessor.Create(nil);
  try
    LProcessor.Engine        := FEngine;  // RootDirectory lets @AddPage/@RenderPages find fragments
    LProcessor.InputFileName := LViewFile;
    LProcessor.OnFile        := FInstance.DoOnFile;  // processor OnFile takes priority over engine

    {$IF CompilerVersion < 37.0}
    if ARequest <> nil then
      LProcessor.WebRequest := ARequest.RawWebRequest;
    {$IFEND}
    // Delphi 13+: Content() overrides UserLoggedIn from WebRequest's
    // AuthUserName/session (Web.Stencils ~L2776-2783), clobbering
    // caller-set values. Skip WebRequest; @session still works via
    // TWebStencilsFakeSession. Limitation: @query unavailable in Delphi 13+.

    LProcessor.UserLoggedIn := AUserLoggedIn;
    LProcessor.UserRoles    := AUserRoles;

    if Assigned(AViewData) then
      for LPair in AViewData do
        if Assigned(LPair.Value) then
          LProcessor.AddVar(LPair.Key, LPair.Value, False);

    if Assigned(LConfigure) then
      LConfigure(LProcessor);

    try
      Result := LProcessor.Content;
    except
      {$IF CompilerVersion >= 37.0}
      on E: EWebSecurity do   // Delphi 13+: EWebNotAuthenticated or EWebNotAuthorized
        raise;
      {$ELSE}
      on E: EWebStencilsLoginRequired do
        raise;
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
  end;
end;

class procedure THorseWebStencilsView.Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const AUserLoggedIn: Boolean;
  const AUserRoles:    string);
begin
  AResponse.ContentType('text/html').Send(
    Content(AViewName, AViewData, ARequest, AUserLoggedIn, AUserRoles));
end;

end.
