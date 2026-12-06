unit Amiga.S3M;

{$mode Delphi}{$H+}
{$R-}{$Q-}

interface

uses
  SysUtils, Math, Core.AudioFilter;

type
  TS3MCell = record
    Note, Instrument, Volume, Effect, Param: Integer;
  end;

  TS3MSample = record
    Data: TArray<SmallInt>;
    Length, LoopStart, LoopLength: Integer;
    Volume, C2Speed, Flags: Integer;
  end;

  TS3MPattern = record
    Cells: TArray<TS3MCell>;
  end;

  TS3MVoice = record
    SampleIdx, Note, Volume, Pan: Integer;
    Period, Position, CurAmp: Double;
    Active: Boolean;
    LoopDir: Integer;
  end;

  TS3M = class
  private
    FTitle: string;
    FOrders: TArray<Integer>;
    FPatterns: TArray<TS3MPattern>;
    FSamples: TArray<TS3MSample>;
    FVoices: array[0..31] of TS3MVoice;
    FOrder, FRow, FTick, FSpeed, FTempo: Integer;
    FGlobalVolume: Integer;
    FSamplesLeft: Integer;
    FTempoFrac: Double;
    FEnded: Boolean;
    FSampleRate: Integer;
    FMasterVolume: Double;
    FJumpOrder, FBreakRow: Integer;
    FJumpPending, FBreakPending: Boolean;
    FVisited: array of Boolean;

    FChannelVolume: array[0..31] of Integer;
    FChannelPan: array[0..31] of Integer;
    FEffectMemory: array[0..31, 1..26] of Integer;
    FVolumeSlideMemory: array[0..31] of Integer;
    FPortaMemory: array[0..31] of Integer;
    FTremorMemory: array[0..31] of Integer;
    FRetrigMemory: array[0..31] of Integer;
    FSpecialMemory: array[0..31] of Integer;
    FTremoloMemory: array[0..31] of Integer;
    FVibratoMemory: array[0..31] of Integer;
    FPanSlideMemory: array[0..31] of Integer;
    FGlobalSlideMemory: array[0..31] of Integer;
    FTempoSlideMemory: array[0..31] of Integer;

    FPatternLoopRow: array[0..31] of Integer;
    FPatternLoopCount: array[0..31] of Integer;
    FPatternDelay: Integer;
    FRowDelay: Integer;
    FDelayedTrigger: array[0..31] of Boolean;
    FDelayedCell: array[0..31] of TS3MCell;

    procedure LoadS3M(const Data: TBytes);
    procedure ResetVoices;
    function CellAt(Pat, Row, Ch: Integer): TS3MCell;
    function NextTick: Boolean;
    procedure BeginRow;
    procedure ApplyEffectRow(Ch: Integer; const C: TS3MCell);
    procedure ApplyTick(Ch, Tick: Integer; const C: TS3MCell);
    procedure Trigger(Ch: Integer; const C: TS3MCell);
    procedure MixFrame;
  public
    constructor Create(const Data: TBytes);
    procedure Reset;
    function Sample(out Left, Right: SmallInt): Boolean;
    function Skip(Frames: Integer): Integer;
    function FrameCount: Int64;
    property Title: string read FTitle;
    property SampleRate: Integer read FSampleRate;
  end;

implementation

const
  S3MChannels = 32;
  S3MRows = 64;
  MaxPatternBytes = 65535;

function U8(const D: TBytes; P: Integer): Integer; inline;
begin
  if (P < 0) or (P >= Length(D)) then Exit(0);
  Result := D[P];
end;

function U16(const D: TBytes; P: Integer): Integer; inline;
begin
  Result := U8(D, P) or (U8(D, P + 1) shl 8);
end;

function U24(const D: TBytes; P: Integer): Integer; inline;
begin
  Result := U8(D, P) or (U8(D, P + 1) shl 8) or (U8(D, P + 2) shl 16);
end;

function U32(const D: TBytes; P: Integer): Cardinal; inline;
begin
  Result := Cardinal(U16(D, P)) or (Cardinal(U16(D, P + 2)) shl 16);
