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

const
  TRACK_NAMES: array[0..10] of string = ('X座標','Y座標','印字中拡大率','完成時拡大率',
    '透明度','印字速度','改行速度','拡大切替時間','かすれ具合','印字ずれ','音量');

var
  Table: PFILTER_PLUGIN_TABLE;
  TextItem,FontItem: PFILTER_ITEM_STRING;
  ModeItem,StrikeItem: PFILTER_ITEM_SELECT;
  CompletionItem,DirectionItem,RubyAlignItem: PFILTER_ITEM_SELECT;
  RubyEnabledItem,RubyFitItem: PFILTER_ITEM_CHECK;
  RubyYOffsetItem,FlyRatioItem: PFILTER_ITEM_TRACK;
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
  FollowItem^.Value:=Ord(S.Follow); SoundItem^.Value:=Ord(S.Sound);
  ColorItem^.R:=S.R; ColorItem^.G:=S.G; ColorItem^.B:=S.B;
  CompletionItem^.Value:=Ord(S.Completion); DirectionItem^.Value:=Ord(S.FlyDirection);
  RubyAlignItem^.Value:=Ord(S.Ruby.Alignment); RubyEnabledItem^.Value:=Ord(S.Ruby.Enabled);
  RubyFitItem^.Value:=Ord(S.Ruby.FitWidth); RubyYOffsetItem^.Value:=S.Ruby.YOffset;
  FlyRatioItem^.Value:=S.FlyStartRatio;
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
    if Name='完成時演出' then CompletionItem:=P^;
    if Name='飛び込み方向' then DirectionItem:=P^;
    if Name='飛び込み開始倍率' then FlyRatioItem:=P^;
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
  Check(N=34,'Parameter count');
  Check((TextItem<>nil) and (FontItem<>nil) and (ModeItem<>nil) and (StrikeItem<>nil),'Core items');
  Check((FollowItem<>nil) and (SoundItem<>nil) and (ColorItem<>nil) and (FontButton<>nil),'Controls');
  Check((CompletionItem<>nil) and (DirectionItem<>nil) and (FlyRatioItem<>nil) and
    (RubyEnabledItem<>nil) and (RubyFitItem<>nil) and (RubyAlignItem<>nil) and (RubyYOffsetItem<>nil),'Ruby and completion controls');
  Check((CompletionItem^.Value=0) and (RubyEnabledItem^.Value=1) and (RubyFitItem^.Value=1) and
    (RubyAlignItem^.Value=1) and (RubyYOffsetItem^.Value=0) and (FlyRatioItem^.Value=4),'Ruby and completion defaults');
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
  A:=Render(0.4-1E-7); B:=Render(0.4);
  for I:=0 to High(A) do if A[I].A>0 then
    Check(B[I].A>=A[I].A,'No camera jump at final character');
  Check(not Same(B,Render(0.8)),'Legacy zero setting now transitions automatically');
  FinalFrame:=Render(20); Check(not Same(B,FinalFrame),'Auto zoom reaches final view');
  Render(0.8); Check(Same(B,Render(0.4)),'Completion reverse seek matches');
  S.Text:='AB'+sLineBreak; Configure(S);
  Check(Same(Render(0.7-1E-7),Render(0.7)),'No jump after trailing newline');
  S.Text:='最後の一文字から'+sLineBreak+'文章全体へ。'; S.Strike:=smSimple; Configure(S);
  // 実AUF2の完成前後を比較できる静止画も残す。
  Timeline:=TTypewriterTimeline.Create;
  try Timeline.Configure(S); FinishTime:=Timeline.Duration finally Timeline.Free end;
  for I:=0 to 4 do SavePNG(Render(FinishTime+I*0.5),Obj.Width,Obj.Height,Format('completion_%.2d.png',[I]));
end;

procedure TestTimeline;
var T: TTypewriterTimeline; S: TTypewriterSettings; E: TArray<string>; F: TFontSettings;
begin
  T:=TTypewriterTimeline.Create;
  try
    S:=DefaultTypewriterSettings; S.Text:='日A'+sLineBreak+'本！'; T.Configure(S);
    Check(Abs(T.Duration-0.9)<1E-9,'Fixed duration (not object length)');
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
    S.Text:=''; T.Configure(S); Check((T.Duration=0) and (T.PrintedCount(5)=0),'Empty timeline');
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
  I: Integer; FirstY,MinY,MaxY,LeftX,RightX,ParentRight,BodyY: Double;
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
    S:=DefaultTypewriterSettings; S.Text:='[日本海](にほんかい)'; D:=ParseTypewriterText(S.Text);
    S.Ruby.Alignment:=raLeft; L.Prepare(S,D); FirstY:=L.Rubies[0].X;
    S.Ruby.Alignment:=raRight; L.Prepare(S,D); Check(L.Rubies[0].X>FirstY,'Ruby horizontal alignment');
    S.Ruby.Alignment:=raDistribute; L.Prepare(S,D);
    for I:=0 to High(L.Rubies) do Check(L.Rubies[I].EventIndex=0,'Grouped ruby appears from first Kanji');
    S.Text:='海(うみ)'+sLineBreak+'山(やま)'; S.Font.LineSpacing:=0; S.Ruby.YOffset:=-40;
    D:=ParseTypewriterText(S.Text); L.Prepare(S,D); Measure(1);
    Check(MinY>=L.MainFonts.Height-0.001,'Ruby-aware line spacing avoids previous line');
    Check(L.Elements[0].CameraCenter.Y<L.Elements[0].Center.Y,'Follow focus includes ruby height');
    S.Ruby.Enabled:=False; L.Prepare(S,D); Check(Length(L.Rubies)=0,'Ruby OFF retains only parsed body');
  finally L.Free end;
