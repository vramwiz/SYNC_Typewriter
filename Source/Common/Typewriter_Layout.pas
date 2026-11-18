unit Typewriter_Layout;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 本文とルビを共通文書座標に組版する。フォントと配置はこのクラスが所有する。
// ルビの上端・下端を含めて行送りとカメラ焦点を求め、本文だけの時は旧配置を保つ。

interface

uses System.Types, Typewriter_Types, Typewriter_Text, Typewriter_Fonts;

type
  TPlacedElement = record
    Glyph: TTypewriterGlyph; // 対応するフォントエンジンから借用
    X,Y,Scale: Double;
    EventIndex,Row: Integer;
    Center,BeforePosition,AfterPosition: TPointF;
    CameraCenter,CameraBefore,CameraAfter: TPointF;
  end;
  TTypewriterLayout = class
  private
    FMainFonts,FRubyFonts: TTypewriterFonts;
    FElements,FRubies: TArray<TPlacedElement>;
    FBounds: TRectF;
    FKey: string;
    procedure Build(const S: TTypewriterSettings; const D: TTypewriterDocument);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Prepare(const S: TTypewriterSettings; const D: TTypewriterDocument);
    property MainFonts: TTypewriterFonts read FMainFonts;
    property Elements: TArray<TPlacedElement> read FElements;
    property Rubies: TArray<TPlacedElement> read FRubies;
    property Bounds: TRectF read FBounds;
  end;

implementation

uses System.SysUtils, System.Math, System.Generics.Collections;

constructor TTypewriterLayout.Create;
begin inherited; FMainFonts:=TTypewriterFonts.Create; FRubyFonts:=TTypewriterFonts.Create end;

destructor TTypewriterLayout.Destroy;
begin FRubyFonts.Free; FMainFonts.Free; inherited end;

procedure TTypewriterLayout.Prepare(const S: TTypewriterSettings; const D: TTypewriterDocument);
var K: string;
begin
  K:=S.Text+#0+TypographyJSON(S)+'|'+BoolToStr(S.Ruby.Enabled,True)+'|'+
    BoolToStr(S.Ruby.FitWidth,True)+'|'+IntToStr(Ord(S.Ruby.Alignment))+'|'+
    FloatToStr(S.Ruby.YOffset,TFormatSettings.Invariant);
  if K=FKey then Exit;
  FKey:=''; FElements:=nil; FRubies:=nil;
  FMainFonts.Configure(S.Font); FRubyFonts.Configure(S.Ruby.Font); Build(S,D); FKey:=K;
end;

procedure TTypewriterLayout.Build(const S: TTypewriterSettings; const D: TTypewriterDocument);
var I,J,Row,Rows,Last,AfterRow,FirstParent,LastParent,FirstRuby,LastRuby: Integer;
  X,Y,MaxX,StepY,Advance: Double;
  P,Q: TPlacedElement; Span: TRubySpan; RText: TArray<string>; G: TTypewriterGlyph;
  RubyList: TList<TPlacedElement>; Local: TArray<TPlacedElement>;
  Top,Bottom,OldY,NewY,Shift: TArray<Double>;
  L,R,AnchorTop,RubyWidth,Fit,Gap,Extra,Left,CellTop,Delta,CameraDelta: Double;
  ParentL,ParentR,RubyL,RubyR,FirstInk,LastInk,FirstCenter,LastCenter,
    ParentFirstCenter,ParentLastCenter,CenterSpan,TargetSpan: Double;
  function ShiftPoint(const Point: TPointF; DY: Double): TPointF;
  begin Result:=PointF(Point.X,Point.Y+DY) end;