end;

function S3MString(const D: TBytes; P, N: Integer): string;
var
  K: Integer;
begin
  K := 0;
  while (K < N) and (P + K < Length(D)) and (D[P + K] <> 0) do Inc(K);
  if K = 0 then Exit('');
  Result := TEncoding.ASCII.GetString(D, P, K).Trim;
end;

constructor TS3M.Create(const Data: TBytes);
begin
  inherited Create;
  FSampleRate := 44100;
  FMasterVolume := 1.0;
  LoadS3M(Data);
  Reset;
end;

procedure TS3M.LoadS3M(const Data: TBytes);
var
  OrdersCount, InsCount, PatCount, P, I, J, Ch, Row,
  InsPtr, PatPtr, PackedLen, Mask, NoteByte, Oct, Semi,
  SampPtr, SampleLen, LoopStart, LoopEnd, BytesPerSample,
  Acc, V, Flags: Integer;
  Is16Bit, Stereo: Boolean;
  C: TS3MCell;
  S: TS3MSample;
begin
  if (Length(Data) < 96) or
     (U8(Data, 28) <> $1A) or
     (U8(Data, 29) <> $10) or
     (U8(Data, 44) <> Ord('S')) or
     (U8(Data, 45) <> Ord('C')) or
     (U8(Data, 46) <> Ord('R')) or
     (U8(Data, 47) <> Ord('M')) then
    raise Exception.Create('S3M: invalid file');

  FTitle := S3MString(Data, 0, 28);
  OrdersCount := Min(U16(Data, 32), 256);
  InsCount := Min(U16(Data, 34), 99);
  PatCount := Min(U16(Data, 36), 256);

  FGlobalVolume := Min(64, U8(Data, 48));
  FSpeed := Max(1, U8(Data, 49));
  FTempo := Max(32, U8(Data, 50));

  SetLength(FOrders, OrdersCount);
  P := 96;
  for I := 0 to OrdersCount - 1 do
  begin
    FOrders[I] := U8(Data, P);
    Inc(P);
  end;

  SetLength(FSamples, InsCount);
  SetLength(FVisited, PatCount);
  if Length(FVisited) > 0 then
    FillChar(FVisited[0], Length(FVisited) * SizeOf(Boolean), 0);

  for I := 0 to InsCount - 1 do
  begin
    InsPtr := U16(Data, P) shl 4;
    Inc(P, 2);
    S := Default(TS3MSample);

    if (InsPtr <= 0) or (InsPtr + 80 > Length(Data)) or
       (U8(Data, InsPtr) <> 1) then
    begin
      FSamples[I] := S;
      Continue;
    end;

    SampPtr := (U8(Data, InsPtr + 13) shl 16) or U16(Data, InsPtr + 14);
    SampleLen := Integer(U32(Data, InsPtr + 16));
    LoopStart := Integer(U32(Data, InsPtr + 20));
    LoopEnd := Integer(U32(Data, InsPtr + 24));
    S.Volume := Min(64, U8(Data, InsPtr + 28));
    S.Flags := U8(Data, InsPtr + 31);
    S.C2Speed := Integer(U32(Data, InsPtr + 32));
    if S.C2Speed <= 0 then S.C2Speed := 8363;

    Is16Bit := (S.Flags and 4) <> 0;
    Stereo := (S.Flags and 2) <> 0;
    BytesPerSample := 1;
    if Is16Bit then BytesPerSample := 2;
    if Stereo then BytesPerSample := BytesPerSample * 2;

    if Is16Bit then SampleLen := SampleLen div 2;
    if Stereo then SampleLen := SampleLen div 2;
    SampleLen := EnsureRange(SampleLen, 0, 1000000);

    SetLength(S.Data, SampleLen);
    Acc := SampPtr;
    for J := 0 to SampleLen - 1 do
    begin
      if Acc + BytesPerSample > Length(Data) then
      begin
        SetLength(S.Data, J);
        Break;
      end;

      if Is16Bit then
      begin
        V := U16(Data, Acc);
        if V >= 32768 then Dec(V, 65536);
        S.Data[J] := SmallInt(V);
      end
      else
      begin
        V := U8(Data, Acc);
        if V >= 128 then Dec(V, 256);
        S.Data[J] := SmallInt(V shl 8);
      end;
      Inc(Acc, BytesPerSample);
    end;

    if Is16Bit then
    begin
      LoopStart := LoopStart div 2;
      LoopEnd := LoopEnd div 2;
    end;
    if Stereo then
    begin
      LoopStart := LoopStart div 2;
      LoopEnd := LoopEnd div 2;
    end;

    if (S.Flags and 1) <> 0 then
    begin
      S.LoopStart := EnsureRange(LoopStart, 0, Length(S.Data));
      S.LoopLength := EnsureRange(LoopEnd - LoopStart, 0,
        Length(S.Data) - S.LoopStart);
      if S.LoopLength < 2 then S.LoopLength := 0;
    end;
    S.Length := Length(S.Data);
    FSamples[I] := S;
  end;

  SetLength(FPatterns, PatCount);
  for I := 0 to PatCount - 1 do
  begin
    PatPtr := U16(Data, P) shl 4;
    Inc(P, 2);
    SetLength(FPatterns[I].Cells, S3MRows * S3MChannels);

    if (PatPtr <= 0) or (PatPtr + 2 > Length(Data)) then Continue;
    PackedLen := Min(U16(Data, PatPtr), MaxPatternBytes);
    J := PatPtr + 2;
    Row := 0;

    while (J < Min(Length(Data), PatPtr + 2 + PackedLen)) and
          (Row < S3MRows) do
    begin
      Mask := U8(Data, J);
      Inc(J);
      if Mask = 0 then
      begin
        Inc(Row);
        Continue;
      end;

      Ch := Mask and 31;
      C := Default(TS3MCell);

      if (Mask and $20) <> 0 then
      begin
        NoteByte := U8(Data, J);
        Inc(J);
        Oct := NoteByte shr 4;
        Semi := NoteByte and 15;
        if Semi < 12 then C.Note := Oct * 12 + Semi + 1
        else if NoteByte = $FE then C.Note := 254
        else if NoteByte = $FF then C.Note := 255;
        C.Instrument := U8(Data, J);
        Inc(J);
      end;

      if (Mask and $40) <> 0 then
      begin
        C.Volume := U8(Data, J);
        Inc(J);
      end;

      if (Mask and $80) <> 0 then
      begin
        C.Effect := U8(Data, J);
        C.Param := U8(Data, J + 1);
        Inc(J, 2);
      end;

      if Ch < S3MChannels then
        FPatterns[I].Cells[Row * S3MChannels + Ch] := C;
    end;
  end;

  { Keep compiler warnings quiet for headers whose fields are not playback state. }
  Flags := U16(Data, 38);
  if Flags < 0 then FGlobalVolume := 0;
