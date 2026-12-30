unit Routes.Customers;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Customer CRUD routes — equivalent of Controllers.Customers in WebBrokerProject.
//
//  GET  /customers             — paginated list (optional ?q=search&page=N)
//  GET  /customers/add         — add form
//  POST /customers             — create customer
//  GET  /customers/edit?id=N   — edit form
//  POST /customers/update      — save edited customer
//  POST /customers/delete?id=N — delete customer
//  GET  /bigtable              — all customers in one table (no paging)

interface

procedure RegisterCustomerRoutes;

implementation

uses
  System.SysUtils,
  System.Generics.Collections,
  Horse,
  Horse.Request,
  Horse.Response,
  Horse.Callback,
  Models.Customers,
  Utils.ViewHelper,
  Utils.Flash,
  Utils.FormParser;

procedure RegisterCustomerRoutes;
begin
  // GET /customers — paginated customer list with optional search
  THorse.Get('/customers',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LSearch:     string;
      LPage:       Integer;
      LPagination: TPaginationInfo;
      LCustomers:  TCustomerList;
      LData:       TDictionary<string, TObject>;
    begin
      LSearch := Req.Query['q'];
      LPage   := StrToIntDef(Req.Query['page'], 1);
      if LPage < 1 then LPage := 1;

      LCustomers := GCustomerRepo.GetCustomers(LSearch, LPage, 10, LPagination);
      LData := TDictionary<string, TObject>.Create;
      try
        LData.Add('customers',  LCustomers);
        LData.Add('pagination', LPagination);
        RenderView(Req, Res, 'customers/index', LData);
      finally
        LCustomers.Free;
        LPagination.Free;
        LData.Free;
      end;
    end);

  // GET /customers/add — show add form
  THorse.Get('/customers/add',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      RenderView(Req, Res, 'customers/add');
    end);

  // POST /customers — create a new customer
  THorse.Post('/customers',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBody: string;
    begin
      LBody := Req.Body;
      GCustomerRepo.CreateCustomer(
        FormParam(LBody, 'first_name'),
        FormParam(LBody, 'last_name'),
        FormParam(LBody, 'email'),
        FormParam(LBody, 'phone'),
        FormParam(LBody, 'company'),
        FormParam(LBody, 'city'));
      RedirectTo(Res, '/customers', 'success', 'Customer added.');
    end);

  // GET /customers/edit — show edit form for one customer
  THorse.Get('/customers/edit',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LId:       Integer;
      LCustomer: TCustomerItem;
      LData:     TDictionary<string, TObject>;
    begin
      if not TryStrToInt(Req.Query['id'], LId) then
      begin
        RedirectTo(Res, '/customers', 'error', 'Invalid customer id.');
        Exit;
      end;
      LCustomer := GCustomerRepo.GetById(LId);
      if LCustomer = nil then
      begin
        RedirectTo(Res, '/customers', 'error', 'Customer not found.');
        Exit;
      end;
      LData := TDictionary<string, TObject>.Create;
      try
        LData.Add('customer', LCustomer);
        RenderView(Req, Res, 'customers/edit', LData);
      finally
        LCustomer.Free;
        LData.Free;
      end;
    end);

  // POST /customers/update — save edited customer
  THorse.Post('/customers/update',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBody: string;
      LId:   Integer;
    begin
      LBody := Req.Body;
      LId   := FormParamInt(LBody, 'id', 0);
      if LId = 0 then
      begin
        RedirectTo(Res, '/customers', 'error', 'Invalid customer id.');
        Exit;
      end;
      GCustomerRepo.UpdateCustomer(LId,
        FormParam(LBody, 'first_name'),
        FormParam(LBody, 'last_name'),
        FormParam(LBody, 'email'),
        FormParam(LBody, 'phone'),
        FormParam(LBody, 'company'),
        FormParam(LBody, 'city'));
      RedirectTo(Res, '/customers', 'success', 'Customer updated.');
    end);

  // POST /customers/delete — delete a customer
  THorse.Post('/customers/delete',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LId: Integer;
    begin
      if TryStrToInt(Req.Query['id'], LId) then
      begin
        GCustomerRepo.DeleteCustomer(LId);
        RedirectTo(Res, '/customers', 'success', 'Customer deleted.');
      end
      else
        RedirectTo(Res, '/customers', 'error', 'Invalid customer id.');
    end);

  // GET /bigtable — all customers, no pagination (mirrors WebBrokerProject demo)
  THorse.Get('/bigtable',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LCustomers: TCustomerList;
      LData:      TDictionary<string, TObject>;
    begin
      LCustomers := GCustomerRepo.GetAll;
      LData := TDictionary<string, TObject>.Create;
      try
        LData.Add('customers', LCustomers);
        RenderView(Req, Res, 'customers/bigtable', LData);
      finally
        LCustomers.Free;
        LData.Free;
      end;
    end);
end;

end.
