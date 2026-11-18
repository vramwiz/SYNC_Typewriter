unit Typewriter_Audio;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 内蔵MP3から抽出した打鍵2種・改行音を、要求サンプル区間へPCMとして返す。
// 音量は0..100を0..1へ線形変換。シーク/分割/再描画で再生状態を保持しない。

interface

uses Typewriter_Types, Typewriter_Timeline, Typewriter_SoundBank;

type
  TAudioSamples = TArray<Single>;
  TTypewriterAudio = class
  private
    FTimeline: TTypewriterTimeline;
    FBank: TTypewriterSoundBank; // DLL所有の不変PCMを借用
  public
    constructor Create;
    destructor Destroy; override;
    // 出力は呼出側所有。既存音声への加算はDLL境界で行う。
    procedure Render(StartSample: Int64; Count, SampleRate: Integer;
      const S: TTypewriterSettings; var Output: TAudioSamples; Channel: Integer=0);
  end;

implementation

uses System.Math;

constructor TTypewriterAudio.Create;
begin
  inherited; FTimeline:=TTypewriterTimeline.Create; FBank:=SharedTypewriterSoundBank;
end;

destructor TTypewriterAudio.Destroy;
begin FTimeline.Free; inherited end;

procedure TTypewriterAudio.Render(StartSample: Int64; Count, SampleRate: Integer;
  const S: TTypewriterSettings; var Output: TAudioSamples; Channel: Integer);
var Events: TArray<TPrintEvent>; E: TPrintEvent; EventSample, FromIndex, ToIndex: Int64;
  First,Last,Lo,Hi,M,I,C,J: Integer; Pos,Fraction,Gain,V,StartTime,EndTime,T: Double;
  Clip: TSoundClip;
  function SoundTime(const Event: TPrintEvent): Double;
  begin if Event.Newline then Result:=Event.StartTime else Result:=Event.EndTime end;
begin
  SetLength(Output,Count); if Count=0 then Exit; FillChar(Output[0],Count*SizeOf(Single),0);
  if not S.Sound or (S.Volume<=0) or (SampleRate<=0) then Exit;
  FTimeline.Configure(S); Events:=FTimeline.Events;
  Gain:=SafeNumber(S.Volume,50,0,100)/100;
  StartTime:=StartSample/SampleRate-FBank.MaxDuration; EndTime:=(StartSample+Count)/SampleRate;
  Lo:=0; Hi:=Length(Events);
  while Lo<Hi do begin M:=Lo+(Hi-Lo) div 2; if SoundTime(Events[M])<StartTime then Lo:=M+1 else Hi:=M end;
  First:=Lo;
  for Last:=First to High(Events) do
  begin
    E:=Events[Last]; T:=SoundTime(E); if T>=EndTime then Break;
    if E.Newline then
    begin
      if S.NewlineMode=nmNone then Continue;
      Clip:=FBank.ReturnSound;
    end
    else if E.Audible then Clip:=FBank.Key(E.CharacterIndex) else Continue;
    EventSample:=Ceil(T*SampleRate-1E-7);
    FromIndex:=Max(Int64(0),EventSample-StartSample);
    ToIndex:=Min(Int64(Count-1),EventSample+Ceil(Clip.Duration*SampleRate)-1-StartSample);
    C:=Max(0,Channel) mod Clip.Channels;
    for I:=Integer(FromIndex) to Integer(ToIndex) do
    begin
      Pos:=(StartSample+I-EventSample)*(Clip.SampleRate/SampleRate); J:=Floor(Pos);
      if (J<0) or (J>=Clip.FrameCount) then Continue;
      Fraction:=Pos-J; V:=Clip.Samples[C][J];
      if J<Clip.FrameCount-1 then V:=V*(1-Fraction)+Clip.Samples[C][J+1]*Fraction;
      Output[I]:=Output[I]+V*Gain;
    end;
  end;
end;

end.
