unit RetroTune.Decoder.VGM;

{$MODE DELPHI}
{$H+}

interface

uses
  SysUtils, RetroTune.Decoder, MD.Sound, NES.APU, GB.Sound, GB.GPU, GB.Timer,
  GB.InterruptManager, GB.Joypad, RetroTune.Decoder.GBS, Core.AudioFilter,
  HW.Sound.OPL, HW.Sound.OPL2, HW.Sound.OPL3, HW.Sound.YM2149,
  HW.Sound.YM2203, HW.Sound.OPL4;

type
  TVGMEvent = record
    Time: Int64;
    Command: Byte;
    Args: array[0..9] of Byte;
  end;

  TVGMDataBank = record
    Data: TBytes;
    Blocks: array of Integer;
    Sizes: array of Integer;
  end;

  TVGMStream = record
    Chip, Port, RegisterID, Bank, Step, Base: Byte;
    Frequency: Cardinal;
    Position, Start, Remaining, Count: Integer;
    Phase: Double;
    Active, Looping: Boolean;
  end;

  PVGMStream = ^TVGMStream;

  { TVGMDecoder }

  TVGMDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FData: TBytes;
    FStart, FEnd, FHeaderEnd: Integer;
    FGain: Double;
    FChipGains: array[0..40, 0..1] of Double;
    FSecondClocks: array[0..40] of Cardinal;
    FOPL2Stereo: Boolean;
    FReady: Boolean;
    FPSG: TPSG;
    FFM: TFM;
    FOPL: array[0..2, 0..1] of TOPLSound;
    FOPLClocks: array[0..2] of Integer;
    FOPLDual: array[0..2] of Boolean;
    FYM: array[0..1] of TYM2149F;
    FYMClock: Integer;
    FYMDual, FYMSelectHigh, FYMStereo: Boolean;
    FYM2203: TYM2203;
    FYM2203Clock: Integer;
    FOPL4: TOPL4;
    FOPL4Clock: Integer;
    FOPL4RAM: array[0..$3FFFFF] of Byte;
    FNES: TApu;
    FMemory: TGBSMemory;
    FGB: TGBSound;
    FGPU: TGBGPU;
    FTimer: TGBTimer;
    FIRQ: TGBInterruptManager;
    FJoy: TGBJoypad;
    FNESRAM: array[0..65535] of Byte;
    FBanks: array[0..63] of TVGMDataBank;
    FStreams: array[0..255] of TVGMStream;
    FStreamIDs: TBytes;
    FDACPosition: Integer;
    FClocks: array[0..3] of Integer;
    FPhase: array[0..3] of Double;
    FFMPCM, FGBPCM: array[0..1] of SmallInt;
    FFMFiltered, FPSGFiltered: array[0..1] of Double;
    FFMFilter, FPSGFilter: array[0..1] of TPCMLowPass;
    FNESPCM: SmallInt;
    FStereo: Byte;
    FDC: array[0..1] of TPCMDCBlocker;
    FEvents: TArray<TVGMEvent>;
    FEventIndex: Integer;
    FPosition: Int64;
    FTotalSamples: Int64;
    FLoopEventIndex: Integer;
    FLoopStartSample: Int64;
    FHasLoop: Boolean;
    procedure ParseCommands;
    procedure ApplyEvent(const E: TVGMEvent);
    procedure ApplyEventsUpTo(Time: Int64);
    procedure ResetChips;
    procedure ResetPlaybackState;
    procedure ReceiveGB(PCM: TArray<SmallInt>; Frames: Integer);
    procedure Sample(out Left, Right: SmallInt);
    function HeaderClock(Offset: Integer): Cardinal;
    procedure ReadExtraHeader(Offset: Integer);
    procedure LoadOPL4ROM;

  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function CreateVGM(const Data: TBytes): ITuneDecoder;

implementation

uses
  Classes, zstream, Math, Generics.Collections, NES.Types, RetroTune.Binary;

const
  OPLChipIDs: array[0..2] of Integer = ($09, $0C, $0A);

type
  TVGMOPL2 = class(TOPL2)
  private const
    NativeSampleClocks = 72;
    RegisterWriteClocks = 12 + 84;
  private
    FWrites: TQueue<Word>;
    FClocksUntilWrite: Integer;
  public
    constructor Create(Clock, SampleRate: Integer);
    destructor Destroy; override;
    procedure Reset; override;
    procedure QueueWrite(RegisterID, Value: Byte);
    procedure GenerateNative(out Left, Right: SmallInt; Timers: Boolean = True); override;
  end;

constructor TVGMOPL2.Create(Clock, SampleRate: Integer);
begin
  inherited Create(Clock, SampleRate);
  FWrites := TQueue<Word>.Create;
end;

destructor TVGMOPL2.Destroy;
begin
  FWrites.Free;
  inherited;
end;

procedure TVGMOPL2.Reset;
begin
  inherited;
  if FWrites <> nil then
    FWrites.Clear;
  FClocksUntilWrite := 0;
end;

procedure TVGMOPL2.QueueWrite(RegisterID, Value: Byte);
begin
  if FWrites.Count = 0 then
    FClocksUntilWrite := Max(0, FClocksUntilWrite);
  FWrites.Enqueue((Word(RegisterID) shl 8) or Value);
end;

procedure TVGMOPL2.GenerateNative(out Left, Right: SmallInt; Timers: Boolean);
var
  W: Word;
begin
  if (FClocksUntilWrite <= 0) and (FWrites.Count <> 0) then
  begin
    W := FWrites.Dequeue;
    WriteRegister(W shr 8, Byte(W and $FF));
    Inc(FClocksUntilWrite, RegisterWriteClocks);
  end;
  if FClocksUntilWrite > 0 then
    Dec(FClocksUntilWrite, NativeSampleClocks);
  inherited;
end;

function OPL4ReadMemory(Context: Pointer; Address: Cardinal; MemoryMode: Boolean): Byte;
begin
  Result := TVGMDecoder(Context).FOPL4RAM[Address and $3FFFFF];
end;

procedure OPL4WriteMemory(Context: Pointer; Address: Cardinal; Value: Byte; MemoryMode: Boolean);
begin
  TVGMDecoder(Context).FOPL4RAM[Address and $3FFFFF] := Value;
end;

