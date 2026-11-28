program Typewriter_FontDpiTests;

// Copyright (c) 2026 VRAMの魔術師 / SPDX-License-Identifier: GPL-3.0-only
// 本番AUF2のフォントUIだけを開き、DPI・モニター内配置・保存動作を検査する。
{$APPTYPE CONSOLE}
{$R+}{$Q+}

uses System.SysUtils, System.IOUtils, System.Types, System.Math,
  Winapi.Windows, Winapi.Messages, Winapi.MultiMon, Vcl.Graphics, Vcl.Imaging.pngimage,
  AviUtl2FilterTypes in '..\Source\Lib\AviUtl2FilterTypes.pas',
  Typewriter_Types in '..\Source\Common\Typewriter_Types.pas';

type
  TGetTable = function: PFILTER_PLUGIN_TABLE; cdecl;
  TInitialize = function(Version: Cardinal): Byte; cdecl;
  TUninitialize = procedure; cdecl;
  PItem = ^TItem;
  TItem = record Kind,Name: PWideChar end;
  TAction = (uaApply,uaCancel,uaUnchanged,uaFractional);

const DPIS: array[0..9] of Integer = (96,120,144,168,192,216,240,264,288,96);

var
  Dialog,Preview,Scroll,OK,Cancel: HWND;
  TimerID: UINT_PTR;
  Stage,Ticks,Checks,InitialDpi,CurrentDpi,WriteCount: Integer;
  Action: TAction;
  Failure,OutputDirectory: string;
  FontJSON: UTF8String;
  InitialSizes: array[0..1] of Double;
  NumericEdits: Integer;

function PrintWindow(Wnd: HWND; DC: HDC; Flags: UINT): BOOL; stdcall; external 'user32.dll';

procedure Check(Value: Boolean; const MessageText: string);
begin Inc(Checks); if not Value then raise Exception.Create(MessageText) end;

function TextOf(Wnd: HWND): string;
var Buffer: array[0..511] of Char;
begin GetWindowText(Wnd,Buffer,Length(Buffer)); Result:=Buffer end;

function FindDialog(Wnd: HWND; Param: LPARAM): BOOL; stdcall;
var Name: array[0..127] of Char;
begin
  GetClassName(Wnd,Name,Length(Name));
  if string(Name)='TFontForm' then Dialog:=Wnd;
  Result:=True;
end;

function FindChild(Wnd: HWND; Param: LPARAM): BOOL; stdcall;
var Name: array[0..127] of Char;
begin
  GetClassName(Wnd,Name,Length(Name));
  if string(Name)='TEdit' then Inc(NumericEdits);
  if string(Name)='TFontPreview' then Preview:=Wnd;
  if string(Name)='TScrollBox' then Scroll:=Wnd;
  if (string(Name)='TButton') and (TextOf(Wnd)='OK') then OK:=Wnd;
  if (string(Name)='TButton') and (TextOf(Wnd)='キャンセル') then Cancel:=Wnd;
  Result:=True;
end;

function FindID(Parent: HWND; ID: Integer): HWND;
var W: HWND;
begin
  Result:=GetDlgItem(Parent,ID); if Result<>0 then Exit;
  W:=GetWindow(Parent,GW_CHILD);
  while W<>0 do
  begin Result:=FindID(W,ID); if Result<>0 then Exit; W:=GetWindow(W,GW_HWNDNEXT) end;
end;

function FontControl(Base,Offset: Integer): HWND;
var Group,W: HWND; Name: array[0..127] of Char;
begin
  Result:=0;
  // ComboBoxはDPI変更時にHWNDを再生成するため、古いネイティブIDへ依存しない。
  if Offset=1 then
  begin
    Group:=FindID(Dialog,Base); W:=GetWindow(Group,GW_CHILD);
    while W<>0 do
    begin
      GetClassName(W,Name,Length(Name));
      if string(Name)='TDarkComboBox' then begin Result:=W; Break end;
      W:=GetWindow(W,GW_HWNDNEXT);
    end;
  end
  else Result:=FindID(Dialog,Base+Offset);
  Check(Result<>0,Format('Missing font control %d',[Base+Offset]));
end;

