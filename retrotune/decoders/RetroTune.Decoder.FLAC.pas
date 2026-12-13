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
  TFlacSeekPoint = record
    SampleNumber: Int64;
    StreamOffset: Int64;
    FrameSamples: Word;
  end;

  TFLACDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FData, FBlock: TBytes;
    FInfo: TTuneInfo;
    FStart, FOffset, FBlockOffset, FDepth: Integer;
    FSampleCount, FDecoded: Int64;
    FSeekTable: TArray<TFlacSeekPoint>;
    procedure DecodeBlock;
    function FindSync(From, ToPos: Integer): Integer;
    function IsValidFrameAt(Offset: Integer): Boolean;
    function SkipCorruptFrame: Boolean;
  public
    constructor Create(const Data: TBytes);
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TFLACDecoder.Create(const Data: TBytes);
var
  Last: Boolean;
  Size, BlockType: Integer;
  I: Integer;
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
    BlockType := Data[FStart] and $7F;
    Size := (Integer(Data[FStart + 1]) shl 16) or (Integer(Data[FStart + 2]) shl 8) or Data[FStart + 3];
    Inc(FStart, 4);

    if BlockType = 3 then
    begin
      SetLength(FSeekTable, Size div 18);
      for I := 0 to High(FSeekTable) do
      begin
        FSeekTable[I].SampleNumber := (Int64(Data[FStart + I * 18]) shl 56) or (Int64(Data[FStart + I * 18 + 1]) shl 48) or
                                      (Int64(Data[FStart + I * 18 + 2]) shl 40) or (Int64(Data[FStart + I * 18 + 3]) shl 32) or
                                      (Int64(Data[FStart + I * 18 + 4]) shl 24) or (Int64(Data[FStart + I * 18 + 5]) shl 16) or
                                      (Int64(Data[FStart + I * 18 + 6]) shl 8) or Int64(Data[FStart + I * 18 + 7]);
        FSeekTable[I].StreamOffset := (Int64(Data[FStart + I * 18 + 8]) shl 56) or (Int64(Data[FStart + I * 18 + 9]) shl 48) or
                                      (Int64(Data[FStart + I * 18 + 10]) shl 40) or (Int64(Data[FStart + I * 18 + 11]) shl 32) or
                                      (Int64(Data[FStart + I * 18 + 12]) shl 24) or (Int64(Data[FStart + I * 18 + 13]) shl 16) or
                                      (Int64(Data[FStart + I * 18 + 14]) shl 8) or Int64(Data[FStart + I * 18 + 15]);
        FSeekTable[I].FrameSamples := (Word(Data[FStart + I * 18 + 16]) shl 8) or Data[FStart + I * 18 + 17];
      end;
    end;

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
  try
    DecodeBlock;
  except
    on E: Exception do
    begin
      FBlock := nil;
      FBlockOffset := 0;
      if not SkipCorruptFrame then
        FOffset := Length(FData);
    end;
  end;
end;

procedure TFLACDecoder.DecodeBlock;
var
  Consumed, MaxFrames, BlockFrames, FrameBytes: Integer;
begin
  if FOffset >= Length(FData) then
    raise EReadError.Create('FLAC: offset beyond data');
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
    if MaxFrames < 0 then MaxFrames := 0;
    if MaxFrames < BlockFrames then
      SetLength(FBlock, MaxFrames * FrameBytes);
  end;

  Inc(FDecoded, MaxFrames);
  FBlockOffset := 0;

  if (FSampleCount <> 0) and (FDecoded > FSampleCount) then
    raise EReadError.Create('FLAC sample count differs from STREAMINFO');
end;

function TFLACDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TFLACDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('FLAC track index');
  FOffset := FStart;
  FBlock := nil;
  FBlockOffset := 0;
  FDecoded := 0;
end;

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
    if P >= ToPos - 1 then Exit;
    if ValidateFLACHeaderCRC(FData, P) then Exit(P);
    Inc(P);
  end;
