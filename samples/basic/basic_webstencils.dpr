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
end;

begin
  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  RegisterRoutes;

  Writeln('Listening on http://localhost:9000');
  THorse.Listen(9000);
end.