procedure SetFontText(Base,Offset: Integer; const Text: string);
var Control: HWND; Position,Target,Delta,I: Integer;
begin
  Control:=FontControl(Base,Offset);
  if Offset=1 then
  begin
    I:=SendMessage(Control,CB_FINDSTRINGEXACT,WPARAM(-1),LPARAM(PChar(Text)));
    Check(I>=0,'Test font is not installed: '+Text);
    SendMessage(Control,CB_SETCURSEL,I,0);
    SendMessage(GetParent(Control),WM_COMMAND,WPARAM(GetDlgCtrlID(Control) or (CBN_SELCHANGE shl 16)),LPARAM(Control));
  end
  else
  begin
    Target:=Round(StrToFloat(Text)*10); Position:=Round(StrToFloat(TextOf(Control))*10);
    Delta:=Target-Position;
    for I:=1 to Abs(Delta) div 10 do
      if Delta>0 then SendMessage(Control,WM_KEYDOWN,VK_PRIOR,0) else SendMessage(Control,WM_KEYDOWN,VK_NEXT,0);
    for I:=1 to Abs(Delta) mod 10 do
      if Delta>0 then SendMessage(Control,WM_KEYDOWN,VK_RIGHT,0) else SendMessage(Control,WM_KEYDOWN,VK_LEFT,0);
    Check(Abs(StrToFloat(TextOf(Control))-StrToFloat(Text))<0.00001,'Slider did not reach '+Text);
  end;
end;

function RelativeRect(Wnd,Parent: HWND): TRect;
begin GetWindowRect(Wnd,Result); MapWindowPoints(0,Parent,Result,2) end;

procedure Capture(const Name: string);
var Bitmap,Content: TBitmap; PNG: TPngImage; R,Client: TRect; P: TPoint; C: COLORREF;
begin
  GetWindowRect(Dialog,R); Bitmap:=TBitmap.Create; Content:=TBitmap.Create; PNG:=TPngImage.Create;
  try
    Bitmap.SetSize(R.Width,R.Height);
    RedrawWindow(Dialog,nil,0,RDW_INVALIDATE or RDW_ERASE or RDW_UPDATENOW or RDW_ALLCHILDREN or RDW_FRAME);
    Check(PrintWindow(Dialog,Bitmap.Canvas.Handle,0),'Cannot capture font UI');
    P:=Point(MulDiv(4,CurrentDpi,96),MulDiv(4,CurrentDpi,96)); ClientToScreen(Dialog,P);
    C:=ColorToRGB(Bitmap.Canvas.Pixels[P.X-R.Left,P.Y-R.Top]);
    Check((GetRValue(C)<100) and (GetGValue(C)<100) and (GetBValue(C)<100),'Font UI background is not dark');
    // OSの非クライアント枠のアニメーションを除き、設定画面内を構成間で比較する。
    GetClientRect(Dialog,Client); P:=Point(0,0); ClientToScreen(Dialog,P);
    Content.SetSize(Client.Width,Client.Height);
    Content.Canvas.CopyRect(Client,Bitmap.Canvas,Rect(P.X-R.Left,P.Y-R.Top,
      P.X-R.Left+Client.Width,P.Y-R.Top+Client.Height));
    PNG.Assign(Content); PNG.SaveToFile(TPath.Combine(OutputDirectory,Name));
  finally PNG.Free; Content.Free; Bitmap.Free end;
end;

procedure CheckLayout(Dpi: Integer);
var MainGroup,RubyGroup,Control: HWND; A,B,R,Client,WindowRect: TRect;
  Info: TMonitorInfo; Base,Offset: Integer; LF: TLogFont;