end;

function TFLACDecoder.IsValidFrameAt(Offset: Integer): Boolean;
var
  Consumed, NextConsumed: Integer;
  TmpBlock, NextBlock: TBytes;
begin
  Result := False;
  try
    TmpBlock := DecodeFLACFrame(FData, Offset, FInfo.Channels, FDepth, FInfo.SampleRate, Consumed);
  except
    Exit;
  end;
  if Length(TmpBlock) = 0 then Exit;
  if Offset + Consumed >= Length(FData) then Exit(True);

  try
    NextBlock := DecodeFLACFrame(FData, Offset + Consumed, FInfo.Channels, FDepth, FInfo.SampleRate, NextConsumed);
  except
    Exit;
  end;
  Result := Length(NextBlock) > 0;
end;

function TFLACDecoder.SkipCorruptFrame: Boolean;
var
  P, Consumed, SavedOffset, SearchEnd: Integer;
  TmpBlock: TBytes;
begin
  Result := False;
  SavedOffset := FOffset;
  SearchEnd := Min(Length(FData), SavedOffset + 2024 * 2024);
  P := FindSync(SavedOffset + 1, SearchEnd);

  while P >= 0 do
  begin
    if IsValidFrameAt(P) then
    begin
      try
        TmpBlock := DecodeFLACFrame(FData, P, FInfo.Channels, FDepth, FInfo.SampleRate, Consumed);
        if Length(TmpBlock) > 0 then
        begin
          FOffset := P + Consumed;
          FBlock := TmpBlock;
          FBlockOffset := 0;
          Exit(True);
        end;
      except
      end;
    end;
    P := FindSync(P + 1, SearchEnd);
  end;

  FOffset := Length(FData);
  FBlock := nil;
  FBlockOffset := 0;
end;

function TFLACDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  FrameBytes: Integer;
  Count: Int64;
  Guard: Integer;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  FrameBytes := FInfo.Channels * SizeOf(SmallInt);
  Guard := 0;

  while Result < Frames do
  begin
    Inc(Guard);
    if Guard > 1000 then
    begin
      FOffset := Length(FData);
      Break;
    end;

    if FBlockOffset = Length(FBlock) then
    begin
      if FOffset >= Length(FData) then
      begin
        SelectTrack(0);
        try
          DecodeBlock;
        except
          on E: Exception do
          begin
            FBlock := nil;
            FBlockOffset := 0;
            if not SkipCorruptFrame then
            begin
              FOffset := Length(FData);
              Break;
            end;
            Continue;
          end;
        end;
        if Length(FBlock) = 0 then Break;
        Continue;
      end;

      try
        DecodeBlock;
      except
        on E: Exception do
        begin
          FBlock := nil;
          FBlockOffset := 0;
          if not SkipCorruptFrame then
          begin
            FOffset := Length(FData);
            Continue;
          end;
        end;
      end;
    end;

    if Length(FBlock) = 0 then Continue;

    Count := Min(Frames - Result, (Length(FBlock) - FBlockOffset) div FrameBytes);
    if Count <= 0 then Break;

    Move(FBlock[FBlockOffset], Samples[Result * FInfo.Channels], Count * FrameBytes);
    Inc(FBlockOffset, Count * FrameBytes);
    Inc(Result, Count);
  end;
end;

// === ИСПРАВЛЕННАЯ ВЕРСИЯ SEEKTO ===
function TFLACDecoder.SeekTo(Seconds: Double): Double;
var
  TargetFrames, Step: Int64;
  FrameBytes: Integer;
  BestOffset, BestSample: Int64;
  I, Guard: Integer;
  FoundInSeekTable: Boolean;