function UnpackVGM(const Data: TBytes): TBytes;
var
  Source: TBytesStream;
  GZ: TGZFileStream;
  Output: TMemoryStream;
  Buffer: array[0..8191] of Byte;
  N: Integer;
  TempFile: string;
begin
  Result := nil;
  if (Length(Data) < 2) or (Data[0] <> $1F) or (Data[1] <> $8B) then
    Exit(Copy(Data));

  TempFile := GetTempFileName('', 'vgz');
  try
    Source := TBytesStream.Create(Data);
    try
      with TFileStream.Create(TempFile, fmCreate) do
      try
        CopyFrom(Source, 0);
      finally
        Free;
      end;
    finally
      Source.Free;
    end;

    Output := TMemoryStream.Create;
    try
      GZ := TGZFileStream.Create(TempFile, gzOpenRead);
      try
        repeat
          N := GZ.Read(Buffer, SizeOf(Buffer));
          if N = 0 then
            Break;
          if Output.Size + N > 16 * 1024 * 1024 then
            raise EArgumentException.Create('Decompressed VGZ exceeds 16 MiB');
          Output.WriteBuffer(Buffer, N);
        until False;
      finally
        GZ.Free;
      end;
      SetLength(Result, Output.Size);
      if Length(Result) > 0 then
        Move(Output.Memory^, Result[0], Length(Result));
    finally
      Output.Free;
    end;
  finally
    if FileExists(TempFile) then
      DeleteFile(TempFile);
  end;
end;

function TVGMDecoder.HeaderClock(Offset: Integer): Cardinal;
begin
  Result := 0;
  if Offset + 4 <= FHeaderEnd then
    Result := LE32(FData, Offset);
end;

procedure TVGMDecoder.ReadExtraHeader(Offset: Integer);
var
  ClockSeen: array[0..40] of Boolean;
  VolumeSeen: array[0..40, 0..1] of Boolean;
  Size: Cardinal;
  P, Entry, Base, Chip, Clock, Minimum, Maximum, Instance, Volume, Nominal: Integer;
  Active: Boolean;

  function TableOffset(Field: Integer; EntrySize: Integer): Integer;
  var
    Rel: Cardinal;
  begin
    Result := 0;
    Rel := LE32(FData, Field);
    if Rel = 0 then
      Exit;
    if Rel >= Cardinal(FStart - Field) then
      raise EArgumentException.Create('Invalid VGM extra table offset');
    Result := Field + Integer(Rel);
    if (Result < Offset + Integer(LE32(FData, Offset))) or
      (Integer(FData[Result]) > (FStart - Result - 1) div EntrySize) then
      raise EArgumentException.Create('Truncated VGM extra table');
  end;

begin
  Size := LE32(FData, Offset);
  if (Size < 4) or (Size > Cardinal(FStart - Offset)) then
    raise EArgumentException.Create('Invalid VGM extra header size');
  FillChar(ClockSeen, SizeOf(ClockSeen), 0);
  FillChar(VolumeSeen, SizeOf(VolumeSeen), 0);

  if Size >= 8 then
  begin
    P := TableOffset(Offset + 4, 5);
    if P <> 0 then
      for Entry := 0 to Integer(FData[P]) - 1 do
      begin
        Base := P + 1 + Entry * 5;
        Chip := Integer(FData[Base]);
        if Chip > High(FSecondClocks) then
          Continue;
        if ClockSeen[Chip] then
          Continue;
        ClockSeen[Chip] := True;
        Active := ((Chip = $09) and FOPLDual[0]) or ((Chip = $0C) and FOPLDual[1]) or
          ((Chip = $0A) and FOPLDual[2]) or ((Chip = $12) and FYMDual);
        if not Active then
          Continue;
        Clock := LE32(FData, Base + 1);
        Minimum := 1000000;
        Maximum := 32000000;
        if Chip = $12 then
        begin
          Minimum := 100000;
          Maximum := 8000000;
        end;
        if (Clock < Minimum) or (Clock > Maximum) then
          raise EArgumentException.Create('Invalid VGM second-chip clock');
        FSecondClocks[Chip] := Clock;
      end;
  end;

  if Size >= 12 then
  begin
    P := TableOffset(Offset + 8, 4);
    if P <> 0 then
      for Entry := 0 to Integer(FData[P]) - 1 do
      begin
        Base := P + 1 + Entry * 4;
        Chip := Integer(FData[Base]);
        if Chip > High(FChipGains) then
          Continue;
        Instance := FData[Base + 1] and 1;
        if VolumeSeen[Chip, Instance] then
          Continue;
        VolumeSeen[Chip, Instance] := True;
        Volume := LE16(FData, Base + 2);
        if (Volume and $8000) <> 0 then
          FChipGains[Chip, Instance] := FChipGains[Chip, Instance] * (Volume and $7FFF) / 256.0
        else
        begin
          Nominal := 256;
          if Chip = $00 then
            Nominal := 128
          else if Chip = $13 then
            Nominal := 192;
          FChipGains[Chip, Instance] := Volume / Nominal;
        end;
      end;
  end;
end;

    procedure TVGMDecoder.LoadOPL4ROM;
    var
      ROMFile: string;
      ROMStream: TFileStream;
      ROMSize: Integer;
    begin
      // Пытаемся найти yrw801.rom в нескольких местах
      ROMFile := 'yrw801.rom';
      if not FileExists(ROMFile) then
      begin
        ROMFile := 'data/yrw801.rom';
        if not FileExists(ROMFile) then
        begin
          ROMFile := '../data/yrw801.rom';
          if not FileExists(ROMFile) then
            Exit; // ROM не найден, выходим
        end;
      end;

      try
        ROMStream := TFileStream.Create(ROMFile, fmOpenRead);
        try
          ROMSize := ROMStream.Size;
          if ROMSize > Length(FOPL4RAM) then
            ROMSize := Length(FOPL4RAM);

          // Загружаем ROM в начало FOPL4RAM (адреса 0x000000 - 0x1FFFFF)
          ROMStream.ReadBuffer(FOPL4RAM[0], ROMSize);
        finally
          ROMStream.Free;
        end;
      except
        // Если не удалось загрузить ROM, просто выходим
        // OPL4 будет работать, но без волновых таблиц (только FM-синтез)
      end;
    end;

