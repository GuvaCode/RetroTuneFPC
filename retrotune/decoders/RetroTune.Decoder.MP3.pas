unit RetroTune.Decoder.MP3;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder;

function IsMP3Audio(const Data: TBytes): Boolean;

function OpenMP3(const Data: TBytes): ITuneDecoder;

implementation

uses
  Math, Generics.Collections, Audio.MP3.Types,
  Audio.MP3.Metadata, Audio.MP3.Frame, Audio.MP3.BitStream, Audio.MP3.Layer3;

type
  TMP3Decoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FData, FReservoir: TBytes;
    FOffsets: TArray<Integer>;
    FDecoder: TMP3Layer3Decoder;
    FPCM: TArray<SmallInt>;
    FFrameIndex, FBlockOffset, FSamplesPerFrame, FStartTrim, FSkip: Integer;
    FLength, FPosition: Int64;
    procedure DecodeNext;

  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;

    //function SeekFrame(Frame: Int64; const Cancelled: TFunc<Boolean>): Int64;
    function SeekTo(Seconds: Double): Double;
  end;

function Tag(const Data: TBytes; Offset, Limit: Integer; const Name: AnsiString): Boolean;
begin
  Result := (Offset >= 0) and (Offset <= Limit - Length(Name)) and
    CompareMem(@Data[Offset], @Name[1], Length(Name));
end;

function FrameAt(const Data: TBytes; Offset, Limit: Integer; out Header: TMP3FrameHeader): Boolean;
begin
  Result := (Offset <= Limit - 4) and TMP3FrameParser.ParseHeader(Data, Offset, Header) and
    (Header.FrameSize <= Limit - Offset) and (Header.FrameSize >= 4 + 2 * Ord(HDR_IS_CRC(Header.hdr)) +
    TMP3FrameParser.SideInfoSize(Header));
end;

function SameFormat(const A, B: TMP3FrameHeader): Boolean;
begin
  Result := (A.Version = B.Version) and (A.SampleRate = B.SampleRate) and (A.Channels = B.Channels);
end;

function FindFirstFrame(const Data: TBytes; Start, Limit: Integer; out Header: TMP3FrameHeader): Integer;
const
  MaxLeadingJunk = 64 * 1024;
var
  Offset, Next, Tail: Integer;
  Following: TMP3FrameHeader;
begin
  for Offset := Start to Min(Limit - 4, Start + MaxLeadingJunk) do
  begin
    if (Data[Offset] <> $FF) or not FrameAt(Data, Offset, Limit, Header) then
      Continue;
    Next := Offset + Header.FrameSize;

    if (Next = Limit) or (FrameAt(Data, Next, Limit, Following) and SameFormat(Header, Following)) then
      Exit(Offset);
    // Some games occupy a fixed-size buffer with padding after their clip.
    if Data[Next] = 0 then
    begin
      Tail := Next;
      while (Tail < Limit) and (Data[Tail] = 0) do
        Inc(Tail);
      if Tail = Limit then
        Exit(Offset);
    end;
  end;
  Result := -1;
end;

function IsMP3Audio(const Data: TBytes): Boolean;
var Metadata: TMP3Metadata;
    Header: TMP3FrameHeader;
begin
  Metadata := ReadMP3Metadata(Data);

  Result := FindFirstFrame(Data, Metadata.AudioOffset, Metadata.AudioEnd, Header) >= 0;
end;

function ReadBE32(const Data: TBytes; Offset: Integer): Cardinal;
begin
  Result := (Cardinal(Data[Offset]) shl 24) or (Cardinal(Data[Offset + 1]) shl 16) or
    (Cardinal(Data[Offset + 2]) shl 8) or Data[Offset + 3];
end;

function SeekHeader(const Data: TBytes; Offset: Integer; const Header: TMP3FrameHeader; out FrameCount, Delay, Padding: Integer): Boolean;
var Limit, At: Integer;
    Flags: Cardinal;
