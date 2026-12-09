unit RetroTune.Decoder.MoonBlasterWave;
{$mode Delphi}{$H+}
{$WARN 6060 off : Case statement does not handle all possible cases}
interface

uses
  SysUtils, RetroTune.Decoder;

function OpenMWM(const Data: TBytes): ITuneDecoder;
function ResolveMWM(const Path: string; const Data: TBytes): TBytes;
function OpenMFM(const Data: TBytes): ITuneDecoder;
function ResolveMFM(const Path: string; const Data: TBytes): TBytes;

implementation

uses
  Classes, System.IOUtils, Math, RetroTune.Binary,
  HW.Sound.OPL4;

{$R 'Audio.Music.MoonBlasterWave.res' 'Audio.Music.MoonBlasterWave.rc'}

const
  WaveHeaderSize = 278;
  FMHeaderSize = 812;
  SampleRate = 44100;
  WaveMemoryStart = $200000;
  WaveMemorySize = $200000;
  WaveTableBase = $8000;

type
  TWaveRow = array[0..24] of Byte;
  TWavePattern = TArray<TWaveRow>;

  TWaveChannel = record
    Patch, Level, Pan, Wave, Table, Note, Pitch, FixedPitch, Detune: Integer;
    Mode, Bend, ModulationPosition, Reverb: Integer;
  end;
  PWaveChannel = ^TWaveChannel;

  TFMChannel = record
    RegisterBase, OperatorBase, PairOperatorBase, Instrument, Pan: Integer;
    Pitch, Note, Detune, Bend, Modulation, ModulationPosition: Integer;
    KeyOn: Boolean;
  end;

  TMoonWaveDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FChip: TOPL4;
    FHeader, FPositions, FMap, FROM, FRAM, FOwnPatches, FToneInfo: TBytes;
    FPatterns: TArray<TWavePattern>;
    FChannels: array[0..23] of TWaveChannel;
    FPosition, FRow, FSpeed, FTickCount, FTranspose: Integer;
    FRefresh, FPhase: Double;
    FEnded: Boolean;
    FFourOp, FWaveCount: Integer;
    FFMHeader: TBytes;
    FFMChannels: array[0..17] of TFMChannel;
    FFMRegisters: array[0..511] of Byte;
    procedure InitializeFM;
    procedure WriteFM(RegisterID: Integer; Value: Byte);
    procedure SetFMInstrument(Channel, Instrument: Integer);
    procedure ApplyFMEvent(Channel, Event: Integer);
    procedure StepFM;
    procedure WriteFMPitch(Channel: Integer);
    class function ReadWave(Context: Pointer; Address: Cardinal; MemoryMode: Boolean): Byte; static;
    class procedure WriteWave(Context: Pointer; Address: Cardinal; Value: Byte; MemoryMode: Boolean); static;
    procedure LoadKit(const Kit: TBytes);
    procedure SetRefresh(Value: Byte);
    procedure WritePitch(Channel: Integer);
    procedure SetPatch(Channel, Slot: Integer);
    procedure StartNote(Channel, Note: Integer);
    procedure ApplyEvent(Channel, Event: Integer);
    procedure Tick;
    function PitchFor(const Voice: TWaveChannel; Note: Integer): Integer;
    function MapAddress(Index: Integer): Integer;
  public
    constructor Create(const Song, Kit: TBytes; FM: Boolean);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function WaveText(const Data: TBytes; Start, Count: Integer): string;
begin
  RequireBytes(Data, Start, Count);
  Result := Trim(TEncoding.ASCII.GetString(Data, Start, Count));
end;

function ResolveMoonKit(const Path: string; const Data: TBytes; NameOffset: Integer): TBytes;
var
  KitName, KitPath: String;
  C: Char;
  Kit: TBytes;
  Size: Cardinal;
  FS: TFileStream;
begin
  Result := nil;
  KitName := WaveText(Data, NameOffset, 8);
  KitPath := '';
  if (KitName <> '') and not SameText(KitName, 'NONE') then
  begin
    for C in KitName do
      if not CharInSet(C, ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '!', '#', '%', '@', '$', '(', ')']) then
        raise EArgumentException.Create('Invalid MoonBlaster wave kit name');
    KitPath := TPath.Combine(ExtractFilePath(Path), KitName + '.MWK');
  end;
  if (KitPath = '') or not TFile.Exists(KitPath) then
    KitPath := ChangeFileExt(Path, '.MWK');
  Kit := nil;
  if TFile.Exists(KitPath) then
  begin
    FS := TFileStream.Create(KitPath, fmOpenRead or fmShareDenyNone);
    try
      if FS.Size > WaveMemorySize + $4000 then
        raise EArgumentException.Create('MoonBlaster wave kit exceeds sample memory');
    finally
      FS.Free;
    end;
    Kit := TFile.ReadAllBytes(KitPath);
  end
  else if (KitName <> '') and not SameText(KitName, 'NONE') then
    raise EArgumentException.CreateFmt('MoonBlaster wave kit %s.MWK is missing', [KitName]);
  SetLength(Result, 8 + Length(Data) + Length(Kit));
  Result[0] := Ord('M');
  Result[1] := Ord('B');
  Result[2] := Ord('W');
  Result[3] := Ord('K');
  Size := Cardinal(Length(Data));
  Result[4] := Byte(Size);
  Result[5] := Byte(Size shr 8);
  Result[6] := Byte(Size shr 16);
  Result[7] := Byte(Size shr 24);
  if Length(Data) > 0 then
    Move(Data[0], Result[8], Length(Data));
  if Length(Kit) > 0 then
    Move(Kit[0], Result[8 + Length(Data)], Length(Kit));
