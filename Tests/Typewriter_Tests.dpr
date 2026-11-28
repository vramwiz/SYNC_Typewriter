program Typewriter_Tests;

// 本番AUF2のエクスポート、時刻境界、RGBA、音声区間とフォントUIを検査する。
// AVI/IDE/既存プロジェクトには触れず、検査結果だけ指定フォルダーへ保存する。
{$APPTYPE CONSOLE}
{$R+}{$Q+}

uses System.SysUtils, System.Classes, System.Math, System.Types, System.IOUtils,
  System.Diagnostics, Winapi.Windows, Winapi.Messages, Vcl.Graphics, Vcl.Imaging.pngimage,
  AviUtl2FilterTypes in '..\Source\Lib\AviUtl2FilterTypes.pas',
  Typewriter_Types in '..\Source\Common\Typewriter_Types.pas',
  Typewriter_Camera in '..\Source\Common\Typewriter_Camera.pas',
  Typewriter_Effects in '..\Source\Common\Typewriter_Effects.pas',
  Typewriter_Text in '..\Source\Common\Typewriter_Text.pas',
  Typewriter_Fonts in '..\Source\Common\Typewriter_Fonts.pas',
  Typewriter_Layout in '..\Source\Common\Typewriter_Layout.pas',
  Typewriter_Timeline in '..\Source\Common\Typewriter_Timeline.pas',
  Typewriter_SoundBank in '..\Source\Common\Typewriter_SoundBank.pas',
  MP3Decoder in '..\Source\Lib\MP3Decoder\MP3Decoder.pas',
  MP3Types in '..\Source\Lib\MP3Decoder\Core\MP3Types.pas',
  MP3BitStream in '..\Source\Lib\MP3Decoder\Core\MP3BitStream.pas',
  MP3Frame in '..\Source\Lib\MP3Decoder\Core\MP3Frame.pas',
  MP3Huffman in '..\Source\Lib\MP3Decoder\Core\MP3Huffman.pas',
  MP3Layer3 in '..\Source\Lib\MP3Decoder\Core\MP3Layer3.pas',
  MP3ScaleFactors in '..\Source\Lib\MP3Decoder\Core\MP3ScaleFactors.pas';

{$R '..\Sounds\Typewriter_Sounds.res'}

type
  TGetTable = function: PFILTER_PLUGIN_TABLE; cdecl;
  TInitialize = function(Version: Cardinal): Byte; cdecl;
  TRequired = function: Cardinal; cdecl;
  TUninitialize = procedure; cdecl;
  PItem = ^TItem;
  TItem = record ItemType,Name: PWideChar end;
  TSamples = TArray<Single>;
  PStrikeOptions = ^TStrikeOptions;
  TStrikeOptions = array[0..2] of TFILTER_ITEM_SELECT_ITEM;
  PRubyOptions = ^TRubyOptions;
  TRubyOptions = array[0..3] of TFILTER_ITEM_SELECT_ITEM;
  PCompletionOptions = ^TCompletionOptions;
  TCompletionOptions = array[0..10] of TFILTER_ITEM_SELECT_ITEM;
  PHideRule = ^TFILTER_ITEM_HIDE_RULE;

const
  TRACK_NAMES: array[0..10] of string = ('X座標','Y座標','印字中拡大率','完成時拡大率',
    '透明度','印字速度','改行速度','拡大切替時間','かすれ具合','印字ずれ','音量');

var
  Table: PFILTER_PLUGIN_TABLE;
  TextItem,FontItem: PFILTER_ITEM_STRING;
  ModeItem,StrikeItem,NewlineItem: PFILTER_ITEM_SELECT;
  CompletionItem,DirectionItem,RubyAlignItem: PFILTER_ITEM_SELECT;
  RubyEnabledItem,RubyFitItem: PFILTER_ITEM_CHECK;
  RubyYOffsetItem,FlyRatioItem: PFILTER_ITEM_TRACK;
  StartXItem,StartYItem: PFILTER_ITEM_TRACK;
  FollowItem,SoundItem: PFILTER_ITEM_CHECK;
  ColorItem: PFILTER_ITEM_COLOR;
  Tracks: array[0..10] of PFILTER_ITEM_TRACK;
  FontButton: PFILTER_ITEM_BUTTON;
  Scene: TSCENE_INFO;
  Obj,AudioObj: TOBJECT_INFO;
  Video: TFILTER_PROC_VIDEO;
  Audio: TFILTER_PROC_AUDIO;
  Captured,HostInput: TTypewriterPixels;
  CapturedAudio: array[0..1] of TSamples;
  HostAudio: array[0..1] of Single;
  TextBacking,FontBacking,OutputDirectory: string;
  Tests,ImageCount,AudioCount: Integer;
  UIError: string;
  UISetCount,UIStage,UITicks: Integer;
  UIValue: UTF8String;
  UITimer: UINT_PTR;
  UICancel,UINoChange: Boolean;

function PrintWindow(Wnd: HWND; DC: HDC; Flags: UINT): BOOL; stdcall; external 'user32.dll';

procedure Check(Condition: Boolean; const MessageText: string);
begin InterlockedIncrement(Tests); if not Condition then raise Exception.Create(MessageText) end;

function Same(const A,B: TTypewriterPixels): Boolean;
begin Result:=(Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A)*4)) end;

function SameAudio(const A,B: TSamples): Boolean;
begin Result:=(Length(A)=Length(B)) and ((Length(A)=0) or CompareMem(@A[0],@B[0],Length(A)*4)) end;

function Coverage(const A: TTypewriterPixels): Integer;
var P: TPIXEL_RGBA;
begin Result:=0; for P in A do if P.A>0 then Inc(Result) end;

procedure GetImage(Buffer: PPIXEL_RGBA); cdecl;
begin
  if Length(HostInput)>0 then Move(HostInput[0],Buffer^,Length(HostInput)*4)
  else FillChar(Buffer^,Obj.Width*Obj.Height*4,0);
end;

procedure SetImage(Buffer: PPIXEL_RGBA; Width,Height: Integer); cdecl;
begin
  Inc(ImageCount); Check((Width=Scene.Width) and (Height=Scene.Height),'Frame size');
  SetLength(Captured,Width*Height); Move(Buffer^,Captured[0],Length(Captured)*4);
end;

procedure GetSamples(Buffer: System.PSingle; Channel: Integer); cdecl;
var I: Integer; P: System.PSingle;
begin P:=Buffer; for I:=0 to AudioObj.SampleNum-1 do begin P^:=HostAudio[Channel]; Inc(P) end end;

procedure SetSamples(Buffer: System.PSingle; Channel: Integer); cdecl;
begin
  Inc(AudioCount); Check((Channel>=0) and (Channel<2),'Channel');
  SetLength(CapturedAudio[Channel],AudioObj.SampleNum);
  Move(Buffer^,CapturedAudio[Channel][0],AudioObj.SampleNum*4);
end;

procedure SizeFrame(W,H: Integer);
begin Scene.Width:=W; Scene.Height:=H; Obj.Width:=W; Obj.Height:=H; HostInput:=nil end;

procedure Configure(const S: TTypewriterSettings);
begin
  TextBacking:=S.Text; FontBacking:=TypographyJSON(S);
  TextItem^.Value:=PChar(TextBacking); FontItem^.Value:=PChar(FontBacking);
  Tracks[0]^.Value:=S.X; Tracks[1]^.Value:=S.Y; Tracks[2]^.Value:=S.PrintScale;
  Tracks[3]^.Value:=S.FinalScale; Tracks[4]^.Value:=S.Transparency;
  Tracks[5]^.Value:=S.PrintInterval; Tracks[6]^.Value:=S.NewlineInterval; Tracks[7]^.Value:=S.Transition;
  Tracks[8]^.Value:=S.Wear; Tracks[9]^.Value:=S.Misalignment; Tracks[10]^.Value:=S.Volume;
  ModeItem^.Value:=Ord(S.Display); StrikeItem^.Value:=Ord(S.Strike);
  NewlineItem^.Value:=Ord(S.NewlineMode);
  FollowItem^.Value:=Ord(S.Follow); SoundItem^.Value:=Ord(S.Sound);
  ColorItem^.R:=S.R; ColorItem^.G:=S.G; ColorItem^.B:=S.B;
  CompletionItem^.Value:=Ord(S.Completion); DirectionItem^.Value:=Ord(S.FlyDirection);
  RubyAlignItem^.Value:=RubyAlignmentValue(S.Ruby.Alignment); RubyEnabledItem^.Value:=Ord(S.Ruby.Enabled);
  RubyFitItem^.Value:=Ord(S.Ruby.FitWidth); RubyYOffsetItem^.Value:=S.Ruby.YOffset;
  FlyRatioItem^.Value:=S.FlyStartRatio;
  StartXItem^.Value:=S.StartX; StartYItem^.Value:=S.StartY;
end;

function Render(Time: Double): TTypewriterPixels;
var Before: Integer;
begin
  Obj.Time:=Time; Before:=ImageCount;
  Check(Table^.Func_Proc_Video(@Video)=1,'AUF2 render at '+FloatToStr(Time));
  Check(ImageCount=Before+1,'SetImage callback'); Result:=Copy(Captured);
end;

function RenderAudio(Start: Int64; Count: Integer; Rate: Integer=48000): TSamples;
var Before: Integer;
begin
  Scene.SampleRate:=Rate; AudioObj.SampleIndex:=Start; AudioObj.SampleNum:=Count; Before:=AudioCount;
  Check(Table^.Func_Proc_Audio(@Audio)=1,'AUF2 audio');
  Check(AudioCount=Before+2,'Both audio channels');
  Result:=Copy(CapturedAudio[0]);
end;

procedure SavePNG(const A: TTypewriterPixels; W,H: Integer; const Name: string);
var PNG: TPngImage; X,Y,I: Integer; Row: PByte;
begin
  PNG:=TPngImage.CreateBlank(COLOR_RGBALPHA,8,W,H);
  try
    for Y:=0 to H-1 do
    begin
      Row:=PNG.Scanline[Y];
      for X:=0 to W-1 do
      begin
        I:=Y*W+X; Row[X*3]:=A[I].B; Row[X*3+1]:=A[I].G;
        Row[X*3+2]:=A[I].R; PNG.AlphaScanline[Y]^[X]:=A[I].A;
      end;
    end;
    PNG.SaveToFile(TPath.Combine(OutputDirectory,Name));
  finally PNG.Free end;
end;

procedure SaveWav(const Samples: TSamples; Rate: Integer; const Name: string);
var F: TFileStream; Size,DataSize: Cardinal; Tag: AnsiString; Format,Channels,Bits,Align: Word;
begin
  F:=TFileStream.Create(TPath.Combine(OutputDirectory,Name),fmCreate);
  try
    DataSize:=Length(Samples)*4; Size:=DataSize+36; Tag:='RIFF'; F.WriteBuffer(Tag[1],4); F.WriteBuffer(Size,4);
    Tag:='WAVEfmt '; F.WriteBuffer(Tag[1],8); Size:=16; F.WriteBuffer(Size,4);
    Format:=3; Channels:=1; Bits:=32; Align:=4; F.WriteBuffer(Format,2); F.WriteBuffer(Channels,2);
    F.WriteBuffer(Rate,4); Size:=Rate*4; F.WriteBuffer(Size,4); F.WriteBuffer(Align,2); F.WriteBuffer(Bits,2);
    Tag:='data'; F.WriteBuffer(Tag[1],4); F.WriteBuffer(DataSize,4);
    if DataSize>0 then F.WriteBuffer(Samples[0],DataSize);
  finally F.Free end;
end;