begin
  NumericEdits:=0; EnumChildWindows(Dialog,@FindChild,0);
  Check(NumericEdits=0,'Font UI still requires a numeric edit control');
  Check((Preview<>0) and (OK<>0) and (Cancel<>0),'Missing preview or dialog buttons');
  MainGroup:=FindID(Dialog,1000); RubyGroup:=FindID(Dialog,2000);
  Check((MainGroup<>0) and (RubyGroup<>0),'Missing font groups');
  A:=RelativeRect(MainGroup,Dialog); B:=RelativeRect(RubyGroup,Dialog);
  Check(Abs(A.Width-MulDiv(304,Dpi,96))<=2,Format('Main font group width does not follow %d DPI (actual=%d)',[Dpi,A.Width]));
  Check((A.Right<=B.Left) and (A.Top=B.Top),'Font groups overlap or have different baselines');
  for Base in [1000,2000] do
  begin
    for Offset:=1 to 6 do
    begin
      if (Base=2000) and (Offset=4) then Continue;
      Control:=FontControl(Base,Offset); R:=RelativeRect(Control,GetParent(Control));
      GetClientRect(GetParent(Control),Client);
      Check((R.Left>=0) and (R.Top>=0) and (R.Right<=Client.Right) and (R.Bottom<=Client.Bottom),
        Format('Font control %d is clipped by its group at %d DPI',[Base+Offset,Dpi]));
      if Offset in [1,5,6] then
      begin
        Check(GetObject(HFONT(SendMessage(Control,WM_GETFONT,0,0)),SizeOf(LF),@LF)<>0,'Missing input font');
        Check(Abs(Abs(LF.lfHeight)-MulDiv(12,Dpi,96))<=2,'Input font has a different DPI scale');
        Check(R.Height>=Abs(LF.lfHeight)+MulDiv(3,Dpi,96),'Input height clips its font');
      end;
    end;
    A:=RelativeRect(FontControl(Base,2),GetParent(FontControl(Base,2)));
    B:=RelativeRect(FontControl(Base,3),GetParent(FontControl(Base,3)));
    Check(A.Bottom<=B.Top,'Size and letter spacing sliders overlap');
    A:=RelativeRect(FontControl(Base,1),GetParent(FontControl(Base,1)));
    B:=RelativeRect(FontControl(Base,2),GetParent(FontControl(Base,2)));
    Check(A.Bottom<=B.Top,'Font selector overlaps the size slider');
  end;
  Check(StrToFloat(TextOf(FontControl(1000,2)))=InitialSizes[0],'DPI scaling changed the saved body font size');
  Check(StrToFloat(TextOf(FontControl(2000,2)))=InitialSizes[1],'DPI scaling changed the saved ruby font size');
  A:=RelativeRect(OK,GetParent(OK)); B:=RelativeRect(Cancel,GetParent(Cancel));
  GetClientRect(GetParent(OK),Client);
  Check((A.Left>=0) and (A.Right<B.Left) and (B.Right<=Client.Right) and (A.Bottom<=Client.Bottom),
    'OK or Cancel is clipped or overlapping');
  Info.cbSize:=SizeOf(Info); Check(GetMonitorInfo(MonitorFromWindow(Dialog,MONITOR_DEFAULTTONEAREST),@Info),'Missing monitor');
  GetWindowRect(Dialog,WindowRect);
  Check((WindowRect.Left>=Info.rcWork.Left) and (WindowRect.Top>=Info.rcWork.Top) and
    (WindowRect.Right<=Info.rcWork.Right) and (WindowRect.Bottom<=Info.rcWork.Bottom),'Font dialog exceeds the monitor work area');
  GetClientRect(Dialog,Client);
  Check((Client.Width<=MulDiv(632,Dpi,96)+2) and (Client.Height<=MulDiv(320,Dpi,96)+2),
    'DPI scaling added unnecessary dialog whitespace');
  if Scroll<>0 then
  begin
    SendMessage(Scroll,WM_HSCROLL,SB_RIGHT,0); SendMessage(Scroll,WM_VSCROLL,SB_BOTTOM,0);
    R:=RelativeRect(Preview,Scroll); GetClientRect(Scroll,Client);
    Check((R.Right<=Client.Right) and (R.Bottom<=Client.Bottom),'Preview cannot be reached by scrolling');
    SendMessage(Scroll,WM_HSCROLL,SB_LEFT,0); SendMessage(Scroll,WM_VSCROLL,SB_TOP,0);
  end;
  Writeln('PASS font UI at ',Dpi,' DPI');
end;

procedure ChangeDpi(Dpi: Integer);
var R,Client: TRect; BorderWidth,BorderHeight: Integer;
begin
  GetWindowRect(Dialog,R); GetClientRect(Dialog,Client);
  // 実モニターの非クライアント領域を保ち、クライアント領域だけを指定DPIへ変更する。
  BorderWidth:=R.Width-Client.Width; BorderHeight:=R.Height-Client.Height;
  R.Right:=R.Left+MulDiv(632,Dpi,96)+BorderWidth;
  R.Bottom:=R.Top+MulDiv(320,Dpi,96)+BorderHeight;
  SendMessage(Dialog,WM_DPICHANGED,WPARAM(Dpi or (Dpi shl 16)),LPARAM(@R)); CurrentDpi:=Dpi;
