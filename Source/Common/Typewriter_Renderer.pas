unit Typewriter_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 共通タイムライン・配置・カメラ・印字質感・機械の描画。
// フォント/配置/出力をインスタンスが所有。時刻から直接評価し逆シークでも同一画素を返す。

interface

uses System.Types, Typewriter_Types, Typewriter_Timeline, Typewriter_Fonts, Typewriter_Drawing,
  Typewriter_Layout, Typewriter_Camera;

type
  TPlacedElement = Typewriter_Layout.TPlacedElement;
  TTypewriterRenderer = class
  private
    FFonts: TTypewriterFonts;
    FLayout: TTypewriterLayout;
    FTimeline: TTypewriterTimeline;
    FCanvas: TTypewriterCanvas;
    FPlaced,FRubies: TArray<TPlacedElement>;
    FBounds: TRectF;
    FWidth,FHeight: Integer;
    FLayerA,FLayerB,FScratchA,FScratchB: TTypewriterPixels;
    procedure DrawGlyph(const P: TPlacedElement; Index: Integer; Age: Double; const S: TTypewriterSettings);
    procedure DrawMachine(const Focus: TPointF; Age: Double; Index: Integer; const S: TTypewriterSettings);
    function FocusAt(Time: Double; Last: Integer; ForCamera: Boolean=False): TPointF;
    procedure DrawScene(var Output: TTypewriterPixels; Time: Double; Last: Integer;
      const Focus: TPointF; const View: TTypewriterView; const S: TTypewriterSettings;
      Content: Boolean=True; Body: Boolean=True);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Prepare(const S: TTypewriterSettings);
    procedure Render(const Input: TTypewriterPixels; Width,Height: Integer;
      Time: Double; const S: TTypewriterSettings; var Output: TTypewriterPixels);
    function Duration(const S: TTypewriterSettings): Double;
    property Timeline: TTypewriterTimeline read FTimeline;
    property Bounds: TRectF read FBounds;
    property Fonts: TTypewriterFonts read FFonts;
    property Layout: TTypewriterLayout read FLayout;
  end;

implementation

uses System.SysUtils, System.Math, AviUtl2FilterTypes, Typewriter_Effects;

constructor TTypewriterRenderer.Create;
begin
  inherited; FLayout:=TTypewriterLayout.Create; FFonts:=FLayout.MainFonts;
  FTimeline:=TTypewriterTimeline.Create;
  FCanvas:=TTypewriterCanvas.Create;
end;

destructor TTypewriterRenderer.Destroy;
begin FCanvas.Free; FTimeline.Free; FLayout.Free; inherited end;

procedure TTypewriterRenderer.Prepare(const S: TTypewriterSettings);
begin
  FTimeline.Configure(S); FPlaced:=nil; FRubies:=nil;
  FLayout.Prepare(S,FTimeline.Document);
  FPlaced:=FLayout.Elements; FRubies:=FLayout.Rubies; FBounds:=FLayout.Bounds;
end;

function TTypewriterRenderer.Duration(const S: TTypewriterSettings): Double;
begin Prepare(S); Result:=FTimeline.Duration end;

function TTypewriterRenderer.FocusAt(Time: Double; Last: Integer; ForCamera: Boolean): TPointF;
var Next,FocusIndex: Integer; E: TPrintEvent; U: Double; A,B: TPointF;
begin
  Result:=PointF(FBounds.Width/2,FBounds.Height/2); if Length(FPlaced)=0 then Exit;
  Next:=Last+1;
  if (Next<Length(FPlaced)) and FTimeline.Events[Next].Newline then
  begin
    E:=FTimeline.Events[Next];
    U:=EnsureRange((Time-E.StartTime)/Max(1E-9,E.EndTime-E.StartTime),0.0,1.0);
    U:=U*U*(3-2*U); A:=FPlaced[Next].BeforePosition; B:=FPlaced[Next].AfterPosition;
    if ForCamera then begin A:=FPlaced[Next].CameraBefore; B:=FPlaced[Next].CameraAfter end;
    Result:=PointF(A.X+(B.X-A.X)*U,A.Y+(B.Y-A.Y)*U);
  end
  else if Last>=0 then
  begin
    FocusIndex:=Last;
    // 即時改行では、次行の最初の文字を印字するまで行末の文字を見せる。
    // 改行イベント自体は完了済みでも、焦点を先に次行へ飛ばさない。
    while (FocusIndex>=0) and FTimeline.Events[FocusIndex].Newline and
      (FTimeline.Events[FocusIndex].StartTime=FTimeline.Events[FocusIndex].EndTime) do Dec(FocusIndex);
    if FocusIndex<0 then FocusIndex:=Last;
    Result:=FPlaced[FocusIndex].Center;
    if ForCamera then Result:=FPlaced[FocusIndex].CameraCenter;
  end
  else begin Result:=FPlaced[0].Center; if ForCamera then Result:=FPlaced[0].CameraCenter end;
