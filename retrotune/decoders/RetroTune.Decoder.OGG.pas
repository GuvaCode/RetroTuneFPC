unit RetroTune.Decoder.OGG;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder, vorbis;

function OpenOGG(const Data: TBytes): ITuneDecoder;

implementation

uses
  Classes, Math;

const
  SAMPLE_UNKNOWN = $FFFFFFFF;

type
  TOGGDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FData: TBytes;
    FVorbis: pvorb;
    FInfo: TTuneInfo;
    FBuffer: array of SmallInt;
    FBufferPos: Integer;
    FBufferFrames: Integer;
    FTotalSamples: Int64;
    FCurrentSample: Int64;
    procedure DecodeNextFrame;
    function GetLastOggGranulePos: Int64;
    procedure ResetBuffer;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function TOGGDecoder.GetLastOggGranulePos: Int64;
var
  I: Integer;
  Granule: Int64;
  HeaderType: Byte;
  FoundFallback: Boolean;
begin
  Result := -1;
  FoundFallback := False;

  I := Length(FData) - 1;
  while I >= 13 do
  begin
    if (FData[I-3] = $4F) and (FData[I-2] = $67) and
       (FData[I-1] = $67) and (FData[I]   = $53) then
    begin
      if (I - 3 + 13) <= (Length(FData) - 1) then
      begin
        Granule := (Int64(FData[I-3 + 6]) shl 0)  or
                   (Int64(FData[I-3 + 7]) shl 8)  or
                   (Int64(FData[I-3 + 8]) shl 16) or
                   (Int64(FData[I-3 + 9]) shl 24) or
                   (Int64(FData[I-3 + 10]) shl 32) or
                   (Int64(FData[I-3 + 11]) shl 40) or
                   (Int64(FData[I-3 + 12]) shl 48) or
                   (Int64(FData[I-3 + 13]) shl 56);

        if Granule >= 0 then
        begin
          HeaderType := FData[I-3 + 5];
          if (HeaderType and 4) <> 0 then
          begin
            Result := Granule;
            Exit;
          end;
          if not FoundFallback then
          begin
            Result := Granule;
            FoundFallback := True;
          end;
        end;
      end;
    end;
    Dec(I);
  end;
end;

constructor TOGGDecoder.Create(const Data: TBytes);
var
  Err: STBVorbisError;
  LibSamples: Cardinal;
  ScanSamples: Int64;
  LibValid, ScanValid: Boolean;
begin
  inherited Create;
  FData := Data;

  if Length(FData) = 0 then
    raise EArgumentException.Create('Empty OGG data');

  FVorbis := stb_vorbis_open_memory(@FData[0], Length(FData), Err, nil);
  if FVorbis = nil then
    raise EArgumentException.Create('Invalid OGG/Vorbis data (Error code: ' +
      IntToStr(Integer(Err)) + ')');

  FInfo.SampleRate := FVorbis^.sample_rate;
  FInfo.Channels := FVorbis^.channels;
  FInfo.TrackCount := 1;
  FInfo.FormatName := 'OGG';
  FInfo.Details := 'Vorbis';

  LibSamples := stb_vorbis_stream_length_in_samples(FVorbis);
  LibValid := (LibSamples > 0) and (LibSamples <> SAMPLE_UNKNOWN);

  ScanSamples := GetLastOggGranulePos;
  ScanValid := (ScanSamples > 0) and (ScanSamples < (Int64(1) shl 40));

  if ScanValid then
    FTotalSamples := ScanSamples
  else if LibValid then
    FTotalSamples := LibSamples
  else
    FTotalSamples := 0;

  if FTotalSamples <= 0 then
    FTotalSamples := 1;

  FInfo.TrackDurations := [FTotalSamples / FInfo.SampleRate];

  SetLength(FBuffer, 8192 * FInfo.Channels);
  FBufferPos := 0;
  FBufferFrames := 0;
  FCurrentSample := 0;

  SelectTrack(0);
end;

destructor TOGGDecoder.Destroy;
begin
  if FVorbis <> nil then
    stb_vorbis_close(FVorbis);
  inherited Destroy;
end;

function TOGGDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TOGGDecoder.ResetBuffer;
begin
  FBufferPos := 0;
  FBufferFrames := 0;
end;

procedure TOGGDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('OGG track index');

  if FVorbis <> nil then
    stb_vorbis_seek_start(FVorbis);

  ResetBuffer;
  FCurrentSample := 0;

  // Сразу пытаемся прочитать первый фрейм.
  // Если это фиктивный 0-sample frame, FBufferFrames останется 0,
  // и следующий вызов Render безопасно запросит реальные данные.
  DecodeNextFrame;
end;

procedure TOGGDecoder.DecodeNextFrame;
var
  SamplesRead: Integer;
begin
  FBufferPos := 0;
  if FVorbis <> nil then
  begin
    SamplesRead := stb_vorbis_get_frame_short_interleaved(
      FVorbis, FInfo.Channels, @FBuffer[0], Length(FBuffer));
    if SamplesRead > 0 then
      FBufferFrames := SamplesRead
    else
      FBufferFrames := 0;
  end
  else
    FBufferFrames := 0;
end;

function TOGGDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  FrameBytes, Count: Integer;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  FrameBytes := FInfo.Channels * SizeOf(SmallInt);

  while Result < Frames do
  begin
    if FBufferPos >= FBufferFrames then
    begin
      DecodeNextFrame;
      if FBufferFrames <= 0 then
      begin
        // конец - Зацикливаем
        SelectTrack(0);
        // На всякий случай делаем вторую попытку, если первый фрейм после сброса оказался фиктивным
        if FBufferFrames <= 0 then
          DecodeNextFrame;

        if FBufferFrames <= 0 then
          Break; // Файл действительно пуст или поврежден
      end;
    end;

    Count := Min(Frames - Result, FBufferFrames - FBufferPos);
    if Count <= 0 then Break;

    Move(FBuffer[FBufferPos * FInfo.Channels],
         Samples[Result * FInfo.Channels],
         Count * FrameBytes);

    Inc(FBufferPos, Count);
    Inc(Result, Count);
  end;

  Inc(FCurrentSample, Result);
end;


function TOGGDecoder.SeekTo(Seconds: Double): Double;
var
  TargetSample: Int64;
  Skip: Int64;
  EmptyFramesCount: Integer;
begin
  ValidateSeekSeconds(Seconds);
  if FVorbis = nil then
  begin
    Result := 0;
    Exit;
  end;

  TargetSample := Round(Seconds * FInfo.SampleRate);
  if TargetSample < 0 then TargetSample := 0;
  if TargetSample > FTotalSamples then TargetSample := FTotalSamples;

  // Сброс в начало
  stb_vorbis_seek_start(FVorbis);
  FCurrentSample := 0;
  ResetBuffer;

  if TargetSample = 0 then
  begin
    DecodeNextFrame; // Потребляем фиктивный фрейм для готовности
    Exit(0);
  end;

  // пропуск линейный (гарантированно работает, так как stb_vorbis_seek сломан нахер)
  EmptyFramesCount := 0;
  while FCurrentSample < TargetSample do
  begin
    DecodeNextFrame;

    if FBufferFrames <= 0 then
    begin
      // Это тот самый фиктивный фрейм (0 samples), который Vorbis всегда
      // возвращает первым после seek_start. не прерывать цикл!
      Inc(EmptyFramesCount);
      if EmptyFramesCount > 5 then
        Break; // Защита от бесконечного цикла на поврежденном файле
      Continue; // Просто идем читать следующий кадр
    end;

    // Получили реальные данные, сбрасываем счетчик пустых кадров
    EmptyFramesCount := 0;

    Skip := Min(Int64(FBufferFrames), TargetSample - FCurrentSample);
    Inc(FCurrentSample, Skip);
    Inc(FBufferPos, Skip); // Сдвигаем указатель внутри текущего буфера

    if FCurrentSample >= TargetSample then
      Break;
  end;

  Result := FCurrentSample / FInfo.SampleRate;
end;

function OpenOGG(const Data: TBytes): ITuneDecoder;
begin
  Result := TOGGDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.ogg', 'OGG Vorbis', OpenOGG);

end.
