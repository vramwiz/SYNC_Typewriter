unit Typewriter_Camera;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 完成時のズームと移動を時刻だけから評価する。入力・戻り値は値型で所有資源なし。
// 画面上の変換を補間し、ズームと中心移動の積による寄り道・揺り戻しを防ぐ。

interface

uses System.Types, Typewriter_Types;

type
  TTypewriterView = record
    Scale, OffsetX, OffsetY, Duration, Progress: Double;
  end;

// 倍率は百分率。ManualSeconds=0は倍率差・画面内移動量に応じた自動時間。
function CompletionView(Elapsed, PrintPercent, FinalPercent, ManualSeconds: Double;
  const StartFocus, FinalFocus: TPointF; Width, Height: Integer): TTypewriterView;
// Bounds全体が画面外に収まる位置から、完成倍率・完成座標へ飛び込む。
function FlyInView(Elapsed, FinalPercent, ManualSeconds, StartRatio: Double;
  Direction: TFlyDirection; const Bounds: TRectF; const FinalFocus: TPointF; Width,Height: Integer;
  AnchorX,AnchorY: Double): TTypewriterView;

implementation

uses System.Math;

function CompletionView(Elapsed, PrintPercent, FinalPercent, ManualSeconds: Double;
  const StartFocus, FinalFocus: TPointF; Width, Height: Integer): TTypewriterView;
var A,B,U,Ease,Ratio,Travel,Blend: Double;
begin
  Result:=Default(TTypewriterView);
  A:=SafeNumber(PrintPercent,350,0,2000)/100;
  B:=SafeNumber(FinalPercent,100,0,2000)/100;
  Result.Duration:=SafeNumber(ManualSeconds,0,0,30);
  if Result.Duration=0 then
  begin
    if (Abs(A-B)<1E-12) and (Abs(StartFocus.X-FinalFocus.X)<1E-6) and
      (Abs(StartFocus.Y-FinalFocus.Y)<1E-6) then Result.Duration:=0
    else
    begin
      Ratio:=Abs(Ln(Max(A,0.0001)/Max(B,0.0001)))/Ln(2);
      Travel:=Hypot(StartFocus.X-FinalFocus.X,StartFocus.Y-FinalFocus.Y)*Max(A,B)/
        Max(1,Hypot(Width,Height));
      Result.Duration:=EnsureRange(0.75+0.3*Ratio+0.3*Ln(1+Travel),0.75,4.0);
    end;
  end;
  if (Elapsed>=Result.Duration) or (Result.Duration=0) then
  begin
    Result.Scale:=B; Result.OffsetX:=-FinalFocus.X*B; Result.OffsetY:=-FinalFocus.Y*B;
    Result.Progress:=1; Exit;
  end;
  if Elapsed<=0 then
  begin Result.Scale:=A; Result.OffsetX:=-StartFocus.X*A; Result.OffsetY:=-StartFocus.Y*A; Exit end;
  U:=EnsureRange(Elapsed/Result.Duration,0.0,1.0);
  // 位置・速度・加速度を両端で連続にする5次補間。
  Ease:=U*U*U*(10+U*(-15+6*U));
  if (A>0) and (B>0) and (Abs(A-B)>1E-12) then
  begin
    Result.Scale:=Exp(Ln(A)+(Ln(B)-Ln(A))*Ease);
    Blend:=EnsureRange((Result.Scale-A)/(B-A),0.0,1.0);
  end
  else begin Result.Scale:=A+(B-A)*Ease; Blend:=Ease end;
  Result.Progress:=Blend;
  Result.OffsetX:=-StartFocus.X*A*(1-Blend)-FinalFocus.X*B*Blend;
  Result.OffsetY:=-StartFocus.Y*A*(1-Blend)-FinalFocus.Y*B*Blend;
end;

function FlyInView(Elapsed, FinalPercent, ManualSeconds, StartRatio: Double;
  Direction: TFlyDirection; const Bounds: TRectF; const FinalFocus: TPointF; Width,Height: Integer;
  AnchorX,AnchorY: Double): TTypewriterView;
var A,B,Ratio,CX,CY,SX,SY,EX,EY,Margin,U,Ease,Blend,Travel: Double;
begin
  Result:=Default(TTypewriterView); B:=SafeNumber(FinalPercent,100,0,2000)/100;
  Ratio:=SafeNumber(StartRatio,4,1,10); A:=B*Ratio;
  CX:=FinalFocus.X; CY:=FinalFocus.Y;
  SX:=-CX*A; SY:=-CY*A; EX:=-CX*B; EY:=-CY*B;
  Margin:=Max(24,Min(Width,Height)*0.05);
  case Direction of
    fdRight: SX:=Width+Margin-AnchorX-Bounds.Left*A;
    fdLeft: SX:=-Margin-AnchorX-Bounds.Right*A;
    fdTop: SY:=-Margin-AnchorY-Bounds.Bottom*A;
    fdBottom: SY:=Height+Margin-AnchorY-Bounds.Top*A;
  end;
  Result.Duration:=SafeNumber(ManualSeconds,0,0,30);
  if Result.Duration=0 then
  begin
    Travel:=Hypot(SX-EX,SY-EY)/Max(1,Hypot(Width,Height));
    Result.Duration:=EnsureRange(0.55+0.2*Ln(Ratio)+0.25*Ln(1+Travel),0.6,3.0);
  end;
  if Elapsed>=Result.Duration then
  begin Result.Scale:=B; Result.OffsetX:=EX; Result.OffsetY:=EY; Result.Progress:=1; Exit end;
  if Elapsed<=0 then
  begin Result.Scale:=A; Result.OffsetX:=SX; Result.OffsetY:=SY; Exit end;
  U:=EnsureRange(Elapsed/Result.Duration,0.0,1.0); Ease:=1-Power(1-U,3);
  if (A>0) and (B>0) and (Abs(A-B)>1E-12) then
  begin Result.Scale:=Exp(Ln(A)+(Ln(B)-Ln(A))*Ease); Blend:=(Result.Scale-A)/(B-A) end
  else begin Result.Scale:=A+(B-A)*Ease; Blend:=Ease end;
  Result.Progress:=Blend; Result.OffsetX:=SX+(EX-SX)*Blend; Result.OffsetY:=SY+(EY-SY)*Blend;
end;

end.