procedure Bind;
var P: PPointer; N,I: Integer; Name,Kind: string;
begin
  P:=PPointer(Table^.Items); N:=0;
  while P^<>nil do
  begin
    Inc(N); Check(N<60,'Unterminated item list'); Name:=PItem(P^)^.Name; Kind:=PItem(P^)^.ItemType;
    if Name='表示文字列' then begin Check(Kind='text','Multiline text SDK item'); TextItem:=P^ end;
    if (Name='フォント設定データ') and (Kind='string') then FontItem:=P^;
    if Name='表示方式' then ModeItem:=P^;
    if Name='打鍵演出' then StrikeItem:=P^;
    if Name='改行演出' then begin Check(Kind='select','Newline mode is a standard dropdown'); NewlineItem:=P^ end;
    if Name='完成時演出' then CompletionItem:=P^;
    if (Name='飛び込み方向') and (Kind='select') then DirectionItem:=P^;
    if (Name='飛び込み方向') and (Kind='hiderule') then
      Check(PHideRule(P^)^.ConditionName=nil,'Legacy direction is hidden');
    if Name='飛び込み開始倍率' then FlyRatioItem:=P^;
    if Name='開始X' then StartXItem:=P^;
    if Name='開始Y' then StartYItem:=P^;
    if Name='ルビ表示' then RubyEnabledItem:=P^;
    if Name='ルビを親文字幅に収める' then RubyFitItem:=P^;
    if Name='ルビ横揃え' then RubyAlignItem:=P^;
    if Name='ルビYオフセット' then RubyYOffsetItem:=P^;
    if Name='印字位置追従' then FollowItem:=P^;
    if Name='効果音' then SoundItem:=P^;
    if Name='文字色' then ColorItem:=P^;
    if Name='フォント設定' then FontButton:=P^;
    for I:=0 to High(Tracks) do if (Name=TRACK_NAMES[I]) and ((Kind='track') or (Kind='track2')) then Tracks[I]:=P^;
    Inc(P);
  end;
  Check(N=38,'Parameter count');
  Check((NewlineItem<>nil) and (NewlineItem^.Value=Ord(nmPaperFeed)),'Existing objects default to paper feed');
  Check((string(PStrikeOptions(NewlineItem^.List)^[0].Name)='紙送り') and
    (PStrikeOptions(NewlineItem^.List)^[0].Value=Ord(nmPaperFeed)) and
    (string(PStrikeOptions(NewlineItem^.List)^[1].Name)='なし') and
    (PStrikeOptions(NewlineItem^.List)^[1].Value=Ord(nmNone)) and
    (PStrikeOptions(NewlineItem^.List)^[2].Name=nil),'Paper feed and none newline choices');
  Check((TextItem<>nil) and (FontItem<>nil) and (ModeItem<>nil) and (StrikeItem<>nil),'Core items');
  Check((FollowItem<>nil) and (SoundItem<>nil) and (ColorItem<>nil) and (FontButton<>nil),'Controls');
  Check((CompletionItem<>nil) and (DirectionItem<>nil) and (FlyRatioItem<>nil) and
    (RubyEnabledItem<>nil) and (RubyFitItem<>nil) and (RubyAlignItem<>nil) and (RubyYOffsetItem<>nil),'Ruby and completion controls');
  Check((CompletionItem^.Value=0) and (RubyEnabledItem^.Value=1) and (RubyFitItem^.Value=1) and
    (RubyAlignItem^.Value=1) and (RubyYOffsetItem^.Value=0) and (FlyRatioItem^.Value=4),'Ruby and completion defaults');
  Check((string(PCompletionOptions(CompletionItem^.List)^[0].Name)='スムーズ移行') and
    (string(PCompletionOptions(CompletionItem^.List)^[1].Name)='手前から') and
    (PCompletionOptions(CompletionItem^.List)^[1].Value=1) and
    (string(PCompletionOptions(CompletionItem^.List)^[2].Name)='奥から') and
    (PCompletionOptions(CompletionItem^.List)^[2].Value=2) and
    (string(PCompletionOptions(CompletionItem^.List)^[3].Name)='移動') and
    (PCompletionOptions(CompletionItem^.List)^[3].Value=3) and
    (string(PCompletionOptions(CompletionItem^.List)^[4].Name)='瞬間切替') and
    (string(PCompletionOptions(CompletionItem^.List)^[5].Name)='フェード') and
    (string(PCompletionOptions(CompletionItem^.List)^[6].Name)='反動') and
    (string(PCompletionOptions(CompletionItem^.List)^[7].Name)='紙送り') and
    (string(PCompletionOptions(CompletionItem^.List)^[8].Name)='中央から開く') and
    (string(PCompletionOptions(CompletionItem^.List)^[9].Name)='ピント合わせ') and
    (PCompletionOptions(CompletionItem^.List)^[10].Name=nil),'Ten completion choices with saved mode value');
  for I:=0 to 9 do Check(PCompletionOptions(CompletionItem^.List)^[I].Value=I,'Completion values are stable');
  Check((StartXItem<>nil) and (StartYItem<>nil),'Start position controls');
  Check((StartXItem^.Value=0) and (StartYItem^.Value=600) and
    (StartXItem^.S=-16384) and (StartXItem^.E=16384) and (StartXItem^.Step=0.1) and
    (StartYItem^.S=-16384) and (StartYItem^.E=16384) and (StartYItem^.Step=0.1),'Start position units and defaults');
  Check((string(PRubyOptions(RubyAlignItem^.List)^[0].Name)='自然幅') and
    (PRubyOptions(RubyAlignItem^.List)^[0].Value=1) and
    (string(PRubyOptions(RubyAlignItem^.List)^[1].Name)='両端合わせ') and
    (PRubyOptions(RubyAlignItem^.List)^[1].Value=3) and
    (string(PRubyOptions(RubyAlignItem^.List)^[2].Name)='中心合わせ') and
    (PRubyOptions(RubyAlignItem^.List)^[2].Value=4) and
    (PRubyOptions(RubyAlignItem^.List)^[3].Name=nil),'Exactly three ruby placement modes');
  for I:=0 to High(Tracks) do Check(Tracks[I]<>nil,'Missing track '+TRACK_NAMES[I]);
  Check((Tracks[10]^.S=0) and (Tracks[10]^.E=100) and (Tracks[10]^.Step=0.01) and
    (Tracks[10]^.Value=50),'Volume range/step/default');
  Check((ModeItem^.Value=0) and (StrikeItem^.Value=1) and (Tracks[7]^.Value=0),'Visual defaults');
  Check((string(Tracks[7]^.ItemType)='track2') and
    (string(PFILTER_ITEM_TRACK2(Tracks[7])^.ZeroDisplay)='自動'),'Automatic completion transition');
  Check((ColorItem^.R=255) and (ColorItem^.G=255) and (ColorItem^.B=255),'White initial text');
  Check((PStrikeOptions(StrikeItem^.List)^[0].Value=0) and (PStrikeOptions(StrikeItem^.List)^[1].Value=1) and
    (PStrikeOptions(StrikeItem^.List)^[2].Name=nil),'Only none/simple strike choices');
  Check((string(Tracks[5]^.ItemType)='track2') and (Tracks[5]^.Step=0.001) and
    (Tracks[5]^.S=0.001) and (Tracks[5]^.Value=0.1) and
    (PFILTER_ITEM_TRACK2(Tracks[5])^.SliderRatio=0.02),'Fine print interval control');
  Check((string(Tracks[6]^.ItemType)='track2') and (Tracks[6]^.Step=0.001) and
    (PFILTER_ITEM_TRACK2(Tracks[6])^.SliderRatio=0.05),'Fine newline interval control');
  Check(Assigned(FontButton^.Callback2),'Font callback2');
  Check(SizeOf(TFILTER_ITEM_TRACK)=48,'Track ABI');
  Check(SizeOf(TFILTER_ITEM_TRACK2)=64,'Track2 ABI');
  Check(NativeUInt(@Video.UserData)-NativeUInt(@Video)=280,'Video userdata ABI offset');
  Check(NativeUInt(@Obj.SampleIndex)-NativeUInt(@Obj)=40,'Object sample index ABI');
  Check(NativeUInt(@Obj.EffectLayer)-NativeUInt(@Obj)=96,'Object effect layer ABI');
  Check(NativeUInt(@Audio.UserData)-NativeUInt(@Audio)=72,'Audio userdata ABI offset');
end;

procedure TestCompletionCamera;
var V,Previous,Again,Small,Large: TTypewriterView; A,B,P: TPointF;
  I,K,J: Integer; X,Y,StartX,StartY,EndX,EndY,PrevDistance,Distance,Cross: Double;
  Scales: array[0..4] of Double;
begin
  A:=PointF(780,320); B:=PointF(300,140);
  Scales[0]:=10; Scales[1]:=100; Scales[2]:=350; Scales[3]:=1000; Scales[4]:=2000;
  for K:=0 to High(Scales) do for J:=0 to High(Scales) do
  begin
    V:=CompletionView(0,Scales[K],Scales[J],1.2,A,B,1280,720);
    Check((V.Scale=Scales[K]/100) and (V.OffsetX=-A.X*V.Scale),'Exact transition start');
    Check(V.Duration=1.2,'Manual transition duration');
    P:=PointF(-150,240); StartX:=(P.X-A.X)*Scales[K]/100; StartY:=(P.Y-A.Y)*Scales[K]/100;
    EndX:=(P.X-B.X)*Scales[J]/100; EndY:=(P.Y-B.Y)*Scales[J]/100;
    PrevDistance:=Hypot(StartX-EndX,StartY-EndY); Previous:=V;
    for I:=1 to 120 do
    begin
      V:=CompletionView(I/100,Scales[K],Scales[J],1.2,A,B,1280,720);
      X:=P.X*V.Scale+V.OffsetX; Y:=P.Y*V.Scale+V.OffsetY;
      Distance:=Hypot(X-EndX,Y-EndY);
      Check(Distance<=PrevDistance+1E-7,'No screen-space overshoot or reversal');
      Cross:=(X-StartX)*(EndY-StartY)-(Y-StartY)*(EndX-StartX);
      Check(Abs(Cross)<0.001,'Straight screen-space path with simultaneous zoom');
      Check((V.Scale>=Min(Scales[K],Scales[J])/100-1E-9) and
        (V.Scale<=Max(Scales[K],Scales[J])/100+1E-9),'Scale stays between endpoints');
      if I=1 then Check(Abs(V.Scale-Previous.Scale)<0.001,'Soft transition acceleration');
      PrevDistance:=Distance;
    end;
    Check((V.Scale=Scales[J]/100) and (V.OffsetX=-B.X*V.Scale),'Exact transition endpoint');
    Again:=CompletionView(0.37,Scales[K],Scales[J],1.2,A,B,1280,720);
    CompletionView(0.9,Scales[K],Scales[J],1.2,A,B,1280,720);
    V:=CompletionView(0.37,Scales[K],Scales[J],1.2,A,B,1280,720);
    Check(CompareMem(@V,@Again,SizeOf(V)),'Seek-independent camera');
  end;
  Small:=CompletionView(0,110,100,0,PointF(310,140),B,1280,720);
  Large:=CompletionView(0,2000,50,0,PointF(3000,1500),B,1280,720);
  Check((Small.Duration>=0.75) and (Large.Duration>Small.Duration) and (Large.Duration<=4),'Automatic time accounts for scale and pan');
  V:=CompletionView(0,100,100,0,B,B,1280,720); Check(V.Duration=0,'Unchanged view needs no transition');
  for I:=0 to 120 do
  begin
    V:=CompletionView(I/100,100,0,1.2,A,B,1280,720);
    Check(not IsNan(V.Scale) and not IsInfinite(V.OffsetX),'Zero final scale stays finite');
    V:=CompletionView(I/100,0,100,1.2,A,B,1280,720);
    Check(not IsNan(V.Scale) and not IsInfinite(V.OffsetY),'Zero initial scale stays finite');
  end;
end;

procedure TestCompletionVideo;
var S: TTypewriterSettings; A,B,FinalFrame: TTypewriterPixels; I: Integer;
  Timeline: TTypewriterTimeline; FinishTime: Double;
begin
  S:=DefaultTypewriterSettings; S.Text:='ABCD'; S.PrintScale:=800; S.FinalScale:=100;
  S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0; S.Transition:=0; Configure(S);
  B:=Render(0.4); A:=Render(0.8999);
  Check(Same(A,B),'Final character is held before automatic transition');
  Check(not Same(B,Render(1.3)),'Legacy zero setting now transitions automatically after hold');
  FinalFrame:=Render(20); Check(not Same(B,FinalFrame),'Auto zoom reaches final view');
  Render(0.8); Check(Same(B,Render(0.4)),'Completion reverse seek matches');
  S.Text:='AB'+sLineBreak; Configure(S);
  Check(Same(Render(0.7-1E-7),Render(0.7)),'No jump after trailing newline');
  S.Text:='最後の一文字から'+sLineBreak+'文章全体へ。'; S.Strike:=smSimple; Configure(S);
  // 実AUF2の完成前後を比較できる静止画も残す。
  Timeline:=TTypewriterTimeline.Create;
  try Timeline.Configure(S); FinishTime:=Timeline.CompletionStart finally Timeline.Free end;
  for I:=0 to 4 do SavePNG(Render(FinishTime+I*0.5),Obj.Width,Obj.Height,Format('completion_%.2d.png',[I]));
end;

procedure TestCompletionHold;
var S,Reference: TTypewriterSettings; Mode: TCompletionMode; Display: TDisplayMode;
  Timeline: TTypewriterTimeline; DoneTime,StartTime: Double; I: Integer;
  A,B,FinalFrame: TTypewriterPixels;
begin
  SizeFrame(400,256); Timeline:=TTypewriterTimeline.Create;
  try
    for Mode:=Low(Mode) to High(Mode) do for Display:=Low(Display) to High(Display) do
    begin
      S:=DefaultTypewriterSettings; S.Text:='[最後](さいご)の字'; S.Font.Size:=48; S.Ruby.Font.Size:=18;
      S.Completion:=Mode; S.Display:=Display; S.PrintScale:=278; S.FinalScale:=60; S.Transition:=0.6;
      S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
      if Display=dmMachine then begin S.R:=30; S.G:=30; S.B:=30 end;
      Timeline.Configure(S); DoneTime:=Timeline.Duration; StartTime:=Timeline.CompletionStart;
      Check(Abs(StartTime-DoneTime-0.5)<1E-9,'Completion waits half a second without changing print time');
      // 印字が続く同じ文章を基準に、最後の文字への通常の追従とルビを確認する。
      Reference:=S; Reference.Text:=S.Text+'X'; Configure(Reference); B:=Render(DoneTime);
      Configure(S); A:=Render(DoneTime);
      if (Display=dmText) and not Same(A,B) then
      begin
        SavePNG(A,Obj.Width,Obj.Height,'hold_actual.png'); SavePNG(B,Obj.Width,Obj.Height,'hold_expected.png');
      end;
      // 本体表示は追記したXの分だけ用紙の幅も変わるため、全文字の画素比較は文字のみで行う。
      if Display=dmText then
        Check(Same(A,B),Format('Final character remains visible with the normal typing camera (mode=%d)',[Ord(Mode)]));
      for I:=1 to 3 do
        Check(Same(A,Render(DoneTime+I*0.4999/3)),'Completion effect starts during the final-character hold');
      if Mode in [cmSmooth,cmFade] then
        Check(Same(A,Render(StartTime)),'Smooth or fade start loses the held final character');
      if Mode=cmCut then Check(Same(Render(StartTime),Render(20)),'Cut does not switch at the end of hold');
      B:=Render(StartTime+0.3); Check(not Same(A,B),'Completion effect did not start after hold');
      if Mode in [cmSmooth,cmCut,cmFade] then
      begin
        SavePNG(A,Obj.Width,Obj.Height,Format('hold_%d_%d.png',[Ord(Mode),Ord(Display)]));
        SavePNG(B,Obj.Width,Obj.Height,Format('after_hold_%d_%d.png',[Ord(Mode),Ord(Display)]));
      end;
      FinalFrame:=Render(20); Check(Same(FinalFrame,Render(StartTime+0.6+1E-7)),'Hold changed the effect duration or final frame');
      Check(Same(A,Render(DoneTime+0.25)),'Reverse seek does not reproduce the held final character');
    end;
    for I:=0 to 2 do
    begin
      S:=DefaultTypewriterSettings; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
      S.Text:='A'+sLineBreak+sLineBreak; if I=1 then S.NewlineMode:=nmNone;
      if I=2 then begin S.Text:='[一文字](ひともじ)'; S.Follow:=False end;
      Timeline.Configure(S); DoneTime:=Timeline.Duration;
      Reference:=S; Reference.Text:=S.Text+'X'; Configure(Reference); B:=Render(DoneTime);
      Configure(S); A:=Render(DoneTime);
      if S.Follow then Check(Same(A,B),'Hold loses trailing-newline placement');
      Check(Same(A,Render(DoneTime+0.4999)),'Trailing newlines or follow OFF skip the final-character hold');
    end;
  finally Timeline.Free; SizeFrame(1280,720) end;
