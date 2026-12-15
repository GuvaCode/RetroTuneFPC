unit Amiga.FC;

{$mode objfpc}{$H+}
{$R-}{$Q-}

interface

uses
  SysUtils, Math;

type
  TFCByteArray = array of Byte;

  // Точная эмуляция PaulaVoice из C++
  TPaulaVoice = record
    PaulaStart: Integer;
    PaulaLength: Integer;
    PaulaPeriod: Integer;
    PaulaVolume: Integer;

    IsOn: Boolean;
    Looping: Boolean;
    StartPtr: Integer;
    EndPtr: Integer;
    Length: Integer;
    RepeatStart: Integer;
    RepeatEnd: Integer;
    RepeatLength: Integer;

    CurPeriod: Integer;
    StepSpeed: Integer;
    StepSpeedPnt: Integer;
    StepSpeedAddPnt: Integer;
  end;

  TFCVoice = record
    Active: Boolean;
    Period: Integer;
    Volume: Integer;

    TrackStart: Integer;
    TrackEnd: Integer;
    TrackPos: Integer;

    PattStart: Integer;
    PattPos: Integer;

    Transpose: ShortInt;
    SoundTranspose: ShortInt;
    SeqTranspose: ShortInt;

    NoteValue: Integer;

    PortaInfo: Byte;
    PortaOffs: Integer;
    PortDelayFlag: Byte;

    VolSeq: Integer;
    VolSeqPos: Integer;
    SndSeq: Integer;
    SndSeqPos: Integer;

    EnvelopeSpeed: Byte;
    EnvelopeCount: Byte;
    VolSlideSpeed: Byte;
    VolSlideTime: Byte;
    VolSustainTime: Byte;
    VolSlideDelayFlag: Byte;

    VibFlag: Byte;
    VibDelay: Byte;
    VibSpeed: Byte;
    VibAmpl: Byte;
    VibCurOffs: Byte;

    PitchBendSpeed: ShortInt;
    PitchBendTime: Byte;
    PitchBendDelayFlag: Byte;

    SndModSustainTime: Byte;

    Paula: TPaulaVoice;

    DmaMask: Integer;
    PSampleStart: Integer;
    RepeatOffset: Integer;
    RepeatLength: Integer;
    RepeatDelay: Integer;
    LastWaveNum: Integer;
  end;

  TFCSound = record
    Start: Integer;
    Len: Integer;
    RepOffs: Integer;
    RepLen: Integer;
  end;

  { TFCModule }

  TFCModule = class
  private
    FData: TFCByteArray;
    FDataLen: Integer;
    FTitle: string;

    FIsSMOD: Boolean;
    FIsFC14: Boolean;

    FTrackTable: Integer;
    FPatterns: Integer;
    FSndModSeqs: Integer;
    FVolModSeqs: Integer;
    FSilence: Integer;

    FUsedPatterns: Integer;
    FUsedSndModSeqs: Integer;
    FUsedVolModSeqs: Integer;

    FSpeed: Integer;
    FCount: Integer;
    FRScount: Integer;
    FEnabled: Boolean;
    FEnded: Boolean;
    FDmaFlags: Integer;

    FVoices: array[0..3] of TFCVoice;
    FSounds: array[0..89] of TFCSound;

    FSampleRate: Integer;

    FTickSamplesLeft: Integer;
    FTickSamplesTotal: Integer;

    FDebugTick: Integer;

    procedure LoadModule(const Data: TFCByteArray);
    procedure InitSilence;
    procedure ResetVoices;

    function ReadU8(P: Integer): Integer;
    function ReadS8(P: Integer): Integer;
    function ReadU16(P: Integer): Integer;
    function ReadU32(P: Integer): Cardinal;

    procedure PaulaOff(var V: TPaulaVoice);
    procedure PaulaOn(var V: TPaulaVoice);
    procedure PaulaTakeNextBuf(var V: TPaulaVoice);

    procedure NextNote(var V: TFCVoice; ChannelIndex: Integer);
    procedure SetWave(var V: TFCVoice; Num: Integer);
    procedure ReadSeqTranspose(var V: TFCVoice);
    procedure ProcessModulation(var V: TFCVoice);
    procedure ReadModCommand(var V: TFCVoice);
    procedure ReadModCommandRecurse(var V: TFCVoice; var Depth: Integer);
    procedure ProcessPerVol(var V: TFCVoice);
    procedure VolSlide(var V: TFCVoice);
    procedure KillChannel(var V: TFCVoice);

    function GetDurationMs: Cardinal;    // Длительность в миллисекундах (удобнее для UI)
  public
    constructor Create(const Data: TFCByteArray);
    procedure Reset;
    procedure SetSampleRate(Value: Integer);
    function Sample(out Left, Right: SmallInt): Boolean;
    function Skip(Frames: Integer): Integer;
    function FrameCount: Int64;
    property IsEnded: Boolean read FEnded; // <-- ДОБАВЛЕНО ДЛЯ КОНТРОЛЯ КОНЦА ТРЕКА

    property Title: string read FTitle;
    property SampleRate: Integer read FSampleRate write SetSampleRate;
  end;

implementation

