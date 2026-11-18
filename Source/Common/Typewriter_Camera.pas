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
  TEffectPhase = record
    Duration,Linear,Progress: Double;
  end;

function EffectPhase(Elapsed,ManualSeconds,DefaultSeconds: Double): TEffectPhase;
function BounceView(Elapsed,FinalPercent,ManualSeconds: Double; const Center: TPointF): TTypewriterView;

// 倍率は百分率。ManualSeconds=0は倍率差・画面内移動量に応じた自動時間。
function CompletionView(Elapsed, PrintPercent, FinalPercent, ManualSeconds: Double;
  const StartFocus, FinalFocus: TPointF; Width, Height: Integer): TTypewriterView;
// 完成した文章の中心を固定し、倍率だけを変える。印字中の追従座標は受け取らない。
function CenterZoomView(Elapsed, FinalPercent, ManualSeconds, StartRatio: Double;
  const Center: TPointF; FromBack: Boolean=False): TTypewriterView;
// 完成倍率を維持し、画面pxの開始差分から完成位置へ移動する。
function MoveView(Elapsed, FinalPercent, ManualSeconds, StartX,StartY: Double;
  const Center: TPointF; Width,Height: Integer): TTypewriterView;

implementation

uses System.Math;

function SmoothStep(U: Double): Double;
begin U:=EnsureRange(U,0.0,1.0); Result:=U*U*U*(10+U*(-15+6*U)) end;

function EffectPhase(Elapsed,ManualSeconds,DefaultSeconds: Double): TEffectPhase;
begin
  Result.Duration:=SafeNumber(ManualSeconds,0,0,30);
  if Result.Duration=0 then Result.Duration:=SafeNumber(DefaultSeconds,1,0.01,30);
  Result.Linear:=EnsureRange(Elapsed/Result.Duration,0.0,1.0);
  Result.Progress:=SmoothStep(Result.Linear);
end;

function BounceView(Elapsed,FinalPercent,ManualSeconds: Double; const Center: TPointF): TTypewriterView;
var P: TEffectPhase; Factor: Double;
begin
  Result:=Default(TTypewriterView); P:=EffectPhase(Elapsed,ManualSeconds,0.9);
  if P.Linear>=1 then Factor:=1
  else if P.Linear<=0.6 then Factor:=0.82+0.26*SmoothStep(P.Linear/0.6)
  else Factor:=1.08-0.08*SmoothStep((P.Linear-0.6)/0.4);
  Result.Scale:=SafeNumber(FinalPercent,100,0,2000)/100*Factor;
  Result.OffsetX:=-Center.X*Result.Scale; Result.OffsetY:=-Center.Y*Result.Scale;
  Result.Duration:=P.Duration; Result.Progress:=P.Progress;
end;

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

function CenterZoomView(Elapsed, FinalPercent, ManualSeconds, StartRatio: Double;
  const Center: TPointF; FromBack: Boolean): TTypewriterView;
var A,B,Ratio,U,Ease: Double;
begin
  Result:=Default(TTypewriterView); B:=SafeNumber(FinalPercent,100,0,2000)/100;
  Ratio:=SafeNumber(StartRatio,4,1,10); if FromBack then Ratio:=1/Ratio;
  A:=B*Ratio;
  Result.Duration:=SafeNumber(ManualSeconds,0,0,30);
  if Result.Duration=0 then
  begin
    if Abs(A-B)<1E-12 then Result.Duration:=0
    else Result.Duration:=EnsureRange(0.6+0.3*Abs(Ln(Ratio))/Ln(2),0.6,3.0);
  end;
  if (Elapsed>=Result.Duration) or (Result.Duration=0) then
  begin Result.Scale:=B; Result.Progress:=1 end
  else if Elapsed<=0 then Result.Scale:=A
  else
  begin
    U:=EnsureRange(Elapsed/Result.Duration,0.0,1.0);
    Ease:=U*U*U*(10+U*(-15+6*U));
    if (A>0) and (B>0) then Result.Scale:=Exp(Ln(A)+(Ln(B)-Ln(A))*Ease)
    else Result.Scale:=A+(B-A)*Ease;
    Result.Progress:=Ease;
  end;
  // 毎時刻で文章の中心を同じ画面座標へ写す。パン用の座標補間を混ぜない。
  Result.OffsetX:=-Center.X*Result.Scale; Result.OffsetY:=-Center.Y*Result.Scale;
end;

function MoveView(Elapsed, FinalPercent, ManualSeconds, StartX,StartY: Double;
  const Center: TPointF; Width,Height: Integer): TTypewriterView;
var SX,SY,Travel,U,Ease: Double;
begin
  Result:=Default(TTypewriterView);
  Result.Scale:=SafeNumber(FinalPercent,100,0,2000)/100;
  SX:=SafeNumber(StartX,0,-16384,16384); SY:=SafeNumber(StartY,600,-16384,16384);
  Result.Duration:=SafeNumber(ManualSeconds,0,0,30);
  if Result.Duration=0 then
  begin
    Travel:=Hypot(SX,SY)/Max(1,Hypot(Width,Height));
    if Travel<=1E-12 then Result.Duration:=0
    else Result.Duration:=EnsureRange(0.6+0.6*Ln(1+Travel),0.6,3.0);
  end;
  if (Elapsed>=Result.Duration) or (Result.Duration=0) then Ease:=1
  else if Elapsed<=0 then Ease:=0
  else
  begin U:=EnsureRange(Elapsed/Result.Duration,0.0,1.0); Ease:=U*U*U*(10+U*(-15+6*U)) end;
  Result.Progress:=Ease;
  // 移動量は画面pxのまま加える。文字サイズやカメラ倍率で拡大しない。
  Result.OffsetX:=-Center.X*Result.Scale+SX*(1-Ease);
  Result.OffsetY:=-Center.Y*Result.Scale+SY*(1-Ease);
end;

end.
