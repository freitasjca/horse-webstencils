unit Routes.Tasks;

{$IFDEF FPC}{$FATAL This sample requires Delphi 12.2+ — WebStencils is Delphi-only}{$ENDIF}

// Task CRUD routes — equivalent of Controllers.Tasks in WebBrokerProject.
//
//  GET  /                  — task list (index page)
//  POST /tasks/add         — create a task
//  GET  /tasks/edit?id=N   — edit form
//  POST /tasks/update      — save edited task
//  POST /tasks/toggle?id=N — toggle completed flag
//  POST /tasks/delete?id=N — delete a task
//  POST /tasks/reset       — restore default task list

interface

procedure RegisterTaskRoutes;

implementation

uses
  System.SysUtils,
  System.Generics.Collections,
  Horse,
  Horse.Request,
  Horse.Response,
  Horse.Callback,
  Models.Tasks,
  Utils.ViewHelper,
  Utils.Flash,
  Utils.FormParser;

procedure RegisterTaskRoutes;
begin
  // GET / — render task list
  THorse.Get('/',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LData: TDictionary<string, TObject>;
    begin
      LData := TDictionary<string, TObject>.Create;
      try
        LData.Add('tasks', GTasks);
        RenderView(Req, Res, 'tasks/index', LData);
      finally
        LData.Free;
      end;
    end);

  // POST /tasks/add — create new task
  THorse.Post('/tasks/add',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBody: string;
      LDesc: string;
    begin
      LBody := Req.Body;
      LDesc := FormParam(LBody, 'description').Trim;
      if LDesc = '' then
        RedirectTo(Res, '/', 'error', 'Task description cannot be empty.')
      else
      begin
        GTasks.AddTask(LDesc);
        RedirectTo(Res, '/', 'success', 'Task added.');
      end;
    end);

  // GET /tasks/edit — show edit form for one task
  THorse.Get('/tasks/edit',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LId:   Integer;
      LTask: TTaskItem;
      LItem: TTaskItem;
      LData: TDictionary<string, TObject>;
    begin
      if not TryStrToInt(Req.Query['id'], LId) then
      begin
        RedirectTo(Res, '/', 'error', 'Invalid task id.');
        Exit;
      end;
      LTask := nil;
      for LItem in GTasks.Items do
        if LItem.Id = LId then
        begin
          LTask := LItem;
          Break;
        end;
      if LTask = nil then
      begin
        RedirectTo(Res, '/', 'error', 'Task not found.');
        Exit;
      end;
      LData := TDictionary<string, TObject>.Create;
      try
        LData.Add('task', LTask);
        RenderView(Req, Res, 'tasks/edit', LData);
      finally
        LData.Free;
      end;
    end);

  // POST /tasks/update — save edited task
  THorse.Post('/tasks/update',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LBody: string;
      LId:   Integer;
      LDesc: string;
    begin
      LBody := Req.Body;
      LId   := StrToIntDef(FormParam(LBody, 'id'), 0);
      LDesc := FormParam(LBody, 'description').Trim;
      if LId = 0 then
        RedirectTo(Res, '/', 'error', 'Invalid task id.')
      else if LDesc = '' then
        RedirectTo(Res, '/tasks/edit?id=' + LId.ToString, 'error',
          'Description cannot be empty.')
      else
      begin
        GTasks.EditTask(LId, LDesc);
        RedirectTo(Res, '/', 'success', 'Task updated.');
      end;
    end);

  // POST /tasks/toggle — toggle completed flag
  THorse.Post('/tasks/toggle',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LId: Integer;
    begin
      if TryStrToInt(Req.Query['id'], LId) then
        GTasks.ToggleCompleted(LId);
      RedirectTo(Res, '/');
    end);

  // POST /tasks/delete — delete task
  THorse.Post('/tasks/delete',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    var
      LId: Integer;
    begin
      if TryStrToInt(Req.Query['id'], LId) then
      begin
        GTasks.DeleteTask(LId);
        RedirectTo(Res, '/', 'success', 'Task deleted.');
      end
      else
        RedirectTo(Res, '/', 'error', 'Invalid task id.');
    end);

  // POST /tasks/reset — restore default task list
  THorse.Post('/tasks/reset',
    procedure(Req: THorseRequest; Res: THorseResponse; Next: TNextProc)
    begin
      GTasks.ResetToDefaults;
      RedirectTo(Res, '/', 'info', 'Tasks reset to defaults.');
    end);
end;

end.
