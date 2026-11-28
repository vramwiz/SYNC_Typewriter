unit Typewriter_Timeline;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 共通印字時計。再生履歴を持たず、映像と音声が同じイベント時刻を参照する。

interface

uses Typewriter_Types, Typewriter_Text;

const TYPEWRITER_COMPLETION_HOLD = 0.5;

type
  TPrintEvent = record
    Element: string;
    StartTime, EndTime: Double;
    CharacterIndex: Integer;
    Newline, Audible: Boolean;
  end;
  TTypewriterTimeline = class
  private
    FText: string;
    FPrintInterval, FNewlineInterval, FDuration: Double;
    FEvents: TArray<TPrintEvent>;
    FDocument: TTypewriterDocument;
    FReady: Boolean;
    function GetCompletionStart: Double;
  public
    // 所有するイベント配列を必要時だけ再構築する。空白も印字間隔を消費する。
    procedure Configure(const S: TTypewriterSettings);
    function LastCompleted(Time: Double): Integer;
    function PrintedCount(Time: Double): Integer;
    property Events: TArray<TPrintEvent> read FEvents;
    property Document: TTypewriterDocument read FDocument;
    property Duration: Double read FDuration;
    property CompletionStart: Double read GetCompletionStart;
  end;

implementation

uses System.Math;

function TTypewriterTimeline.GetCompletionStart: Double;
begin
  Result:=FDuration;
  // 印字時計へ待ち時間を足さず、完成演出の開始だけを遅らせる。
  if (Length(FEvents)>0) and (FEvents[High(FEvents)].CharacterIndex>=0) then
    Result:=Result+TYPEWRITER_COMPLETION_HOLD;
end;

procedure TTypewriterTimeline.Configure(const S: TTypewriterSettings);
var Elements: TArray<string>; I, Index: Integer; P, N, T: Double; E: TPrintEvent;
begin
  P:=SafeNumber(S.PrintInterval,0.1,0.001,10); N:=SafeNumber(S.NewlineInterval,0.5,0,30);
  // 「なし」は改行の待ち時間も省く。設定された改行速度自体は保持する。
  if S.NewlineMode=nmNone then N:=0;
  if FReady and (FText=S.Text) and (FPrintInterval=P) and (FNewlineInterval=N) then Exit;
  if not FReady or (FText<>S.Text) then FDocument:=ParseTypewriterText(S.Text);
  Elements:=FDocument.Elements;
  SetLength(FEvents,Length(Elements)); T:=0; Index:=0;
  for I:=0 to High(Elements) do
  begin
    E:=Default(TPrintEvent); E.Element:=Elements[I]; E.Newline:=E.Element=#10;
    E.StartTime:=T;
    if E.Newline then T:=T+N else begin T:=T+P; Inc(Index) end;
    E.EndTime:=T; E.CharacterIndex:=Index-1;
    E.Audible:=not E.Newline and (E.Element<>' ') and (E.Element<>'　') and (E.Element<>#9);
    FEvents[I]:=E;
  end;
  FText:=S.Text; FPrintInterval:=P; FNewlineInterval:=N; FDuration:=T; FReady:=True;
end;

function TTypewriterTimeline.LastCompleted(Time: Double): Integer;
var L, R, M: Integer;
begin
  L:=0; R:=Length(FEvents);
  while L<R do
  begin M:=L+(R-L) div 2; if FEvents[M].EndTime<=Time+1E-10 then L:=M+1 else R:=M end;
  Result:=L-1;
end;

function TTypewriterTimeline.PrintedCount(Time: Double): Integer;
var I: Integer;
begin
  I:=LastCompleted(Time);
  if I<0 then Exit(0);
  Result:=FEvents[I].CharacterIndex+1;
end;

end.