end;

procedure TTypewriterRenderer.DrawGlyph(const P: TPlacedElement; Index: Integer;
  Age: Double; const S: TTypewriterSettings);
var G: TTypewriterGlyph; X,Y,X0,X1,Y0,Y1,IX,IY: Integer;
  A,CS,SN,CX,CY,DX,DY,U,V,FX,FY,Alpha,Wear,N,Factor,JX,JY,Angle,Press,Size: Double;
  C: TPIXEL_RGBA;
  function Mask(MX,MY: Integer): Double;
  begin
    if (MX<0) or (MY<0) or (MX>=G.Width) or (MY>=G.Height) then Exit(0);
    Result:=G.Mask[MY*G.Width+MX]/255;
  end;
begin
  G:=P.Glyph; if (G=nil) or (G.Width=0) or (G.Height=0) then Exit;
  Size:=S.Font.Size*P.Scale; A:=S.Misalignment/100; Wear:=S.Wear/100;
  JX:=SignedNoise(Cardinal(Index*3+11))*Size*0.035*A;
  JY:=SignedNoise(Cardinal(Index*3+12))*Size*0.035*A;
  Angle:=SignedNoise(Cardinal(Index*3+13))*0.015*A;
  Press:=1;
  if (S.Strike<>smNone) and (Age>=0) and (Age<0.08) then
  begin
    Press:=1-0.05*Exp(-Age*60); JY:=JY+Sin(Age*240)*Exp(-Age*55)*Size*0.009;
  end;
  CS:=Cos(Angle); SN:=Sin(Angle);
  CX:=FCanvas.ScreenX(P.X+G.Width*P.Scale/2+JX); CY:=FCanvas.ScreenY(P.Y+G.Height*P.Scale/2+JY);
  DX:=(G.Width+G.Height*Abs(SN))*FCanvas.Scale*P.Scale/2+2;
  DY:=(G.Height+G.Width*Abs(SN))*FCanvas.Scale*P.Scale/2+2;
  X0:=Max(0,Floor(CX-DX)); X1:=Min(FWidth-1,Ceil(CX+DX));
  Y0:=Max(0,Floor(CY-DY)); Y1:=Min(FHeight-1,Ceil(CY+DY));
  C:=Ink(S.R,S.G,S.B);
  for Y:=Y0 to Y1 do for X:=X0 to X1 do
  begin
    DX:=(X+0.5-CX)/(FCanvas.Scale*P.Scale); DY:=(Y+0.5-CY)/(FCanvas.Scale*P.Scale);
    U:=DX*CS+DY*SN+G.Width/2-0.5; V:=(-DX*SN+DY*CS)/Press+G.Height/2-0.5;
    IX:=Floor(U); IY:=Floor(V); FX:=U-IX; FY:=V-IY;
    Alpha:=(Mask(IX,IY)*(1-FX)+Mask(IX+1,IY)*FX)*(1-FY)+
      (Mask(IX,IY+1)*(1-FX)+Mask(IX+1,IY+1)*FX)*FY;
    if Alpha<=0 then Continue;
    if Wear>0 then
    begin
      N:=(StableHash(Cardinal((UInt64(Max(0,IX))+UInt64(Max(0,IY))*1021+
        UInt64(Index)*131071) and $FFFFFFFF)) and $FFFF)/65535;
      Factor:=1-Wear*(0.15+0.65*N);
      if N<Wear*0.2 then Factor:=Factor*0.14;
      Alpha:=Alpha*Factor;
    end;
    FCanvas.Blend(X,Y,C,Alpha);
  end;
