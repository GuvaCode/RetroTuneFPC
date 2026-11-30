unit Amiga.XM;
{ ============================================================================
  XM (FastTracker II) player — исправленная версия.

  История правок:
    * оригинальные фиксы эффектов/микшера/сэмплов — см. XM-BUGS.md;
    * 2026 fix #1: защита от вечного NextTick (BeginRow/AdvanceRow) —
      счётчик подряд идущих одинаковых (Order,Row);
    * 2026 fix #2: Skip/Sample/FrameCount считают прогресс по РЕАЛЬНЫМ
      сэмплам, а не по вызовам NextTick;
    * 2026 fix #3: убран AdvanceVoices из Skip — перемотка больше
      не микширует каждый кадр каждого канала. Плюс Skip батчится по
      FSamplesLeft (пропускает целым куском, а не по одному сэмплу), а
      после перемотки Position/CurAmp голосов сбрасываются в начало
      текущего лупа, чтобы не было щелчка при возобновлении.
    * 2026 fix #4: P1/P2 по ревью —
      P1a: FrameCount ловит короткие B01-циклы (guard по повторяющимся
           (Order,Row) с лимитом тиков);
      P1b: E6x больше не обнуляет FLoopCount на собственном jump —
           добавлен FE6xJumpPending;
      P1c: Sample/Skip/FrameCount не вызывают Reset при FEnded, пока
           FSamplesLeft > 0 (не теряется хвост последнего тика);
      P2:  Skip не воскрешает уже отзвучавшие голоса — Position
           сбрасывается только для Active = True.
    * 2026 fix #5 (диагностика): в FrameCount добавлен подробный лог
      первых тиков и причины выхода из цикла; в LoadXM — сводка
      загруженных паттернов/инструментов/сэмплов.
    * 2026 fix #6: длительность трека больше не включает пустой
      хвостовой order (паттерн-подпись без нот/эффектов). Добавлена
      OrderHasNotes; FrameCount не накапливает кадры для последнего
      order'а, если в его паттерне нет ни одной ненулевой ячейки.
      Это устраняет расхождение с FT2 и другими плеерами, которые
      показывают длительность без учёта пустого хвоста (например,
      4:55 вместо 5:00).

  Loop: Sample() сбрасывает FEnded и перезапускает трек с начала. TTunePlayer
  поэтому всегда получает полный буфер и не выставляет Finished.

  ps: Вообще заебалься я знатно !!!
  ============================================================================ }

{$mode Delphi}{$H+}
{$R-}{$Q-}

interface

uses
  SysUtils, Math, Generics.Collections, Core.AudioFilter;

type
  TEnvPoint = record
    X, Y: Integer;
  end;

  TXMSample = record
    Name: string;
    Data: TArray<SmallInt>;
    Length, LoopStart, LoopLength: Cardinal;
    Volume, Panning, RelativeNote: Integer;
    Finetune: Integer;
    C2Speed: Double;
    VibType, VibSweep, VibDepth, VibRate: Integer;
    Is16Bit: Boolean;
    LoopType: Integer;
  end;

  TXMInstrument = record
    Name: string;
    SampleOfNote: array[0..95] of Integer;
    VolEnv, PanEnv: TArray<TEnvPoint>;
    VolEnvPoints, PanEnvPoints: Integer;
    VolSusPoint, VolLoopStart, VolLoopEnd: Integer;
    PanSusPoint, PanLoopStart, PanLoopEnd: Integer;
    VolEnvOn, VolSusOn, VolLoopOn: Boolean;
    PanEnvOn, PanSusOn, PanLoopOn: Boolean;
    VibratoType, VibratoSweep, VibratoDepth, VibratoRate: Integer;
    VolumeFadeOut: Integer;
    NumSamples: Integer;
    FirstSampleIdx: Integer;
  end;

  TXMCell = record
    Note, Instrument: Integer;
    Volume: Integer;
    Effect, Param: Integer;
  end;

  TXMPattern = record
    Rows: Integer;
    Cells: TArray<TXMCell>;
  end;

  TXMVoice = record
    SampleIdx, InstrumentIdx, Note, Volume, Panning: Integer;
    Finetune: Integer;
    Period, TargetPeriod, BasePeriod: Double;
    PortaUpSpeed, PortaDownSpeed, TonePortaSpeed: Integer;
    Position: Double;
    CurAmp: Double;
    PingPongDir: Integer;
    Active, KeyOff, Fading: Boolean;
    VibratoPhase, VibratoSpeed, VibratoDepth, VibratoWave: Integer;
    VibratoOffset: Double;
    TremoloPhase, TremoloSpeed, TremoloDepth, TremoloWave: Integer;
    TremoloOffset: Integer;
    ArpOffset: Integer;
    AutoVibTicks: Integer;
    AutoVibOffset: Double;
    VolSlideMem, Glissando: Integer;
    VolEnvPos, PanEnvPos: Integer;
    VolEnvVal: Double;
    PanEnvVal: Integer;
    FadeVol: Double;
    FadeDec: Integer;
    RetrigCount, TremorMem, TremorPos, OffsetMem: Integer;
    DelayTicks: Integer;
    DelayCell: TXMCell;
    HostCh: Integer;
    DebugLogged: Boolean;
  end;

  { TXM }

  TXM = class
  private
    FTitle: string;
    FChannels, FInitialSpeed, FInitialTempo: Integer;
    FLinearPeriods: Boolean;
    FRestartPos: Integer;
    FOrders: TArray<Integer>;
    FPatterns: TArray<TXMPattern>;
    FSamples: TArray<TXMSample>;
    FInstruments: TArray<TXMInstrument>;
    FVoices: TArray<TXMVoice>;
    FOrder, FRow, FTick, FSpeed, FTempo: Integer;
    FGlobalVolume: Integer;
    FTempoFraction: Double;
    FSamplesLeft: Integer;
    FEnded: Boolean;
    FVisited: TDictionary<Integer, Integer>;
    FLoopLimit: Integer;
    FJumpPending, FBreakPending: Boolean;
    FJumpOrder, FJumpRow, FBreakRow: Integer;
    FPatternDelay, FLoopRow, FLoopCount: Integer;
    FInDelayRow: Boolean;
    FE6xJumpPending: Boolean;
    FFilter: array[0..1] of TPCMLowPass;
    FDC: array[0..1] of TPCMDCBlocker;
    FLastL, FLastR: SmallInt;
    FSampleRate: Integer;
    FMixGain: Double;
    FMasterVolume: Double;
    FAmigaFilter: Boolean;
    FStrictSampleMap: Boolean;
    FRampMs: Double;
    FRampStep: Double;
    //FDebugEnabled: Boolean;
    FDebugSampleDump: Integer;

    FLastRowKey: Integer;
    FSameRowCount: Integer;
    FRowStuckLimit: Integer;

    procedure LoadXM(const Data: TBytes);
    function PatternRows(Pat: Integer): Integer;
    function CellAt(Pat, Row, Ch: Integer): TXMCell;
    procedure BeginRow;
    procedure ApplyVolumeColumn(Ch: Integer; const Cell: TXMCell; Tick: Integer);
    procedure ApplyEffectRow(Ch: Integer; const Cell: TXMCell);
    procedure ApplyTick(Ch, Tick: Integer; const Cell: TXMCell);
    procedure TriggerNote(Ch: Integer; const Cell: TXMCell);
    procedure ResetEnvelopes(Ch: Integer);
    procedure AdvanceEnvelopes(Ch: Integer);
    procedure AdvanceRow;
    procedure AdvanceVoices;
    procedure MixFrame;
    function NextTick: Boolean;
    function EnvInterp(const E: TArray<TEnvPoint>; Pos: Integer): Integer;
    function NoteToPeriod(Note16: Double): Double;
    function PeriodToFreq(P: Double): Double;
    function NoteFrequency(Note, RelativeNote, Finetune: Integer): Double;
    function VoiceFrequency(const V: TXMVoice): Double;
    function MixVoiceSample(const S: TXMSample; Pos: Double; Dir: Integer): Double;
    function OrderHasNotes(OrderIdx: Integer): Boolean;
   // procedure DebugLog(const S: string);
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    procedure Reset;
    function FrameCount: Int64;
    function Skip(Frames: Integer): Integer;
    function Sample(out Left, Right: SmallInt): Boolean;
    property Title: string read FTitle;
    property Channels: Integer read FChannels;
    property LinearPeriods: Boolean read FLinearPeriods;
  //  property DebugEnabled: Boolean read FDebugEnabled write FDebugEnabled;
    property MasterVolume: Double read FMasterVolume write FMasterVolume;
    property AmigaFilter: Boolean read FAmigaFilter write FAmigaFilter;
    property StrictSampleMap: Boolean read FStrictSampleMap write FStrictSampleMap;
    property RampMs: Double read FRampMs write FRampMs;
    property LoopLimit: Integer read FLoopLimit write FLoopLimit;
    property OrderIndex: Integer read FOrder;
    property RowIndex: Integer read FRow;
    property SampleRate: Integer read FSampleRate;
  end;

