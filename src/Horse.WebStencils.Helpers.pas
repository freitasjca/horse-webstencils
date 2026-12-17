unit Horse.WebStencils.Helpers;

{$IFDEF FPC}
  {$FATAL horse-webstencils requires Delphi RAD Studio 12.2 Athens Update 2 or newer - Web.Stencils / REST.Json / System.Bindings.Methods are Delphi-only and have no FPC/Lazarus equivalent}
{$ENDIF}

// ============================================================================
//  Horse.WebStencils.Helpers
//  Optional companion unit — registers custom helper functions into the
//  process-global WebStencils bindings evaluator.
//
//  Usage: add this unit to your project's uses clause (anywhere — typically
//  in the .dpr or the same unit that calls THorseWebStencilsView.ViewPath).
//  No other configuration needed; helpers are active on every
//  TWebStencilsProcessor as soon as the unit's initialization has run.
//
//  Registered helpers:
//    upper(s)    → UpperCase(s)
//    lower(s)    → LowerCase(s)
//    trim(s)     → Trim(s)
//    toJson(obj) → REST.Json serialization of a TObject to a JSON string.
//                  Returns 'null' for a nil object or a non-object value.
//    defined(v)  → True when v is a non-nil object, non-nil interface, or
//                  non-empty string; False for nil objects/empty strings.
//
//  Template usage examples:
//    @(upper(user.Name))
//    @(lower(user.Email))
//    @(trim(message.Body))
//    <script>var cfg = @(toJson(config));</script>
//    @if defined(user) {
//      <p>Welcome, @user.Name</p>
//    }
//
//  Threading: TBindingMethodsFactory is a global registry.  Each helper is
//  registered exactly once from the initialization block (single-threaded
//  at startup).  The helper function bodies are reentrant and safe to call
//  concurrently from multiple request threads.
//
//  Requirements: RAD Studio 12.2 Athens or newer (same as Horse.WebStencils).
// ============================================================================

{$IF RTLVersion < 36.0}
  {$MESSAGE ERROR 'Horse.WebStencils.Helpers requires RAD Studio 12.2 Athens or newer'}
{$IFEND}

interface

// No public API — importing this unit activates the helpers.

implementation

uses
  System.SysUtils,
  System.Rtti,
  REST.Json,
  System.Bindings.Methods,
  System.Bindings.EvalProtocol;

function WrapStr(const AValue: string): IValue;
begin
  Result := TValueWrapper.Create(AValue);
end;

function WrapBool(const AValue: Boolean): IValue;
begin
  Result := TValueWrapper.Create(AValue);
end;

procedure RegisterWebStencilsHelpers;
begin
  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      begin
        if Length(Args) < 1 then
          Result := WrapStr('')
        else
          Result := WrapStr(UpperCase(Args[0].GetValue.AsString));
      end),
      'upper', 'upper', '', True, 'Convert string to uppercase', nil));

  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      begin
        if Length(Args) < 1 then
          Result := WrapStr('')
        else
          Result := WrapStr(LowerCase(Args[0].GetValue.AsString));
      end),
      'lower', 'lower', '', True, 'Convert string to lowercase', nil));

  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      begin
        if Length(Args) < 1 then
          Result := WrapStr('')
        else
          Result := WrapStr(Trim(Args[0].GetValue.AsString));
      end),
      'trim', 'trim', '', True, 'Remove leading and trailing whitespace', nil));

  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      var
        LVal: TValue;
        LObj: TObject;
      begin
        if Length(Args) < 1 then
        begin
          Result := WrapStr('null');
          Exit;
        end;
        LVal := Args[0].GetValue;
        if not LVal.IsObject then
        begin
          Result := WrapStr('null');
          Exit;
        end;
        LObj := LVal.AsObject;
        if not Assigned(LObj) then
        begin
          Result := WrapStr('null');
          Exit;
        end;
        try
          Result := WrapStr(TJson.ObjectToJsonString(LObj));
        except
          on E: Exception do
            Result := WrapStr('null');
        end;
      end),
      'toJson', 'toJson', '', True,
      'Serialize a TObject to a JSON string; returns null for nil or non-objects',
      nil));

  TBindingMethodsFactory.RegisterMethod(
    TMethodDescription.Create(
      MakeInvokable(function(Args: TArray<IValue>): IValue
      var
        LVal: TValue;
      begin
        if Length(Args) < 1 then
        begin
          Result := WrapBool(False);
          Exit;
        end;
        LVal := Args[0].GetValue;
        case LVal.Kind of
          tkClass:
            Result := WrapBool(LVal.AsObject <> nil);
          tkInterface:
            Result := WrapBool(LVal.AsInterface <> nil);
          tkUString, tkWString, tkString:
            Result := WrapBool(LVal.AsString <> '');
        else
          Result := WrapBool(True);
        end;
      end),
      'defined', 'defined', '', True,
      'True when value is a non-nil object, non-nil interface, or non-empty string',
      nil));
end;

initialization
  RegisterWebStencilsHelpers;

end.
