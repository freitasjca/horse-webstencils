unit Horse.WebStencils.Session;

{$IFDEF FPC}
  {$FATAL horse-webstencils requires Delphi RAD Studio 12.2 Athens Update 2 or newer - Web.Stencils is Delphi-only}
{$ENDIF}

// ============================================================================
//  Horse.WebStencils.Session
//  Thin bridge: reads auth state from horse-session's TPrincipal and
//  forwards to THorseWebStencilsView.Render/Content.
//
//  Usage: add to your project uses when BOTH horse-webstencils and
//  horse-session are installed.  Routes that render views call
//  THorseWebStencilsSessionView.Render instead of
//  THorseWebStencilsView.Render — the AUserLoggedIn/AUserRoles parameters
//  are absent; the bridge derives them from the session automatically.
//
//  Registration order:
//    THorse.Use(THorseSessionMiddleware.New(...));  // resolves TPrincipal
//    THorse.Get('/profile', procedure(Req, Res, Next)
//    begin
//      THorseWebStencilsSessionView.Render(Res, 'profile', nil, Req);
//    end);
//
//  Requires: horse-session >= 0.1.0-alpha.4 (Horse.Session.Types) on the
//  project search path.  Add to boss.json:
//    "github.com/freitasjca/horse-session": ">=0.1.0-alpha.4"
// ============================================================================

interface

uses
  Horse.Request,
  Horse.Response,
  Horse.WebStencils,
  Horse.Session.Types,
  System.Generics.Collections;

type
  THorseWebStencilsSessionView = class
  public
    // Render a view, deriving AUserLoggedIn / AUserRoles from the
    // TPrincipal attached to ARequest by horse-session middleware.
    // When no principal is present (middleware not registered or anonymous
    // request), UserLoggedIn=False and UserRoles=''.
    class function Content(
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject>   = nil;
      const ARequest:      THorseRequest                  = nil;
      const ABeforeRender: THorseWebStencilsConfigureProc = nil): string;

    class procedure Render(
      const AResponse:     THorseResponse;
      const AViewName:     string;
      const AViewData:     TDictionary<string, TObject>   = nil;
      const ARequest:      THorseRequest                  = nil;
      const ABeforeRender: THorseWebStencilsConfigureProc = nil);
  end;

implementation

uses
  System.SysUtils;    // TStringHelper (string.Join)

procedure ExtractAuth(const ARequest: THorseRequest;
  out ALoggedIn: Boolean; out ARoles: string);
var
  LPrincipal: TPrincipal;
begin
  ALoggedIn := False;
  ARoles    := '';
  if not Assigned(ARequest) then Exit;
  LPrincipal := PrincipalOf(ARequest);
  if not Assigned(LPrincipal) then Exit;
  if not LPrincipal.IsAuthenticated then Exit;
  ALoggedIn := True;
  ARoles    := string.Join(',', LPrincipal.Roles);
end;

class function THorseWebStencilsSessionView.Content(
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const ABeforeRender: THorseWebStencilsConfigureProc): string;
var
  LLoggedIn: Boolean;
  LRoles:    string;
begin
  ExtractAuth(ARequest, LLoggedIn, LRoles);
  Result := THorseWebStencilsView.Content(AViewName, AViewData, ARequest,
    LLoggedIn, LRoles, ABeforeRender);
end;

class procedure THorseWebStencilsSessionView.Render(
  const AResponse:     THorseResponse;
  const AViewName:     string;
  const AViewData:     TDictionary<string, TObject>;
  const ARequest:      THorseRequest;
  const ABeforeRender: THorseWebStencilsConfigureProc);
var
  LLoggedIn: Boolean;
  LRoles:    string;
begin
  ExtractAuth(ARequest, LLoggedIn, LRoles);
  THorseWebStencilsView.Render(AResponse, AViewName, AViewData, ARequest,
    LLoggedIn, LRoles, ABeforeRender);
end;

end.