implementation

const
  FX_ARPEGGIO            = $00;
  FX_PORTA_UP            = $01;
  FX_PORTA_DOWN          = $02;
  FX_TONE_PORTA          = $03;
  FX_VIBRATO             = $04;
  FX_TONE_PORTA_VOLSLIDE = $05;
  FX_VIBRATO_VOLSLIDE    = $06;
  FX_TREMOLO             = $07;
  FX_PAN                 = $08;
  FX_OFFSET              = $09;
  FX_VOLSLIDE            = $0A;
  FX_JUMP                = $0B;
  FX_SETVOL              = $0C;
  FX_BREAK               = $0D;
  FX_EXTRA               = $0E;
  FX_SPEED               = $0F;
  FX_GLOBALVOL           = $10;
  FX_GLOBALVOLSLIDE      = $11;
  FX_KEYOFF              = $14;
  FX_ENVPOS              = $15;
  FX_PANSLIDE            = $19;
  FX_RETRIG              = $1B;
  FX_TREMOR              = $1D;
  FX_EXTRAFINE           = $21;

  FV_SETVOL    = $1;
  FV_VOLDOWN   = $6;
  FV_VOLUP     = $7;
  FV_FINEDOWN  = $8;
  FV_FINEUP    = $9;
  FV_VIBSPEED  = $A;
  FV_VIBRATO   = $B;
  FV_PAN       = $C;
  FV_PANLEFT   = $D;
  FV_PANRIGHT  = $E;
  FV_TONEPORTA = $F;

  XM_REF_NOTE = 49;
  XM_REF_FREQ = 8363.0;

  XM_ROW_STUCK_LIMIT  = 256;
  XM_NOPROGRESS_LIMIT = 64;
  XM_FRAMECOUNT_STUCK_LIMIT = 512;

Sine: array[0..63] of Integer = (
  0,24,49,74,97,120,141,161,180,197,212,224,235,244,250,253,
  255,253,250,244,235,224,212,197,180,161,141,120,97,74,49,24,
  0,-24,-49,-74,-97,-120,-141,-161,-180,-197,-212,-224,-235,-244,-250,-253,
  -255,-253,-250,-244,-235,-224,-212,-197,-180,-161,-141,-120,-97,-74,-49,-24);

function CheckSignature(const Data: TBytes; Offset: Integer; const Sig: string): Boolean;
var
  i: Integer;
begin
  Result := False;
  if Length(Sig) > Length(Data) - Offset then Exit;
  for i := 1 to Length(Sig) do
    if Data[Offset + i - 1] <> Ord(Sig[i]) then Exit;
  Result := True;
end;

function SStr(const Data: TBytes; Offset, Len: Integer): string;
var
  N: Integer;
  S: string;
begin
  N := 0;
  while (N < Len) and (Offset + N < Length(Data)) and (Data[Offset + N] <> 0) do
    Inc(N);
  if N > 0 then
  begin
    S := TEncoding.ASCII.GetString(Data, Offset, N);
    Result := S.Trim;
  end
  else
    Result := '';
end;

function SB(const Data: TBytes; Q: Integer): Byte;
begin
  if (Q < 0) or (Q >= Length(Data)) then Result := 0
  else Result := Data[Q];
end;

function SW(const Data: TBytes; Q: Integer): Word;
begin
  Result := SB(Data, Q) or (Word(SB(Data, Q+1)) shl 8);
end;

function SDW(const Data: TBytes; Q: Integer): Cardinal;
begin
  Result := Cardinal(SW(Data, Q)) or (Cardinal(SW(Data, Q+2)) shl 16);
end;

function Wrap8(V: Integer): Integer; inline;
begin
  Result := ((V + 128) and $FF) - 128;
end;

function Wrap16(V: Integer): Integer; inline;
begin
  Result := ((V + 32768) and $FFFF) - 32768;
end;

{ ------------------------------------------------------------------ TXM --- }

constructor TXM.Create(const Data: TBytes);
begin
  inherited Create;
  FSampleRate := 44100;
  FVisited := TDictionary<Integer, Integer>.Create;
  FFilter[0].Configure(FSampleRate, 3275); FFilter[0].Reset;
  FFilter[1].Configure(FSampleRate, 3275); FFilter[1].Reset;
  FDC[0].Configure(FSampleRate, 5); FDC[0].Reset;
  FDC[1].Configure(FSampleRate, 5); FDC[1].Reset;
  //FDebugEnabled := False;
  FAmigaFilter := False;
  FStrictSampleMap := True;
  FRampMs := 1.0;
  FMasterVolume := 1.0;
  FLoopLimit := MaxInt;
  FLastRowKey := -1;
  FSameRowCount := 0;
  FRowStuckLimit := XM_ROW_STUCK_LIMIT;
  LoadXM(Data);
  Reset;
end;

destructor TXM.Destroy;
begin
  FVisited.Free;
  inherited;
end;
{
procedure TXM.DebugLog(const S: string);
begin
  if FDebugEnabled then
    WriteLn('XM[debug]: ', S);
end;
}
procedure TXM.Reset;
var
  C: Integer;
begin
  SetLength(FVoices, FChannels);
  for C := 0 to High(FVoices) do
  begin
    FVoices[C] := Default(TXMVoice);
    FVoices[C].Panning := 128;
    FVoices[C].FadeVol := 1.0;
    FVoices[C].VolEnvVal := 1.0;
    FVoices[C].PanEnvVal := 32;
    FVoices[C].PingPongDir := 1;
    FVoices[C].HostCh := C;
    FVoices[C].SampleIdx := -1;
    FVoices[C].InstrumentIdx := -1;
  end;
  FVisited.Clear;
  FOrder := 0; FRow := 0; FTick := 0;
  FSpeed := EnsureRange(FInitialSpeed, 1, 255);
  FTempo := EnsureRange(FInitialTempo, 32, 255);
  FGlobalVolume := 64;
  FTempoFraction := 0; FSamplesLeft := 0; FEnded := False;
  FJumpPending := False; FBreakPending := False;
  FJumpOrder := 0; FJumpRow := 0; FBreakRow := 0;
  FPatternDelay := 0; FLoopRow := 0; FLoopCount := 0; FInDelayRow := False;
  FE6xJumpPending := False;
  FDebugSampleDump := 0;
  FLastRowKey := -1;
  FSameRowCount := 0;
  FMixGain := Min(1.0, 1.6 / Sqrt(Max(1, FChannels)));
  if FRampMs > 0 then
    FRampStep := 1.0 / (FRampMs * 0.001 * FSampleRate)
  else
    FRampStep := 1.0;
  FFilter[0].Reset; FFilter[1].Reset;
  FDC[0].Reset; FDC[1].Reset;
end;

{ --------------------------------------------------------------- loader --- }

procedure TXM.LoadXM(const Data: TBytes);
var
  HeaderSize, SongLen, PatCount, InsCount, N, i, j, k: Integer;
  P, Start, PH, Rows, PackedSize, DataStart, InstEnd: Integer;
  InstSize, SampleHeaderSize: Integer;
  NS, B, Mask: Integer;
  C: TXMCell;
  Acc, SmpVal: Integer;
  VolPts, PanPts: TArray<TEnvPoint>;
  NVol, NPan, Sus, LSp, LEp, VType, PType, FadeVal: Integer;
  PSus, PLSp, PLEp: Integer;
  RawLen, RawLoopStart, RawLoopLen: Int64;
  BytesPerSample: Integer;

  function IBS(Off: Integer): Integer;
  begin
    if (Off >= Start) and (Off < InstEnd) then Result := SB(Data, Off)
    else Result := 0;
  end;

  function IWS(Off: Integer): Integer;
  begin
    if (Off >= Start) and (Off + 1 < InstEnd) then Result := SW(Data, Off)
    else Result := 0;
  end;

