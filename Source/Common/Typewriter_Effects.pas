unit Typewriter_Effects;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 完成演出のRGBA処理。元映像を加工せず、呼出側所有の透明レイヤーだけを処理する。

interface

uses System.Types, Typewriter_Types;

function AlphaBounds(const Pixels: TTypewriterPixels; Width,Height: Integer): TRect;
procedure MixLayers(const A,B: TTypewriterPixels; Mix: Double; var Output: TTypewriterPixels);
procedure CompositeLayer(const Layer: TTypewriterPixels; var Output: TTypewriterPixels);
procedure ClipBelow(var Layer: TTypewriterPixels; Width,Height: Integer; Bottom: Double);
procedure RevealCenter(var Layer: TTypewriterPixels; Width,Height: Integer; CenterX,Progress: Double);
procedure BlurLayer(var Layer: TTypewriterPixels; Width,Height: Integer; Radius: Double;
  var ScratchA,ScratchB: TTypewriterPixels);

implementation

uses System.Math, AviUtl2FilterTypes;

function AlphaBounds(const Pixels: TTypewriterPixels; Width,Height: Integer): TRect;
var X,Y: Integer;
begin
  Result:=Rect(Width,Height,0,0);
  for Y:=0 to Height-1 do for X:=0 to Width-1 do
    if Pixels[Y*Width+X].A>0 then
    begin Result.Left:=Min(Result.Left,X); Result.Top:=Min(Result.Top,Y);
      Result.Right:=Max(Result.Right,X+1); Result.Bottom:=Max(Result.Bottom,Y+1) end;
  if Result.Right<=Result.Left then Result:=Rect(0,0,0,0);
end;

procedure MixLayers(const A,B: TTypewriterPixels; Mix: Double; var Output: TTypewriterPixels);
var I: Integer; WA,WB,Alpha: Double;
begin
  Mix:=EnsureRange(Mix,0.0,1.0); SetLength(Output,Length(A));
  for I:=0 to High(A) do
  begin
    WA:=A[I].A*(1-Mix); WB:=B[I].A*Mix; Alpha:=WA+WB;
    Output[I]:=Default(TPIXEL_RGBA);
    if Alpha<=0 then Continue;
    Output[I].R:=EnsureRange(Round((A[I].R*WA+B[I].R*WB)/Alpha),0,255);
    Output[I].G:=EnsureRange(Round((A[I].G*WA+B[I].G*WB)/Alpha),0,255);
    Output[I].B:=EnsureRange(Round((A[I].B*WA+B[I].B*WB)/Alpha),0,255);
    Output[I].A:=EnsureRange(Round(Alpha),0,255);
  end;
end;

procedure CompositeLayer(const Layer: TTypewriterPixels; var Output: TTypewriterPixels);
var I: Integer; A,DA,OA: Double; P,C: TPIXEL_RGBA;
begin
  for I:=0 to High(Layer) do
  begin
    C:=Layer[I]; if C.A=0 then Continue;
    if C.A=255 then begin Output[I]:=C; Continue end;
    P:=Output[I]; A:=C.A/255; DA:=P.A/255; OA:=A+DA*(1-A);
    P.R:=EnsureRange(Round((C.R*A+P.R*DA*(1-A))/OA),0,255);
    P.G:=EnsureRange(Round((C.G*A+P.G*DA*(1-A))/OA),0,255);
    P.B:=EnsureRange(Round((C.B*A+P.B*DA*(1-A))/OA),0,255);
    P.A:=EnsureRange(Round(OA*255),0,255); Output[I]:=P;
  end;
end;

procedure ClipBelow(var Layer: TTypewriterPixels; Width,Height: Integer; Bottom: Double);
var X,Y,I: Integer; Coverage: Double;
begin
  for Y:=Max(0,Floor(Bottom)) to Height-1 do
  begin
    Coverage:=EnsureRange(Bottom-Y,0.0,1.0);
    for X:=0 to Width-1 do
    begin I:=Y*Width+X; Layer[I].A:=Round(Layer[I].A*Coverage) end;
  end;
end;

procedure RevealCenter(var Layer: TTypewriterPixels; Width,Height: Integer; CenterX,Progress: Double);
var Bounds: TRect; X,Y,I: Integer; HalfWidth,Coverage: Double;
begin
  if Progress>=1 then Exit;
  if Progress<=0 then begin FillChar(Layer[0],Length(Layer)*4,0); Exit end;
  Bounds:=AlphaBounds(Layer,Width,Height); if Bounds.IsEmpty then Exit;
  HalfWidth:=Max(Abs(Bounds.Left-CenterX),Abs(Bounds.Right-CenterX))*Progress;
  for X:=Bounds.Left to Bounds.Right-1 do
  begin
    Coverage:=EnsureRange(HalfWidth-Abs(X+0.5-CenterX)+0.5,0.0,1.0);
    if Coverage=1 then Continue;
    for Y:=Bounds.Top to Bounds.Bottom-1 do
    begin I:=Y*Width+X; Layer[I].A:=Round(Layer[I].A*Coverage) end;
  end;