end;

function ResolveMWM(const Path: string; const Data: TBytes): TBytes;
begin
  RequireBytes(Data, 0, 6);
  Result := ResolveMoonKit(Path, Data, 6 + 220 * Ord(Data[5] = 7) + 270);
end;

function ResolveMFM(const Path: string; const Data: TBytes): TBytes;
begin
  RequireBytes(Data, 0, 6);
  Result := ResolveMoonKit(Path, Data, 6 + 804);
end;

class function TMoonWaveDecoder.ReadWave(Context: Pointer; Address: Cardinal;
  MemoryMode: Boolean): Byte;
var Decoder: TMoonWaveDecoder;
begin
  Decoder := TMoonWaveDecoder(Context);
  if Address < WaveMemoryStart then
    Exit(Decoder.FROM[Address]);
  Result := Decoder.FRAM[Address - WaveMemoryStart];
end;

class procedure TMoonWaveDecoder.WriteWave(Context: Pointer; Address: Cardinal;
  Value: Byte; MemoryMode: Boolean);
begin
  if Address >= WaveMemoryStart then
    TMoonWaveDecoder(Context).FRAM[Address - WaveMemoryStart] := Value;
end;

constructor TMoonWaveDecoder.Create(const Song, Kit: TBytes; FM: Boolean);
var
  EditMode, Missing: Boolean;
  HeaderStart, HeaderSize, Count, PositionStart, PatternCount, Table, Cursor, Limit, At, Channel, Event: Integer;
  Position, Pattern, First, Row: Byte;
  SegmentStart: array[0..2] of Integer;
  SegmentSize: array[0..2] of Integer;
  SegmentData: array[0..2] of Integer;
  Reference, Segment, Offset: Word;
  Mask: Cardinal;
  Resource: TResourceStream;
  Patches: array[0..23] of Byte;
  // Переменные для симуляции длины трека
  SimPosition, SimRow, SimSpeed, SimTickCount, SimTotalTicks: Integer;
  SimPattern: TWavePattern;
  SimCommand: Byte;
  SimRefresh: Double;