end;

procedure TestFlyCamera;
var V,Again: TTypewriterView; Direction: TFlyDirection; B: TRectF; C: TPointF;
  I: Integer; LastScale: Double;
begin
  B:=RectF(-20,-40,620,200); C:=PointF(300,80);
  for Direction:=Low(Direction) to High(Direction) do
  begin
    V:=FlyInView(0,100,1,4,Direction,B,C,1280,720,810,310);
    case Direction of
      fdRight: Check(810+B.Left*V.Scale+V.OffsetX>1280,'Right fly starts entirely off screen');
      fdLeft: Check(810+B.Right*V.Scale+V.OffsetX<0,'Left fly starts entirely off screen');
      fdTop: Check(310+B.Bottom*V.Scale+V.OffsetY<0,'Top fly starts entirely off screen');
      fdBottom: Check(310+B.Top*V.Scale+V.OffsetY>720,'Bottom fly starts entirely off screen');
    end;
    LastScale:=V.Scale;
    for I:=1 to 60 do
    begin
      V:=FlyInView(I/60,100,1,4,Direction,B,C,1280,720,810,310);
      Check(V.Scale<=LastScale+1E-10,'Fly zoom shrinks monotonically'); LastScale:=V.Scale;
    end;
    Check((V.Scale=1) and (V.OffsetX=-300) and (V.OffsetY=-80),'Fly ends at exact final view');
    Again:=FlyInView(0.37,100,1,4,Direction,B,C,1280,720,810,310);
    FlyInView(0.8,100,1,4,Direction,B,C,1280,720,810,310);
    V:=FlyInView(0.37,100,1,4,Direction,B,C,1280,720,810,310);
    Check(CompareMem(@Again,@V,SizeOf(V)),'Fly seek reproducibility');
  end;
end;

procedure TestRubyVideoAndAudio;
var S: TTypewriterSettings; A,B,FinalFrame: TTypewriterPixels; AudioA,AudioB: TSamples;
  Direction: TFlyDirection; Timeline: TTypewriterTimeline; DoneTime: Double;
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
  try Timeline.Configure(S); DoneTime:=Timeline.Duration finally Timeline.Free end;
  S.Completion:=cmSmooth; S.FinalScale:=85; S.Transition:=1; Configure(S); FinalFrame:=Render(10);
  S.Completion:=cmFlyIn;
  for Direction:=Low(Direction) to High(Direction) do
  begin
    S.FlyDirection:=Direction; Configure(S);
    Check(Coverage(Render(DoneTime+0.12+0.000001))=0,'Full paragraph is initially off screen');
    A:=Render(1.25); Render(4); B:=Render(1.25); Check(Same(A,B),'Fly production reverse seek');
    SavePNG(A,Obj.Width,Obj.Height,Format('fly_%d.png',[Ord(Direction)]));
    Check(Same(FinalFrame,Render(10)),'All completion effects preserve final paragraph and ruby');
  end;
  S.Display:=dmMachine; S.X:=123; S.Y:=-46; S.FinalScale:=65; S.PrintScale:=90;
  S.R:=30; S.G:=30; S.B:=30; S.Completion:=cmSmooth; Configure(S); FinalFrame:=Render(10);
  S.Completion:=cmFlyIn;
  for Direction:=Low(Direction) to High(Direction) do
  begin
    S.FlyDirection:=Direction; Configure(S);
    Check(Coverage(Render(DoneTime+0.12+0.000001))=0,'Whole machine starts outside screen');
    Check(Same(FinalFrame,Render(10)),'Machine fly preserves final position');
  end;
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
  A:=Render(2.1); B:=Render(2.5); C:=Render(3.5); Check(not Same(A,B) and not Same(B,C),'Smooth zoom transition');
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
      try for I:=0 to 7 do if Table^.Func_Proc_Video(@Video)<>1 then
        raise Exception.Create('Concurrent video returned failure')
      except on E: Exception do VideoError:=E.Message end;
    end);
  AT:=TThread.CreateAnonymousThread(procedure
    var I: Integer;
    begin
      try for I:=0 to 7 do if Table^.Func_Proc_Audio(@Audio)<>1 then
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
  begin Result:=GetDlgItem(GetDlgItem(Dialog,Base),Base+Offset); Check(Result<>0,'Font control ID') end;
  procedure SetFontText(Base,Offset: Integer; const Value: string);
  begin
    Control:=FontControl(Base,Offset);
    SendMessage(Control,WM_SETTEXT,0,LPARAM(PChar(Value)));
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
      SetFontText(2000,1,'Yu Mincho'); SetFontText(2000,2,'32'); SetFontText(2000,3,'1.5');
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
  Check((S.Ruby.Font.Name='Yu Mincho') and (S.Ruby.Font.Size=32) and (S.Ruby.Font.LetterSpacing=1.5) and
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
var S: TTypewriterSettings; I: Integer; A: TSamples; Folder: string;
begin
  Folder:=OutputDirectory; OutputDirectory:=TPath.Combine(Folder,'Frames'); ForceDirectories(OutputDirectory);
  try
    SizeFrame(960,540); S:=DefaultTypewriterSettings;
    S.Text:='海(うみ)を渡る[物語](ものがたり)。'+sLineBreak+'[日本語](にほんご) TYPEWRITER';
    S.Font.Size:=42; S.Ruby.Font.Size:=18;
    S.PrintScale:=280; S.FinalScale:=100; S.Transition:=0;
    S.Strike:=smSimple; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('text_%.3d.png',[I]));
    S.Completion:=cmFlyIn; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('fly_%.3d.png',[I]));
    S.Completion:=cmSmooth;
    S.Display:=dmMachine; S.PrintScale:=70; S.FinalScale:=70;
    S.R:=32; S.G:=30; S.B:=28; Configure(S);
    for I:=0 to 99 do SavePNG(Render(I/20),960,540,Format('machine_%.3d.png',[I]));
  finally OutputDirectory:=Folder end;
  S.Volume:=50; Configure(S); A:=RenderAudio(0,240000); SaveWav(A,48000,'demo_audio.wav');