begin
  if Length(Data) < 80 then
    raise Exception.Create('XM: too short');
  if not CheckSignature(Data, 0, 'Extended Module: ') then
    raise Exception.Create('XM: invalid signature');

  FTitle := SStr(Data, 17, 20);
  HeaderSize := SDW(Data, 60);
  if HeaderSize < 20 then HeaderSize := 20;
  SongLen := Min(SW(Data, 64), 256);
  FRestartPos := SB(Data, 66);
  FChannels := SW(Data, 68);
  PatCount := Min(SW(Data, 70), 256);
  InsCount := Min(SW(Data, 72), 128);
  FLinearPeriods := (SW(Data, 74) and 1) <> 0;
  FInitialSpeed := SW(Data, 76);
  FInitialTempo := SW(Data, 78);
  if (FChannels < 1) or (FChannels > 64) then
    raise Exception.Create('XM: invalid channel count');
  if FInitialSpeed = 0 then FInitialSpeed := 6;
  if FInitialTempo = 0 then FInitialTempo := 125;

 // DebugLog(Format('header: channels=%d patterns=%d instruments=%d speed=%d tempo=%d linear=%s',
  //  [FChannels, PatCount, InsCount, FInitialSpeed, FInitialTempo, BoolToStr(FLinearPeriods, True)]));

  SetLength(FOrders, SongLen);
  for i := 0 to SongLen - 1 do
    FOrders[i] := SB(Data, 80 + i);

  SetLength(FPatterns, PatCount);
  P := 60 + HeaderSize;
  for i := 0 to PatCount - 1 do
  begin
    Start := P;
    if Start + 9 > Length(Data) then Break;
    PH := SDW(Data, Start);
    if PH < 9 then PH := 9;
    Rows := SW(Data, Start + 5);
    if (Rows < 1) or (Rows > 256) then Rows := 64;
    PackedSize := SW(Data, Start + 7);
    FPatterns[i].Rows := Rows;
    SetLength(FPatterns[i].Cells, Rows * FChannels);
    for j := 0 to High(FPatterns[i].Cells) do
      FPatterns[i].Cells[j] := Default(TXMCell);
    DataStart := Start + PH;
    P := DataStart;
    for j := 0 to Rows - 1 do
      for k := 0 to FChannels - 1 do
      begin
        C := Default(TXMCell);
        if P >= DataStart + PackedSize then Continue;
        B := SB(Data, P); Inc(P);
        if (B and $80) <> 0 then
        begin
          Mask := B;
          if (Mask and 1) <> 0 then begin C.Note := SB(Data, P); Inc(P); end;
          if (Mask and 2) <> 0 then begin C.Instrument := SB(Data, P); Inc(P); end;
          if (Mask and 4) <> 0 then begin C.Volume := SB(Data, P); Inc(P); end;
          if (Mask and 8) <> 0 then begin C.Effect := SB(Data, P); Inc(P); end;
          if (Mask and 16) <> 0 then begin C.Param := SB(Data, P); Inc(P); end;
        end
        else
        begin
          C.Note := B;
          C.Instrument := SB(Data, P); Inc(P);
          C.Volume := SB(Data, P); Inc(P);
          C.Effect := SB(Data, P); Inc(P);
          C.Param := SB(Data, P); Inc(P);
        end;
        if C.Note = 97 then C.Note := 255;
        if (C.Note <> 255) and ((C.Note < 1) or (C.Note > 96)) then C.Note := 0;
        FPatterns[i].Cells[j * FChannels + k] := C;
      end;
    P := DataStart + PackedSize;
  //  DebugLog(Format('pat[%d]: rows=%d packed=%d (at %d)', [i, Rows, PackedSize, Start]));
  end;

  SetLength(FInstruments, InsCount);
  SetLength(FSamples, 0);

  for i := 0 to InsCount - 1 do
  begin
    Start := P;
    if Start + 29 > Length(Data) then Break;
    InstSize := SDW(Data, Start);
    if InstSize < 29 then InstSize := 29;
    InstEnd := Start + InstSize;
    if InstEnd > Length(Data) then InstEnd := Length(Data);
    FInstruments[i] := Default(TXMInstrument);
    FInstruments[i].Name := SStr(Data, Start + 4, 22);
    NS := IWS(Start + 27);
    if NS > 1024 then NS := 1024;
    FInstruments[i].NumSamples := NS;
    FInstruments[i].FirstSampleIdx := Length(FSamples);
    for j := 0 to 95 do
      FInstruments[i].SampleOfNote[j] := -1;

    if NS = 0 then
    begin
      P := InstEnd;
      Continue;
    end;

    SampleHeaderSize := SDW(Data, Start + 29);
    if (SampleHeaderSize < 40) or (SampleHeaderSize > 4096) then
      SampleHeaderSize := 40;

    for j := 0 to 95 do
    begin
      B := IBS(Start + 33 + j);
      if B < NS then
        FInstruments[i].SampleOfNote[j] := Length(FSamples) + B;
    end;

    SetLength(VolPts, 12);
    SetLength(PanPts, 12);
    for j := 0 to 11 do
    begin
      VolPts[j].X := IWS(Start + 129 + j * 4);
      VolPts[j].Y := EnsureRange(IWS(Start + 131 + j * 4), 0, 64);
      PanPts[j].X := IWS(Start + 177 + j * 4);
      PanPts[j].Y := EnsureRange(IWS(Start + 179 + j * 4), 0, 64);
    end;

    NVol := Min(IBS(Start + 225), 12);
    NPan := Min(IBS(Start + 226), 12);
    Sus := IBS(Start + 227);
    LSp := IBS(Start + 228);
    LEp := IBS(Start + 229);
    PSus := IBS(Start + 230);
    PLSp := IBS(Start + 231);
    PLEp := IBS(Start + 232);
    VType := IBS(Start + 233);
    PType := IBS(Start + 234);
    FadeVal := IWS(Start + 239);

    with FInstruments[i] do
    begin
      VolEnv := Copy(VolPts, 0, NVol);
      PanEnv := Copy(PanPts, 0, NPan);
      VolEnvPoints := NVol;
      PanEnvPoints := NPan;
      VolEnvOn := ((VType and 1) <> 0) and (NVol > 0);
      VolSusOn := (VType and 2) <> 0;
      VolLoopOn := (VType and 4) <> 0;
      PanEnvOn := ((PType and 1) <> 0) and (NPan > 0);
      PanSusOn := (PType and 2) <> 0;
      PanLoopOn := (PType and 4) <> 0;
      VolSusPoint := EnsureRange(Sus, 0, Max(0, NVol - 1));
      VolLoopStart := EnsureRange(LSp, 0, Max(0, NVol - 1));
      VolLoopEnd := EnsureRange(LEp, 0, Max(0, NVol - 1));
      PanSusPoint := EnsureRange(PSus, 0, Max(0, NPan - 1));
      PanLoopStart := EnsureRange(PLSp, 0, Max(0, NPan - 1));
      PanLoopEnd := EnsureRange(PLEp, 0, Max(0, NPan - 1));
      if VolLoopEnd < VolLoopStart then VolLoopOn := False;
      if PanLoopEnd < PanLoopStart then PanLoopOn := False;
      VolumeFadeOut := FadeVal;
      VibratoType := IBS(Start + 235) and 3;
      VibratoSweep := IBS(Start + 236);
      VibratoDepth := IBS(Start + 237);
      VibratoRate := IBS(Start + 238);
    end;

    P := InstEnd;

    N := Length(FSamples);
    SetLength(FSamples, N + NS);

    for j := 0 to NS - 1 do
    begin
      RawLen := SDW(Data, P);
      RawLoopStart := SDW(Data, P + 4);
      RawLoopLen := SDW(Data, P + 8);
      FSamples[N + j] := Default(TXMSample);
      FSamples[N + j].Volume := EnsureRange(SB(Data, P + 12), 0, 64);
      FSamples[N + j].Finetune := Wrap8(SB(Data, P + 13));
      B := SB(Data, P + 14);
      FSamples[N + j].Is16Bit := (B and $10) <> 0;
      FSamples[N + j].LoopType := B and 3;
      FSamples[N + j].Panning := SB(Data, P + 15);
      FSamples[N + j].RelativeNote := Wrap8(SB(Data, P + 16));
      FSamples[N + j].Name := SStr(Data, P + 18, 22);
      FSamples[N + j].VibType := FInstruments[i].VibratoType;
      FSamples[N + j].VibSweep := FInstruments[i].VibratoSweep;
      FSamples[N + j].VibDepth := FInstruments[i].VibratoDepth;
      FSamples[N + j].VibRate := FInstruments[i].VibratoRate;

      if FSamples[N + j].Is16Bit then
      begin
        RawLen := RawLen div 2;
        RawLoopStart := RawLoopStart div 2;
        RawLoopLen := RawLoopLen div 2;
      end;
      if RawLen > Length(Data) then RawLen := Length(Data);
      FSamples[N + j].Length := RawLen;
      if RawLoopStart > RawLen then RawLoopStart := RawLen;
      if RawLoopStart + RawLoopLen > RawLen then
        RawLoopLen := Max(0, RawLen - RawLoopStart);
      if (FSamples[N + j].LoopType = 0) or (RawLoopLen <= 0) then
      begin
        FSamples[N + j].LoopType := 0;
        RawLoopStart := 0; RawLoopLen := 0;
      end;
      FSamples[N + j].LoopStart := RawLoopStart;
      FSamples[N + j].LoopLength := RawLoopLen;
      FSamples[N + j].C2Speed := XM_REF_FREQ;
      Inc(P, SampleHeaderSize);
    end;

    for j := 0 to NS - 1 do
    begin
      SetLength(FSamples[N + j].Data, FSamples[N + j].Length);
      Acc := 0;
      if FSamples[N + j].Is16Bit then
        BytesPerSample := 2
      else
        BytesPerSample := 1;
      for k := 0 to High(FSamples[N + j].Data) do
      begin
        if P + BytesPerSample > Length(Data) then
        begin
          FSamples[N + j].Data[k] := Acc;
          Inc(P, BytesPerSample);
          Continue;
        end;
        if FSamples[N + j].Is16Bit then
        begin
          SmpVal := Wrap16(SB(Data, P) or (SB(Data, P + 1) shl 8));
          Acc := Wrap16(Acc + SmpVal);
          FSamples[N + j].Data[k] := Acc;
        end
        else
        begin
          Acc := Wrap8(Acc + Wrap8(SB(Data, P)));
          FSamples[N + j].Data[k] := Acc shl 8;
        end;
        Inc(P, BytesPerSample);
      end;
     { if FDebugEnabled then
        DebugLog(Format('sample[%d] ins=%d "%s" len=%d loop=(%d,%d) type=%d vol=%d pan=%d rel=%d fine=%d 16bit=%s',
          [N + j, i, FSamples[N + j].Name, FSamples[N + j].Length,
           FSamples[N + j].LoopStart, FSamples[N + j].LoopLength,
           FSamples[N + j].LoopType, FSamples[N + j].Volume, FSamples[N + j].Panning,
           FSamples[N + j].RelativeNote, FSamples[N + j].Finetune,
           BoolToStr(FSamples[N + j].Is16Bit, True)])); }
    end;
  end;

 { DebugLog(Format('loaded: patterns=%d instruments=%d samples=%d',
    [Length(FPatterns), Length(FInstruments), Length(FSamples)]));
  for i := 0 to Min(5, High(FInstruments)) do
    DebugLog(Format('ins[%d] "%s" NS=%d first=%d note1->%d note49->%d',
      [i, FInstruments[i].Name, FInstruments[i].NumSamples,
       FInstruments[i].FirstSampleIdx, FInstruments[i].SampleOfNote[0],
       FInstruments[i].SampleOfNote[48]]));  }
