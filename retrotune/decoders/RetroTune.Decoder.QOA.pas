unit RetroTune.Decoder.QOA;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder;

function OpenQOA(const Data: TBytes): ITuneDecoder;

implementation

uses
  Math, RetroTune.Binary;

const
  QOA_MAGIC = $716F6166; // 'qoaf'
  QOA_MAX_CHANNELS = 8;
  QOA_SLICE_LEN = 20;
  QOA_SLICES_PER_FRAME = 256;
  QOA_FRAME_LEN = (QOA_SLICES_PER_FRAME * QOA_SLICE_LEN); // 5120

  QOA_DequantTab: array[0..15, 0..7] of Integer = (
    (   1,    -1,    3,    -3,    5,    -5,     7,     -7),
    (   5,    -5,   18,   -18,   32,   -32,    49,    -49),
    (  16,   -16,   53,   -53,   95,   -95,   147,   -147),
    (  34,   -34,  113,  -113,  203,  -203,   315,   -315),
    (  63,   -63,  210,  -210,  378,  -378,   588,   -588),
    ( 104,  -104,  345,  -345,  621,  -621,   966,   -966),
    ( 158,  -158,  528,  -528,  950,  -950,  1477,  -1477),
    ( 228,  -228,  760,  -760, 1368, -1368,  2128,  -2128),
    ( 316,  -316, 1053, -1053, 1895, -1895,  2947,  -2947),
    ( 422,  -422, 1405, -1405, 2529, -2529,  3934,  -3934),
    ( 548,  -548, 1828, -1828, 3290, -3290,  5117,  -5117),
    ( 696,  -696, 2320, -2320, 4176, -4176,  6496,  -6496),
    ( 868,  -868, 2893, -2893, 5207, -5207,  8099,  -8099),
    (1064, -1064, 3548, -3548, 6386, -6386,  9933,  -9933),
    (1286, -1286, 4288, -4288, 7718, -7718, 12005, -12005),
    (1536, -1536, 5120, -5120, 9216, -9216, 14336, -14336)
  );

type
  TQOALMS = record
    History: array[0..3] of SmallInt;
    Weights: array[0..3] of SmallInt;
  end;

  TQOADesc = record
    Channels: Integer;
    SampleRate: Integer;
    TotalSamples: Integer;
    LMS: array[0..QOA_MAX_CHANNELS - 1] of TQOALMS;
  end;

  TQOADecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FData: TBytes;
    FOffset: Integer;
    FQOA: TQOADesc;

    FDecodedSamples: TArray<SmallInt>;
    FDecodedCount: Integer;
    FSamplePosition: Integer;
    FCurrentFrame: Integer;

    function ReadBE16(var Offset: Integer): Word;
    function ReadBE32(var Offset: Integer): Cardinal;
    function ReadBE64(var Offset: Integer): UInt64;
    function DecodeFrame: Boolean;
    procedure Rewind;
  public
    constructor Create(const Data: TBytes);
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function OpenQOA(const Data: TBytes): ITuneDecoder;
begin
  Result := TQOADecoder.Create(Data);
end;

function TQOADecoder.ReadBE16(var Offset: Integer): Word;
begin
  Result := (Word(FData[Offset]) shl 8) or FData[Offset + 1];
  Inc(Offset, 2);
end;

function TQOADecoder.ReadBE32(var Offset: Integer): Cardinal;
begin
  Result := (Cardinal(FData[Offset]) shl 24) or (Cardinal(FData[Offset + 1]) shl 16) or
            (Cardinal(FData[Offset + 2]) shl 8) or Cardinal(FData[Offset + 3]);
  Inc(Offset, 4);
end;

function TQOADecoder.ReadBE64(var Offset: Integer): UInt64;
begin
  Result := (UInt64(FData[Offset]) shl 56) or (UInt64(FData[Offset + 1]) shl 48) or
            (UInt64(FData[Offset + 2]) shl 40) or (UInt64(FData[Offset + 3]) shl 32) or
            (UInt64(FData[Offset + 4]) shl 24) or (UInt64(FData[Offset + 5]) shl 16) or
            (UInt64(FData[Offset + 6]) shl 8) or UInt64(FData[Offset + 7]);
  Inc(Offset, 8);
end;

function ClampS16(Value: Integer): SmallInt;
begin
  if Value < -32768 then Result := -32768
  else if Value > 32767 then Result := 32767
  else Result := Value;
