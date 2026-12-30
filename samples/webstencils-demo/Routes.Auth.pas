unit Routes.Auth;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

interface

procedure RegisterAuthRoutes;

implementation

uses
  System.SysUtils,
  Horse,
  Horse.Request,
  Horse.Response,
  Horse.Callback,
  Utils.Auth,
  Utils.Flash,
  Utils.FormParser,
  Utils.ViewHelper;

procedure RegisterAuthRoutes;
begin
  // GET /auth/login — show login form
  THorse.Get('/auth/login',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LAuth: TAuthInfo;
    begin
      LAuth := TDemoAuth.ReadAuthInfo(Req);
      try
        if LAuth.LoggedIn then
        begin
          RedirectTo(Res, '/');
          Exit;
        end;
      finally
        LAuth.Free;
      end;
      RenderView(Req, Res, 'auth/login');
    end);

  // POST /auth/login — authenticate and set cookie
  THorse.Post('/auth/login',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBody:     string;
      LUsername: string;
      LPassword: string;
      LRole:     string;
      LReturn:   string;
    begin
      LBody     := Req.Body;
      LUsername := FormParam(LBody, 'username').Trim;
      LPassword := FormParam(LBody, 'password');
      LReturn   := Req.Query['returnUrl'];
      if LReturn = '' then LReturn := '/';

      if TDemoAuth.Authenticate(LUsername, LPassword, LRole) then
      begin
        TDemoAuth.SetAuthCookie(Res, LUsername, LRole);
        TFlash.Add(Res, 'success', 'Welcome, ' + LUsername + '!');
        RedirectTo(Res, LReturn);
      end
      else
      begin
        TFlash.Add(Res, 'error', 'Invalid username or password.');
        RedirectTo(Res, '/auth/login?returnUrl=' + LReturn);
      end;
    end);

  // GET /auth/logout — clear cookie and redirect home
  THorse.Get('/auth/logout',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      TDemoAuth.ClearAuthCookie(Res);
      TFlash.Add(Res, 'info', 'You have been logged out.');
      RedirectTo(Res, '/');
    end);
end;

end.
