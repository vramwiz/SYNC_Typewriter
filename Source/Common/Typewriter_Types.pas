unit Typewriter_Types;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 設定値とUnicode入力。文字列とJSONは値として所有し、ホストのポインターを保存しない。

interface

uses System.SysUtils, AviUtl2FilterTypes;

const
  TW_VERSION = '1.0.1';
  TW_MAX_TEXT = 16384;
  TW_MAX_PIXELS = 33554432;

type
  TDisplayMode = (dmText, dmMachine);
  TStrikeMode = (smNone, smSimple);
  TNewlineMode = (nmPaperFeed, nmNone);
  TCompletionMode = (cmSmooth, cmFromFront, cmFromBack, cmMove,
    cmCut, cmFade, cmBounce, cmPaperFeed, cmCenterReveal, cmFocus);
  TFlyDirection = (fdRight, fdLeft, fdTop, fdBottom);
  TRubyAlignment = (raNatural, raEdges, raParentCenters);
  TFontSettings = record
    Name: string;
    Size, LetterSpacing, LineSpacing: Double;
    Bold, Italic: Boolean;
  end;
  TRubySettings = record
    Font: TFontSettings;
    Enabled, FitWidth: Boolean;
    Alignment: TRubyAlignment;
    YOffset: Double;
  end;
  TTypewriterSettings = record
    Text: string;
    Font: TFontSettings;
    Ruby: TRubySettings;
    Display: TDisplayMode;
    Strike: TStrikeMode;
    NewlineMode: TNewlineMode;
    Completion: TCompletionMode;
    FlyDirection: TFlyDirection; // 旧保存値との互換用。完成演出の描画には使用しない。
    FlyStartRatio: Double; // 保存項目「飛び込み開始倍率」。手前は倍率、奥は逆数。
    StartX, StartY: Double; // 移動演出専用。完成位置からの画面上のpx差分。
    X, Y, PrintScale, FinalScale, Transparency: Double;
    PrintInterval, NewlineInterval, Transition, Wear, Misalignment, Volume: Double;
    Follow, Sound: Boolean;
    R, G, B: Byte;
  end;
  TTypewriterPixels = TArray<TPIXEL_RGBA>;

function DefaultFontSettings: TFontSettings;
function DefaultTypewriterSettings: TTypewriterSettings;
function SafeNumber(Value, Fallback, Minimum, Maximum: Double): Double;
function RubyAlignmentValue(Alignment: TRubyAlignment): Integer;
function ReadRubyAlignment(Value: Integer): TRubyAlignment;
function FontSettingsJSON(const F: TFontSettings): string;
procedure ReadFontSettingsJSON(const JSON: string; var F: TFontSettings; MinimumSize: Double=8);
function TypographyJSON(const S: TTypewriterSettings): string;
procedure ReadTypographyJSON(const JSON: string; var S: TTypewriterSettings);
// CRLF/CRをLFに正規化し、サロゲート・結合濁点・異体字セレクタを分断しない。
function TextElements(const Text: string): TArray<string>;
function StableHash(Value: Cardinal): Cardinal;
function SignedNoise(Value: Cardinal): Double;

implementation

uses System.Math, System.JSON, System.Generics.Collections;

function SafeNumber(Value, Fallback, Minimum, Maximum: Double): Double;
begin
  if IsNan(Value) or IsInfinite(Value) then Value := Fallback;
  Result := EnsureRange(Value, Minimum, Maximum);
end;

function DefaultFontSettings: TFontSettings;
begin
  Result := Default(TFontSettings);
  Result.Name := 'ＭＳ 明朝'; Result.Size := 64;
  Result.LetterSpacing := 3; Result.LineSpacing := 20;
end;

function RubyAlignmentValue(Alignment: TRubyAlignment): Integer;
begin
  case Alignment of
    raEdges: Result:=3;
    raParentCenters: Result:=4;
  else Result:=1 end;
end;

function ReadRubyAlignment(Value: Integer): TRubyAlignment;
begin
  // 従来の中央=1、均等割り=3を継承する。旧左/右は自然幅へ移行する。
  case Value of
    3: Result:=raEdges;
    4: Result:=raParentCenters;
  else Result:=raNatural end;
end;

function DefaultTypewriterSettings: TTypewriterSettings;
begin
  Result := Default(TTypewriterSettings);
  Result.Text := '[言葉](ことば)を、[一文字](ひともじ)ずつ。'+sLineBreak+
    '[新](あたら)しい[物語](ものがたり)が[始](はじ)まる。';
  Result.Font := DefaultFontSettings;
  Result.Ruby.Font:=Result.Font; Result.Ruby.Font.Size:=26;
  Result.Ruby.Font.LetterSpacing:=0; Result.Ruby.Font.LineSpacing:=0;
  Result.Ruby.Enabled:=True; Result.Ruby.FitWidth:=True; Result.Ruby.Alignment:=raNatural;
  Result.FlyStartRatio:=4; Result.FlyDirection:=fdRight;
  Result.StartX:=0; Result.StartY:=600;
  Result.Display := dmText; Result.Strike := smSimple;
  Result.NewlineMode := nmPaperFeed;
  Result.PrintScale := 350; Result.FinalScale := 100;
  Result.PrintInterval := 0.1; Result.NewlineInterval := 0.5;
  Result.Follow := True; Result.Sound := True; Result.Volume := 50;
  Result.Wear := 12; Result.Misalignment := 8;
  Result.R := 255; Result.G := 255; Result.B := 255;
end;