end;

procedure CheckSliderInteraction;
var Control: HWND; Controls: array[0..3] of HWND; I: Integer;
  R: TRect; P: TPoint; LowValue,HighValue: Double;
begin
  Control:=FontControl(1000,2); GetClientRect(Control,R);
  Check((SendMessage(Control,WM_GETDLGCODE,0,0) and DLGC_WANTARROWS)<>0,'Dialog consumes slider arrow keys');
  Check((SendMessage(Control,WM_GETDLGCODE,0,0) and DLGC_WANTTAB)=0,'Slider prevents Tab navigation');
  SendMessage(Control,WM_LBUTTONDOWN,MK_LBUTTON,MAKELPARAM(0,R.Height div 2));
  Check(StrToFloat(TextOf(Control))=8,'Dragging to the left did not select the minimum size');
  SendMessage(Control,WM_MOUSEMOVE,MK_LBUTTON,MAKELPARAM(R.Width-1,R.Height div 2));
  Check(StrToFloat(TextOf(Control))=256,'Dragging to the right did not select the maximum size');
  SendMessage(Control,WM_LBUTTONUP,0,MAKELPARAM(R.Width-1,R.Height div 2));
  Check(GetCapture<>Control,'Slider kept mouse capture after dragging');
  SendMessage(Control,WM_KEYDOWN,VK_RIGHT,0); Check(StrToFloat(TextOf(Control))=256,'Slider exceeded its upper bound');
  SendMessage(Control,WM_KEYDOWN,VK_HOME,0); SendMessage(Control,WM_KEYDOWN,VK_LEFT,0);
  Check(StrToFloat(TextOf(Control))=8,'Slider exceeded its lower bound');
  SendMessage(Control,WM_KEYDOWN,VK_END,0); Check(StrToFloat(TextOf(Control))=256,'End key did not select the maximum');
  SetFontText(1000,2,'80');
  P:=Point(R.Width div 2,R.Height div 2); ClientToScreen(Control,P);
  SendMessage(Control,WM_MOUSEWHEEL,WPARAM(120 shl 16),MAKELPARAM(P.X,P.Y));
  Check(Abs(StrToFloat(TextOf(Control))-80.1)<0.00001,'Mouse wheel did not increase size by 0.1 px');
  SendMessage(Control,WM_MOUSEWHEEL,WPARAM($FF880000),MAKELPARAM(P.X,P.Y));
  Check(StrToFloat(TextOf(Control))=80,'Mouse wheel did not decrease size by 0.1 px');
  // 全スライダーの範囲とキーボード操作。最終の編集値は呼び出し元で設定する。
  Controls[0]:=FontControl(2000,2); Controls[1]:=FontControl(1000,3);
  Controls[2]:=FontControl(2000,3); Controls[3]:=FontControl(1000,4);
  for I:=0 to High(Controls) do
  begin
    Control:=Controls[I];
    LowValue:=-32; HighValue:=256;
    if Control=FontControl(2000,2) then LowValue:=4;
    if Control=FontControl(1000,4) then begin LowValue:=0; HighValue:=512 end;
    SendMessage(Control,WM_KEYDOWN,VK_HOME,0); Check(StrToFloat(TextOf(Control))=LowValue,'Wrong slider minimum');
    SendMessage(Control,WM_KEYDOWN,VK_END,0); Check(StrToFloat(TextOf(Control))=HighValue,'Wrong slider maximum');
  end;
end;

procedure CheckFontList;
var Control: HWND; Info: TComboBoxInfo; Bitmap: TBitmap; PNG: TPngImage;
  R: TRect; C: COLORREF;