begin
  inherited Create;
  RequireBytes(Song, 0, 6);
  if (WaveText(Song, 0, 4) <> 'MBMS') or (Song[4] <> $10) then
    raise EArgumentException.Create('Invalid MoonBlaster module');
  EditMode := not FM and (Song[5] = 7);
  HeaderStart := 6 + 220 * Ord(EditMode);
  HeaderSize := WaveHeaderSize;
  FWaveCount := 24;
  if FM then
  begin
    if Song[5] <> 1 then
      raise ENotSupportedException.Create('Unsupported MoonBlaster FM module mode');
    HeaderSize := FMHeaderSize;
    FWaveCount := 6;
  end
  else if not (Song[5] in [7, 8]) then
    raise EArgumentException.Create('Invalid MoonBlaster Wave module');
  RequireBytes(Song, HeaderStart, HeaderSize);
  if FM then
  begin
    FFMHeader := Copy(Song, HeaderStart, HeaderSize);
    FFourOp := FFMHeader[581];
    if FFourOp > 6 then
      raise EArgumentException.Create('Invalid MoonBlaster FM channel layout');
    SetLength(FHeader, WaveHeaderSize);
    FHeader[0] := FFMHeader[0];
    Move(FFMHeader[548], FHeader[2], 6);
    FHeader[26] := FFMHeader[554];
    FHeader[27] := Ord(FFMHeader[555] <> 0);
    Move(FFMHeader[575], FHeader[28], 6);
    Move(FFMHeader[582], FHeader[52], 48);
    Move(FFMHeader[648], FHeader[100], 6);
    Move(FFMHeader[654], FHeader[124], 32);
    Move(FFMHeader[686], FHeader[172], 32);
    Move(FFMHeader[718], FHeader[220], 50);
  end
  else
    FHeader := Copy(Song, HeaderStart, HeaderSize);
  Count := Integer(FHeader[0]) + 1;
  if Count > 220 then
    raise EArgumentException.Create('Invalid MoonBlaster Wave order count');
  PositionStart := HeaderStart + HeaderSize;
  if EditMode then
    PositionStart := 6;
  RequireBytes(Song, PositionStart, Count);
  FPositions := Copy(Song, PositionStart, Count);
  PatternCount := 0;
  for Position in FPositions do
    PatternCount := Max(PatternCount, Integer(Position) + 1);
  if PatternCount > 80 then
    raise EArgumentException.Create('Invalid MoonBlaster Wave pattern count');

  Table := HeaderStart + HeaderSize + Count * Ord(not EditMode);
  RequireBytes(Song, Table, PatternCount * 2);
  Cursor := Table + PatternCount * 2;

  SegmentStart[0] := HeaderSize + Count + PatternCount * 2;
  for Segment := 0 to High(SegmentStart) do
  begin
    RequireBytes(Song, Cursor, 3);
    if Song[Cursor + 2] = 0 then
      Break;
    SegmentSize[Segment] := LE16(Song, Cursor);
    Inc(Cursor, 3);
    SegmentData[Segment] := Cursor;
    RequireBytes(Song, Cursor, SegmentSize[Segment]);
    Inc(Cursor, SegmentSize[Segment]);
  end;

  SetLength(FPatterns, PatternCount);
  for Pattern in FPositions do
  begin
    if Length(FPatterns[Pattern]) <> 0 then
      Continue;
    Reference := LE16(Song, Table + 2 * Pattern);
    Segment := Reference shr 14;
    if Segment > High(SegmentStart) then
      raise EArgumentException.Create('Invalid MoonBlaster Wave pattern segment');
    Offset := (Reference and $3FFF) - SegmentStart[Segment];
    Limit := SegmentData[Segment] + SegmentSize[Segment];
    if (Offset < 0) or (Offset >= SegmentSize[Segment]) then
      raise EArgumentException.Create('Invalid MoonBlaster Wave pattern pointer');
    At := SegmentData[Segment] + Offset;
    SetLength(FPatterns[Pattern], 16);
    for Row := 0 to 15 do
    begin
      if At >= Limit then
        raise EArgumentException.Create('Truncated MoonBlaster Wave row');
      First := Song[At];
      Inc(At);
      if First <> $FF then
      begin
        if At + 3 > Limit then
          raise EArgumentException.Create('Truncated MoonBlaster Wave row mask');
        Mask := (Cardinal(Song[At]) shl 16) or (Cardinal(Song[At + 1]) shl 8) or Song[At + 2];
        Inc(At, 3);
        FPatterns[Pattern][Row][0] := First;
        for Channel := 1 to 24 do
          if (Mask and (Cardinal(1) shl (24 - Channel))) <> 0 then
          begin
            if At >= Limit then
              raise EArgumentException.Create('Truncated MoonBlaster Wave event');
            FPatterns[Pattern][Row][Channel] := Song[At];
            Inc(At);
          end;
      end;
      if FPatterns[Pattern][Row][24] = 24 then
      begin
        SetLength(FPatterns[Pattern], Row + 1);
        Break;
      end;
    end;
  end;

  FROM := TOPL4.LoadWaveROM;
  SetLength(FRAM, WaveMemorySize);
  if Length(Kit) > 0 then
    LoadKit(Kit);
  Resource := TResourceStream.Create(HInstance, 'MOONBLASTER_WAVE_MAP', PChar(10));
  try
    SetLength(FMap, Resource.Size);
    Resource.ReadBuffer(FMap[0], Length(FMap));
  finally
    Resource.Free;
  end;
  FChip := TOPL4.Create(Self, ReadWave, WriteWave);
  FInfo.FormatName := 'MWM';
  FInfo.Details := 'MoonBlaster Wave / Yamaha YMF278B (OPL4)';
  if FM then
  begin
    FInfo.FormatName := 'MFM';
    FInfo.Details := 'MoonBlaster FM / Yamaha YMF278B (OPL4)';
  end;
  if Length(Kit) = 0 then
  begin
    for Channel := 0 to FWaveCount - 1 do
      Patches[Channel] := FHeader[124 + EnsureRange(Integer(FHeader[100 + Channel]) - 1, 0, 47)];
    Missing := False;
    for Pattern in FPositions do
    begin
      if Length(FPatterns[Pattern]) = 0 then
        Continue;
      for Row := 0 to High(FPatterns[Pattern]) do
        for Channel := 0 to FWaveCount - 1 do
        begin
          Event := FPatterns[Pattern][Row][Channel + 24 - FWaveCount];
          if (Event >= 1) and (Event <= 96) and (Patches[Channel] >= 176) then
            Missing := True
          else if Event in [98..145] then
            Patches[Channel] := FHeader[124 + Event - 98];
        end;
      if Missing then
        Break;
    end;
    if Missing then
      FInfo.Details := FInfo.Details + ' / sample kit missing';
  end;
  FInfo.Title := WaveText(FHeader, 220, 50);
  FInfo.SampleRate := SampleRate;
  FInfo.Channels := 2;
  FInfo.TrackCount := 1;
  FInfo.DefaultTrack := 0;

  // Симуляция проигрывания для определения длины трека
  SimPosition := 0;
  SimRow := 0;
  SimSpeed := Max(2, FHeader[26]);
  SimTickCount := 1;
  SimTotalTicks := 0;

  case FHeader[27] of
    0: SimRefresh := 60;
    1: SimRefresh := 50;
  else
    SimRefresh := 1 / (FHeader[27] * 0.0000808) + 0.5;
  end;

  while True do
  begin
    Dec(SimTickCount);
    if SimTickCount > 0 then
    begin
      Inc(SimTotalTicks);
      if SimTotalTicks > 180000 then Break;
      Continue;
    end;

    if SimPosition >= Length(FPositions) then
      Break;

    SimPattern := FPatterns[FPositions[SimPosition]];
    if Length(SimPattern) = 0 then
    begin
      Inc(SimPosition);
      SimRow := 0;
      SimTickCount := SimSpeed;
      Inc(SimTotalTicks);
      if SimTotalTicks > 180000 then Break;
      Continue;
    end;

    SimCommand := SimPattern[SimRow][24];
    case SimCommand of
      1..23:
        SimSpeed := 25 - SimCommand;
      28..76:
        ;
      77..255:
        if FWaveCount = 24 then
          case (77 - SimCommand) and $FF of
            0: SimRefresh := 60;
            1: SimRefresh := 50;
          else
            SimRefresh := 1 / (((77 - SimCommand) and $FF) * 0.0000808) + 0.5;
          end;
    end;

    SimTickCount := SimSpeed;
    Inc(SimRow);
    if SimRow >= Length(SimPattern) then
    begin
      Inc(SimPosition);
      SimRow := 0;
    end;
    Inc(SimTotalTicks);

    if SimTotalTicks > 180000 then Break;
  end;

  FInfo.TrackDurations := [Max(1, SimTotalTicks) / SimRefresh];
end;