const
  CHANNELS = 4;
  TRACKTAB_ENTRY_LENGTH = 13;
  PATTERN_LENGTH = 64;
  PATTERN_BREAK = $49;

  SMOD_SONGTAB_OFFSET = $64;
  FC14_SMPHEADERS_OFFSET = $28;
  FC14_WAVEHEADERS_OFFSET = $64;
  FC14_SONGTAB_OFFSET = $B4;

  SNDMOD_LOOP = $E0;
  SNDMOD_END = $E1;
  SNDMOD_SETWAVE = $E2;
  SNDMOD_NEWVIB = $E3;
  SNDMOD_CHANGEWAVE = $E4;
  SNDMOD_NEWSEQ = $E7;
  SNDMOD_SUSTAIN = $E8;
  SNDMOD_SETPACKWAVE = $E9;
  SNDMOD_PITCHBEND = $EA;

  ENVELOPE_LOOP = $E0;
  ENVELOPE_END = $E1;
  ENVELOPE_SUSTAIN = $E8;
  ENVELOPE_SLIDE = $EA;

  RECURSE_LIMIT = 64;
  AMIGA_CLOCK_PAL = 3546895;

  FCPeriods: array[0..131] of Word = (
    $06b0, $0650, $05f4, $05a0, $054c, $0500, $04b8, $0474,
    $0434, $03f8, $03c0, $038a,
    $0358, $0328, $02fa, $02d0, $02a6, $0280, $025c, $023a,
    $021a, $01fc, $01e0, $01c5,
    $01ac, $0194, $017d, $0168, $0153, $0140, $012e, $011d,
    $010d, $00fe, $00f0, $00e2,
    $00d6, $00ca, $00be, $00b4, $00aa, $00a0, $0097, $008f,
    $0087, $007f, $0078, $0071,
    $0071, $0071, $0071, $0071, $0071, $0071, $0071, $0071,
    $0071, $0071, $0071, $0071,
    $0d60, $0ca0, $0be8, $0b40, $0a98, $0a00, $0970, $08e8,
    $0868, $07f0, $0780, $0714,
    $06b0, $0650, $05f4, $05a0, $054c, $0500, $04b8, $0474,
    $0434, $03f8, $03c0, $038a,
    $0358, $0328, $02fa, $02d0, $02a6, $0280, $025c, $023a,
    $021a, $01fc, $01e0, $01c5,
    $01ac, $0194, $017d, $0168, $0153, $0140, $012e, $011d,
    $010d, $00fe, $00f0, $00e2,
    $00d6, $00ca, $00be, $00b4, $00aa, $00a0, $0097, $008f,
    $0087, $007f, $0078, $0071,
    $0071, $0071, $0071, $0071, $0071, $0071, $0071, $0071,
    $0071, $0071, $0071, $0071
  );

  SMOD_waveInfo: array[0..47*4-1] of Word = (
    0, 16, 0, 16,   32, 16, 0, 16,   64, 16, 0, 16,   96, 16, 0, 16,
    128, 16, 0, 16, 160, 16, 0, 16, 192, 16, 0, 16,  224, 16, 0, 16,
    256, 16, 0, 16, 288, 16, 0, 16, 320, 16, 0, 16,  352, 16, 0, 16,
    384, 16, 0, 16, 416, 16, 0, 16, 448, 16, 0, 16,  480, 16, 0, 16,
    512, 16, 0, 16, 544, 16, 0, 16, 576, 16, 0, 16,  608, 16, 0, 16,
    640, 16, 0, 16, 672, 16, 0, 16, 704, 16, 0, 16,  736, 16, 0, 16,
    768, 16, 0, 16, 800, 16, 0, 16, 832, 16, 0, 16,  864, 16, 0, 16,
    896, 16, 0, 16, 928, 16, 0, 16, 960, 16, 0, 16,  992, 16, 0, 16,
    1024, 8, 0, 8, 1040, 8, 0, 8, 1056, 8, 0, 8, 1072, 8, 0, 8,
    1088, 8, 0, 8, 1104, 8, 0, 8, 1120, 8, 0, 8, 1136, 8, 0, 8,
    1152, 16, 0, 16, 1184, 8, 0, 8, 1200, 16, 0, 16, 1232, 16, 0, 16,
    1264, 8, 0, 8, 1280, 8, 0, 8, 1296, 24, 0, 24
  );

  SMOD_waveforms: array[0..1343] of Byte = (
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $3f,$37,$2f,$27,$1f,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$37,$2f,$27,$1f,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$2f,$27,$1f,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$27,$1f,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$1f,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$17,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$0f,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$07,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$ff,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$07,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$0f,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$90,$17,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$90,$98,$1f,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$90,$98,$a0,$27,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$90,$98,$a0,$a8,$2f,$37,
    $c0,$c0,$d0,$d8,$e0,$e8,$f0,$f8,$00,$f8,$f0,$e8,$e0,$d8,$d0,$c8,
    $c0,$b8,$b0,$a8,$a0,$98,$90,$88,$80,$88,$90,$98,$a0,$a8,$b0,$37,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,$7f,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,
    $81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$81,$7f,$7f,$7f,
    $80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,
    $80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$7f,$7f,
    $80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,
    $80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$80,$7f,
    $80,$80,$80,$80,$80,$80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$80,$80,$80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$80,$80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,$7f,
    $80,$80,$90,$98,$a0,$a8,$b0,$b8,$c0,$c8,$d0,$d8,$e0,$e8,$f0,$f8,
    $00,$08,$10,$18,$20,$28,$30,$38,$40,$48,$50,$58,$60,$68,$70,$7f,
    $80,$80,$a0,$b0,$c0,$d0,$e0,$f0,$00,$10,$20,$30,$40,$50,$60,$70,
    $45,$45,$79,$7d,$7a,$77,$70,$66,$61,$58,$53,$4d,$2c,$20,$18,$12,
    $04,$db,$d3,$cd,$c6,$bc,$b5,$ae,$a8,$a3,$9d,$99,$93,$8e,$8b,$8a,
    $45,$45,$79,$7d,$7a,$77,$70,$66,$5b,$4b,$43,$37,$2c,$20,$18,$12,
    $04,$f8,$e8,$db,$cf,$c6,$be,$b0,$a8,$a4,$9e,$9a,$95,$94,$8d,$83,
    $00,$00,$40,$60,$7f,$60,$40,$20,$00,$e0,$c0,$a0,$80,$a0,$c0,$e0,
    $00,$00,$40,$60,$7f,$60,$40,$20,$00,$e0,$c0,$a0,$80,$a0,$c0,$e0,
    $80,$80,$90,$98,$a0,$a8,$b0,$b8,$c0,$c8,$d0,$d8,$e0,$e8,$f0,$f8,
    $00,$08,$10,$18,$20,$28,$30,$38,$40,$48,$50,$58,$60,$68,$70,$7f,
    $80,$80,$a0,$b0,$c0,$d0,$e0,$f0,$00,$10,$20,$30,$40,$50,$60,$70
  );

function TFCModule.ReadU8(P: Integer): Integer;
begin
  if (P < 0) or (P >= FDataLen) then Result := 0
  else Result := FData[P];
end;

function TFCModule.ReadS8(P: Integer): Integer;
begin
  if (P < 0) or (P >= FDataLen) then Result := 0
  else Result := ShortInt(FData[P]);