begin
  ValidateSeekSeconds(Seconds);
  if FInfo.SampleRate <= 0 then
  begin
    Result := 0;
    Exit;
  end;

  TargetFrames := Round(Seconds * FInfo.SampleRate);
  if (FSampleCount > 0) and (TargetFrames >= FSampleCount) then
    TargetFrames := FSampleCount - 1;
  if TargetFrames < 0 then
    TargetFrames := 0;

  FrameBytes := FInfo.Channels * SizeOf(SmallInt);
  BestOffset := FStart;
  BestSample := 0;
  FoundInSeekTable := False;

  // 1. Используем SEEKTABLE (идеальная точность, как в CUE)
  if Length(FSeekTable) > 0 then
  begin
    for I := 0 to High(FSeekTable) do
    begin
      if (FSeekTable[I].SampleNumber <> $FFFFFFFFFFFFFFFF) and
         (FSeekTable[I].SampleNumber <= TargetFrames) then
      begin
        BestOffset := FStart + FSeekTable[I].StreamOffset;
        BestSample := FSeekTable[I].SampleNumber;
        FoundInSeekTable := True;
      end
      else
        Break; // Таблица отсортирована, дальше искать нет смысла
    end;
  end;

  // 2. Фолбэк: Линейная аппроксимация (если нет SEEKTABLE)
  if not FoundInSeekTable and (FSampleCount > 0) and (TargetFrames > 0) and (Length(FData) > FStart + 4) then
  begin
    BestOffset := FStart + Int64(Length(FData) - FStart) * TargetFrames div FSampleCount;
    // КЛЮЧЕВОЕ ИСПРАВЛЕНИЕ: Оцениваем номер сэмпла пропорционально байтовому смещению.
    // Это предотвращает попытку "домотать" миллионы сэмплов при ошибке VBR.
    BestSample := Int64(FSampleCount) * (BestOffset - FStart) div (Length(FData) - FStart);
  end;

  // Ограничиваем смещение допустимыми пределами
  if BestOffset < FStart then BestOffset := FStart;
  if BestOffset > Length(FData) - 4 then BestOffset := Length(FData) - 4;

  // 3. Поиск синхронизации
  // Сначала ищем ВПЕРЁД (предпочтительно, чтобы не уйти в прошлое при VBR)
  FOffset := FindSync(Integer(BestOffset), Min(Length(FData), Integer(BestOffset) + 131072));

  if FOffset < 0 then
  begin
    // Если вперёд не нашли (например, уперлись в EOF или паддинг), ищем НАЗАД
    FOffset := FindSync(Max(FStart, Integer(BestOffset) - 262144), Integer(BestOffset));
    if FOffset >= 0 then
    begin
      // Корректируем оценку сэмпла для новой, более ранней позиции
      BestSample := Int64(FSampleCount) * (FOffset - FStart) div (Length(FData) - FStart);
    end;
  end;

  if FOffset < 0 then
  begin
    // Полный провал: начинаем с начала файла
    SelectTrack(0);
    FDecoded := 0;
  end
  else
  begin
    FDecoded := BestSample;
  end;

  // 4. Декодируем вперёд до точного TargetFrames
  FBlock := nil;
  FBlockOffset := 0;
  Guard := 0;

  while FDecoded < TargetFrames do
  begin
    Inc(Guard);
    if Guard > 50000 then Break; // Защита от зависания

    if FBlockOffset = Length(FBlock) then
    begin
      if FOffset >= Length(FData) then Break;
      try
        DecodeBlock;
      except
        if not SkipCorruptFrame then Break;
      end;
      if Length(FBlock) = 0 then
      begin
        if FOffset >= Length(FData) then Break;
        Continue;
      end;
    end;

    Step := Min(Int64((Length(FBlock) - FBlockOffset) div FrameBytes), TargetFrames - FDecoded);
    if Step <= 0 then Break;

    Inc(FBlockOffset, Step * FrameBytes);
    Inc(FDecoded, Step);
  end;

  Result := FDecoded / FInfo.SampleRate;
end;

function OpenFLAC(const Data: TBytes): ITuneDecoder;
begin
  Result := TFLACDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.flac', 'FLAC mono / stereo', OpenFLAC);

end.
