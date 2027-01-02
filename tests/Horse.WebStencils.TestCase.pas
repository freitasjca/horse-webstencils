unit Horse.WebStencils.TestCase;

// In-process DUnitX tests for Horse.WebStencils.
// No HTTP server required — exercises Content() directly.
//
// Build:
//   File -> New -> Console Application, then add units to search path:
//     ..\src                 (horse-webstencils/src)
//     ..\..\horse\src        (sibling Horse repo)
//   DUnitX is in the RAD Studio library path; no explicit entry needed.
//   Platform: Win32 or Win64 (Delphi 12.2 Athens Update 2 minimum).

{$IFDEF FPC}
  {$FATAL horse-webstencils requires Delphi RAD Studio 12.2 Athens Update 2 or newer}
{$ENDIF}

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.IOUtils,
  System.Generics.Collections,
  Horse.Exception,
  Horse.Commons,
  Horse.WebStencils,
  Web.Stencils;

type
  // View-model used by multiple tests.
  // {$M+} required so WebStencils' RTTI walker finds the published properties.
  {$M+}
  TTestItem = class
  private
    FName:    string;
    FValue:   Integer;
    FVisible: Boolean;
  published
    property Name:    string  read FName    write FName;
    property Value:   Integer read FValue   write FValue;
    property Visible: Boolean read FVisible write FVisible;
  end;
  {$M-}

  [TestFixture]
  THorseWebStencilsTests = class
  private
    FTempDir:              string;
    FSavedViewPath:        string;
    FSavedDefaultExt:      string;
    FSavedConfigure:       THorseWebStencilsConfigureProc;
    FSavedUnauthorized:    string;

    procedure WriteTemplate(const AName, AContent: string);
    function  MakeViewData(const AKey: string; AObj: TObject): TDictionary<string, TObject>;
    procedure AssertContentFails(const AViewName: string;
      const AViewData: TDictionary<string, TObject>; const ALoggedIn: Boolean;
      const ARoles: string; const AStatus: THTTPStatus; const AErrorPart: string);
    procedure CheckIncludeEscapeRefused(const ADirective: string);
  public
    [SetUp]
    procedure SetUp;
    [TearDown]
    procedure TearDown;

    // ── Class properties ──────────────────────────────────────────────────────
    [Test]
    procedure TestViewPath_SetAndRead;
    [Test]
    procedure TestDefaultExtension_SetAndRead;

    // ── Content rendering ─────────────────────────────────────────────────────
    [Test]
    procedure TestContent_SimpleLiteral;
    [Test]
    procedure TestContent_ObjectRttiBinding;
    [Test]
    procedure TestContent_UnicodeCharPassThrough;

    // ── Error cases ───────────────────────────────────────────────────────────
    [Test]
    procedure TestContent_FileNotFound_RaisesHorseException;
    [Test]
    procedure TestContent_PathTraversal_RaisesHorseException;

    // ── Authentication ────────────────────────────────────────────────────────
    [Test]
    procedure TestContent_LoginRequired_NotLoggedIn_Raises401;
    [Test]
    procedure TestContent_LoginRequired_LoggedIn_Renders;
    [Test]
    procedure TestContent_LoginRequired_WrongRole_Raises403;
    [Test]
    procedure TestContent_LoginRequired_CorrectRole_Renders;

    // ── Include containment ───────────────────────────────────────────────────
    [Test]
    procedure TestInclude_InsideViewPath_Renders;
    [Test]
    procedure TestInclude_Import_Escape_Refused;
    [Test]
    procedure TestInclude_LayoutPage_Escape_Refused;
    [Test]
    procedure TestInclude_AddPage_Escape_Refused;
    [Test]
    procedure TestInclude_Missing_Raises500;

    // ── Hooks ─────────────────────────────────────────────────────────────────
    [Test]
    procedure TestOnProcessorConfigure_FiredOnEachRequest;
    [Test]
    procedure TestAddInitVar_LazyInit;
  end;

implementation

{ THorseWebStencilsTests }

