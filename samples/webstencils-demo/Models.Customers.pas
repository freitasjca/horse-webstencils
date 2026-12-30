unit Models.Customers;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Customer data access via FireDAC + SQLite.
// SQLite driver registration at unit initialization (delphi-firedac §1).
// All TFDQuery instances are created, used, and freed within one method scope
// (delphi-firedac §2). Multi-step writes use explicit transactions (§3).
//
// Thread safety: a critical section serialises all DB calls, so Horse
// workers don't race on SQLite's write lock.

interface

uses
  System.SysUtils,
  System.SyncObjs,
  System.Generics.Collections,
  FireDAC.Comp.Client,
  FireDAC.Stan.Intf,
  FireDAC.Stan.Option,
  FireDAC.Stan.Error,
  FireDAC.UI.Intf,
  FireDAC.Phys.Intf,
  FireDAC.Stan.Def,
  FireDAC.Stan.Pool,
  FireDAC.Stan.Async,
  FireDAC.Phys,
  FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef,
  FireDAC.Stan.ExprFuncs,
  FireDAC.ConsoleUI.Wait;

type
  {$M+}
  TCustomerItem = class
  private
    FId:        Integer;
    FFirstName: string;
    FLastName:  string;
    FEmail:     string;
    FPhone:     string;
    FCompany:   string;
    FCity:      string;
    function GetFullName: string;
  published
    property Id:        Integer read FId        write FId;
    property FirstName: string  read FFirstName write FFirstName;
    property LastName:  string  read FLastName  write FLastName;
    property Email:     string  read FEmail     write FEmail;
    property Phone:     string  read FPhone     write FPhone;
    property Company:   string  read FCompany   write FCompany;
    property City:      string  read FCity      write FCity;
    property FullName:  string  read GetFullName;
  end;

  TCustomerList = class
  private
    FItems: TObjectList<TCustomerItem>;
    function GetCount: Integer;
    function GetIsEmpty: Boolean;
  public
    constructor Create;
    destructor  Destroy; override;
  published
    property Items:   TObjectList<TCustomerItem> read FItems;
    property Count:   Integer read GetCount;
    property IsEmpty: Boolean read GetIsEmpty;
  end;

  TPaginationInfo = class
  private
    FPage:      Integer;
    FPageSize:  Integer;
    FTotal:     Integer;
    function GetPageCount: Integer;
    function GetHasPrev: Boolean;
    function GetHasNext: Boolean;
    function GetOffset: Integer;
    function GetPrevPage: Integer;
    function GetNextPage: Integer;
  published
    property Page:      Integer read FPage      write FPage;
    property PageSize:  Integer read FPageSize  write FPageSize;
    property Total:     Integer read FTotal     write FTotal;
    property PageCount: Integer read GetPageCount;
    property HasPrev:   Boolean read GetHasPrev;
    property HasNext:   Boolean read GetHasNext;
    property Offset:    Integer read GetOffset;
    property PrevPage:  Integer read GetPrevPage;
    property NextPage:  Integer read GetNextPage;
  end;
  {$M-}

  TCustomerRepo = class
  private
    FConnection: TFDConnection;
    FLock:       TCriticalSection;
    procedure InitSchema;
    procedure SeedIfEmpty;
    function  MapRow(AQuery: TFDQuery): TCustomerItem;
  public
    constructor Create(const ADbPath: string);
    destructor  Destroy; override;

    function GetCustomers(const ASearch: string; APage, APageSize: Integer;
      out APagination: TPaginationInfo): TCustomerList;
    function GetAll: TCustomerList;
    function GetById(AId: Integer): TCustomerItem;
    procedure CreateCustomer(const AFirstName, ALastName, AEmail,
      APhone, ACompany, ACity: string);
    procedure UpdateCustomer(AId: Integer; const AFirstName, ALastName, AEmail,
      APhone, ACompany, ACity: string);
    procedure DeleteCustomer(AId: Integer);
  end;

var
  GCustomerRepo: TCustomerRepo;

procedure InitCustomerRepo(const ADbPath: string);

implementation

{ TCustomerItem }

function TCustomerItem.GetFullName: string;
begin
  Result := FFirstName + ' ' + FLastName;
end;

{ TCustomerList }

constructor TCustomerList.Create;
begin
  inherited;
  FItems := TObjectList<TCustomerItem>.Create(True);
