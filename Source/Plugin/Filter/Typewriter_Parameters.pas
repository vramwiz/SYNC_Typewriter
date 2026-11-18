unit Typewriter_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2項目登録と値の複製。フォントだけ専用UI、演出・音量は標準パラメータ。

interface

uses Typewriter_Types;

procedure RegisterTypewriterParameters;
function ReadTypewriterSettings: TTypewriterSettings;

implementation

uses System.SysUtils, System.Math, Winapi.Windows, Vcl.Dialogs, System.UITypes,
  AviUtl2FilterTypes, PluginFilterTable, Typewriter_FontForm;

var
  TextItem: TFILTER_ITEM_TEXT;
  FontItem: TFILTER_ITEM_STRING;
  Tracks: array[0..10] of TFILTER_ITEM_TRACK;
  TimingTracks: array[0..1] of TFILTER_ITEM_TRACK2;
  TransitionTrack: TFILTER_ITEM_TRACK2;
  ModeItem, StrikeItem, NewlineItem: TFILTER_ITEM_SELECT;
  CompletionItem,DirectionItem,RubyAlignItem: TFILTER_ITEM_SELECT;
  ModeOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM;
  StrikeOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM;
  NewlineOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM;
  CompletionOptions: array[0..10] of TFILTER_ITEM_SELECT_ITEM;
  DirectionOptions: array[0..4] of TFILTER_ITEM_SELECT_ITEM;
  RubyAlignOptions: array[0..3] of TFILTER_ITEM_SELECT_ITEM;
  FollowItem, SoundItem: TFILTER_ITEM_CHECK;
  RubyEnabledItem,RubyFitItem: TFILTER_ITEM_CHECK;
  RubyYOffsetItem,FlyRatioItem: TFILTER_ITEM_TRACK;
  StartXItem,StartYItem: TFILTER_ITEM_TRACK;
  ColorItem: TFILTER_ITEM_COLOR;
  Groups: array[0..6] of TFILTER_ITEM_GROUP;
  FontButton: TFILTER_ITEM_BUTTON;
  HideFont,HideDirection: TFILTER_ITEM_HIDE_RULE;
  DefaultText, DefaultFont: string;

function ReadTypewriterSettings: TTypewriterSettings;
begin
  Result:=DefaultTypewriterSettings;
  if FontItem.Value<>nil then ReadTypographyJSON(string(FontItem.Value),Result);
  if TextItem.Value<>nil then Result.Text:=Copy(string(TextItem.Value),1,TW_MAX_TEXT);
  Result.Display:=TDisplayMode(EnsureRange(ModeItem.Value,0,1));
  Result.Strike:=TStrikeMode(EnsureRange(StrikeItem.Value,0,1));
  Result.X:=SafeNumber(Tracks[0].Value,0,-16384,16384); Result.Y:=SafeNumber(Tracks[1].Value,0,-16384,16384);
  Result.PrintScale:=SafeNumber(Tracks[2].Value,350,0,2000); Result.FinalScale:=SafeNumber(Tracks[3].Value,100,0,2000);
  Result.Transparency:=SafeNumber(Tracks[4].Value,0,0,100);
  Result.PrintInterval:=SafeNumber(TimingTracks[0].Value,0.1,0.001,10);
  Result.NewlineInterval:=SafeNumber(TimingTracks[1].Value,0.5,0,30);
  if NewlineItem.Value=Ord(nmNone) then Result.NewlineMode:=nmNone;
  Result.Transition:=SafeNumber(TransitionTrack.Value,0,0,30);
  Result.Wear:=SafeNumber(Tracks[8].Value,12,0,100); Result.Misalignment:=SafeNumber(Tracks[9].Value,8,0,100);
  Result.Volume:=SafeNumber(Tracks[10].Value,50,0,100);
  Result.Follow:=FollowItem.Value<>0; Result.Sound:=SoundItem.Value<>0;
  Result.R:=ColorItem.R; Result.G:=ColorItem.G; Result.B:=ColorItem.B;
  Result.Completion:=TCompletionMode(EnsureRange(CompletionItem.Value,0,9));
  Result.FlyDirection:=TFlyDirection(EnsureRange(DirectionItem.Value,0,3));
  Result.FlyStartRatio:=SafeNumber(FlyRatioItem.Value,4,1,10);
  Result.StartX:=SafeNumber(StartXItem.Value,0,-16384,16384);
  Result.StartY:=SafeNumber(StartYItem.Value,600,-16384,16384);
  Result.Ruby.Enabled:=RubyEnabledItem.Value<>0; Result.Ruby.FitWidth:=RubyFitItem.Value<>0;
  Result.Ruby.Alignment:=ReadRubyAlignment(RubyAlignItem.Value);
  Result.Ruby.YOffset:=SafeNumber(RubyYOffsetItem.Value,0,-512,512);