procedure TMoonWaveDecoder.LoadKit(const Kit: TBytes);
var EditMode, FromROM: Boolean;
    Count, At, SampleOffset, Tone, Header, Address: Integer;
    Size: Word;
begin
  RequireBytes(Kit, 0, 74);
  if (WaveText(Kit, 0, 4) <> 'MBMS') or (Kit[4] <> $10) or not (Kit[5] in [12, 13]) then
    raise EArgumentException.Create('Invalid MoonBlaster wave kit');
  EditMode := Kit[5] = 12;
  Count := Integer(Kit[9]);
  if Count > 48 then
    raise EArgumentException.Create('Invalid MoonBlaster wave kit patch count');
  FToneInfo := Copy(Kit, 10, 64);
  RequireBytes(Kit, 74, Count * 25);
  FOwnPatches := Copy(Kit, 74, Count * 25);
  At := 74 + Count * (25 + 16 * Ord(EditMode));
  SampleOffset := $300;
  for Tone := 0 to 63 do
    if (FToneInfo[Tone] and 1) <> 0 then
    begin
      Inc(At, 16 * Ord(EditMode));
      RequireBytes(Kit, At, 13);
      Header := Tone * 12;
      Address := WaveMemoryStart + SampleOffset;
      FromROM := (FToneInfo[Tone] and $20) <> 0;
      if FromROM then
        Address := (Address and $FFFF) or (Integer(Kit[At + 12]) shl 16);
      FRAM[Header] := ((Address shr 16) and $3F) or (FToneInfo[Tone] and $C0);
      FRAM[Header + 1] := (Address shr 8) and $FF;
      FRAM[Header + 2] := Address and $FF;
      Move(Kit[At + 2], FRAM[Header + 3], 9);
      Size := LE16(Kit, At + 11);
      Inc(At, 13);
      if not FromROM then
      begin
        RequireBytes(Kit, At, Size);
        RequireBytes(FRAM, SampleOffset, Size);
        if Size > 0 then
          Move(Kit[At], FRAM[SampleOffset], Size);
        Inc(At, Size);
        Inc(SampleOffset, Size);
      end;
    end;
end;

destructor TMoonWaveDecoder.Destroy;
begin
  FChip.Free;
  inherited;
end;

function TMoonWaveDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TMoonWaveDecoder.SetRefresh(Value: Byte);
begin
  case Value of
    0:
      FRefresh := 60;
    1:
      FRefresh := 50;
  else
    FRefresh := 1 / (Value * 0.0000808) + 0.5;
  end;
end;

procedure TMoonWaveDecoder.SetPatch(Channel, Slot: Integer);
begin
  Slot := EnsureRange(Slot, 0, 47);
  FChannels[Channel].Patch := FHeader[124 + Slot];
  FChannels[Channel].Level := (FHeader[172 + Slot] shl 2) and $FE;
end;

procedure TMoonWaveDecoder.SelectTrack(Index: Integer);
var Channel: Integer;
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('MoonBlaster Wave track index');
  FChip.Reset;
  FChip.WriteWave(2, $10);
  FChip.WriteWave($F8, $3F);
  FPosition := 0;
  FRow := 0;
  FTranspose := 0;
  FPhase := SampleRate;
  FEnded := False;
  FSpeed := Max(2, FHeader[26]);
  FTickCount := 1;
  SetRefresh(FHeader[27]);
  FillChar(FChannels, SizeOf(FChannels), 0);
  for Channel := 0 to FWaveCount - 1 do
  begin
    FChannels[Channel].Table := -1;
    SetPatch(Channel, Integer(FHeader[100 + Channel]) - 1);
    FChannels[Channel].Detune := ShortInt(FHeader[28 + Channel]) * 4;
    FChannels[Channel].Pan := FHeader[2 + Channel] and 15;
    FChip.WriteWave($68 + Channel, FChannels[Channel].Pan);
  end;
  if Length(FFMHeader) <> 0 then
    InitializeFM;
end;

function TMoonWaveDecoder.MapAddress(Index: Integer): Integer;
begin
  Result := Integer(LE16(FMap, Index * 2)) - WaveTableBase;
  RequireBytes(FMap, Result, 1);
end;

function TMoonWaveDecoder.PitchFor(const Voice: TWaveChannel; Note: Integer): Integer;
var Detune: Integer;
begin
  if Voice.Table < 0 then
    Exit(Voice.FixedPitch);
  Note := EnsureRange(Note, 0, 191);
  if Voice.Wave >= 384 then
    Result := LE16(FMap, Voice.Table + Note * 2)
  else
    Result := (LE16(FMap, Voice.Table + (Note mod 12) * 2) shl 1) +
      (((Note div 12 - 5) and 15) shl 12);
  Detune := Voice.Detune;
  if Detune >= 0 then
    Inc(Detune, $800);
  Result := (Result + Detune) and $F7FE;
end;

procedure TMoonWaveDecoder.WritePitch(Channel: Integer);
var Pitch: Integer;
begin
  Pitch := FChannels[Channel].Pitch;
  FChip.WriteWave($20 + Channel, (Pitch and $FE) or (FChannels[Channel].Wave shr 8));
  FChip.WriteWave($38 + Channel, (Pitch shr 8) or FChannels[Channel].Reverb);
end;

procedure TMoonWaveDecoder.StartNote(Channel, Note: Integer);
var Voice: PWaveChannel;
    OverrideAt, At, MinNote, Part: Integer;
    Tone, Kind: Byte;