begin
  FrameCount := 0;
  Delay := 0;
  Padding := 0;
  Limit := Offset + Header.FrameSize;
  // Xing/Info is part of an ancillary metadata frame, outside the audio.
  At := Offset + 4 + TMP3FrameParser.SideInfoSize(Header);
  if not (Tag(Data, At, Limit, 'Xing') or Tag(Data, At, Limit, 'Info')) then
    Exit(Tag(Data, Offset + 36, Limit, 'VBRI'));
  Result := True;
  Inc(At, 4);
  if At > Limit - 4 then
    Exit;
  Flags := ReadBE32(Data, At);
  Inc(At, 4);
  if (Flags and 1) <> 0 then
  begin
    if (At > Limit - 4) or (ReadBE32(Data, At) > Cardinal(MaxInt)) then
      Exit;
    FrameCount := Integer(ReadBE32(Data, At));
    Inc(At, 4);
  end;
  Inc(At, 4 * Ord((Flags and 2) <> 0) + 100 * Ord((Flags and 4) <> 0) + 4 * Ord((Flags and 8) <> 0));
  if (At <= Limit - 24) and (Tag(Data, At, Limit, 'LAME') or Tag(Data, At, Limit, 'Lavc') or
    Tag(Data, At, Limit, 'Lavf')) then
  begin
    Delay := (Integer(Data[At + 21]) shl 4) or (Data[At + 22] shr 4);
    Padding := ((Data[At + 22] and $0F) shl 8) or Data[At + 23];
  end;
end;

function OpenMP3(const Data: TBytes): ITuneDecoder;
begin
  Result := TMP3Decoder.Create(Data);
end;

constructor TMP3Decoder.create(const data: tbytes);
var Metadata: TMP3Metadata;
    At, Index: Integer;
    Offsets: TList<Integer>;
const
  DecoderDelay = 529;
var
  First, Header: TMP3FrameHeader;
  Count, Delay, Padding: Integer;
  Field: TMP3TextFrame;
begin
  inherited Create;
  Metadata := ReadMP3Metadata(Data);
  At := FindFirstFrame(Data, Metadata.AudioOffset, Metadata.AudioEnd, First);
  if At < 0 then
    raise EArgumentException.Create('MPEG Layer III audio was not found');
  if SeekHeader(Data, At, First, Count, Delay, Padding) then
    Inc(At, First.FrameSize);
  Offsets := TList<Integer>.Create;
  try
    while FrameAt(Data, At, Metadata.AudioEnd, Header) do
    begin
      if not SameFormat(First, Header) then
        raise EArgumentException.Create('MP3 format changes within the stream');
      Offsets.Add(At);
      Inc(At, Header.FrameSize);
    end;
    FOffsets := Offsets.ToArray;
  finally
    Offsets.Free;
  end;
  if Length(FOffsets) = 0 then
    raise EArgumentException.Create('MP3 has no complete audio frames');

  FData := Data;
  FSamplesPerFrame := 576 * (1 + Ord(First.Version = 3));
  FLength := Int64(Length(FOffsets)) * FSamplesPerFrame;
  if (Count = Length(FOffsets)) and ((Delay <> 0) or (Padding <> 0)) and
    (Delay + DecoderDelay + Max(0, Padding - DecoderDelay) < FLength) then
  begin
    FStartTrim := Delay + DecoderDelay;
    Dec(FLength, FStartTrim + Max(0, Padding - DecoderDelay));
  end;
  FInfo.FormatName := 'MP3';
  FInfo.SampleRate := First.SampleRate;
  FInfo.Channels := First.Channels;
  FInfo.TrackCount := 1;
  FInfo.TrackDurations := [FLength / FInfo.SampleRate];
  for Field in Metadata.TextFrames do
    if Field.Id = 'TIT2' then
      FInfo.Title := Field.Text
    else if Field.Id = 'TPE1' then
      FInfo.Artist := Field.Text
    else if Field.Id = 'TCOP' then
      FInfo.CopyrightText := Field.Text
    else if (Field.Id = 'TDRC') or (Field.Id = 'TYER') then
    begin
      Index := Length(FInfo.Metadata);
      SetLength(FInfo.Metadata, Index + 1);
      FInfo.Metadata[Index].Name := Field.Id;
      FInfo.Metadata[Index].Value := Field.Text;
    end;
  SelectTrack(0);