procedure THorseWebStencilsTests.SetUp;
begin
  FSavedViewPath     := THorseWebStencilsView.ViewPath;
  FSavedDefaultExt   := THorseWebStencilsView.DefaultExtension;
  FSavedConfigure    := THorseWebStencilsView.OnProcessorConfigure;
  FSavedUnauthorized := THorseWebStencilsView.UnauthorizedViewName;

  FTempDir := TPath.Combine(TPath.GetTempPath,
                Format('ws_test_%d_%d', [Random(High(Integer)), Random(High(Integer))]));
  TDirectory.CreateDirectory(FTempDir);

  THorseWebStencilsView.ViewPath               := FTempDir;
  THorseWebStencilsView.DefaultExtension       := 'html';
  THorseWebStencilsView.OnProcessorConfigure   := nil;
  // Set a non-existent unauthorized template so auth tests don't attempt to
  // render a file that isn't there — Render falls back to EHorseException
  // when the unauthorized view is missing, which is what Content() raises too.
  THorseWebStencilsView.UnauthorizedViewName   := '__no_such_template__';
end;

procedure THorseWebStencilsTests.TearDown;
begin
  THorseWebStencilsView.ViewPath             := FSavedViewPath;
  THorseWebStencilsView.DefaultExtension     := FSavedDefaultExt;
  THorseWebStencilsView.OnProcessorConfigure := FSavedConfigure;
  THorseWebStencilsView.UnauthorizedViewName := FSavedUnauthorized;

  if TDirectory.Exists(FTempDir) then
    TDirectory.Delete(FTempDir, True);
end;

procedure THorseWebStencilsTests.WriteTemplate(const AName, AContent: string);
begin
  TFile.WriteAllText(TPath.Combine(FTempDir, AName), AContent, TEncoding.UTF8);
end;

function THorseWebStencilsTests.MakeViewData(const AKey: string;
  AObj: TObject): TDictionary<string, TObject>;
begin
  Result := TDictionary<string, TObject>.Create;
  Result.Add(AKey, AObj);
end;

// Content must raise EHorseException with the given status and error text.
// EHorseException keeps its text in Error, not Message.
procedure THorseWebStencilsTests.AssertContentFails(const AViewName: string;
  const AViewData: TDictionary<string, TObject>; const ALoggedIn: Boolean;
  const ARoles: string; const AStatus: THTTPStatus; const AErrorPart: string);
var
  LRaised: Boolean;
  LStatus: Integer;
  LError:  string;
  LHTML:   string;
begin
  LRaised := False;
  LStatus := 0;
  LError  := '';
  LHTML   := '';
  try
    LHTML := THorseWebStencilsView.Content(
      AViewName, AViewData, nil, ALoggedIn, ARoles);
  except
    on E: EHorseException do
    begin
      LRaised := True;
      LStatus := Ord(E.Status());
      LError  := E.Error();
    end;
  end;
  Assert.IsTrue(LRaised, 'Expected EHorseException but Content returned: ' + LHTML);
  Assert.AreEqual<Integer>(Ord(AStatus), LStatus, 'Wrong HTTP status; error: ' + LError);
  Assert.Contains(LError, AErrorPart);
end;

// ── Class properties ──────────────────────────────────────────────────────────

procedure THorseWebStencilsTests.TestViewPath_SetAndRead;
var
  LPath: string;
begin
  LPath := TPath.Combine(TPath.GetTempPath, 'ws_vp_test');
  THorseWebStencilsView.ViewPath := LPath;
  Assert.AreEqual(LPath, THorseWebStencilsView.ViewPath);
end;

procedure THorseWebStencilsTests.TestDefaultExtension_SetAndRead;
begin
  THorseWebStencilsView.DefaultExtension := 'htm';
  Assert.AreEqual('htm', THorseWebStencilsView.DefaultExtension);
  THorseWebStencilsView.DefaultExtension := 'html';  // restore for other tests
end;

// ── Content rendering ─────────────────────────────────────────────────────────

procedure THorseWebStencilsTests.TestContent_SimpleLiteral;
var
  LHTML: string;
begin
  WriteTemplate('hello.html', '<p>Hello World</p>');
  LHTML := THorseWebStencilsView.Content('hello');
  Assert.Contains(LHTML, '<p>Hello World</p>',
    'Content should return the literal template text');
end;

procedure THorseWebStencilsTests.TestContent_ObjectRttiBinding;
var
  LItem:    TTestItem;
  LData:    TDictionary<string, TObject>;
  LHTML:    string;