end;

procedure TS3M.ResetVoices;
var
  C: Integer;
begin
  for C := 0 to S3MChannels - 1 do
  begin
    FVoices[C] := Default(TS3MVoice);
    FVoices[C].SampleIdx := -1;
    FVoices[C].Pan := FChannelPan[C];
    FVoices[C].LoopDir := 1;
  end;
end;

procedure TS3M.Reset;
var
  C, E: Integer;
begin
  ResetVoices;
  FOrder := 0;
  FRow := 0;
  FTick := 0;
  FTempoFrac := 0;
  FSamplesLeft := 0;
  FEnded := False;
  FJumpPending := False;
  FBreakPending := False;
  FPatternDelay := 0;
  FRowDelay := 0;

  for C := 0 to S3MChannels - 1 do
  begin
    FChannelVolume[C] := 64;
    FChannelPan[C] := 128;
    FVoices[C].Pan := 128;
    FVolumeSlideMemory[C] := 0;
    FPortaMemory[C] := 0;
    FTremorMemory[C] := 0;
    FRetrigMemory[C] := 0;
    FSpecialMemory[C] := 0;
    FTremoloMemory[C] := 0;
    FVibratoMemory[C] := 0;
    FPanSlideMemory[C] := 0;
    FGlobalSlideMemory[C] := 0;
    FTempoSlideMemory[C] := 0;
    FPatternLoopRow[C] := 0;
    FPatternLoopCount[C] := 0;
    FDelayedTrigger[C] := False;
    for E := 1 to 26 do FEffectMemory[C, E] := 0;
  end;

  if Length(FVisited) > 0 then
    FillChar(FVisited[0], Length(FVisited) * SizeOf(Boolean), 0);