begin
  SetLength(FElements,Length(D.Elements)); X:=0; Y:=0; Row:=0; MaxX:=0;
  StepY:=FMainFonts.Height+S.Font.LineSpacing;
  for I:=0 to High(FElements) do
  begin
    P:=Default(TPlacedElement); P.Scale:=1; P.EventIndex:=I; P.Row:=Row;
    P.BeforePosition:=PointF(X,Y+FMainFonts.Height/2);
    if D.Elements[I]=#10 then
    begin
      Inc(Row); X:=0; Y:=Y+StepY; P.AfterPosition:=PointF(S.Font.Size/2,Y+FMainFonts.Height/2);
      P.Center:=P.AfterPosition;
    end
    else
    begin
      P.Glyph:=FMainFonts.Glyph(D.Elements[I]); Advance:=P.Glyph.Advance;
      P.X:=X+P.Glyph.OriginX; P.Y:=Y+P.Glyph.OriginY;
      P.Center:=PointF(X+Advance/2,Y+FMainFonts.Height/2);
      X:=X+Max(S.Font.Size*0.1,Advance+S.Font.LetterSpacing);
      P.AfterPosition:=PointF(X,Y+FMainFonts.Height/2); MaxX:=Max(MaxX,X-S.Font.LetterSpacing);
    end;
    FElements[I]:=P;
  end;
  Rows:=Row+1; SetLength(Top,Rows); SetLength(Bottom,Rows);
  SetLength(OldY,Rows); SetLength(NewY,Rows); SetLength(Shift,Rows);
  for I:=0 to Rows-1 do begin Bottom[I]:=FMainFonts.Height; if I>0 then OldY[I]:=OldY[I-1]+StepY end;
  RubyList:=TList<TPlacedElement>.Create;
  try
    if S.Ruby.Enabled then for Span in D.Rubies do
    begin
      Last:=Span.StartIndex+Span.Count-1;
      if (Span.Count<1) or (Span.StartIndex<0) or (Last>=Length(FElements)) then Continue;
      Row:=FElements[Span.StartIndex].Row; P:=FElements[Span.StartIndex]; Q:=FElements[Last];
      L:=P.BeforePosition.X; R:=Q.BeforePosition.X+Q.Glyph.Advance;
      AnchorTop:=OldY[Row]+FMainFonts.Height;
      FirstParent:=-1; LastParent:=-1; ParentL:=1E20; ParentR:=-1E20;
      for I:=Span.StartIndex to Last do
        if (FElements[I].Glyph.Width>0) and (FElements[I].Glyph.Height>0) then
        begin
          AnchorTop:=Min(AnchorTop,FElements[I].Y);
          if FirstParent<0 then FirstParent:=I; LastParent:=I;
          ParentL:=Min(ParentL,FElements[I].X);
          ParentR:=Max(ParentR,FElements[I].X+FElements[I].Glyph.Width);
        end;
      RText:=TextElements(Span.Reading); SetLength(Local,Length(RText)); RubyWidth:=0;
      FirstRuby:=-1; LastRuby:=-1; RubyL:=1E20; RubyR:=-1E20;
      for I:=0 to High(RText) do
      begin
        G:=FRubyFonts.Glyph(RText[I]); Local[I]:=Default(TPlacedElement);
        Local[I].Glyph:=G; Local[I].X:=RubyWidth;
        if (G.Width>0) and (G.Height>0) then
        begin
          if FirstRuby<0 then FirstRuby:=I; LastRuby:=I;
          RubyL:=Min(RubyL,RubyWidth+G.OriginX);
          RubyR:=Max(RubyR,RubyWidth+G.OriginX+G.Width);
        end;
        RubyWidth:=RubyWidth+Max(S.Ruby.Font.Size*0.1,G.Advance+S.Ruby.Font.LetterSpacing);
      end;
      if Length(Local)=0 then Continue;
      RubyWidth:=Max(1,RubyWidth-S.Ruby.Font.LetterSpacing); Fit:=1;
      if S.Ruby.FitWidth then Fit:=Min(1,Max(1,R-L)/RubyWidth);
      Gap:=Max(2,S.Font.Size*0.08); Extra:=0;
      Left:=L+(R-L-RubyWidth*Fit)/2;
      // 自然幅は従来どおり。追加2モードは、マスクの実際の字面を基準にする。
      if (S.Ruby.Alignment<>raNatural) and (FirstParent>=0) and (FirstRuby>=0) then
      begin
        Fit:=1;
        if S.Ruby.FitWidth then Fit:=Min(1,(ParentR-ParentL)/Max(1,RubyR-RubyL));
        Left:=(ParentL+ParentR-(RubyL+RubyR)*Fit)/2;
        FirstInk:=Local[FirstRuby].X+Local[FirstRuby].Glyph.OriginX;
        LastInk:=Local[LastRuby].X+Local[LastRuby].Glyph.OriginX+Local[LastRuby].Glyph.Width;
        if LastRuby>FirstRuby then
          case S.Ruby.Alignment of
            raEdges:
              if (LastInk>FirstInk) and ((LastInk-FirstInk)*Fit<=ParentR-ParentL+1E-9) then
              begin
                Extra:=Max(0,(ParentR-ParentL-(LastInk-FirstInk)*Fit)/(LastRuby-FirstRuby));
                Left:=ParentL-FirstInk*Fit-FirstRuby*Extra;
              end;
            raParentCenters:
              if LastParent>FirstParent then
              begin
                ParentFirstCenter:=FElements[FirstParent].X+FElements[FirstParent].Glyph.Width/2;
                ParentLastCenter:=FElements[LastParent].X+FElements[LastParent].Glyph.Width/2;
                FirstCenter:=FirstInk+Local[FirstRuby].Glyph.Width/2;
                LastCenter:=LastInk-Local[LastRuby].Glyph.Width/2;
                CenterSpan:=LastCenter-FirstCenter; TargetSpan:=ParentLastCenter-ParentFirstCenter;
                if (CenterSpan>0) and (TargetSpan>0) then
                begin
                  if S.Ruby.FitWidth then
                  begin
                    Fit:=Min(Fit,TargetSpan/CenterSpan);
                    Fit:=Min(Fit,2*(ParentFirstCenter-ParentL)/Local[FirstRuby].Glyph.Width);
                    Fit:=Min(Fit,2*(ParentR-ParentLastCenter)/Local[LastRuby].Glyph.Width);
                  end;
                  Left:=(ParentL+ParentR-(RubyL+RubyR)*Fit)/2;
                  if CenterSpan*Fit<=TargetSpan+1E-9 then
                  begin
                    Extra:=Max(0,(TargetSpan-CenterSpan*Fit)/(LastRuby-FirstRuby));
                    Left:=ParentFirstCenter-FirstCenter*Fit-FirstRuby*Extra;
                  end;
                end;
              end;
          end;
        // 読み1文字、親1文字の中心合わせ、長い読みの縮小OFFは自然な中央配置。
      end;
      CellTop:=AnchorTop-Gap-FRubyFonts.Height*Fit+S.Ruby.YOffset;
      for I:=0 to High(Local) do
      begin
        Q:=Local[I]; Q.Scale:=Fit; Q.EventIndex:=Span.StartIndex; Q.Row:=Row;
        Q.X:=Left+Q.X*Fit+I*Extra+Q.Glyph.OriginX*Fit;
        Q.Y:=CellTop+Q.Glyph.OriginY*Fit; RubyList.Add(Q);
        Top[Row]:=Min(Top[Row],Q.Y-OldY[Row]);
        Bottom[Row]:=Max(Bottom[Row],Q.Y+Q.Glyph.Height*Fit-OldY[Row]);
      end;
    end;
    FRubies:=RubyList.ToArray;
  finally RubyList.Free end;
  // ルビが前の行へ重ならないよう、各行の上側・下側の実寸を使う。
  for I:=0 to Rows-1 do
  begin
    if I>0 then NewY[I]:=NewY[I-1]+Bottom[I-1]-Top[I]+S.Font.LineSpacing;
    Shift[I]:=NewY[I]-OldY[I];
  end;
  for I:=0 to High(FElements) do
  begin
    P:=FElements[I]; Row:=P.Row; AfterRow:=Row; if D.Elements[I]=#10 then Inc(AfterRow);
    Delta:=Shift[Row]; P.Y:=P.Y+Delta; P.BeforePosition:=ShiftPoint(P.BeforePosition,Delta);
    P.Center:=ShiftPoint(P.Center,Shift[AfterRow]); P.AfterPosition:=ShiftPoint(P.AfterPosition,Shift[AfterRow]);
    CameraDelta:=(Top[Row]+Bottom[Row]-FMainFonts.Height)/2;
    P.CameraBefore:=ShiftPoint(P.BeforePosition,CameraDelta);
    CameraDelta:=(Top[AfterRow]+Bottom[AfterRow]-FMainFonts.Height)/2;
    P.CameraCenter:=ShiftPoint(P.Center,CameraDelta); P.CameraAfter:=ShiftPoint(P.AfterPosition,CameraDelta);
    FElements[I]:=P;
  end;
  FBounds:=RectF(0,0,Max(S.Font.Size,MaxX),NewY[Rows-1]+FMainFonts.Height);
  for J:=0 to High(FRubies) do
  begin
    Q:=FRubies[J]; Q.Y:=Q.Y+Shift[Q.Row]; FRubies[J]:=Q;
    if (Q.Glyph.Width=0) or (Q.Glyph.Height=0) then Continue;
    FBounds.Left:=Min(FBounds.Left,Q.X); FBounds.Top:=Min(FBounds.Top,Q.Y);
    FBounds.Right:=Max(FBounds.Right,Q.X+Q.Glyph.Width*Q.Scale);
    FBounds.Bottom:=Max(FBounds.Bottom,Q.Y+Q.Glyph.Height*Q.Scale);
  end;
end;

end.