end;

function TFCModule.ReadU16(P: Integer): Integer;
begin
  if (P < 0) or (P + 1 >= FDataLen) then Result := 0
  else Result := (FData[P] shl 8) or FData[P + 1];
end;

function TFCModule.ReadU32(P: Integer): Cardinal;
begin
  if (P < 0) or (P + 3 >= FDataLen) then Result := 0
  else Result := (Cardinal(ReadU16(P)) shl 16) or ReadU16(P + 2);
end;

procedure TFCModule.PaulaOff(var V: TPaulaVoice);
begin
  V.IsOn := False;
  V.PaulaPeriod := 0;
  V.PaulaVolume := 0;
end;

procedure TFCModule.PaulaOn(var V: TPaulaVoice);
begin
  PaulaTakeNextBuf(V);
  V.IsOn := True;
end;

procedure TFCModule.PaulaTakeNextBuf(var V: TPaulaVoice);
var
  Len: Integer;
begin
  if not V.IsOn then
  begin
    V.StartPtr := V.PaulaStart;
    Len := V.PaulaLength * 2;
    if Len = 0 then Len := 1;
    V.Length := Len;
    V.EndPtr := V.StartPtr + Len;
  end;

  V.RepeatStart := V.PaulaStart;
  V.RepeatLength := V.PaulaLength * 2;
  if V.RepeatLength = 0 then V.RepeatLength := 1;
  V.RepeatEnd := V.RepeatStart + V.RepeatLength;
end;

constructor TFCModule.Create(const Data: TFCByteArray);
begin
  inherited Create;
  FSampleRate := 44100; // Значение по умолчанию, можно изменить через свойство
  FDebugTick := 0;
  LoadModule(Data);
  Reset;
end;

procedure TFCModule.SetSampleRate(Value: Integer);
var C: Integer;
begin
  if Value > 0 then
  begin
    FSampleRate := Value;
    // Сбрасываем CurPeriod, чтобы StepSpeed пересчитался для новой частоты
    for C := 0 to CHANNELS - 1 do
      FVoices[C].Paula.CurPeriod := 0;
  end;
end;

procedure TFCModule.LoadModule(const Data: TFCByteArray);
var
  Sam, Wave, SampleOffset, SampleHeader, WaveOffset, WaveHeader,
  SampleLength, Pos, WaveBase: Integer;
begin
  FData := Copy(Data, 0, Length(Data));
  FDataLen := Length(FData);

  if FDataLen < 6 then
    raise Exception.Create('FC: data too short');

  FIsSMOD := (ReadU8(0) = $53) and (ReadU8(1) = $4D) and
             (ReadU8(2) = $4F) and (ReadU8(3) = $44) and (ReadU8(4) = 0);
  FIsFC14 := (ReadU8(0) = $46) and (ReadU8(1) = $43) and
             (ReadU8(2) = $31) and (ReadU8(3) = $34) and (ReadU8(4) = 0);

  if not (FIsSMOD or FIsFC14) then
    raise Exception.Create('FC: unknown format');

  if FIsSMOD then FTitle := 'Future Composer 1.0-1.3'
  else FTitle := 'Future Composer 1.4';

  if FIsSMOD then FTrackTable := SMOD_SONGTAB_OFFSET
  else FTrackTable := FC14_SONGTAB_OFFSET;

  FPatterns := ReadU32(8);
  FUsedPatterns := ReadU32(12) div PATTERN_LENGTH;

  FSndModSeqs := ReadU32(16);
  FUsedSndModSeqs := ReadU32(20) div 64;

  FVolModSeqs := ReadU32(24);
  FUsedVolModSeqs := ReadU32(28) div 64;

  SampleOffset := ReadU32(32);
  SampleHeader := FC14_SMPHEADERS_OFFSET;

  for Sam := 0 to 9 do
  begin
    FSounds[Sam].Start := SampleOffset;
    SampleLength := ReadU16(SampleHeader);
    FSounds[Sam].Len := SampleLength;
    FSounds[Sam].RepOffs := ReadU16(SampleHeader + 2);
    FSounds[Sam].RepLen := ReadU16(SampleHeader + 4);

    if FIsSMOD then
    begin
      if FSounds[Sam].RepLen = 1 then
      begin
        if (SampleOffset >= 0) and (SampleOffset + 1 < FDataLen) then
        begin
          FData[SampleOffset] := 0;
          FData[SampleOffset + 1] := 0;
        end;
      end;
    end;

    SampleOffset := SampleOffset + SampleLength * 2;

    if FIsFC14 then
    begin
      Pos := SampleOffset;
      if (ReadU8(Pos) <> $53) and (ReadU8(Pos + 1) <> $53) and
         (ReadU8(Pos + 2) <> $4D) and (ReadU8(Pos + 3) <> $50) and
         (FSounds[Sam].RepLen = 1) then
      begin
        if (Pos >= 0) and (Pos + 1 < FDataLen) then
        begin
          FData[Pos] := 0;
          FData[Pos + 1] := 0;
        end;
      end;
      if SampleLength <> 0 then
        SampleOffset := SampleOffset + 2;
    end;

    SampleHeader := SampleHeader + 6;
  end;

  if FIsSMOD then
  begin
    WaveBase := FDataLen;
    SetLength(FData, FDataLen + Length(SMOD_waveforms));
    Move(SMOD_waveforms[0], FData[WaveBase], Length(SMOD_waveforms));
    FDataLen := FDataLen + Length(SMOD_waveforms);

    for Wave := 0 to 46 do
    begin
      FSounds[10 + Wave].Start := WaveBase + SMOD_waveInfo[Wave*4 + 0];
      FSounds[10 + Wave].Len := SMOD_waveInfo[Wave*4 + 1];
      FSounds[10 + Wave].RepOffs := SMOD_waveInfo[Wave*4 + 2];
      FSounds[10 + Wave].RepLen := SMOD_waveInfo[Wave*4 + 3];
    end;
  end
  else
  begin
    WaveOffset := ReadU32(36);
    WaveHeader := FC14_WAVEHEADERS_OFFSET;
    for Wave := 0 to 79 do
    begin
      FSounds[10 + Wave].Start := WaveOffset;
      SampleLength := ReadU8(WaveHeader);
      Inc(WaveHeader);
      WaveOffset := WaveOffset + SampleLength * 2;
      FSounds[10 + Wave].Len := SampleLength;
      FSounds[10 + Wave].RepOffs := 0;
      FSounds[10 + Wave].RepLen := SampleLength;
    end;
  end;

  InitSilence;
