unit RetroTune.Decoder.SPC;
{$mode Delphi}{$H+}

interface

uses
  SysUtils, RetroTune.Decoder, SNES.SPC;

type
  TSPCDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FData: TBytes;
    FSPC: TSnesSPC;
    FRead, FCount: Integer;
    FPosition, FFadeStart, FEndFrame: Int64;
    FReady: Boolean;

    procedure ReadTags(const Data: TBytes);
    procedure FastForward(Frames: Int64);
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function CreateSPC(const Data: TBytes): ITuneDecoder;

implementation

uses
  RetroTune.Binary, Math;

const
  SPCSampleRate = 32000;
  ID666TicksPerSecond = 64000;
  SPCBaseSize = $10200;
  MaxTimingTicks = 383999999;

function ReadDecimalField(const Data: TBytes; Offset, Count: Integer): Integer;
var
  Value: string;
  Digit: Char;
begin
  Value := TextField(Data, Offset, Count);
  if Value = '' then
    Exit(-1);
  Result := 0;
  for Digit in Value do
  begin
    if not CharInSet(Digit, ['0'..'9']) then
      Exit(-1);
    Result := Result * 10 + Ord(Digit) - Ord('0');
  end;
end;

procedure ReadExtendedTiming(const Data: TBytes; var PlayTicks, FadeTicks: Int64);
var
  Intro, LoopLength, Ending, Fade, LoopCount, Offset, PayloadSize, ChunkEnd, Ticks: Integer;
  ChunkSize: Cardinal;
  ID, ItemType: Byte;
  Value: Word;
  Total: Int64;
begin
  if (Length(Data) < SPCBaseSize + 8) or (LE32(Data, SPCBaseSize) <> $36646978) then
    Exit;
  Offset := SPCBaseSize + 8;
  ChunkSize := LE32(Data, SPCBaseSize + 4);
  if ChunkSize > Cardinal(Length(Data) - Offset) then
    Exit;
  ChunkEnd := Offset + Integer(ChunkSize);
  Intro := 0;
  LoopLength := 0;
  Ending := 0;
  Fade := -1;
  LoopCount := 1;
  while Offset < ChunkEnd do
  begin
    if ChunkEnd - Offset < 4 then
      Exit;
    ID := Data[Offset];
    ItemType := Data[Offset + 1];
    Value := LE16(Data, Offset + 2);
    Inc(Offset, 4);
    if ItemType = 0 then
    begin
      if (ID = $35) and (Value <= High(Byte)) then
        LoopCount := Value;
      Continue;
    end;
    PayloadSize := (Integer(Value) + 3) and not 3;
    if PayloadSize > ChunkEnd - Offset then
      Exit;
    if (ItemType = 4) and (Value = 4) then
    begin
      Ticks := Integer(LE32(Data, Offset));
      case ID of
        $30: Intro := Ticks;
        $31: LoopLength := Ticks;
        $32: Ending := Ticks;
        $33: Fade := Ticks;
      end;
    end;
    Inc(Offset, PayloadSize);
  end;
  Total := Int64(Intro) + Int64(LoopLength) * LoopCount + Ending;
  if (Intro >= 0) and (LoopLength >= 0) and (Total > 0) and (Total <= MaxTimingTicks) then
    PlayTicks := Total;
  if (Fade >= 0) and (Fade <= MaxTimingTicks) then
    FadeTicks := Fade;
end;

procedure TSPCDecoder.ReadTags(const Data: TBytes);
var
  PlayTicks, FadeTicks, PlaySeconds, FadeMilliseconds: Int64;
  TextTag, TextDate, TextFadeField: Boolean;