begin
  LItem        := TTestItem.Create;
  LData        := TDictionary<string, TObject>.Create;
  try
    LItem.Name  := 'Alice';
    LItem.Value := 42;
    LData.Add('item', LItem);

    WriteTemplate('person.html', '<p>@item.Name</p><span>@item.Value</span>');
    LHTML := THorseWebStencilsView.Content('person', LData);

    Assert.Contains(LHTML, 'Alice',
      'Published Name property should appear in output');
    Assert.Contains(LHTML, '42',
      'Published integer Value property should appear in output');
  finally
    LData.Free;
    LItem.Free;
  end;
end;

procedure THorseWebStencilsTests.TestContent_UnicodeCharPassThrough;
var
  LItem: TTestItem;
  LData: TDictionary<string, TObject>;
  LHTML: string;
begin
  LItem := TTestItem.Create;
  LData := TDictionary<string, TObject>.Create;
  try
    // The U+2705 CHECK MARK emoji — this is what Models.Tasks uses for
    // completed tasks; HTML entities like &#9989; get double-escaped instead.
    LItem.Name := #$2705;
    LData.Add('item', LItem);

    WriteTemplate('emoji.html', '<span>@item.Name</span>');
    LHTML := THorseWebStencilsView.Content('emoji', LData);

    Assert.Contains(LHTML, #$2705,
      'Unicode characters in RTTI-bound properties should pass through unchanged');
  finally
    LData.Free;
    LItem.Free;
  end;
end;

// ── Error cases ───────────────────────────────────────────────────────────────

procedure THorseWebStencilsTests.TestContent_FileNotFound_RaisesHorseException;
begin
  // Template file does not exist — Content must raise EHorseException
  Assert.WillRaise(
    procedure
    begin
      THorseWebStencilsView.Content('no_such_view_xyzzy');
    end,
    EHorseException,
    'Missing template should raise EHorseException'
  );
end;

procedure THorseWebStencilsTests.TestContent_PathTraversal_RaisesHorseException;
begin
  // A view name that escapes the ViewPath must be refused before any disk read
  Assert.WillRaise(
    procedure
    begin
      THorseWebStencilsView.Content('../escape');
    end,
    EHorseException,
    'Path-traversal view name should raise EHorseException'
  );
end;

// ── Authentication ────────────────────────────────────────────────────────────

procedure THorseWebStencilsTests.TestContent_LoginRequired_NotLoggedIn_Raises401;
begin
  WriteTemplate('protected.html', '@LoginRequired<p>Secret content</p>');
  AssertContentFails('protected', nil, {LoggedIn=}False, '',
    THTTPStatus.Unauthorized, 'Authentication required');
end;

procedure THorseWebStencilsTests.TestContent_LoginRequired_LoggedIn_Renders;
var
  LHTML: string;
begin
  WriteTemplate('protected.html', '@LoginRequired<p>Secret content</p>');
  LHTML := THorseWebStencilsView.Content('protected', nil, nil, {LoggedIn=}True);
  Assert.Contains(LHTML, '<p>Secret content</p>',
    '@LoginRequired with LoggedIn=True should render the page body');
end;

procedure THorseWebStencilsTests.TestContent_LoginRequired_WrongRole_Raises403;
begin
  WriteTemplate('admin.html', '@LoginRequired(admin)<p>Admin panel</p>');
  AssertContentFails('admin', nil, {LoggedIn=}True, 'editor',
    THTTPStatus.Forbidden, 'Insufficient role');
end;

procedure THorseWebStencilsTests.TestContent_LoginRequired_CorrectRole_Renders;
var
  LHTML: string;
begin
  WriteTemplate('admin.html', '@LoginRequired(admin)<p>Admin panel</p>');
  LHTML := THorseWebStencilsView.Content(
    'admin', nil, nil, {LoggedIn=}True, {Roles=}'admin');
  Assert.Contains(LHTML, '<p>Admin panel</p>',
    '@LoginRequired(admin) with correct role should render');
end;

// ── Include containment ───────────────────────────────────────────────────────
// The file name comes from a variable because that is the exploitable form, and
// because Delphi 12.2's parser does not accept a literal name starting with '..'.

// ViewPath is <temp>\views; the secret sits one level above it.  Against
// v0.3.3 this fails: Content returns the secret instead of raising.
procedure THorseWebStencilsTests.CheckIncludeEscapeRefused(const ADirective: string);
var
  LItem:     TTestItem;
  LViewData: TDictionary<string, TObject>;
