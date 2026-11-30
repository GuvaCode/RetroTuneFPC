unit RetroTune.Decoder.AHX;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, Math, RetroTune.Decoder, RetroTune.Binary, Amiga.AHX;

type

  { TAHXDecoder }

  TAHXDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TAHX;
    FInfo: TTuneInfo;
    FCurrentSubsong: Integer; //  для хранения текущего сабсонга при зацикливании
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TAHXDecoder.Create(const Data: TBytes);
var i: Integer;
begin
  inherited Create;
  FMachine := TAHX.Create(Data);
  FCurrentSubsong := 0;
  FInfo.FormatName := 'AHX';
  if FMachine.IsHVL then
    FInfo.FormatName := 'HVL';
  FInfo.TrackCount := FMachine.TrackCount;
  FInfo.Title := FMachine.Title;
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.Details := Format('%s / Amiga / %d synthesized voices', [FInfo.FormatName, FMachine.ChannelCount]);
  SetLength(FInfo.TrackDurations, FInfo.TrackCount);
  for  I := 0 to FInfo.TrackCount - 1 do
    FInfo.TrackDurations[I] := FMachine.FrameCount(I) / 44100;

  FMachine.Reset(FCurrentSubsong);
end;

destructor TAHXDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TAHXDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TAHXDecoder.SelectTrack(Index: Integer);
begin
  if (Index < 0) or (Index >= FInfo.TrackCount) then
    raise EArgumentOutOfRangeException.Create('AHX track');
  FCurrentSubsong := Index;
  FMachine.Reset(FCurrentSubsong);
end;

function TAHXDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while Result < Frames do
  begin
    if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
    begin

      // Вместо прерывания (Break), мы просто перезапускаем машину.
      // Плеер (RetroTune.Player) сам решит, нужно ли останавливать
      // воспроизведение, основываясь на свойстве TrackLoop.
      FMachine.Reset(FCurrentSubsong);
    end;
    Inc(Result);
  end;
end;

// CHANGED: fast-ish silent seek. TAHX only exposes Sample(), so we cannot
// skip synthesis, but we avoid the extra buffer, the interleaved-write
// pattern, and per-sample validation that DefaultSeekTo/Render impose.
// We also check for termination only every SeekChunk samples.
function TAHXDecoder.SeekTo(Seconds: Double): Double;
const
  SeekChunk = 65536; // skip in large chunks; Skip itself is bounded by Frames
var
  Target, Done: Int64;
  Step, N: Int64;
begin
  ValidateSeekSeconds(Seconds);

  // Full reset: TAHX.Sample/Skip advance internal Amiga state, so we must
  // start from the beginning to reach the target deterministically.
  FMachine.Reset(FCurrentSubsong);

  Target := Round(Seconds * 44100);
  Done := 0;
  while Done < Target do
  begin
    Step := Min(Target - Done, SeekChunk);
    N := FMachine.Skip(Integer(Step));
    if N <= 0 then
    begin
      // Subsong ended before the target. Loop like Render does, but keep
      // the target absolute so a short subsong still reaches the requested
      // wall-clock position after one or more loop cycles.
      if FMachine.FrameCount(FCurrentSubsong) = 0 then
        Break; // paranoia: empty subsong
      FMachine.Reset(FCurrentSubsong);
      Continue;
    end;
    Inc(Done, N);
  end;

  Result := Done / 44100.0;
end;

function OpenAHX(const Data: TBytes): ITuneDecoder;
begin
  Result := TAHXDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.ahx', 'Amiga AHX', OpenAHX);
  TTuneDecoders.RegisterFormat('.hvl', 'HivelyTracker', OpenAHX);

end.
