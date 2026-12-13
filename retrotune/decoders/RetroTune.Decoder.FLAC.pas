unit RetroTune.Decoder.FLAC;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder, RetroTune.Binary;

function OpenFLAC(const Data: TBytes): ITuneDecoder;

implementation

uses
  Classes, Math, CHD.FLAC;

type
  TFLACDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FData, FBlock: TBytes;
    FInfo: TTuneInfo;
    FStart, FOffset, FBlockOffset, FDepth: Integer;
    FSampleCount, FDecoded: Int64;
    procedure DecodeBlock;
    function FindSync(From, ToPos: Integer): Integer;
  public
    constructor Create(const Data: TBytes);
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor tflacdecoder.create(const data: tbytes);
var Last: Boolean;
    Size: Integer;
begin
  inherited Create;
  RequireBytes(Data, 0, 42);
  if LE32(Data, 0) <> $43614C66 then
    raise EArgumentException.Create('Invalid FLAC signature');
  if ((Data[4] and $7F) <> 0) or (Data[5] <> 0) or (Data[6] <> 0) or (Data[7] <> 34) then
    raise EArgumentException.Create('FLAC STREAMINFO block is missing');

  FInfo.SampleRate := (Integer(Data[18]) shl 12) or (Integer(Data[19]) shl 4) or (Data[20] shr 4);
  FInfo.Channels := ((Data[20] shr 1) and 7) + 1;
  FDepth := (((Data[20] and 1) shl 4) or (Data[21] shr 4)) + 1;
  FSampleCount := (Int64(Data[21] and 15) shl 32) or (Int64(Data[22]) shl 24) or
    (Int64(Data[23]) shl 16) or (Int64(Data[24]) shl 8) or Data[25];
  if (FInfo.SampleRate <= 0) or not (FInfo.Channels in [1, 2]) or (FDepth < 4) or (FDepth > 24) then
    raise ENotSupportedException.Create('FLAC requires mono or stereo audio with 4 to 24 bits per sample');

  FStart := 4;

  repeat
    RequireBytes(Data, FStart, 4);
    Last := (Data[FStart] and $80) <> 0;
    Size := (Integer(Data[FStart + 1]) shl 16) or (Integer(Data[FStart + 2]) shl 8) or Data[FStart + 3];
    Inc(FStart, 4);
    RequireBytes(Data, FStart, Size);
    Inc(FStart, Size);
  until Last;
  FData := Data;
  FInfo.TrackCount := 1;
  FInfo.FormatName := 'FLAC';
  FInfo.Details := Format('%d-bit FLAC', [FDepth]);
  if FSampleCount > 0 then
    FInfo.TrackDurations := [FSampleCount / FInfo.SampleRate];
  SelectTrack(0);
  DecodeBlock;
end;

procedure TFLACDecoder.DecodeBlock;
var
  Consumed, MaxFrames, BlockFrames, FrameBytes: Integer;
begin
  FBlock := DecodeFLACFrame(FData, FOffset, FInfo.Channels, FDepth, FInfo.SampleRate, Consumed);
  Inc(FOffset, Consumed);

  FrameBytes := SizeOf(SmallInt) * FInfo.Channels;
  BlockFrames := Length(FBlock) div FrameBytes;
  if BlockFrames = 0 then
    raise EReadError.Create('FLAC frame decoded to zero samples');

  MaxFrames := BlockFrames;

  if (FSampleCount <> 0) and (FDecoded + MaxFrames > FSampleCount) then
  begin
    MaxFrames := FSampleCount - FDecoded;
    if MaxFrames < 0 then
      MaxFrames := 0;
    if MaxFrames < BlockFrames then
      SetLength(FBlock, MaxFrames * FrameBytes);
  end;

  Inc(FDecoded, MaxFrames);
  FBlockOffset := 0;

  if (FSampleCount <> 0) and (FDecoded > FSampleCount) then
    raise EReadError.Create('FLAC sample count differs from STREAMINFO');
end;

function tflacdecoder.getinfo: ttuneinfo;
begin
  Result := FInfo;
end;