begin
  Voice := @FChannels[Channel];
  OverrideAt := -1;
  Voice^.Mode := 0;
  Voice^.Table := -1;
  if Voice^.Patch >= 176 then
  begin
    At := (Voice^.Patch - 176) * 25;
    if At + 25 > Length(FOwnPatches) then
      Exit;
    if FOwnPatches[At] <> 0 then
      Note := EnsureRange(Note + FTranspose, 0, 191);
    Inc(At);
    MinNote := 0;
    for Part := 0 to 6 do
    begin
      if Note < FOwnPatches[At] then
        Break;
      MinNote := FOwnPatches[At];
      Inc(At, 3);
    end;
    Tone := FOwnPatches[At + 1];
    if (Tone >= 64) or ((FToneInfo[Tone] and 1) = 0) then
      Exit;
    Kind := (FToneInfo[Tone] shr 1) and 3;
    if Kind = 0 then
      Voice^.Table := MapAddress(177)
    else if Kind = 1 then
      Voice^.Table := MapAddress(176)
    else
      Voice^.Table := MapAddress(178);
    Voice^.Wave := 384 + Tone;
    Voice^.Note := FOwnPatches[At + 2] + Note - MinNote;
  end
  else
  begin
    At := MapAddress(Voice^.Patch);
    if (Voice^.Patch = 175) and (Note >= 36) then
    begin
      At := At + 8 + (Min(Note, 89) - 36) * 5;
      RequireBytes(FMap, At, 5);
      Voice^.Wave := FMap[At];
      Voice^.FixedPitch := LE16(FMap, At + 1) and $F7FE;
      OverrideAt := Integer(LE16(FMap, At + 3)) - WaveTableBase;
    end
    else
    begin
      RequireBytes(FMap, At, 8);
      if FMap[At] <> 0 then
        Note := EnsureRange(Note + FTranspose, 0, 191);
      OverrideAt := Integer(LE16(FMap, At + 1)) - WaveTableBase;
      Inc(At, 3);
      MinNote := 0;
      while Note >= FMap[At] do
      begin
        MinNote := FMap[At];
        Inc(At, 5);
        RequireBytes(FMap, At, 5);
      end;
      Voice^.Wave := FMap[At + 1] or ((FMap[At + 2] and 1) shl 8);
      Voice^.Note := Note + (FMap[At + 2] shr 1) - MinNote;
      Voice^.Table := Integer(LE16(FMap, At + 3)) - WaveTableBase;
    end;
  end;

  Voice^.Pitch := PitchFor(Voice^, Voice^.Note);
  FChip.WriteWave($68 + Channel, Voice^.Pan);
  WritePitch(Channel);
  FChip.WriteWave(8 + Channel, Voice^.Wave and $FF);
  if OverrideAt >= 0 then
  begin
    RequireBytes(FMap, OverrideAt, 1);
    FChip.WriteWave($80 + Channel, FMap[OverrideAt]);
    Inc(OverrideAt);
    while (OverrideAt + 1 < Length(FMap)) and (FMap[OverrideAt] in [$98, $B0, $C8, $E0]) do
    begin
      FChip.WriteWave(FMap[OverrideAt] + Channel, FMap[OverrideAt + 1]);
      Inc(OverrideAt, 2);
    end;
  end;
  FChip.WriteWave($50 + Channel, Voice^.Level or 1);
  FChip.WriteWave($68 + Channel, $80 or Voice^.Pan);
end;

procedure TMoonWaveDecoder.ApplyEvent(Channel, Event: Integer);
var Voice: PWaveChannel;
const
  ExtraLFO: array[0..8] of Byte = (49, 50, 51, 52, 53, 54, 55, 58, 3);
begin
  Voice := @FChannels[Channel];
  case Event of
    1..96:
      StartNote(Channel, Event - 1);
    97:
      begin
        Voice^.Mode := 0;
        FChip.WriteWave($68 + Channel, FChip.ReadWave($68 + Channel) and $7F);
      end;
    98..145:
      SetPatch(Channel, Event - 98);
    146..177:
      begin
        Voice^.Level := (177 - Event) * 8;
        FChip.WriteWave($50 + Channel, Voice^.Level);
      end;
    178..192:
      begin
        Voice^.Pan := (Event - 185) and 15;
        FChip.WriteWave($68 + Channel, (FChip.ReadWave($68 + Channel) and $F0) or Voice^.Pan);
      end;
    193..211:
      begin
        Voice^.Mode := 0;
        Inc(Voice^.Note, Event - 202);
        Voice^.Pitch := PitchFor(Voice^, Voice^.Note);
        WritePitch(Channel);
      end;
    212..230:
      begin
        Voice^.Mode := 1;
        Voice^.Bend := (Event - 221) * 4;
      end;
    231..237:
      Voice^.Detune := (Event - 234) * 8;
    238..240:
      begin
        Voice^.Mode := Event - 236;
        Voice^.ModulationPosition := 0;
      end;
    241:
      Voice^.Reverb := 8;
    242:
      FChip.WriteWave($68 + Channel, FChip.ReadWave($68 + Channel) or $40);
    243, 244:
      FChip.WriteWave($68 + Channel, FChip.ReadWave($68 + Channel) xor $20);
    245:
      Voice^.Reverb := 0;
    246..254:
      begin
        FChip.WriteWave($80 + Channel, ExtraLFO[Event - 246]);
        FChip.WriteWave($E0 + Channel, 5 * Ord(Event = 253));
      end;
  end;
end;

procedure TMoonWaveDecoder.WriteFM(RegisterID: Integer; Value: Byte);
var Port: Integer;
begin
  FFMRegisters[RegisterID] := Value;
  Port := (RegisterID shr 8) * 2;
  FChip.WritePort(Port, RegisterID and $FF);
  FChip.WritePort(Port + 1, Value);
