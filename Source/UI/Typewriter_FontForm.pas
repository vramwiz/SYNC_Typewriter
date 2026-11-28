unit Typewriter_FontForm;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 本文・ルビのフォント専用UI。ホストAPIを保持せず、OK時にフォント値だけ返す。

interface
uses Typewriter_Types;
function EditTypewriterFonts(var Settings: TTypewriterSettings): Boolean;

implementation
uses Winapi.Windows, System.SysUtils, System.Math, System.Classes, System.Types,
  Vcl.Forms, Vcl.StdCtrls, Vcl.Controls, Vcl.ExtCtrls, Vcl.Graphics, Vcl.Dialogs, System.UITypes,
  Vcl.Themes, HorizontalTrackBarControl, DarkComboBox, DarkEditorTheme, Typewriter_Renderer;

type
  TFontCheckBox = class(TCheckBox)
  protected
    function GetCurrentPPI: Integer; override;
  end;
  TFontPreview = class(TCustomControl)
  private
    FRenderer: TTypewriterRenderer;
    FBitmap: TBitmap;
    FOutput: TTypewriterPixels;
  protected
    procedure Paint; override;
  public
    Settings: TTypewriterSettings;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
  end;
  TFontForm = class(TForm)
  private
    FName: array[0..1] of TDarkComboBox;
    FSliders: array[0..1,0..2] of THorizontalTrackBarControl;
    FNumbers: array[0..1,0..2] of Double;
    FReadouts: array[0..1,0..2] of TLabel;
    FBold,FItalic: array[0..1] of TCheckBox;
    FPreview: TFontPreview;
    FScroll: TScrollBox;
    FFooter: TPanel;
    FValue: TTypewriterSettings;
    procedure Changed(Sender: TObject);
    procedure SliderChanged(Sender: TObject);
    procedure Accept(Sender: TObject);
    function ReadControls(Strict: Boolean): Boolean;
    procedure FontGroup(Index,X: Integer; const Caption: string; const Value: TFontSettings);
    procedure FitToWorkArea;
    procedure FormShown(Sender: TObject);
    procedure MonitorDpiChanged(Sender: TObject; OldDPI,NewDPI: Integer);
  public
    constructor CreateFontForm(const Value: TTypewriterSettings);
  end;

function TFontCheckBox.GetCurrentPPI: Integer;
begin Result:=PixelsPerInch end;

constructor TFontPreview.Create(AOwner: TComponent);
begin
  inherited; ControlStyle:=ControlStyle+[csOpaque]; DoubleBuffered:=True;
  FRenderer:=TTypewriterRenderer.Create; FBitmap:=TBitmap.Create;
  FBitmap.PixelFormat:=pf32bit; Settings:=DefaultTypewriterSettings;
end;

destructor TFontPreview.Destroy;
begin FRenderer.Free; FBitmap.Free; inherited end;

procedure TFontPreview.Paint;
type TBGRA=packed record B,G,R,A: Byte end; PBGRA=^TBGRA;
var S: TTypewriterSettings; Empty: TTypewriterPixels; X,Y,I,BG: Integer; P: PBGRA; A: Double;
begin
  if (Width<=0) or (Height<=0) then Exit;
  try
    S:=Settings; S.Text:='海(うみ)と[漢字](かんじ)'+sLineBreak+'[物語](ものがたり)を一文字ずつ。';
    S.Display:=dmText; S.Ruby.Enabled:=True; S.Sound:=False; S.Strike:=smNone;
    S.Wear:=0; S.Misalignment:=0; S.R:=255; S.G:=255; S.B:=255;
    S.X:=0; S.Y:=0; S.Transparency:=0; FRenderer.Prepare(S);
    S.FinalScale:=Min((Width-32)/Max(1,FRenderer.Bounds.Width),(Height-24)/Max(1,FRenderer.Bounds.Height))*100;
    FRenderer.Render(Empty,Width,Height,10000,S,FOutput);
    if (FBitmap.Width<>Width) or (FBitmap.Height<>Height) then FBitmap.SetSize(Width,Height);
    GdiFlush;
    for Y:=0 to Height-1 do
    begin
      P:=FBitmap.ScanLine[Y];
      for X:=0 to Width-1 do
      begin
        BG:=28; if ((X div 12+Y div 12) and 1)<>0 then BG:=40;
        I:=Y*Width+X; A:=FOutput[I].A/255;
        P.R:=Round(FOutput[I].R*A+BG*(1-A)); P.G:=Round(FOutput[I].G*A+BG*(1-A));
        P.B:=Round(FOutput[I].B*A+BG*(1-A)); P.A:=255; Inc(P);
      end;
    end;
    Canvas.Draw(0,0,FBitmap);
  except
    on E:Exception do begin Canvas.Brush.Color:=clWhite; Canvas.FillRect(ClientRect); Canvas.TextOut(12,12,E.Message) end;
  end;
end;

