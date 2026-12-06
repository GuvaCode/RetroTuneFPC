unit RetroTune.Decoder.S3M;

{$mode Delphi}{$H+}

interface

implementation

uses
  SysUtils, Math, RetroTune.Decoder, RetroTune.Binary, Amiga.S3M;

type
  TS3MDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TS3M;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TS3MDecoder.Create(const Data: TBytes);
begin
  inherited Create;
  FMachine := TS3M.Create(Data);

  FInfo.Title := FMachine.Title;
  FInfo.FormatName := 'S3M';
  FInfo.Details := 'Scream Tracker 3';
  FInfo.TrackCount := 1;
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.TrackDurations := [FMachine.FrameCount / FMachine.SampleRate];
end;

destructor TS3MDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TS3MDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TS3MDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('S3M track');
  FMachine.Reset;
end;

function TS3MDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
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

function TS3MDecoder.SeekTo(Seconds: Double): Double;
const
  SeekChunk = 65536;
var
  Target, Done, N: Int64;
begin
  ValidateSeekSeconds(Seconds);
  FMachine.Reset;

  Target := Round(Seconds * FMachine.SampleRate);
  Done := 0;
  while Done < Target do
  begin
    N := FMachine.Skip(Integer(Min(Int64(SeekChunk), Target - Done)));
    if N <= 0 then Break;
    Inc(Done, N);
  end;
  Result := Done / FMachine.SampleRate;
end;

function OpenS3M(const Data: TBytes): ITuneDecoder;
begin
  Result := TS3MDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.s3m', 'Scream Tracker 3', OpenS3M);

end.