end;

var Module: HMODULE; GetTable: TGetTable; Init: TInitialize; Required: TRequired; Uninit: TUninitialize;
  ExitStatus: Integer; OriginalUserData: Pointer;
begin
  ExitStatus:=0; Module:=0;
  try
    if ParamCount<2 then raise Exception.Create('Usage: Typewriter_Tests.exe Plugin.auf2 OutputDirectory [--demo]');
    OutputDirectory:=ExpandFileName(ParamStr(2)); ForceDirectories(OutputDirectory);
    Module:=LoadLibrary(PChar(ExpandFileName(ParamStr(1)))); if Module=0 then RaiseLastOSError;
    GetTable:=TGetTable(GetProcAddress(Module,'GetFilterPluginTable'));
    Init:=TInitialize(GetProcAddress(Module,'InitializePlugin')); Required:=TRequired(GetProcAddress(Module,'RequiredVersion'));
    Uninit:=TUninitialize(GetProcAddress(Module,'UninitializePlugin'));
    Check(Assigned(GetTable) and Assigned(Init) and Assigned(Required) and Assigned(Uninit),'Four SDK exports');
    Check(Required=2011600,'Minimum host version'); Check(Init(2011500)=0,'Version gate'); Check(Init(2011600)=1,'Initialize');
    Table:=GetTable; Check(Table<>nil,'Filter table'); Check(Table^.Flag=27,'Video/audio/filter/userdata flags');
    Check((string(Table^.Name)='タイプライター演出') and (string(Table^.Label_)='SYNC'),'Plugin name/group');
    Bind; TestTimeline; TestCompletionCamera; TestRubySyntax; TestRubyLayout; TestFlyCamera; TestMP3Sources(Module);
    FillChar(Video,SizeOf(Video),0); FillChar(Audio,SizeOf(Audio),0); FillChar(Obj,SizeOf(Obj),0);
    FillChar(AudioObj,SizeOf(AudioObj),0); FillChar(Scene,SizeOf(Scene),0);
    Scene.Rate:=30; Scene.Scale:=1; Scene.SampleRate:=48000; SizeFrame(1280,720);
    Video.Scene:=@Scene; Video.Object_:=@Obj; Video.GetImageData:=GetImage; Video.SetImageData:=SetImage;
    Video.UserData:=Table^.Func_Create(1); Check(Video.UserData<>nil,'Create');
    Audio.Scene:=@Scene; Audio.Object_:=@AudioObj; Audio.GetSampleData:=GetSamples; Audio.SetSampleData:=SetSamples;
    AudioObj.ChannelNum:=2; Audio.UserData:=Video.UserData;
    try
      TestVideo; TestCompletionVideo; TestAudio; TestSourceAudio; TestRubyVideoAndAudio; TestConcurrent; TestFontUI;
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
