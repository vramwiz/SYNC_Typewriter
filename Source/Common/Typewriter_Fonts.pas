unit Typewriter_Fonts;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// Windows GDIのUnicode描画を白黒マスクとしてキャッシュする。
// DC/HFONT/DIB/文字マスクはこのエンジンが所有する。外部フォントを保存しない。

interface

uses Winapi.Windows, System.SysUtils, System.Generics.Collections, Typewriter_Types;

type
  TTypewriterGlyph = class
  public
    Width, Height, OriginX, OriginY: Integer;
    Advance: Double;
    Mask: TBytes;
  end;
  TTypewriterFonts = class
  private
    FDC: HDC;
    FFont: HFONT;
    FOldFont: HGDIOBJ;
    FKey, FFace: string;
    FCache: TObjectDictionary<string,TTypewriterGlyph>;
    FHeight, FAscent, FSize: Integer;
    function CreateGlyph(const Element: string): TTypewriterGlyph;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Configure(const F: TFontSettings);
    // 戻り値は借用。Configureでフォントが変わるまで有効。
    function Glyph(const Element: string): TTypewriterGlyph;
    property Height: Integer read FHeight;
    property Ascent: Integer read FAscent;
    property Face: string read FFace;
  end;

implementation

uses System.Math;

constructor TTypewriterFonts.Create;
begin
  inherited;
  FCache:=TObjectDictionary<string,TTypewriterGlyph>.Create([doOwnsValues]);
  FDC:=CreateCompatibleDC(0); if FDC=0 then RaiseLastOSError;
end;

destructor TTypewriterFonts.Destroy;
begin
  FCache.Free;
  if FFont<>0 then begin SelectObject(FDC,FOldFont); DeleteObject(FFont) end;
  if FDC<>0 then DeleteDC(FDC);
  inherited;
end;

procedure TTypewriterFonts.Configure(const F: TFontSettings);
var K: string; LF: TLogFont; NewFont: HFONT; Prev: HGDIOBJ; TM: TTextMetric;
  Face: array[0..LF_FACESIZE] of Char;
begin
  K:=F.Name+'|'+IntToStr(Round(F.Size))+'|'+BoolToStr(F.Bold,True)+'|'+BoolToStr(F.Italic,True);
  if K=FKey then Exit;
  FillChar(LF,SizeOf(LF),0); FSize:=Round(SafeNumber(F.Size,64,4,256));
  LF.lfHeight:=-FSize; LF.lfWeight:=FW_NORMAL; if F.Bold then LF.lfWeight:=FW_BOLD;
  LF.lfItalic:=Ord(F.Italic); LF.lfCharSet:=DEFAULT_CHARSET; LF.lfQuality:=ANTIALIASED_QUALITY;
  StrPLCopy(LF.lfFaceName,F.Name,LF_FACESIZE-1); NewFont:=CreateFontIndirect(LF);
  if NewFont=0 then RaiseLastOSError;
  Prev:=SelectObject(FDC,NewFont);
  if not GetTextMetrics(FDC,TM) then
  begin SelectObject(FDC,Prev); DeleteObject(NewFont); RaiseLastOSError end;
  if FFont=0 then FOldFont:=Prev else DeleteObject(FFont);
  FFont:=NewFont; FHeight:=TM.tmHeight; FAscent:=TM.tmAscent;
  FillChar(Face,SizeOf(Face),0); GetTextFace(FDC,Length(Face),Face); FFace:=Face;
  SetTextColor(FDC,RGB(255,255,255)); SetBkColor(FDC,0); SetBkMode(FDC,TRANSPARENT);
  SetTextAlign(FDC,TA_LEFT or TA_TOP or TA_NOUPDATECP);
  FCache.Clear; FKey:=K;
end;

function TTypewriterFonts.CreateGlyph(const Element: string): TTypewriterGlyph;
type TBGRA = packed record B,G,R,A: Byte end; PBGRA = ^TBGRA;
var Extent: TSize; BI: TBitmapInfo; Bitmap: HBITMAP; Old: HGDIOBJ; Bits: Pointer;
  W,H,Pad,X,Y,L,T,R,B,A: Integer; P: PBGRA;
begin
  Result:=TTypewriterGlyph.Create;
  try
    if not GetTextExtentPoint32(FDC,PChar(Element),Length(Element),Extent) then RaiseLastOSError;
    Result.Advance:=Max(1,Extent.cx);
    if Element=#9 then begin Result.Advance:=FSize*2; Exit end;
    if (Element=' ') or (Element='　') then Exit;
    Pad:=FSize; W:=Extent.cx+2*Pad; H:=FHeight+2*Pad;
    if (W>8192) or (Int64(W)*H>4194304) then raise ERangeError.Create('文字が大きすぎます。');
    FillChar(BI,SizeOf(BI),0); BI.bmiHeader.biSize:=SizeOf(TBitmapInfoHeader);
    BI.bmiHeader.biWidth:=W; BI.bmiHeader.biHeight:=-H;
    BI.bmiHeader.biPlanes:=1; BI.bmiHeader.biBitCount:=32; BI.bmiHeader.biCompression:=BI_RGB;
    Bitmap:=CreateDIBSection(FDC,BI,DIB_RGB_COLORS,Bits,0,0); if Bitmap=0 then RaiseLastOSError;
    Old:=SelectObject(FDC,Bitmap);
    try
      FillChar(Bits^,W*H*4,0);
      if not TextOutW(FDC,Pad,Pad,PChar(Element),Length(Element)) then RaiseLastOSError;
      GdiFlush; L:=W; T:=H; R:=-1; B:=-1;
      P:=Bits;
      for Y:=0 to H-1 do for X:=0 to W-1 do
      begin
        if (P.R<>0) or (P.G<>0) or (P.B<>0) then
        begin L:=Min(L,X); T:=Min(T,Y); R:=Max(R,X); B:=Max(B,Y) end;
        Inc(P);
      end;
      if R<L then Exit;
      Result.Width:=R-L+1; Result.Height:=B-T+1;
      Result.OriginX:=L-Pad; Result.OriginY:=T-Pad;
      SetLength(Result.Mask,Result.Width*Result.Height);
      for Y:=T to B do
      begin
        P:=PBGRA(NativeUInt(Bits)+NativeUInt((Y*W+L)*4));
        for X:=L to R do
        begin
          A:=(Integer(P.R)+P.G+P.B+1) div 3;
          Result.Mask[(Y-T)*Result.Width+X-L]:=A; Inc(P);
        end;
      end;
    finally SelectObject(FDC,Old); DeleteObject(Bitmap) end;
  except Result.Free; raise end;
end;

function TTypewriterFonts.Glyph(const Element: string): TTypewriterGlyph;
begin
  if not FCache.TryGetValue(Element,Result) then
  begin Result:=CreateGlyph(Element); FCache.Add(Element,Result) end;
end;

end.