end;

procedure InitLMS(var LMS: TQOALMS);
var i: Integer;
begin
  LMS.Weights[0] := 0;
  LMS.Weights[1] := 0;
  LMS.Weights[2] := -8192; // -(1 shl 13)
  LMS.Weights[3] := 16384; // (1 shl 14)
  for i := 0 to 3 do
    LMS.History[i] := 0;
end;

function LMS_Predict(var LMS: TQOALMS): Integer;
var i: Integer;
    Pred: Int64;
begin
  Pred := 0;
  for i := 0 to 3 do
    Pred := Pred + Int64(LMS.Weights[i]) * Int64(LMS.History[i]);
  Result := Integer(Pred shr 13);
end;

procedure LMS_Update(var LMS: TQOALMS; Sample, Residual: Integer);
var i, Delta: Integer;
begin
  Delta := Residual shr 4;
  for i := 0 to 3 do
  begin
    if LMS.History[i] < 0 then
      LMS.Weights[i] := LMS.Weights[i] - Delta
    else
      LMS.Weights[i] := LMS.Weights[i] + Delta;
  end;
  for i := 0 to 2 do
    LMS.History[i] := LMS.History[i + 1];
  LMS.History[3] := Sample;
end;

constructor TQOADecoder.Create(const Data: TBytes);
var
  Offset: Integer;
  Magic: Cardinal;
  FrameHeader: UInt64;
  i: Integer;
begin
  inherited Create;
  FData := Data;
  if Length(FData) < 16 then
    raise EArgumentException.Create('QOA file too small');

  Offset := 0;
  Magic := ReadBE32(Offset);
  if Magic <> QOA_MAGIC then
    raise EArgumentException.Create('Invalid QOA magic number');

  FQOA.TotalSamples := ReadBE32(Offset);

  FrameHeader := ReadBE64(Offset);
  FQOA.Channels := Integer((FrameHeader shr 56) and $FF);
  FQOA.SampleRate := Integer((FrameHeader shr 32) and $FFFFFF);

  if (FQOA.Channels = 0) or (FQOA.Channels > QOA_MAX_CHANNELS) or (FQOA.SampleRate = 0) then
    raise EArgumentException.Create('Invalid QOA header parameters');

  for i := 0 to FQOA.Channels - 1 do
    InitLMS(FQOA.LMS[i]);

  FInfo.FormatName := 'QOA';
  FInfo.SampleRate := FQOA.SampleRate;
  FInfo.Channels := FQOA.Channels;
  FInfo.TrackCount := 1;
  FInfo.DefaultTrack := 0;

  if FQOA.TotalSamples > 0 then
    FInfo.TrackDurations := [FQOA.TotalSamples / FQOA.SampleRate]
  else
    FInfo.TrackDurations := [0.0];

  SetLength(FDecodedSamples, QOA_FRAME_LEN * FQOA.Channels);

  FOffset := 8;
  SelectTrack(0);
end;

function TQOADecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TQOADecoder.Rewind;
var i: Integer;
begin
  FOffset := 8;
  FCurrentFrame := 0;
  FSamplePosition := 0;
  FDecodedCount := 0;
  for i := 0 to FQOA.Channels - 1 do
    InitLMS(FQOA.LMS[i]);
end;

procedure TQOADecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('QOA track index');
  Rewind;
  DecodeFrame;
end;

function TQOADecoder.DecodeFrame: Boolean;
var
  Offset: Integer;
  FrameChannels, FrameSampleRate, FrameSamples, FrameSize: Integer;
  HeaderSize, DataSize, MaxSlices, NumSlices, c, i, si, SliceStart, SliceEnd: Integer;
  FrameHeader, HistoryVal, WeightsVal, SliceVal: UInt64;
  ScaleFactor, Quantized, Dequantized, Predicted, Reconstructed: Integer;