procedure TFontForm.FontGroup(Index,X: Integer; const Caption: string; const Value: TFontSettings);
var Group: TGroupBox; L: TLabel; Base,N: Integer;
  procedure SliderRow(Field,Y,Minimum,Maximum: Integer; Number: Double; const Text: string);
  var Slider: THorizontalTrackBarControl;
  begin
    L:=TLabel.Create(Self); L.Parent:=Group; L.Caption:=Text; L.SetBounds(8,Y+4,44,20);
    Slider:=THorizontalTrackBarControl.Create(Self); Slider.Parent:=Group;
    Slider.SetBounds(52,Y,192,24); Slider.SetRange(Minimum,Maximum);
    Slider.SmallChange:=1; Slider.LargeChange:=10; Slider.ShowTicks:=False;
    Slider.BackgroundColor:=$00282828;
    Slider.Position:=Round(Number*10); Slider.Tag:=Index*3+Field;
    Slider.Hint:='ドラッグ・ホイール・矢印キーで調整（0.1 px）'; Slider.ShowHint:=True;
    Slider.TabOrder:=Field+1; FSliders[Index,Field]:=Slider;
    // スライダーを触るまでは保存済みの小数をそのまま保持する。
    FNumbers[Index,Field]:=Number;
    SetWindowText(Slider.Handle,PChar(FloatToStr(Number))); SetWindowLongPtr(Slider.Handle,GWL_ID,Base+Field+2);
    L:=TLabel.Create(Self); L.Parent:=Group; L.AutoSize:=False;
    L.SetBounds(244,Y+4,52,20); L.Alignment:=taRightJustify;
    L.Caption:=FloatToStr(Number); L.Hint:=L.Caption+' px'; L.ShowHint:=True;
    FReadouts[Index,Field]:=L; Slider.OnChange:=SliderChanged;
  end;
begin
  Base:=(Index+1)*1000;
  Group:=TGroupBox.Create(Self); Group.Parent:=FScroll; Group.Caption:=Caption; Group.SetBounds(X,8,304,132);
  SetWindowLongPtr(Group.Handle,GWL_ID,Base);
  FName[Index]:=TDarkComboBox.Create(Self); FName[Index].StyleElements:=[seBorder];
  FName[Index].Parent:=Group; FName[Index].ParentFont:=True;
  FName[Index].SetBounds(8,20,184,28); FName[Index].TabOrder:=0;
  FName[Index].Items.Assign(Screen.Fonts); N:=FName[Index].Items.IndexOf(Value.Name);
  if N<0 then N:=FName[Index].Items.Add(Value.Name);
  FName[Index].ItemIndex:=N; FName[Index].Hint:=Value.Name; FName[Index].ShowHint:=True;
  SetWindowLongPtr(FName[Index].Handle,GWL_ID,Base+1); FName[Index].OnChange:=Changed;
  SliderRow(0,52,IfThen(Index=0,80,40),2560,Value.Size,'サイズ');
  SliderRow(1,76,-320,2560,Value.LetterSpacing,'字間');
  if Index=0 then SliderRow(2,100,0,5120,Value.LineSpacing,'行間');
  FBold[Index]:=TFontCheckBox.Create(Self); FBold[Index].Parent:=Group; FBold[Index].Caption:='太字';
  FBold[Index].SetBounds(200,24,48,20); FBold[Index].Checked:=Value.Bold;
  FBold[Index].TabOrder:=4;
  SetWindowLongPtr(FBold[Index].Handle,GWL_ID,Base+5); FBold[Index].OnClick:=Changed;
  FItalic[Index]:=TFontCheckBox.Create(Self); FItalic[Index].Parent:=Group; FItalic[Index].Caption:='斜体';
  FItalic[Index].SetBounds(248,24,48,20); FItalic[Index].Checked:=Value.Italic;
  FItalic[Index].TabOrder:=5;
  SetWindowLongPtr(FItalic[Index].Handle,GWL_ID,Base+6); FItalic[Index].OnClick:=Changed;
end;