end;

procedure TFCModule.InitSilence;
begin
  FSilence := FDataLen;
  SetLength(FData, FDataLen + 8);
  FData[FSilence + 0] := $01;
  FData[FSilence + 1] := $00;
  FData[FSilence + 2] := $00;
  FData[FSilence + 3] := $00;
  FData[FSilence + 4] := $00;
  FData[FSilence + 5] := $00;
  FData[FSilence + 6] := $00;
  FData[FSilence + 7] := SNDMOD_END;
  FDataLen := FDataLen + 8;
end;

procedure TFCModule.ResetVoices;
var
  C: Integer;
begin
  for C := 0 to CHANNELS - 1 do
  begin
    FillChar(FVoices[C], SizeOf(TFCVoice), 0);
    FVoices[C].Paula.Looping := True;
    FVoices[C].VolSeq := FSilence;
    FVoices[C].SndSeq := FSilence + 1;
    FVoices[C].TrackStart := FTrackTable + C * 3;
    FVoices[C].LastWaveNum := -1;
    FVoices[C].DmaMask := 1 shl C;
    KillChannel(FVoices[C]);
  end;
end;

procedure TFCModule.Reset;
var
  C, TrackTabLen, TrackOffs: Integer;
begin
  FRScount := 4;
  FEnded := False;
  FTickSamplesLeft := 0;
  FDmaFlags := 0;

  TrackTabLen := ReadU32(4);
  ResetVoices;

  for C := 0 to CHANNELS - 1 do
  begin
    FVoices[C].TrackEnd := FVoices[C].TrackStart + TrackTabLen;
    FVoices[C].TrackPos := 0;

    TrackOffs := FVoices[C].TrackStart;
    FVoices[C].PattStart := FPatterns + (ReadU8(TrackOffs) shl 6);
    FVoices[C].Transpose := ReadS8(TrackOffs + 1);
    FVoices[C].SoundTranspose := ReadS8(TrackOffs + 2);
  end;

  FSpeed := ReadU8(FVoices[0].TrackStart + FVoices[0].TrackPos + 12);
  if FSpeed = 0 then FSpeed := 3;
  FCount := FSpeed;
  FEnabled := True;
end;

procedure TFCModule.KillChannel(var V: TFCVoice);
begin
  PaulaOff(V.Paula);
  V.Paula.PaulaStart := FSilence + 1;
  V.Paula.PaulaLength := 1;
  PaulaTakeNextBuf(V.Paula);
  V.Active := False;
  V.Period := 0;
  V.Volume := 0;
end;

function TFCModule.GetDurationMs: Cardinal;
var
  C: Integer;
  Ticks: Int64;
  WasEnabled: Boolean;
begin
  Result := 0;

  // Сохраняем состояние и форсируем включение для прогона
  WasEnabled := FEnabled;
  FEnabled := True;

  Reset; // Сбрасываем плеер в начало (аналог restart() в C++)

  Ticks := 0;
  while not FEnded do
  begin
    // --- Эмуляция одного тика (20 мс при 50 Гц) без генерации звука ---
    Dec(FCount);
    if FCount = 0 then
    begin
      FCount := FSpeed;
      for C := 0 to CHANNELS - 1 do
        NextNote(FVoices[C], C);
    end;

    FDmaFlags := 0;
    for C := 0 to CHANNELS - 1 do
    begin
      ProcessModulation(FVoices[C]);
      FVoices[C].Paula.PaulaPeriod := FVoices[C].Period;
      FVoices[C].Paula.PaulaVolume := FVoices[C].Volume;

      if FVoices[C].RepeatDelay <> 0 then
      begin
        Dec(FVoices[C].RepeatDelay);
        if FVoices[C].RepeatDelay = 1 then
        begin
          FVoices[C].RepeatDelay := 0;
          FVoices[C].Paula.PaulaStart := FVoices[C].PSampleStart + FVoices[C].RepeatOffset;
          FVoices[C].Paula.PaulaLength := FVoices[C].RepeatLength;
          PaulaTakeNextBuf(FVoices[C].Paula);
        end;
      end;
    end;

    for C := 0 to CHANNELS - 1 do
    begin
      if (FDmaFlags and FVoices[C].DmaMask) <> 0 then
        PaulaOn(FVoices[C].Paula);
    end;
    // -------------------------------------------------------------

    Inc(Ticks);

    // Защита от бесконечных циклов в поврежденных модулях (макс ~11 часов)
    if Ticks > 2000000 then Break;
  end;

  // 1 тик = 20 миллисекунд (1/50 секунды)
  Result := Ticks * 20;

  // Сбрасываем плеер обратно в начало для реального воспроизведения
  Reset;
  FEnabled := WasEnabled;
end;



procedure TFCModule.NextNote(var V: TFCVoice; ChannelIndex: Integer);
var
  PattOffs, TrackOffs, Pattern, SeqOffs: Integer;
  Note, Info1, Sound, NewSpeed: Byte;