begin
  PlayTicks := 0;
  FadeTicks := 0;
  if Data[$23] = $1A then
  begin
    FInfo.Title := TextField(Data, $2E, 32);
    FInfo.CopyrightText := TextField(Data, $4E, 32);
    PlaySeconds := ReadDecimalField(Data, $A9, 3);
    FadeMilliseconds := ReadDecimalField(Data, $AC, 5);

    TextDate := (Data[$9E] in [Ord('0')..Ord('9')]) and
      ((Data[$9F] = Ord('/')) or (Data[$A0] = Ord('/')) or (Data[$A2] in [Ord('/'), Ord('-')]));
    TextFadeField := (Data[$B0] in [0, Ord(' '), Ord('0')..Ord('9')]) and
      ((FadeMilliseconds >= 0) or ((Data[$B0] = 0) and (Data[$B1] <> 0)));
    TextTag := TextDate or (Data[$D2] in [Ord('0')..Ord('9')]) or
      ((PlaySeconds >= 0) and ((Data[$AA] in [Ord('0')..Ord('9')]) or TextFadeField));

    if TextTag then
      FInfo.Artist := TextField(Data, $B1, 32)
    else
    begin
      FInfo.Artist := TextField(Data, $B0, 32);
      PlaySeconds := LE16(Data, $A9) or (Integer(Data[$AB]) shl 16);
      FadeMilliseconds := LE32(Data, $AC);
    end;

    if (PlaySeconds > 0) and (PlaySeconds <= MaxTimingTicks div ID666TicksPerSecond) then
      PlayTicks := PlaySeconds * ID666TicksPerSecond;
    if (FadeMilliseconds > 0) and (FadeMilliseconds <= MaxTimingTicks div (ID666TicksPerSecond div 1000)) then
      FadeTicks := FadeMilliseconds * (ID666TicksPerSecond div 1000);
  end;

  ReadExtendedTiming(Data, PlayTicks, FadeTicks);
  if PlayTicks > 0 then
  begin
    FFadeStart := (PlayTicks * SPCSampleRate + ID666TicksPerSecond - 1) div ID666TicksPerSecond;
    FEndFrame := ((PlayTicks + FadeTicks) * SPCSampleRate + ID666TicksPerSecond - 1) div ID666TicksPerSecond;
    FInfo.TrackDurations := [FEndFrame / SPCSampleRate];
  end;
end;

constructor TSPCDecoder.Create(const Data: TBytes);
begin
  inherited Create;
  RequireBytes(Data, 0, SPCBaseSize);
  if TEncoding.ASCII.GetString(Data, 0, 33) <> 'SNES-SPC700 Sound File Data v0.30' then
    raise EArgumentException.Create('Invalid SPC signature');
  if (Data[$21] <> $1A) or (Data[$22] <> $1A) then
    raise EArgumentException.Create('Invalid SPC header');

  FData := Copy(Data);
  FInfo.FormatName := 'SPC';
  FInfo.Details := 'SNES SPC700 / DSP';
  FInfo.TrackCount := 1;
  FInfo.SampleRate := SPCSampleRate;
  FInfo.Channels := 2;

  ReadTags(Data);
  FSPC := TSnesSPC.Create;
end;

destructor TSPCDecoder.Destroy;
begin
  FSPC.Free;
  inherited;
end;

function TSPCDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TSPCDecoder.SelectTrack(Index: Integer);
var
  J: Integer;
  DSPAddress: Byte;
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('Invalid SPC track');

  FSPC.Reset;
  Move(FData[$100], FSPC.State.RAM[0], $10000);
  Move(FData[$10100], FSPC.State.DSP[0], $80);
  FSPC.State.PC := LE16(FData, $25);
  FSPC.State.A := FData[$27];
  FSPC.State.X := FData[$28];
  FSPC.State.Y := FData[$29];
  FSPC.State.P := FData[$2A];
  FSPC.State.SP := FData[$2B];
  FSPC.State.Control := FSPC.State.RAM[$F1];

  for J := 0 to 3 do
  begin
    FSPC.State.PortsIn[J] := FSPC.State.RAM[$F4 + J];
    FSPC.State.PortsOut[J] := FSPC.State.PortsIn[J];
  end;

  for J := 0 to 2 do
  begin
    FSPC.State.TimerTarget[J] := FSPC.State.RAM[$FA + J];
    FSPC.State.TimerOutput[J] := FSPC.State.RAM[$FD + J] and 15;
  end;

  if (FSPC.State.Control and $80) <> 0 then
    Move(FData[$101C0], FSPC.State.RAM[$FFC0], 64);

  DSPAddress := FSPC.State.RAM[$F2];
  FSPC.Write($F2, $4C);
  FSPC.Write($F3, FData[$1014C]);
  FSPC.Write($F2, DSPAddress);

  FRead := 0;
  FCount := 0;
  FPosition := 0;
  FReady := True;
end;

procedure TSPCDecoder.FastForward(Frames: Int64);
var
  Remaining, Step, N: Int64;
  LoopCount: Integer;
