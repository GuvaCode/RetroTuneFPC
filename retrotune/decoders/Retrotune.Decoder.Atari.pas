unit Retrotune.Decoder.Atari;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder, RetroTune.Binary;

function D15(const Data: TBytes): ITuneDecoder;
function MD1(const Data: TBytes): ITuneDecoder;
function ResolveMD1(const Path: string; const Data: TBytes): TBytes;
function SAP(const Data: TBytes): ITuneDecoder;
function RMT(const Data: TBytes): ITuneDecoder;

implementation

uses
  System.IOUtils, A5200.AudioMachine, A5200.ASAP.Types;

type
  TAtariDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    Machine: TAtariAudioMachine;
    TuneInfo: TTuneInfo;
    Buffer: TBytes;
    FCurrentTrack: Integer; // Добавлено для корректного перезапуска при loop
  public
    constructor Create(const Data: TBytes; const Kind: string);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

constructor TAtariDecoder.Create(const Data: TBytes; const Kind: string);
var
  ModuleSize, BankSize: Cardinal;
  M: TASAPInfo;
  I: Integer;
  UnknownDuration: Boolean;
begin
  inherited Create;
  if Kind = 'MD1' then
  begin
    RequireBytes(Data, 0, 14);
    if (TEncoding.ASCII.GetString(Data, 0, 4) <> 'RMD1') or (Data[4] <> 1) or (Data[5] > 1) then
      raise EArgumentException.Create('MD1 requires its companion D15 or D8 sample bank; open the MD1 file by path');
    ModuleSize := LE32(Data, 6);
    BankSize := LE32(Data, 10);
    if (ModuleSize < 464) or (ModuleSize > 65000) or (BankSize < 288) or (BankSize > 12320) then
      raise EArgumentException.Create('Invalid MD1 snapshot lengths');
    if Length(Data) <> 14 + Integer(ModuleSize) + Integer(BankSize) then
      raise EArgumentException.Create('Truncated MD1 snapshot');
    Machine := TAtariAudioMachine.Create(Copy(Data, 14, ModuleSize), Kind,
      Copy(Data, 14 + Integer(ModuleSize), BankSize), Data[5] = 1);
  end
  else
    Machine := TAtariAudioMachine.Create(Data, Kind);

  M := Machine.Info;
  TuneInfo.FormatName := Kind;
  TuneInfo.Title := string(M.title);
  TuneInfo.Artist := string(M.author);
  TuneInfo.CopyrightText := string(M.date);
  TuneInfo.TrackCount := M.songs;
  TuneInfo.DefaultTrack := M.defaultSong;
  TuneInfo.Channels := 2;
  TuneInfo.SampleRate := 44100;
  TuneInfo.Details := 'Atari 8-bit, 6502 / POKEY';

  if Kind = 'MD1' then
    if Data[5] = 1 then
      TuneInfo.Details := TuneInfo.Details + '; Music ProTracker, 1 sample channel, D15 bank'
    else
      TuneInfo.Details := TuneInfo.Details + '; Music ProTracker, 1 sample channel, D8 bank';

  if Kind = 'D15' then
  begin
    TuneInfo.Details := TuneInfo.Details + '; 15 kHz packed 4-bit sample bank';
    SetLength(TuneInfo.TrackNames, M.songs);
    for I := 0 to M.songs - 1 do
      TuneInfo.TrackNames[I] := 'Sample ' + IntToStr(I + 1);
  end;

  if M.channels = 2 then
    TuneInfo.Details := TuneInfo.Details + ' stereo';

  SetLength(TuneInfo.TrackDurations, M.songs);
  UnknownDuration := False;
  for I := 0 to M.songs - 1 do
    if M.durations[I] >= 0 then
      TuneInfo.TrackDurations[I] := M.durations[I] / 1000.0
    else
    begin
      TuneInfo.TrackDurations[I] := 180;
      UnknownDuration := True;
    end;

  if UnknownDuration then
    TuneInfo.Details := TuneInfo.Details + '; default duration 3 min for tracks without TIME';

  FCurrentTrack := M.defaultSong;
  SelectTrack(FCurrentTrack);
end;

destructor TAtariDecoder.Destroy;
begin
  Machine.Free;
  inherited;
end;

function TAtariDecoder.GetInfo: TTuneInfo;
begin
  Result := TuneInfo;
end;

procedure TAtariDecoder.SelectTrack(Index: Integer);
begin
  if (Index < 0) or (Index >= TuneInfo.TrackCount) then
    raise EArgumentOutOfRangeException.Create('Atari track');
  FCurrentTrack := Index;
  // Передаем длительность в мс. Когда эмулятор дойдет до этого лимита,
  // Generate вернет 0, и мы перехватим это в Render для зацикливания.
  Machine.Start(Index, Round(TuneInfo.TrackDurations[Index] * 1000));