begin
  PattOffs := V.PattStart + V.PattPos;

  if (V.PattPos = PATTERN_LENGTH) or
     (FIsFC14 and (ReadU8(PattOffs) = PATTERN_BREAK)) then
  begin
    V.PattPos := 0;
    V.TrackPos := V.TrackPos + TRACKTAB_ENTRY_LENGTH;
    TrackOffs := V.TrackStart + V.TrackPos;

    if (TrackOffs + 12) >= V.TrackEnd then
    begin
      V.TrackPos := 0;
      TrackOffs := V.TrackStart;
      FEnded := True;
    end;

    Inc(FRScount);
    if FRScount = 5 then
    begin
      FRScount := 1;
      NewSpeed := ReadU8(TrackOffs + 12);
      if NewSpeed <> 0 then
      begin
        FCount := NewSpeed;
        FSpeed := NewSpeed;
      end;
    end;

    Pattern := ReadU8(TrackOffs);
    V.Transpose := ReadS8(TrackOffs + 1);
    V.SoundTranspose := ReadS8(TrackOffs + 2);
    V.PattStart := FPatterns + (Pattern shl 6);
    PattOffs := V.PattStart;
  end;

  Note := ReadU8(PattOffs);
  Info1 := ReadU8(PattOffs + 1);

  if Note <> 0 then
  begin
    V.PortaOffs := 0;
    V.PortaInfo := 0;
    V.NoteValue := Note and $7F;

    PaulaOff(V.Paula);
    FDmaFlags := FDmaFlags or V.DmaMask;

    Sound := (Info1 and $3F) + V.SoundTranspose;
    Sound := Sound and $3F;

    if Sound > (FUsedVolModSeqs - 1) then
      SeqOffs := FSilence
    else
      SeqOffs := FVolModSeqs + (Sound shl 6);

    V.EnvelopeSpeed := ReadU8(SeqOffs);
    V.EnvelopeCount := V.EnvelopeSpeed;
    Inc(SeqOffs);

    Sound := ReadU8(SeqOffs);
    Inc(SeqOffs);
    V.VibSpeed := ReadU8(SeqOffs);
    Inc(SeqOffs);
    V.VibFlag := $40;
    V.VibAmpl := ReadU8(SeqOffs);
    V.VibCurOffs := V.VibAmpl;
    Inc(SeqOffs);
    V.VibDelay := ReadU8(SeqOffs);
    Inc(SeqOffs);
    V.VolSeq := SeqOffs;
    V.VolSeqPos := 0;
    V.VolSustainTime := 0;

    if Sound > (FUsedSndModSeqs - 1) then
      SeqOffs := FSilence + 1
    else
      SeqOffs := FSndModSeqs + (Sound shl 6);

    V.SndSeq := SeqOffs;
    V.SndSeqPos := 0;
    V.SndModSustainTime := 0;
  end;

  if (Info1 and $40) <> 0 then
    V.PortaInfo := 0;

  if (Info1 and $80) <> 0 then
    V.PortaInfo := ReadU8(PattOffs + 2) and $3F;

  V.PattPos := V.PattPos + 2;
end;

procedure TFCModule.SetWave(var V: TFCVoice; Num: Integer);
var
  Snd: TFCSound;
begin
  if (Num < 0) or (Num > 89) then Exit;
  Snd := FSounds[Num];

  V.PSampleStart := Snd.Start;
  V.Paula.PaulaStart := Snd.Start;
  V.Paula.PaulaLength := Snd.Len;
  PaulaTakeNextBuf(V.Paula);

  V.RepeatOffset := Snd.RepOffs;
  V.RepeatLength := Snd.RepLen;
  V.RepeatDelay := 3;

  if V.LastWaveNum <> Num then
  begin
    V.LastWaveNum := Num;
  end;
end;

procedure TFCModule.ReadSeqTranspose(var V: TFCVoice);
begin
  V.SeqTranspose := ReadS8(V.SndSeq + V.SndSeqPos);
  Inc(V.SndSeqPos);
end;

procedure TFCModule.ProcessModulation(var V: TFCVoice);
begin
  if V.SndModSustainTime <> 0 then
  begin
    Dec(V.SndModSustainTime);
    ProcessPerVol(V);
    Exit;
  end;
  ReadModCommand(V);
end;

procedure TFCModule.ReadModCommand(var V: TFCVoice);
var
  Depth: Integer;
begin
  Depth := 0;
  ReadModCommandRecurse(V, Depth);
end;

procedure TFCModule.ReadModCommandRecurse(var V: TFCVoice; var Depth: Integer);
var
  SeqOffs, Seq, I, SndOffs, SmpStart, SmpLen: Integer;
  Cmd: Byte;
begin
  Inc(Depth);
  if Depth > RECURSE_LIMIT then Exit;

  SeqOffs := V.SndSeq + V.SndSeqPos;
  Cmd := ReadU8(SeqOffs);

  if Cmd = SNDMOD_LOOP then
  begin
    V.SndSeqPos := ReadU8(SeqOffs + 1) and $3F;
    SeqOffs := V.SndSeq + V.SndSeqPos;
    Cmd := ReadU8(SeqOffs);
  end;

  if Cmd = SNDMOD_END then
    ProcessPerVol(V)
  else if Cmd = SNDMOD_SETWAVE then
  begin
    PaulaOff(V.Paula);
    FDmaFlags := FDmaFlags or V.DmaMask;

    V.VolSeqPos := 0;
    V.EnvelopeCount := 1;
    SetWave(V, ReadU8(SeqOffs + 1));
    V.SndSeqPos := V.SndSeqPos + 2;
    ReadSeqTranspose(V);
    ProcessPerVol(V);
  end
  else if Cmd = SNDMOD_CHANGEWAVE then
  begin
    SetWave(V, ReadU8(SeqOffs + 1));
    V.SndSeqPos := V.SndSeqPos + 2;
    ReadSeqTranspose(V);
    ProcessPerVol(V);
  end
  else if Cmd = SNDMOD_SETPACKWAVE then
  begin
    PaulaOff(V.Paula);
    FDmaFlags := FDmaFlags or V.DmaMask;

    I := ReadU8(SeqOffs + 1);
    if I < 10 then
    begin
      SndOffs := FSounds[I].Start;
      if (ReadU8(SndOffs) = $53) and (ReadU8(SndOffs + 1) = $53) and
         (ReadU8(SndOffs + 2) = $4D) and (ReadU8(SndOffs + 3) = $50) then
      begin
        SndOffs := SndOffs + 4;
        SmpStart := SndOffs + 320;
        I := ReadU8(SeqOffs + 2) shl 4;
        SndOffs := SndOffs + I;
        SmpStart := SmpStart + Integer(ReadU32(SndOffs));

        V.PSampleStart := SmpStart;
        V.Paula.PaulaStart := SmpStart;
        V.Paula.PaulaLength := ReadU16(SndOffs + 4);
        PaulaTakeNextBuf(V.Paula);

        V.RepeatOffset := ReadU16(SndOffs + 6);
        V.RepeatLength := ReadU16(SndOffs + 8);

        if V.RepeatLength = 1 then
        begin
          if (SmpStart + V.RepeatOffset + 1 < FDataLen) then
          begin
            FData[SmpStart + V.RepeatOffset] := 0;
            FData[SmpStart + V.RepeatOffset + 1] := 0;
          end;
        end;

        V.VolSeqPos := 0;
        V.EnvelopeCount := 1;
        V.RepeatDelay := 3;
      end;
    end;
    V.SndSeqPos := V.SndSeqPos + 3;
    ReadSeqTranspose(V);
    ProcessPerVol(V);
  end
  else if Cmd = SNDMOD_NEWSEQ then
  begin
    Seq := ReadU8(SeqOffs + 1);
    V.SndSeq := FSndModSeqs + (Seq shl 6);
    V.SndSeqPos := 0;
    ReadModCommandRecurse(V, Depth);
  end
  else if Cmd = SNDMOD_SUSTAIN then
  begin
    V.SndModSustainTime := ReadU8(SeqOffs + 1);
    V.SndSeqPos := V.SndSeqPos + 2;
    if V.SndModSustainTime <> 0 then
    begin
      Dec(V.SndModSustainTime);
      ProcessPerVol(V);
      Exit;
    end;
    ReadModCommandRecurse(V, Depth);
  end
  else if Cmd = SNDMOD_NEWVIB then
  begin
    V.VibSpeed := ReadU8(SeqOffs + 1);
    V.VibAmpl := ReadU8(SeqOffs + 2);
    V.SndSeqPos := V.SndSeqPos + 3;
    ProcessPerVol(V);
  end
  else if Cmd = SNDMOD_PITCHBEND then
  begin
    V.PitchBendSpeed := ReadS8(SeqOffs + 1);
    V.PitchBendTime := ReadU8(SeqOffs + 2);
    V.SndSeqPos := V.SndSeqPos + 3;
    ReadSeqTranspose(V);
    ProcessPerVol(V);
  end
  else
  begin
    ReadSeqTranspose(V);
    ProcessPerVol(V);
  end;