begin
  Remaining := Frames;
  LoopCount := 0;

  while Remaining > 0 do
  begin
    Inc(LoopCount);
    if LoopCount > 1000 then
      Break; // Защита от бесконечного цикла на повреждённых файлах

    // Если достигли конца трека во время перемотки, зацикливаем (полный сброс)
    if (FEndFrame > 0) and (FPosition >= FEndFrame) then
    begin
      SelectTrack(0);
      Continue;
    end;

    Step := Remaining;
    // Ограничиваем шаг концом трека, чтобы корректно сделать reset на границе
    if (FEndFrame > 0) and (FPosition + Step > FEndFrame) then
      Step := FEndFrame - FPosition;

    if Step <= 0 then
    begin
      SelectTrack(0);
      Continue;
    end;

    N := 0;
    while N < Step do
    begin
      if FRead = FCount then
      begin
        FSPC.BeginFrame;
        FSPC.RunUntil(FSPC.State.Cycles + 512 * 32);
        FRead := 0;
        FCount := FSPC.SampleFrames;
      end;

      // КЛЮЧЕВАЯ ОПТИМИЗАЦИЯ: мы просто продвигаем указатель FRead,
      // не копируя данные сэмплов. Это эмулирует проигрывание, но без затрат на память.
      if Step - N < FCount - FRead then
      begin
        Inc(FRead, Step - N);
        Inc(N, Step - N);
      end
      else
      begin
        Inc(N, FCount - FRead);
        FRead := FCount;
      end;
    end;

    Dec(Remaining, Step);
    Inc(FPosition, Step);
  end;
end;

function TSPCDecoder.SeekTo(Seconds: Double): Double;
var
  Target: Int64;
begin
  if Seconds < 0 then
    Seconds := 0;

  Target := Round(Seconds * SPCSampleRate);

  // Полный сброс эмулятора для детерминированной перемотки с начала трека
  SelectTrack(0);

  // Быстрая перемотка с поддержкой зацикливания
  FastForward(Target);

  Result := FPosition / SPCSampleRate;
end;

function TSPCDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  N, J, SafetyCounter, FramesToRender: Integer;
  BytesToCopy: Integer;      // <-- ИСПРАВЛЕНО: целочисленная переменная для копирования
  FadeStep, Gain: Double;    // <-- ИСПРАВЛЕНО: дробная переменная для расчёта затухания
  WholeStep: Int64;
  PCM: TArray<SmallInt>;
  AbsPos: Int64;
begin
  ValidateRender(Length(Samples), Frames, 2);
  if not FReady then
    raise EInvalidOpException.Create('Select a track before rendering');

  Result := 0;
  SafetyCounter := 0;

  while Result < Frames do
  begin
    Inc(SafetyCounter);
    if SafetyCounter > Frames * 2 then
    begin
      // Защита от бесконечного цикла на битых модулях
      FillChar(Samples[Result * 2], (Frames - Result) * 2 * SizeOf(SmallInt), 0);
      Result := Frames;
      Break;
    end;

    // Если достигли конца трека, зацикливаем его
    if (FEndFrame > 0) and (FPosition >= FEndFrame) then
    begin
      SelectTrack(0);
      Continue;
    end;

    // Определяем, сколько фреймов рендерить до конца трека или до запрошенного количества
    FramesToRender := Frames - Result;
    if (FEndFrame > 0) and (FPosition + FramesToRender > FEndFrame) then
      FramesToRender := FEndFrame - FPosition;

    // Если мы ровно на границе конца трека, сбрасываем и продолжаем
    if FramesToRender <= 0 then
    begin
      SelectTrack(0);
      Continue;
    end;

    N := 0;
    while N < FramesToRender do
    begin
      if FRead = FCount then
      begin
        FSPC.BeginFrame;
        FSPC.RunUntil(FSPC.State.Cycles + 512 * 32);
        FRead := 0;
        FCount := FSPC.SampleFrames;
      end;

      BytesToCopy := FramesToRender - N;
      if BytesToCopy > FCount - FRead then
        BytesToCopy := FCount - FRead;

      PCM := FSPC.Samples;
      // Теперь 3-й аргумент строго целочисленный (количество байт: фреймы * 4 байта на стерео-пару SmallInt)
      Move(PCM[FRead * 2], Samples[(Result + N) * 2], BytesToCopy * 4);
      Inc(N, BytesToCopy);
      Inc(FRead, BytesToCopy);
    end;

    Inc(Result, N);
    Inc(FPosition, N);
  end;

  // Применяем fade out, если мы находимся в зоне затухания.
  if (FEndFrame > FFadeStart) and (FPosition > FFadeStart) then
  begin
    for J := 0 to Result - 1 do
    begin
      AbsPos := FPosition - Result + J;
      if AbsPos >= FFadeStart then
      begin
        FadeStep := 8.0 * (AbsPos - FFadeStart) / (FEndFrame - FFadeStart);
        WholeStep := Trunc(FadeStep);
        Gain := (1.0 - 0.5 * (FadeStep - WholeStep)) / (1 shl WholeStep);
        Samples[J * 2] := Round(Samples[J * 2] * Gain);
        Samples[J * 2 + 1] := Round(Samples[J * 2 + 1] * Gain);
      end;
    end;
  end;
end;

function CreateSPC(const Data: TBytes): ITuneDecoder;
begin
  Result := TSPCDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.spc', 'Super Nintendo SPC', CreateSPC);

end.
