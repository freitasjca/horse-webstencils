program basic_webstencils;

{$APPTYPE CONSOLE}
{$R *.res}

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Horse,
  Horse.WebStencils;

type
  TPerson = class
  private
    FName:  string;
    FEmail: string;
    FAge:   Integer;
  public
    property Name:  string  read FName  write FName;
    property Email: string  read FEmail write FEmail;
    property Age:   Integer read FAge   write FAge;
  end;

procedure RegisterRoutes;
begin
  // Static template — no data
  THorse.Get('/about',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'about');
    end);

  // Template with a single object bound as a named variable
  THorse.Get('/person/:name',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LPerson:   TPerson;
      LViewData: TDictionary<string, TObject>;
    begin
      LPerson := TPerson.Create;
      try
        LPerson.Name  := Req.Params['name'];
        LPerson.Email := LPerson.Name.ToLower + '@example.com';
        LPerson.Age   := 30;

        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('person', LPerson);
          THorseWebStencilsView.Render(Res, 'person', LViewData, Req);
        finally
          LViewData.Free;
        end;
      finally
        LPerson.Free;
      end;
    end);

  // Home page — both Req and ViewData passed
  THorse.Get('/',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'index', nil, Req);
    end);

  // Admin route — drives the @LoginRequired probes.  Query params let the
  // gate script flip the session state without needing a real auth backend:
  //   /admin?logged=0            — not logged in → EWebStencilsLoginRequired
  //   /admin?logged=1&role=user  — logged but wrong role → EWebStencilsLoginRequired
  //   /admin?logged=1&role=admin — logged + correct role → 200 with admin content
  THorse.Get('/admin',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LLoggedIn: Boolean;
      LRoles:    string;
    begin
      LLoggedIn := Req.Query['logged'] = '1';
      LRoles    := Req.Query['role'];
      THorseWebStencilsView.Render(Res, 'admin', nil, Req, LLoggedIn, LRoles);
    end);

  // View route — the view name comes straight from the query string so the
  // gate can probe the path-traversal reject in ResolveViewFile with a
  // `?name=../something` payload.  Defaults to 'about' when the query is
  // empty so the route has a happy path for manual exploration too.
  THorse.Get('/view',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LView: string;
    begin
      LView := Req.Query['name'];
      if LView = '' then
        LView := 'about';
      THorseWebStencilsView.Render(Res, LView);
    end);
end;

begin
  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  RegisterRoutes;

  Writeln('Listening on http://localhost:9000');
  THorse.Listen(9000);
end.
