unit Typewriter_Text;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 半角ルビ記法を本文と関連範囲へ分離する。配列・文字列は戻り値が所有する。
// 全角括弧は通常文字。不完全な指定を捨てず本文へ戻す。改行をまたぐルビは禁止。

interface

type
  TRubySpan = record
    StartIndex, Count: Integer;
    Reading: string;
  end;
  TTypewriterDocument = record
    Elements: TArray<string>;
    Rubies: TArray<TRubySpan>;
    function PlainText: string;
  end;

function ParseTypewriterText(const Text: string): TTypewriterDocument;

implementation

uses System.SysUtils, System.Math, System.Generics.Collections, Typewriter_Types;

type TTextToken = record Value: string; Escaped: Boolean end;

function TTypewriterDocument.PlainText: string;
var B: TStringBuilder; S: string;
begin
  B:=TStringBuilder.Create;
  try for S in Elements do B.Append(S); Result:=B.ToString finally B.Free end;
end;

function IsKanji(const Element: string): Boolean;
var Code: Cardinal;
begin
  Result:=False; if Element='' then Exit; Code:=Ord(Element[1]);
  if (Code>=$D800) and (Code<=$DBFF) and (Length(Element)>=2) then
    Code:=$10000+(Code-$D800)*$400+Ord(Element[2])-$DC00;
  Result:=((Code>=$3400) and (Code<=$4DBF)) or ((Code>=$4E00) and (Code<=$9FFF)) or
    ((Code>=$F900) and (Code<=$FAFF)) or ((Code>=$20000) and (Code<=$323AF)) or
    (Code=$3005) or (Code=$3007) or (Code=$303B);
end;

function ParseTypewriterText(const Text: string): TTypewriterDocument;
var Source: TArray<string>; Tokens: TList<TTextToken>; Plain: TList<string>;
  Rubies: TList<TRubySpan>; Token: TTextToken; Span: TRubySpan;
  I,CloseIndex,AfterIndex,StartIndex: Integer; Reading: string;
  function Symbol(Index: Integer; const Value: string): Boolean;
  begin Result:=(Index<Tokens.Count) and not Tokens[Index].Escaped and (Tokens[Index].Value=Value) end;
  procedure Literal(First,After: Integer);
  var K: Integer;
  begin for K:=First to After-1 do Plain.Add(Tokens[K].Value) end;
  function Delimited(Open: Integer; const Left,Right: string; out After: Integer; out Content: string): Boolean;
  var K,Depth: Integer; Valid,Closed: Boolean; B: TStringBuilder;
  begin
    K:=Open+1; Depth:=1; Valid:=True; Closed:=False; B:=TStringBuilder.Create;
    try
      while K<Tokens.Count do
      begin
        if Tokens[K].Value=#10 then Break;
        if Symbol(K,Left) then begin Inc(Depth); Valid:=False end;
        if Symbol(K,Right) then
        begin Dec(Depth); if Depth=0 then begin Inc(K); Closed:=True; Break end end;
        if not Tokens[K].Escaped and ((Tokens[K].Value='[') or (Tokens[K].Value=']') or
          (Tokens[K].Value='(') or (Tokens[K].Value=')')) then Valid:=False;
        B.Append(Tokens[K].Value); Inc(K);
      end;
      After:=Max(Open+1,K); Content:=B.ToString;
      Result:=Closed and Valid and (Trim(Content)<>'');
    finally B.Free end;
  end;
  function LastHasRuby: Boolean;
  begin Result:=(Rubies.Count>0) and (Rubies.Last.StartIndex+Rubies.Last.Count=Plain.Count) end;
begin
  Tokens:=TList<TTextToken>.Create; Plain:=TList<string>.Create; Rubies:=TList<TRubySpan>.Create;
  try
    Source:=TextElements(Text); I:=0;
    while I<Length(Source) do
    begin
      Token.Value:=Source[I]; Token.Escaped:=False;
      if (Source[I]='\') and (I<High(Source)) and
        ((Source[I+1]='\') or (Source[I+1]='(') or (Source[I+1]=')') or
         (Source[I+1]='[') or (Source[I+1]=']')) then
      begin Inc(I); Token.Value:=Source[I]; Token.Escaped:=True end;
      Tokens.Add(Token); Inc(I);
    end;
    I:=0;
    while I<Tokens.Count do
    begin
      if Symbol(I,'[') then
      begin
        if Delimited(I,'[',']',CloseIndex,Reading) and Symbol(CloseIndex,'(') then
        begin
          if Delimited(CloseIndex,'(',')',AfterIndex,Reading) then
          begin
            StartIndex:=Plain.Count; Literal(I+1,CloseIndex-1);
            Span.StartIndex:=StartIndex; Span.Count:=Plain.Count-StartIndex;
            Span.Reading:=Reading; Rubies.Add(Span); I:=AfterIndex; Continue;
          end;
          Literal(I,AfterIndex); I:=AfterIndex; Continue;
        end;
        Literal(I,CloseIndex); I:=CloseIndex; Continue;
      end;
      if Symbol(I,'(') and (Plain.Count>0) and IsKanji(Plain.Last) and not LastHasRuby then
      begin
        if Delimited(I,'(',')',AfterIndex,Reading) then
        begin
          Span.StartIndex:=Plain.Count-1; Span.Count:=1; Span.Reading:=Reading;
          Rubies.Add(Span); I:=AfterIndex; Continue;
        end;
        Literal(I,AfterIndex); I:=AfterIndex; Continue;
      end;
      Plain.Add(Tokens[I].Value); Inc(I);
    end;
    Result.Elements:=Plain.ToArray; Result.Rubies:=Rubies.ToArray;
  finally Rubies.Free; Plain.Free; Tokens.Free end;
end;

end.
