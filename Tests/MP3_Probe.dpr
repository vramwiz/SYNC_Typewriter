program MP3_Probe;
{$APPTYPE CONSOLE}
{$R+}{$Q+}
uses System.SysUtils, System.Classes, System.Math, System.IOUtils, System.JSON,
  MP3Decoder in '..\Source\Lib\MP3Decoder\MP3Decoder.pas',
  MP3Types in '..\Source\Lib\MP3Decoder\Core\MP3Types.pas',
  MP3BitStream in '..\Source\Lib\MP3Decoder\Core\MP3BitStream.pas',
  MP3Frame in '..\Source\Lib\MP3Decoder\Core\MP3Frame.pas',
  MP3Huffman in '..\Source\Lib\MP3Decoder\Core\MP3Huffman.pas',
  MP3Layer3 in '..\Source\Lib\MP3Decoder\Core\MP3Layer3.pas',
  MP3ScaleFactors in '..\Source\Lib\MP3Decoder\Core\MP3ScaleFactors.pas';

var Audio: TDecodedAudio; I,C,First,Last,Peak,Value: Integer; Sample: SmallInt;
  O: TJSONObject; F: TFileStream; Index: Integer;
begin
  try
    for Index:=1 to ParamCount-1 do
    begin
      Audio:=DecodeMP3(ParamStr(Index)); First:=-1; Last:=-1; Peak:=0;
      for I:=0 to Audio.FrameCount-1 do
      begin
        Value:=0;
        for C:=0 to Audio.Channels-1 do
        begin Move(Audio.PCM[(I*Audio.Channels+C)*2],Sample,2); Value:=Max(Value,Abs(Integer(Sample))) end;
        Peak:=Max(Peak,Value);
        if Value>100 then begin if First<0 then First:=I; Last:=I end;
      end;
      O:=TJSONObject.Create;
      try
        O.AddPair('file',ParamStr(Index)); O.AddPair('rate',TJSONNumber.Create(Audio.SampleRate));
        O.AddPair('channels',TJSONNumber.Create(Audio.Channels));
        O.AddPair('frames',TJSONNumber.Create(Audio.FrameCount));
        O.AddPair('duration',TJSONNumber.Create(Audio.FrameCount/Audio.SampleRate));
        O.AddPair('firstAbove100Seconds',TJSONNumber.Create(First/Audio.SampleRate));
        O.AddPair('lastAbove100Seconds',TJSONNumber.Create(Last/Audio.SampleRate));
        O.AddPair('peak',TJSONNumber.Create(Peak)); O.AddPair('gapless',TJSONBool.Create(Audio.GaplessApplied));
        Writeln(O.ToJSON);
      finally O.Free end;
      F:=TFileStream.Create(TPath.Combine(ParamStr(ParamCount),TPath.GetFileNameWithoutExtension(ParamStr(Index))+'.pcm'),fmCreate);
      try F.WriteBuffer(Audio.PCM[0],Length(Audio.PCM)) finally F.Free end;
    end;
  except on E:Exception do begin Writeln(E.ClassName,': ',E.Message); Halt(1) end end;
end.