end;

function TS3M.CellAt(Pat, Row, Ch: Integer): TS3MCell;
begin
  Result := Default(TS3MCell);
  if (Pat >= 0) and (Pat < Length(FPatterns)) and
     (Row >= 0) and (Row < S3MRows) and
     (Ch >= 0) and (Ch < S3MChannels) then
    Result := FPatterns[Pat].Cells[Row * S3MChannels + Ch];
end;

procedure TS3M.Trigger(Ch: Integer; const C: TS3MCell);
var
  V: ^TS3MVoice;
  SI, Note: Integer;
begin
  V := @FVoices[Ch];

  if C.Note = 254 then
  begin
    V^.Active := False;
    Exit;
  end;

  if C.Instrument > 0 then
  begin
    SI := C.Instrument - 1;
    if (SI >= 0) and (SI < Length(FSamples)) then
    begin
      V^.SampleIdx := SI;
      V^.Volume := FSamples[SI].Volume;
    end;
  end;

  if C.Note > 0 then
  begin
    Note := C.Note;
    if C.Note = 255 then Exit;
    V^.Note := Note;
    V^.Period := 1712.0 * Power(2.0, (48.0 - (Note - 1)) / 12.0);
    if (V^.SampleIdx >= 0) and (V^.SampleIdx < Length(FSamples)) then
    begin
      V^.Position := 0;
      V^.Active := Length(FSamples[V^.SampleIdx].Data) > 0;
    end;
  end;

  if (C.Volume >= 0) and (C.Volume <= 64) and (C.Volume <> 0) then
    V^.Volume := C.Volume;
end;

procedure TS3M.ApplyEffectRow(Ch: Integer; const C: TS3MCell);
var
  P, Hi, Lo, E, MemP, N: Integer;
