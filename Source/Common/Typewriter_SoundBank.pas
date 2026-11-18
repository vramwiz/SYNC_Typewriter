unit Typewriter_SoundBank;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// ユーザー提供MP3をDLLのRCDATAから一度だけ復号する。外部DLL・一時ファイル不要。
// 原本は変更しない。短い打鍵2種と改行音を抽出し、共有PCMをDLL終了時まで所有する。

interface

uses System.SysUtils;

type
  TSoundClip = class
  public
    SampleRate, Channels, SourceStartFrame, SourceFrameCount: Integer;
    Samples: TArray<TArray<Single>>;
    function FrameCount: Integer;
    function Duration: Double;
  end;
  TTypewriterSoundBank = class
  private
    FKeys: array[0..1] of TSoundClip;
    FReturn: TSoundClip;
    FMaxDuration: Double;
  public
    constructor Create;
    destructor Destroy; override;
    // 戻り値は借用。呼出側では解放・変更しない。
    function Key(Index: Integer): TSoundClip;
    property ReturnSound: TSoundClip read FReturn;
    property MaxDuration: Double read FMaxDuration;
  end;

// 初回だけロック内で構築。以後の読み取りは不変で、音声コールバック中は復号しない。
function SharedTypewriterSoundBank: TTypewriterSoundBank;

implementation

uses Winapi.Windows, System.Classes, System.Math, System.SyncObjs, MP3Decoder;

var Bank: TTypewriterSoundBank; BankLock: TCriticalSection;

function TSoundClip.FrameCount: Integer;
begin Result:=0; if Length(Samples)>0 then Result:=Length(Samples[0]) end;

function TSoundClip.Duration: Double;
begin Result:=FrameCount/Max(1,SampleRate) end;

function EmbeddedMP3(const Name: string): TDecodedAudio;
var S: TResourceStream;
begin
  S:=TResourceStream.Create(HInstance,Name,RT_RCDATA);
  try
    if S.Size>16*1024*1024 then raise ERangeError.Create('効果音MP3が16MiBを超えています。');
    Result:=DecodeMP3Stream(S);
    if (Result.FrameCount=0) or (Result.FrameCount>Int64(Result.SampleRate)*30) then
      raise ERangeError.Create('効果音は30秒以内のMP3を指定してください。');
  finally S.Free end;
end;

function Magnitude(const Audio: TDecodedAudio; Frame: Integer): Integer;
var C: Integer; S: SmallInt;
begin
  Result:=0;
  for C:=0 to Audio.Channels-1 do
  begin
    Move(Audio.PCM[(Frame*Audio.Channels+C)*2],S,2);
    Result:=Max(Result,Abs(Integer(S)));
  end;
end;

function AttackAt(const Audio: TDecodedAudio; FromFrame: Integer): Integer;
var I,Peak,Threshold: Integer;
begin
  Peak:=0;
  for I:=0 to Audio.FrameCount-1 do Peak:=Max(Peak,Magnitude(Audio,I));
  // 小さな先行ノイズではなく、はっきりした打撃を開始候補にする。
  Threshold:=Max(128,Round(Peak*0.5)); Result:=-1;
  for I:=Max(0,FromFrame) to Audio.FrameCount-1 do
    if Magnitude(Audio,I)>=Threshold then
      Exit(Max(FromFrame,I-Max(1,Round(Audio.SampleRate*0.003))));
end;

function ExtractClip(const Audio: TDecodedAudio; StartFrame: Integer; Seconds: Double): TSoundClip;
var I,C,N,FadeIn,FadeOut: Integer; S: SmallInt; Gain: Double;
begin
  if StartFrame<0 then raise EInvalidOp.Create('効果音に打音が見つかりません。');
  Result:=TSoundClip.Create;
  try
    Result.SampleRate:=Audio.SampleRate; Result.Channels:=Audio.Channels;
    Result.SourceStartFrame:=StartFrame; Result.SourceFrameCount:=Audio.FrameCount;
    N:=Min(Round(Seconds*Audio.SampleRate),Integer(Audio.FrameCount)-StartFrame);
    if N<2 then raise EInvalidOp.Create('効果音の抽出区間が短すぎます。');
    FadeIn:=Max(1,Round(0.0005*Audio.SampleRate)); FadeOut:=Max(1,Round(0.003*Audio.SampleRate));
    SetLength(Result.Samples,Audio.Channels);
    for C:=0 to Audio.Channels-1 do
    begin
      SetLength(Result.Samples[C],N);
      for I:=0 to N-1 do
      begin
        Move(Audio.PCM[((StartFrame+I)*Audio.Channels+C)*2],S,2);
        Gain:=Min(1,I/FadeIn)*Min(1,(N-1-I)/FadeOut);
        Result.Samples[C][I]:=S/32768*Gain;
      end;
    end;
  except Result.Free; raise end;
end;

constructor TTypewriterSoundBank.Create;
var Audio: TDecodedAudio; First,Second,I: Integer;
begin
  inherited;
  Audio:=EmbeddedMP3('TYPEWRITER_KEY_MP3'); First:=AttackAt(Audio,0);
  if First<0 then raise EInvalidOp.Create('打鍵音MP3に有効な打音がありません。');
  Second:=AttackAt(Audio,First+Round(Audio.SampleRate*0.18));
  if Second<0 then Second:=First;
  FKeys[0]:=ExtractClip(Audio,First,0.1); FKeys[1]:=ExtractClip(Audio,Second,0.1);
  Audio:=EmbeddedMP3('TYPEWRITER_RETURN_MP3');
  FReturn:=ExtractClip(Audio,AttackAt(Audio,0),0.5);
  FMaxDuration:=FReturn.Duration;
  for I:=0 to 1 do FMaxDuration:=Max(FMaxDuration,FKeys[I].Duration);
end;

destructor TTypewriterSoundBank.Destroy;
begin FKeys[0].Free; FKeys[1].Free; FReturn.Free; inherited end;

function TTypewriterSoundBank.Key(Index: Integer): TSoundClip;
begin Result:=FKeys[Index and 1] end;

function SharedTypewriterSoundBank: TTypewriterSoundBank;
begin
  BankLock.Acquire;
  try if Bank=nil then Bank:=TTypewriterSoundBank.Create; Result:=Bank finally BankLock.Release end;
end;

initialization
  BankLock:=TCriticalSection.Create;
finalization
  Bank.Free; BankLock.Free;
end.
