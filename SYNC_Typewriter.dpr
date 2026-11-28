library SYNC_Typewriter;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 DLL境界。すべてのCエントリポイントで例外を捕捉する。

{$ALIGN 8}

uses
  MP3Decoder in 'Source\Lib\MP3Decoder\MP3Decoder.pas',
  MP3Types in 'Source\Lib\MP3Decoder\Core\MP3Types.pas',
  MP3BitStream in 'Source\Lib\MP3Decoder\Core\MP3BitStream.pas',
  MP3Frame in 'Source\Lib\MP3Decoder\Core\MP3Frame.pas',
  MP3Huffman in 'Source\Lib\MP3Decoder\Core\MP3Huffman.pas',
  MP3ScaleFactors in 'Source\Lib\MP3Decoder\Core\MP3ScaleFactors.pas',
  MP3Layer3 in 'Source\Lib\MP3Decoder\Core\MP3Layer3.pas',
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  Typewriter_Types in 'Source\Common\Typewriter_Types.pas',
  Typewriter_Text in 'Source\Common\Typewriter_Text.pas',
  Typewriter_Layout in 'Source\Common\Typewriter_Layout.pas',
  Typewriter_Timeline in 'Source\Common\Typewriter_Timeline.pas',
  Typewriter_Camera in 'Source\Common\Typewriter_Camera.pas',
  Typewriter_Fonts in 'Source\Common\Typewriter_Fonts.pas',
  Typewriter_Drawing in 'Source\Common\Typewriter_Drawing.pas',
  Typewriter_Effects in 'Source\Common\Typewriter_Effects.pas',
  Typewriter_Renderer in 'Source\Common\Typewriter_Renderer.pas',
  Typewriter_SoundBank in 'Source\Common\Typewriter_SoundBank.pas',
  Typewriter_Audio in 'Source\Common\Typewriter_Audio.pas',
  HorizontalTrackBarRenderer in 'Source\Lib\UI\HorizontalTrackBar\HorizontalTrackBarRenderer.pas',
  HorizontalTrackBarControl in 'Source\Lib\UI\HorizontalTrackBar\HorizontalTrackBarControl.pas',
  DarkComboBox in 'Source\Lib\UI\DarkComboBox\DarkComboBox.pas',
  DarkEditorTheme in 'Source\Lib\UI\DarkEditor\DarkEditorTheme.pas',
  Typewriter_FontForm in 'Source\UI\Typewriter_FontForm.pas',
  Typewriter_Parameters in 'Source\Plugin\Filter\Typewriter_Parameters.pas',
  SYNC_Typewriter_FilterPlugin in 'Source\Plugin\Filter\SYNC_Typewriter_FilterPlugin.pas';

{$R *.res}
{$R 'Sounds\Typewriter_Sounds.res'}

function RequiredVersion: Cardinal; cdecl;
begin Result:=TYPEWRITER_REQUIRED_VERSION end;

function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result:=0;
  try if Version<TYPEWRITER_REQUIRED_VERSION then Exit; GetTypewriterFilterTable; Result:=1 except end;
end;

procedure UninitializePlugin; cdecl;
begin end;

function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin Result:=nil; try Result:=GetTypewriterFilterTable except end end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
  // ホストが作成済みの映像・音声スレッドでも、DLL自身のRTLメモリ管理を同期する。
  // DLL内でBeginThreadを呼ばないため、IsMultiThreadは自動では有効にならない。
  System.IsMultiThread:=True;
end.