constructor TFontForm.CreateFontForm(const Value: TTypewriterSettings);
var L: TLabel; B: TButton;
begin
  inherited CreateNew(nil); Caption:='タイプライター演出 — フォント設定'; Name:='TypewriterFontForm';
  // CreateNewはDFMの自動拡大を通らない。96 DPIの座標とフォントで揃えてから拡大する。
  Scaled:=False; AutoScroll:=False; Font.PixelsPerInch:=96;
  ApplyDarkEditor(Self);
  BorderStyle:=bsDialog; Position:=poScreenCenter; Font.Size:=9;
  ClientWidth:=632; ClientHeight:=320; FValue:=Value;
  OnShow:=FormShown; OnAfterMonitorDpiChanged:=MonitorDpiChanged;
  FFooter:=TPanel.Create(Self); FFooter.Parent:=Self; FFooter.Name:='FontButtons';
  FFooter.Caption:=''; FFooter.Align:=alBottom; FFooter.Height:=36; FFooter.BevelOuter:=bvNone;
  FScroll:=TScrollBox.Create(Self); FScroll.Parent:=Self; FScroll.Name:='FontSettingsScroll';
  FScroll.Align:=alClient; FScroll.BorderStyle:=bsNone;
  FScroll.HorzScrollBar.Tracking:=True; FScroll.VertScrollBar.Tracking:=True;
  FontGroup(0,8,'メインのフォント',Value.Font); FontGroup(1,320,'ルビのフォント',Value.Ruby.Font);
  L:=TLabel.Create(Self); L.Parent:=FScroll; L.Caption:='プレビュー（単位：px）'; L.SetBounds(8,144,200,16);
  FPreview:=TFontPreview.Create(Self); FPreview.Parent:=FScroll; FPreview.Name:='FontPreview';
  FPreview.SetBounds(8,164,616,112); FPreview.Settings:=Value;
  B:=TButton.Create(Self); B.Parent:=FFooter; B.Name:='AcceptFont'; B.Caption:='OK';
  B.SetBounds(416,4,100,28); B.Anchors:=[akTop,akRight]; B.Default:=True; B.OnClick:=Accept;
  B:=TButton.Create(Self); B.Parent:=FFooter; B.Name:='CancelFont'; B.Caption:='キャンセル';
  B.SetBounds(524,4,100,28); B.Anchors:=[akTop,akRight];
  B.Cancel:=True; B.ModalResult:=mrCancel;
  FScroll.HorzScrollBar.Range:=632; FScroll.VertScrollBar.Range:=284;
  Scaled:=True; ScaleForCurrentDPI;
  ClientWidth:=MulDiv(632,CurrentPPI,96); ClientHeight:=MulDiv(320,CurrentPPI,96);
  FitToWorkArea;
end;

procedure TFontForm.FitToWorkArea;
var Area: TRect; W,H: Integer;
begin
  if WindowState<>wsNormal then Exit;
  Area:=Monitor.WorkareaRect; W:=Min(Width,Area.Width); H:=Min(Height,Area.Height);
  SetBounds(EnsureRange(Left,Area.Left,Area.Right-W),EnsureRange(Top,Area.Top,Area.Bottom-H),W,H);
end;

procedure TFontForm.FormShown(Sender: TObject);
begin FitToWorkArea end;

procedure TFontForm.MonitorDpiChanged(Sender: TObject; OldDPI,NewDPI: Integer);
begin FitToWorkArea end;

function TFontForm.ReadControls(Strict: Boolean): Boolean;
var I: Integer; Values: array[0..1] of TFontSettings;
begin
  Result:=False; Values[0]:=FValue.Font; Values[1]:=FValue.Ruby.Font;
  for I:=0 to 1 do
  begin
    if Trim(FName[I].Text)='' then
    begin if Strict then MessageDlg('フォントを選択してください。',mtWarning,[mbOK],0); Exit end;
    Values[I].Name:=Copy(Trim(FName[I].Text),1,31); Values[I].Size:=FNumbers[I,0];
    Values[I].LetterSpacing:=FNumbers[I,1];
    Values[I].Bold:=FBold[I].Checked; Values[I].Italic:=FItalic[I].Checked;
  end;
  Values[0].LineSpacing:=FNumbers[0,2]; FValue.Font:=Values[0]; FValue.Ruby.Font:=Values[1]; Result:=True;
end;

procedure TFontForm.SliderChanged(Sender: TObject);
var Slider: THorizontalTrackBarControl; Index,Field: Integer; Text: string;
begin
  Slider:=THorizontalTrackBarControl(Sender); Index:=Slider.Tag div 3; Field:=Slider.Tag mod 3;
  FNumbers[Index,Field]:=Slider.Position/10;
  Text:=FloatToStr(FNumbers[Index,Field]); SetWindowText(Slider.Handle,PChar(Text));
  FReadouts[Index,Field].Caption:=Text; FReadouts[Index,Field].Hint:=Text+' px';
  Changed(Sender);
end;

procedure TFontForm.Changed(Sender: TObject);
var I: Integer;
begin
  if FPreview=nil then Exit;
  for I:=0 to 1 do FName[I].Hint:=FName[I].Text;
  if ReadControls(False) then begin FPreview.Settings:=FValue; FPreview.Invalidate end;
end;

procedure TFontForm.Accept(Sender: TObject);
begin if ReadControls(True) then ModalResult:=mrOk end;

function EditTypewriterFonts(var Settings: TTypewriterSettings): Boolean;
var F: TFontForm; PreviousStyle: string; PreviousDefault: Boolean;
begin
  PreviousStyle:=TStyleManager.ActiveStyle.Name; PreviousDefault:=TStyleManager.UseSystemStyleAsDefault;
  try
    F:=TFontForm.CreateFontForm(Settings);
    try
      Result:=F.ShowModal=mrOk;
      if Result then begin Settings.Font:=F.FValue.Font; Settings.Ruby.Font:=F.FValue.Ruby.Font end;
    finally F.Free end;
  finally
    TStyleManager.SetStyle(PreviousStyle);
    TStyleManager.UseSystemStyleAsDefault:=PreviousDefault;
  end;
end;
end.