end;

{ -------------------------------------------------------------- helpers --- }

function TXM.PatternRows(Pat: Integer): Integer;
begin
  if (Pat >= 0) and (Pat < Length(FPatterns)) and (FPatterns[Pat].Rows > 0) then
    Result := FPatterns[Pat].Rows
  else
    Result := 64;
end;

function TXM.CellAt(Pat, Row, Ch: Integer): TXMCell;
begin
  if (Pat >= 0) and (Pat < Length(FPatterns)) and
     (Row >= 0) and (Row < FPatterns[Pat].Rows) and
     (Ch >= 0) and (Ch < FChannels) then
    Result := FPatterns[Pat].Cells[Row * FChannels + Ch]
  else
    Result := Default(TXMCell);
end;

function TXM.NoteToPeriod(Note16: Double): Double;
begin
  if FLinearPeriods then
    Result := 7680.0 - 4.0 * Note16
  else
    Result := 32.0 * 856.0 * Power(2.0, -Note16 / (12.0 * 16.0));
end;

function TXM.PeriodToFreq(P: Double): Double;
begin
  if FLinearPeriods then
  begin
    if P < 1 then P := 1;
    Result := XM_REF_FREQ * Power(2.0, (4608.0 - P) / 768.0);
  end
  else
  begin
    if P < 1 then P := 1;
    Result := XM_REF_FREQ * 1712.0 / P;
  end;
  if Result > 1000000.0 then Result := 1000000.0;
end;

function TXM.NoteFrequency(Note, RelativeNote, Finetune: Integer): Double;
begin
  Result := PeriodToFreq(NoteToPeriod(16.0 * (Note + RelativeNote - 1) + Finetune / 8.0));
end;

function TXM.VoiceFrequency(const V: TXMVoice): Double;
var
  P: Double;
begin
  P := V.Period - V.VibratoOffset - V.AutoVibOffset;
  if V.ArpOffset <> 0 then
  begin
    if FLinearPeriods then
      P := P - V.ArpOffset * 64.0
    else
      P := P * Power(2.0, -V.ArpOffset / 12.0);
  end;
  Result := PeriodToFreq(P);
end;

function TXM.EnvInterp(const E: TArray<TEnvPoint>; Pos: Integer): Integer;
var
  k: Integer;
begin
  if Length(E) = 0 then Exit(64);
  if Pos <= E[0].X then Exit(E[0].Y);
  for k := 0 to High(E) - 1 do
    if Pos < E[k + 1].X then
    begin
      if E[k + 1].X = E[k].X then Exit(E[k + 1].Y);
      Exit(E[k].Y + (E[k + 1].Y - E[k].Y) * (Pos - E[k].X) div (E[k + 1].X - E[k].X));
    end;
  Result := E[High(E)].Y;
end;

procedure TXM.ResetEnvelopes(Ch: Integer);
var
  V: ^TXMVoice;
begin
  V := @FVoices[Ch];
  V^.VolEnvPos := 0;
  V^.PanEnvPos := 0;
  V^.VolEnvVal := 1.0;
  V^.PanEnvVal := 32;
  V^.FadeVol := 1.0;
  V^.Fading := False;
  V^.KeyOff := False;
  V^.AutoVibTicks := 0;
  V^.AutoVibOffset := 0;
end;

{ ----------------------------------------------------------- note trigger - }

procedure TXM.TriggerNote(Ch: Integer; const Cell: TXMCell);
var
  V: ^TXMVoice;
  II, SI, NN: Integer;
  KeepVolume, Porta: Boolean;
  S: ^TXMSample;
begin
  V := @FVoices[Ch];

  if Cell.Note = 255 then
  begin
    V^.KeyOff := True;
    V^.Fading := True;
    Exit;
  end;

  II := V^.InstrumentIdx;
  if Cell.Instrument > 0 then
  begin
    if Cell.Instrument > Length(FInstruments) then
    begin
      V^.Active := False;
      Exit;
    end;
    II := Cell.Instrument - 1;
  end;

  if Cell.Note = 0 then
  begin
    if (Cell.Instrument > 0) and (II >= 0) and (II < Length(FInstruments)) and
       (FInstruments[II].NumSamples = 0) then
    begin
      V^.Active := False;
      Exit;
    end;
    if (Cell.Instrument > 0) and (II >= 0) and (II < Length(FInstruments)) and
       (FInstruments[II].NumSamples > 0) then
    begin
      SI := FInstruments[II].FirstSampleIdx;
      if (V^.Note >= 1) and (V^.Note <= 96) and
         (FInstruments[II].SampleOfNote[V^.Note - 1] >= 0) then
        SI := FInstruments[II].SampleOfNote[V^.Note - 1];
      V^.InstrumentIdx := II;
      if (SI >= 0) and (SI < Length(FSamples)) then
      begin
        V^.Volume := FSamples[SI].Volume;
        V^.Panning := FSamples[SI].Panning;
        V^.FadeDec := FInstruments[II].VolumeFadeOut;
      end;
      ResetEnvelopes(Ch);
    end;
    Exit;
  end;

  NN := Cell.Note;
  SI := -1;
  if (II >= 0) and (II < Length(FInstruments)) then
    SI := FInstruments[II].SampleOfNote[NN - 1];
  if SI < 0 then
  begin
    if FStrictSampleMap then
    begin
      V^.Active := False;
      {if FDebugEnabled then
        DebugLog(Format('cut ch=%d ins=%d note=%d: нота вне карты сэмплов', [Ch, II, NN]));}
      Exit;
    end;
    if (II >= 0) and (II < Length(FInstruments)) and
       (FInstruments[II].NumSamples > 0) then
      SI := FInstruments[II].FirstSampleIdx;
  end;
  if (SI < 0) or (SI >= Length(FSamples)) or (FSamples[SI].Length = 0) then
  begin
    V^.Active := False;
    Exit;
  end;
  S := @FSamples[SI];

  Porta := (Cell.Effect = FX_TONE_PORTA) or
           ((Cell.Volume shr 4) = FV_TONEPORTA);
  if Porta then
  begin
    V^.TargetPeriod := NoteToPeriod(16.0 * (NN + S^.RelativeNote - 1) + V^.Finetune / 8.0);
    if Cell.Instrument > 0 then
    begin
      V^.InstrumentIdx := II;
      V^.Volume := S^.Volume;
      V^.FadeDec := FInstruments[II].VolumeFadeOut;
      ResetEnvelopes(Ch);
    end;
    Exit;
  end;

  KeepVolume := (Cell.Instrument = 0) and V^.Active and (V^.SampleIdx >= 0);

  V^.InstrumentIdx := II;
  V^.SampleIdx := SI;
  V^.Note := NN;
  V^.Finetune := S^.Finetune;
  V^.Period := NoteToPeriod(16.0 * (NN + S^.RelativeNote - 1) + S^.Finetune / 8.0);
  V^.BasePeriod := V^.Period;
  V^.TargetPeriod := V^.Period;
  V^.Position := 0;
  V^.CurAmp := 0;
  V^.PingPongDir := 1;
  V^.Active := True;
  if not KeepVolume then V^.Volume := S^.Volume;
  V^.Panning := S^.Panning;
  V^.TremoloOffset := 0;
  V^.VibratoOffset := 0;
  V^.VibratoPhase := 0;
  V^.TremoloPhase := 0;
  V^.ArpOffset := 0;
  V^.TremorPos := 0;
  if (II >= 0) and (II < Length(FInstruments)) then
    V^.FadeDec := FInstruments[II].VolumeFadeOut;
  ResetEnvelopes(Ch);

