unit RetroTune.Decoder.HES;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, RetroTune.Decoder, RetroTune.Binary, PCE.AudioMachine;

type
  THESDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: THESAudio;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor thesdecoder.create(const data: tbytes);
var I: Integer;
begin
  inherited Create;
  FMachine := THESAudio.Create(Data);
  FInfo.FormatName := 'HES';
  FInfo.TrackCount := 256;
  FInfo.DefaultTrack := FMachine.DefaultTrack;
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.Details := 'HuC6280 / PSG';
  SetLength(FInfo.TrackDurations, FInfo.TrackCount);
  for  I := 0 to FInfo.TrackCount - 1 do
    FInfo.TrackDurations[I] := -1;
end;

destructor thesdecoder.destroy;
begin
  FMachine.Free;
  inherited;
end;

function thesdecoder.getinfo: ttuneinfo;
begin
  Result := FInfo;
end;

procedure thesdecoder.selecttrack(index: integer);
begin
  if (Index < 0) or (Index >= FInfo.TrackCount) then
    raise EArgumentOutOfRangeException.Create('HES track');
  FMachine.Reset(Index);
end;

function thesdecoder.render(var samples: array of smallint; frames: integer
  ): integer;
var I: Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  for I := 0 to Frames - 1 do
    FMachine.Sample(Samples[I * 2], Samples[I * 2 + 1]);
  Result := Frames;
end;

function thesdecoder.seekto(seconds: double): double;
begin
  Result := DefaultSeekTo(Self, Seconds);
end;

function OpenHES(const Data: TBytes): ITuneDecoder;
begin
  Result := THESDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.hes', 'PC Engine HES', OpenHES);

end.

