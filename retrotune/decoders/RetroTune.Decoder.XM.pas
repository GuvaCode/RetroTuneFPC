unit RetroTune.Decoder.XM;

{$mode Delphi}{$H+}

interface

implementation

uses
  SysUtils, Math, RetroTune.Decoder, RetroTune.Binary, Amiga.XM;

type
  TXMDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TXM;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TXMDecoder.Create(const Data: TBytes);
begin
  inherited Create;
  FMachine := TXM.Create(Data);

  FInfo.Title := FMachine.Title;
  FInfo.FormatName := 'XM';
  FInfo.Details := Format('FastTracker II / %d channels', [FMachine.Channels]);
  FInfo.TrackCount := 1;
  FInfo.SampleRate := 44100;

  FInfo.Channels := 2;
  FInfo.TrackDurations := [FMachine.FrameCount / 44100];

end;

destructor TXMDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TXMDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TXMDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('XM track');
  FMachine.Reset;
end;

function TXMDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while Result < Frames do
  begin
    if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
      Break;
    Inc(Result);
  end;
end;

function TXMDecoder.SeekTo(Seconds: Double): Double;
const
  SeekChunk = 65536;
var
  Target, Done, Step, N: Int64;
  MaxIters: Integer;
begin
  ValidateSeekSeconds(Seconds);

  FMachine.Reset;

  Target := Round(Seconds * 44100);
  Done := 0;
  // Skip теперь ВСЕГДА возвращает ровно столько сэмплов, сколько
  // попросили (или меньше только при FEnded -> Reset), поэтому число
  // итераций строго ограничено: Target/SeekChunk (+ запас на несколько
  // Reset при выходе за конец трека).
  MaxIters := Integer(Target div SeekChunk) + 32;
  while (Done < Target) and (MaxIters > 0) do
  begin
    Dec(MaxIters);
    Step := Min(Target - Done, SeekChunk);
    N := FMachine.Skip(Integer(Step));
    if N <= 0 then
      Break;
    Inc(Done, N);
  end;
  Result := Done / 44100.0;
end;

function OpenXM(const Data: TBytes): ITuneDecoder;
begin
  Result := TXMDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.xm', 'FastTracker II XM', OpenXM);

end.