end;

procedure TTypewriterRenderer.DrawMachine(const Focus: TPointF; Age: Double; Index: Integer;
  const S: TTypewriterSettings);
var U,CX,CY,X,Y,Pulse: Double; Row,Col,Key: Integer; C: TPIXEL_RGBA;
begin
  U:=S.Font.Size; CX:=Focus.X; CY:=Focus.Y;
  Pulse:=0; if (S.Strike<>smNone) and (Age>=0) and (Age<0.1) then Pulse:=Exp(-Age*50);
  FCanvas.RoundRect(CX-U*6.1,CY+U*3.0,CX+U*6.1,CY+U*3.6,U*0.35,Ink(15,17,19,80),Ink(15,17,19,0));
  FCanvas.RoundRect(CX-U*6,CY+U*0.6,CX+U*6,CY+U*3.45,U*0.5,Ink(64,82,82),Ink(25,38,40));
  FCanvas.RoundRect(CX-U*5.85,CY+U*2.3,CX+U*5.85,CY+U*3.3,U*0.3,Ink(40,57,59),Ink(23,34,37));
  FCanvas.RoundRect(CX-U*5.2,CY+U*1.25,CX+U*5.2,CY+U*2.95,U*0.24,Ink(12,19,21),Ink(26,35,36));
  // ローラーと移動するキャリッジ。用紙は文書座標に残り、焦点の移動が紙送りとなる。
  FCanvas.RoundRect(CX-U*6.5,CY+U*0.48,CX+U*6.5,CY+U*0.88,U*0.15,Ink(74,80,80),Ink(14,19,21));
  FCanvas.Line(CX-U*6.4,CY+U*0.5,CX+U*6.4,CY+U*0.5,U*0.06,Ink(190,193,184));
  FCanvas.Ellipse(CX-U*6.55,CY+U*0.66,U*0.28,U*0.38,Ink(25,29,30));
  FCanvas.Ellipse(CX+U*6.55,CY+U*0.66,U*0.28,U*0.38,Ink(25,29,30));
  FCanvas.Line(CX-U*6.0,CY+U*0.45,CX-U*6.65,CY-U*0.03,U*0.1,Ink(176,179,172));
  FCanvas.Line(CX-U*6.65,CY-U*0.03,CX-U*7.0,CY-U*0.03,U*0.18,Ink(44,50,49));
  for Row:=0 to 2 do for Col:=0 to 11-Row do
  begin
    Key:=Row*12+Col; X:=CX+(Col-(11-Row)/2)*U*0.76; Y:=CY+U*(1.55+Row*0.47);
    if Key=(Index mod 33) then Y:=Y+Pulse*U*0.06;
    FCanvas.Ellipse(X,Y+U*0.035,U*0.28,U*0.2,Ink(5,10,12));
    FCanvas.Ellipse(X,Y,U*0.265,U*0.18,Ink(172,174,157));
    C:=Ink(234,229,203); if Key=(Index mod 33) then C:=Ink(222,216,188);
    FCanvas.Ellipse(X,Y-U*0.02,U*0.225,U*0.145,C);
    FCanvas.Line(X-U*0.045,Y-U*0.045,X+U*0.045,Y-U*0.045,U*0.023,Ink(60,65,59));
  end;
  FCanvas.RoundRect(CX-U*2.8,CY+U*2.98,CX+U*2.8,CY+U*3.17,U*0.08,Ink(207,205,180),Ink(114,123,115));
  // リボンスプールとタイプバーの扇。
  FCanvas.Ellipse(CX-U*2.9,CY+U*0.98,U*0.55,U*0.21,Ink(12,18,21));
  FCanvas.Ellipse(CX+U*2.9,CY+U*0.98,U*0.55,U*0.21,Ink(12,18,21));
  for Col:=-5 to 5 do
    FCanvas.Line(CX+Col*U*0.18,CY+U*1.2,CX+Col*U*0.055,CY+U*0.68,U*0.022,Ink(136,144,141));
end;

procedure TTypewriterRenderer.DrawScene(var Output: TTypewriterPixels; Time: Double; Last: Integer;
  const Focus: TPointF; const View: TTypewriterView; const S: TTypewriterSettings;
  Content,Body: Boolean);