begin
  Control:=FontControl(1000,1); SendMessage(Control,CB_SHOWDROPDOWN,1,0);
  Info.cbSize:=SizeOf(Info); Check(GetComboBoxInfo(Control,Info),'Missing font dropdown');
  Bitmap:=TBitmap.Create; PNG:=TPngImage.Create;
  try
    GetWindowRect(Info.hwndList,R); Bitmap.SetSize(R.Width,R.Height);
    Check(PrintWindow(Info.hwndList,Bitmap.Canvas.Handle,0),'Cannot capture font dropdown');
    C:=ColorToRGB(Bitmap.Canvas.Pixels[4,10]);
    Check((GetRValue(C)<130) and (GetGValue(C)<130) and (GetBValue(C)<130),'Font dropdown is not dark');
    C:=ColorToRGB(Bitmap.Canvas.Pixels[R.Width-4,R.Height div 2]);
    Check((GetRValue(C)<200) and (GetGValue(C)<200) and (GetBValue(C)<200),'Font dropdown scrollbar is not dark');
    if Action=uaApply then
    begin PNG.Assign(Bitmap); PNG.SaveToFile(TPath.Combine(OutputDirectory,'dpi_font_list.png')) end;
    SendMessage(Control,WM_KEYDOWN,VK_DOWN,0);
    Check(SendMessage(Control,CB_GETCURSEL,0,0)>=0,'Font list keyboard navigation failed');
  finally
    SendMessage(Control,CB_SHOWDROPDOWN,0,0); PNG.Free; Bitmap.Free;
  end;
end;

procedure Tick(Wnd: HWND; Msg: UINT; Event: UINT_PTR; Time: DWORD); stdcall;
begin
  try
    Inc(Ticks); if Ticks>60 then raise Exception.Create('Font DPI test timed out');
    if Dialog=0 then EnumThreadWindows(GetCurrentThreadId,@FindDialog,0);
    if Dialog=0 then Exit;
    if Stage=0 then
    begin
      InitialDpi:=GetDpiForWindow(Dialog); CurrentDpi:=InitialDpi;
      if Action=uaApply then Capture('dpi_initial.png');
      CheckLayout(CurrentDpi);
    end
    else if Stage<=Length(DPIS) then
    begin
      ChangeDpi(DPIS[Stage-1]); CheckLayout(CurrentDpi);
      if Action=uaApply then Capture(Format('dpi_%d_step_%d.png',[CurrentDpi,Stage]));
    end
    else
    begin
      if Action in [uaApply,uaCancel] then
      begin
        CheckSliderInteraction;
        CheckFontList;
        SendMessage(FontControl(1000,5),BM_CLICK,0,0); SendMessage(FontControl(1000,6),BM_CLICK,0,0);
        SetFontText(1000,1,'ＭＳ ゴシック'); SetFontText(1000,2,'80');
        SetFontText(1000,3,'6'); SetFontText(1000,4,'26');
        SetFontText(2000,1,'游明朝'); SetFontText(2000,2,'32'); SetFontText(2000,3,'1.5');
        SendMessage(FontControl(2000,5),BM_CLICK,0,0);
      end;
      if Action=uaApply then Capture('dpi_edited.png');
      KillTimer(0,TimerID); TimerID:=0;
      if Action=uaCancel then SendMessage(Cancel,BM_CLICK,0,0) else SendMessage(OK,BM_CLICK,0,0);
    end;
    Inc(Stage);
  except on E: Exception do
  begin
    Failure:=E.Message; KillTimer(0,TimerID); TimerID:=0;
    if Dialog<>0 then
    begin
      try Capture('dpi_failure.png') except end;
      PostMessage(Dialog,WM_CLOSE,0,0);
    end;
  end end;
end;

function GetValue(Obj: OBJECT_HANDLE; Effect,Item: PWideChar): PAnsiChar; cdecl;
begin Result:=PAnsiChar(FontJSON) end;

function SetValue(Obj: OBJECT_HANDLE; Effect,Item: PWideChar; Value: PAnsiChar): Boolean; cdecl;
begin
  Inc(WriteCount); Check(string(Item)='フォント設定データ','Changed an unrelated host parameter');
  Check(string(Effect)='タイプライター演出:2','Changed a different effect');
  FontJSON:=UTF8String(Value); Result:=True;
end;

var Module: HMODULE; GetTable: TGetTable; Initialize: TInitialize; Uninitialize: TUninitialize;
  Table: PFILTER_PLUGIN_TABLE; Item: PPointer; Button: PFILTER_ITEM_BUTTON; Edit: TEDIT_SECTION;
  PreviousContext: DPI_AWARENESS_CONTEXT; Settings: TTypewriterSettings; InitialJSON: UTF8String;