function FontSettingsJSON(const F: TFontSettings): string;
var O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('schema',TJSONNumber.Create(1)); O.AddPair('name',F.Name);
    O.AddPair('size',TJSONNumber.Create(F.Size));
    O.AddPair('bold',TJSONBool.Create(F.Bold)); O.AddPair('italic',TJSONBool.Create(F.Italic));
    O.AddPair('letterSpacing',TJSONNumber.Create(F.LetterSpacing));
    O.AddPair('lineSpacing',TJSONNumber.Create(F.LineSpacing));
    Result := O.ToJSON;
  finally O.Free end;
end;

procedure ReadFontSettingsJSON(const JSON: string; var F: TFontSettings; MinimumSize: Double);
var V: TJSONValue; O: TJSONObject; Name: string;
  procedure Number(const Key: string; var Target: Double; Minimum,Maximum: Double);
  var Item: TJSONValue; N: Double;
  begin
    Item:=O.GetValue(Key);
    if (Item is TJSONNumber) and TryStrToFloat(Item.Value,N,TFormatSettings.Invariant) then
      Target:=SafeNumber(N,Target,Minimum,Maximum);
  end;
  procedure Bool(const Key: string; var Target: Boolean);
  var Item: TJSONValue;
  begin Item:=O.GetValue(Key); if Item is TJSONBool then Target:=TJSONBool(Item).AsBoolean end;
begin
  if Length(JSON)>8192 then Exit;
  V := TJSONObject.ParseJSONValue(JSON);
  try
    if not (V is TJSONObject) then Exit;
    O := TJSONObject(V);
    if (O.GetValue('schema')<>nil) and (O.GetValue('schema').Value<>'1') then Exit;
    if O.GetValue('name') is TJSONString then
    begin Name:=O.GetValue('name').Value; if Trim(Name)<>'' then F.Name:=Copy(Name,1,31) end;
    Number('size',F.Size,MinimumSize,256); Number('letterSpacing',F.LetterSpacing,-32,256);
    Number('lineSpacing',F.LineSpacing,0,512); Bool('bold',F.Bold); Bool('italic',F.Italic);
  finally V.Free end;
end;

function TypographyJSON(const S: TTypewriterSettings): string;
var O: TJSONObject;
begin
  O:=TJSONObject.ParseJSONValue(FontSettingsJSON(S.Font)) as TJSONObject;
  try O.AddPair('rubyFont',TJSONObject.ParseJSONValue(FontSettingsJSON(S.Ruby.Font))); Result:=O.ToJSON
  finally O.Free end;
end;

procedure ReadTypographyJSON(const JSON: string; var S: TTypewriterSettings);
var V,R: TJSONValue;
begin
  ReadFontSettingsJSON(JSON,S.Font);
  // 旧版JSONにルビフォントがなければ、本文の名前と約40%のサイズを継承する。
  S.Ruby.Font.Name:=S.Font.Name; S.Ruby.Font.Size:=SafeNumber(S.Font.Size*0.4,26,4,256);
  if Length(JSON)>8192 then Exit;
  V:=TJSONObject.ParseJSONValue(JSON);
  try
    if not (V is TJSONObject) then Exit;
    R:=TJSONObject(V).GetValue('rubyFont');
    if R is TJSONObject then ReadFontSettingsJSON(R.ToJSON,S.Ruby.Font,4);
  finally V.Free end;
end;

function TextElements(const Text: string): TArray<string>;
var L: TList<string>; I, N, Code: Integer; C: string; JoinNext: Boolean;
  function ReadScalar: string;
  begin
    Result:=Text[I]; Code:=Ord(Text[I]); Inc(I);
    if (Code>=$D800) and (Code<=$DBFF) and (I<=N) and
      (Ord(Text[I])>=$DC00) and (Ord(Text[I])<=$DFFF) then
    begin Code:=$10000+(Code-$D800)*$400+Ord(Text[I])-$DC00; Result:=Result+Text[I]; Inc(I) end;
  end;
  function IsExtend(V: Integer): Boolean;
  begin
    Result:=((V>=$300) and (V<=$36F)) or ((V>=$1AB0) and (V<=$1AFF)) or
      ((V>=$1DC0) and (V<=$1DFF)) or ((V>=$20D0) and (V<=$20FF)) or
      ((V>=$FE00) and (V<=$FE0F)) or ((V>=$FE20) and (V<=$FE2F)) or
      ((V>=$E0100) and (V<=$E01EF)) or (V=$3099) or (V=$309A) or
      ((V>=$1F3FB) and (V<=$1F3FF)) or (V=$200D);
  end;
begin
  L:=TList<string>.Create;
  try
    I:=1; N:=Min(Length(Text),TW_MAX_TEXT); JoinNext:=False;
    // 上限位置がサロゲートの前半なら、壊れた1文字を作らず手前で止める。
    if (N<Length(Text)) and (N>0) and (Ord(Text[N])>=$D800) and (Ord(Text[N])<=$DBFF) then Dec(N);
    while I<=N do
    begin
      C:=ReadScalar;
      if C=#13 then begin if (I<=N) and (Text[I]=#10) then Inc(I); C:=#10 end;
      if (C<>#10) and (L.Count>0) and (L[L.Count-1]<>#10) and (IsExtend(Code) or JoinNext) then
        L[L.Count-1]:=L[L.Count-1]+C
      else L.Add(C);
      JoinNext:=Code=$200D;
    end;
    Result:=L.ToArray;
  finally L.Free end;
end;

function StableHash(Value: Cardinal): Cardinal;
var V: UInt64;
begin
  V:=Value xor (Value shr 16); V:=(V*$7FEB352D) and $FFFFFFFF;
  V:=V xor (V shr 15); V:=(V*$846CA68B) and $FFFFFFFF;
  Result:=Cardinal(V xor (V shr 16));
end;

function SignedNoise(Value: Cardinal): Double;
begin Result:=(StableHash(Value) and $FFFF)/32767.5-1 end;

end.
