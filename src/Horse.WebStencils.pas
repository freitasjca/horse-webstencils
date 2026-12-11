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
//    THorseWebStencilsView.Render(Res, 'home');                    // no data
//    THorseWebStencilsView.Render(Res, 'users', LViewData, Req);   // with data
//
//  ViewData lifetime:
//    TDictionary<string, TObject> is owned by the caller.  Objects added to
//    it are bound with AddVar(..., owned=False), so the processor never frees
//    them.  Free the dictionary AND any objects you created after Render returns.
// ============================================================================

interface

uses
  Horse.Request,
  Horse.Response,
  Horse.Exception,
  Horse.Commons,
  Web.Stencils,
  System.SysUtils,
  System.IOUtils,
  System.Classes,
  System.Generics.Collections;

type
  THorseWebStencilsView = class
  private
    class var FViewPath: string;
    class var FDefaultExtension: string;
    class function ResolveViewFile(const AViewName: string): string;
  public
    class constructor Create;

    class property ViewPath: string
      read  FViewPath
      write FViewPath;

    class property DefaultExtension: string
      read  FDefaultExtension
      write FDefaultExtension;

    // Render AViewName to an HTML string.
    // AViewData: objects to expose in the template (not owned by the processor).
    // ARequest:  optional — enables @LoginRequired / UserRoles in the template.
    class function Content(
      const AViewName: string;
      const AViewData: TDictionary<string, TObject> = nil;
      const ARequest:  THorseRequest                = nil): string;

    // Render AViewName and write directly to the response.
    // Sets Content-Type: text/html and calls Res.Send.
    class procedure Render(
      const AResponse: THorseResponse;
      const AViewName: string;
      const AViewData: TDictionary<string, TObject> = nil;
      const ARequest:  THorseRequest                = nil);
  end;

implementation

{ THorseWebStencilsView }

class constructor THorseWebStencilsView.Create;
begin
  FViewPath         := 'views';
  FDefaultExtension := 'html';
end;

class function THorseWebStencilsView.ResolveViewFile(
  const AViewName: string): string;
var
  LBase: string;
begin
  LBase := TPath.Combine(FViewPath, AViewName);
  if TPath.GetExtension(LBase) = '' then
    Result := TPath.ChangeExtension(LBase, FDefaultExtension)
  else
    Result := LBase;
end;

class function THorseWebStencilsView.Content(
  const AViewName: string;
  const AViewData: TDictionary<string, TObject>;
  const ARequest:  THorseRequest): string;
var
  LViewFile:  string;
  LProcessor: TWebStencilsProcessor;
  LPair:      TPair<string, TObject>;
begin
  LViewFile := ResolveViewFile(AViewName);

  if not TFile.Exists(LViewFile) then
    raise EHorseException.New
      .Status(THTTPStatus.InternalServerError)
      .Error(Format('WebStencils view not found: %s', [LViewFile]));

  LProcessor := TWebStencilsProcessor.Create(nil);
  try
    LProcessor.InputFileName := LViewFile;
    LProcessor.PathTemplate  := FViewPath;

    if ARequest <> nil then
      LProcessor.WebRequest := ARequest.RawWebRequest;

    if Assigned(AViewData) then
      for LPair in AViewData do
        if Assigned(LPair.Value) then
          LProcessor.AddVar(LPair.Key, LPair.Value, False);

    try
      Result := LProcessor.Content;
    except
      on E: EWebStencilsLoginRequired do
        raise;
      on E: EWebStencilsException do
        raise EHorseException.New
          .Status(THTTPStatus.InternalServerError)
          .Error(Format('WebStencils error in view "%s": %s', [AViewName, E.Message]));
    end;
  finally
    LProcessor.Free;
  end;
end;

class procedure THorseWebStencilsView.Render(
  const AResponse: THorseResponse;
  const AViewName: string;
  const AViewData: TDictionary<string, TObject>;
  const ARequest:  THorseRequest);
begin
  AResponse.ContentType('text/html').Send(Content(AViewName, AViewData, ARequest));
end;

end.