procedure TVGMDecoder.ParseCommands;
var
  Events: TList<TVGMEvent>;
  CurrentTime: Int64;
  LoopPos, Offset, Cmd, Size, BlockSize, Bank, Start, Addr, Len: Integer;
  Wait60, Wait50: Integer;
  E: TVGMEvent;
  LoopRaw, LoopSamplesRaw: Cardinal;
begin
  Events := TList<TVGMEvent>.Create;
  try
    CurrentTime := 0;
    Offset := FStart;
    Wait60 := 735;
    Wait50 := 882;
    FLoopEventIndex := -1;
    FLoopStartSample := 0;
    FHasLoop := False;

    LoopRaw := LE32(FData, $1C);
    LoopSamplesRaw := LE32(FData, $20);
    LoopPos := -1;
    if (LoopRaw <> 0) and (LoopSamplesRaw <> 0) then
    begin
      if LoopRaw <= Cardinal(FEnd - $1C) then
      begin
        LoopPos := $1C + Integer(LoopRaw);
        if (LoopPos < FStart) or (LoopPos >= FEnd) then
          LoopPos := -1;
      end;
    end;

    while Offset < FEnd do
    begin
      Cmd := FData[Offset];

      // Mark the loop point at the first command at or after the loop offset.
      if (LoopPos >= 0) and (not FHasLoop) and (Offset >= LoopPos) then
      begin
        FHasLoop := True;
        FLoopStartSample := CurrentTime;
        FLoopEventIndex := Events.Count;
      end;

      Inc(Offset);
      Size := 0;

      case Cmd of
        $4F, $50, $94: Size := 1;
        $52, $53, $55, $5A, $5B, $5E, $5F, $AA, $AB, $AE, $AF, $A0, $B3, $B4: Size := 2;
        $D0, $64: Size := 3;
        $90, $91, $E0, $95: Size := 4;
        $92: Size := 5;
        $93: Size := 10;
        $61: Size := 2;
        $62, $63, $66: Size := 0;
        $67: Size := 6;
        $70..$7F, $80..$8F: Size := 0;
      else
        raise ENotSupportedException.CreateFmt('Unsupported VGM command $%.2x at $%x', [Cmd, Offset - 1]);
      end;

      if Offset + Size > FEnd then
        raise EArgumentException.Create('Truncated VGM command');

      case Cmd of
        $61:
          begin
            Inc(CurrentTime, LE16(FData, Offset));
            Inc(Offset, Size);
            Continue;
          end;
        $62:
          begin
            Inc(CurrentTime, Wait60);
            Continue;
          end;
        $63:
          begin
            Inc(CurrentTime, Wait50);
            Continue;
          end;
        $64:
          begin
            if FData[Offset] = $62 then
              Wait60 := LE16(FData, Offset + 1)
            else if FData[Offset] = $63 then
              Wait50 := LE16(FData, Offset + 1)
            else
              raise EArgumentException.Create('Invalid VGM wait override');
            Inc(Offset, Size);
            Continue;
          end;
        $66:
          Break;
        $67:
          begin
            if FData[Offset] <> $66 then
              raise EArgumentException.Create('Invalid VGM data block');
            BlockSize := Integer(LE32(FData, Offset + 2) and $7FFFFFFF);
            if BlockSize > FEnd - Offset - 6 then
              raise EArgumentException.Create('Truncated VGM data block');
            Bank := FData[Offset + 1];
            if Bank < $40 then
            begin
              Start := Length(FBanks[Bank].Data);
              FBanks[Bank].Blocks := FBanks[Bank].Blocks + [Start];
              FBanks[Bank].Sizes := FBanks[Bank].Sizes + [BlockSize];
              FBanks[Bank].Data := FBanks[Bank].Data + Copy(FData, Offset + 6, BlockSize);
            end
            else if Bank = $84 then
            begin
              // OPL4 wave ROM image -> flat memory at 0.
              if BlockSize >= 8 then
              begin
                Addr := Integer(LE32(FData, Offset + 6) and $3FFFFF);
                Len := BlockSize - 8;
                if Addr + Len <= Length(FOPL4RAM) then
                  Move(FData[Offset + 14], FOPL4RAM[Addr], Len);
              end;
            end
            else if Bank = $87 then
            begin
              // OPL4 wave RAM image -> flat memory above the 2 MiB ROM window.
              if BlockSize >= 8 then
              begin
                Addr := $200000 + Integer(LE32(FData, Offset + 6) and $1FFFFF);
                Len := BlockSize - 8;
                if Addr + Len <= Length(FOPL4RAM) then
                  Move(FData[Offset + 14], FOPL4RAM[Addr], Len);
              end;
            end
            else if Bank = $C2 then
            begin
              if BlockSize >= 2 then
              begin
                Addr := LE16(FData, Offset + 6);
                Len := BlockSize - 2;
                if (Addr + Len <= $10000) and (Len > 0) then
                  Move(FData[Offset + 8], FNESRAM[Addr], Len);
              end;
            end;
            Inc(Offset, 6 + BlockSize);
            Continue;
          end;
        $70..$7F:
          begin
            Inc(CurrentTime, (Cmd and 15) + 1);
            Continue;
          end;
      end;

      E.Time := CurrentTime;
      E.Command := Cmd;
      FillChar(E.Args, SizeOf(E.Args), 0);
      if Size > 0 then
        Move(FData[Offset], E.Args[0], Min(Size, SizeOf(E.Args)));
      Events.Add(E);
      Inc(Offset, Size);

      // YM2612 DAC: one byte from bank 0, then wait n samples.
      if (Cmd >= $80) and (Cmd <= $8F) then
        Inc(CurrentTime, Cmd and 15);
    end;

    FEvents := Events.ToArray;
    FTotalSamples := CurrentTime;

    if FHasLoop then
    begin
      if (FLoopStartSample >= FTotalSamples) or (FLoopEventIndex > Length(FEvents)) then
        FHasLoop := False;
    end;
    if not FHasLoop then
    begin
      FLoopEventIndex := -1;
      FLoopStartSample := 0;
    end;
  finally
    Events.Free;
  end;
end;

constructor TVGMDecoder.Create(const Data: TBytes);
const
  UnsupportedOffsets: array[0..31] of Integer =
    ($10, $30, $38, $40, $48, $4C, $58, $64, $68, $6C, $70,
     $88, $8C, $90, $98, $9C, $A0, $A4, $A8, $AC, $B0, $B4, $B8,
     $C0, $C4, $C8, $CC, $D0, $D8, $DC, $E0, $E4);
  ClockOffsets: array[0..3] of Integer = ($0C, $2C, $84, $80);