procedure tflacdecoder.selecttrack(index: integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('FLAC track index');
  FOffset := FStart;
  FBlock := nil;
  FBlockOffset := 0;
  FDecoded := 0;
end;

function TFLACDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  FrameBytes: Integer;
  Count: Int64;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  FrameBytes := FInfo.Channels * SizeOf(SmallInt);

  while Result < Frames do
  begin
    if FBlockOffset = Length(FBlock) then
    begin
      // Конец файла — зацикливаем
      if FOffset >= Length(FData) then
      begin
        SelectTrack(0);
        DecodeBlock; // подготовить первый блок
        if Length(FBlock) = 0 then
          Break; // пустой файл — защита от вечного цикла
        Continue;
      end;
      DecodeBlock;
    end;

    Count := Min(Frames - Result, (Length(FBlock) - FBlockOffset) div FrameBytes);
    if Count <= 0 then
      Continue;

    Move(FBlock[FBlockOffset], Samples[Result * FInfo.Channels], Count * FrameBytes);
    Inc(FBlockOffset, Count * FrameBytes);
    Inc(Result, Count);
  end;
end;

// Поиск валидного FLAC-кадра (sync + CRC-8 заголовка) в диапазоне [From, To).
// Возвращает позицию первого валидного кадра или -1.
function TFLACDecoder.FindSync(From, ToPos: Integer): Integer;
var
  P: Integer;
begin
  Result := -1;
  P := From;
  while P < ToPos - 1 do
  begin
    while (P < ToPos - 1) and
          not ((FData[P] = $FF) and ((FData[P + 1] and $FE) = $F8)) do
      Inc(P);
    if P >= ToPos - 1 then
      Exit;
    if ValidateFLACHeaderCRC(FData, P) then
      Exit(P);
    Inc(P);
  end;
end;

function TFLACDecoder.SeekTo(Seconds: Double): Double;
var
  TargetFrames, ConsumedFrames, Step, TargetBytes: Int64;
  FrameBytes, P, Consumed, BlockFrames: Integer;
  BaseSample: Int64;
  SyncOk: Boolean;
  HeaderBlock: TBytes;
begin
  ValidateSeekSeconds(Seconds);
  if FInfo.SampleRate <= 0 then
  begin
    Result := 0;
    Exit;
  end;

  TargetFrames := Round(Seconds * FInfo.SampleRate);
  if FSampleCount > 0 then
    TargetFrames := TargetFrames mod FSampleCount;
  if TargetFrames < 0 then
    TargetFrames := 0;

  FrameBytes := FInfo.Channels * SizeOf(SmallInt);
  SyncOk := False;
  BaseSample := 0;

  // === БЫСТРЫЙ ПРЫЖОК по пропорциональной оценке ===
  if (FSampleCount > 0) and (TargetFrames > 0) and (Length(FData) > FStart + 4) then
  begin
    TargetBytes := FStart + Int64(Length(FData) - FStart) * TargetFrames div FSampleCount;

    // Ищем sync вперёд от оценки, максимум 256 КБ
    P := FindSync(Integer(TargetBytes), Min(Length(FData), Integer(TargetBytes) + 256 * 1024));
    if P < 0 then
      // не нашли вперёд — ищем назад
      P := FindSync(Max(FStart, Integer(TargetBytes) - 256 * 1024), Integer(TargetBytes));

    if P >= 0 then
    begin
      // Сброс состояния без потери FData
      FOffset := P;
      FBlock := nil;
      FBlockOffset := 0;
      FDecoded := 0;

      // Пробуем декодировать первый кадр
      try
        HeaderBlock := DecodeFLACFrame(FData, FOffset, FInfo.Channels, FDepth, FInfo.SampleRate, Consumed);
      except
        on E: Exception do
        begin
          // CRC-8 прошёл, но кадр всё равно плохой — крайне редко.
          // Откатываемся к последовательной перемотке.
          SelectTrack(0);
          HeaderBlock := nil;
          Consumed := 0;
        end;
      end;

      if Length(HeaderBlock) > 0 then
      begin
        // Оценка позиции в сэмплах по байтам
        BaseSample := Int64(FSampleCount) * (P - FStart) div (Length(FData) - FStart);
        // Первый декодированный кадр уже «позади» — учтём его
        BlockFrames := Length(HeaderBlock) div FrameBytes;
        Inc(BaseSample, BlockFrames);
        Inc(FOffset, Consumed);
        SyncOk := True;
      end;
    end;
  end;

  if not SyncOk then
  begin
    SelectTrack(0);
    BaseSample := 0;
  end;

  // === ДОКОРРЕКЦИЯ: декодируем до TargetFrames ===
  ConsumedFrames := BaseSample;
  FDecoded := BaseSample;
  FBlock := nil;
  FBlockOffset := 0;

  while ConsumedFrames < TargetFrames do
  begin
    if FBlockOffset = Length(FBlock) then
    begin
      if FOffset >= Length(FData) then
        Break;
      try
        DecodeBlock;
      except
        on E: Exception do
          Break; // повреждённый кадр — прекращаем
      end;
      if Length(FBlock) = 0 then
        Break;
    end;

    Step := Min(Int64((Length(FBlock) - FBlockOffset) div FrameBytes),
                TargetFrames - ConsumedFrames);
    if Step <= 0 then
      Break;

    Inc(FBlockOffset, Step * FrameBytes);
    Inc(ConsumedFrames, Step);
  end;

  FDecoded := ConsumedFrames;
  Result := ConsumedFrames / FInfo.SampleRate;
end;

function OpenFLAC(const Data: TBytes): ITuneDecoder;
begin
  Result := TFLACDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.flac', 'FLAC mono / stereo', OpenFLAC);

end.