begin
  Module:=0; PreviousContext:=SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  try
    if ParamCount<>2 then raise Exception.Create('Usage: Typewriter_FontDpiTests.exe plugin.auf2 output-directory');
    OutputDirectory:=ExpandFileName(ParamStr(2)); ForceDirectories(OutputDirectory);
    Module:=LoadLibrary(PChar(ExpandFileName(ParamStr(1)))); Check(Module<>0,'Cannot load production AUF2');
    @GetTable:=GetProcAddress(Module,'GetFilterPluginTable'); @Initialize:=GetProcAddress(Module,'InitializePlugin');
    @Uninitialize:=GetProcAddress(Module,'UninitializePlugin');
    Check(Assigned(GetTable) and Assigned(Initialize),'Missing production exports'); Check(Initialize(2011700)=1,'Host version rejected');
    Table:=GetTable; Item:=PPointer(Table^.Items); Button:=nil;
    while Item^<>nil do
    begin if string(PItem(Item^)^.Name)='フォント設定' then Button:=PFILTER_ITEM_BUTTON(Item^); Inc(Item) end;
    Check((Button<>nil) and Assigned(Button^.Callback2),'Missing font settings callback');
    FillChar(Edit,SizeOf(Edit),0); Edit.GetObjectItemValue:=GetValue; Edit.SetObjectItemValue:=SetValue;
    for Action:=Low(Action) to High(Action) do
    begin
      Settings:=DefaultTypewriterSettings;
      if Action=uaFractional then
      begin
        Settings.Font.Size:=63.25; Settings.Font.LetterSpacing:=3.125; Settings.Font.LineSpacing:=20.25;
        Settings.Ruby.Font.Size:=26.75; Settings.Ruby.Font.LetterSpacing:=1.375;
      end;
      InitialSizes[0]:=Settings.Font.Size; InitialSizes[1]:=Settings.Ruby.Font.Size;
      InitialJSON:=UTF8String(TypographyJSON(Settings)); FontJSON:=InitialJSON;
      Dialog:=0; Stage:=0; Ticks:=0; WriteCount:=0; Failure:=''; Preview:=0; Scroll:=0; OK:=0; Cancel:=0;
      TimerID:=SetTimer(0,0,180,@Tick); Check(TimerID<>0,'Cannot start font DPI timer');
      Button^.Callback2(@Edit,Pointer(1),'タイプライター演出:2','フォント設定');
      Check(Failure='','Font DPI failure: '+Failure); Check(Stage=Length(DPIS)+2,'Font DPI test did not finish');
      if Action=uaApply then
      begin
        Check(WriteCount=1,'Save must update font JSON exactly once'); ReadTypographyJSON(string(FontJSON),Settings);
        Check((Settings.Font.Name='ＭＳ ゴシック') and (Settings.Font.Size=80) and Settings.Font.Bold and Settings.Font.Italic and
          (Settings.Font.LetterSpacing=6) and (Settings.Font.LineSpacing=26),'Body font changes were not saved');
        Check((Settings.Ruby.Font.Name='游明朝') and (Settings.Ruby.Font.Size=32) and Settings.Ruby.Font.Bold and
          not Settings.Ruby.Font.Italic and (Settings.Ruby.Font.LetterSpacing=1.5),'Ruby font changes were not saved');
      end
      else Check((WriteCount=0) and (FontJSON=InitialJSON),'Cancel or unchanged OK wrote host parameters');
    end;
    Writeln('PASS: ',Checks,' font UI checks; actual monitor ',InitialDpi,' DPI');
    TFile.WriteAllText(TPath.Combine(OutputDirectory,'result.txt'),'PASS: '+IntToStr(Checks)+' font UI checks',TEncoding.UTF8);
  except on E: Exception do begin Writeln('FAIL: ',E.ClassName,': ',E.Message); ExitCode:=1 end end;
  if TimerID<>0 then KillTimer(0,TimerID);
  if Module<>0 then begin if Assigned(Uninitialize) then Uninitialize; FreeLibrary(Module) end;
  SetThreadDpiAwarenessContext(PreviousContext);
end.