end;

function TAtariDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  I, L, R, Generated, Remaining, Offset, Channels: Integer;
begin
  ValidateRender(Length(Samples), Frames, 2);
  if Frames > 16 * 1024 * 1024 div 4 then
    raise EArgumentException.Create('Atari PCM request too large');

  Channels := Machine.Info.channels;
  SetLength(Buffer, Frames * Channels * 2);
  Offset := 0;
  Remaining := Frames;

  // Цикл гарантирует, что мы всегда вернем запрошенное количество фреймов
  while Remaining > 0 do
  begin
    Generated := Machine.Generate(Buffer, Remaining);

    // === ОБРАБОТКА LOOP ===
    // Если трек закончился (вернул 0 или меньше запрошенного), перезапускаем его
    if Generated <= 0 then
    begin
      SelectTrack(FCurrentTrack);
      Generated := Machine.Generate(Buffer, Remaining);
      if Generated <= 0 then Break; // Защита от бесконечного цикла, если трек абсолютно пустой
    end;

    // Конвертация байтов эмулятора в 16-битные Little Endian сэмплы
    for I := 0 to Generated - 1 do
    begin
      L := Integer(Buffer[I * Channels * 2]) + Integer(Buffer[I * Channels * 2 + 1]) * 256;
      if L >= 32768 then Dec(L, 65536);

      R := L;
      if Channels = 2 then
      begin
        R := Integer(Buffer[I * 4 + 2]) + Integer(Buffer[I * 4 + 3]) * 256;
        if R >= 32768 then Dec(R, 65536);
      end;

      Samples[(Offset + I) * 2] := L;
      Samples[(Offset + I) * 2 + 1] := R;
    end;

    Inc(Offset, Generated);
    Dec(Remaining, Generated);
  end;

  Result := Offset;
end;

function TAtariDecoder.SeekTo(Seconds: Double): Double;
begin
  // Оставляем стандартную реализацию, как вы и просили
  Result := DefaultSeekTo(Self, Seconds);
end;

function SAP(const Data: TBytes): ITuneDecoder;
begin
  Result := TAtariDecoder.Create(Data, 'SAP');
end;

function RMT(const Data: TBytes): ITuneDecoder;
begin
  Result := TAtariDecoder.Create(Data, 'RMT');
end;

function D15(const Data: TBytes): ITuneDecoder;
begin
  Result := TAtariDecoder.Create(Data, 'D15');
end;

function MD1(const Data: TBytes): ITuneDecoder;
begin
  Result := TAtariDecoder.Create(Data, 'MD1');
end;

function ResolveMD1(const Path: string; const Data: TBytes): TBytes;
var
  Name: String;
  Is15kHz: Boolean;
  Bank, Magic: TBytes;
  I: Integer;

  procedure PutWord(At, Value: Integer);
  var J: Integer;
  begin
    for J := 0 to 3 do
      Result[At + J] := (Value shr (J * 8)) and 255;
  end;

begin
  if (Length(Data) < 464) or (Length(Data) > 65000) then
    raise EArgumentException.Create('Invalid MD1 module size');
  Name := TPath.ChangeExtension(Path, '.d15');
  Is15kHz := True;
  if not TFile.Exists(Name) then
  begin
    Name := TPath.ChangeExtension(Path, '.d8');
    Is15kHz := False;
  end;
  if not TFile.Exists(Name) then
    raise EArgumentException.Create('MD1 companion sample bank not found: ' + TPath.ChangeExtension(Path, '.d15') + ' / .d8');
  Bank := ReadAudioFile(Name, 16 * 1024 * 1024);
  if (Length(Bank) < 288) or (Length(Bank) > 12320) then
    raise EArgumentException.Create('Invalid MD1 sample bank size');

  SetLength(Result, 14 + Length(Data) + Length(Bank));
  Magic := TEncoding.ASCII.GetBytes('RMD1');
  for I := 0 to 3 do
    Result[I] := Magic[I];
  Result[4] := 1;
  Result[5] := Ord(Is15kHz);
  PutWord(6, Length(Data));
  PutWord(10, Length(Bank));
  for I := 0 to High(Data) do
    Result[14 + I] := Data[I];
  for I := 0 to High(Bank) do
    Result[14 + Length(Data) + I] := Bank[I];
end;

initialization
  TTuneDecoders.RegisterFormat('.d15', 'Atari MPT 15 kHz sample bank', D15);
  TTuneDecoders.RegisterFormat('.md1', 'Atari Music ProTracker with samples', MD1);
  TTuneDecoders.RegisterDataLoader('.md1', ResolveMD1);
  TTuneDecoders.RegisterFormat('.sap', 'Atari SAP', SAP);
  TTuneDecoders.RegisterFormat('.rmt', 'Raster Music Tracker', RMT);

end.