end;

procedure BlurLayer(var Layer: TTypewriterPixels; Width,Height: Integer; Radius: Double;
  var ScratchA,ScratchB: TTypewriterPixels);
var Bounds: TRect; I,X,Y,Pass,Whole,Pad: Integer; Fraction,Divisor: Double;
  procedure BoxPass(const Source: TTypewriterPixels; var Dest: TTypewriterPixels; Horizontal: Boolean);
  var Line,Position,FirstLine,LastLine,First,Last,J,Index,Step,Base: Integer;
    SR,SG,SB,SA,ER,EG,EB,EA: Integer; P: TPIXEL_RGBA;
    procedure Add(Position,Sign: Integer);
    begin
      if (Position<First) or (Position>Last) then Exit;
      P:=Source[Base+Position*Step];
      Inc(SR,Sign*P.R); Inc(SG,Sign*P.G); Inc(SB,Sign*P.B); Inc(SA,Sign*P.A);
    end;
    procedure Edge(Position: Integer);
    begin
      if (Position<First) or (Position>Last) then Exit;
      P:=Source[Base+Position*Step]; Inc(ER,P.R); Inc(EG,P.G); Inc(EB,P.B); Inc(EA,P.A);
    end;
  begin
    if Horizontal then begin FirstLine:=Bounds.Top; LastLine:=Bounds.Bottom-1; First:=Bounds.Left; Last:=Bounds.Right-1; Step:=1 end
    else begin FirstLine:=Bounds.Left; LastLine:=Bounds.Right-1; First:=Bounds.Top; Last:=Bounds.Bottom-1; Step:=Width end;
    for Line:=FirstLine to LastLine do
    begin
      if Horizontal then Base:=Line*Width else Base:=Line;
      SR:=0; SG:=0; SB:=0; SA:=0;
      for J:=First-Whole to First+Whole do Add(J,1);
      for Position:=First to Last do
      begin
        ER:=0; EG:=0; EB:=0; EA:=0;
        if Fraction>0 then begin Edge(Position-Whole-1); Edge(Position+Whole+1) end;
        Index:=Base+Position*Step;
        Dest[Index].R:=EnsureRange(Round((SR+Fraction*ER)/Divisor),0,255);
        Dest[Index].G:=EnsureRange(Round((SG+Fraction*EG)/Divisor),0,255);
        Dest[Index].B:=EnsureRange(Round((SB+Fraction*EB)/Divisor),0,255);
        Dest[Index].A:=EnsureRange(Round((SA+Fraction*EA)/Divisor),0,255);
        Add(Position-Whole,-1); Add(Position+Whole+1,1);
      end;
    end;
  end;
begin
  Radius:=SafeNumber(Radius,0,0,12); if Radius<=0 then Exit;
  Bounds:=AlphaBounds(Layer,Width,Height); if Bounds.IsEmpty then Exit;
  Whole:=Floor(Radius); Fraction:=Radius-Whole; Divisor:=2*Whole+1+2*Fraction;
  Pad:=Ceil(Radius)*3+1; Bounds.Inflate(Pad,Pad);
  Bounds.Left:=Max(0,Bounds.Left); Bounds.Top:=Max(0,Bounds.Top);
  Bounds.Right:=Min(Width,Bounds.Right); Bounds.Bottom:=Min(Height,Bounds.Bottom);
  SetLength(ScratchA,Length(Layer)); SetLength(ScratchB,Length(Layer));
  FillChar(ScratchA[0],Length(ScratchA)*4,0); FillChar(ScratchB[0],Length(ScratchB)*4,0);
  for Y:=Bounds.Top to Bounds.Bottom-1 do for X:=Bounds.Left to Bounds.Right-1 do
  begin
    I:=Y*Width+X; ScratchA[I].A:=Layer[I].A;
    ScratchA[I].R:=Round(Layer[I].R*Layer[I].A/255);
    ScratchA[I].G:=Round(Layer[I].G*Layer[I].A/255);
    ScratchA[I].B:=Round(Layer[I].B*Layer[I].A/255);
  end;
  // 3回の分離ボックスフィルター。小数半径で段差を抑え、透明色の縁も正しくぼかす。
  for Pass:=1 to 3 do begin BoxPass(ScratchA,ScratchB,True); BoxPass(ScratchB,ScratchA,False) end;
  FillChar(Layer[0],Length(Layer)*4,0);
  for Y:=Bounds.Top to Bounds.Bottom-1 do for X:=Bounds.Left to Bounds.Right-1 do
  begin
    I:=Y*Width+X; Layer[I].A:=ScratchA[I].A; if Layer[I].A=0 then Continue;
    Layer[I].R:=EnsureRange(Round(ScratchA[I].R*255/Layer[I].A),0,255);
    Layer[I].G:=EnsureRange(Round(ScratchA[I].G*255/Layer[I].A),0,255);
    Layer[I].B:=EnsureRange(Round(ScratchA[I].B*255/Layer[I].A),0,255);
  end;
end;

end.
