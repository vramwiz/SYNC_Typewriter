unit Typewriter_Drawing;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// RGBAへ直接合成する小さな描画器。バッファは呼出側所有、Bind中だけ借用する。

interface

uses AviUtl2FilterTypes, Typewriter_Types;

type
  TTypewriterCanvas = class
  private
    FBuffer: PPIXEL_RGBA;
    FW,FH: Integer;
    FScale,FOX,FOY,FAlpha: Double;
  public
    procedure Bind(var Buffer: TTypewriterPixels; Width,Height: Integer;
      Scale,OffsetX,OffsetY,Alpha: Double);
    procedure Unbind;
    procedure Blend(X,Y: Integer; const Color: TPIXEL_RGBA; Coverage: Double=1);
    procedure RoundRect(L,T,R,B,Radius: Double; const TopColor,BottomColor: TPIXEL_RGBA);
    procedure Ellipse(CX,CY,RX,RY: Double; const Color: TPIXEL_RGBA);
    procedure Line(X1,Y1,X2,Y2,Thickness: Double; const Color: TPIXEL_RGBA);
    function ScreenX(X: Double): Double;
    function ScreenY(Y: Double): Double;
    property Scale: Double read FScale;
  end;

function Ink(R,G,B: Byte; A: Byte=255): TPIXEL_RGBA;

implementation

uses System.Math;

function Ink(R,G,B: Byte; A: Byte): TPIXEL_RGBA;
begin Result.R:=R; Result.G:=G; Result.B:=B; Result.A:=A end;

procedure TTypewriterCanvas.Bind(var Buffer: TTypewriterPixels; Width,Height: Integer;
  Scale,OffsetX,OffsetY,Alpha: Double);
begin
  FBuffer:=@Buffer[0]; FW:=Width; FH:=Height; FScale:=Scale;
  FOX:=OffsetX; FOY:=OffsetY; FAlpha:=Alpha;
end;

procedure TTypewriterCanvas.Unbind;
begin FBuffer:=nil end;

function TTypewriterCanvas.ScreenX(X: Double): Double;
begin Result:=X*FScale+FOX end;
function TTypewriterCanvas.ScreenY(Y: Double): Double;
begin Result:=Y*FScale+FOY end;

procedure TTypewriterCanvas.Blend(X,Y: Integer; const Color: TPIXEL_RGBA; Coverage: Double);
var P: PPIXEL_RGBA; A,DA,OA: Double;
begin
  if (X<0) or (Y<0) or (X>=FW) or (Y>=FH) then Exit;
  A:=Color.A/255*FAlpha*EnsureRange(Coverage,0.0,1.0); if A<=0 then Exit;
  P:=PPIXEL_RGBA(NativeUInt(FBuffer)+NativeUInt((Y*FW+X)*4));
  DA:=P.A/255; OA:=A+DA*(1-A); if OA<=0 then Exit;
  P.R:=EnsureRange(Round((Color.R*A+P.R*DA*(1-A))/OA),0,255);
  P.G:=EnsureRange(Round((Color.G*A+P.G*DA*(1-A))/OA),0,255);
  P.B:=EnsureRange(Round((Color.B*A+P.B*DA*(1-A))/OA),0,255);
  P.A:=EnsureRange(Round(OA*255),0,255);
end;

procedure TTypewriterCanvas.RoundRect(L,T,R,B,Radius: Double; const TopColor,BottomColor: TPIXEL_RGBA);
var X,Y,X0,X1,Y0,Y1: Integer; CX,CY,HX,HY,QX,QY,D,Mix,Rad: Double; C: TPIXEL_RGBA;
begin
  L:=ScreenX(L); R:=ScreenX(R); T:=ScreenY(T); B:=ScreenY(B);
  X0:=Max(0,Floor(L-1)); X1:=Min(FW-1,Ceil(R+1));
  Y0:=Max(0,Floor(T-1)); Y1:=Min(FH-1,Ceil(B+1)); if (X0>X1) or (Y0>Y1) then Exit;
  Rad:=Min(Radius*FScale,Min((R-L)/2,(B-T)/2)); Rad:=Max(0,Rad);
  CX:=(L+R)/2; CY:=(T+B)/2; HX:=(R-L)/2-Rad; HY:=(B-T)/2-Rad;
  for Y:=Y0 to Y1 do
  begin
    Mix:=EnsureRange((Y+0.5-T)/Max(1,B-T),0.0,1.0);
    C.R:=Round(TopColor.R+(BottomColor.R-TopColor.R)*Mix);
    C.G:=Round(TopColor.G+(BottomColor.G-TopColor.G)*Mix);
    C.B:=Round(TopColor.B+(BottomColor.B-TopColor.B)*Mix);
    C.A:=Round(TopColor.A+(BottomColor.A-TopColor.A)*Mix);
    for X:=X0 to X1 do
    begin
      QX:=Abs(X+0.5-CX)-HX; QY:=Abs(Y+0.5-CY)-HY;
      D:=Hypot(Max(QX,0),Max(QY,0))+Min(Max(QX,QY),0)-Rad;
      if D<0.5 then Blend(X,Y,C,0.5-D);
    end;
  end;
end;

procedure TTypewriterCanvas.Ellipse(CX,CY,RX,RY: Double; const Color: TPIXEL_RGBA);
var X,Y,X0,X1,Y0,Y1: Integer; D,NX,NY: Double;
begin
  CX:=ScreenX(CX); CY:=ScreenY(CY); RX:=RX*FScale; RY:=RY*FScale;
  if (RX<=0) or (RY<=0) then Exit;
  X0:=Max(0,Floor(CX-RX-1)); X1:=Min(FW-1,Ceil(CX+RX+1));
  Y0:=Max(0,Floor(CY-RY-1)); Y1:=Min(FH-1,Ceil(CY+RY+1));
  for Y:=Y0 to Y1 do for X:=X0 to X1 do
  begin
    NX:=(X+0.5-CX)/RX; NY:=(Y+0.5-CY)/RY;
    D:=(Sqrt(NX*NX+NY*NY)-1)*Min(RX,RY);
    if D<0.5 then Blend(X,Y,Color,0.5-D);
  end;
end;

procedure TTypewriterCanvas.Line(X1,Y1,X2,Y2,Thickness: Double; const Color: TPIXEL_RGBA);
var X,Y,X0,XE,Y0,YE: Integer; DX,DY,Len,Q,D,Rad: Double;
begin
  X1:=ScreenX(X1); X2:=ScreenX(X2); Y1:=ScreenY(Y1); Y2:=ScreenY(Y2); Rad:=Thickness*FScale/2;
  X0:=Max(0,Floor(Min(X1,X2)-Rad-1)); XE:=Min(FW-1,Ceil(Max(X1,X2)+Rad+1));
  Y0:=Max(0,Floor(Min(Y1,Y2)-Rad-1)); YE:=Min(FH-1,Ceil(Max(Y1,Y2)+Rad+1));
  DX:=X2-X1; DY:=Y2-Y1; Len:=DX*DX+DY*DY;
  for Y:=Y0 to YE do for X:=X0 to XE do
  begin
    Q:=0; if Len>0 then Q:=EnsureRange(((X+0.5-X1)*DX+(Y+0.5-Y1)*DY)/Len,0.0,1.0);
    D:=Hypot(X+0.5-X1-DX*Q,Y+0.5-Y1-DY*Q)-Rad;
    if D<0.5 then Blend(X,Y,Color,0.5-D);
  end;
end;

end.