end;

procedure TMoonWaveDecoder.InitializeFM;
const
  ChannelOrder: array[0..17] of Integer =
    (17, 16, 15, 8, 7, 6, 14, 11, 13, 10, 12, 9, 5, 2, 4, 1, 3, 0);
  Operators: array[0..8] of Integer = (0, 1, 2, 8, 9, 10, 16, 17, 18);
  var Channel: Integer;
  var Physical, Bank, Index: Integer;
begin
  FillChar(FFMChannels, SizeOf(FFMChannels), 0);
  FillChar(FFMRegisters, SizeOf(FFMRegisters), 0);
  WriteFM($105, 3);
  WriteFM($104, (1 shl FFourOp) - 1);
  WriteFM($BD, FFMHeader[556]);
  FChip.WriteWave($F8, $1B);
  for Channel := 0 to 17 - FFourOp do
  begin
    if Channel < FFourOp then
      Physical := Channel mod 3 + (Channel div 3) * 9
    else
      Physical := ChannelOrder[Channel - FFourOp];
    Bank := (Physical div 9) shl 8;
    Index := Physical mod 9;
    FFMChannels[Channel].RegisterBase := Bank + Index;
    FFMChannels[Channel].OperatorBase := Bank + Operators[Index];
    FFMChannels[Channel].PairOperatorBase := -1;
    if Channel < FFourOp then
      FFMChannels[Channel].PairOperatorBase := Bank + Operators[Index + 3];
    FFMChannels[Channel].Pan := FFMHeader[530 + Channel] and 3;
    FFMChannels[Channel].Detune := ShortInt(FFMHeader[557 + Channel]);
    FFMChannels[Channel].Modulation := -1;
    SetFMInstrument(Channel, FFMHeader[630 + Channel]);
  end;
end;

procedure TMoonWaveDecoder.SetFMInstrument(Channel, Instrument: Integer);
var
  At, Base, Pair, Group, RegisterID: Integer;
  Voice: TFMChannel;
  Paired: Boolean;
begin
  Voice := FFMChannels[Channel];
  Paired := Voice.PairOperatorBase >= 0;
  if Paired then
    At := 266 + EnsureRange(Instrument - 1, 0, 11) * 22
  else
    At := 2 + EnsureRange(Instrument - 1, 0, 23) * 11;
  FFMChannels[Channel].Instrument := Instrument;
  FFMChannels[Channel].Bend := 0;
  FFMChannels[Channel].Modulation := -1;
  for Pair := 0 to Ord(Paired) do
  begin
    Base := Voice.OperatorBase;
    if Pair = 1 then
      Base := Voice.PairOperatorBase;
    for Group := 0 to 4 do
    begin
      RegisterID := $20 + Group * $20;
      if Group = 4 then
        RegisterID := $E0;
      WriteFM(Base + RegisterID, FFMHeader[At + Pair * 10 + Group * 2]);
      WriteFM(Base + RegisterID + 3, FFMHeader[At + Pair * 10 + Group * 2 + 1]);
    end;
    WriteFM(Voice.RegisterBase + $C0 + Pair * 3,
      (FFMHeader[At + 10 + Ord(Paired) * 10 + Pair] and $0F) or (Voice.Pan shl 4));
  end;
end;

procedure TMoonWaveDecoder.WriteFMPitch(Channel: Integer);
var Voice: TFMChannel;
begin
  Voice := FFMChannels[Channel];
  WriteFM(Voice.RegisterBase + $A0, Voice.Pitch and $FF);
  WriteFM(Voice.RegisterBase + $B0, ((Voice.Pitch shr 8) and $1F) or (Ord(Voice.KeyOn) shl 5));
end;

function FMNoteToPitch(Note, Detune: Integer): Integer;
const
  FNumbers: array[0..11] of Word = ($15A, $16E, $184, $19B, $1B3, $1CD, $1E9, $206, $224, $245, $268, $28C);
begin
  Note := EnsureRange(Note, 0, 95);
  Result := EnsureRange((Note div 12) * $400 + FNumbers[Note mod 12] + Detune, 0, $1FFF);
end;

