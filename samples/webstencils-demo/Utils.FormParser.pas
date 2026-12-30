unit Utils.FormParser;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Minimal application/x-www-form-urlencoded parser.
// Usage: FormParam(Req.Body, 'fieldname')

interface

uses
  System.SysUtils,
  Horse.Request;

function FormParam(const ABody, AName: string): string;
function FormParamInt(const ABody, AName: string; ADefault: Integer): Integer;

implementation

uses
  System.NetEncoding;

function UrlDecode(const AValue: string): string;
begin
  // Replace form-encoding + → space BEFORE percent-decode,
  // then decode %XX sequences.
  Result := TNetEncoding.URL.Decode(AValue.Replace('+', ' '));
end;

function FormParam(const ABody, AName: string): string;
var
  LPairs: TArray<string>;
  LPart:  string;
  LKV:    TArray<string>;
  LKey:   string;
begin
  Result := '';
  if ABody = '' then Exit;
  LPairs := ABody.Split(['&']);
  for LPart in LPairs do
  begin
    LKV := LPart.Split(['='], 2);
    if Length(LKV) < 2 then Continue;
    LKey := UrlDecode(LKV[0]);
    if SameText(LKey, AName) then
    begin
      Result := UrlDecode(LKV[1]);
      Exit;
    end;
  end;
end;

function FormParamInt(const ABody, AName: string; ADefault: Integer): Integer;
begin
  if not TryStrToInt(FormParam(ABody, AName), Result) then
    Result := ADefault;
end;

end.
