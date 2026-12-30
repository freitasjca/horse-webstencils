unit Utils.ViewHelper;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// RenderView — central rendering helper.
// Adds auth + flash to every render call so the layout can display them without
// requiring every route handler to set them up individually.
//
// Objects owned by the helper (auth, flash) are freed after Render returns.
// Objects passed in ARouteData are NOT freed — the caller owns them.

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  Horse.Request,
  Horse.Response,
  Horse.WebStencils,
  Utils.Auth,
  Utils.Flash;

procedure RenderView(
  const AReq:       THorseRequest;
  const ARes:       THorseResponse;
  const AViewName:  string;
  const ARouteData: TDictionary<string, TObject> = nil);

procedure RedirectTo(
  const ARes:  THorseResponse;
  const AUrl:  string;
  const AKind: string = '';
  const AText: string = '');

implementation

procedure RenderView(
  const AReq:       THorseRequest;
  const ARes:       THorseResponse;
  const AViewName:  string;
  const ARouteData: TDictionary<string, TObject> = nil);
var
  LData:  TDictionary<string, TObject>;
  LAuth:  TAuthInfo;
  LFlash: TFlashBag;
  LPair:  TPair<string, TObject>;
begin
  LAuth  := TDemoAuth.ReadAuthInfo(AReq);
  LFlash := TFlash.Read(AReq);
  TFlash.Clear(ARes);  // consume flash; next page load will see no flash

  LData := TDictionary<string, TObject>.Create;
  try
    LData.Add('auth',  LAuth);
    LData.Add('flash', LFlash);

    if Assigned(ARouteData) then
      for LPair in ARouteData do
        LData.AddOrSetValue(LPair.Key, LPair.Value);

    THorseWebStencilsView.Render(ARes, AViewName, LData, AReq,
      LAuth.LoggedIn, LAuth.Role);
  finally
    LData.Free;
    LAuth.Free;
    LFlash.Free;
  end;
end;

procedure RedirectTo(
  const ARes:  THorseResponse;
  const AUrl:  string;
  const AKind: string = '';
  const AText: string = '');
begin
  if (AKind <> '') and (AText <> '') then
    TFlash.Add(ARes, AKind, AText);
  ARes.Status(302);
  ARes.AddHeader('Location', AUrl);
  ARes.Send('');
end;

end.