begin
  TDirectory.CreateDirectory(TPath.Combine(FTempDir, 'views'));
  WriteTemplate('secret.html', '<p>OUTSIDE_SECRET</p>');
  WriteTemplate(TPath.Combine('views', 'page.html'),
    ADirective + ' @(item.Name)' + sLineBreak + '<p>body</p>');
  THorseWebStencilsView.ViewPath := TPath.Combine(FTempDir, 'views');

  LItem := TTestItem.Create;
  try
    LItem.Name := '../secret.html';
    LViewData := MakeViewData('item', LItem);
    try
      AssertContentFails('page', LViewData, False, '',
        THTTPStatus.InternalServerError, 'escapes ViewPath');
    finally
      LViewData.Free;
    end;
  finally
    LItem.Free;
  end;
end;

procedure THorseWebStencilsTests.TestInclude_InsideViewPath_Renders;
var
  LItem:     TTestItem;
  LViewData: TDictionary<string, TObject>;
  LHTML:     string;
begin
  WriteTemplate('partial.html', '<p>PARTIAL_OK</p>');
  WriteTemplate('page.html', '@Import @(item.Name)' + sLineBreak + '<p>body</p>');

  LItem := TTestItem.Create;
  try
    LItem.Name := 'partial.html';
    LViewData := MakeViewData('item', LItem);
    try
      LHTML := THorseWebStencilsView.Content('page', LViewData);
      Assert.Contains(LHTML, 'PARTIAL_OK',
        'An include inside ViewPath must still render');
    finally
      LViewData.Free;
    end;
  finally
    LItem.Free;
  end;
end;

procedure THorseWebStencilsTests.TestInclude_Import_Escape_Refused;
begin
  CheckIncludeEscapeRefused('@Import');
end;

procedure THorseWebStencilsTests.TestInclude_LayoutPage_Escape_Refused;
begin
  CheckIncludeEscapeRefused('@LayoutPage');
end;

procedure THorseWebStencilsTests.TestInclude_AddPage_Escape_Refused;
begin
  CheckIncludeEscapeRefused('@AddPage');
end;

procedure THorseWebStencilsTests.TestInclude_Missing_Raises500;
begin
  WriteTemplate('page.html', '@Import no_such_partial' + sLineBreak + '<p>body</p>');
  AssertContentFails('page', nil, False, '',
    THTTPStatus.InternalServerError, 'include not found');
end;

// ── Hooks ─────────────────────────────────────────────────────────────────────

procedure THorseWebStencilsTests.TestOnProcessorConfigure_FiredOnEachRequest;
var
  LCallCount: Integer;
begin
  LCallCount := 0;
  THorseWebStencilsView.OnProcessorConfigure :=
    procedure(const AProcessor: TWebStencilsProcessor)
    begin
      Inc(LCallCount);
    end;

  WriteTemplate('page.html', '<p>text</p>');
  THorseWebStencilsView.Content('page');
  THorseWebStencilsView.Content('page');

  Assert.AreEqual(2, LCallCount,
    'OnProcessorConfigure must fire once per Content call');
end;

procedure THorseWebStencilsTests.TestAddInitVar_LazyInit;
var
  LItem:          TTestItem;
  LInitCallCount: Integer;
  LHTML:          string;
begin
  LItem          := TTestItem.Create;
  LInitCallCount := 0;
  try
    LItem.Name := 'LazyName';

    WriteTemplate('lazy.html', '<p>@lazy.Name</p>');
    LHTML := THorseWebStencilsView.Content(
      'lazy',
      nil, nil, False, '',
      procedure(const AProcessor: TWebStencilsProcessor)
      begin
        THorseWebStencilsView.AddInitVar(
          AProcessor, 'lazy',
          function: TObject
          begin
            Inc(LInitCallCount);
            Result := LItem;
          end,
          {Owned=}False);
      end
    );

    Assert.Contains(LHTML, 'LazyName',
      'AddInitVar lazy object should be resolved by RTTI');
    Assert.AreEqual(1, LInitCallCount,
      'Init function must fire exactly once per template render');
  finally
    LItem.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(THorseWebStencilsTests);

end.