begin
  Result := False;
  if FOffset >= Length(FData) - 8 then
    Exit;

  Offset := FOffset;
  FrameHeader := ReadBE64(Offset);

  FrameChannels := Integer((FrameHeader shr 56) and $FF);
  FrameSampleRate := Integer((FrameHeader shr 32) and $FFFFFF);
  FrameSamples := Integer((FrameHeader shr 16) and $FFFF);
  FrameSize := Integer(FrameHeader and $FFFF);

  if (FrameSize < 8) or (FOffset + FrameSize > Length(FData)) then
    Exit;

  HeaderSize := 8 + 16 * FrameChannels;
  DataSize := FrameSize - HeaderSize;
  MaxSlices := DataSize div 8;
  NumSlices := (FrameSamples + QOA_SLICE_LEN - 1) div QOA_SLICE_LEN;

  if (NumSlices > QOA_SLICES_PER_FRAME) or (NumSlices * FrameChannels > MaxSlices) then
    Exit;

  for c := 0 to FrameChannels - 1 do
  begin
    HistoryVal := ReadBE64(Offset);
    WeightsVal := ReadBE64(Offset);
    for i := 0 to 3 do
    begin
      FQOA.LMS[c].History[i] := SmallInt(HistoryVal shr 48);
      HistoryVal := HistoryVal shl 16;
      FQOA.LMS[c].Weights[i] := SmallInt(WeightsVal shr 48);
      WeightsVal := WeightsVal shl 16;
    end;
  end;

  FDecodedCount := 0;
  for i := 0 to NumSlices - 1 do
  begin
    for c := 0 to FrameChannels - 1 do
    begin
      SliceVal := ReadBE64(Offset);
      ScaleFactor := (SliceVal shr 60) and $F;
      SliceVal := SliceVal shl 4;

      SliceStart := (i * QOA_SLICE_LEN) * FrameChannels + c;
      SliceEnd := Min((i + 1) * QOA_SLICE_LEN, FrameSamples) * FrameChannels + c;

      si := SliceStart;
      while si < SliceEnd do
      begin
        Predicted := LMS_Predict(FQOA.LMS[c]);
        Quantized := (SliceVal shr 61) and 7;
        Dequantized := QOA_DequantTab[ScaleFactor][Quantized];
        Reconstructed := ClampS16(Predicted + Dequantized);

        FDecodedSamples[si] := Reconstructed;
        SliceVal := SliceVal shl 3;
        LMS_Update(FQOA.LMS[c], Reconstructed, Dequantized);

        Inc(si, FrameChannels);
      end;
    end;
  end;

  FDecodedCount := FrameSamples;
  FSamplePosition := 0;
  Inc(FCurrentFrame);
  FOffset := FOffset + FrameSize;
  Result := True;
end;

function TQOADecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  Produced, Count, SrcIdx, DstIdx: Integer;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  Produced := 0;

  while Produced < Frames do
  begin
    if FSamplePosition >= FDecodedCount then
    begin
      if not DecodeFrame() then
      begin
        Rewind;
        if not DecodeFrame() then
          Break;
      end;
    end;

    Count := Min(Frames - Produced, FDecodedCount - FSamplePosition);
    if Count <= 0 then Continue;

    SrcIdx := FSamplePosition * FInfo.Channels;
    DstIdx := Produced * FInfo.Channels;

    Move(FDecodedSamples[SrcIdx], Samples[DstIdx], Count * FInfo.Channels * SizeOf(SmallInt));

    Inc(FSamplePosition, Count);
    Inc(Produced, Count);
  end;

  Result := Produced;
end;

function TQOADecoder.SeekTo(Seconds: Double): Double;
var
  TargetSamples, TargetFrame: Integer;
begin
  ValidateSeekSeconds(Seconds);

  if FQOA.SampleRate = 0 then
  begin
    Result := 0;
    Exit;
  end;

  TargetSamples := Round(Seconds * FQOA.SampleRate);
  if FQOA.TotalSamples > 0 then
    TargetSamples := TargetSamples mod FQOA.TotalSamples;
  if TargetSamples < 0 then
    TargetSamples := 0;

  TargetFrame := TargetSamples div QOA_FRAME_LEN;

  Rewind();

  while FCurrentFrame <= TargetFrame do
  begin
    if not DecodeFrame() then
      Break;
  end;

  FSamplePosition := TargetSamples mod QOA_FRAME_LEN;

  if FSamplePosition >= FDecodedCount then
    FSamplePosition := FDecodedCount - 1;
  if FSamplePosition < 0 then
    FSamplePosition := 0;

  Result := (Int64(FCurrentFrame - 1) * QOA_FRAME_LEN + FSamplePosition) / FQOA.SampleRate;
  if Result < 0 then Result := 0;
end;

initialization
  TTuneDecoders.RegisterFormat('.qoa', 'Quite OK Audio', OpenQOA);

end.
