unit Utils.Config;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Configuration reader.  Priority: config.ini [Section] Key → environment
// variable APP_<SECTION>_<KEY> → default.
// Compatible with the WebBrokerProject's config.ini layout.

interface

uses
  System.SysUtils,
  System.IniFiles,
  System.IOUtils;

type
  TAppConfig = class
  private
    class var FIni: TIniFile;
    class function IniFile: TIniFile; static;
  public
    class destructor Destroy;
    class function ReadString(const ASection, AKey, ADefault: string): string; static;
    class function ReadInteger(const ASection, AKey: string; ADefault: Integer): Integer; static;
    class function ReadBool(const ASection, AKey: string; ADefault: Boolean): Boolean; static;
  end;

implementation

class function TAppConfig.IniFile: TIniFile;
var
  LPath: string;
begin
  if FIni = nil then
  begin
    LPath := TPath.Combine(ExtractFilePath(ParamStr(0)), 'config.ini');
    if TFile.Exists(LPath) then
      FIni := TIniFile.Create(LPath);
  end;
  Result := FIni;
end;

class destructor TAppConfig.Destroy;
begin
  FreeAndNil(FIni);
end;

class function TAppConfig.ReadString(const ASection, AKey, ADefault: string): string;
begin
  if IniFile <> nil then
    Result := IniFile.ReadString(ASection, AKey, '')
  else
    Result := '';
  if Result = '' then
    Result := GetEnvironmentVariable('APP_' + ASection.ToUpper + '_' + AKey.ToUpper);
  if Result = '' then
    Result := ADefault;
end;

class function TAppConfig.ReadInteger(const ASection, AKey: string; ADefault: Integer): Integer;
var
  LStr: string;
begin
  LStr := ReadString(ASection, AKey, '');
  if not TryStrToInt(LStr, Result) then
    Result := ADefault;
end;

class function TAppConfig.ReadBool(const ASection, AKey: string; ADefault: Boolean): Boolean;
var
  LStr: string;
begin
  LStr := ReadString(ASection, AKey, '').ToLower;
  if LStr = '' then
    Result := ADefault
  else
    Result := (LStr = 'true') or (LStr = '1') or (LStr = 'yes') or (LStr = 'on');
end;

end.
