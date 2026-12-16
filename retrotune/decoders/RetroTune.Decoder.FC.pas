unit RetroTune.Decoder.FC;

{$mode Delphi}{$H+}

interface



uses
  SysUtils, Math, RetroTune.Decoder, RetroTune.Binary, Amiga.FC;

type
  TFCDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FMachine: TFCModule;
    FInfo: TTuneInfo;
  public
    constructor Create(const Data: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function OpenFC(const Data: TBytes): ITuneDecoder;

implementation

constructor TFCDecoder.Create(const Data: TBytes);
var
  Tmp: TFCByteArray;
begin
  inherited Create;
  Tmp := Copy(Data, 0, Length(Data));
  FMachine := TFCModule.Create(Tmp);

 // FInfo.Title := FMachine.Title;
  FInfo.FormatName := 'FC';
  if FMachine.Title = 'Future Composer 1.4' then
    FInfo.Details := 'Future Composer 1.4 (Amiga Paula)'
  else
    FInfo.Details := 'Future Composer 1.0 - 1.3 (Amiga Paula)';
  FInfo.TrackCount := 1;
  FInfo.SampleRate := FMachine.SampleRate;
  FInfo.Channels := 2;
  FInfo.TrackDurations := [FMachine.FrameCount / FMachine.SampleRate];
end;

destructor TFCDecoder.Destroy;
begin
  FMachine.Free;
  inherited;
end;

function TFCDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TFCDecoder.SelectTrack(Index: Integer);
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('FC track');
  FMachine.Reset;
end;

function TFCDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while Result < Frames do
  begin
    // Если Sample возвращает False, трек закончился.
    // Вместо Break мы просто перезапускаем машину.
    // Плеер (RetroTune.Player) сам решит, нужно ли останавливать
    // воспроизведение, основываясь на своём свойстве TrackLoop.
    if not FMachine.Sample(Samples[Result * 2], Samples[Result * 2 + 1]) then
    begin
      FMachine.Reset;
    end;
    Inc(Result);
  end;
end;

function TFCDecoder.SeekTo(Seconds: Double): Double;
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
    if N <= 0 then
    begin
      // Трек закончился раньше целевой позиции.
      // Перезапускаем, как это делает Render.
      if FMachine.FrameCount = 0 then
        Break; // защита от пустого трека
      FMachine.Reset;
      Continue;
    end;
    Inc(Done, N);
  end;

  Result := Done / FMachine.SampleRate;
end;

function OpenFC(const Data: TBytes): ITuneDecoder;
begin
  Result := TFCDecoder.Create(Data);
end;

initialization
  TTuneDecoders.RegisterFormat('.fc', 'Future Composer', OpenFC);
  TTuneDecoders.RegisterFormat('.fc13', 'Future Composer 1.0-1.3', OpenFC);
  TTuneDecoders.RegisterFormat('.fc14', 'Future Composer 1.4', OpenFC);
  TTuneDecoders.RegisterFormat('.smod', 'Future Composer (SMOD)', OpenFC);

end.