end;

procedure TestTimeline;
var T: TTypewriterTimeline; S: TTypewriterSettings; E: TArray<string>; F: TFontSettings;
begin
  T:=TTypewriterTimeline.Create;
  try
    S:=DefaultTypewriterSettings; S.Text:='日A'+sLineBreak+'本！'; T.Configure(S);
    Check(Abs(T.Duration-0.9)<1E-9,'Fixed duration (not object length)');
    Check(Abs(T.CompletionStart-1.4)<1E-9,'Completion hold does not extend the print timeline');
    Check(T.PrintedCount(0.099)=0,'Before first character'); Check(T.PrintedCount(0.1)=1,'First boundary');
    Check(T.PrintedCount(0.2)=2,'Second boundary'); Check(T.PrintedCount(0.799)=2,'Newline pause');
    Check(T.PrintedCount(0.8)=3,'New line first character'); Check(T.PrintedCount(0.9)=4,'Completion');
    Check(T.PrintedCount(0.0)=0,'Reverse seek state');
    S.PrintInterval:=0.2; T.Configure(S); Check(Abs(T.Duration-1.3)<1E-9,'Separate print interval');
    S.PrintInterval:=0.101; S.NewlineInterval:=0.503; T.Configure(S);
    Check(Abs(T.Duration-0.907)<1E-9,'Millisecond interval precision');
    Check((T.PrintedCount(0.1009)=0) and (T.PrintedCount(0.101)=1),'0.101 second boundary');
    S.PrintInterval:=0.001; S.NewlineInterval:=0; T.Configure(S);
    Check(Abs(T.Duration-0.004)<1E-9,'One millisecond minimum');
    S.PrintInterval:=0.2;
    S.NewlineInterval:=0; T.Configure(S); Check(Abs(T.Duration-0.8)<1E-9,'Zero newline delay');
    S:=DefaultTypewriterSettings; S.Text:='AB'+sLineBreak+'CD'; S.NewlineMode:=nmNone;
    T.Configure(S); Check(Abs(T.Duration-0.4)<1E-9,'None newline mode skips the configured delay');
    Check((T.Events[2].StartTime=T.Events[2].EndTime) and
      (T.PrintedCount(0.2999)=2) and (T.PrintedCount(0.3)=3),'Next row follows normal character interval');
    S.NewlineInterval:=30; T.Configure(S); Check(Abs(T.Duration-0.4)<1E-9,'None ignores even a long newline interval');
    S.NewlineMode:=nmPaperFeed; T.Configure(S); Check(Abs(T.Duration-30.4)<1E-9,'Switching back restores the saved delay');
    S.NewlineMode:=nmNone; S.Text:=sLineBreak+'A'+sLineBreak+sLineBreak+'B'+sLineBreak;
    T.Configure(S); Check((Abs(T.Duration-0.2)<1E-9) and (T.PrintedCount(0)=0) and
      (T.PrintedCount(0.1)=1) and (T.PrintedCount(0.2)=2),'Leading consecutive and trailing newlines consume no time');
    S.Text:=sLineBreak+sLineBreak; T.Configure(S);
    Check((T.Duration=0) and (T.LastCompleted(0)=1),'Only newlines finish immediately in none mode');
    Check(T.CompletionStart=0,'Newlines alone do not add a completion hold');
    S.Text:=''; T.Configure(S); Check((T.Duration=0) and (T.PrintedCount(5)=0),'Empty timeline');
    Check(T.CompletionStart=0,'Empty text does not add a completion hold');
    E:=TextElements('か'+#$3099+'カナ漢字！A'+#$D842#$DFB7+#13#10+#13+'x');
    Check((Length(E)=11) and (E[0]='か'+#$3099) and (Length(E[7])=2) and (E[8]=#10),'Unicode elements');
    F:=DefaultFontSettings; F.Bold:=True; F.Italic:=True; F.LetterSpacing:=1.25; F.LineSpacing:=31.5;
    S.Font:=DefaultFontSettings; ReadFontSettingsJSON(FontSettingsJSON(F),S.Font);
    Check((F.Name=S.Font.Name) and S.Font.Bold and S.Font.Italic and
      (S.Font.LetterSpacing=1.25) and (S.Font.LineSpacing=31.5),'Font JSON persistence');
    ReadFontSettingsJSON('{broken',S.Font); Check(S.Font.Bold,'Invalid JSON fallback');
    ReadFontSettingsJSON('{"size":"bad","bold":{},"lineSpacing":null}',S.Font);
    Check(S.Font.Bold and (S.Font.Size=64),'Wrong JSON field types ignored');
    ReadFontSettingsJSON('{"schema":999,"size":200}',S.Font); Check(S.Font.Size=64,'Future schema ignored');
  finally T.Free end;
end;

procedure TestRubySyntax;
var D: TTypewriterDocument; S,R: TTypewriterSettings; A,B: TTypewriterTimeline; I: Integer;
  procedure TextCase(const Input,Expected: string; Count: Integer);
  begin
    D:=ParseTypewriterText(Input); Check(D.PlainText=Expected,'Ruby parse: '+Input);
    Check(Length(D.Rubies)=Count,'Ruby span count: '+Input);
  end;
begin
  TextCase('海(うみ)','海',1); Check((D.Rubies[0].StartIndex=0) and (D.Rubies[0].Count=1) and
    (D.Rubies[0].Reading='うみ'),'Single Kanji association');
  TextCase('漢字(かんじ)','漢字',1); Check(D.Rubies[0].StartIndex=1,'Ungrouped attaches only last Kanji');
  TextCase('[漢字](かんじ)','漢字',1); Check(D.Rubies[0].Count=2,'Grouped Kanji association');
  TextCase('海（うみ）','海（うみ）',0); TextCase('［漢字］(かんじ)','［漢字］(かんじ)',0);
  TextCase('海\(うみ\)','海(うみ)',0); TextCase('\[注記\]','[注記]',0);
  TextCase('\\','\',0); TextCase('\q','\q',0); TextCase('\','\',0);
  TextCase('[SYNC](シンク)','SYNC',1); TextCase('[海の音](うみのおと)','海の音',1);
  TextCase('[海\[\]](かい)','海[]',1); TextCase('海(う\(み\))','海',1);
  Check(D.Rubies[0].Reading='う(み)','Escapes inside reading');
  TextCase('海()','海()',0); TextCase('海( )','海( )',0);
  TextCase('海(うみ','海(うみ',0); TextCase('[漢字](かんじ','[漢字](かんじ',0);
  TextCase('[漢字]','[漢字]',0); TextCase('[漢[字](かんじ)]','[漢[字](かんじ)]',0);
  TextCase('海(字(じ))','海(字(じ))',0); TextCase('海(うみ)(余談)','海(余談)',1);
  TextCase(#$D842#$DFB7+'(よし)',#$D842#$DFB7,1); Check(Length(D.Elements)=1,'Supplementary Kanji stays one event');
  TextCase('海(うみ)'+#10+'[日本](にほん)','海'+#10+'日本',2);
  TextCase('[海'+#10+'音(おと)','[海'+#10+'音',1);
  TextCase('海(う'+#10+'み)','海(う'+#10+'み)',0);
  S:=DefaultTypewriterSettings; S.Text:='[日本](にほん)の海(うみ)'+sLineBreak+'山(やま)';
  R:=S; R.Text:='日本の海'+sLineBreak+'山'; A:=TTypewriterTimeline.Create; B:=TTypewriterTimeline.Create;
  try
    A.Configure(S); B.Configure(R); Check(A.Duration=B.Duration,'Ruby does not add print time');
    Check(Length(A.Events)=Length(B.Events),'Ruby syntax adds no events');
    for I:=0 to High(A.Events) do Check((A.Events[I].Element=B.Events[I].Element) and
      (A.Events[I].EndTime=B.Events[I].EndTime),'Same body timing with ruby');
  finally A.Free; B.Free end;
  S.Ruby.Font.Name:='ＭＳ ゴシック'; S.Ruby.Font.Size:=31.5; S.Ruby.Font.Bold:=True;
  R:=DefaultTypewriterSettings; ReadTypographyJSON(TypographyJSON(S),R);
  Check((R.Font.Name=S.Font.Name) and (R.Ruby.Font.Name=S.Ruby.Font.Name) and
    (R.Ruby.Font.Size=31.5) and R.Ruby.Font.Bold,'Independent font JSON roundtrip');
  S.Font.Name:='Yu Mincho'; S.Font.Size:=90; ReadTypographyJSON(FontSettingsJSON(S.Font),R);
  Check((R.Font.Size=90) and (R.Ruby.Font.Name='Yu Mincho') and (R.Ruby.Font.Size=36),'Legacy font JSON migration');
end;

procedure TestRubyLayout;
var S: TTypewriterSettings; D: TTypewriterDocument; L: TTypewriterLayout;
  I: Integer; FirstY,MinY,MaxY,LeftX,RightX,ParentRight,ParentLeft,BodyY: Double;
  procedure Measure(Row: Integer);
  var P: TPlacedElement;
  begin
    MinY:=1E20; MaxY:=-1E20; LeftX:=1E20; RightX:=-1E20;
    for P in L.Rubies do if P.Row=Row then
    begin
      MinY:=Min(MinY,P.Y); MaxY:=Max(MaxY,P.Y+P.Glyph.Height*P.Scale);
      LeftX:=Min(LeftX,P.X); RightX:=Max(RightX,P.X+P.Glyph.Width*P.Scale);
    end;
  end;
begin
  L:=TTypewriterLayout.Create;
  try
    S:=DefaultTypewriterSettings; S.Text:='海(うみ)'; D:=ParseTypewriterText(S.Text); L.Prepare(S,D);
    Check((Length(L.Elements)=1) and (Length(L.Rubies)=2),'Ruby layout separates body and reading');
    Check(L.Rubies[0].EventIndex=0,'Ruby is visible with first parent character');
    Measure(0); Check((MaxY<L.Elements[0].Y) and (L.Bounds.Top<=MinY),'Ruby above associated Kanji and inside bounds');
    FirstY:=L.Rubies[0].Y; BodyY:=L.Elements[0].Y;
    S.Ruby.YOffset:=-24; L.Prepare(S,D);
    Check(Abs(L.Rubies[0].Y-(FirstY-24))<0.001,'Dedicated ruby Y offset');
    Check(L.Elements[0].Y=BodyY,'Ruby offset does not move first-line body');
    S.Text:='海(あいうえおかきくけこ)'; D:=ParseTypewriterText(S.Text); S.Ruby.YOffset:=0; L.Prepare(S,D);
    Check(L.Rubies[0].Scale<1,'Long ruby fits parent width'); Measure(0);
    ParentRight:=L.Elements[0].BeforePosition.X+L.Elements[0].Glyph.Advance;
    Check(RightX-LeftX<=ParentRight+2,'Fitted ruby width');
    S.Ruby.FitWidth:=False; L.Prepare(S,D); Measure(0);
    Check((L.Rubies[0].Scale=1) and (RightX-LeftX>ParentRight),'Ruby overflow option');
    Check((L.Bounds.Left<=LeftX) and (L.Bounds.Right>=RightX),'Completion includes overflowing ruby');
    S:=DefaultTypewriterSettings; S.Text:='[一文字](ひともじ)'; D:=ParseTypewriterText(S.Text);
    S.Ruby.Alignment:=raNatural; L.Prepare(S,D); Measure(0);
    ParentLeft:=L.Elements[0].X; ParentRight:=L.Elements[2].X+L.Elements[2].Glyph.Width;
    Check((LeftX>ParentLeft) and (RightX<ParentRight),'Natural ruby retains its own width');
    S.Ruby.Alignment:=raEdges; L.Prepare(S,D); Measure(0);
    Check((Abs(LeftX-ParentLeft)<1E-6) and (Abs(RightX-ParentRight)<1E-6),'Ruby hi and ji align to visible parent edges');
    Check(L.Rubies[0].Scale=1,'Short ruby stretches spacing without enlarging glyphs');
    S.Ruby.Alignment:=raParentCenters; L.Prepare(S,D);
    Check(Abs(L.Rubies[0].X+L.Rubies[0].Glyph.Width*L.Rubies[0].Scale/2-
      L.Elements[0].X-L.Elements[0].Glyph.Width/2)<1E-6,'First ruby center matches first parent center');
    Check(Abs(L.Rubies[3].X+L.Rubies[3].Glyph.Width*L.Rubies[3].Scale/2-
      L.Elements[2].X-L.Elements[2].Glyph.Width/2)<1E-6,'Last ruby center matches last parent center');
    for I:=0 to High(L.Rubies) do Check(L.Rubies[I].EventIndex=0,'Grouped ruby appears from first Kanji');
    S.Text:='海(うみ)'+sLineBreak+'山(やま)'; S.Font.LineSpacing:=0; S.Ruby.YOffset:=-40;
    D:=ParseTypewriterText(S.Text); L.Prepare(S,D); Measure(1);
    Check(MinY>=L.MainFonts.Height-0.001,'Ruby-aware line spacing avoids previous line');
    Check(L.Elements[0].CameraCenter.Y=L.Elements[0].Center.Y,'Follow focus stays on body with ruby');
    S.Ruby.Enabled:=False; L.Prepare(S,D); Check(Length(L.Rubies)=0,'Ruby OFF retains only parsed body');
  finally L.Free end;
end;

procedure TestRubyPlacementRanges;
const Cases: array[0..6] of string=('[一文字](ひともじ)','[Wi字](iiiii)',
  '[甲乙](あいうえおかきくけこ)','海(うみ)','[一文字](じ)','[　海　]( うみ )','[　](よみ)');
var S: TTypewriterSettings; L: TTypewriterLayout; D: TTypewriterDocument;
  Mode: TRubyAlignment; CaseText: string; P: TPlacedElement;
  I,Style,FitValue,FirstParent,LastParent,FirstRuby,LastRuby: Integer;
  ParentL,ParentR,MinX,MaxX,TargetL,TargetR: Double;
begin
  Check((ReadRubyAlignment(0)=raNatural) and (ReadRubyAlignment(1)=raNatural) and
    (ReadRubyAlignment(2)=raNatural) and (ReadRubyAlignment(3)=raEdges) and
    (ReadRubyAlignment(4)=raParentCenters) and (ReadRubyAlignment(99)=raNatural),'Ruby saved-value migration');
  L:=TTypewriterLayout.Create;
  try
    for Style:=0 to 1 do for CaseText in Cases do for Mode:=Low(Mode) to High(Mode) do for FitValue:=0 to 1 do
    begin
      S:=DefaultTypewriterSettings; S.Text:=CaseText; S.Ruby.Alignment:=Mode; S.Ruby.FitWidth:=FitValue=1;
      if Style=1 then
      begin S.Font.Name:='Yu Mincho'; S.Font.Italic:=True; S.Ruby.Font.Name:='Arial'; S.Ruby.Font.Italic:=True end;
      D:=ParseTypewriterText(S.Text); L.Prepare(S,D);
      FirstParent:=-1; LastParent:=-1; FirstRuby:=-1; LastRuby:=-1;
      ParentL:=1E20; ParentR:=-1E20; MinX:=1E20; MaxX:=-1E20;
      for I:=0 to High(L.Elements) do
      begin
        P:=L.Elements[I]; if (P.Glyph.Width=0) or (P.Glyph.Height=0) then Continue;
        if FirstParent<0 then FirstParent:=I; LastParent:=I;
        ParentL:=Min(ParentL,P.X); ParentR:=Max(ParentR,P.X+P.Glyph.Width);
      end;
      for I:=0 to High(L.Rubies) do
      begin
        P:=L.Rubies[I]; Check((P.Scale>0) and (P.Scale<=1) and not IsNan(P.X),'Ruby placement stays finite without glyph enlargement');
        if not S.Ruby.FitWidth then Check(P.Scale=1,'Fit OFF preserves selected font size');
        if (P.Glyph.Width=0) or (P.Glyph.Height=0) then Continue;
        if FirstRuby<0 then FirstRuby:=I; LastRuby:=I;
        MinX:=Min(MinX,P.X); MaxX:=Max(MaxX,P.X+P.Glyph.Width*P.Scale);
        Check((L.Bounds.Left<=P.X+1E-6) and (L.Bounds.Right>=P.X+P.Glyph.Width*P.Scale-1E-6),'Completion bounds include distributed ruby');
      end;
      if (FirstParent<0) or (FirstRuby<0) then Continue;
      if (Mode<>raNatural) and S.Ruby.FitWidth then
        Check((MinX>=ParentL-1E-6) and (MaxX<=ParentR+1E-6),'Fitted ruby remains inside visible parent span');
      if FirstRuby=LastRuby then
        if Mode<>raNatural then Check(Abs((MinX+MaxX-ParentL-ParentR)/2)<1E-6,'Single reading glyph is centered');
      if S.Ruby.FitWidth and (LastRuby>FirstRuby) then
      begin
        if Mode=raEdges then Check((Abs(MinX-ParentL)<1E-6) and (Abs(MaxX-ParentR)<1E-6),'Distributed ruby follows visible edges across fonts');
        if (Mode=raParentCenters) and (LastParent>FirstParent) then
        begin
          TargetL:=L.Elements[FirstParent].X+L.Elements[FirstParent].Glyph.Width/2;
          TargetR:=L.Elements[LastParent].X+L.Elements[LastParent].Glyph.Width/2;
          P:=L.Rubies[FirstRuby]; Check(Abs(P.X+P.Glyph.Width*P.Scale/2-TargetL)<1E-6,'Center mode first glyph across fonts');
          P:=L.Rubies[LastRuby]; Check(Abs(P.X+P.Glyph.Width*P.Scale/2-TargetR)<1E-6,'Center mode last glyph across fonts');
        end;
      end;
      Check(ReadRubyAlignment(RubyAlignmentValue(Mode))=Mode,'Ruby placement saved value roundtrip');
    end;
  finally L.Free end;
end;

procedure TestRubyPlacementVideo;
var S: TTypewriterSettings; Mode: TRubyAlignment;
  Frames: array[TRubyAlignment] of TTypewriterPixels; AudioReference: TSamples;
begin
  S:=DefaultTypewriterSettings; S.Text:='[一文字](ひともじ)'; S.Font.Size:=120; S.Ruby.Font.Size:=40;
  S.Follow:=False; S.PrintScale:=100; S.FinalScale:=100; S.Wear:=0; S.Misalignment:=0; S.Strike:=smNone;
  Configure(S); AudioReference:=RenderAudio(0,48000);
  for Mode:=Low(Mode) to High(Mode) do
  begin
    S.Ruby.Alignment:=Mode; Configure(S); Frames[Mode]:=Render(20);
    SavePNG(Frames[Mode],Obj.Width,Obj.Height,Format('ruby_placement_%d.png',[Ord(Mode)]));
    Check(Coverage(Render(0.099))=0,'Distributed ruby does not appear before its parent');
    Check(Coverage(Render(0.1))>0,'Distributed ruby appears with first parent');
    Check(Same(Frames[Mode],Render(20)),'Distributed ruby stable after reverse seek');
    Check(SameAudio(AudioReference,RenderAudio(0,48000)),'Ruby placement does not alter audio');
  end;
  Check(not Same(Frames[raNatural],Frames[raEdges]) and not Same(Frames[raEdges],Frames[raParentCenters]) and
    not Same(Frames[raNatural],Frames[raParentCenters]),'All three placement choices have distinct production rendering');
end;

procedure TestCenterZoomCamera;
const Scales: array[0..3] of Double=(0,10,100,2000);
  Ratios: array[0..3] of Double=(1,2,4,10);
var V,Again: TTypewriterView; C: TPointF;
  I,J,K,Back: Integer; LastScale,ExpectedStart: Double;
begin
  C:=PointF(301.5,-78.25);
  for Back:=0 to 1 do for J:=0 to High(Scales) do for K:=0 to High(Ratios) do
  begin
    V:=CenterZoomView(0,Scales[J],1.2,Ratios[K],C,Back=1);
    ExpectedStart:=Scales[J]/100*Ratios[K]; if Back=1 then ExpectedStart:=Scales[J]/100/Ratios[K];
    Check((Abs(V.Scale-ExpectedStart)<1E-9) and (V.Duration=1.2),'Centered zoom start and manual duration');
    LastScale:=V.Scale;
    for I:=0 to 120 do
    begin
      V:=CenterZoomView(I/100,Scales[J],1.2,Ratios[K],C,Back=1);
      Check(Abs(810+C.X*V.Scale+V.OffsetX-810)<1E-8,'Paragraph center never moves horizontally');
      Check(Abs(310+C.Y*V.Scale+V.OffsetY-310)<1E-8,'Paragraph center never moves vertically');
      Check(not IsNan(V.Scale) and not IsInfinite(V.Scale),'Centered zoom remains finite');
      if Back=0 then Check(V.Scale<=LastScale+1E-10,'Front zoom shrinks monotonically')
      else Check(V.Scale>=LastScale-1E-10,'Back zoom grows monotonically');
      LastScale:=V.Scale;
    end;
    Check((V.Scale=Scales[J]/100) and (V.Progress=1),'Centered zoom exact final view');
    Again:=CenterZoomView(0.37,Scales[J],1.2,Ratios[K],C,Back=1);
    CenterZoomView(0.8,Scales[J],1.2,Ratios[K],C,Back=1);
    V:=CenterZoomView(0.37,Scales[J],1.2,Ratios[K],C,Back=1);
    Check(CompareMem(@Again,@V,SizeOf(V)),'Centered zoom seek reproducibility');
  end;
  V:=CenterZoomView(0,100,0,4,C); Again:=CenterZoomView(0,100,0,10,C);
  Check((V.Duration>=0.6) and (Again.Duration>V.Duration) and (Again.Duration<=3),'Centered automatic time uses scale ratio');
  V:=CenterZoomView(0,100,0,1,C); Check(V.Duration=0,'Equal centered scales need no transition');
  V:=CenterZoomView(0,100,0,4,C); Again:=CenterZoomView(0,100,0,4,C,True);
  Check(Abs(V.Duration-Again.Duration)<1E-9,'Front and back automatic time is symmetric');
end;

procedure TestMoveCamera;
const Scales: array[0..4] of Double=(0,10,100,350,2000);
  StartsX: array[0..5] of Double=(0,-800,800,0,-16384,200.5);
  StartsY: array[0..5] of Double=(600,0,-400,0,16384,-128.25);
var V,Again,Small,Large: TTypewriterView; C: TPointF;
  I,J,K: Integer; X,Y,Distance,PreviousDistance: Double;
begin
  C:=PointF(301.5,-78.25);
  for J:=0 to High(Scales) do for K:=0 to High(StartsX) do
  begin
    V:=MoveView(0,Scales[J],1.2,StartsX[K],StartsY[K],C,1280,720);
    Check(V.Duration=1.2,'Manual movement duration'); PreviousDistance:=Hypot(StartsX[K],StartsY[K]);
    for I:=0 to 120 do
    begin
      V:=MoveView(I/100,Scales[J],1.2,StartsX[K],StartsY[K],C,1280,720);
      X:=C.X*V.Scale+V.OffsetX; Y:=C.Y*V.Scale+V.OffsetY;
      Check(V.Scale=Scales[J]/100,'Movement keeps final scale');
      if I=0 then Check((Abs(X-StartsX[K])<1E-7) and (Abs(Y-StartsY[K])<1E-7),'Start displacement is screen pixels independent of scale');
      Check(Abs(X*StartsY[K]-Y*StartsX[K])<0.005,'Movement remains on requested diagonal');
      Distance:=Hypot(X,Y); Check(Distance<=PreviousDistance+1E-7,'Movement approaches final position without reversal');
      PreviousDistance:=Distance;
    end;
    Check((Abs(X)<1E-7) and (Abs(Y)<1E-7) and (V.Progress=1),'Movement ends exactly at final anchor');
    Again:=MoveView(0.37,Scales[J],1.2,StartsX[K],StartsY[K],C,1280,720);
    MoveView(0.9,Scales[J],1.2,StartsX[K],StartsY[K],C,1280,720);
    V:=MoveView(0.37,Scales[J],1.2,StartsX[K],StartsY[K],C,1280,720);
    Check(CompareMem(@Again,@V,SizeOf(V)),'Movement reverse seek reproducibility');
  end;
  V:=MoveView(0,100,0,0,0,C,1280,720); Check(V.Duration=0,'No displacement needs no automatic movement');
  Small:=MoveView(0,100,0,10,10,C,1280,720); Large:=MoveView(0,100,0,10000,10000,C,1280,720);
  Check((Small.Duration>=0.6) and (Large.Duration>Small.Duration) and (Large.Duration<=3),'Automatic movement time uses screen distance');
  V:=MoveView(0,2000,1,800,-400,C,640,480);
  Check((Abs(C.X*V.Scale+V.OffsetX-800)<1E-7) and
    (Abs(C.Y*V.Scale+V.OffsetY+400)<1E-7),'Screen movement independent of viewport and zoom');
end;

procedure TestAdditionalCompletionVideo;
var S,Reference: TTypewriterSettings; Mode: TCompletionMode; Display: TDisplayMode;
  Timeline: TTypewriterTimeline; DoneTime,Time: Double; I: Integer; V: TTypewriterView;
  A,B,FinalFrame,BeforeFrame: TTypewriterPixels; Sound: TSamples;
begin
  for Mode:=cmFromBack to cmMove do for Display:=Low(Display) to High(Display) do
  begin
    S:=DefaultTypewriterSettings; S.Text:='[一文字](ひともじ)'+sLineBreak+'海(うみ)';
    S.Font.Size:=48; S.Ruby.Font.Size:=20; S.Display:=Display;
    S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0; S.FinalScale:=75; S.PrintScale:=700;
    S.Transition:=1; S.X:=60; S.Y:=-30; S.StartX:=-240; S.StartY:=180;
    if Display=dmMachine then begin S.R:=30; S.G:=30; S.B:=30 end;
    Timeline:=TTypewriterTimeline.Create;
    try Timeline.Configure(S); DoneTime:=Timeline.CompletionStart finally Timeline.Free end;
    Configure(S); FinalFrame:=Render(20); BeforeFrame:=Render(DoneTime-0.0001); Sound:=RenderAudio(0,48000);
    S.Completion:=Mode; Configure(S);
    Check(Same(BeforeFrame,Render(DoneTime-0.0001)),'New completion effects do not alter typing');
    Check(Same(FinalFrame,Render(20)),'New completion effects retain final position and scale');
    Check(SameAudio(Sound,RenderAudio(0,48000)),'Completion effects do not alter typing audio');
    for I:=0 to 4 do
    begin
      Time:=DoneTime+I/4;
      if Mode=cmFromBack then V:=CenterZoomView(Time-DoneTime,S.FinalScale,S.Transition,S.FlyStartRatio,PointF(0,0),True)
      else V:=MoveView(Time-DoneTime,S.FinalScale,S.Transition,S.StartX,S.StartY,PointF(0,0),Obj.Width,Obj.Height);
      Reference:=S; Reference.Completion:=cmSmooth; Reference.Follow:=False;
      Reference.FinalScale:=V.Scale*100; Reference.PrintScale:=Reference.FinalScale;
      Reference.X:=S.X+V.OffsetX; Reference.Y:=S.Y+V.OffsetY;
      Configure(Reference); B:=Render(100); Configure(S); A:=Render(Time);
      Check(Same(A,B),Format('Completion matches static screen position (mode=%d display=%d step=%d)',[Ord(Mode),Ord(Display),I]));
      SavePNG(A,Obj.Width,Obj.Height,Format('effect_%d_%d_%d.png',[Ord(Mode),Ord(Display),I]));
    end;
    Configure(S); Time:=DoneTime+0.5; A:=Render(Time);
    S.Follow:=False; S.PrintScale:=50; S.FlyDirection:=fdLeft; Configure(S);
    Check(Same(A,Render(Time)),'Typing camera and legacy direction do not affect new completion');
    if Mode=cmFromBack then begin S.StartX:=1000; S.StartY:=-900 end
    else S.FlyStartRatio:=10;
    Configure(S); Check(Same(A,Render(Time)),'Start coordinates apply only to movement and scale ratio only to zoom');
    Render(20); Check(Same(A,Render(Time)),'New completion reverse seek');
  end;
end;

procedure TestEffectMath;
var A,B,C,Input,ScratchA,ScratchB: TTypewriterPixels; P: TPIXEL_RGBA;
  I,X,Y: Integer; R: TRect; V,Again: TTypewriterView; Phase: TEffectPhase;
begin
  SetLength(A,64); SetLength(B,64);
  P.R:=255; P.G:=0; P.B:=0; P.A:=128;
  for I:=0 to 63 do A[I]:=P;
  P.R:=0; P.B:=255; for I:=0 to 63 do B[I]:=P;
  MixLayers(A,B,0.5,C);
  Check((C[0].A=128) and (C[0].R=128) and (C[0].B=128),'Crossfade uses premultiplied interpolation without double opacity');
  Input:=Copy(A); FillChar(B[0],Length(B)*4,0); CompositeLayer(B,Input);
  Check(Same(A,Input),'Transparent effect leaves original input untouched');
  for I:=0 to 63 do begin A[I].R:=255; A[I].G:=255; A[I].B:=255; A[I].A:=255 end;
  B:=Copy(A); RevealCenter(B,8,8,4,0); Check(Coverage(B)=0,'Reveal starts fully hidden');
  B:=Copy(A); RevealCenter(B,8,8,4,0.5); Check(Coverage(B)=32,'Reveal opens central half of image');
  for Y:=0 to 7 do for X:=0 to 7 do Check(B[Y*8+X].A=B[Y*8+7-X].A,'Reveal grows symmetrically');
  RevealCenter(A,8,8,4,1); Check(Coverage(A)=64,'Reveal ends fully visible');
  B:=Copy(A); ClipBelow(B,8,8,4.25);
  Check((B[3*8].A=255) and (B[4*8].A=64) and (B[5*8].A=0),'Paper mask supports fractional scanline');
  SetLength(A,81); FillChar(A[0],Length(A)*4,0);
  for I:=0 to 80 do A[I].G:=255; A[40].R:=255; A[40].B:=255; A[40].A:=255;
  B:=Copy(A); BlurLayer(B,9,9,0,ScratchA,ScratchB); Check(Same(A,B),'Zero blur is exact');
  BlurLayer(B,9,9,0.75,ScratchA,ScratchB); R:=AlphaBounds(B,9,9);
  Check((R.Width>1) and (R.Height>1),'Blur spreads alpha around glyph');
  for P in B do if P.A>0 then Check((P.R=255) and (P.G=255) and (P.B=255),'Transparent RGB cannot tint blur');
  C:=Copy(A); BlurLayer(C,9,9,0.75,ScratchA,ScratchB); Check(Same(B,C),'Blur is deterministic with reused scratch buffers');
  C:=Copy(A); BlurLayer(C,9,9,0.5,ScratchA,ScratchB); Check(not Same(B,C),'Fractional blur radius changes continuously');
  for I:=0 to 120 do
  begin
    V:=BounceView(I/100,100,1,PointF(301.5,98.25));
    Check((V.Scale>=0.82-1E-9) and (V.Scale<=1.08+1E-9),'Bounce has bounded gentle overshoot');
    Check((Abs(301.5*V.Scale+V.OffsetX)<1E-7) and (Abs(98.25*V.Scale+V.OffsetY)<1E-7),'Bounce keeps paragraph center fixed');
  end;
  V:=BounceView(0.6,100,1,PointF(0,0)); Check(Abs(V.Scale-1.08)<1E-9,'Bounce overshoots completion scale');
  V:=BounceView(1,100,1,PointF(0,0)); Check(V.Scale=1,'Bounce exact final scale');
  Again:=BounceView(0.37,100,1,PointF(20,30)); BounceView(0.9,100,1,PointF(20,30));
  V:=BounceView(0.37,100,1,PointF(20,30)); Check(CompareMem(@Again,@V,SizeOf(V)),'Bounce reverse seek');
  Phase:=EffectPhase(0.5,1,0.8); Check((Phase.Linear=0.5) and (Phase.Progress=0.5),'Effect midpoint');
  Phase:=EffectPhase(0,0,0.8); Check((Phase.Duration=0.8) and (Phase.Progress=0),'Automatic effect duration');
end;

procedure TestAdoptedEffects;
var S: TTypewriterSettings; Mode: TCompletionMode; Display: TDisplayMode;
  Timeline: TTypewriterTimeline; DoneTime,Time: Double; I,J,BodyPixels,PreviousCoverage: Integer;
  A,B,FinalFrame,BeforeFrame,FirstFrame,EmptyFrame,InputCopy: TTypewriterPixels;
  Sound: TSamples; Bounds,FinalBounds: TRect;
begin
  for Mode:=cmCut to cmFocus do for Display:=Low(Display) to High(Display) do
  begin
    S:=DefaultTypewriterSettings; S.Text:='[一文字](ひともじ)'+sLineBreak+'海(うみ)';
    S.Font.Size:=48; S.Ruby.Font.Size:=20; S.Display:=Display; S.FinalScale:=70; S.PrintScale:=350;
    S.X:=40; S.Y:=-15; S.Transition:=1; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
    if Display=dmMachine then begin S.R:=30; S.G:=30; S.B:=30 end;
    Timeline:=TTypewriterTimeline.Create;
    try Timeline.Configure(S); DoneTime:=Timeline.CompletionStart finally Timeline.Free end;
    Configure(S); FinalFrame:=Render(20); BeforeFrame:=Render(DoneTime-1E-7); Sound:=RenderAudio(0,48000);
    S.Completion:=Mode; Configure(S);
    Check(Same(BeforeFrame,Render(DoneTime-1E-7)),'Adopted effects leave typing unchanged');
    Check(Same(FinalFrame,Render(20)),'Adopted effects reach exact existing final frame');
    Check(SameAudio(Sound,RenderAudio(0,48000)),'Adopted effects preserve print sound timing');
    PreviousCoverage:=0;
    for I:=0 to 4 do
    begin
      Time:=DoneTime+I/4; A:=Render(Time);
      SavePNG(A,Obj.Width,Obj.Height,Format('adopted_%d_%d_%d.png',[Ord(Mode),Ord(Display),I]));
      if I=0 then FirstFrame:=Copy(A);
      if Mode=cmCut then Check(Same(A,FinalFrame),'Cut switches immediately even with manual duration');
      if (Mode=cmCenterReveal) then
      begin Check(Coverage(A)>=PreviousCoverage,'Center reveal visibility grows monotonically'); PreviousCoverage:=Coverage(A) end;
    end;
    case Mode of
      cmFade: Check(Same(FirstFrame,BeforeFrame),'Fade starts from frozen typing image');
      cmPaperFeed:
        if Display=dmText then Check(Coverage(FirstFrame)=0,'Paper starts below feed opening')
        else
        begin
          BodyPixels:=0;
          for J:=Obj.Height*2 div 3*Obj.Width to High(FinalFrame) do
            if (FinalFrame[J].A>0) and (FinalFrame[J].R<>FinalFrame[J].G) then
            begin Inc(BodyPixels); Check(CompareMem(@FirstFrame[J],@FinalFrame[J],4),'Paper feed keeps machine fixed') end;
          Check(BodyPixels>50,'Machine feed fixed-body region checked');
        end;
      cmCenterReveal: Check(Coverage(FirstFrame)=0,'Center opening begins hidden');
      cmFocus:
        begin
          Bounds:=AlphaBounds(FirstFrame,Obj.Width,Obj.Height); FinalBounds:=AlphaBounds(FinalFrame,Obj.Width,Obj.Height);
          Check((Bounds.Width>FinalBounds.Width) or (Bounds.Height>FinalBounds.Height),'Focus starts visibly blurred');
        end;
    end;
    Time:=DoneTime+0.35; A:=Render(Time); Render(20); Check(Same(A,Render(Time)),'Adopted effect reverse seek');
    S.StartX:=-1000; S.StartY:=900; S.FlyStartRatio:=9; Configure(S);
    Check(Same(A,Render(Time)),'Adopted effects do not inherit unrelated start coordinates or zoom');
    SetLength(HostInput,Obj.Width*Obj.Height);
    for J:=0 to High(HostInput) do
    begin HostInput[J].R:=J mod 251; HostInput[J].G:=(J div 251) mod 251; HostInput[J].B:=93; HostInput[J].A:=255 end;
    InputCopy:=Copy(HostInput); B:=Render(Time);
    Check(Same(InputCopy,HostInput),'Adopted effects never modify host input');
    for J:=0 to High(A) do
      if A[J].A=0 then Check(CompareMem(@B[J],@HostInput[J],4),'Effect does not fade blur or clip background');
    S.Transparency:=100; Configure(S); Check(Same(HostInput,Render(Time)),'Effect transparency keeps background intact');
    S.Transparency:=0; Configure(S); B:=Render(20); S.Completion:=cmCut; Configure(S);
    Check(Same(B,Render(20)),'Final composition over opaque input is exact');
    HostInput:=nil; S.Text:=''; S.Display:=dmText; S.Completion:=Mode; Configure(S); EmptyFrame:=Render(0);
    Check(Coverage(EmptyFrame)=0,'Empty text remains empty in adopted effect');
  end;
end;

procedure TestRubyVideoAndAudio;
var S,Reference: TTypewriterSettings; A,B,FinalFrame: TTypewriterPixels; AudioA,AudioB: TSamples;
  Direction: TFlyDirection; Display: TDisplayMode; Timeline: TTypewriterTimeline;
  DoneTime,SampleTime: Double; I: Integer; View: TTypewriterView;
begin
  S:=DefaultTypewriterSettings; S.Text:='[漢字](かんじ)と海(うみ)'; S.Follow:=False;
  S.PrintScale:=100; S.FinalScale:=100; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0; Configure(S);
  A:=Render(0.099); Check(Coverage(A)=0,'No ruby before first parent');
  A:=Render(0.1); SavePNG(A,Obj.Width,Obj.Height,'ruby_first_character.png');
  B:=Render(10); SavePNG(B,Obj.Width,Obj.Height,'ruby_final.png');
  S.Ruby.Enabled:=False; Configure(S); FinalFrame:=Render(10);
  Check(Coverage(B)>Coverage(FinalFrame),'Ruby is actually drawn');
  S.Text:='漢字と海'; Configure(S); Check(Same(FinalFrame,Render(10)),'Ruby OFF strips annotation syntax');
  AudioA:=RenderAudio(0,48000); S.Text:='[漢字](かんじ)と海(うみ)'; S.Ruby.Enabled:=True; Configure(S);
  AudioB:=RenderAudio(0,48000); Check(SameAudio(AudioA,AudioB),'Ruby and delimiters add no sound or time');
  S.Ruby.YOffset:=-30; Configure(S); Check(not Same(B,Render(10)),'Ruby Y offset applied in production');
  SavePNG(Render(10),Obj.Width,Obj.Height,'ruby_offset.png');
  S.Ruby.Font.Name:='ＭＳ ゴシック'; S.Ruby.Font.Size:=40; S.Ruby.Font.Bold:=True; Configure(S);
  SavePNG(Render(10),Obj.Width,Obj.Height,'ruby_font.png');
  S:=DefaultTypewriterSettings; S.Text:='[日本海](にほんかい)の[物語](ものがたり)';
  Timeline:=TTypewriterTimeline.Create;
  try Timeline.Configure(S); DoneTime:=Timeline.CompletionStart finally Timeline.Free end;
  S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
  S.FinalScale:=65; S.Transition:=1; S.X:=123; S.Y:=-46;
  for Display:=Low(Display) to High(Display) do
  begin
    S.Display:=Display; if Display=dmMachine then begin S.R:=30; S.G:=30; S.B:=30 end;
    S.Completion:=cmSmooth; Configure(S); FinalFrame:=Render(10);
    S.Completion:=cmFromFront; S.Follow:=True; S.PrintScale:=700;
    for I:=0 to 4 do
    begin
      SampleTime:=DoneTime+I/4;
      View:=CenterZoomView(SampleTime-DoneTime,S.FinalScale,S.Transition,S.FlyStartRatio,PointF(0,0));
      Reference:=S; Reference.Completion:=cmSmooth; Reference.Follow:=False;
      Reference.PrintScale:=View.Scale*100; Reference.FinalScale:=Reference.PrintScale;
      Configure(Reference); B:=Render(100); Configure(S); A:=Render(SampleTime);
      if not Same(A,B) then
      begin
        SavePNG(A,Obj.Width,Obj.Height,'center_mismatch_actual.png');
        SavePNG(B,Obj.Width,Obj.Height,'center_mismatch_expected.png');
      end;
      Check(Same(A,B),Format('Centered completion equals static centered view at every scale (display=%d step=%d)',[Ord(Display),I]));
      SavePNG(A,Obj.Width,Obj.Height,Format('center_%d_%d.png',[Ord(Display),I]));
    end;
    Configure(S); A:=Render(DoneTime+0.5);
    S.PrintScale:=75; S.Follow:=False; S.StartX:=900; S.StartY:=-700; Configure(S);
    Check(Same(A,Render(DoneTime+0.5)),'Print follow and print scale do not affect centered completion');
    for Direction:=Low(Direction) to High(Direction) do
    begin
      S.FlyDirection:=Direction; Configure(S);
      Check(Same(A,Render(DoneTime+0.5)),'Legacy direction does not move centered completion');
    end;
    Render(10); Check(Same(A,Render(DoneTime+0.5)),'Centered completion reverse seek');
    Check(Same(FinalFrame,Render(10)),'Centered completion preserves final paragraph ruby and machine');
  end;
end;

procedure TestRubyFollowVideo;
var S: TTypewriterSettings; FirstLine,SecondLine,WithoutRuby: TTypewriterPixels;
  CaseIndex,OffsetIndex,Left,Top,Right,Bottom: Integer;
  RubySizes: array[0..2] of Double; RubyOffsets: array[0..2] of Double;
  function SameBody(const A,B: TTypewriterPixels): Boolean;
  var X,Y,Index,InkPixels: Integer;
  begin
    Result:=False; InkPixels:=0;
    for Y:=Top to Bottom do for X:=Left to Right do
    begin
      Index:=Y*Obj.Width+X; if A[Index].A>0 then Inc(InkPixels);
      // 文書Yの違いによる浮動小数点の丸めは、8bitアルファ1段階まで許容する。
      if (Abs(Integer(A[Index].A)-Integer(B[Index].A))>1) or
        ((A[Index].A>0) and (B[Index].A>0) and
         ((A[Index].R<>B[Index].R) or (A[Index].G<>B[Index].G) or (A[Index].B<>B[Index].B))) then
      begin
        Writeln('Body mismatch at ',X,',',Y,': alpha ',A[Y*Obj.Width+X].A,' / ',B[Y*Obj.Width+X].A);
        SavePNG(A,Obj.Width,Obj.Height,'ruby_follow_mismatch_first.png');
        SavePNG(B,Obj.Width,Obj.Height,'ruby_follow_mismatch_second.png');
        Exit;
      end;
    end;
    Result:=InkPixels>100;
  end;
begin
  S:=DefaultTypewriterSettings;
  S.Text:='タイプライター'+sLineBreak+'[表示](ひょうじ)プラグイン';
  S.PrintScale:=278; S.FinalScale:=39; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
  RubySizes[0]:=26; RubySizes[1]:=14; RubySizes[2]:=64;
  RubyOffsets[0]:=0; RubyOffsets[1]:=-40; RubyOffsets[2]:=24;
  Left:=Floor(Obj.Width/2-S.Font.Size*S.PrintScale/100*0.4);
  Right:=Ceil(Obj.Width/2+S.Font.Size*S.PrintScale/100*0.4);
  Top:=Floor(Obj.Height/2-S.Font.Size*S.PrintScale/100*0.6);
  Bottom:=Ceil(Obj.Height/2+S.Font.Size*S.PrintScale/100*0.9);
  for CaseIndex:=0 to High(RubySizes) do for OffsetIndex:=0 to High(RubyOffsets) do
  begin
    S.Ruby.Font.Size:=RubySizes[CaseIndex]; S.Ruby.YOffset:=RubyOffsets[OffsetIndex];
    S.Ruby.Enabled:=True; Configure(S);
    FirstLine:=Render(0.4); SecondLine:=Render(1.6);
    if (CaseIndex=0) and (OffsetIndex=0) then
    begin
      SavePNG(FirstLine,Obj.Width,Obj.Height,'ruby_follow_line1.png');
      SavePNG(SecondLine,Obj.Width,Obj.Height,'ruby_follow_line2.png');
    end;
    // 両行の「ラ」の字面を比較。周囲の文字と上の行は比較範囲に含めない。
    Check(SameBody(FirstLine,SecondLine),Format('Body stays at same screen position across ruby/non-ruby rows (size=%g offset=%g)',
      [S.Ruby.Font.Size,S.Ruby.YOffset]));
    S.Ruby.Enabled:=False; Configure(S); WithoutRuby:=Render(1.6);
    Check(SameBody(SecondLine,WithoutRuby),'Ruby visibility does not move the followed body');
    S.Ruby.Enabled:=True; Configure(S); Render(20);
    Check(Same(SecondLine,Render(1.6)),'Ruby follow reverse seek is deterministic');
    Check(Same(Render(1.2-1E-7),Render(1.2)),'Ruby row newline endpoint is continuous');
  end;
end;

procedure TestNewlineModes;
var S,Reference: TTypewriterSettings; Display: TDisplayMode; FollowValue,I: Integer;
  Times: array[0..7] of Double; Expected,Actual,FirstFrame: TTypewriterPixels;
begin
  S:=DefaultTypewriterSettings; S.Text:='A'+sLineBreak+'BC';
  S.PrintScale:=100; S.FinalScale:=100; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
  S.NewlineMode:=nmNone; S.NewlineInterval:=30;
  Times[0]:=0.0999; Times[1]:=0.1; Times[2]:=0.15; Times[3]:=0.1999;
  Times[4]:=0.2; Times[5]:=0.2999; Times[6]:=0.3; Times[7]:=20;
  for Display:=Low(Display) to High(Display) do for FollowValue:=0 to 1 do
  begin
    S.Display:=Display; S.Follow:=FollowValue=1;
    Reference:=S; Reference.NewlineMode:=nmPaperFeed; Reference.NewlineInterval:=0;
    for I:=0 to High(Times) do
    begin
      Configure(Reference); Expected:=Render(Times[I]); Configure(S); Actual:=Render(Times[I]);
      Check(Same(Expected,Actual),Format('None mode immediately skips the return animation (display=%d follow=%d step=%d)',
        [Ord(Display),FollowValue,I]));
      Check(Tracks[6]^.Value=30,'None mode retains the saved newline speed');
    end;
    FirstFrame:=Render(0.1);
    Check(Same(FirstFrame,Render(0.1999)),'No carriage animation during the next character interval');
    Actual:=Render(0.2); Render(20);
    Check(Same(Actual,Render(0.2)),'None newline reverse seek');
    if FollowValue=1 then
    begin
      SavePNG(FirstFrame,Obj.Width,Obj.Height,Format('newline_none_%d_return.png',[Ord(Display)]));
      SavePNG(Actual,Obj.Width,Obj.Height,Format('newline_none_%d_next.png',[Ord(Display)]));
    end;
  end;
  S.NewlineMode:=nmPaperFeed; S.NewlineInterval:=0.5; Configure(S);
  Check(not Same(Actual,Render(0.2)),'Paper feed retains its configured return animation');
  NewlineItem^.Value:=999; Expected:=Render(0.2); Configure(S);
  Check(Same(Expected,Render(0.2)),'Unknown newline modes fall back to paper feed');
end;

procedure TestNewlineAudio;
var S,Reference: TTypewriterSettings; Expected,ExpectedRight,Actual,ActualRight,Part,Joined: TSamples;
  Rates: array[0..2] of Integer; Rate,Offset,Count,I: Integer;
begin
  S:=DefaultTypewriterSettings; S.NewlineMode:=nmNone; S.Volume:=100;
  S.Text:=sLineBreak+'A'+sLineBreak+sLineBreak+'B'+#13#10+'C'+sLineBreak+'D'+sLineBreak;
  Reference:=S; Reference.Text:='ABCD';
  Rates[0]:=44100; Rates[1]:=48000; Rates[2]:=96000;
  for Rate in Rates do
  begin
    Configure(Reference); Expected:=RenderAudio(0,Rate,Rate); ExpectedRight:=Copy(CapturedAudio[1]);
    Configure(S); Actual:=RenderAudio(0,Rate,Rate); ActualRight:=Copy(CapturedAudio[1]);
    Check(SameAudio(Expected,Actual) and SameAudio(ExpectedRight,ActualRight),
      'None newline mode keeps both keystroke channels and suppresses every return sound');
    SaveWav(Actual,Rate,Format('newline_none_keys_%d.wav',[Rate]));
    SetLength(Joined,Rate); Offset:=0;
    while Offset<Rate do
    begin
      Count:=Min(997,Rate-Offset); Part:=RenderAudio(Offset,Count,Rate);
      Move(Part[0],Joined[Offset],Count*SizeOf(Single)); Inc(Offset,Count);
    end;
    Check(SameAudio(Actual,Joined),'None newline audio is partition independent');
    Part:=RenderAudio(Rate div 4,997,Rate); RenderAudio(0,100,Rate);
    Check(SameAudio(Part,RenderAudio(Rate div 4,997,Rate)),'None newline audio reverse seek');
    S.NewlineMode:=nmPaperFeed; S.NewlineInterval:=0; Configure(S);
    Check(not SameAudio(Expected,RenderAudio(0,Rate,Rate)),'Paper feed still plays its return sounds at zero delay');
    S.NewlineMode:=nmNone; Configure(S);
    Check(SameAudio(Expected,RenderAudio(0,Rate,Rate)),'Switching back to none suppresses return sounds immediately');
  end;
  S.Text:=sLineBreak+sLineBreak; Configure(S); Actual:=RenderAudio(0,48000);
  ActualRight:=Copy(CapturedAudio[1]);
  for I:=0 to High(Actual) do Check((Actual[I]=0) and (ActualRight[I]=0),'Only newlines are silent in none mode');
end;

procedure TestZeroDelayNewlineVideo;
var S,Reference: TTypewriterSettings; Expected,Actual,NextLine: TTypewriterPixels;
  Mode: TNewlineMode;
begin
  SizeFrame(320,256);
  try
    S:=DefaultTypewriterSettings; S.Text:='タイプライター'+sLineBreak+'表示プラグイン';
    S.PrintScale:=278; S.FinalScale:=39; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
    for Mode:=Low(Mode) to High(Mode) do
    begin
      S.NewlineMode:=Mode; S.NewlineInterval:=0;
      if Mode=nmNone then S.NewlineInterval:=30;
      Reference:=S; Reference.Text:='タイプライターX'; Configure(Reference); Expected:=Render(0.7);
      Configure(S); Actual:=Render(0.7);
      SavePNG(Actual,Obj.Width,Obj.Height,Format('newline_last_dash_%d.png',[Ord(Mode)]));
      SavePNG(Expected,Obj.Width,Obj.Height,Format('newline_last_dash_expected_%d.png',[Ord(Mode)]));
      Check(Same(Expected,Actual),'Last dash before a zero-delay newline remains visible at its print time');
      Check(Same(Expected,Render(0.7999)),'Hold the last printed character until the next row prints');
      NextLine:=Render(0.8); Check(not Same(Actual,NextLine),'Next row appears on schedule without extra delay');
      SavePNG(NextLine,Obj.Width,Obj.Height,Format('newline_first_next_%d.png',[Ord(Mode)]));
      Render(20); Check(Same(Actual,Render(0.7)),'Last dash visibility is independent of reverse seek');
      S.Text:='タイプライター'+sLineBreak+sLineBreak+'表示プラグイン'; Configure(S);
      Check(Same(Expected,Render(0.7)),'Consecutive instant newlines retain the last printed character');
      S.Text:='タイプライター'+sLineBreak+'表示プラグイン';
    end;
  finally SizeFrame(1280,720) end;
end;

procedure TestVideo;
var S: TTypewriterSettings; A,B,C,D: TTypewriterPixels; P: TPIXEL_RGBA; I: Integer;
  W: TStopwatch; BeforeInput: TTypewriterPixels; X,Y: Integer;
begin
  S:=DefaultTypewriterSettings; S.Text:='日A'+sLineBreak+'本！'; S.Follow:=False;
  S.PrintScale:=100; S.FinalScale:=100; S.Strike:=smNone; S.Wear:=0; S.Misalignment:=0;
  Configure(S); A:=Render(0.099); Check(Coverage(A)=0,'No unprinted letters');
  A:=Render(0.1); B:=Render(0.199); Check(Same(A,B) and (Coverage(A)>0),'First character stable');
  C:=Render(0.2); Check(Coverage(C)>Coverage(A),'Second appears');
  D:=Render(0.799); Check(Same(C,D),'Newline delay in production');
  A:=Render(0.8); Check(Coverage(A)>Coverage(C),'Third appears');
  B:=Render(0.9); C:=Render(1000); Check(Same(B,C),'Full text held');
  A:=Render(0.1); D:=Render(0.1); Check(Same(A,D),'Reverse seek repeat');
  SavePNG(B,Obj.Width,Obj.Height,'text_final.png');
  S.X:=17; S.Y:=-11; Configure(S); D:=Render(20);
  for Y:=11 to Obj.Height-1 do for X:=0 to Obj.Width-18 do
    if B[Y*Obj.Width+X].A>0 then
      Check(CompareMem(@B[Y*Obj.Width+X],@D[(Y-11)*Obj.Width+X+17],4),'Final XY position');
  S.X:=0; S.Y:=0; S.Transparency:=50; Configure(S); D:=Render(20);
  for I:=0 to High(B) do Check(Abs(D[I].A-Round(B[I].A*0.5))<=1,'Linear transparency');
  S.Transparency:=0; Configure(S);
  S.PrintInterval:=0.101; Configure(S);
  Check(Coverage(Render(0.1))=0,'Fine interval is not rounded to 0.1');
  A:=Render(0.101); Check(Coverage(A)>0,'0.101 second production print');
  Check(Same(A,Render(0.2019)),'0.101 second production spacing');
  Check(Coverage(Render(0.202))>Coverage(A),'0.202 second second print');
  S.PrintInterval:=0.1; Configure(S);
  Obj.TimeTotal:=0.3; D:=Render(0.8); Obj.TimeTotal:=500; A:=Render(0.8);
  Check(Same(A,D),'Object length does not retime');
  S.PrintInterval:=0.3; Configure(S); Check(Same(Render(1000),B),'Speed independent final layout');
  S.Wear:=60; S.Misalignment:=55; Configure(S); A:=Render(0.3); Render(20); D:=Render(0.3);
  Check(Same(A,D),'Deterministic ink and alignment'); Check(not Same(Render(20),B),'Visible ink variation');
  SavePNG(Render(20),Obj.Width,Obj.Height,'texture.png');
  S.Sound:=False; Configure(S); C:=Render(0.3); S.Sound:=True; S.Volume:=0.01; Configure(S);
  Check(Same(C,Render(0.3)),'Sound/volume cannot change video');
  S.R:=240; S.G:=10; S.B:=5; Configure(S); A:=Render(20);
  for P in A do if P.A>0 then begin Check((P.R=240) and (P.G=10) and (P.B=5),'RGBA color'); Break end;
  S.Text:=''; Configure(S); Check(Coverage(Render(10))=0,'Empty text');
  S.Text:='あいう'+sLineBreak+'漢字・記号！'; S.Font.Bold:=True; S.Font.Italic:=True;
  S.Font.Size:=48; S.Font.LetterSpacing:=7.5; S.Font.LineSpacing:=30; Configure(S);
  A:=Render(20); Check(Coverage(A)>1000,'Japanese font settings'); SavePNG(A,Obj.Width,Obj.Height,'font_styles.png');
  S.Transparency:=100; Configure(S); Check(Coverage(Render(20))=0,'Transparent output');
  SetLength(HostInput,Obj.Width*Obj.Height); for I:=0 to High(HostInput) do
  begin HostInput[I].R:=14; HostInput[I].G:=45; HostInput[I].B:=88; HostInput[I].A:=190 end;
  BeforeInput:=Copy(HostInput); Check(Same(Render(20),HostInput),'100% transparency preserves input');
  S.Transparency:=50; Configure(S); A:=Render(20); Check(not Same(A,HostInput),'Source-over compositing');
  Check(Same(BeforeInput,HostInput),'Host input never modified'); HostInput:=nil;
  S:=DefaultTypewriterSettings; S.Text:='時を刻む。'+sLineBreak+'TYPEWRITER';
  S.PrintScale:=170; S.FinalScale:=85; S.Transition:=0.8; S.Strike:=smSimple; Configure(S);
  SavePNG(Render(0.33),Obj.Width,Obj.Height,'text_simple.png');
  A:=Render(2.6); B:=Render(3.0); C:=Render(4.0); Check(not Same(A,B) and not Same(B,C),'Smooth zoom transition after hold');
  SavePNG(B,Obj.Width,Obj.Height,'text_transition.png');
  D:=Render(8); Check(Same(C,D),'Transition holds final');
  S.Display:=dmMachine; S.PrintScale:=65; S.FinalScale:=65; S.Transition:=0;
  S.R:=32; S.G:=30; S.B:=28; Configure(S);
  A:=Render(0.33); Check(Coverage(A)>20000,'Full typewriter body'); SavePNG(A,Obj.Width,Obj.Height,'machine_typing.png');
  SavePNG(Render(0.75),Obj.Width,Obj.Height,'machine_return.png');
  SavePNG(Render(9),Obj.Width,Obj.Height,'machine_final.png');
  S.Display:=dmText; S.PrintScale:=200; S.FinalScale:=100; S.R:=255; S.G:=255; S.B:=255;
  S.Strike:=smNone; Configure(S); A:=Render(0.31);
  S.Strike:=smSimple; Configure(S); B:=Render(0.31); Check(not Same(A,B),'Simple impact');
  StrikeItem^.Value:=2; Check(Same(B,Render(0.31)),'Legacy mechanical value falls back to simple');
  S.Follow:=False; Configure(S); Check(not Same(B,Render(0.31)),'Follow switch');
  A:=Render(10); S.Follow:=True; Configure(S); Check(Same(A,Render(10)),'Final location independent of follow');
  S.FinalScale:=0; Configure(S); Check(Coverage(Render(10))=0,'Zero final scale');
  S:=DefaultTypewriterSettings; S.Text:=StringOfChar('あ',2000); S.PrintScale:=100; S.FinalScale:=100;
  S.Follow:=False; Configure(S); W:=TStopwatch.StartNew; A:=Render(1000); W.Stop;
  Writeln('Long text cold render ms: ',W.ElapsedMilliseconds); W:=TStopwatch.StartNew;
  for I:=0 to 9 do Render(2000); W.Stop; Writeln('Long text warm ms/frame: ',W.ElapsedMilliseconds/10:0:2);
  S.Text:=#$D842#$DFB7+'か'+#$3099+' カタカナ 漢字'+#13#10+'ABC 123 !?';
  Configure(S); SavePNG(Render(20),Obj.Width,Obj.Height,'unicode.png');
end;

procedure TestConcurrent;
var S: TTypewriterSettings; ExpectedVideo: TTypewriterPixels; ExpectedAudio: TSamples;
  VT,AT: TThread; VideoError,AudioError: string;
begin
  S:=DefaultTypewriterSettings; S.Text:='同期 / 日本語'+sLineBreak+'Typewriter'; Configure(S);
  ExpectedVideo:=Render(0.35); ExpectedAudio:=RenderAudio(0,48000);
  VT:=TThread.CreateAnonymousThread(procedure
    var I: Integer;
    begin
      try for I:=0 to 255 do if Table^.Func_Proc_Video(@Video)<>1 then
        raise Exception.Create('Concurrent video returned failure')
      except on E: Exception do VideoError:=E.Message end;
    end);
  AT:=TThread.CreateAnonymousThread(procedure
    var I: Integer;
    begin
      try for I:=0 to 255 do if Table^.Func_Proc_Audio(@Audio)<>1 then
        raise Exception.Create('Concurrent audio returned failure')
      except on E: Exception do AudioError:=E.Message end;
    end);
  VT.FreeOnTerminate:=False; AT.FreeOnTerminate:=False;
  try VT.Start; AT.Start; VT.WaitFor; AT.WaitFor finally VT.Free; AT.Free end;
  Check((VideoError='') and (AudioError=''),'Concurrent callbacks: '+VideoError+' '+AudioError);
  Check(Same(ExpectedVideo,Captured),'Concurrent video stable');
  Check(SameAudio(ExpectedAudio,CapturedAudio[0]),'Concurrent audio stable');
end;

procedure TestMP3Sources(PluginModule: HMODULE);
const ResourceNames: array[0..1] of string = ('TYPEWRITER_KEY_MP3','TYPEWRITER_RETURN_MP3');
  FileNames: array[0..1] of string = ('typewriter_key.mp3','typewriter_return.mp3');
var I,J: Integer; R: TResourceStream; M: TMemoryStream; A,B: TDecodedAudio;
  Bytes: TBytes; Folder: string; Failed: Boolean; Bank: TTypewriterSoundBank; Clip: TSoundClip;
  Info: TStringList;
begin
  Folder:=TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)),'..\..\Sounds'));
  for I:=0 to 1 do
  begin
    Bytes:=TFile.ReadAllBytes(TPath.Combine(Folder,FileNames[I]));
    R:=TResourceStream.Create(PluginModule,ResourceNames[I],RT_RCDATA);
    try
      Check((R.Size=Length(Bytes)) and CompareMem(R.Memory,@Bytes[0],Length(Bytes)),'Original MP3 bytes embedded unchanged');
      A:=DecodeMP3Stream(R); B:=DecodeMP3(TPath.Combine(Folder,FileNames[I]));
      Check((A.SampleRate=B.SampleRate) and (A.Channels=B.Channels) and (A.FrameCount=B.FrameCount),'MP3 file/resource metadata');
      Check((Length(A.PCM)=Length(B.PCM)) and CompareMem(@A.PCM[0],@B.PCM[0],Length(A.PCM)),'MP3 stream/file PCM equality');
      Check((R.Size=Length(Bytes)) and (A.FrameCount>0) and A.GaplessApplied,'Borrowed resource stream and gapless decode');
    finally R.Free end;
  end;
  for I:=0 to 2 do
  begin
    M:=TMemoryStream.Create;
    try
      if I=1 then M.WriteBuffer(Bytes[0],32);
      if I=2 then begin SetLength(Bytes,128); FillChar(Bytes[0],128,$42); M.WriteBuffer(Bytes[0],128) end;
      Failed:=False;
      try DecodeMP3Stream(M)
      except on E:EExternalException do raise; on E:EMP3DecodeError do Failed:=True end;
      Check(Failed,'Malformed MP3 is rejected'); Check(M.Size>=0,'Decoder did not free caller stream');
    finally M.Free end;
  end;
  Bank:=SharedTypewriterSoundBank; Info:=TStringList.Create;
  try
    for I:=0 to 2 do
    begin
      if I<2 then Clip:=Bank.Key(I) else Clip:=Bank.ReturnSound;
      Info.Add(Format('clip%d: rate=%d channels=%d sourceStart=%.6f duration=%.3f',
        [I,Clip.SampleRate,Clip.Channels,Clip.SourceStartFrame/Clip.SampleRate,Clip.Duration]));
      if I<2 then Check(Abs(Clip.Duration-0.1)<1E-7,'One isolated key duration')
      else Check(Abs(Clip.Duration-0.5)<1E-7,'One return action duration');
      for J:=0 to Clip.Channels-1 do Check((Clip.Samples[J][0]=0) and
        (Clip.Samples[J][Clip.FrameCount-1]=0),'Short fades avoid cut clicks');
    end;
    Check(Bank.Key(0).SourceStartFrame<Bank.Key(1).SourceStartFrame,'Two source keystrokes extracted');
    Info.SaveToFile(TPath.Combine(OutputDirectory,'sound_clips.txt'),TEncoding.UTF8);
  finally Info.Free end;
end;

procedure TestAudio;
var S: TTypewriterSettings; Full,Half,Zero,Part,Joined,A,B: TSamples; I,N,Rate,Offset,Chunk: Integer;
  Rates: array[0..2] of Integer; Maximum: Double;
begin
  S:=DefaultTypewriterSettings; S.Text:='A日本字'; S.Volume:=100; S.Strike:=smNone; Configure(S);
  Full:=RenderAudio(0,48000); Check(not SameAudio(Full,CapturedAudio[1]),'Source stereo preserved'); Maximum:=0;
  for I:=0 to 4799 do Check(Full[I]=0,'No sound before print');
  for I:=4800 to 5000 do Maximum:=Max(Maximum,Abs(Full[I])); Check(Maximum>0.1,'Onset at print');
  A:=Copy(Full,4800,4000); B:=Copy(Full,9600,4000); Check(not SameAudio(A,B),'Two distinct embedded clicks');
  for I:=24000 to 38399 do Check(Full[I]=0,'No repeated full-file playback');
  SaveWav(Full,48000,'keystrokes_100.wav');
  S.Volume:=50; Configure(S); Half:=RenderAudio(0,48000);
  for I:=0 to High(Full) do Check(Abs(Half[I]-Full[I]*0.5)<1E-7,'50% linear volume');
  S.Volume:=0.01; Configure(S); A:=RenderAudio(0,48000);
  for I:=0 to High(Full) do Check(Abs(A[I]-Full[I]*0.0001)<1E-7,'0.01 volume precision');
  S.Volume:=0; Configure(S); Zero:=RenderAudio(0,48000);
  for I:=0 to High(Zero) do Check(Zero[I]=0,'Zero volume');
  S.Sound:=False; S.Volume:=100; Configure(S); Check(SameAudio(Zero,RenderAudio(0,48000)),'Sound switch');
  S.Sound:=True; S.Strike:=smSimple; Configure(S); Check(SameAudio(Full,RenderAudio(0,48000)),'Visual strike independent of audio');
  Rates[0]:=44100; Rates[1]:=48000; Rates[2]:=96000;
  S.Text:='A日'+sLineBreak+'B本'; Configure(S);
  for Rate in Rates do
  begin
    N:=Rate; Full:=RenderAudio(0,N,Rate); SetLength(Joined,N); Offset:=0;
    while Offset<N do
    begin
      Chunk:=Min(997,N-Offset); Part:=RenderAudio(Offset,Chunk,Rate);
      Move(Part[0],Joined[Offset],Chunk*4); Inc(Offset,Chunk);
    end;
    Check(SameAudio(Full,Joined),'Arbitrary audio partition at '+IntToStr(Rate));
    Part:=RenderAudio(Rate div 2,997,Rate); RenderAudio(0,100,Rate);
    Check(SameAudio(Part,RenderAudio(Rate div 2,997,Rate)),'Audio reverse seek repeat');
  end;
  HostAudio[0]:=0.125; HostAudio[1]:=-0.25; S.Sound:=False; Configure(S);
  A:=RenderAudio(0,100); for I:=0 to 99 do Check((A[I]=0.125) and (CapturedAudio[1][I]=-0.25),'Input audio preserved');
  S.Sound:=True; Configure(S); Full:=RenderAudio(0,48000); HostAudio[0]:=0; HostAudio[1]:=0;
  A:=RenderAudio(0,48000); for I:=0 to High(A) do Check(Abs((Full[I]-0.125)-A[I])<1E-7,'Adds to input');
  S.Text:='   '+'　'+#9; Configure(S); Zero:=RenderAudio(0,48000);
  for I:=0 to High(Zero) do Check(Zero[I]=0,'Whitespace does not strike');
end;

procedure TestSourceAudio;
var S: TTypewriterSettings; Clip: TSoundClip; Bank: TTypewriterSoundBank;
  Full,Right,KeyClip,ReturnClip,Chunk,Joined: TSamples; I,J,Rate,Offset,N: Integer;
begin
  Bank:=SharedTypewriterSoundBank; S:=DefaultTypewriterSettings; S.Volume:=100;
  S.Text:='A'; Configure(S); Rate:=Bank.Key(0).SampleRate; Clip:=Bank.Key(0);
  Full:=RenderAudio(0,Rate,Rate); Right:=Copy(CapturedAudio[1]); N:=Round(0.1*Rate);
  for I:=0 to Clip.FrameCount-1 do
  begin
    Check(Full[N+I]=Clip.Samples[0][I],'Production key matches decoded source PCM');
    Check(Right[N+I]=Clip.Samples[Clip.Channels-1][I],'Production right channel matches source');
  end;
  KeyClip:=Copy(Full,N,Clip.FrameCount); SaveWav(KeyClip,Rate,'key_01.wav');
  S.Text:='AB'; Configure(S); Full:=RenderAudio(0,Rate,Rate); Clip:=Bank.Key(1); N:=Round(0.2*Rate);
  for I:=0 to Clip.FrameCount-1 do Check(Full[N+I]=Clip.Samples[0][I],'Second source keystroke');
  SaveWav(Copy(Full,N,Clip.FrameCount),Rate,'key_02.wav');
  S.Text:=sLineBreak; Configure(S); Clip:=Bank.ReturnSound; ReturnClip:=RenderAudio(0,Clip.FrameCount,Rate);
  for I:=0 to Clip.FrameCount-1 do Check(ReturnClip[I]=Clip.Samples[0][I],'Return sound starts at newline start');
  SaveWav(ReturnClip,Rate,'carriage_return.wav');
  S.Text:='A'+sLineBreak+'B'; Configure(S); Full:=RenderAudio(0,Rate,Rate); SetLength(Joined,Rate);
  Offset:=0;
  while Offset<Rate do
  begin
    N:=Min(331,Rate-Offset); Chunk:=RenderAudio(Offset,N,Rate);
    Move(Chunk[0],Joined[Offset],N*4); Inc(Offset,N);
  end;
  Check(SameAudio(Full,Joined),'Key/return overlap is partition independent');
  for I:=0 to Round(0.1*Rate)-1 do Check(Full[I]=0,'No return before newline');
  N:=Round(0.1*Rate);
  for I:=0 to Clip.FrameCount-1 do
  begin
    J:=N+I;
    if I<Length(KeyClip) then Check(Abs(Full[J]-KeyClip[I]-ReturnClip[I])<1E-7,'Key and return mix at shared time')
    else Check(Full[J]=ReturnClip[I],'Return continues during line feed');
  end;
  S.Volume:=50; Configure(S); Chunk:=RenderAudio(0,Rate,Rate);
  for I:=0 to High(Full) do Check(Abs(Chunk[I]-Full[I]*0.5)<1E-7,'Return and keys share linear volume');
end;

function FindChildByText(Parent: HWND; const Text: string): HWND;
var W: HWND; Buffer: array[0..511] of Char;
begin
  Result:=0; W:=GetWindow(Parent,GW_CHILD);
  while W<>0 do
  begin
    GetWindowText(W,Buffer,Length(Buffer)); if string(Buffer)=Text then Exit(W);
    Result:=FindChildByText(W,Text); if Result<>0 then Exit;
    W:=GetWindow(W,GW_HWNDNEXT);
  end;
end;

function GetFontValue(Obj: OBJECT_HANDLE; Effect,Item: PWideChar): PAnsiChar; cdecl;
begin Result:=PAnsiChar(UIValue) end;

function SetFontValue(Obj: OBJECT_HANDLE; Effect,Item: PWideChar; Value: PAnsiChar): Boolean; cdecl;
begin
  Inc(UISetCount); Check(string(Item)='フォント設定データ','Only font data updated');
  Check(string(Effect)='タイプライター演出:2','Correct target effect'); UIValue:=UTF8String(Value); Result:=True;
end;

procedure UITick(Wnd: HWND; Msg: UINT; ID: UINT_PTR; Time: DWORD); stdcall;
var Dialog,OK,Control: HWND; R: TRect; Bitmap: TBitmap; PNG: TPngImage;
  function FontControl(Base,Offset: Integer): HWND;
  var Group,W: HWND; Name: array[0..127] of Char;
  begin
    if Base=1000 then Group:=FindChildByText(Dialog,'メインのフォント')
    else Group:=FindChildByText(Dialog,'ルビのフォント');
    Result:=GetDlgItem(Group,Base+Offset);
    if Offset=1 then
    begin
      Result:=0;
      W:=GetWindow(Group,GW_CHILD);
      while W<>0 do
      begin
        GetClassName(W,Name,Length(Name));
        if string(Name)='TDarkComboBox' then begin Result:=W; Break end;
        W:=GetWindow(W,GW_HWNDNEXT);
      end;
    end;
    Check(Result<>0,'Font control ID');
  end;
  procedure SetFontText(Base,Offset: Integer; const Value: string);
  var I,Delta: Integer; Buffer: array[0..127] of Char;
  begin
    Control:=FontControl(Base,Offset);
    if Offset=1 then
    begin
      I:=SendMessage(Control,CB_FINDSTRINGEXACT,WPARAM(-1),LPARAM(PChar(Value)));
      Check(I>=0,'Test font installed'); SendMessage(Control,CB_SETCURSEL,I,0);
      SendMessage(GetParent(Control),WM_COMMAND,WPARAM(GetDlgCtrlID(Control) or (CBN_SELCHANGE shl 16)),LPARAM(Control));
    end
    else
    begin
      GetWindowText(Control,Buffer,Length(Buffer));
      Delta:=Round(StrToFloat(Value)*10)-Round(StrToFloat(string(Buffer))*10);
      for I:=1 to Abs(Delta) div 10 do
        if Delta>0 then SendMessage(Control,WM_KEYDOWN,VK_PRIOR,0) else SendMessage(Control,WM_KEYDOWN,VK_NEXT,0);
      for I:=1 to Abs(Delta) mod 10 do
        if Delta>0 then SendMessage(Control,WM_KEYDOWN,VK_RIGHT,0) else SendMessage(Control,WM_KEYDOWN,VK_LEFT,0);
    end;
  end;
begin
  Dialog:=0;
  try
    Inc(UITicks); Dialog:=FindWindow('TFontForm',nil);
    if Dialog=0 then
    begin if UITicks>100 then raise Exception.Create('Font dialog timeout'); Exit end;
    if UICancel then begin PostMessage(Dialog,WM_CLOSE,0,0); Exit end;
    if UINoChange then begin OK:=FindChildByText(Dialog,'OK'); SendMessage(OK,BM_CLICK,0,0); Exit end;
    if UIStage=0 then
    begin
      SendMessage(FontControl(1000,5),BM_CLICK,0,0); SendMessage(FontControl(1000,6),BM_CLICK,0,0);
      SetFontText(1000,1,'ＭＳ ゴシック'); SetFontText(1000,2,'80');
      SetFontText(1000,3,'6'); SetFontText(1000,4,'26');
      SetFontText(2000,1,'游明朝'); SetFontText(2000,2,'32'); SetFontText(2000,3,'1.5');
      SendMessage(FontControl(2000,5),BM_CLICK,0,0); Inc(UIStage);
    end
    else if UIStage=1 then
    begin
      GetWindowRect(Dialog,R); Bitmap:=TBitmap.Create; PNG:=TPngImage.Create;
      try
        Bitmap.SetSize(R.Width,R.Height); Check(PrintWindow(Dialog,Bitmap.Canvas.Handle,0),'Capture font UI');
        PNG.Assign(Bitmap); PNG.SaveToFile(TPath.Combine(OutputDirectory,'font_settings.png'));
      finally PNG.Free; Bitmap.Free end;
      Inc(UIStage);
    end
    else
    begin OK:=FindChildByText(Dialog,'OK'); Check(OK<>0,'OK button'); SendMessage(OK,BM_CLICK,0,0) end;
  except on E: Exception do begin UIError:=E.Message; if Dialog<>0 then PostMessage(Dialog,WM_CLOSE,0,0) end end;
end;

procedure TestFontUI;
var Edit: TEDIT_SECTION; S: TTypewriterSettings; F: TFontSettings; Initial: UTF8String;
begin
  S:=DefaultTypewriterSettings; Configure(S); UIValue:=UTF8String(TypographyJSON(S));
  FillChar(Edit,SizeOf(Edit),0); Edit.GetObjectItemValue:=GetFontValue; Edit.SetObjectItemValue:=SetFontValue;
  UIStage:=0; UITicks:=0; UICancel:=False; UINoChange:=False; UIError:=''; UISetCount:=0;
  UITimer:=SetTimer(0,0,40,@UITick);
  try FontButton^.Callback2(@Edit,Pointer(1),'タイプライター演出:2','フォント設定') finally KillTimer(0,UITimer) end;
  Check(UIError='',UIError); Check(UISetCount=1,'Apply one font field');
  ReadTypographyJSON(string(UIValue),S); F:=S.Font;
  Check(F.Bold and F.Italic and (F.Name='ＭＳ ゴシック') and (F.Size=80) and
    (F.LetterSpacing=6) and (F.LineSpacing=26),'Font UI changed all six controls');
  Check((S.Ruby.Font.Name='游明朝') and (S.Ruby.Font.Size=32) and (S.Ruby.Font.LetterSpacing=1.5) and
    S.Ruby.Font.Bold and not S.Ruby.Font.Italic,'Ruby font edited independently');
  Initial:=UIValue; UICancel:=True; UITicks:=0;
  UITimer:=SetTimer(0,0,40,@UITick);
  try FontButton^.Callback2(@Edit,Pointer(1),'タイプライター演出:2','フォント設定') finally KillTimer(0,UITimer) end;
  Check((UIValue=Initial) and (UISetCount=1),'Cancel does not write');
  UICancel:=False; UINoChange:=True; UITicks:=0;
  UITimer:=SetTimer(0,0,40,@UITick);
  try FontButton^.Callback2(@Edit,Pointer(1),'タイプライター演出:2','フォント設定') finally KillTimer(0,UITimer) end;
  Check((UIValue=Initial) and (UISetCount=1),'Unchanged OK does not write');
end;

procedure MakeDemo;
const Prefixes: array[cmCut..cmFocus] of string=('cut','fade','bounce','paper','reveal','focus');
var S: TTypewriterSettings; I: Integer; Mode: TCompletionMode; A: TSamples; Folder: string;
begin
  Folder:=OutputDirectory; OutputDirectory:=TPath.Combine(Folder,'Frames'); ForceDirectories(OutputDirectory);
  try
    SizeFrame(960,540); S:=DefaultTypewriterSettings;
    S.Text:='海(うみ)を渡る[物語](ものがたり)。'+sLineBreak+'[日本語](にほんご) TYPEWRITER';
    S.Font.Size:=42; S.Ruby.Font.Size:=18;
    S.PrintScale:=280; S.FinalScale:=100; S.Transition:=0;
    S.Strike:=smSimple; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('text_%.3d.png',[I]));
    S.Completion:=cmFromFront; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('zoom_%.3d.png',[I]));
    S.Completion:=cmFromBack; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('back_%.3d.png',[I]));
    S.Completion:=cmMove; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('move_%.3d.png',[I]));
    for Mode:=cmCut to cmFocus do
    begin
      S.Completion:=Mode; Configure(S);
      for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('%s_%.3d.png',[Prefixes[Mode],I]));
    end;
    S.Completion:=cmSmooth;
    S.Display:=dmMachine; S.PrintScale:=70; S.FinalScale:=70;
    S.R:=32; S.G:=30; S.B:=28; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('machine_%.3d.png',[I]));
  finally OutputDirectory:=Folder end;
  S.Volume:=50; Configure(S); A:=RenderAudio(0,240000); SaveWav(A,48000,'demo_audio.wav');
