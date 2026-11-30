unit RetroTune.Decoder.ProTracker;
{$mode Delphi}{$H+}
interface

implementation

uses
  SysUtils, Math, RetroTune.Decoder, RetroTune.Binary, Amiga.ProTracker;

type

  { TMODDecoder }

  TMODDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TMOD;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TMODDecoder.Create(const Data: TBytes);
begin
  inherited Create;
  FMachine := TMOD.Create(Data);
  FInfo.Title := FMachine.Title;
  FInfo.FormatName := 'MOD';
  FInfo.Details := Format('SoundTracker / ProTracker / %d sample channels', [FMachine.Channels]);
  FInfo.TrackCount := 1;
  FInfo.SampleRate := 44100;
  FInfo.Channels := 2;
  FInfo.TrackDurations := [FMachine.FrameCount / 44100];
end;

destructor TMODDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TMODDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TMODDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('MOD track');
  FMachine.Reset;
end;
    {
function TMODDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while Result < Frames do
  begin
    if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
      Break;
    Inc(Result);
  end;
end; }

function TMODDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while Result < Frames do
  begin
    if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
    begin
      // === ДОБАВЛЕНО: Бесшовный переход на начало трека ===
      // Если трек закончился (Sample вернул False), мы сбрасываем машину в начало.
      // Это позволяет методу FrameCount корректно завершить расчет длительности
      // (так как он использует NextTick напрямую и видит FEnded = True),
      // а плееру (RetroTune.Player) продолжать получать бесконечный поток сэмплов
      // для реализации зацикливания или корректной остановки.
      FMachine.Reset;

      // Пробуем сгенерировать этот же сэмпл снова после сброса
      if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
        Break; // На случай непредвиденной ошибки (должно быть невозможно после Reset)
    end;
    Inc(Result);
  end;
end;

function TMODDecoder.SeekTo(Seconds: Double): Double;
const
  SeekChunk = 65536;
var
  Target, Done, Step, N: Int64;
begin
  ValidateSeekSeconds(Seconds);

  FMachine.Reset;

  Target := Round(Seconds * 44100);
  Done := 0;
  while Done < Target do
  begin
    Step := Min(Target - Done, SeekChunk);
    N := FMachine.Skip(Integer(Step));
    if N <= 0 then
    begin
      // EOF: как Render, зацикливаем.
      FMachine.Reset;
      Continue;
    end;
    Inc(Done, N);
  end;
  Result := Done / 44100.0;
end;


function OpenMOD(const Data: TBytes): ITuneDecoder;
begin
  Result := TMODDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.mod', 'Amiga SoundTracker / ProTracker MOD', OpenMOD);

end.

