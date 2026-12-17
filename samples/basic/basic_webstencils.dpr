program basic_webstencils;

{$APPTYPE CONSOLE}
{$R *.res}

uses
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Web.Stencils,
  Horse,
  Horse.WebStencils,
  Horse.WebStencils.Helpers;

type
  TPerson = class
  private
    FName:  string;
    FEmail: string;
    FAge:   Integer;
  published
    property Name:  string  read FName  write FName;
    property Email: string  read FEmail write FEmail;
    property Age:   Integer read FAge   write FAge;
  end;

  THookSentinel = class
  private
    FMarker: string;
  public
    property Marker: string read FMarker write FMarker;
  end;

  TTextHolder = class
  private
    FValue: string;
  public
    property Value: string read FValue write FValue;
  end;

var
  GSentinel: THookSentinel;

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

  // Sentinel route — proves OnProcessorConfigure fires per-request.  The hook
  // registered in the main block AddVar's the global GSentinel; the template
  // renders @hookSentinel.Marker.  If the body contains the marker string,
  // the hook ran before Content.
  THorse.Get('/sentinel',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'sentinel');
    end);

  // Escape-contexts route — renders the same @holder.Value in HTML text,
  // HTML attribute, URL, inline JavaScript, and inline CSS positions.  The
  // gate's context-escape probe inspects the body to find out which contexts
  // escape a `"` character and which leave it raw.
  THorse.Get('/escapes',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LHolder:   TTextHolder;
      LViewData: TDictionary<string, TObject>;
    begin
      LHolder := TTextHolder.Create;
      try
        LHolder.Value := Req.Query['text'];
        LViewData := TDictionary<string, TObject>.Create;
        try
          LViewData.Add('holder', LHolder);
          THorseWebStencilsView.Render(Res, 'escape-contexts', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LHolder.Free;
      end;
    end);

  // Layout-slots route — drives the @AddPage/@ExtraHeader/@RenderHeader/
  // @RenderPages probes.  The template uses all four layout-composition
  // directives so the gate can assert each one contributed to the response.
  THorse.Get('/layout-slots',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      THorseWebStencilsView.Render(Res, 'layout-slots');
    end);

  // Helpers-demo route — drives the custom helper probes (upper, lower,
  // toJson, defined).  The :name segment is the input so the gate can verify
  // case transformation against a known value.
  THorse.Get('/helpers/:name',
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
          THorseWebStencilsView.Render(Res, 'helpers-demo', LViewData);
        finally
          LViewData.Free;
        end;
      finally
        LPerson.Free;
      end;
    end);
end;

begin
  // Instantiate the hook sentinel BEFORE registering the hook or starting
  // THorse.Listen.  The marker is a value only this program emits so the
  // gate's assertion on the response body is tight.  Object leaks on
  // shutdown — acceptable for a demo; the OS reclaims memory on exit.
  GSentinel := THookSentinel.Create;
  GSentinel.Marker := 'HOOK_ACTIVE_c0ffee';

  // Register a per-request configuration hook.  Runs after the engine has
  // installed OnFile and set UserLoggedIn/UserRoles, and before Content.
  THorseWebStencilsView.OnProcessorConfigure :=
    procedure(const AProcessor: TWebStencilsProcessor)
    begin
      AProcessor.AddVar('hookSentinel', GSentinel, {Owned=}False);
    end;

  THorseWebStencilsView.ViewPath :=
    TPath.Combine(ExtractFilePath(ParamStr(0)), 'views');

  RegisterRoutes;

  Writeln('Listening on http://localhost:9000');
  THorse.Listen(9000);
end.
