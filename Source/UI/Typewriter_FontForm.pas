unit Typewriter_FontForm;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 本文・ルビのフォント専用UI。ホストAPIを保持せず、OK時にフォント値だけ返す。

interface
uses Typewriter_Types;
function EditTypewriterFonts(var Settings: TTypewriterSettings): Boolean;

implementation
uses Winapi.Windows, System.SysUtils, System.Math, System.Classes, System.Types,
  Vcl.Forms, Vcl.StdCtrls, Vcl.Controls, Vcl.Graphics, Vcl.Dialogs, System.UITypes,
  Typewriter_Renderer;

type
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
    FName: array[0..1] of TComboBox;
    FSize,FLetter: array[0..1] of TEdit;
    FLine: TEdit;
    FBold,FItalic: array[0..1] of TCheckBox;
    FPreview: TFontPreview;
    FValue: TTypewriterSettings;
    procedure Changed(Sender: TObject);
    procedure Accept(Sender: TObject);
    function ReadControls(Strict: Boolean): Boolean;
    procedure FontGroup(Index,X: Integer; const Caption: string; const Value: TFontSettings);
  public
    constructor CreateFontForm(const Value: TTypewriterSettings);
  end;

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
var Group: TGroupBox; L: TLabel; Base: Integer;
  procedure LabelAt(const Text: string; AX,AY: Integer);
  begin L:=TLabel.Create(Self); L.Parent:=Group; L.Caption:=Text; L.SetBounds(AX,AY,115,20) end;
  function EditAt(Number: Double; AX,AY,ID: Integer): TEdit;
  begin
    Result:=TEdit.Create(Self); Result.Parent:=Group; Result.SetBounds(AX,AY,100,26);
    Result.Text:=FloatToStr(Number); SetWindowLongPtr(Result.Handle,GWL_ID,ID); Result.OnChange:=Changed;
  end;
begin
  Base:=(Index+1)*1000;
  Group:=TGroupBox.Create(Self); Group.Parent:=Self; Group.Caption:=Caption; Group.SetBounds(X,16,380,206);
  SetWindowLongPtr(Group.Handle,GWL_ID,Base);
  LabelAt('フォント名',16,27); FName[Index]:=TComboBox.Create(Self); FName[Index].Parent:=Group;
  FName[Index].SetBounds(16,49,348,28); FName[Index].Style:=csDropDown;
  FName[Index].Items.Assign(Screen.Fonts); FName[Index].Text:=Value.Name;
  SetWindowLongPtr(FName[Index].Handle,GWL_ID,Base+1); FName[Index].OnChange:=Changed;
  LabelAt('サイズ（px）',16,88); FSize[Index]:=EditAt(Value.Size,16,110,Base+2);
  LabelAt('字間（px）',138,88); FLetter[Index]:=EditAt(Value.LetterSpacing,138,110,Base+3);
  if Index=0 then begin LabelAt('行間（px）',260,88); FLine:=EditAt(Value.LineSpacing,260,110,Base+4) end;
  FBold[Index]:=TCheckBox.Create(Self); FBold[Index].Parent:=Group; FBold[Index].Caption:='太字';
  FBold[Index].SetBounds(16,157,100,25); FBold[Index].Checked:=Value.Bold;
  SetWindowLongPtr(FBold[Index].Handle,GWL_ID,Base+5); FBold[Index].OnClick:=Changed;
  FItalic[Index]:=TCheckBox.Create(Self); FItalic[Index].Parent:=Group; FItalic[Index].Caption:='斜体';
  FItalic[Index].SetBounds(138,157,100,25); FItalic[Index].Checked:=Value.Italic;
  SetWindowLongPtr(FItalic[Index].Handle,GWL_ID,Base+6); FItalic[Index].OnClick:=Changed;
end;

constructor TFontForm.CreateFontForm(const Value: TTypewriterSettings);
var L: TLabel; B: TButton;
begin
  inherited CreateNew(nil); Caption:='タイプライター演出 — フォント設定'; Name:='TypewriterFontForm';
  BorderStyle:=bsDialog; Position:=poScreenCenter; Font.Name:='Yu Gothic UI'; Font.Size:=10;
  ClientWidth:=820; ClientHeight:=502; FValue:=Value;
  FontGroup(0,20,'メインのフォント',Value.Font); FontGroup(1,420,'ルビのフォント',Value.Ruby.Font);
  L:=TLabel.Create(Self); L.Parent:=Self; L.Caption:='プレビュー'; L.SetBounds(20,234,200,20);
  FPreview:=TFontPreview.Create(Self); FPreview.Parent:=Self; FPreview.Name:='FontPreview';
  FPreview.SetBounds(20,259,780,186); FPreview.Settings:=Value;
  B:=TButton.Create(Self); B.Parent:=Self; B.Name:='AcceptFont'; B.Caption:='OK';
  B.SetBounds(590,462,100,30); B.Default:=True; B.OnClick:=Accept;
  B:=TButton.Create(Self); B.Parent:=Self; B.Caption:='キャンセル'; B.SetBounds(700,462,100,30);
  B.Cancel:=True; B.ModalResult:=mrCancel;
end;

function TFontForm.ReadControls(Strict: Boolean): Boolean;
var I: Integer; Size,LetterGap,LineGap,Minimum: Double; Values: array[0..1] of TFontSettings;
begin
  Result:=False; Values[0]:=FValue.Font; Values[1]:=FValue.Ruby.Font;
  for I:=0 to 1 do
  begin
    if (Trim(FName[I].Text)='') or not TryStrToFloat(FSize[I].Text,Size) or
      not TryStrToFloat(FLetter[I].Text,LetterGap) then
    begin if Strict then MessageDlg('フォント名と数値を入力してください。',mtWarning,[mbOK],0); Exit end;
    Minimum:=8; if I=1 then Minimum:=4;
    if IsNan(Size) or IsInfinite(Size) or IsNan(LetterGap) or IsInfinite(LetterGap) or
      (Size<Minimum) or (Size>256) or (LetterGap< -32) or (LetterGap>256) then
    begin if Strict then MessageDlg('サイズは本文8～256、ルビ4～256、字間は-32～256 pxで指定してください。',mtWarning,[mbOK],0); Exit end;
    Values[I].Name:=Copy(Trim(FName[I].Text),1,31); Values[I].Size:=Size; Values[I].LetterSpacing:=LetterGap;
    Values[I].Bold:=FBold[I].Checked; Values[I].Italic:=FItalic[I].Checked;
  end;
  if not TryStrToFloat(FLine.Text,LineGap) or IsNan(LineGap) or IsInfinite(LineGap) or (LineGap<0) or (LineGap>512) then
  begin if Strict then MessageDlg('行間は0～512 pxで指定してください。',mtWarning,[mbOK],0); Exit end;
  Values[0].LineSpacing:=LineGap; FValue.Font:=Values[0]; FValue.Ruby.Font:=Values[1]; Result:=True;
end;

procedure TFontForm.Changed(Sender: TObject);
begin
  if FPreview=nil then Exit;
  if ReadControls(False) then begin FPreview.Settings:=FValue; FPreview.Invalidate end;
end;

procedure TFontForm.Accept(Sender: TObject);
begin if ReadControls(True) then ModalResult:=mrOk end;

function EditTypewriterFonts(var Settings: TTypewriterSettings): Boolean;
var F: TFontForm;
begin
  F:=TFontForm.CreateFontForm(Settings);
  try
    Result:=F.ShowModal=mrOk;
    if Result then begin Settings.Font:=F.FValue.Font; Settings.Ruby.Font:=F.FValue.Ruby.Font end;
  finally F.Free end;
end;
end.