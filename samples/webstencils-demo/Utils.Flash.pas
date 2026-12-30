unit Utils.Flash;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// One-shot flash messages via a short-lived cookie.
// Cookie: horse_flash = {kind}:{Base64(text)}
// Kinds: success | error | warning | info
//
// Usage:
//   TFlash.Add(Res, 'success', 'Task created.');
//   LBag := TFlash.Read(Req);  // read and queue the clear header
//   try
//     RenderView(Req, Res, 'view', Data);
//   finally LBag.Free; end;

interface

uses
  System.SysUtils,
  System.NetEncoding,
  System.Generics.Collections,
  Horse.Request,
  Horse.Response,
  Utils.Auth;   // for GetCookieValue

type
  {$M+}
  TFlashItem = class
  private
    FKind: string;
    FText: string;
  published
    property Kind: string read FKind write FKind;
    property Text: string read FText write FText;
  end;

  TFlashBag = class
  private
    FItems:       TObjectList<TFlashItem>;
    function      GetHasMessages: Boolean;
  public
    constructor Create;
    destructor  Destroy; override;
  published
    property Items:       TObjectList<TFlashItem> read FItems;
    property HasMessages: Boolean read GetHasMessages;
  end;
  {$M-}

  TFlash = class
  public
    class procedure Add(const AResponse: THorseResponse;
      const AKind, AText: string); static;
    class function  Read(const ARequest: THorseRequest): TFlashBag; static;
    class procedure Clear(const AResponse: THorseResponse); static;
  end;

implementation

const
  FLASH_COOKIE = 'horse_flash';

{ TFlashBag }

constructor TFlashBag.Create;
begin
  inherited;
  FItems := TObjectList<TFlashItem>.Create(True);
end;

destructor TFlashBag.Destroy;
begin
  FItems.Free;
  inherited;
end;

function TFlashBag.GetHasMessages: Boolean;
begin
  Result := FItems.Count > 0;
end;

{ TFlash }

class procedure TFlash.Add(const AResponse: THorseResponse;
  const AKind, AText: string);
begin
  AResponse.Cookie(FLASH_COOKIE,
    AKind + ':' + TNetEncoding.Base64.Encode(AText)).Path('/').HttpOnly;
end;

class function TFlash.Read(const ARequest: THorseRequest): TFlashBag;
var
  LCookie: string;
  LColPos: Integer;
  LItem:   TFlashItem;
begin
  Result  := TFlashBag.Create;
  LCookie := GetCookieValue(ARequest, FLASH_COOKIE);
  if LCookie = '' then Exit;
  try
    LColPos := LCookie.IndexOf(':');
    if LColPos <= 0 then Exit;
    LItem      := TFlashItem.Create;
    LItem.Kind := LCookie.Substring(0, LColPos);
    LItem.Text := TNetEncoding.Base64.Decode(LCookie.Substring(LColPos + 1));
    Result.Items.Add(LItem);
  except
    // malformed cookie — ignore
  end;
end;

class procedure TFlash.Clear(const AResponse: THorseResponse);
begin
  AResponse.Cookie(FLASH_COOKIE, '').Path('/').HttpOnly.MaxAge(0);
end;

end.