var I,Latest: Integer; Age,EventAge,Margin: Double; RubyStyle: TTypewriterSettings;
begin
  if View.Scale<=0 then Exit;
  FCanvas.Bind(Output,FWidth,FHeight,View.Scale,FWidth/2+S.X+View.OffsetX,
    FHeight/2+S.Y+View.OffsetY,1-S.Transparency/100);
  try
    Latest:=Last; while (Latest>=0) and FTimeline.Events[Latest].Newline do Dec(Latest);
    Age:=100; if Latest>=0 then Age:=Time-FTimeline.Events[Latest].EndTime;
    if Content and (S.Display=dmMachine) then
    begin
      Margin:=S.Font.Size*0.8;
      FCanvas.RoundRect(FBounds.Left-Margin+3,FBounds.Top-Margin+4,FBounds.Right+Margin+3,
        FBounds.Bottom+Margin+4,3,Ink(0,0,0,35),Ink(0,0,0,35));
      FCanvas.RoundRect(FBounds.Left-Margin,FBounds.Top-Margin,FBounds.Right+Margin,
        FBounds.Bottom+Margin,2,Ink(248,243,224),Ink(232,225,201));
    end;
    if Content then
    begin
      for I:=0 to Last do
      begin
        if FTimeline.Events[I].Newline then Continue;
        EventAge:=Time-FTimeline.Events[I].EndTime;
        DrawGlyph(FPlaced[I],FTimeline.Events[I].CharacterIndex,EventAge,S);
      end;
      RubyStyle:=S; RubyStyle.Font:=S.Ruby.Font; RubyStyle.Strike:=smNone;
      RubyStyle.Wear:=S.Wear*0.25; RubyStyle.Misalignment:=S.Misalignment*0.25;
      for I:=0 to High(FRubies) do
        if FRubies[I].EventIndex<=Last then DrawGlyph(FRubies[I],I+32768,100,RubyStyle);
    end;
    if Body and (S.Display=dmMachine) then
    begin
      I:=0; if Latest>=0 then I:=FTimeline.Events[Latest].CharacterIndex;
      DrawMachine(Focus,Age,I,S);
    end;
  finally FCanvas.Unbind end;
end;

procedure TTypewriterRenderer.Render(const Input: TTypewriterPixels; Width,Height: Integer;
  Time: Double; const S: TTypewriterSettings; var Output: TTypewriterPixels);
var Last,BeforeLast: Integer; Focus,Camera,Center,StartFocus: TPointF;
  BeforeTime,Elapsed,Margin,Distance,ClipY,DefaultSeconds,CompletionTime: Double;
  View,FinalView,StartView: TTypewriterView; Phase: TEffectPhase;
  procedure Layer(var Target: TTypewriterPixels; AtTime: Double; AtLast: Integer;
    const AtFocus: TPointF; const AtView: TTypewriterView; Content: Boolean=True; Body: Boolean=True);
  begin
    SetLength(Target,Width*Height); FillChar(Target[0],Length(Target)*4,0);
    DrawScene(Target,AtTime,AtLast,AtFocus,AtView,S,Content,Body);
  end;