{  if FDebugEnabled and (FDebugSampleDump < 32) then
  begin
    DebugLog(Format('note ch=%d ins=%d note=%d sample=%d "%s" rel=%d fine=%d freq=%.2f Hz vol=%d',
      [Ch, II, NN, SI, S^.Name, S^.RelativeNote, S^.Finetune,
       VoiceFrequency(V^), V^.Volume]));
    Inc(FDebugSampleDump);
  end; }
end;

{ ------------------------------------------------------------- row start -- }

procedure TXM.BeginRow;
var
  Key, Pat, C, Count: Integer;
  Cell: TXMCell;
  V: ^TXMVoice;
  HasVib: Boolean;
begin
  if FOrder >= Length(FOrders) then begin FEnded := True; Exit; end;
  if FOrder < 0 then FOrder := 0;

  // Защита от залипания на одной и той же (Order,Row).
  Key := (FOrder shl 8) or (FRow and $FF);
  if Key = FLastRowKey then
    Inc(FSameRowCount)
  else
  begin
    FLastRowKey := Key;
    FSameRowCount := 1;
  end;
  if FSameRowCount > FRowStuckLimit then
  begin
    {if FDebugEnabled then
      DebugLog(Format('row-stuck guard: order=%d row=%d count=%d -> FEnded',
        [FOrder, FRow, FSameRowCount])); }
    FEnded := True;
    Exit;
  end;

  if FVisited.TryGetValue(Key, Count) then
    FVisited[Key] := Count + 1
  else
    FVisited.Add(Key, 1);

  Pat := FOrders[FOrder];

  //  логируем все ненулевые ячейки строки при первом визите
  // (для order 0 и для первых нескольких строк каждого паттерна).
 { if FDebugEnabled and ((FOrder = 0) or (FRow = 0)) and (FSameRowCount = 1) then
  begin
    DebugLog(Format('BeginRow: order=%d row=%d pat=%d rows=%d',
      [FOrder, FRow, Pat, PatternRows(Pat)]));
    for C := 0 to FChannels - 1 do
    begin
      Cell := CellAt(Pat, FRow, C);
      if (Cell.Note <> 0) or (Cell.Instrument <> 0) or
         (Cell.Volume <> 0) or (Cell.Effect <> 0) then
        DebugLog(Format('  ch=%d note=%d ins=%d vol=%d fx=%02X param=%02X',
          [C, Cell.Note, Cell.Instrument, Cell.Volume, Cell.Effect, Cell.Param]));
    end;
  end;}

  FJumpPending := False;
  FBreakPending := False;

  for C := 0 to FChannels - 1 do
  begin
    Cell := CellAt(Pat, FRow, C);
    V := @FVoices[C];
    V^.ArpOffset := 0;

    HasVib := (Cell.Effect = FX_VIBRATO) or (Cell.Effect = FX_VIBRATO_VOLSLIDE) or
              ((Cell.Effect = FX_EXTRA) and ((Cell.Param shr 4) = 4)) or
              ((Cell.Volume shr 4) = FV_VIBRATO);
    if not HasVib then V^.VibratoOffset := 0;

    if (Cell.Effect = FX_EXTRA) and ((Cell.Param shr 4) = $D) and
       ((Cell.Param and 15) > 0) and (Cell.Note <> 0) then
    begin
      V^.DelayCell := Cell;
      V^.DelayTicks := Cell.Param and 15;
    end
    else
    begin
      V^.DelayTicks := 0;
      TriggerNote(C, Cell);
      ApplyVolumeColumn(C, Cell, 0);
    end;
    ApplyEffectRow(C, Cell);
  end;
end;

procedure TXM.ApplyVolumeColumn(Ch: Integer; const Cell: TXMCell; Tick: Integer);
var
  V: ^TXMVoice;
  VC, Hi, Lo: Integer;
begin
  V := @FVoices[Ch];
  VC := Cell.Volume;
  if VC = 0 then Exit;
  if (VC >= $10) and (VC <= $50) then
  begin
    if Tick = 0 then
    begin
      V^.Volume := VC - $10;
      V^.TremoloOffset := 0;
    end;
    Exit;
  end;
  Hi := VC shr 4;
  Lo := VC and 15;

  case Hi of
    FV_VOLDOWN:
      if Tick > 0 then begin V^.Volume := Max(0, V^.Volume - Lo); V^.TremoloOffset := 0; end;
    FV_VOLUP:
      if Tick > 0 then begin V^.Volume := Min(64, V^.Volume + Lo); V^.TremoloOffset := 0; end;
    FV_FINEDOWN:
      if Tick = 0 then begin V^.Volume := Max(0, V^.Volume - Lo); V^.TremoloOffset := 0; end;
    FV_FINEUP:
      if Tick = 0 then begin V^.Volume := Min(64, V^.Volume + Lo); V^.TremoloOffset := 0; end;
    FV_VIBSPEED:
      if (Tick = 0) and (Lo <> 0) then V^.VibratoSpeed := Lo;
    FV_VIBRATO:
      begin
        if (Tick = 0) and (Lo <> 0) then V^.VibratoDepth := Lo;
        if Tick > 0 then
        begin
          V^.VibratoOffset := Sine[V^.VibratoPhase and 63] * V^.VibratoDepth / 32.0;
          Inc(V^.VibratoPhase, V^.VibratoSpeed);
        end;
      end;
    FV_PAN:
      if Tick = 0 then V^.Panning := EnsureRange(Lo * 17, 0, 255);
    FV_PANLEFT:
      if Tick > 0 then V^.Panning := Max(0, V^.Panning - Lo);
    FV_PANRIGHT:
      if Tick > 0 then V^.Panning := Min(255, V^.Panning + Lo);
    FV_TONEPORTA:
      begin
        if (Tick = 0) and (Lo <> 0) then V^.TonePortaSpeed := Lo shl 4;
        if Tick > 0 then
        begin
          if V^.Period < V^.TargetPeriod then
            V^.Period := Min(V^.TargetPeriod, V^.Period + 4.0 * V^.TonePortaSpeed)
          else
            V^.Period := Max(V^.TargetPeriod, V^.Period - 4.0 * V^.TonePortaSpeed);
        end;
      end;
  end;
end;

procedure TXM.ApplyEffectRow(Ch: Integer; const Cell: TXMCell);
var
  V: ^TXMVoice;
  P, Hi, Lo, Sub: Integer;
  S: ^TXMSample;
begin
  V := @FVoices[Ch];
  P := Cell.Param;
  Hi := P shr 4;
  Lo := P and 15;

  if P <> 0 then
  begin
    case Cell.Effect of
      FX_PORTA_UP:   V^.PortaUpSpeed := P;
      FX_PORTA_DOWN: V^.PortaDownSpeed := P;
      FX_TONE_PORTA, FX_TONE_PORTA_VOLSLIDE: V^.TonePortaSpeed := P;
      FX_VOLSLIDE:   V^.VolSlideMem := P;
      FX_RETRIG:     V^.RetrigCount := P;
      FX_TREMOR:     V^.TremorMem := P;
      FX_OFFSET:     V^.OffsetMem := P;
    end;
  end;

  case Cell.Effect of
    FX_PAN:
      V^.Panning := EnsureRange(P, 0, 255);

    FX_OFFSET:
      begin
        if Cell.Note <> 0 then
        begin
          V^.Position := V^.OffsetMem * 256.0;
          if (V^.SampleIdx >= 0) and (V^.SampleIdx < Length(FSamples)) then
          begin
            S := @FSamples[V^.SampleIdx];
            if V^.Position >= S^.Length then V^.Active := False;
          end;
        end;
      end;

    FX_SETVOL:
      begin
        V^.Volume := EnsureRange(P, 0, 64);
        V^.TremoloOffset := 0;
      end;

    FX_SPEED:
      begin
        if P = 0 then FEnded := True
        else if P < $20 then FSpeed := P
        else FTempo := P;
      end;

    FX_GLOBALVOL:
      FGlobalVolume := EnsureRange(P, 0, 64);

    FX_JUMP:
      begin
        // B00 на (0,0) — бесконечный цикл; игнорируем, как FT2.
        if not ((P = 0) and (FOrder = 0) and (FRow = 0)) then
        begin
          FJumpPending := True;
          FJumpOrder := P;
          FJumpRow := 0;
        end;
      end;

    FX_BREAK:
      begin
        FBreakPending := True;
        FBreakRow := EnsureRange(Hi * 10 + Lo, 0, 255);
      end;

    FX_KEYOFF:
      if P = 0 then begin V^.KeyOff := True; V^.Fading := True; end;

    FX_ENVPOS:
      begin
        V^.VolEnvPos := P;
        V^.PanEnvPos := P;
      end;

    FX_EXTRAFINE:
      begin
        if Hi = 1 then V^.Period := Max(1, V^.Period - Lo)
        else if Hi = 2 then V^.Period := V^.Period + Lo;
      end;

    FX_EXTRA:
      begin
        Sub := Hi;
        case Sub of
          1: V^.Period := Max(1, V^.Period - 4.0 * Lo);
          2: V^.Period := V^.Period + 4.0 * Lo;
          3: V^.Glissando := Lo;
          4: V^.VibratoWave := Lo and 3;
          5: begin
               if Lo >= 8 then V^.Finetune := (Lo - 16) * 16
               else V^.Finetune := Lo * 16;
               if (V^.SampleIdx >= 0) and (V^.SampleIdx < Length(FSamples)) then
                 V^.Period := NoteToPeriod(16.0 * (V^.Note + FSamples[V^.SampleIdx].RelativeNote - 1)
                                           + V^.Finetune / 8.0);
               V^.BasePeriod := V^.Period;
             end;
          6: begin
               if Lo = 0 then FLoopRow := FRow
               else
               begin
                 if FLoopCount = 0 then FLoopCount := Lo
                 else Dec(FLoopCount);
                 if FLoopCount > 0 then
                 begin
                   FJumpPending := True;
                   FJumpOrder := FOrder;
                   FJumpRow := FLoopRow;
                   FE6xJumpPending := True;
                 end
                 else if Lo > 0 then FLoopCount := 0;
               end;
             end;
          7: V^.TremoloWave := Lo and 3;
          8: V^.Panning := EnsureRange(Lo * 17, 0, 255);
          $A: V^.Volume := Min(64, V^.Volume + Lo);
          $B: V^.Volume := Max(0, V^.Volume - Lo);
          $C: if Lo = 0 then begin V^.Volume := 0; V^.Active := False; end;
          $E: FPatternDelay := Lo;
        end;
      end;
  end;