end;

procedure TFCModule.VolSlide(var V: TFCVoice);
begin
  V.VolSlideDelayFlag := not V.VolSlideDelayFlag;
  if V.VolSlideDelayFlag <> 0 then
  begin
    Dec(V.VolSlideTime);
    V.Volume := V.Volume + ShortInt(V.VolSlideSpeed);
    if V.Volume < 0 then
    begin
      V.Volume := 0;
      V.VolSlideTime := 0;
    end;
    if V.Volume > 64 then
    begin
      V.Volume := 64;
      V.VolSlideTime := 0;
    end;
  end;
end;

procedure TFCModule.ProcessPerVol(var V: TFCVoice);
var
  RepeatVol, ReadNext: Boolean;
  JumpCount, SeqOffs, MaxSeqOffs: Integer;
  Cmd: Byte;
  Tmp0, Tmp1, NoteTableOffset: Integer;
  VibDelta, T: Integer;
  Param, Speed: ShortInt;
  NeedRead: Boolean;
begin
  RepeatVol := True;
  JumpCount := 0;

  while RepeatVol do
  begin
    RepeatVol := False;
    NeedRead := False;

    if V.VolSustainTime <> 0 then
    begin
      Dec(V.VolSustainTime);
    end
    else if V.VolSlideTime <> 0 then
    begin
      VolSlide(V);
    end
    else
    begin
      if V.EnvelopeCount > 0 then
        Dec(V.EnvelopeCount);
      if (V.EnvelopeSpeed = 0) or (V.EnvelopeCount = 0) then
      begin
        V.EnvelopeCount := V.EnvelopeSpeed;
        NeedRead := True;
      end;
    end;

    if NeedRead then
    begin
      ReadNext := True;
      while ReadNext do
      begin
        ReadNext := False;
        Inc(JumpCount);
        if JumpCount > RECURSE_LIMIT then Break;

        SeqOffs := V.VolSeq + V.VolSeqPos;
        MaxSeqOffs := FVolModSeqs + FUsedVolModSeqs * 64;

        if (V.VolSeq < MaxSeqOffs) and (SeqOffs >= MaxSeqOffs) then
        begin
          V.VolSeqPos := 0;
          SeqOffs := V.VolSeq + V.VolSeqPos;
        end;

        Cmd := ReadU8(SeqOffs);

        if Cmd = ENVELOPE_SUSTAIN then
        begin
          V.VolSustainTime := ReadU8(SeqOffs + 1);
          if V.VolSustainTime = 0 then V.VolSustainTime := 1;
          V.VolSeqPos := V.VolSeqPos + 2;
          RepeatVol := True;
        end
        else if Cmd = ENVELOPE_SLIDE then
        begin
          V.VolSlideSpeed := ReadU8(SeqOffs + 1);
          V.VolSlideTime := ReadU8(SeqOffs + 2);
          V.VolSeqPos := V.VolSeqPos + 3;
          VolSlide(V);
        end
        else if Cmd = ENVELOPE_LOOP then
        begin
          V.VolSeqPos := ReadU8(SeqOffs + 1) and $3F;
          if V.VolSeqPos >= 5 then
            V.VolSeqPos := V.VolSeqPos - 5
          else
            V.VolSeqPos := 0;
          ReadNext := True;
        end
        else if Cmd = ENVELOPE_END then
        begin
          { конец }
        end
        else
        begin
          V.Volume := Cmd;
          if V.EnvelopeSpeed <> 0 then Inc(V.VolSeqPos);
          if V.Volume > 64 then V.Volume := 64
          else if V.Volume < 0 then V.Volume := 0;
        end;
      end;
    end;

    if not RepeatVol then Break;
  end;

  Tmp0 := V.SeqTranspose;
  if Tmp0 >= 0 then
  begin
    Tmp0 := Tmp0 + V.NoteValue;
    Tmp0 := Tmp0 + V.Transpose;
  end;

  Tmp0 := Tmp0 and $7F;
  Tmp1 := Tmp0 shl 1;
  Tmp0 := FCPeriods[Tmp0];

  if V.VibDelay = 0 then
  begin
    NoteTableOffset := Tmp1;
    VibDelta := V.VibAmpl shl 1;
    T := V.VibCurOffs;

    if (V.VibFlag and (1 shl 5)) = 0 then
    begin
      T := T - V.VibSpeed;
      if T < 0 then
      begin
        T := 0;
        V.VibFlag := V.VibFlag or (1 shl 5);
      end;
    end
    else
    begin
      T := T + V.VibSpeed;
      if T > VibDelta then
      begin
        T := VibDelta;
        V.VibFlag := V.VibFlag and not (1 shl 5);
      end;
    end;

    V.VibCurOffs := Byte(T);
    T := T - V.VibAmpl;

    NoteTableOffset := NoteTableOffset + 160;
    while NoteTableOffset < 256 do
    begin
      T := T shl 1;
      NoteTableOffset := NoteTableOffset + 24;
    end;

    Tmp0 := Tmp0 + T;
  end
  else
    Dec(V.VibDelay);

  V.PortDelayFlag := not V.PortDelayFlag;
  if FIsSMOD or (V.PortDelayFlag <> 0) then
  begin
    Param := ShortInt(V.PortaInfo);
    if Param <> 0 then
    begin
      if Param > $1F then
      begin
        Param := Param and $1F;
        Param := -Param;
      end;
      V.PortaOffs := V.PortaOffs - Param;
    end;
  end;

  V.PitchBendDelayFlag := not V.PitchBendDelayFlag;
  if V.PitchBendDelayFlag <> 0 then
  begin
    if V.PitchBendTime <> 0 then
    begin
      Dec(V.PitchBendTime);
      Speed := V.PitchBendSpeed;
      if Speed <> 0 then
        V.PortaOffs := V.PortaOffs - Speed;
    end;
  end;

  Tmp0 := Tmp0 + V.PortaOffs;
  if Tmp0 <= $0070 then Tmp0 := $0071; // Минимальный период (113)
  if Tmp0 > $0D60 then Tmp0 := $0D60;

  V.Period := Tmp0;