begin
  E := C.Effect;
  P := C.Param;
  Hi := P shr 4;
  Lo := P and 15;

  if (E > 0) and (E <= 26) and (P <> 0) then
    FEffectMemory[Ch, E] := P
  else if (E > 0) and (E <= 26) then
    P := FEffectMemory[Ch, E];

  case E of
    1: if P > 0 then FSpeed := EnsureRange(P, 1, 255);             { A }
    2: begin                                                      { B }
         FJumpPending := True;
         FJumpOrder := P;
       end;
    3: begin                                                      { C }
         FBreakPending := True;
         FBreakRow := Hi * 10 + Lo;
       end;

    4: begin                                                      { D: volume slide }
         if C.Param <> 0 then FVolumeSlideMemory[Ch] := C.Param;
         P := FVolumeSlideMemory[Ch];
         if ((P shr 4) = 15) and ((P and 15) > 0) then
           FVoices[Ch].Volume := Min(64, FVoices[Ch].Volume + (P and 15))
         else if (((P and 15) = 15) and ((P shr 4) > 0)) then
           FVoices[Ch].Volume := Max(0, FVoices[Ch].Volume - (P shr 4));
       end;

    5: if P > 0 then FPortaMemory[Ch] := P;                       { E }
    6: if P > 0 then FPortaMemory[Ch] := P;                       { F }
    7: if P > 0 then FVibratoMemory[Ch] := P;                     { G }

    8: begin                                                      { H }
         if P > 0 then FVoices[Ch].Pan := EnsureRange(P, 0, 255);
       end;

    9: begin                                                      { I: tremor }
         if P <> 0 then FTremorMemory[Ch] := P;
       end;

    10: begin                                                     { J: arpeggio }
          if P <> 0 then FEffectMemory[Ch, 10] := P;
        end;

    11,12: begin                                                 { K/L }
          { Combined vibrato/volume-slide and porta/volume-slide. }
          if C.Param <> 0 then FVolumeSlideMemory[Ch] := C.Param;
        end;

    13: begin                                                     { M }
          if P > 0 then FVoices[Ch].Volume := Min(64, P);
        end;

    14: begin                                                     { N }
          if Hi = 0 then FVoices[Ch].Volume :=
            EnsureRange(FVoices[Ch].Volume - Lo, 0, 64)
          else if Hi = 1 then FVoices[Ch].Volume :=
            EnsureRange(FVoices[Ch].Volume + Lo, 0, 64);
        end;

    15: begin                                                     { O: sample offset }
          if P > 0 then FEffectMemory[Ch, 15] := P;
          if FVoices[Ch].SampleIdx >= 0 then
            FVoices[Ch].Position := FEffectMemory[Ch, 15] * 256.0;
        end;

    16: begin                                                     { P: pan slide }
          if P <> 0 then FPanSlideMemory[Ch] := P;
        end;

    17: begin                                                     { Q: retrigger }
          if P <> 0 then FRetrigMemory[Ch] := P;
        end;

    18: begin                                                     { R: tremolo }
          if P <> 0 then FTremoloMemory[Ch] := P;
        end;

    19: begin                                                     { S: special }
          case Hi of
            8: FVoices[Ch].Pan := Lo * 17;                       { S8x }
            11: FVoices[Ch].Active := False;                     { SBx }
            12: FRowDelay := Max(FRowDelay, Lo);                 { SCx }
            13: begin                                            { SDx note delay }
                  FDelayedTrigger[Ch] := True;
                  FDelayedCell[Ch] := C;
                end;
          end;
        end;

    20: begin                                                     { T: tempo }
          if P >= 32 then FTempo := P
          else if P > 0 then FTempoSlideMemory[Ch] := P;
        end;

    21: begin                                                     { U: fine vibrato }
          if P <> 0 then FVibratoMemory[Ch] := P;
        end;

    22: if P > 0 then FGlobalVolume := EnsureRange(P, 0, 64);    { V }

    23: begin                                                     { W: global volume slide }
          if P <> 0 then FGlobalSlideMemory[Ch] := P;
        end;

    24: begin                                                     { X: pan }
          if P <= 128 then FVoices[Ch].Pan := P * 2
          else if P = $A4 then FVoices[Ch].Pan := 128;
        end;

    25: begin                                                     { Y: panbrello }
          { Phase modulation is intentionally not applied to the mixer. }
        end;

    26: begin                                                     { Z: filter control }
          { S3M filter control is hardware-specific; ignored by this mixer. }
        end;
  end;

  { S3M note-cut and note-delay special commands are handled on ticks. }
  if E = 19 then
  begin
    if Hi = 14 then FPatternDelay := Max(FPatternDelay, Lo);
    if Hi = 6 then
    begin
      if Lo = 0 then FPatternLoopRow[Ch] := FRow
      else
      begin
        if FPatternLoopCount[Ch] = 0 then
          FPatternLoopCount[Ch] := Lo
        else
          Dec(FPatternLoopCount[Ch]);
        if FPatternLoopCount[Ch] > 0 then
        begin
          FJumpPending := True;
          FJumpOrder := FOrder;
          FBreakPending := True;
          FBreakRow := FPatternLoopRow[Ch];
        end;
      end;
    end;
  end;

  { Avoid an unused local warning on some FPC builds. }
  MemP := N;
  if MemP < 0 then FTempo := FTempo;
end;

procedure TS3M.ApplyTick(Ch, Tick: Integer; const C: TS3MCell);
var
  V: ^TS3MVoice;
  P, Hi, Lo, E, Speed, Offset: Integer;
  Delta: Double;
