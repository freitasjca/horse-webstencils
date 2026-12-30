unit Utils.Auth;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Demo-only cookie auth — not for production (no HMAC, no expiry validation).
// Use horse-session + a real session store for production.
//
// Cookie: horse_auth = Base64(username:role)
// Demo credentials: demo/demo123 (role "user"), admin/admin123 (role "admin").

interface

uses
  System.SysUtils,
  System.NetEncoding,
  Horse.Request,
  Horse.Response;

type
  {$M+}
  TAuthInfo = class
  private
    FUsername: string;
    FRole:     string;
    FLoggedIn: Boolean;
  published
    property Username: string  read FUsername write FUsername;
    property Role:     string  read FRole     write FRole;
    property LoggedIn: Boolean read FLoggedIn write FLoggedIn;
  end;
  {$M-}

  TDemoAuth = class
  public
    class function Authenticate(const AUsername, APassword: string;
      out ARole: string): Boolean; static;
    class function ReadAuthInfo(const ARequest: THorseRequest): TAuthInfo; static;
    class procedure SetAuthCookie(const AResponse: THorseResponse;
      const AUsername, ARole: string); static;
    class procedure ClearAuthCookie(const AResponse: THorseResponse); static;
  end;

function GetCookieValue(const ARequest: THorseRequest;
  const AName: string): string;

implementation

type
  TDemoUser = record
    Username: string;
    Password: string;
    Role:     string;
  end;

const
  DEMO_USERS: array[0..1] of TDemoUser = (
    (Username: 'demo';  Password: 'demo123';  Role: 'user'),
    (Username: 'admin'; Password: 'admin123'; Role: 'admin')
  );

  AUTH_COOKIE = 'horse_auth';

function GetCookieValue(const ARequest: THorseRequest;
  const AName: string): string;
var
  LHdr:   string;
  LParts: TArray<string>;
  LPart:  string;
  LKV:    TArray<string>;
begin
  Result := '';
  LHdr := ARequest.Headers['Cookie'];
  if LHdr = '' then Exit;
  LParts := LHdr.Split([';']);
  for LPart in LParts do
  begin
    LKV := LPart.Trim.Split(['='], 2);
    if (Length(LKV) = 2) and SameText(LKV[0].Trim, AName) then
    begin
      Result := LKV[1];
      Exit;
    end;
  end;
end;

class function TDemoAuth.Authenticate(const AUsername, APassword: string;
  out ARole: string): Boolean;
var
  LUser: TDemoUser;
begin
  Result := False;
  ARole  := '';
  for LUser in DEMO_USERS do
    if SameText(LUser.Username, AUsername) and (LUser.Password = APassword) then
    begin
      ARole  := LUser.Role;
      Result := True;
      Exit;
    end;
end;

class function TDemoAuth.ReadAuthInfo(const ARequest: THorseRequest): TAuthInfo;
var
  LCookie:  string;
  LDecoded: string;
  LParts:   TArray<string>;
begin
  Result := TAuthInfo.Create;
  LCookie := GetCookieValue(ARequest, AUTH_COOKIE);
  if LCookie = '' then Exit;
  try
    LDecoded := TNetEncoding.Base64.Decode(LCookie);
    LParts   := LDecoded.Split([':'], 2);
    if Length(LParts) = 2 then
    begin
      Result.FUsername := LParts[0];
      Result.FRole     := LParts[1];
      Result.FLoggedIn := Result.FUsername <> '';
    end;
  except
    // malformed cookie — stay logged-out
  end;
end;

class procedure TDemoAuth.SetAuthCookie(const AResponse: THorseResponse;
  const AUsername, ARole: string);
var
  LValue: string;
begin
  LValue := TNetEncoding.Base64.Encode(AUsername + ':' + ARole);
  AResponse.Cookie(AUTH_COOKIE, LValue).Path('/').HttpOnly.MaxAge(3600);
end;

class procedure TDemoAuth.ClearAuthCookie(const AResponse: THorseResponse);
begin
  AResponse.Cookie(AUTH_COOKIE, '').Path('/').HttpOnly.MaxAge(0);
end;

end.