end;


function TFCModule.Sample(out Left, Right: SmallInt): Boolean;
var
  C, SmpIdx, SmpVal, SmpVal16: Integer;
  V: TFCVoice;
  BaseStep: Integer;
begin
  Left := 0;
  Right := 0;

  if not FEnabled {or FEnded} then
  begin
    Result := False;
    Exit;
  end;

  if FTickSamplesLeft <= 0 then
  begin
    Dec(FCount);
    if FCount = 0 then
    begin
      FCount := FSpeed;
      for C := 0 to CHANNELS - 1 do
        NextNote(FVoices[C], C);
    end;

    FDmaFlags := 0;

    for C := 0 to CHANNELS - 1 do
    begin
      ProcessModulation(FVoices[C]);

      FVoices[C].Paula.PaulaPeriod := FVoices[C].Period;
      FVoices[C].Paula.PaulaVolume := FVoices[C].Volume;

      if FVoices[C].RepeatDelay <> 0 then
      begin
        Dec(FVoices[C].RepeatDelay);
        if FVoices[C].RepeatDelay = 1 then
        begin
          FVoices[C].RepeatDelay := 0;
          FVoices[C].Paula.PaulaStart := FVoices[C].PSampleStart + FVoices[C].RepeatOffset;
          FVoices[C].Paula.PaulaLength := FVoices[C].RepeatLength;
          PaulaTakeNextBuf(FVoices[C].Paula);
        end;
      end;
    end;

    for C := 0 to CHANNELS - 1 do
    begin
      if (FDmaFlags and FVoices[C].DmaMask) <> 0 then
      begin
        PaulaOn(FVoices[C].Paula);
      end;
    end;

    FTickSamplesTotal := FSampleRate div 50;
    FTickSamplesLeft := FTickSamplesTotal;

    Inc(FDebugTick);
  end;
  Dec(FTickSamplesLeft);

  for C := 0 to CHANNELS - 1 do
  begin
    V := FVoices[C];

    if not V.Paula.IsOn then Continue;
    if V.Paula.PaulaVolume <= 0 then Continue;
    if V.Paula.PaulaPeriod <= 0 then Continue;

    // КРИТИЧЕСКОЕ ИСПРАВЛЕНИЕ: ТОЧНЫЙ ПОРЯДОК ОПЕРАЦИЙ ИЗ ОРИГИНАЛЬНОГО C++ КОДА
    if V.Paula.PaulaPeriod <> V.Paula.CurPeriod then
    begin
      V.Paula.CurPeriod := V.Paula.PaulaPeriod;
      if V.Paula.CurPeriod <> 0 then
      begin
        // Сначала делим тактовую частоту на частоту дискретизации (с потерей точности, как в C++)
        BaseStep := AMIGA_CLOCK_PAL div FSampleRate;

        // А затем результат делим на период
        V.Paula.StepSpeed := BaseStep div V.Paula.CurPeriod;
        V.Paula.StepSpeedPnt := ((BaseStep mod V.Paula.CurPeriod) * 65536) div V.Paula.CurPeriod;
      end
      else
      begin
        V.Paula.StepSpeed := 0;
        V.Paula.StepSpeedPnt := 0;
      end;
    end;

    // Эмуляция микшера из оригинала (fill16bitStereo)
    Inc(V.Paula.StepSpeedAddPnt, V.Paula.StepSpeedPnt);
    Inc(V.Paula.StartPtr, V.Paula.StepSpeed);
    if V.Paula.StepSpeedAddPnt > 65535 then
    begin
      Inc(V.Paula.StartPtr);
      V.Paula.StepSpeedAddPnt := V.Paula.StepSpeedAddPnt and $FFFF;
    end;

    if V.Paula.StartPtr < V.Paula.EndPtr then
    begin
      SmpIdx := V.Paula.StartPtr;
      if (SmpIdx >= 0) and (SmpIdx < FDataLen) then
        SmpVal := ShortInt(FData[SmpIdx]) // ShortInt идеально эмулирует таблицу mix16 из C++
      else
        SmpVal := 0;

      SmpVal16 := SmpVal * V.Paula.PaulaVolume;

      Left := EnsureRange(Left + SmpVal16, -32768, 32767);
      Right := EnsureRange(Right + SmpVal16, -32768, 32767);
    end
    else
    begin
      if V.Paula.Looping then
      begin
        V.Paula.StartPtr := V.Paula.RepeatStart;
        V.Paula.EndPtr := V.Paula.RepeatEnd;

        if V.Paula.StartPtr < V.Paula.EndPtr then
        begin
          SmpIdx := V.Paula.StartPtr;
          if (SmpIdx >= 0) and (SmpIdx < FDataLen) then
            SmpVal := ShortInt(FData[SmpIdx])
          else
            SmpVal := 0;

          SmpVal16 := SmpVal * V.Paula.PaulaVolume;

          Left := EnsureRange(Left + SmpVal16, -32768, 32767);
          Right := EnsureRange(Right + SmpVal16, -32768, 32767);
        end;
      end;
    end;

    FVoices[C] := V;
  end;

  Result := True;