end;

destructor TCustomerList.Destroy;
begin
  FItems.Free;
  inherited;
end;

function TCustomerList.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TCustomerList.GetIsEmpty: Boolean;
begin
  Result := FItems.Count = 0;
end;

{ TPaginationInfo }

function TPaginationInfo.GetPageCount: Integer;
begin
  if FPageSize <= 0 then
    Result := 1
  else
    Result := (FTotal + FPageSize - 1) div FPageSize;
end;

function TPaginationInfo.GetHasPrev: Boolean;
begin
  Result := FPage > 1;
end;

function TPaginationInfo.GetHasNext: Boolean;
begin
  Result := FPage < GetPageCount;
end;

function TPaginationInfo.GetOffset: Integer;
begin
  Result := (FPage - 1) * FPageSize;
end;

function TPaginationInfo.GetPrevPage: Integer;
begin
  Result := FPage - 1;
end;

function TPaginationInfo.GetNextPage: Integer;
begin
  Result := FPage + 1;
end;

{ TCustomerRepo }

constructor TCustomerRepo.Create(const ADbPath: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;

  FConnection := TFDConnection.Create(nil);
  FConnection.Params.DriverID   := 'SQLite';
  FConnection.Params.Database   := ADbPath;
  FConnection.Params.Add('JournalMode=WAL');
  FConnection.Open;

  InitSchema;
  SeedIfEmpty;
end;

destructor TCustomerRepo.Destroy;
begin
  FConnection.Free;
  FLock.Free;
  inherited;
end;

procedure TCustomerRepo.InitSchema;
var
  LQry: TFDQuery;
begin
  LQry := TFDQuery.Create(nil);
  try
    LQry.Connection := FConnection;
    LQry.SQL.Text :=
      'CREATE TABLE IF NOT EXISTS customers (' +
      '  id         INTEGER PRIMARY KEY AUTOINCREMENT,' +
      '  first_name TEXT NOT NULL DEFAULT '''',' +
      '  last_name  TEXT NOT NULL DEFAULT '''',' +
      '  email      TEXT DEFAULT '''',' +
      '  phone      TEXT DEFAULT '''',' +
      '  company    TEXT DEFAULT '''',' +
      '  city       TEXT DEFAULT '''' )';
    LQry.ExecSQL;
  finally
    LQry.Free;
  end;
end;

procedure TCustomerRepo.SeedIfEmpty;
type
  TSeedRow = record
    First, Last, Email, Phone, Company, City: string;
  end;
const
  SEED: array[0..19] of TSeedRow = (
    (First:'Alice';    Last:'Johnson';  Email:'alice@example.com';    Phone:'555-0101'; Company:'Acme Corp';     City:'New York'),
    (First:'Bob';      Last:'Williams'; Email:'bob@example.com';      Phone:'555-0102'; Company:'Globe Ltd';     City:'Los Angeles'),
    (First:'Carol';    Last:'Brown';    Email:'carol@example.com';    Phone:'555-0103'; Company:'Star Inc';      City:'Chicago'),
    (First:'David';    Last:'Jones';    Email:'david@example.com';    Phone:'555-0104'; Company:'Best LLC';      City:'Houston'),
    (First:'Eve';      Last:'Davis';    Email:'eve@example.com';      Phone:'555-0105'; Company:'Fast Co';       City:'Phoenix'),
    (First:'Frank';    Last:'Miller';   Email:'frank@example.com';    Phone:'555-0106'; Company:'Tech Sys';      City:'Philadelphia'),
    (First:'Grace';    Last:'Wilson';   Email:'grace@example.com';    Phone:'555-0107'; Company:'Net Works';     City:'San Antonio'),
    (First:'Henry';    Last:'Moore';    Email:'henry@example.com';    Phone:'555-0108'; Company:'Data Hub';      City:'San Diego'),
    (First:'Ivy';      Last:'Taylor';   Email:'ivy@example.com';      Phone:'555-0109'; Company:'Cloud Nine';    City:'Dallas'),
    (First:'Jack';     Last:'Anderson'; Email:'jack@example.com';     Phone:'555-0110'; Company:'Open Door';     City:'San Jose'),
    (First:'Kate';     Last:'Thomas';   Email:'kate@example.com';     Phone:'555-0111'; Company:'Iron Fist';     City:'Austin'),
    (First:'Leo';      Last:'Jackson';  Email:'leo@example.com';      Phone:'555-0112'; Company:'Blue Sky';      City:'Jacksonville'),
    (First:'Mia';      Last:'White';    Email:'mia@example.com';      Phone:'555-0113'; Company:'Red Dot';       City:'Columbus'),
    (First:'Ned';      Last:'Harris';   Email:'ned@example.com';      Phone:'555-0114'; Company:'Silver Lining'; City:'Fort Worth'),
    (First:'Olivia';   Last:'Martin';   Email:'olivia@example.com';   Phone:'555-0115'; Company:'Gold Rush';     City:'Charlotte'),
    (First:'Pete';     Last:'Garcia';   Email:'pete@example.com';     Phone:'555-0116'; Company:'Quick Fix';     City:'Indianapolis'),
    (First:'Quinn';    Last:'Martinez'; Email:'quinn@example.com';    Phone:'555-0117'; Company:'Sure Shot';     City:'San Francisco'),
    (First:'Rachel';   Last:'Robinson'; Email:'rachel@example.com';   Phone:'555-0118'; Company:'Top Notch';     City:'Seattle'),
    (First:'Sam';      Last:'Clark';    Email:'sam@example.com';      Phone:'555-0119'; Company:'Wide Web';      City:'Denver'),
    (First:'Tina';     Last:'Lewis';    Email:'tina@example.com';     Phone:'555-0120'; Company:'Zero Sum';      City:'Nashville')
  );
var
  LQry: TFDQuery;
  LRow: TSeedRow;
begin
  LQry := TFDQuery.Create(nil);
  try
    LQry.Connection := FConnection;
    LQry.SQL.Text := 'SELECT COUNT(*) FROM customers';
    LQry.Open;
    if LQry.Fields[0].AsInteger > 0 then Exit;
    LQry.Close;

    FConnection.StartTransaction;
    try
      LQry.SQL.Text :=
        'INSERT INTO customers (first_name,last_name,email,phone,company,city)' +
        ' VALUES (:fn,:ln,:em,:ph,:co,:ci)';
      for LRow in SEED do
      begin
        LQry.ParamByName('fn').AsString := LRow.First;
        LQry.ParamByName('ln').AsString := LRow.Last;
        LQry.ParamByName('em').AsString := LRow.Email;
        LQry.ParamByName('ph').AsString := LRow.Phone;
        LQry.ParamByName('co').AsString := LRow.Company;
        LQry.ParamByName('ci').AsString := LRow.City;
        LQry.ExecSQL;
      end;
      FConnection.Commit;
    except
      FConnection.Rollback;
      raise;
    end;
  finally
    LQry.Free;
  end;
end;

function TCustomerRepo.MapRow(AQuery: TFDQuery): TCustomerItem;
begin
  Result            := TCustomerItem.Create;
  Result.FId        := AQuery.FieldByName('id').AsInteger;
  Result.FFirstName := AQuery.FieldByName('first_name').AsString;
  Result.FLastName  := AQuery.FieldByName('last_name').AsString;
  Result.FEmail     := AQuery.FieldByName('email').AsString;
  Result.FPhone     := AQuery.FieldByName('phone').AsString;
  Result.FCompany   := AQuery.FieldByName('company').AsString;
  Result.FCity      := AQuery.FieldByName('city').AsString;
end;

function TCustomerRepo.GetCustomers(const ASearch: string; APage,
  APageSize: Integer; out APagination: TPaginationInfo): TCustomerList;
var
  LQry:   TFDQuery;
  LWhere: string;
  LItem:  TCustomerItem;
begin
  Result := TCustomerList.Create;
  APagination := TPaginationInfo.Create;
  APagination.Page     := APage;
  APagination.PageSize := APageSize;

  if ASearch <> '' then
    LWhere := ' WHERE first_name LIKE :q OR last_name LIKE :q' +
              ' OR email LIKE :q OR company LIKE :q'
  else
    LWhere := '';

  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;

      LQry.SQL.Text := 'SELECT COUNT(*) FROM customers' + LWhere;
      if ASearch <> '' then
        LQry.ParamByName('q').AsString := '%' + ASearch + '%';
      LQry.Open;
      APagination.Total := LQry.Fields[0].AsInteger;
      LQry.Close;

      LQry.SQL.Text :=
        'SELECT id,first_name,last_name,email,phone,company,city' +
        ' FROM customers' + LWhere +
        ' ORDER BY last_name, first_name' +
        ' LIMIT :lim OFFSET :ofs';
      if ASearch <> '' then
        LQry.ParamByName('q').AsString := '%' + ASearch + '%';
      LQry.ParamByName('lim').AsInteger := APageSize;
      LQry.ParamByName('ofs').AsInteger := APagination.Offset;
      LQry.Open;

      while not LQry.Eof do
      begin
        LItem := MapRow(LQry);
        Result.Items.Add(LItem);
        LQry.Next;
      end;
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TCustomerRepo.GetAll: TCustomerList;
var
  LQry:  TFDQuery;
  LItem: TCustomerItem;
begin
  Result := TCustomerList.Create;
  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;
      LQry.SQL.Text :=
        'SELECT id,first_name,last_name,email,phone,company,city' +
        ' FROM customers ORDER BY last_name, first_name';
      LQry.Open;
      while not LQry.Eof do
      begin
        LItem := MapRow(LQry);
        Result.Items.Add(LItem);
        LQry.Next;
      end;
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TCustomerRepo.GetById(AId: Integer): TCustomerItem;
var
  LQry: TFDQuery;
begin
  Result := nil;
  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;
      LQry.SQL.Text :=
        'SELECT id,first_name,last_name,email,phone,company,city' +
        ' FROM customers WHERE id = :id';
      LQry.ParamByName('id').AsInteger := AId;
      LQry.Open;
      if not LQry.IsEmpty then
        Result := MapRow(LQry);
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCustomerRepo.CreateCustomer(const AFirstName, ALastName, AEmail,
  APhone, ACompany, ACity: string);
var
  LQry: TFDQuery;
begin
  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;
      LQry.SQL.Text :=
        'INSERT INTO customers (first_name,last_name,email,phone,company,city)' +
        ' VALUES (:fn,:ln,:em,:ph,:co,:ci)';
      LQry.ParamByName('fn').AsString := AFirstName;
      LQry.ParamByName('ln').AsString := ALastName;
      LQry.ParamByName('em').AsString := AEmail;
      LQry.ParamByName('ph').AsString := APhone;
      LQry.ParamByName('co').AsString := ACompany;
      LQry.ParamByName('ci').AsString := ACity;
      LQry.ExecSQL;
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCustomerRepo.UpdateCustomer(AId: Integer;
  const AFirstName, ALastName, AEmail, APhone, ACompany, ACity: string);
var
  LQry: TFDQuery;
begin
  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;
      LQry.SQL.Text :=
        'UPDATE customers SET first_name=:fn, last_name=:ln, email=:em,' +
        ' phone=:ph, company=:co, city=:ci WHERE id=:id';
      LQry.ParamByName('fn').AsString  := AFirstName;
      LQry.ParamByName('ln').AsString  := ALastName;
      LQry.ParamByName('em').AsString  := AEmail;
      LQry.ParamByName('ph').AsString  := APhone;
      LQry.ParamByName('co').AsString  := ACompany;
      LQry.ParamByName('ci').AsString  := ACity;
      LQry.ParamByName('id').AsInteger := AId;
      LQry.ExecSQL;
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TCustomerRepo.DeleteCustomer(AId: Integer);
var
  LQry: TFDQuery;
begin
  FLock.Enter;
  try
    LQry := TFDQuery.Create(nil);
    try
      LQry.Connection := FConnection;
      LQry.SQL.Text := 'DELETE FROM customers WHERE id=:id';
      LQry.ParamByName('id').AsInteger := AId;
      LQry.ExecSQL;
    finally
      LQry.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

procedure InitCustomerRepo(const ADbPath: string);
begin
  if GCustomerRepo <> nil then Exit;
  GCustomerRepo := TCustomerRepo.Create(ADbPath);
end;

var
  GSQLiteDriverLink: TFDPhysSQLiteDriverLink;

initialization
  GSQLiteDriverLink := TFDPhysSQLiteDriverLink.Create(nil);

finalization
  FreeAndNil(GCustomerRepo);
  FreeAndNil(GSQLiteDriverLink);

end.