end;

procedure OpenFont(Edit: PEDIT_SECTION; Obj: OBJECT_HANDLE; Effect,Item: PWideChar); cdecl;
var S: TTypewriterSettings; Target,Original: string; OldValue,NewValue: UTF8String; P: PAnsiChar;
begin
  if (Edit=nil) or (Obj=nil) or (Effect=nil) or not Assigned(Edit^.SetObjectItemValue) then Exit;
  try
    Target:=Effect; S:=ReadTypewriterSettings; OldValue:=UTF8String(TypographyJSON(S));
    if Assigned(Edit^.GetObjectItemValue) then
    begin
      P:=Edit^.GetObjectItemValue(Obj,PChar(Target),'フォント設定データ');
      if P<>nil then OldValue:=UTF8String(P);
      ReadTypographyJSON(string(OldValue),S);
    end;
    Original:=TypographyJSON(S);
    if not EditTypewriterFonts(S) then Exit;
    if TypographyJSON(S)=Original then Exit;
    NewValue:=UTF8String(TypographyJSON(S)); if NewValue=OldValue then Exit;
    if not Edit^.SetObjectItemValue(Obj,PChar(Target),'フォント設定データ',PAnsiChar(NewValue)) then
      raise EInvalidOp.Create('AviUtl2へフォント設定を反映できません。');
  except
    on E: Exception do
    begin OutputDebugString(PChar('SYNC_Typewriter font: '+E.Message)); try MessageDlg(E.Message,mtError,[mbOK],0) except end end;
  end;
end;