end;

var Module: HMODULE; GetTable: TGetTable; Init: TInitialize; Required: TRequired; Uninit: TUninitialize;
  ExitStatus: Integer; OriginalUserData: Pointer; CompletionOnly: Boolean;
begin
  ExitStatus:=0; Module:=0;
  try
    if ParamCount<2 then raise Exception.Create('Usage: Typewriter_Tests.exe Plugin.auf2 OutputDirectory [--demo]');
    OutputDirectory:=ExpandFileName(ParamStr(2)); ForceDirectories(OutputDirectory);
    CompletionOnly:=(ParamCount>=3) and (ParamStr(3)='--completion-only');
    Module:=LoadLibrary(PChar(ExpandFileName(ParamStr(1)))); if Module=0 then RaiseLastOSError;
    GetTable:=TGetTable(GetProcAddress(Module,'GetFilterPluginTable'));
    Init:=TInitialize(GetProcAddress(Module,'InitializePlugin')); Required:=TRequired(GetProcAddress(Module,'RequiredVersion'));
    Uninit:=TUninitialize(GetProcAddress(Module,'UninitializePlugin'));
    Check(Assigned(GetTable) and Assigned(Init) and Assigned(Required) and Assigned(Uninit),'Four SDK exports');
    Check(Required=2011600,'Minimum host version'); Check(Init(2011500)=0,'Version gate'); Check(Init(2011600)=1,'Initialize');
    Table:=GetTable; Check(Table<>nil,'Filter table'); Check(Table^.Flag=27,'Video/audio/filter/userdata flags');
    Check((string(Table^.Name)='タイプライター演出') and (string(Table^.Label_)='SYNC'),'Plugin name/group');
    Bind; TestTimeline; TestCompletionCamera; TestCenterZoomCamera; TestMoveCamera; TestEffectMath;
    if not CompletionOnly then
    begin TestRubySyntax; TestRubyLayout; TestRubyPlacementRanges; TestMP3Sources(Module) end;
    FillChar(Video,SizeOf(Video),0); FillChar(Audio,SizeOf(Audio),0); FillChar(Obj,SizeOf(Obj),0);
    FillChar(AudioObj,SizeOf(AudioObj),0); FillChar(Scene,SizeOf(Scene),0);
    Scene.Rate:=30; Scene.Scale:=1; Scene.SampleRate:=48000; SizeFrame(1280,720);
    Video.Scene:=@Scene; Video.Object_:=@Obj; Video.GetImageData:=GetImage; Video.SetImageData:=SetImage;
    Video.UserData:=Table^.Func_Create(1); Check(Video.UserData<>nil,'Create');
    Audio.Scene:=@Scene; Audio.Object_:=@AudioObj; Audio.GetSampleData:=GetSamples; Audio.SetSampleData:=SetSamples;
    AudioObj.ChannelNum:=2; Audio.UserData:=Video.UserData;
    try
      TestCompletionHold; TestCompletionVideo; TestRubyVideoAndAudio; TestAdditionalCompletionVideo; TestAdoptedEffects;
      if not CompletionOnly then
      begin
        TestRubyFollowVideo; TestNewlineModes; TestNewlineAudio; TestZeroDelayNewlineVideo; TestVideo;
        TestAudio; TestSourceAudio; TestRubyPlacementVideo; TestConcurrent; TestFontUI;
      end;
      OriginalUserData:=Video.UserData; Video.UserData:=Table^.Func_Create(2);
      try Check(Same(Render(10),Render(10)),'Second instance') finally Table^.Func_Destroy(2,Video.UserData); Video.UserData:=OriginalUserData end;
      if (ParamCount>=3) and (ParamStr(3)='--demo') then MakeDemo;
      Check(Table^.Func_Proc_Video(nil)=0,'Nil video guard'); Check(Table^.Func_Proc_Audio(nil)=0,'Nil audio guard');
      Writeln('PASS: ',Tests,' assertions; ',ImageCount,' video callbacks; ',AudioCount,' channel buffers.');
      TFile.WriteAllText(TPath.Combine(OutputDirectory,'result.txt'),'PASS: '+IntToStr(Tests)+' assertions',TEncoding.UTF8);
    finally Table^.Func_Destroy(1,Video.UserData) end;
    Uninit;
  except on E: Exception do begin Writeln('FAIL: ',E.ClassName,': ',E.Message); ExitStatus:=1 end end;
  if Module<>0 then FreeLibrary(Module);
  Halt(ExitStatus);
end.