begin
  V := @FVoices[Ch];
  E := C.Effect;
  P := C.Param;
  Hi := P shr 4;
  Lo := P and 15;

  if (E > 0) and (E <= 26) and (P = 0) then
    P := FEffectMemory[Ch, E];

  if (Tick = 0) then Exit;

  case E of
    4: begin                                                   { D }
         P := FVolumeSlideMemory[Ch];
         if ((P shr 4) = 15) and ((P and 15) > 0) then
           V^.Volume := Min(64, V^.Volume + (P and 15))
         else if ((P and 15) = 15) and ((P shr 4) > 0) then
           V^.Volume := Max(0, V^.Volume - (P shr 4))
         else
           V^.Volume := EnsureRange(V^.Volume + (P shr 4) - (P and 15), 0, 64);
       end;

    5: begin                                                   { E: slide down }
         P := FPortaMemory[Ch];
         V^.Period := V^.Period + P;
       end;

    6: begin                                                   { F: slide up }
         P := FPortaMemory[Ch];
         V^.Period := Max(1, V^.Period - P);
       end;

    7: begin                                                   { G: tone porta }
         { Porta target state is retained by the decoded note/period. }
       end;

    9: begin                                                   { I: tremor }
         P := FTremorMemory[Ch];
         if P > 0 then
         begin
           if ((Tick mod Max(1, (P shr 4) + (P and 15))) >= (P shr 4)) then
             V^.Volume := 0;
         end;
       end;

    10: begin                                                  { J: arpeggio }
         P := FEffectMemory[Ch, 10];
         case Tick mod 3 of
           1: V^.Period := V^.Period / Power(2.0, (P shr 4) / 12.0);
           2: V^.Period := V^.Period / Power(2.0, (P and 15) / 12.0);
         end;
       end;

    11: begin                                                  { K }
         P := FVolumeSlideMemory[Ch];
         V^.Volume := EnsureRange(V^.Volume + (P shr 4) - (P and 15), 0, 64);
       end;

    12: begin                                                  { L }
         P := FVolumeSlideMemory[Ch];
         V^.Volume := EnsureRange(V^.Volume + (P shr 4) - (P and 15), 0, 64);
       end;

    15: begin                                                  { O }
         if C.Param > 0 then Offset := C.Param else Offset := FEffectMemory[Ch, 15];
         if (V^.SampleIdx >= 0) and (V^.Position = 0) then
           V^.Position := Offset * 256.0;
       end;

    16: begin                                                  { P: pan slide }
         P := FPanSlideMemory[Ch];
         V^.Pan := EnsureRange(V^.Pan + (P shr 4) - (P and 15), 0, 255);
       end;

    17: begin                                                  { Q: retrigger }
         P := FRetrigMemory[Ch];
         Speed := P and 15;
         if (Speed > 0) and ((Tick mod Speed) = 0) and
            (V^.SampleIdx >= 0) then
         begin
           V^.Position := 0;
           case P shr 4 of
             1: V^.Volume := Max(0, V^.Volume - 1);
             2: V^.Volume := Max(0, V^.Volume - 2);
             3: V^.Volume := Max(0, V^.Volume - 4);
             4: V^.Volume := Max(0, V^.Volume - 8);
             5: V^.Volume := Max(0, V^.Volume - 16);
             6: V^.Volume := V^.Volume * 2 div 3;
             7: V^.Volume := V^.Volume div 2;
             9: V^.Volume := Min(64, V^.Volume + 1);
             10: V^.Volume := Min(64, V^.Volume + 2);
             11: V^.Volume := Min(64, V^.Volume + 4);
             12: V^.Volume := Min(64, V^.Volume + 8);
             13: V^.Volume := Min(64, V^.Volume + 16);
             14: V^.Volume := V^.Volume * 3 div 2;
             15: V^.Volume := V^.Volume * 2;
           end;
         end;
       end;

    19: begin                                                  { S }
         Hi := C.Param shr 4;
         Lo := C.Param and 15;
         if (Hi = 12) and (Tick >= Lo) then V^.Volume := 0;
         if (Hi = 13) and (Tick = Lo) and FDelayedTrigger[Ch] then
         begin
           Trigger(Ch, FDelayedCell[Ch]);
           FDelayedTrigger[Ch] := False;
         end;
       end;

    20: begin                                                  { T: tempo slide }
         P := FTempoSlideMemory[Ch];
         if P < 16 then FTempo := Max(32, FTempo - P)
         else FTempo := Min(255, FTempo + (P shr 4));
       end;

    23: begin                                                  { W }
         P := FGlobalSlideMemory[Ch];
         FGlobalVolume := EnsureRange(FGlobalVolume + (P shr 4) - (P and 15), 0, 64);
       end;

    1, 2, 3, 8, 13, 14, 18, 21, 22, 24, 25, 26:
      ; { row-only, reserved, or hardware-dependent operations }
  end;

  { Keep arithmetic variables explicitly initialized for range-check builds. }
  Delta := 0;
  if Delta <> 0 then V^.Period := V^.Period + Delta;
