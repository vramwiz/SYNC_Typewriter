unit SYNC_Typewriter_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// タイプライター演出/SYNC。映像・音声の所有キャッシュとロックを分離する。
// 各コールバックはホストデータをその呼出内だけ借用し、例外をDLL境界から漏らさない。

interface

uses AviUtl2FilterTypes;

const TYPEWRITER_REQUIRED_VERSION = 2011600;
function GetTypewriterFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  Typewriter_Types, Typewriter_Renderer, Typewriter_Audio, Typewriter_Parameters;

type
  TTypewriterSession = class
  private
    FVideoLock,FAudioLock: TCriticalSection;
    FRenderer: TTypewriterRenderer;
    FAudio: TTypewriterAudio;
    FInput,FOutput: TTypewriterPixels;
    FSamples,FMix: TAudioSamples;
  public
    constructor Create;
    destructor Destroy; override;
    function Video(V: PFILTER_PROC_VIDEO): Byte;
    function Audio(A: PFILTER_PROC_AUDIO): Byte;
  end;

var Initialized: Boolean;

constructor TTypewriterSession.Create;
begin
  inherited; FVideoLock:=TCriticalSection.Create; FAudioLock:=TCriticalSection.Create;
  FRenderer:=TTypewriterRenderer.Create; FAudio:=TTypewriterAudio.Create;
end;

destructor TTypewriterSession.Destroy;
begin FAudio.Free; FRenderer.Free; FAudioLock.Free; FVideoLock.Free; inherited end;

function TTypewriterSession.Video(V: PFILTER_PROC_VIDEO): Byte;
var W,H: Integer; S: TTypewriterSettings;
begin
  Result:=0; if not Assigned(V^.SetImageData) then Exit;
  W:=V^.Object_^.Width; H:=V^.Object_^.Height;
  if (W<=0) or (H<=0) then
  begin if V^.Scene=nil then Exit; W:=V^.Scene^.Width; H:=V^.Scene^.Height end;
  if (W<=0) or (H<=0) or (W>8192) or (H>8192) or (Int64(W)*H>TW_MAX_PIXELS) then Exit;
  FVideoLock.Acquire;
  try
    S:=ReadTypewriterSettings;
    if Assigned(V^.GetImageData) and (V^.Object_^.Width=W) and (V^.Object_^.Height=H) then
    begin SetLength(FInput,W*H); V^.GetImageData(@FInput[0]) end else FInput:=nil;
    FRenderer.Render(FInput,W,H,V^.Object_^.Time,S,FOutput);
    V^.SetImageData(@FOutput[0],W,H); Result:=1;
  finally FVideoLock.Release end;
end;

function TTypewriterSession.Audio(A: PFILTER_PROC_AUDIO): Byte;
var N,C,I: Integer; S: TTypewriterSettings;
begin
  Result:=0;
  if (A^.Scene=nil) or not Assigned(A^.SetSampleData) then Exit;
  N:=A^.Object_^.SampleNum;
  if (N<0) or (N>16777216) or (A^.Scene^.SampleRate<8000) or (A^.Scene^.SampleRate>384000) or
    (A^.Object_^.ChannelNum<1) or (A^.Object_^.ChannelNum>32) then Exit;
  if N=0 then Exit(1);
  FAudioLock.Acquire;
  try
    S:=ReadTypewriterSettings;
    SetLength(FMix,N);
    for C:=0 to A^.Object_^.ChannelNum-1 do
    begin
      FAudio.Render(A^.Object_^.SampleIndex,N,A^.Scene^.SampleRate,S,FSamples,C);
      if Assigned(A^.GetSampleData) then A^.GetSampleData(@FMix[0],C) else FillChar(FMix[0],N*4,0);
      for I:=0 to N-1 do FMix[I]:=FMix[I]+FSamples[I];
      A^.SetSampleData(@FMix[0],C);
    end;
    Result:=1;
  finally FAudioLock.Release end;
end;

function ProcVideo(V: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result:=0; if (V=nil) or (V^.Object_=nil) or (V^.UserData=nil) then Exit;
  try Result:=TTypewriterSession(V^.UserData).Video(V)
  except on E: Exception do OutputDebugString(PChar('SYNC_Typewriter video: '+E.Message)) end;
end;

function ProcAudio(A: PFILTER_PROC_AUDIO): Byte; cdecl;
begin
  Result:=0; if (A=nil) or (A^.Object_=nil) or (A^.UserData=nil) then Exit;
  try Result:=TTypewriterSession(A^.UserData).Audio(A)
  except on E: Exception do OutputDebugString(PChar('SYNC_Typewriter audio: '+E.Message)) end;
end;

function CreateSession(EffectID: Int64): Pointer; cdecl;
begin Result:=nil; try Result:=TTypewriterSession.Create except end end;

procedure DestroySession(EffectID: Int64; UserData: Pointer); cdecl;
begin try TTypewriterSession(UserData).Free except end end;

function GetTypewriterFilterTable: PFILTER_PLUGIN_TABLE;
begin
  if not Initialized then
  begin
    SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_AUDIO or FILTER_FLAG_FILTER or FILTER_FLAG_USERDATA,
      'タイプライター演出','SYNC','タイプライター演出 / SYNC_Typewriter v'+TW_VERSION,ProcVideo,ProcAudio);
    RegisterTypewriterParameters; GetPluginTable^.Func_Create:=CreateSession;
    GetPluginTable^.Func_Destroy:=DestroySession; Initialized:=True;
  end;
  Result:=GetPluginTable;
end;

end.