end;

{ ------------------------------------------------------------- tick fx ---- }

procedure TXM.ApplyTick(Ch, Tick: Integer; const Cell: TXMCell);
var
  V: ^TXMVoice;
  P, Hi, Lo, A, B, Interval: Integer;
  DoVib, DoTrem, DoPorta, DoSlide: Boolean;
  SlideParam: Integer;
begin
  V := @FVoices[Ch];
  P := Cell.Param;
  Hi := P shr 4;
  Lo := P and 15;

  if (V^.DelayTicks > 0) and (Tick = V^.DelayTicks) then
  begin
    TriggerNote(Ch, V^.DelayCell);
    ApplyVolumeColumn(Ch, V^.DelayCell, 0);
    V^.DelayTicks := 0;
  end;

  if Tick = 0 then Exit;

  ApplyVolumeColumn(Ch, Cell, Tick);

  DoVib := False; DoTrem := False; DoPorta := False; DoSlide := False;
  SlideParam := 0;

  case Cell.Effect of
    FX_ARPEGGIO:
      begin
        if P <> 0 then
        begin
          case Tick mod 3 of
            1: V^.ArpOffset := Hi;
            2: V^.ArpOffset := Lo;
          else
            V^.ArpOffset := 0;
          end;
        end
        else V^.ArpOffset := 0;
      end;

    FX_PORTA_UP:
      V^.Period := Max(1, V^.Period - 4.0 * V^.PortaUpSpeed);

    FX_PORTA_DOWN:
      V^.Period := V^.Period + 4.0 * V^.PortaDownSpeed;

    FX_TONE_PORTA:
      DoPorta := True;

    FX_VIBRATO:
      begin
        if Hi <> 0 then V^.VibratoSpeed := Hi;
        if Lo <> 0 then V^.VibratoDepth := Lo;
        DoVib := True;
      end;

    FX_TONE_PORTA_VOLSLIDE:
      begin
        DoPorta := True;
        DoSlide := True;
        SlideParam := V^.VolSlideMem;
      end;

    FX_VIBRATO_VOLSLIDE:
      begin
        DoVib := True;
        DoSlide := True;
        SlideParam := V^.VolSlideMem;
      end;

    FX_TREMOLO:
      begin
        if Hi <> 0 then V^.TremoloSpeed := Hi;
        if Lo <> 0 then V^.TremoloDepth := Lo;
        DoTrem := True;
      end;

    FX_VOLSLIDE:
      begin
        DoSlide := True;
        SlideParam := V^.VolSlideMem;
      end;

    FX_GLOBALVOLSLIDE:
      begin
        if Hi > 0 then FGlobalVolume := Min(64, FGlobalVolume + Hi)
        else if Lo > 0 then FGlobalVolume := Max(0, FGlobalVolume - Lo);
      end;

    FX_PANSLIDE:
      begin
        if Hi > 0 then V^.Panning := Min(255, V^.Panning + Hi)
        else if Lo > 0 then V^.Panning := Max(0, V^.Panning - Lo);
      end;

    FX_KEYOFF:
      if Tick = P then begin V^.KeyOff := True; V^.Fading := True; end;

    FX_RETRIG:
      begin
        Interval := V^.RetrigCount and 15;
        if (Interval > 0) and (Tick mod Interval = 0) then
        begin
          V^.Position := 0;
          V^.PingPongDir := 1;
          if V^.SampleIdx >= 0 then V^.Active := True;
          case V^.RetrigCount shr 4 of
            1: V^.Volume := Max(0, V^.Volume - 1);
            2: V^.Volume := Max(0, V^.Volume - 2);
            3: V^.Volume := Max(0, V^.Volume - 4);
            4: V^.Volume := Max(0, V^.Volume - 8);
            5: V^.Volume := Max(0, V^.Volume - 16);
            6: V^.Volume := (V^.Volume * 2) div 3;
            7: V^.Volume := V^.Volume div 2;
            9: V^.Volume := Min(64, V^.Volume + 1);
            10: V^.Volume := Min(64, V^.Volume + 2);
            11: V^.Volume := Min(64, V^.Volume + 4);
            12: V^.Volume := Min(64, V^.Volume + 8);
            13: V^.Volume := Min(64, V^.Volume + 16);
            14: V^.Volume := Min(64, (V^.Volume * 3) div 2);
            15: V^.Volume := Min(64, V^.Volume * 2);
          end;
        end;
      end;

    FX_TREMOR:
      begin
        A := (V^.TremorMem shr 4) + 1;
        B := (V^.TremorMem and 15) + 1;
        if V^.TremorPos < A then V^.TremoloOffset := 0
        else V^.TremoloOffset := -64;
        Inc(V^.TremorPos);
        if V^.TremorPos >= A + B then V^.TremorPos := 0;
      end;

    FX_EXTRA:
      begin
        case Hi of
          4: DoVib := True;
          9: begin
               if (Lo > 0) and (Tick mod Lo = 0) then
               begin
                 V^.Position := 0;
                 V^.PingPongDir := 1;
                 if V^.SampleIdx >= 0 then V^.Active := True;
               end;
             end;
          $C: if Tick = Lo then V^.Volume := 0;
        end;
      end;
  end;

  if DoPorta then
  begin
    if V^.Period < V^.TargetPeriod then
      V^.Period := Min(V^.TargetPeriod, V^.Period + 4.0 * V^.TonePortaSpeed)
    else
      V^.Period := Max(V^.TargetPeriod, V^.Period - 4.0 * V^.TonePortaSpeed);
  end;

  if DoVib then
  begin
    if (Cell.Effect = FX_EXTRA) then
      V^.VibratoOffset := Sine[V^.VibratoPhase and 63] * V^.VibratoDepth / 128.0
    else
      V^.VibratoOffset := Sine[V^.VibratoPhase and 63] * V^.VibratoDepth / 32.0;
    Inc(V^.VibratoPhase, V^.VibratoSpeed);
  end;

  if DoTrem then
  begin
    V^.TremoloOffset := Round(Sine[V^.TremoloPhase and 63] * V^.TremoloDepth / 64.0);
    Inc(V^.TremoloPhase, V^.TremoloSpeed);
  end;

  if DoSlide then
  begin
    A := SlideParam shr 4;
    B := SlideParam and 15;
    if A > 0 then V^.Volume := Min(64, V^.Volume + A)
    else if B > 0 then V^.Volume := Max(0, V^.Volume - B);
    V^.TremoloOffset := 0;
  end;
end;

{ ------------------------------------------------------------- envelopes -- }

procedure TXM.AdvanceEnvelopes(Ch: Integer);
var
  V: ^TXMVoice;
  Ins: ^TXMInstrument;
  D: Double;