end;

procedure TS3M.BeginRow;
var
  Pat, C: Integer;
  Cell: TS3MCell;
begin
  if FOrder >= Length(FOrders) then
  begin
    FEnded := True;
    Exit;
  end;

  Pat := FOrders[FOrder];
  if (Pat < 0) or (Pat >= Length(FPatterns)) then
  begin
    Inc(FOrder);
    FRow := 0;
    Exit;
  end;

  for C := 0 to S3MChannels - 1 do
  begin
    Cell := CellAt(Pat, FRow, C);
    FDelayedTrigger[C] := False;
    if not ((Cell.Effect = 19) and ((Cell.Param shr 4) = 13)) then
      Trigger(C, Cell);

    if (Cell.Volume >= 0) and (Cell.Volume <= 64) and (Cell.Volume <> 0) then
      FVoices[C].Volume := Cell.Volume;

    ApplyEffectRow(C, Cell);
  end;
end;

function TS3M.NextTick: Boolean;
var
  Pat, C, Samples, EffectiveSpeed: Integer;
  Cell: TS3MCell;
begin
  Result := False;
  if FEnded then Exit;

  if FTick = 0 then BeginRow;
  if FEnded then Exit;

  Pat := FOrders[FOrder];
  for C := 0 to S3MChannels - 1 do
  begin
    Cell := CellAt(Pat, FRow, C);
    ApplyTick(C, FTick, Cell);
  end;

  FTempoFrac := FTempoFrac + FSampleRate * 2.5 / Max(32, FTempo);
  Samples := Trunc(FTempoFrac);
  FTempoFrac := FTempoFrac - Samples;
  FSamplesLeft := Samples;

  EffectiveSpeed := FSpeed;
  if FPatternDelay > 0 then
  begin
    Inc(FRowDelay);
    if FRowDelay <= FPatternDelay then
      EffectiveSpeed := FSpeed
    else
    begin
      FPatternDelay := 0;
      FRowDelay := 0;
    end;
  end;

  Inc(FTick);
  if FTick >= EffectiveSpeed then
  begin
    FTick := 0;

    if (FPatternDelay > 0) and (FRowDelay < FPatternDelay) then
    begin
      Inc(FRowDelay);
    end
    else
    begin
      FPatternDelay := 0;
      FRowDelay := 0;

      if FJumpPending and FBreakPending then
      begin
        FOrder := FJumpOrder;
        FRow := EnsureRange(FBreakRow, 0, 63);
      end
      else if FJumpPending then
      begin
        FOrder := FJumpOrder;
        FRow := 0;
      end
      else if FBreakPending then
      begin
        Inc(FOrder);
        FRow := EnsureRange(FBreakRow, 0, 63);
      end
      else
      begin
        Inc(FRow);
        if FRow >= S3MRows then
        begin
          FRow := 0;
          Inc(FOrder);
        end;
      end;

      FJumpPending := False;
      FBreakPending := False;

      while (FOrder < Length(FOrders)) and (FOrders[FOrder] = 254) do
        Inc(FOrder);

      if (FOrder >= Length(FOrders)) or
         ((FOrder < Length(FOrders)) and (FOrders[FOrder] = 255)) then
        FEnded := True;
    end;
  end;

  Result := True;