procedure RegisterTypewriterParameters;
var S: TTypewriterSettings;
begin
  S:=DefaultTypewriterSettings; DefaultText:=S.Text; DefaultFont:=TypographyJSON(S);
  AddText(TextItem,'表示文字列',PChar(DefaultText)); AddButton(FontButton,'フォント設定',OpenFont);
  AddGroup(Groups[0],'表示',1);
  ModeOptions[0].Name:='文字のみ表示'; ModeOptions[0].Value:=0;
  ModeOptions[1].Name:='タイプライター全体表示'; ModeOptions[1].Value:=1;
  AddSelect(ModeItem,'表示方式',0,@ModeOptions[0]);
  AddTrack(Tracks[0],'X座標',0,-16384,16384,0.1); AddTrack(Tracks[1],'Y座標',0,-16384,16384,0.1);
  AddTrack(Tracks[2],'印字中拡大率',350,0,2000,0.1); AddTrack(Tracks[3],'完成時拡大率',100,0,2000,0.1);
  AddTrack(Tracks[4],'透明度',0,0,100,0.01); AddColor(ColorItem,'文字色',S.B,S.G,S.R);
  // 保存済み項目名は維持し、グループで秒単位を明示する。
  AddGroup(Groups[1],'印字（速度は秒単位）',1);
  AddTrack2(TimingTracks[0],'印字速度',0.1,0.001,10,0.001,0.02);
  NewlineOptions[0].Name:='紙送り'; NewlineOptions[0].Value:=Ord(nmPaperFeed);
  NewlineOptions[1].Name:='なし'; NewlineOptions[1].Value:=Ord(nmNone);
  AddSelect(NewlineItem,'改行演出',Ord(nmPaperFeed),@NewlineOptions[0]);
  AddTrack2(TimingTracks[1],'改行速度',0.5,0,30,0.001,0.05); AddCheck(FollowItem,'印字位置追従',1);
  AddTrack2(TransitionTrack,'拡大切替時間',0,0,30,0.01,0.1);
  TransitionTrack.ZeroDisplay:='自動';
  AddGroup(Groups[2],'質感',0); AddTrack(Tracks[8],'かすれ具合',12,0,100,0.1);
  AddTrack(Tracks[9],'印字ずれ',8,0,100,0.1);
  AddGroup(Groups[3],'打鍵・効果音',1);
  StrikeOptions[0].Name:='なし'; StrikeOptions[0].Value:=0;
  StrikeOptions[1].Name:='簡易'; StrikeOptions[1].Value:=1;
  AddSelect(StrikeItem,'打鍵演出',1,@StrikeOptions[0]); AddCheck(SoundItem,'効果音',1);
  AddTrack(Tracks[10],'音量',50,0,100,0.01);
  AddGroup(Groups[4],'完成表示',1);
  CompletionOptions[0].Name:='スムーズ移行'; CompletionOptions[0].Value:=0;
  CompletionOptions[1].Name:='手前から'; CompletionOptions[1].Value:=1;
  CompletionOptions[2].Name:='奥から'; CompletionOptions[2].Value:=2;
  CompletionOptions[3].Name:='移動'; CompletionOptions[3].Value:=3;
  CompletionOptions[4].Name:='瞬間切替'; CompletionOptions[4].Value:=4;
  CompletionOptions[5].Name:='フェード'; CompletionOptions[5].Value:=5;
  CompletionOptions[6].Name:='反動'; CompletionOptions[6].Value:=6;
  CompletionOptions[7].Name:='紙送り'; CompletionOptions[7].Value:=7;
  CompletionOptions[8].Name:='中央から開く'; CompletionOptions[8].Value:=8;
  CompletionOptions[9].Name:='ピント合わせ'; CompletionOptions[9].Value:=9;
  AddSelect(CompletionItem,'完成時演出',0,@CompletionOptions[0]);
  DirectionOptions[0].Name:='右から'; DirectionOptions[0].Value:=0;
  DirectionOptions[1].Name:='左から'; DirectionOptions[1].Value:=1;
  DirectionOptions[2].Name:='上から'; DirectionOptions[2].Value:=2;
  DirectionOptions[3].Name:='下から'; DirectionOptions[3].Value:=3;
  AddSelect(DirectionItem,'飛び込み方向',0,@DirectionOptions[0]);
  AddAlwaysHideRule(HideDirection,'飛び込み方向');
  AddTrack(FlyRatioItem,'飛び込み開始倍率',4,1,10,0.1);
  AddTrack(StartXItem,'開始X',0,-16384,16384,0.1);
  AddTrack(StartYItem,'開始Y',600,-16384,16384,0.1);
  AddGroup(Groups[5],'ルビ',1); AddCheck(RubyEnabledItem,'ルビ表示',1);
  AddTrack(RubyYOffsetItem,'ルビYオフセット',0,-512,512,0.1);
  RubyAlignOptions[0].Name:='自然幅'; RubyAlignOptions[0].Value:=1;
  RubyAlignOptions[1].Name:='両端合わせ'; RubyAlignOptions[1].Value:=3;
  RubyAlignOptions[2].Name:='中心合わせ'; RubyAlignOptions[2].Value:=4;
  AddSelect(RubyAlignItem,'ルビ横揃え',1,@RubyAlignOptions[0]);
  AddCheck(RubyFitItem,'ルビを親文字幅に収める',1);
  AddGroup(Groups[6],'',1);
  AddString(FontItem,'フォント設定データ',PChar(DefaultFont)); AddAlwaysHideRule(HideFont,'フォント設定データ');
end;

end.