end;

destructor TMP3Decoder.destroy;
begin
  FDecoder.Free;
  inherited;
end;

function TMP3Decoder.getinfo: ttuneinfo;
begin
  Result := FInfo;
end;

procedure TMP3Decoder.selecttrack(index: integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('MP3 track index');
  FreeAndNil(FDecoder);
  FDecoder := TMP3Layer3Decoder.Create;
  FFrameIndex := 0;
  FPosition := 0;
  FBlockOffset := 0;
  FSkip := FStartTrim;
  FPCM := nil;
  FReservoir := nil;
end;

function ToPCM(Value: Single): SmallInt;
begin
  if IsNan(Value) then
    Exit(0);
  Result := Round(EnsureRange(Value * 32768.0, -32768.0, 32767.0));
end;

procedure TMP3Decoder.decodenext;
const
  MaxReservoir = 511;
var
  Header: TMP3FrameHeader;
  Side: TMP3SideInfo;
  Left, Right: TArray<Single>;
  Start, At, SideSize, RequiredBits, Granule, Channel, I: Integer;
  Bits: TMP3BitStream;
  Valid: Boolean;
  Main, Payload: TBytes;
begin
  Start := FOffsets[FFrameIndex];
  Inc(FFrameIndex);
  if not TMP3FrameParser.ParseHeader(FData, Start, Header) then
    raise EArgumentException.Create('MP3 frame index is invalid');
  At := Start + 4 + 2 * Ord(HDR_IS_CRC(Header.hdr));
  SideSize := TMP3FrameParser.SideInfoSize(Header);
  Bits := TMP3BitStream.Create(Copy(FData, At, SideSize));

  try
    Valid := TMP3FrameParser.ParseSideInfo(Bits, Header, Side);
  finally
    Bits.Free;
  end;
  Inc(At, SideSize);
  Main := Copy(FData, At, Start + Header.FrameSize - At);
  if Valid and (Side.MainDataBegin <= Length(FReservoir)) then
  begin
    RequiredBits := 0;
    for Granule := 0 to Ord(Header.Version = 3) do
      for Channel := 0 to Header.Channels - 1 do
        Inc(RequiredBits, Side.Granules[Granule, Channel].Part2_3_Length);
    if RequiredBits <= (Side.MainDataBegin + Length(Main)) * 8 then
    begin
      Payload := Copy(FReservoir, Length(FReservoir) - Side.MainDataBegin, Side.MainDataBegin) + Main;
      SetLength(Payload, Length(Payload) + 16);
      FDecoder.DecodeFrame(Header, Side, Payload, 0, Left, Right);
    end;
  end;
  FReservoir := FReservoir + Main;
  if Length(FReservoir) > MaxReservoir then
    FReservoir := Copy(FReservoir, Length(FReservoir) - MaxReservoir, MaxReservoir);

  // A clip cut at a frame boundary may begin without its bit reservoir.
  // Keep its timeline until enough complete frames have arrived.
  SetLength(FPCM, FSamplesPerFrame * Header.Channels);
  if (Length(Left) = FSamplesPerFrame) and ((Header.Channels = 1) or (Length(Right) = FSamplesPerFrame)) then
    for I := 0 to FSamplesPerFrame - 1 do
    begin
      FPCM[I * Header.Channels] := ToPCM(Left[I]);
      if Header.Channels = 2 then
        FPCM[I * 2 + 1] := ToPCM(Right[I]);
    end
  else
    FillChar(FPCM[0], Length(FPCM) * SizeOf(SmallInt), 0);
  FBlockOffset := Min(FSkip, FSamplesPerFrame);
  Dec(FSkip, FBlockOffset);
end;

function TMP3Decoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  Produced: Integer;
  Count, RemainingInTrack: Int64;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  Produced := 0;

  while Produced < Frames do
  begin
    // 1. Если достигли конца трека, зацикливаем его (сбрасывает FPCM в nil)
    if FPosition >= FLength then
      SelectTrack(0);

    // 2. ВАЖНО: Декодируем следующий фрейм, если текущий блок исчерпан
    // ИЛИ если FPCM пуст (например, сразу после SelectTrack)
    if (Length(FPCM) = 0) or (FBlockOffset >= FSamplesPerFrame) then
    begin
      if FFrameIndex >= Length(FOffsets) then
        Break; // Достигли конца файла

      DecodeNext;

      // Если после декодирования блок всё ещё пуст или исчерпан, переходим к следующей итерации
      if (Length(FPCM) = 0) or (FBlockOffset >= FSamplesPerFrame) then
        Continue;
    end;

    // 3. Вычисляем, сколько сэмплов мы можем скопировать за этот проход
    Count := Min(Int64(Frames - Produced), Int64(FSamplesPerFrame - FBlockOffset));

    // Не позволяем FPosition превысить FLength внутри одного блока
    RemainingInTrack := FLength - FPosition;
    if Count > RemainingInTrack then
      Count := RemainingInTrack;

    // 4. Абсолютно безопасная проверка перед Move (защита от любых аномалий)
    if Count <= 0 then
    begin
      SelectTrack(0);
      Continue;
    end;

    // Дополнительная защита: убедимся, что мы не читаем за пределами FPCM
    if (FBlockOffset * FInfo.Channels) + (Count * FInfo.Channels) > Length(FPCM) then
    begin
      Count := (Length(FPCM) div FInfo.Channels) - FBlockOffset;
      if Count <= 0 then
      begin
        SelectTrack(0);
        Continue;
      end;
    end;

    // 5. Копируем данные в выходной буфер
    Move(FPCM[FBlockOffset * FInfo.Channels], Samples[Produced * FInfo.Channels],
      Count * FInfo.Channels * SizeOf(SmallInt));

    Inc(FBlockOffset, Count);
    Inc(Produced, Count);
    Inc(FPosition, Count);
  end;

  Result := Produced;
end;


function TMP3Decoder.SeekTo(Seconds: Double): Double;
var
  TargetFrame: Int64;
  Buffer: array[0..4095] of SmallInt;
  BatchFrames: Integer;
  SeekStartFrame: Int64;
begin
  ValidateSeekSeconds(Seconds);

  // 1. Вычисляем целевую позицию в сэмплах (с поддержкой зацикливания)
  TargetFrame := Round(Seconds * FInfo.SampleRate);
  if FLength > 0 then
    TargetFrame := TargetFrame mod FLength;
  TargetFrame := EnsureRange(TargetFrame, Int64(0), FLength);

  // 2. Откатываемся на 3 фрейма назад для безопасного заполнения битового резервуара
  //    (защита от хрипа при декодировании с произвольной позиции)
  SeekStartFrame := TargetFrame - 3 * Int64(FSamplesPerFrame);
  if SeekStartFrame < 0 then
    SeekStartFrame := 0;

  // 3. Если цель находится до текущей позиции — полный сброс в начало
  if SeekStartFrame < FPosition then
    SelectTrack(0);

  // После перемотки стартовый trim энкодера (LAME delay) больше не нужен
  FSkip := 0;

  // 4. "Тихий" рендер до целевой позиции (используем ваш проверенный подход)
  //    Buffer на 4096 элементов = 2048 фреймов для стерео = вписывается в лимит ValidateRender
  while FPosition < TargetFrame do
  begin
    // Размер батча в ФРЕЙМАХ (не сэмплах!)
    BatchFrames := 2048;
    if (TargetFrame - FPosition) div FInfo.Channels < BatchFrames then
      BatchFrames := (TargetFrame - FPosition) div FInfo.Channels;

    if BatchFrames <= 0 then
      Break;

    Render(Buffer, BatchFrames);
  end;

  Result := FPosition / FInfo.SampleRate;
end;


 initialization
TTuneDecoders.RegisterFormat('.mp3', 'MPEG Layer III', OpenMP3);

end.