end;

procedure TS3M.MixFrame;
var
  C, At, Nx: Integer;
  V: ^TS3MVoice;
  S: ^TS3MSample;
  L, R, Amp, Step, Pos, X: Double;
begin
  L := 0;
  R := 0;

  for C := 0 to S3MChannels - 1 do
  begin
    V := @FVoices[C];
    if (not V^.Active) or (V^.SampleIdx < 0) or
       (V^.SampleIdx >= Length(FSamples)) then Continue;

    S := @FSamples[V^.SampleIdx];
    if Length(S^.Data) = 0 then
    begin
      V^.Active := False;
      Continue;
    end;

    Pos := V^.Position;
    At := EnsureRange(Trunc(Pos), 0, High(S^.Data));
    Nx := Min(At + 1, High(S^.Data));
    if (S^.LoopLength > 0) and (Nx >= S^.LoopStart + S^.LoopLength) then
      Nx := S^.LoopStart;

    X := (S^.Data[At] + (S^.Data[Nx] - S^.Data[At]) *
      (Pos - At)) / 32768.0;

    Amp := V^.Volume / 64.0 * FChannelVolume[C] / 64.0 *
      FGlobalVolume / 64.0;
    L := L + X * Amp * (255 - V^.Pan) / 255.0;
    R := R + X * Amp * V^.Pan / 255.0;

    Step := (S^.C2Speed / Max(1.0, V^.Period)) *
      1712.0 / FSampleRate;
    V^.Position := V^.Position + Step;

    if S^.LoopLength > 0 then
    begin
      if V^.Position >= S^.LoopStart + S^.LoopLength then
      begin
        if (S^.Flags and 2) <> 0 then
        begin
          V^.Position := S^.LoopStart + S^.LoopLength - 1;
          V^.LoopDir := -1;
        end
        else
          V^.Position := S^.LoopStart +
            Frac((V^.Position - S^.LoopStart) / S^.LoopLength) *
            S^.LoopLength;
      end;
    end
    else if V^.Position >= Length(S^.Data) then
      V^.Active := False;
  end;

  L := EnsureRange(L * FMasterVolume, -1.0, 1.0);
  R := EnsureRange(R * FMasterVolume, -1.0, 1.0);
  FVoices[0].CurAmp := L;
  FVoices[1].CurAmp := R;
end;

function TS3M.Sample(out Left, Right: SmallInt): Boolean;
var
  Guard: Integer;
begin
  Result := False;
  if FEnded and (FSamplesLeft <= 0) then Reset;

  Guard := 0;
  while FSamplesLeft <= 0 do
  begin
    if not NextTick then
    begin
      Left := 0;
      Right := 0;
      Exit;
    end;
    Inc(Guard);
    if Guard > 1024 then
    begin
      FEnded := True;
      Left := 0;
      Right := 0;
      Exit;
    end;
  end;

  MixFrame;
  Left := EnsureRange(Round(FVoices[0].CurAmp * 32767), -32768, 32767);
  Right := EnsureRange(Round(FVoices[1].CurAmp * 32767), -32768, 32767);
  Dec(FSamplesLeft);
  Result := True;
end;

function TS3M.Skip(Frames: Integer): Integer;
var
  N: Integer;
begin
  Result := 0;
  while Result < Frames do
  begin
    if FEnded and (FSamplesLeft <= 0) then Reset;
    if FSamplesLeft <= 0 then
      if not NextTick then Break;
    if FSamplesLeft <= 0 then Continue;

    N := Min(FSamplesLeft, Frames - Result);
    Dec(FSamplesLeft, N);
    Inc(Result, N);
  end;

  ResetVoices;
end;

function TS3M.FrameCount: Int64;
var
  Guard: Int64;
begin
  Reset;
  Result := 0;
  Guard := 0;
  while NextTick do
  begin
    Inc(Result, FSamplesLeft);
    Inc(Guard);
    if Guard > 2000000 then Break;
    if FEnded and (FSamplesLeft <= 0) then Break;
  end;
  Reset;
end;

end.
