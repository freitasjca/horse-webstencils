unit Models.Tasks;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// In-memory task list — global singleton, process lifetime.
// All task objects are owned by GTasks; callers must not free them.
//
// Thread safety: writes are serialised; template rendering reads are unprotected
// (acceptable for a demo — use horse-session for per-user state in production).

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections;

type
  {$M+}
  TTaskItem = class
  private
    FId:          Integer;
    FDescription: string;
    FCompleted:   Boolean;
    function GetCompletedStr: string;
    function GetTaskStyle: string;
    function GetCheckIcon: string;
  published
    property Id:           Integer read FId;
    property Description:  string  read FDescription write FDescription;
    property Completed:    Boolean read FCompleted   write FCompleted;
    property CompletedStr: string  read GetCompletedStr;
    property TaskStyle:    string  read GetTaskStyle;
    property CheckIcon:    string  read GetCheckIcon;
  end;

  TTasks = class
  private
    FItems:  TObjectList<TTaskItem>;
    FNextId: Integer;
    FLock:   TCriticalSection;
    function GetCount: Integer;
    function GetCompletedCount: Integer;
    function GetIsEmpty: Boolean;
    function FindById(AId: Integer): TTaskItem;
  public
    constructor Create;
    destructor  Destroy; override;

    procedure AddTask(const ADescription: string);
    procedure EditTask(AId: Integer; const ADescription: string);
    procedure DeleteTask(AId: Integer);
    procedure ToggleCompleted(AId: Integer);
    procedure ResetToDefaults;
  published
    property Items:          TObjectList<TTaskItem> read FItems;
    property Count:          Integer read GetCount;
    property CompletedCount: Integer read GetCompletedCount;
    property IsEmpty:        Boolean read GetIsEmpty;
  end;
  {$M-}

var
  GTasks: TTasks;

implementation

const
  DEFAULT_TASKS: array[0..6] of string = (
    'Buy groceries',
    'Read a book',
    'Call the dentist',
    'Write unit tests',
    'Review pull request',
    'Update documentation',
    'Send weekly report'
  );

{ TTaskItem }

function TTaskItem.GetCompletedStr: string;
begin
  if FCompleted then Result := 'done' else Result := 'pending';
end;

function TTaskItem.GetTaskStyle: string;
begin
  if FCompleted then
    Result := 'text-decoration:line-through; color:#64748b;'
  else
    Result := '';
end;

function TTaskItem.GetCheckIcon: string;
begin
  if FCompleted then Result := #$2705 else Result := #$26AA;
end;

{ TTasks }

constructor TTasks.Create;
begin
  inherited;
  FItems  := TObjectList<TTaskItem>.Create(True);
  FNextId := 1;
  FLock   := TCriticalSection.Create;
  ResetToDefaults;
end;

destructor TTasks.Destroy;
begin
  FItems.Free;
  FLock.Free;
  inherited;
end;

function TTasks.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TTasks.GetIsEmpty: Boolean;
begin
  Result := FItems.Count = 0;
end;

function TTasks.GetCompletedCount: Integer;
var
  LItem: TTaskItem;
begin
  Result := 0;
  for LItem in FItems do
    if LItem.FCompleted then
      Inc(Result);
end;

function TTasks.FindById(AId: Integer): TTaskItem;
var
  LItem: TTaskItem;
begin
  Result := nil;
  for LItem in FItems do
    if LItem.FId = AId then
    begin
      Result := LItem;
      Exit;
    end;
end;

procedure TTasks.AddTask(const ADescription: string);
var
  LItem: TTaskItem;
begin
  FLock.Enter;
  try
    LItem             := TTaskItem.Create;
    LItem.FId         := FNextId;
    LItem.FDescription := ADescription;
    LItem.FCompleted  := False;
    FItems.Add(LItem);
    Inc(FNextId);
  finally
    FLock.Leave;
  end;
end;

procedure TTasks.EditTask(AId: Integer; const ADescription: string);
var
  LItem: TTaskItem;
begin
  FLock.Enter;
  try
    LItem := FindById(AId);
    if Assigned(LItem) then
      LItem.FDescription := ADescription;
  finally
    FLock.Leave;
  end;
end;

procedure TTasks.DeleteTask(AId: Integer);
var
  LItem: TTaskItem;
begin
  FLock.Enter;
  try
    LItem := FindById(AId);
    if Assigned(LItem) then
      FItems.Remove(LItem);
  finally
    FLock.Leave;
  end;
end;

procedure TTasks.ToggleCompleted(AId: Integer);
var
  LItem: TTaskItem;
begin
  FLock.Enter;
  try
    LItem := FindById(AId);
    if Assigned(LItem) then
      LItem.FCompleted := not LItem.FCompleted;
  finally
    FLock.Leave;
  end;
end;

procedure TTasks.ResetToDefaults;
var
  LDesc: string;
  LItem: TTaskItem;
begin
  FLock.Enter;
  try
    FItems.Clear;
    FNextId := 1;
    for LDesc in DEFAULT_TASKS do
    begin
      LItem             := TTaskItem.Create;
      LItem.FId         := FNextId;
      LItem.FDescription := LDesc;
      LItem.FCompleted  := False;
      FItems.Add(LItem);
      Inc(FNextId);
    end;
  finally
    FLock.Leave;
  end;
end;

initialization
  GTasks := TTasks.Create;

finalization
  GTasks.Free;
  GTasks := nil;

end.