procedure TMoonWaveDecoder.ApplyFMEvent(Channel, Event: Integer);
var Base, Reg, Pan: Integer;
begin
  Base := FFMChannels[Channel].RegisterBase;
  case Event of
    1..96:
      begin
        FFMChannels[Channel].KeyOn := False;
        WriteFMPitch(Channel);
        FFMChannels[Channel].Note := Event - 1 + FTranspose;
        FFMChannels[Channel].Pitch := FMNoteToPitch(FFMChannels[Channel].Note, FFMChannels[Channel].Detune);
        FFMChannels[Channel].KeyOn := True;
        FFMChannels[Channel].Bend := 0;
        FFMChannels[Channel].Modulation := -1;
        WriteFMPitch(Channel);
      end;
    97:
      begin
        FFMChannels[Channel].KeyOn := False;
        FFMChannels[Channel].Bend := 0;
        FFMChannels[Channel].Modulation := -1;
        WriteFMPitch(Channel);
      end;
    98..121:
      SetFMInstrument(Channel, Event - 97);
    122..185:
      begin
        Reg := $43 + FFMChannels[Channel].OperatorBase;
        WriteFM(Reg, (FFMRegisters[Reg] and $C0) or (Event - 122));
        if FFMChannels[Channel].PairOperatorBase >= 0 then
        begin
          Reg := $43 + FFMChannels[Channel].PairOperatorBase;
          WriteFM(Reg, (FFMRegisters[Reg] and $C0) or (Event - 122));
        end;
      end;
    186..188:
      begin
        Pan := Event - 185;
        FFMChannels[Channel].Pan := Pan;
        WriteFM(Base + $C0, (FFMRegisters[Base + $C0] and $0F) or (Pan shl 4));
        if FFMChannels[Channel].PairOperatorBase >= 0 then
          WriteFM(Base + $C3, (FFMRegisters[Base + $C3] and $0F) or (Pan shl 4));
      end;
    189..207:
      begin
        Inc(FFMChannels[Channel].Note, Event - 198);
        FFMChannels[Channel].Pitch := FMNoteToPitch(FFMChannels[Channel].Note, FFMChannels[Channel].Detune);
        FFMChannels[Channel].Bend := 0;
        FFMChannels[Channel].Modulation := -1;
        WriteFMPitch(Channel);
      end;
    208..226:
      begin
        FFMChannels[Channel].Bend := (Event - 217) * 2;
        FFMChannels[Channel].Modulation := -1;
      end;
    227..239:
      begin
        Reg := $40 + FFMChannels[Channel].OperatorBase;
        WriteFM(Reg, (FFMRegisters[Reg] and $C0) or EnsureRange((FFMRegisters[Reg] and $3F) + Event - 233, 0, 63));
      end;
    240..246:
      FFMChannels[Channel].Detune := (Event - 243) * 2;
    247..249:
      begin
        FFMChannels[Channel].Modulation := Event - 247;
        FFMChannels[Channel].ModulationPosition := 0;
        FFMChannels[Channel].Bend := 0;
      end;
  end;
end;

procedure TMoonWaveDecoder.StepFM;
var Channel, Step, Modulation, At, Position: Integer;
begin
  for Channel := 0 to 17 - FFourOp do
  begin
    Step := FFMChannels[Channel].Bend;
    Modulation := FFMChannels[Channel].Modulation;
    if Modulation >= 0 then
    begin
      At := 582 + Modulation * 16;
      Position := FFMChannels[Channel].ModulationPosition;
      Step := ShortInt(FFMHeader[At + Position]);
      Position := (Position + 1) and 15;
      if FFMHeader[At + Position] = 10 then
        Position := 0;
      FFMChannels[Channel].ModulationPosition := Position;
    end;
    if Step <> 0 then
    begin
      FFMChannels[Channel].Pitch := EnsureRange(FFMChannels[Channel].Pitch + Step, 0, $1FFF);
      WriteFMPitch(Channel);
    end;
  end;
end;
{
procedure TMoonWaveDecoder.Tick;
var Channel, Step, At: Integer;
    Voice: PWaveChannel;
    Pattern: TWavePattern;
    Event, Command: Byte;
begin
  if Length(FFMHeader) <> 0 then
    StepFM;
  for Channel := 0 to FWaveCount - 1 do
  begin
    Voice := @FChannels[Channel];
    if Voice^.Mode = 0 then
      Continue;
    Step := Voice^.Bend;
    if Voice^.Mode > 1 then
    begin
      At := 52 + (Voice^.Mode - 2) * 16;
      Step := ShortInt(FHeader[At + Voice^.ModulationPosition]) * 4;
      Voice^.ModulationPosition := (Voice^.ModulationPosition + 1) and 15;
      if FHeader[At + Voice^.ModulationPosition] = 10 then
        Voice^.ModulationPosition := 0;
    end;
    Inc(Voice^.Pitch, Step);
    if (Voice^.Pitch and $800) <> 0 then
      if Step < 0 then
        Voice^.Pitch := Voice^.Pitch and $F7FE
      else
        Inc(Voice^.Pitch, $800);
    Voice^.Pitch := Voice^.Pitch and $FFFE;
    WritePitch(Channel);
  end;

  Dec(FTickCount);
  if FTickCount > 0 then
    Exit;

  if FPosition >= Length(FPositions) then
  begin
    FPosition := 0;
    FRow := 0;
    FTickCount := FSpeed;
    Exit;
  end;

  Pattern := FPatterns[FPositions[FPosition]];
  if Length(FFMHeader) <> 0 then
    for Channel := 0 to 17 - FFourOp do
      ApplyFMEvent(Channel, Pattern[FRow][Channel]);
  for Channel := 0 to FWaveCount - 1 do
  begin
    Event := Pattern[FRow][Channel + (24 - FWaveCount)];
    if (FWaveCount = 6) and (Event = 241) then
      Event := 242;
    if (FWaveCount = 24) or (Event <= 242) then
      ApplyEvent(Channel, Event);
  end;
  Command := Pattern[FRow][24];
  case Command of
    1..23:
      FSpeed := 25 - Command;
    28..76:
      FTranspose := Command - 52;
    77..255:
      if FWaveCount = 24 then
        SetRefresh((77 - Command) and $FF);
  end;
  FTickCount := FSpeed;
  Inc(FRow);
  if FRow >= Length(Pattern) then
  begin
    FRow := 0;
    Inc(FPosition);
  end;
end;
}

procedure TMoonWaveDecoder.Tick;
var Channel, Step, At: Integer;
    Voice: PWaveChannel;
    Pattern: TWavePattern;
    Event, Command: Byte;