begin
  if (Width<=0) or (Height<=0) or (Int64(Width)*Height>TW_MAX_PIXELS) then
    raise ERangeError.Create('画像サイズが範囲外です。');
  Prepare(S); FWidth:=Width; FHeight:=Height; SetLength(Output,Width*Height);
  if Length(Input)=Length(Output) then Move(Input[0],Output[0],Length(Output)*4)
  else FillChar(Output[0],Length(Output)*4,0);
  if S.Transparency>=100 then Exit;
  Last:=FTimeline.LastCompleted(Time); Focus:=FocusAt(Time,Last);
  Center:=PointF((FBounds.Left+FBounds.Right)/2,(FBounds.Top+FBounds.Bottom)/2);
  Camera:=Center; if S.Follow then Camera:=FocusAt(Time,Last,True);
  View:=Default(TTypewriterView); View.Scale:=S.PrintScale/100;
  View.OffsetX:=-Camera.X*View.Scale; View.OffsetY:=-Camera.Y*View.Scale;
  CompletionTime:=FTimeline.CompletionStart;
  if Time>=CompletionTime then
  begin
    BeforeTime:=CompletionTime-1E-7; BeforeLast:=FTimeline.LastCompleted(BeforeTime);
    StartFocus:=FocusAt(BeforeTime,BeforeLast); Camera:=Center;
    if S.Follow then Camera:=FocusAt(BeforeTime,BeforeLast,True);
    Elapsed:=Time-CompletionTime;
    FinalView:=CenterZoomView(0,S.FinalScale,0,1,Center);
    case S.Completion of
      cmFromFront: View:=CenterZoomView(Elapsed,S.FinalScale,S.Transition,S.FlyStartRatio,Center);
      cmFromBack: View:=CenterZoomView(Elapsed,S.FinalScale,S.Transition,S.FlyStartRatio,Center,True);
      cmMove: View:=MoveView(Elapsed,S.FinalScale,S.Transition,S.StartX,S.StartY,Center,Width,Height);
      cmCut: View:=FinalView;
      cmBounce: View:=BounceView(Elapsed,S.FinalScale,S.Transition,Center);
      cmFade,cmPaperFeed,cmCenterReveal,cmFocus:
        begin
          View:=FinalView; DefaultSeconds:=1;
          if S.Completion=cmFade then DefaultSeconds:=0.8;
          if S.Completion=cmCenterReveal then DefaultSeconds:=0.85;
          Phase:=EffectPhase(Elapsed,S.Transition,DefaultSeconds);
          // 完成後は通常の描画経路へ戻し、入力映像のある場合も最終画素を一致させる。
          if Phase.Linear<1 then
          begin
            case S.Completion of
              cmFade:
                begin
                  StartView:=Default(TTypewriterView); StartView.Scale:=S.PrintScale/100;
                  StartView.OffsetX:=-Camera.X*StartView.Scale; StartView.OffsetY:=-Camera.Y*StartView.Scale;
                  if Phase.Progress=0 then DrawScene(Output,BeforeTime,BeforeLast,StartFocus,StartView,S)
                  else
                  begin
                    Layer(FLayerA,BeforeTime,BeforeLast,StartFocus,StartView);
                    Layer(FLayerB,Time,Last,Focus,FinalView);
                    MixLayers(FLayerA,FLayerB,Phase.Progress,FScratchA); CompositeLayer(FScratchA,Output);
                  end;
                end;
              cmPaperFeed:
                begin
                  Margin:=Max(3,S.Font.Size*0.05*View.Scale);
                  if S.Display=dmMachine then Margin:=(S.Font.Size*0.8+5)*View.Scale;
                  Distance:=Max(32,FBounds.Height*View.Scale+2*Margin+24);
                  View.OffsetY:=View.OffsetY+Distance*(1-Phase.Progress);
                  Layer(FLayerA,Time,Last,Focus,View,True,False);
                  ClipY:=Height/2+S.Y+FinalView.OffsetY+FBounds.Bottom*FinalView.Scale+Margin;
                  ClipBelow(FLayerA,Width,Height,ClipY); CompositeLayer(FLayerA,Output);
                  DrawScene(Output,Time,Last,Focus,FinalView,S,False,True);
                end;
              cmCenterReveal:
                begin
                  Layer(FLayerA,Time,Last,Focus,FinalView);
                  RevealCenter(FLayerA,Width,Height,Width/2+S.X,Phase.Progress);
                  CompositeLayer(FLayerA,Output);
                end;
              cmFocus:
                begin
                  Layer(FLayerA,Time,Last,Focus,FinalView);
                  BlurLayer(FLayerA,Width,Height,8*(1-Phase.Progress),FScratchA,FScratchB);
                  CompositeLayer(FLayerA,Output);
                end;
            end;
            Exit;
          end;
        end;
    else View:=CompletionView(Elapsed,S.PrintScale,S.FinalScale,S.Transition,Camera,Center,Width,Height) end;
    if S.Follow and (S.Completion=cmSmooth) then Focus:=PointF(StartFocus.X+(Focus.X-StartFocus.X)*View.Progress,
      StartFocus.Y+(Focus.Y-StartFocus.Y)*View.Progress);
  end;
  DrawScene(Output,Time,Last,Focus,View,S);
end;

end.