begin
  V := @FVoices[Ch];
  if (V^.InstrumentIdx < 0) or (V^.InstrumentIdx >= Length(FInstruments)) then
  begin
    V^.VolEnvVal := 1.0;
    V^.PanEnvVal := 32;
    Exit;
  end;
  Ins := @FInstruments[V^.InstrumentIdx];

  if Ins^.VibratoDepth > 0 then
  begin
    D := -Sine[((V^.AutoVibTicks * Ins^.VibratoRate) div 4) and 63] * Ins^.VibratoDepth / 256.0;
    if (Ins^.VibratoSweep > 0) and (V^.AutoVibTicks < Ins^.VibratoSweep) then
      D := D * V^.AutoVibTicks / Ins^.VibratoSweep;
    V^.AutoVibOffset := D;
    Inc(V^.AutoVibTicks);
  end
  else
    V^.AutoVibOffset := 0;

  if Ins^.VolEnvOn and (Ins^.VolEnvPoints > 0) then
  begin
    V^.VolEnvVal := EnvInterp(Ins^.VolEnv, V^.VolEnvPos) / 64.0;
    if (not V^.KeyOff) and Ins^.VolSusOn and
       (V^.VolEnvPos = Ins^.VolEnv[Ins^.VolSusPoint].X) then
    begin
    end
    else
    begin
      Inc(V^.VolEnvPos);
      if Ins^.VolLoopOn and (V^.VolEnvPos > Ins^.VolEnv[Ins^.VolLoopEnd].X) then
        V^.VolEnvPos := Ins^.VolEnv[Ins^.VolLoopStart].X;
      if V^.VolEnvPos >= Ins^.VolEnv[Ins^.VolEnvPoints - 1].X then
      begin
        V^.VolEnvPos := Ins^.VolEnv[Ins^.VolEnvPoints - 1].X;
        V^.Fading := True;
      end;
    end;
  end
  else
    V^.VolEnvVal := 1.0;

  if Ins^.PanEnvOn and (Ins^.PanEnvPoints > 0) then
  begin
    V^.PanEnvVal := EnvInterp(Ins^.PanEnv, V^.PanEnvPos);
    if (not V^.KeyOff) and Ins^.PanSusOn and
       (V^.PanEnvPos = Ins^.PanEnv[Ins^.PanSusPoint].X) then
    begin
    end
    else
    begin
      Inc(V^.PanEnvPos);
      if Ins^.PanLoopOn and (V^.PanEnvPos > Ins^.PanEnv[Ins^.PanLoopEnd].X) then
        V^.PanEnvPos := Ins^.PanEnv[Ins^.PanLoopStart].X;
      if V^.PanEnvPos >= Ins^.PanEnv[Ins^.PanEnvPoints - 1].X then
        V^.PanEnvPos := Ins^.PanEnv[Ins^.PanEnvPoints - 1].X;
    end;
  end
  else
    V^.PanEnvVal := 32;

  if V^.Fading then
  begin
    V^.FadeVol := V^.FadeVol - V^.FadeDec / 65536.0;
    if V^.FadeVol <= 0 then
    begin
      V^.FadeVol := 0;
      V^.Active := False;
    end;
  end;

  if V^.KeyOff and (V^.VolEnvVal * V^.FadeVol <= 0.0001) then
    V^.Active := False;
end;

{ -------------------------------------------------------------- sequencing  }

procedure TXM.AdvanceRow;
var
  Pat, Rows: Integer;
begin
  if FPatternDelay > 0 then
  begin
    Dec(FPatternDelay);
    FInDelayRow := True;
    Exit;
  end;
  FInDelayRow := False;

  Pat := FOrders[FOrder];
  Rows := PatternRows(Pat);

  if FJumpPending then
  begin
    FOrder := FJumpOrder;
    FRow := FJumpRow;
    if not FE6xJumpPending then
      FLoopCount := 0;
    FE6xJumpPending := False;
  end
  else if FBreakPending then
  begin
    Inc(FOrder);
    FRow := FBreakRow;
    FLoopCount := 0;
  end
  else
  begin
    Inc(FRow);
    if FRow >= Rows then
    begin
      FRow := 0;
      Inc(FOrder);
    end;
  end;

  if FOrder >= Length(FOrders) then
  begin
    FEnded := True;
    Exit;
  end;
  if FOrder < 0 then FOrder := 0;
  if FRow >= PatternRows(FOrders[FOrder]) then FRow := 0;
end;

function TXM.NextTick: Boolean;
var
  Pat, C: Integer;
  Cell: TXMCell;
begin
  Result := False;
  if FEnded then Exit;
  if (FTick = 0) and not FInDelayRow then
  begin
    BeginRow;
    if FEnded then Exit;
  end;

  Pat := FOrders[FOrder];
  for C := 0 to FChannels - 1 do
  begin
    Cell := CellAt(Pat, FRow, C);
    ApplyTick(C, FTick, Cell);
    if FVoices[C].Active then
      AdvanceEnvelopes(C);
  end;

  FTempoFraction := FTempoFraction + FSampleRate * 2.5 / FTempo;
  FSamplesLeft := Trunc(FTempoFraction);
  FTempoFraction := FTempoFraction - FSamplesLeft;
  Inc(FTick);

  if FTick >= FSpeed then
  begin
    FTick := 0;
    AdvanceRow;
  end;
  Result := True;
end;

procedure TXM.AdvanceVoices;
var
  C: Integer;
  V: ^TXMVoice;
  S: ^TXMSample;
  Freq, Step, Pos, LoopEnd, Over: Double;
  PingPong: Boolean;
  Guard: Integer;
begin
  for C := 0 to FChannels - 1 do
  begin
    V := @FVoices[C];
    if (V^.SampleIdx < 0) or (V^.SampleIdx >= Length(FSamples)) then
      Continue;
    S := @FSamples[V^.SampleIdx];
    if (S^.Length = 0) or (not V^.Active) then
      Continue;

    Freq := VoiceFrequency(V^);
    Step := Freq / FSampleRate;

    Pos := V^.Position + Step * V^.PingPongDir;
    if (S^.LoopType <> 0) and (S^.LoopLength > 0) then
    begin
      LoopEnd := S^.LoopStart + S^.LoopLength;
      PingPong := (S^.LoopType and 2) <> 0;
      if (Pos >= LoopEnd) or ((V^.PingPongDir < 0) and (Pos < S^.LoopStart)) then
      begin
        if PingPong then
        begin
          Guard := 0;
          while ((Pos >= LoopEnd) or (Pos < S^.LoopStart)) and (Guard < 64) do
          begin
            if Pos >= LoopEnd then
            begin
              Pos := 2.0 * LoopEnd - Pos;
              V^.PingPongDir := -1;
            end
            else
            begin
              Pos := 2.0 * S^.LoopStart - Pos;
              V^.PingPongDir := 1;
            end;
            Inc(Guard);
          end;
          if Guard >= 64 then
          begin
            Pos := S^.LoopStart;
            V^.PingPongDir := 1;
          end;
        end
        else
        begin
          Over := Pos - S^.LoopStart;
          Pos := S^.LoopStart + (Over - S^.LoopLength * Floor(Over / S^.LoopLength));
          V^.PingPongDir := 1;
        end;
      end;
    end
    else if Pos >= S^.Length then
    begin
      V^.Active := False;
      Pos := S^.Length;
    end;
    V^.Position := Pos;
  end;
end;

{ ------------------------------------------------------------------ mixer - }

function TXM.MixVoiceSample(const S: TXMSample; Pos: Double; Dir: Integer): Double;
var
  At, Nx, Len, LoopEnd: Integer;
  FracVal: Double;
begin
  Len := Integer(S.Length);
  if Len <= 0 then Exit(0);
  At := Trunc(Pos);
  if At < 0 then At := 0;
  if At >= Len then At := Len - 1;
  Nx := At + Dir;
  if (S.LoopType <> 0) and (S.LoopLength > 0) then
  begin
    LoopEnd := Integer(S.LoopStart + S.LoopLength);
    if Nx >= LoopEnd then
    begin
      if S.LoopType and 2 <> 0 then Nx := LoopEnd - 2 else Nx := Integer(S.LoopStart);
    end;
    if Nx < Integer(S.LoopStart) then Nx := Integer(S.LoopStart) + 1;
  end;
  if Nx >= Len then Nx := Len - 1;
  if Nx < 0 then Nx := 0;
  FracVal := Pos - At;
  Result := (S.Data[At] + (S.Data[Nx] - S.Data[At]) * FracVal) / 32768.0;
end;

function TXM.OrderHasNotes(OrderIdx: Integer): Boolean;
var
  Pat, R, C: Integer;
  Cell: TXMCell;
begin
  Result := False;
  if (OrderIdx < 0) or (OrderIdx >= Length(FOrders)) then Exit;
  Pat := FOrders[OrderIdx];
  if (Pat < 0) or (Pat >= Length(FPatterns)) then Exit;
  for R := 0 to FPatterns[Pat].Rows - 1 do
    for C := 0 to FChannels - 1 do
    begin
      Cell := FPatterns[Pat].Cells[R * FChannels + C];
      if (Cell.Note <> 0) or (Cell.Instrument <> 0) or
         (Cell.Effect <> 0) or (Cell.Volume <> 0) then
        Exit(True);
    end;
end;

procedure TXM.MixFrame;
var
  C: Integer;
  V: ^TXMVoice;
  S: ^TXMSample;
  L, R, X, Freq, Step, Amp, Pos, LoopEnd, Over: Double;
  Pan, Vol, Guard: Integer;
  PingPong: Boolean;