begin
  if Length(FFMHeader) <> 0 then
    StepFM;
  for Channel := 0 to FWaveCount - 1 do
  begin
    Voice := @FChannels[Channel];
    if Voice^.Mode = 0 then
      Continue;
    Step := Voice^.Bend;
    if Voice^.Mode > 1 then
    begin
      At := 52 + (Voice^.Mode - 2) * 16;
      Step := ShortInt(FHeader[At + Voice^.ModulationPosition]) * 4;
      Voice^.ModulationPosition := (Voice^.ModulationPosition + 1) and 15;
      if FHeader[At + Voice^.ModulationPosition] = 10 then
        Voice^.ModulationPosition := 0;
    end;
    Inc(Voice^.Pitch, Step);
    if (Voice^.Pitch and $800) <> 0 then
      if Step < 0 then
        Voice^.Pitch := Voice^.Pitch and $F7FE
      else
        Inc(Voice^.Pitch, $800);
    Voice^.Pitch := Voice^.Pitch and $FFFE;
    WritePitch(Channel);
  end;

  Dec(FTickCount);
  if FTickCount > 0 then
    Exit;

  // === ИСПРАВЛЕНИЕ LOOP ===
  if FPosition >= Length(FPositions) then
  begin
    // Сбрасываем позицию в начало
    FPosition := 0;
    FRow := 0;
    // Сбрасываем глобальные состояния трека к исходным значениям из заголовка
    FTranspose := 0;
    FSpeed := Max(2, FHeader[26]);
    SetRefresh(FHeader[27]);

    // ВАЖНО: Мы НЕ делаем Exit здесь!
    // Код должен пойти дальше и обработать 0-ю строку 0-й позиции на этом же тике,
    // чтобы не пропустить начало трека.
  end;

  Pattern := FPatterns[FPositions[FPosition]];

  // Защита от битых файлов с пустыми паттернами
  if Length(Pattern) = 0 then
  begin
    Inc(FPosition);
    FRow := 0;
    FTickCount := FSpeed;
    Exit;
  end;

  if Length(FFMHeader) <> 0 then
    for Channel := 0 to 17 - FFourOp do
      ApplyFMEvent(Channel, Pattern[FRow][Channel]);

  for Channel := 0 to FWaveCount - 1 do
  begin
    Event := Pattern[FRow][Channel + (24 - FWaveCount)];
    if (FWaveCount = 6) and (Event = 241) then
      Event := 242;
    if (FWaveCount = 24) or (Event <= 242) then
      ApplyEvent(Channel, Event);
  end;

  Command := Pattern[FRow][24];
  case Command of
    1..23:
      FSpeed := 25 - Command;
    28..76:
      FTranspose := Command - 52;
    77..255:
      if FWaveCount = 24 then
        SetRefresh((77 - Command) and $FF);
  end;

  FTickCount := FSpeed;
  Inc(FRow);
  if FRow >= Length(Pattern) then
  begin
    FRow := 0;
    Inc(FPosition);
  end;
end;

function TMoonWaveDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var L, R: Double;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while (Result < Frames) and not FEnded do
  begin
    if FPhase >= SampleRate then
    begin
      FPhase := FPhase - SampleRate;
      Tick;
      if FEnded then
        Break;
    end;
    FPhase := FPhase + FRefresh;

    FChip.AdvanceClocks(OPL4ClocksPerSample);
    FChip.Sample(L, R);
    Samples[Result * 2] := EnsureRange(Round(L * 32768), -32768, 32767);
    Samples[Result * 2 + 1] := EnsureRange(Round(R * 32768), -32768, 32767);
    Inc(Result);
  end;
end;

function TMoonWaveDecoder.SeekTo(Seconds: Double): Double;
var
  Target, Done, Remaining, SamplesPerTick: Int64;
  TickCounter: Integer;
begin
  ValidateSeekSeconds(Seconds);

  // Сбрасываем состояние в начало
  SelectTrack(0);

  Target := Round(Seconds * SampleRate);
  Done := 0;

  SamplesPerTick := Round(SampleRate / FRefresh);
  if SamplesPerTick <= 0 then
    SamplesPerTick := 1;

  // Предохранитель: ограничиваем количество тиков, чтобы избежать вечного цикла
  // при перемотке зацикленного трека на большое время.
  TickCounter := Round(Seconds * FRefresh) + 1000;

  while (Done < Target) and (TickCounter > 0) do
  begin
    Tick;
    Dec(TickCounter);

    Remaining := Target - Done;
    if Remaining < SamplesPerTick then
    begin
      Inc(Done, Remaining);
      Break;
    end
    else
    begin
      Inc(Done, SamplesPerTick);
    end;
  end;

  Result := Done / SampleRate;
end;

function OpenMoonSound(const Data: TBytes; FM: Boolean): ITuneDecoder;
var Size: Cardinal;
begin
  if (Length(Data) < 8) or (WaveText(Data, 0, 4) <> 'MBWK') then
    Exit(TMoonWaveDecoder.Create(Data, nil, FM));
  Size := LE32(Data, 4);
  if Size > Cardinal(Length(Data) - 8) then
    raise EArgumentException.Create('Invalid MoonBlaster Wave data');
  Result := TMoonWaveDecoder.Create(Copy(Data, 8, Size), Copy(Data, 8 + Size, MaxInt), FM);
end;

function OpenMWM(const Data: TBytes): ITuneDecoder;
begin
  Result := OpenMoonSound(Data, False);
end;

function OpenMFM(const Data: TBytes): ITuneDecoder;
begin
  Result := OpenMoonSound(Data, True);
end;

initialization
  TTuneDecoders.RegisterFormat('.mwm', 'MoonBlaster Wave', OpenMWM);
  TTuneDecoders.RegisterDataLoader('.mwm', ResolveMWM);
  TTuneDecoders.RegisterFormat('.mfm', 'MoonBlaster FM', OpenMFM);
  TTuneDecoders.RegisterDataLoader('.mfm', ResolveMFM);

end.
