program Horse.WebStencils.Tests;

// Horse.WebStencils in-process unit test runner (DUnitX).
// Requires Delphi 12.2 Athens Update 2 or later (Web.Stencils unavailable on
// earlier versions and on FPC/Lazarus).
//
// === IDE setup (one time per .dproj) ========================================
// File -> New -> Console Application -> Platform: Win32 or Win64
// Project -> Options -> Delphi Compiler -> Search Path, add:
//   ..\src
//   ..\..\horse\src
// (DUnitX ships with RAD Studio and needs no extra path.)
//
// === Building ================================================================
// Use the matching .dproj:
//   tests/Horse.WebStencils.Tests.dproj         (Delphi 12.2)
//   tests/Horse.WebStencils.Tests_D13.dproj     (Delphi 13+)
// Or open this .dpr directly: File -> Open -> switch type to "Delphi Project"
//
// === Running ================================================================
// Project -> Run (F9) — results appear on the console.
// Exit code: 0 = all tests passed, 1 = one or more failures.
// An XML NUnit report is written to <OutputDir>/results.xml.
// ============================================================================

{$APPTYPE CONSOLE}

{$IFDEF FPC}
  {$FATAL horse-webstencils requires Delphi RAD Studio 12.2 Athens Update 2 or newer}
{$ENDIF}

{$R *.res}

uses
  System.SysUtils,
  System.IOUtils,
  DUnitX.TestFramework,
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  Horse.WebStencils.TestCase in 'Horse.WebStencils.TestCase.pas';

var
  LRunner:    ITestRunner;
  LResults:   IRunResults;
  LLogger:    ITestLogger;
  LNUnit:     ITestLogger;
  LNUnitPath: string;
begin
  Randomize;

  WriteLn(Format('compiler: Delphi %s (CV %.1f)', [
    {$IF CompilerVersion >= 37.0}
    '13 Florence'
    {$ELSEIF CompilerVersion >= 36.0}
    '12.x Athens'
    {$ELSE}
    '< 12 (unsupported)'
    {$IFEND},
    CompilerVersion]));
  WriteLn;

  LRunner := TDUnitX.CreateRunner;
  LRunner.UseRTTI := True;

  LLogger := TDUnitXConsoleLogger.Create(True);
  LRunner.AddLogger(LLogger);

  LNUnitPath := TPath.Combine(TPath.GetDirectoryName(ParamStr(0)), 'results.xml');
  LNUnit     := TDUnitXXMLNUnitFileLogger.Create(LNUnitPath);
  LRunner.AddLogger(LNUnit);

  try
    LResults := LRunner.Execute;
    if not LResults.AllPassed then
      ExitCode := 1;
  except
    on E: Exception do
    begin
      Writeln('Fatal: ', E.Message);
      ExitCode := 2;
    end;
  end;
end.