var
  Version: Cardinal;
  ExtraHeader, RelOff, Modifier, Chip, Instance, Offset, RawClock: Integer;
  J, K, GD3, P, Bytes, Clock, ChipID: Integer;
  Fields: TUnicodeStringArray;
begin
  inherited Create;
  FData := UnpackVGM(Data);
  RequireBytes(FData, 0, $40);
  if TEncoding.ASCII.GetString(FData, 0, 4) <> 'Vgm ' then
    raise EArgumentException.Create('Invalid VGM signature');

  Version := LE32(FData, 8);
  if (Version < $100) or (Version > $172) then
    raise ENotSupportedException.CreateFmt('Unsupported VGM version $%x', [Version]);

  FStart := $40;
  if (Version >= $150) and (LE32(FData, $34) <> 0) then
  begin
    if LE32(FData, $34) > Cardinal(Length(FData) - $34) then
      raise EArgumentException.Create('Invalid VGM data offset');
    FStart := $34 + Integer(LE32(FData, $34));
  end;
  if (FStart < $40) or (FStart >= Length(FData)) then
    raise EArgumentException.Create('Invalid VGM data offset');

  FEnd := Length(FData);
  if LE32(FData, 4) <> 0 then
  begin
    if (LE32(FData, 4) > Cardinal(Length(FData) - 4)) or
      (LE32(FData, 4) < Cardinal(FStart - 4)) then
      raise EArgumentException.Create('Invalid VGM EOF offset');
    FEnd := Integer(LE32(FData, 4)) + 4;
  end;

  FHeaderEnd := FStart;
  ExtraHeader := 0;
  if (Version >= $170) and (HeaderClock($BC) <> 0) then
  begin
    RelOff := HeaderClock($BC);
    if (RelOff < 4) or (RelOff > FStart - $BC - 4) then
      raise EArgumentException.Create('Invalid VGM extra header offset');
    ExtraHeader := $BC + RelOff;
    FHeaderEnd := ExtraHeader;
  end;

  FGain := 1;
  if (Version >= $150) and (FHeaderEnd > $7C) then
  begin
    Modifier := Integer(FData[$7C]);
    if Modifier = $C1 then
      Modifier := -64
    else if Modifier > $C1 then
      Dec(Modifier, 256);
    FGain := Power(2, Modifier / 32.0);
  end;

  for Chip := 0 to High(FChipGains) do
    for Instance := 0 to 1 do
      FChipGains[Chip, Instance] := 1;

  for Offset in UnsupportedOffsets do
    if ((Offset = $10) or ((Version >= $110) and (Offset = $30)) or
      ((Version >= $151) and (Offset >= $38) and (Offset <= $74)) or
      ((Version >= $161) and (Offset >= $7C) and (Offset <= $B4)) or
      ((Version >= $171) and (Offset >= $B8) and (Offset <= $E0)) or
      ((Version >= $172) and (Offset = $E4))) and (HeaderClock(Offset) <> 0) then
      raise ENotSupportedException.CreateFmt('VGM chip at header $%x is unsupported', [Offset]);

  if Version >= $151 then
  begin
    RawClock := HeaderClock($74);
    FYMClock := RawClock and $3FFFFFFF;
    FYMDual := (RawClock and $40000000) <> 0;
    if FYMClock <> 0 then
    begin
      RequireBytes(FData, $78, 2);
      if (FHeaderEnd <= $79) or (FData[$78] <> $10) or ((RawClock and $80000000) <> 0) then
        raise ENotSupportedException.Create('Unsupported AY chip variant; YM2149 is supported');
      if (FYMClock < 100000) or (FYMClock > 8000000) then
        raise EArgumentException.Create('Invalid YM2149 clock');
      if (FData[$79] and $60) <> 0 then
        raise EArgumentException.Create('Invalid AY flags');
      FYMSelectHigh := (FData[$79] and $10) = 0;
      FYMStereo := (FData[$79] and $80) <> 0;
    end;
  end;

  for J := 0 to 3 do
    if (J = 0) or ((J = 1) and (Version >= $110)) or ((J >= 2) and (Version >= $161)) then
    begin
      RawClock := HeaderClock(ClockOffsets[J]);
      if (RawClock and $C0000000) <> 0 then
        raise ENotSupportedException.Create('Dual-chip / variant VGM clocks are unsupported');
      if RawClock > 16000000 then
        raise EArgumentException.Create('Invalid VGM chip clock');
      FClocks[J] := RawClock;
    end;

  if Version >= $151 then
  begin
    for J := 0 to 2 do
    begin
      Offset := $50;
      if J = 1 then
        Offset := $5C;
      if J = 2 then
        Offset := $54;
      RawClock := HeaderClock(Offset);
      if (J <> 0) and ((RawClock and $80000000) <> 0) then
        raise ENotSupportedException.Create('Unsupported OPL chip variant');
      FOPLDual[J] := (RawClock and $40000000) <> 0;
      if J = 0 then
        FOPL2Stereo := (RawClock and $80000000) <> 0;
      FOPLClocks[J] := RawClock and $3FFFFFFF;
      if (FOPLClocks[J] <> 0) and ((FOPLClocks[J] < 1000000) or (FOPLClocks[J] > 32000000)) then
        raise EArgumentException.Create('Invalid VGM OPL clock');
    end;

    FYM2203Clock := HeaderClock($44);
    if (FYM2203Clock <> 0) and ((FYM2203Clock < 1000000) or (FYM2203Clock > 8000000)) then
      raise EArgumentException.Create('Invalid VGM YM2203 clock');

    FOPL4Clock := HeaderClock($60) and $3FFFFFFF;
    if (FOPL4Clock <> 0) and ((FOPL4Clock < 1000000) or (FOPL4Clock > 67000000)) then
      raise EArgumentException.Create('Invalid VGM YMF278B clock');
  end;

  for J := 0 to 2 do
    if FOPLDual[J] then
      for K := 0 to 1 do
        FChipGains[OPLChipIDs[J], K] := 0.5;
  if FYMDual then
    for K := 0 to 1 do
      FChipGains[$12, K] := 0.5;

  if ExtraHeader <> 0 then
    ReadExtraHeader(ExtraHeader);

  FInfo.FormatName := 'VGM';
  if (Length(Data) > 1) and (Data[0] = $1F) and (Data[1] = $8B) then
    FInfo.FormatName := 'VGZ';
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.TrackCount := 1;

  for J := 0 to 3 do
    if FClocks[J] <> 0 then
    begin
      if FInfo.Details <> '' then
        FInfo.Details := FInfo.Details + ' / ';
      case J of
        0: FInfo.Details := FInfo.Details + 'SN76489';
        1: FInfo.Details := FInfo.Details + 'YM2612';
        2: FInfo.Details := FInfo.Details + 'NES APU';
        3: FInfo.Details := FInfo.Details + 'Game Boy';
      end;
    end;

  for J := 0 to 2 do
    if FOPLClocks[J] <> 0 then
    begin
      if FInfo.Details <> '' then
        FInfo.Details := FInfo.Details + ' / ';
      if FOPLDual[J] then
        FInfo.Details := FInfo.Details + '2 x ';
      if J = 0 then
        FInfo.Details := FInfo.Details + 'YM3812 (OPL2)'
      else if J = 1 then
        FInfo.Details := FInfo.Details + 'YMF262 (OPL3)'
      else
        FInfo.Details := FInfo.Details + 'YM3526 (OPL)';
    end;

  if FYM2203Clock <> 0 then
  begin
    if FInfo.Details <> '' then
      FInfo.Details := FInfo.Details + ' / ';
    FInfo.Details := FInfo.Details + 'YM2203 (OPN)';
  end;
  if FOPL4Clock <> 0 then
  begin
    if FInfo.Details <> '' then
      FInfo.Details := FInfo.Details + ' / ';
    FInfo.Details := FInfo.Details + 'YMF278B (OPL4)';
  end;
  if FYMClock <> 0 then
  begin
    if FInfo.Details <> '' then
      FInfo.Details := FInfo.Details + ' / ';
    FInfo.Details := FInfo.Details + 'YM2149F';
    if FYMDual then
      FInfo.Details := FInfo.Details + ' (dual)';
  end;
  if FInfo.Details = '' then
    raise ENotSupportedException.Create('VGM has no supported audio chip');

  if (FClocks[0] <> 0) and (Version >= $110) then
  begin
    if not (LE16(FData, $28) in [0, 9]) or not (FData[$2A] in [0, 16]) then
      raise ENotSupportedException.Create('This SN76489 feedback / shift-register variant is unsupported');
    if FData[$2B] <> 0 then
      raise ENotSupportedException.Create('SN76489 variant flags are unsupported');
  end;
  if (FClocks[2] <> 0) and (FClocks[2] <> 1789773) and (FClocks[2] <> 1662607) then
    raise ENotSupportedException.Create('Unsupported NES APU clock');
  if (FClocks[3] <> 0) and (FClocks[3] <> 4194304) then
    raise ENotSupportedException.Create('Unsupported Game Boy APU clock');

  GD3 := LE32(FData, $14);
  if GD3 <> 0 then
  begin
    if GD3 > Cardinal(FEnd - $14) then
      raise EArgumentException.Create('Invalid GD3 offset');
    P := GD3 + $14;
    if P > FEnd - 12 then
      raise EArgumentException.Create('Truncated GD3 header');
    RequireBytes(FData, P, 12);
    if TEncoding.ASCII.GetString(FData, P, 4) <> 'Gd3 ' then
      raise EArgumentException.Create('Invalid GD3 signature');
    Bytes := LE32(FData, P + 8);
    if (Bytes > Cardinal(FEnd - P - 12)) or (Bytes mod 2 <> 0) then
      raise EArgumentException.Create('Invalid GD3 size');
    Fields := TEncoding.Unicode.GetString(FData, P + 12, Bytes).Split([#0]);
    if Length(Fields) > 0 then
      FInfo.Title := Fields[0];
    if Length(Fields) > 6 then
      FInfo.Artist := Fields[6];
    if Length(Fields) > 8 then
      FInfo.CopyrightText := Fields[8];
  end;

  // Pre-parse: builds banks, NES/OPL4 sample RAM and the absolute-time event list.
  ParseCommands;
  FInfo.TrackDurations := [FTotalSamples / 44100.0];

  if FYMClock <> 0 then
    for Chip := 0 to Ord(FYMDual) do
    begin
      Clock := FYMClock;
      if (Chip = 1) and (FSecondClocks[$12] <> 0) then
        Clock := FSecondClocks[$12];
      FYM[Chip] := TYM2149F.Create(Clock, 44100, FYMSelectHigh);
      if not FYMStereo then
        for J := 0 to 2 do
          FYM[Chip].SetPan(J, 1, 1);
    end;

  for J := 0 to 2 do
    if FOPLClocks[J] <> 0 then
      for K := 0 to Ord(FOPLDual[J]) do
      begin
        Clock := FOPLClocks[J];
        ChipID := OPLChipIDs[J];
        if (K = 1) and (FSecondClocks[ChipID] <> 0) then
          Clock := FSecondClocks[ChipID];
        if J = 0 then
          FOPL[J, K] := TVGMOPL2.Create(Clock, 44100)
        else if J = 1 then
          FOPL[J, K] := TOPL3.Create(Clock, 44100)
        else
          FOPL[J, K] := TOPL1.Create(Clock, 44100);
      end;

  if FYM2203Clock <> 0 then
    FYM2203 := TYM2203.Create(FYM2203Clock, 44100);
  //if FOPL4Clock <> 0 then
  //  FOPL4 := TOPL4.Create(Self, @OPL4ReadMemory, @OPL4WriteMemory);

  if FOPL4Clock <> 0 then
  begin
    FOPL4 := TOPL4.Create(Self, @OPL4ReadMemory, @OPL4WriteMemory);

    // Попытка загрузить yrw801.rom из текущей директории или поддиректории 'data'
    LoadOPL4ROM;
  end;


  if FClocks[2] <> 0 then
    FNES := TApu.Create;
  if FClocks[3] <> 0 then
  begin
    FIRQ := TGBInterruptManager.Create;
    FTimer := TGBTimer.Create(FIRQ);
    FJoy := TGBJoypad.Create(FIRQ);
    FGPU := TGBGPU.Create(nil);
    FMemory := TGBSMemory.Create(nil, FGPU, FTimer, FIRQ, FJoy);
    FGB := TGBSound.Create(FMemory, False);
    FGB.OnPCM := ReceiveGB;
  end;

  SelectTrack(0);
end;

destructor TVGMDecoder.Destroy;
var
  Chip, J, K: Integer;
begin
  for Chip := 0 to 1 do
    FYM[Chip].Free;
  for J := 0 to 2 do
    for K := 0 to 1 do
      FOPL[J, K].Free;
  FYM2203.Free;
  FOPL4.Free;
  FNES.Free;
  FGB.Free;
  FMemory.Free;
  FGPU.Free;
  FTimer.Free;
  FJoy.Free;
  FIRQ.Free;
  inherited;
end;

function TVGMDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TVGMDecoder.ReceiveGB(PCM: TArray<SmallInt>; Frames: Integer);
begin
  if Frames > 0 then
  begin
    FGBPCM[0] := PCM[(Frames - 1) * 2];
    FGBPCM[1] := PCM[(Frames - 1) * 2 + 1];
  end;
end;

// Resets synthesis state only. Never touches FEvents / FEventIndex / FPosition
// and never clears the sample RAM loaded from VGM data blocks.
procedure TVGMDecoder.ResetChips;
var
  J, K, Chip: Integer;
begin
  FStereo := $FF;
  FDACPosition := 0;
  FStreamIDs := nil;
  FillChar(FStreams, SizeOf(FStreams), 0);
  FillChar(FPhase, SizeOf(FPhase), 0);
  FillChar(FFMPCM, SizeOf(FFMPCM), 0);
  FillChar(FGBPCM, SizeOf(FGBPCM), 0);
  FillChar(FFMFiltered, SizeOf(FFMFiltered), 0);
  FillChar(FPSGFiltered, SizeOf(FPSGFiltered), 0);
  FNESPCM := 0;

  FPSG := Default(TPSG);
  FFM := Default(TFM);
  PSGInitialise(FPSG);
  FMInitialise(FFM);

  for J := 0 to 2 do
    for K := 0 to 1 do
      if FOPL[J, K] <> nil then
        FOPL[J, K].Reset;
  for Chip := 0 to 1 do
    if FYM[Chip] <> nil then
      FYM[Chip].Reset;
  if FYM2203 <> nil then
    FYM2203.Reset;
  if FOPL4 <> nil then
    FOPL4.Reset;

  if FNES <> nil then
  begin
    FNES.Reset;
    if FClocks[2] = 1662607 then
      FNES.SetRegion(TNesRegion.PAL)
    else
      FNES.SetRegion(TNesRegion.NTSC);
    FNES.SetSampleRate(44100);
  end;
  if FGB <> nil then
  begin
    FMemory.InitializeMemory;
    FGB.StartAudio;
  end;

  for J := 0 to 1 do
  begin
    FDC[J].Configure(44100, 20);
    FDC[J].Reset;
    if FClocks[0] <> 0 then
      FPSGFilter[J].Configure(FClocks[0] / 16.0, 14000);
    if FClocks[1] <> 0 then
      FFMFilter[J].Configure(FClocks[1] / 144.0, 14000);
    FPSGFilter[J].Reset;
    FFMFilter[J].Reset;
  end;
end;

procedure TVGMDecoder.ResetPlaybackState;
begin
  ResetChips;
  FEventIndex := 0;
  FPosition := 0;
  FReady := True;
end;

procedure TVGMDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('Invalid VGM track');
  ResetPlaybackState;
end;

procedure TVGMDecoder.ApplyEvent(const E: TVGMEvent);
var
  ChipIndex, Instance, Chip, Reg, J: Integer;
  RegisterID: Word;
  Stream: PVGMStream;
  Bank, Block, Count, Start: Integer;
  AddrPort, DataPort: Byte;
  Known: Boolean;
  ID: Byte;
begin
  case E.Command of
    $4F:
      if FClocks[0] <> 0 then
        FStereo := E.Args[0];
    $50:
      if FClocks[0] <> 0 then
        PSGDoCommand(FPSG, E.Args[0]);
    $52, $53:
      if FClocks[1] <> 0 then
      begin
        FMDoAddress(FFM, E.Command - $52, E.Args[0]);
        FMDoData(FFM, E.Args[1]);
      end;
    $55:
      if FYM2203 <> nil then
        FYM2203.WriteRegister(E.Args[0], E.Args[1]);
    $5A, $5B, $5E, $5F, $AA, $AB, $AE, $AF:
      begin
        ChipIndex := Ord(not (E.Command in [$5A, $AA]));
        if E.Command in [$5B, $AB] then
          ChipIndex := 2;
        Instance := Ord(E.Command >= $A0);
        if (FOPLClocks[ChipIndex] <> 0) and ((Instance = 0) or FOPLDual[ChipIndex]) then
        begin
          RegisterID := Word(E.Args[0]);
          if E.Command in [$5F, $AF] then
            Inc(RegisterID, $100);
          if ChipIndex = 0 then
            TVGMOPL2(FOPL[ChipIndex, Instance]).QueueWrite(E.Args[0], E.Args[1])
          else
            FOPL[ChipIndex, Instance].WriteRegister(RegisterID, E.Args[1]);
        end;
      end;
    $A0:
      begin
        Chip := E.Args[0] shr 7;
        Reg := E.Args[0] and $7F;
        if (FYMClock <> 0) and ((Chip = 0) or FYMDual) and (Reg <= 15) then
          FYM[Chip].WriteRegister(Reg, E.Args[1]);
      end;
    $B3:
      if (FGB <> nil) and (E.Args[0] <= $2F) then
        FMemory.WriteByte($FF10 + E.Args[0], E.Args[1]);
    $B4:
      if (FNES <> nil) and (E.Args[0] <= $1F) then
        FNES.CpuWrite($4000 + E.Args[0], E.Args[1]);
    $80..$8F:
      begin
        if (FClocks[1] <> 0) and (FDACPosition < Length(FBanks[0].Data)) then
        begin
          FMDoAddress(FFM, 0, $2A);
          FMDoData(FFM, FBanks[0].Data[FDACPosition]);
        end;
        Inc(FDACPosition);
      end;
    $E0:
      FDACPosition := E.Args[0] or (E.Args[1] shl 8) or (E.Args[2] shl 16) or (E.Args[3] shl 24);
    $D0:
      if FOPL4 <> nil then
      begin
        AddrPort := E.Args[0] and $FC;
        DataPort := AddrPort or 1;
        FOPL4.WritePort(AddrPort, E.Args[1]);
        FOPL4.WritePort(DataPort, E.Args[2]);
      end;
    $90:
      begin
        Stream := @FStreams[E.Args[0]];
        Stream^.Chip := E.Args[1];
        Stream^.Port := E.Args[2];
        Stream^.RegisterID := E.Args[3];
        Known := False;
        for ID in FStreamIDs do
          if ID = E.Args[0] then
            Known := True;
        if not Known then
          FStreamIDs := FStreamIDs + [E.Args[0]];
      end;
    $91:
      begin
        Stream := @FStreams[E.Args[0]];
        Stream^.Bank := E.Args[1];
        Stream^.Step := E.Args[2];
        Stream^.Base := E.Args[3];
      end;
    $92:
      FStreams[E.Args[0]].Frequency :=
        E.Args[1] or (E.Args[2] shl 8) or (E.Args[3] shl 16) or (E.Args[4] shl 24);
    $93, $95:
      begin
        Stream := @FStreams[E.Args[0]];
        if (Stream^.Step = 0) or (Stream^.Bank >= $40) then
          Exit;
        Bank := Stream^.Bank;
        Start := 0;
        Count := 0;
        if E.Command = $95 then
        begin
          Block := E.Args[1] or (E.Args[2] shl 8);
          if Block >= Length(FBanks[Bank].Blocks) then
            Exit;
          Start := FBanks[Bank].Blocks[Block];
          Count := FBanks[Bank].Sizes[Block] div Stream^.Step;
          Stream^.Looping := (E.Args[3] and 1) <> 0;
        end
        else
        begin
          Start := E.Args[1] or (E.Args[2] shl 8) or (E.Args[3] shl 16) or (E.Args[4] shl 24);
          Count := E.Args[6] or (E.Args[7] shl 8) or (E.Args[8] shl 16) or (E.Args[9] shl 24);
          Stream^.Looping := (E.Args[5] and $80) <> 0;
          case E.Args[5] and $7F of
            1: ;
            2: Count := Int64(Count) * Stream^.Frequency div 1000;
            3: Count := Max(0, (Length(FBanks[Bank].Data) - Start - Stream^.Base) div Stream^.Step);
            15: Count := Count div Stream^.Step;
          else
            Exit;
          end;
        end;
        if Count <= 0 then
        begin
          Stream^.Active := False;
          Exit;
        end;
        if Int64(Start) + Stream^.Base + Int64(Count - 1) * Stream^.Step >= Length(FBanks[Bank].Data) then
          Exit;
        Stream^.Start := Start + Stream^.Base;
        Stream^.Position := Stream^.Start;
        Stream^.Count := Count;
        Stream^.Remaining := Count;
        Stream^.Phase := 44100;
        Stream^.Active := True;
      end;
    $94:
      begin
        if E.Args[0] = $FF then
        begin
          for J := 0 to 255 do
            FStreams[J].Active := False;
        end
        else
          FStreams[E.Args[0]].Active := False;
      end;
  end;
end;

procedure TVGMDecoder.ApplyEventsUpTo(Time: Int64);
begin
  while (FEventIndex < Length(FEvents)) and (FEvents[FEventIndex].Time <= Time) do
  begin
    ApplyEvent(FEvents[FEventIndex]);
    Inc(FEventIndex);
  end;
end;

procedure TVGMDecoder.Sample(out Left, Right: SmallInt);
var
  J, K, ID: Integer;
  Stream: PVGMStream;
  Mono: array[0..0] of SmallInt;
  PSGLeft, PSGRight, Value: Integer;
  L, R: SmallInt;
  Chip, ChipID, Cycles: Integer;
  Gain, OPLLeft, OPLRight: Double;
  YM2203FM: Integer;
  YM2203L, YM2203R: SmallInt;
  OPL4L, OPL4R: Double;
begin
  for ID in FStreamIDs do
  begin
    Stream := @FStreams[ID];
    if not Stream^.Active then
      Continue;
    Stream^.Phase := Stream^.Phase + Stream^.Frequency;
    while Stream^.Phase >= 44100 do
    begin
      Stream^.Phase := Stream^.Phase - 44100;
      if Stream^.Chip = 2 then
      begin
        FMDoAddress(FFM, Stream^.Port, Stream^.RegisterID);
        FMDoData(FFM, FBanks[Stream^.Bank].Data[Stream^.Position]);
      end
      else
        PSGDoCommand(FPSG, FBanks[Stream^.Bank].Data[Stream^.Position]);
      Inc(Stream^.Position, Stream^.Step);
      Dec(Stream^.Remaining);
      if Stream^.Remaining <= 0 then
      begin
        if Stream^.Looping then
        begin
          Stream^.Position := Stream^.Start;
          Stream^.Remaining := Stream^.Count;
        end
        else
        begin
          Stream^.Active := False;
          Break;
        end;
      end;
    end;
  end;

  if FClocks[0] <> 0 then
  begin
    FPhase[0] := FPhase[0] + FClocks[0] / (16.0 * 44100);
    while FPhase[0] >= 1 do
    begin
      FPhase[0] := FPhase[0] - 1;
      Mono[0] := 0;
      PSGUpdate(FPSG, Mono);
      PSGLeft := 0;
      PSGRight := 0;
      for J := 0 to 3 do
      begin
        if J < 3 then
          Value := PSG_VOLUMES[FPSG.State.Tones[J].Attenuation][FPSG.State.Tones[J].OutputBit]
        else
          Value := PSG_VOLUMES[FPSG.State.Noise.Attenuation][FPSG.State.Noise.RealOutputBit];
        if (FStereo and (1 shl J)) <> 0 then
          Inc(PSGRight, Value div 8);
        if (FStereo and (16 shl J)) <> 0 then
          Inc(PSGLeft, Value div 8);
      end;
      FPSGFiltered[0] := FPSGFilter[0].Process(PSGLeft);
      FPSGFiltered[1] := FPSGFilter[1].Process(PSGRight);
    end;
  end;

  if FClocks[1] <> 0 then
  begin
    FPhase[1] := FPhase[1] + FClocks[1] / (144.0 * 44100);
    while FPhase[1] >= 1 do
    begin
      FPhase[1] := FPhase[1] - 1;
      FFMPCM[0] := 0;
      FFMPCM[1] := 0;
      FMOutputSamples(FFM, FFMPCM);
      for J := 0 to 1 do
        FFMFiltered[J] := FFMFilter[J].Process(FFMPCM[J]);
    end;
  end;

  if FNES <> nil then
  begin
    FPhase[2] := FPhase[2] + FClocks[2] / 44100.0;
    while FPhase[2] >= 1 do
    begin
      FPhase[2] := FPhase[2] - 1;
      FNES.Clock;
      if FNES.DmcDmaRequested then
        FNES.CompleteDmcDma(FNESRAM[FNES.DmcDmaAddress]);
    end;
    Mono[0] := 0;
    if FNES.PopSamples(Mono) > 0 then
      FNESPCM := Mono[0];
  end;

  if FGB <> nil then
  begin
    FPhase[3] := FPhase[3] + FClocks[3] / 44100.0;
    Cycles := Trunc(FPhase[3]);
    FPhase[3] := FPhase[3] - Cycles;
    FGB.UpdateSound(Cycles);
    FGB.FlushPCM;
  end;

  OPLLeft := 0;
  OPLRight := 0;

  for Chip := 0 to 1 do
    if FYM[Chip] <> nil then
    begin
      FYM[Chip].Sample(L, R);
      OPLLeft := OPLLeft + L * FChipGains[$12, Chip];
      OPLRight := OPLRight + R * FChipGains[$12, Chip];
    end;

  for J := 0 to 2 do
    for K := 0 to 1 do
      if FOPL[J, K] <> nil then
      begin
        FOPL[J, K].Sample(L, R);
        ChipID := OPLChipIDs[J];
        Gain := FChipGains[ChipID, K];
        if (J = 0) and FOPL2Stereo then
        begin
          if K = 0 then
            OPLLeft := OPLLeft + L * Gain * 2
          else
            OPLRight := OPLRight + R * Gain * 2;
        end
        else
        begin
          OPLLeft := OPLLeft + L * Gain;
          OPLRight := OPLRight + R * Gain;
        end;
      end;

  if FYM2203 <> nil then
  begin
    FYM2203.SampleParts(YM2203FM, YM2203L, YM2203R);
    OPLLeft := OPLLeft + (YM2203FM + YM2203L) * FChipGains[$03, 0];
    OPLRight := OPLRight + (YM2203FM + YM2203R) * FChipGains[$03, 0];
  end;

  if FOPL4 <> nil then
  begin
    FOPL4.Sample(OPL4L, OPL4R);
    OPLLeft := OPLLeft + OPL4L * 32768.0 * FChipGains[$0B, 0];
    OPLRight := OPLRight + OPL4R * 32768.0 * FChipGains[$0B, 0];
  end;

  Left := EnsureRange(Round(FDC[0].Process(FGain *
    (FPSGFiltered[0] * FChipGains[$00, 0] +
     FFMFiltered[0] * FChipGains[$02, 0] +
     FNESPCM * FChipGains[$14, 0] +
     FGBPCM[0] * FChipGains[$13, 0] + OPLLeft))), -32768, 32767);
  Right := EnsureRange(Round(FDC[1].Process(FGain *
    (FPSGFiltered[1] * FChipGains[$00, 0] +
     FFMFiltered[1] * FChipGains[$02, 0] +
     FNESPCM * FChipGains[$14, 0] +
     FGBPCM[1] * FChipGains[$13, 0] + OPLRight))), -32768, 32767);
end;

function TVGMDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  if not FReady then
    raise EInvalidOpException.Create('Select a track before rendering');

  Result := 0;
  if FTotalSamples <= 0 then
  begin
    if Frames > 0 then
      FillChar(Samples[0], Frames * 2 * SizeOf(SmallInt), 0);
    Exit(Frames);
  end;

  while Result < Frames do
  begin
    ApplyEventsUpTo(FPosition);

    if FPosition >= FTotalSamples then
    begin
      if FHasLoop then
      begin
        // Seamless loop: jump back, keep the chip state alive.
        FEventIndex := FLoopEventIndex;
        FPosition := FLoopStartSample;
      end
      else
      begin
        // No loop point in the header: restart the whole tune.
        ResetPlaybackState;
      end;
      Continue;
    end;

    Sample(Samples[Result * 2], Samples[Result * 2 + 1]);
    Inc(Result);
    Inc(FPosition);
  end;
end;

function TVGMDecoder.SeekTo(Seconds: Double): Double;
const
  // ~50 мс "прогрева" для плавного выхода огибающих и фильтров на нужный уровень
  // без щелчков и "пшшш" при перемотке
  SettleFrames = 2200;
var
  Target, SettleStart: Int64;
  L, R: SmallInt;
begin
  ValidateSeekSeconds(Seconds);
  if not FReady then
    raise EInvalidOpException.Create('Select a track before seeking');

  Target := Round(Seconds * 44100);
  if Target < 0 then
    Target := 0;
  if Target > FTotalSamples then
    Target := FTotalSamples;

  // 1. Полный сброс состояния чипов, фильтров и DC-блокеров
  ResetChips;
  FEventIndex := 0;

  // 2. Определяем точку начала "прогрева"
  SettleStart := Target - SettleFrames;
  if SettleStart < 0 then
    SettleStart := 0;

  // 3. Мгновенно применяем все команды записи регистров до точки начала прогрева.
  // Это работает очень быстро, так как аудио не генерируется.
  ApplyEventsUpTo(SettleStart);
  FPosition := SettleStart;

  // 4. Естественный рендеринг периода прогрева.
  // Мы генерируем аудио (и отбрасываем его), чтобы фазы, огибающие и фильтры
  // плавно вышли на корректные значения к моменту Target.
  while FPosition < Target do
  begin
    // Обрабатываем события, которые происходят прямо в период прогрева
    ApplyEventsUpTo(FPosition);

    if FPosition < FTotalSamples then
      Sample(L, R) // Генерируем сэмпл (результат отбрасывается, но состояние чипов обновляется)
    else
      Break; // Достигли конца трека во время прогрева

    Inc(FPosition);
  end;

  Result := FPosition / 44100.0;
end;

function CreateVGM(const Data: TBytes): ITuneDecoder;
begin
  Result := TVGMDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.vgm', 'Video Game Music', CreateVGM);
  TTuneDecoders.RegisterFormat('.vgz', 'Compressed Video Game Music', CreateVGM);

end.