end;


{
function TFCModule.Sample(out Left, Right: SmallInt): Boolean;
var
  C, SmpIdx, SmpVal, SmpVal16: Integer;
  V: TFCVoice;
  BaseStep: Int64;
begin
  Left := 0;
  Right := 0;

  if not FEnabled or FEnded then
  begin
    Result := False;
    Exit;
  end;

  if FTickSamplesLeft <= 0 then
  begin
    Dec(FCount);
    if FCount = 0 then
    begin
      FCount := FSpeed;
      for C := 0 to CHANNELS - 1 do
        NextNote(FVoices[C], C);
    end;

    FDmaFlags := 0;

    for C := 0 to CHANNELS - 1 do
    begin
      ProcessModulation(FVoices[C]);

      FVoices[C].Paula.PaulaPeriod := FVoices[C].Period;
      FVoices[C].Paula.PaulaVolume := FVoices[C].Volume;

      if FVoices[C].RepeatDelay <> 0 then
      begin
        Dec(FVoices[C].RepeatDelay);
        if FVoices[C].RepeatDelay = 1 then
        begin
          FVoices[C].RepeatDelay := 0;
          FVoices[C].Paula.PaulaStart := FVoices[C].PSampleStart + FVoices[C].RepeatOffset;
          FVoices[C].Paula.PaulaLength := FVoices[C].RepeatLength;
          PaulaTakeNextBuf(FVoices[C].Paula);
        end;
      end;
    end;

    for C := 0 to CHANNELS - 1 do
    begin
      if (FDmaFlags and FVoices[C].DmaMask) <> 0 then
      begin
        PaulaOn(FVoices[C].Paula);
      end;
    end;

    FTickSamplesTotal := FSampleRate div 50;
    FTickSamplesLeft := FTickSamplesTotal;

    Inc(FDebugTick);
  end;
  Dec(FTickSamplesLeft);

  for C := 0 to CHANNELS - 1 do
  begin
    V := FVoices[C];

    if not V.Paula.IsOn then Continue;
    if V.Paula.PaulaVolume <= 0 then Continue;
    if V.Paula.PaulaPeriod <= 0 then Continue;

    // КРИТИЧЕСКОЕ ИСПРАВЛЕНИЕ РАСЧЁТА ШАГА:
    // Формула должна быть (AMIGA_CLOCK / Period) / SampleRate,
    // а не (AMIGA_CLOCK / SampleRate) / Period.
    // Это точно соответствует: Delta := (3546895.0 / period) / f_outputFreq;
    if V.Paula.PaulaPeriod <> V.Paula.CurPeriod then
    begin
      V.Paula.CurPeriod := V.Paula.PaulaPeriod;
      if V.Paula.CurPeriod <> 0 then
      begin
        BaseStep := AMIGA_CLOCK_PAL div V.Paula.CurPeriod;
        V.Paula.StepSpeed := BaseStep div FSampleRate;
        V.Paula.StepSpeedPnt := ((BaseStep mod FSampleRate) * 65536) div FSampleRate;
      end
      else
      begin
        V.Paula.StepSpeed := 0;
        V.Paula.StepSpeedPnt := 0;
      end;
    end;

    // Эмуляция микшера из оригинала
    Inc(V.Paula.StepSpeedAddPnt, V.Paula.StepSpeedPnt);
    Inc(V.Paula.StartPtr, V.Paula.StepSpeed);
    if V.Paula.StepSpeedAddPnt > 65535 then
    begin
      Inc(V.Paula.StartPtr);
      V.Paula.StepSpeedAddPnt := V.Paula.StepSpeedAddPnt and $FFFF;
    end;

    if V.Paula.StartPtr < V.Paula.EndPtr then
    begin
      SmpIdx := V.Paula.StartPtr;
      if (SmpIdx >= 0) and (SmpIdx < FDataLen) then
        SmpVal := ShortInt(FData[SmpIdx])
      else
        SmpVal := 0;

      SmpVal16 := SmpVal * V.Paula.PaulaVolume;

      Left := EnsureRange(Left + SmpVal16, -32768, 32767);
      Right := EnsureRange(Right + SmpVal16, -32768, 32767);
    end
    else
    begin
      if V.Paula.Looping then
      begin
        V.Paula.StartPtr := V.Paula.RepeatStart;
        V.Paula.EndPtr := V.Paula.RepeatEnd;

        if V.Paula.StartPtr < V.Paula.EndPtr then
        begin
          SmpIdx := V.Paula.StartPtr;
          if (SmpIdx >= 0) and (SmpIdx < FDataLen) then
            SmpVal := ShortInt(FData[SmpIdx])
          else
            SmpVal := 0;

          SmpVal16 := SmpVal * V.Paula.PaulaVolume;

          Left := EnsureRange(Left + SmpVal16, -32768, 32767);
          Right := EnsureRange(Right + SmpVal16, -32768, 32767);
        end;
      end;
    end;

    FVoices[C] := V;
  end;

  Result := True;
end;
}
function TFCModule.Skip(Frames: Integer): Integer;
var
  I: Integer;
  L, R: SmallInt;
begin
  Result := 0;
  for I := 0 to Frames - 1 do
  begin
    if not Sample(L, R) then Break;
    Inc(Result);
  end;
end;

function TFCModule.FrameCount: Int64;
var
  DurationMs: Cardinal;
begin
  // Самый надежный способ получить количество фреймов:
  // взять длительность в мс и умножить на частоту дискретизации / 1000
  DurationMs := GetDurationMs;
  Result := Int64(DurationMs) * Int64(FSampleRate) div 1000;
end;

end.