begin
  L := 0; R := 0;
  for C := 0 to FChannels - 1 do
  begin
    V := @FVoices[C];
    if (V^.SampleIdx < 0) or (V^.SampleIdx >= Length(FSamples)) then
    begin
      V^.CurAmp := 0;
      Continue;
    end;
    S := @FSamples[V^.SampleIdx];
    if S^.Length = 0 then
    begin
      V^.Active := False;
      V^.CurAmp := 0;
      Continue;
    end;

    Vol := 0;
    if V^.Active then
    begin
      Freq := VoiceFrequency(V^);
      Step := Freq / FSampleRate;
      Vol := EnsureRange(V^.Volume + V^.TremoloOffset, 0, 64);
      Amp := (Vol / 64.0) * V^.VolEnvVal * V^.FadeVol * (FGlobalVolume / 64.0);
    end
    else
    begin
      Amp := 0;
      Step := 0;
      Freq := 0;
      if V^.CurAmp <= 0.00001 then
      begin
        V^.CurAmp := 0;
        Continue;
      end;
    end;

    if V^.CurAmp < Amp then
      V^.CurAmp := Min(Amp, V^.CurAmp + FRampStep)
    else
      V^.CurAmp := Max(Amp, V^.CurAmp - FRampStep);

    Pan := EnsureRange(V^.Panning +
      ((V^.PanEnvVal - 32) * (128 - Abs(V^.Panning - 128))) div 32, 0, 255);

    X := MixVoiceSample(S^, V^.Position, V^.PingPongDir) * V^.CurAmp;
    L := L + X * (255 - Pan) / 255.0;
    R := R + X * Pan / 255.0;

   { if FDebugEnabled and not V^.DebugLogged then
    begin
      V^.DebugLogged := True;
      DebugLog(Format('mix ch=%d note=%d sample=%d step=%.6f freq=%.2f Hz vol=%d env=%.2f',
        [C, V^.Note, V^.SampleIdx, Step, Freq, Vol, V^.VolEnvVal]));
    end;}

    if not V^.Active then Continue;
    Pos := V^.Position + Step * V^.PingPongDir;
    if (S^.LoopType <> 0) and (S^.LoopLength > 0) then
    begin
      LoopEnd := S^.LoopStart + S^.LoopLength;
      PingPong := (S^.LoopType and 2) <> 0;
      if (Pos >= LoopEnd) or ((V^.PingPongDir < 0) and (Pos < S^.LoopStart)) then
      begin
        if PingPong then
        begin
          Guard := 0;
          while ((Pos >= LoopEnd) or (Pos < S^.LoopStart)) and (Guard < 64) do
          begin
            if Pos >= LoopEnd then
            begin
              Pos := 2.0 * LoopEnd - Pos;
              V^.PingPongDir := -1;
            end
            else
            begin
              Pos := 2.0 * S^.LoopStart - Pos;
              V^.PingPongDir := 1;
            end;
            Inc(Guard);
          end;
          if Guard >= 64 then
          begin
            Pos := S^.LoopStart;
            V^.PingPongDir := 1;
          end;
        end
        else
        begin
          Over := Pos - S^.LoopStart;
          Pos := S^.LoopStart + (Over - S^.LoopLength * Floor(Over / S^.LoopLength));
          V^.PingPongDir := 1;
        end;
      end;
    end
    else if Pos >= S^.Length then
    begin
      V^.Active := False;
      Pos := S^.Length;
    end;
    V^.Position := Pos;
  end;

  L := L * FMixGain * FMasterVolume;
  R := R * FMixGain * FMasterVolume;

  if FAmigaFilter then
  begin
    L := FFilter[0].Process(L);
    R := FFilter[1].Process(R);
  end;
  L := FDC[0].Process(L);
  R := FDC[1].Process(R);

  FLastL := EnsureRange(Round(L * 32767), -32768, 32767);
  FLastR := EnsureRange(Round(R * 32767), -32768, 32767);
end;

{ ------------------------------------------------------------------ public - }

function TXM.Skip(Frames: Integer): Integer;
var
  NoProgress, C, Take: Integer;
begin
  Result := 0;
  NoProgress := 0;
  while Result < Frames do
  begin
    if FEnded and (FSamplesLeft <= 0) then
    begin
      Reset;
      NoProgress := 0;
    end;
    if FSamplesLeft <= 0 then
    begin
      if not NextTick then
        Break;
      if FSamplesLeft <= 0 then
      begin
        Inc(NoProgress);
        if NoProgress > XM_NOPROGRESS_LIMIT then
        begin
          FEnded := True;
          Break;
        end;
        Continue;
      end;
      NoProgress := 0;
    end;
    Take := Min(FSamplesLeft, Frames - Result);
    Dec(FSamplesLeft, Take);
    Inc(Result, Take);
  end;

  for C := 0 to High(FVoices) do
  begin
    FVoices[C].CurAmp := 0;
    if FVoices[C].Active then
    begin
      FVoices[C].PingPongDir := 1;
      if (FVoices[C].SampleIdx >= 0) and
         (FVoices[C].SampleIdx < Length(FSamples)) then
        FVoices[C].Position := FSamples[FVoices[C].SampleIdx].LoopStart
      else
        FVoices[C].Position := 0;
    end;
  end;
end;

function TXM.Sample(out Left, Right: SmallInt): Boolean;
var
  NoProgress: Integer;
begin
  Result := False;
  if FEnded and (FSamplesLeft <= 0) then
    Reset;
  NoProgress := 0;
  while FSamplesLeft <= 0 do
  begin
    if not NextTick then
    begin
      Left := 0; Right := 0;
      Exit;
    end;
    if FSamplesLeft <= 0 then
    begin
      Inc(NoProgress);
      if NoProgress > XM_NOPROGRESS_LIMIT then
      begin
        FEnded := True;
        Left := 0; Right := 0;
        Exit;
      end;
    end
    else
      NoProgress := 0;
  end;
  MixFrame;
  Left := FLastL;
  Right := FLastR;
  Dec(FSamplesLeft);
  Result := True;
end;

function TXM.FrameCount: Int64;
var
  Count: Int64;
  NoProgress, StuckTicks: Integer;
  TicksSinceStart: Int64;
  PosKey, LastLoggedOrder: Integer;
  VisitedPositions: TDictionary<Integer, Boolean>;
  LastOrderHasNotes: Boolean;
begin
  Reset;
  Count := 0;
  NoProgress := 0;
  StuckTicks := 0;
  TicksSinceStart := 0;
  LastLoggedOrder := -1;
  LastOrderHasNotes := True;

 { DebugLog(Format('FrameCount: orders=%d pats=%d ins=%d samples=%d speed=%d tempo=%d rate=%d FEnded=%s',
    [Length(FOrders), Length(FPatterns), Length(FInstruments), Length(FSamples),
     FSpeed, FTempo, FSampleRate, BoolToStr(FEnded, True)]));  }

  VisitedPositions := TDictionary<Integer, Boolean>.Create;
  try
    while NextTick do
    begin
      if FOrder <> LastLoggedOrder then
      begin
        LastOrderHasNotes := OrderHasNotes(FOrder);
       { DebugLog(Format('  ORDER -> %d (pat=%d rows=%d hasNotes=%s) at tick=%d',
          [FOrder, FOrders[FOrder], PatternRows(FOrders[FOrder]),
           BoolToStr(LastOrderHasNotes, True), TicksSinceStart])); }
        LastLoggedOrder := FOrder;
      end;

      if FSamplesLeft > 0 then
      begin
        // Пустой хвостовой order (последний в FOrders) не учитываем
        // в длительности — другие плееры его тоже не играют.
        if not ((FOrder = Length(FOrders) - 1) and (not LastOrderHasNotes)) then
          Inc(Count, FSamplesLeft);
        NoProgress := 0;
      end
      else
      begin
        Inc(NoProgress);
        if NoProgress > XM_NOPROGRESS_LIMIT then
        begin
         // DebugLog(Format('FrameCount: NOPROGRESS break at tick=%d', [TicksSinceStart]));
          Break;
        end;
      end;

      PosKey := (FOrder shl 8) or (FRow and $FF);
      if VisitedPositions.ContainsKey(PosKey) then
      begin
        if FLoopCount > 0 then
          StuckTicks := 0
        else
          Inc(StuckTicks);
      end
      else
      begin
        VisitedPositions.AddOrSetValue(PosKey, True);
        StuckTicks := 0;
      end;
      if StuckTicks > XM_FRAMECOUNT_STUCK_LIMIT then
      begin
       { DebugLog(Format('FrameCount: STUCK break at tick=%d order=%d row=%d',
          [TicksSinceStart, FOrder, FRow])); }
        Break;
      end;

      Inc(TicksSinceStart);

      if FEnded and (FSamplesLeft <= 0) then
      begin
        {DebugLog(Format('FrameCount: FEnded break at tick=%d order=%d row=%d',
          [TicksSinceStart, FOrder, FRow]));  }
        Break;
      end;
    end;
  finally
    VisitedPositions.Free;
  end;
 { DebugLog(Format('FrameCount end: order=%d row=%d tick=%d FEnded=%s count=%d (%.2f s)',
    [FOrder, FRow, FTick, BoolToStr(FEnded, True), Count, Count / FSampleRate]));}
  Reset;
  Result := Count;
end;

end.
