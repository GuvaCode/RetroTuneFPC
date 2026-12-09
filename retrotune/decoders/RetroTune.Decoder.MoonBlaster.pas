unit RetroTune.Decoder.MoonBlaster;
{$mode Delphi}{$H+}
{$WARN 6060 off : Case statement does not handle all possible cases}
interface

uses
  SysUtils, Classes, RetroTune.Decoder;

function OpenMBM(const Data: TBytes): ITuneDecoder;
function ResolveMBM(const Path: string; const Data: TBytes): TBytes;

implementation

uses
  System.IOUtils, Math, RetroTune.Binary, HW.Sound.OPLL,
  HW.Sound.Y8950, HW.Sound.YM2149;

const
  HeaderSize = 376;
  SampleRate = 44100;
  Y8950Clock = 3579545;
  SampleHeaderSize = 56;
  EventsPerRow = 13;
  OperatorOffsets: array[0..8] of Byte = (0, 1, 2, 8, 9, 10, 16, 17, 18);
  FNumbers: array[0..11] of Word = ($AD, $B7, $C2, $CD, $D9, $E6, $F4, $103, $112, $122, $134, $146);
  ADPCMRate: array[1..60] of Word = (
    $0522, $056A, $05BA, $0612, $0673, $06D3, $073B, $07AB, $081B, $089C, $0924, $09AC,
    $0A3D, $0AD5, $0B7D, $0C2D, $0CE6, $0DA6, $0E7F, $0F57, $103F, $1138, $1240, $1351,
    $147A, $15AA, $16FB, $185B, $19C4, $1B4D, $1CFE, $1EB6, $2077, $2270, $2481, $26AA,
    $28FC, $2B5D, $2DF6, $30AF, $3389, $36A2, $39F4, $3D66, $40F7, $44E1, $490B, $4D4D,
    $51F0, $56B2, $5BEC, $615F, $671A, $6D45, $73E8, $7ACB, $81F0, $89C4, $9218, $9AA4);
  DrumNoise: array[0..6] of Byte = (0, $13, $09, 0, 0, 0, 1);
  DrumPeriod: array[0..6] of Word = ($6B3, 0, 0, $1AD, $AC, 0, 0);
  DrumTicks: array[0..6] of Byte = (5, 6, 6, 4, 4, 5, 5);
  DrumLevel: array[0..6] of Byte = (15, 14, 14, 14, 14, 14, 13);

type
  TMBMRow = array[0..EventsPerRow - 1] of Byte;
  TMBMPattern = TArray<TMBMRow>;

  TMBMChannel = record
    Chips, Slot, Note, Pitch, MusicRegister, Detune, Bend, Modulation: Integer;
    KeyOn, Sustain: Boolean;
  end;

  TMoonBlasterDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInfo: TTuneInfo;
    FHeader, FPositions, FSampleKit: TBytes;
    FPatterns: TArray<TMBMPattern>;
    FMusic: TYM2413;
    FAudio: TY8950;
    FPSG: TYM2149F;
    FChannels: array[0..8] of TMBMChannel;
    FOrder, FRow, FSpeed, FTicks, FTranspose, FPhase, FClockPhase: Integer;
    FDrumTicks, FDrumVolume: Integer;
    FEnded: Boolean;
    procedure WritePitch(Channel: Integer);
    procedure SetInstrument(Channel, Slot: Integer);
    procedure ApplyEvent(Channel, Event: Integer);
    procedure SetDrums(Index: Integer);
    procedure PlayDrum(Value: Byte);
    procedure PlaySample(Rate, Volume, Number: Byte);
    procedure Tick;
  public
    constructor Create(const Song, Kit: TBytes);
    destructor Destroy; override;
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function MBMText(const Data: TBytes; Start, Count: Integer): string;
begin
  RequireBytes(Data, Start, Count);
  Result := Trim(TEncoding.ASCII.GetString(Data, Start, Count));
end;

// Поиск файла без учёта регистра, только среди *.mbk
function MBMFindKit(const Dir, FileName: string): string;
var
  SR: TSearchRec;
  Base, SearchMask: string;
begin
  Result := '';
  if FileName = '' then Exit;

  Base := Dir;
  if Base = '' then Base := '.';

  // 1. Быстрая проверка: точное совпадение (без звёздочек, TPath тут не нужен)
  Result := IncludeTrailingPathDelimiter(Base) + FileName;
  if TFile.Exists(Result) then Exit;

  Result := ''; // Сбрасываем, если точного совпадения нет

  // 2. Нечувствительный к регистру поиск для Linux/macOS
  // Используем простую конкатенацию, чтобы избежать ошибки TPath.Combine со звёздочкой
  SearchMask := IncludeTrailingPathDelimiter(Base) + '*';

  if FindFirst(SearchMask, faAnyFile, SR) = 0 then
  try
    repeat
      if (SR.Attr and faDirectory) <> 0 then Continue; // Пропускаем папки
      if not SameText(ExtractFileExt(SR.Name), '.mbk') then Continue; // Только .mbk

      if SameText(SR.Name, FileName) then
      begin
        Result := IncludeTrailingPathDelimiter(Base) + SR.Name;
        Break;
      end;
    until FindNext(SR) <> 0;
  finally
    FindClose(SR);
  end;
end;

// Читает кит, обрезая лишнее. Любая проблема -> Kit = nil, без исключений.
function MBMTryReadKit(const KitPath: string; out Kit: TBytes): Boolean;
var
  FS: TFileStream;
  N: Int64;
begin
  Result := False;
  Kit := nil;
  if KitPath = '' then Exit;

  try
    if not TFile.Exists(KitPath) then Exit;

    // fmShareDenyNone важен в Linux, чтобы читать файл, даже если он открыт другим процессом
    FS := TFileStream.Create(KitPath, fmOpenRead or fmShareDenyNone);
    try
      N := FS.Size;
      // Меньше заголовка с таблицей сэмплов (56 байт) — это не MBK, молча игнорируем.
      if N < SampleHeaderSize then Exit;

      // Больше, чем RAM Y8950 (256 КБ + 56 байт заголовка) — просто отрезаем хвост.
      if N > Int64($40000) + SampleHeaderSize then
        N := Int64($40000) + SampleHeaderSize;

      SetLength(Kit, Integer(N));
      FS.ReadBuffer(Kit[0], Integer(N));
    finally
      FS.Free;
    end;
    Result := True;
  except
    // Любая ошибка чтения (права, битый файл) -> молча возвращаем False
    Kit := nil;
    Result := False;
  end;
end;
{
function ResolveMBM(const Path: string; const Data: TBytes): TBytes;
var
  At, I: Integer;
  Name, Dir, KitPath: string;
  Kit: TBytes;
  Size: Cardinal;
  Valid: Boolean;
begin
  // По умолчанию отдаём данные без изменений — трек обязан загрузиться.
  Result := Data;
  try
    if Length(Data) < HeaderSize then
      Exit;
    // Уже упакованный контейнер — не трогаем.
    if (Length(Data) >= 8) and (Data[0] = Ord('M')) and (Data[1] = Ord('B')) and
       (Data[2] = Ord('M')) and (Data[3] = Ord('K')) then
      Exit;

    At := Ord(Data[0] = $FF);
    if Length(Data) < At + HeaderSize then
      Exit;
    Name := Trim(MBMText(Data, At + 320, 8));
    Dir := ExtractFilePath(Path);

    // Имя из заголовка принимаем только если оно похоже на имя файла MSX.
    Valid := (Name <> '') and not SameText(Name, 'NONE');
    if Valid then
      for I := 1 to Length(Name) do
        if not (Name[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '$']) then
        begin
          Valid := False;
          Break;
        end;

    Kit := nil;
    if Valid then
    begin
      KitPath := MBMFindKit(Dir, Name + '.mbk');
      MBMTryReadKit(KitPath, Kit);
    end;
    // Запасной вариант: sonic.mbm -> sonic.mbk (любой регистр).
    if Length(Kit) = 0 then
    begin
      KitPath := MBMFindKit(Dir, ChangeFileExt(ExtractFileName(Path), '.mbk'));
      MBMTryReadKit(KitPath, Kit);
    end;

    // Кита нет — играем без сэмплов, как оригинальный MoonBlaster.
    if Length(Kit) = 0 then
      Exit;

    SetLength(Result, 8 + Length(Data) + Length(Kit));
    Result[0] := Ord('M');
    Result[1] := Ord('B');
    Result[2] := Ord('M');
    Result[3] := Ord('K');
    Size := Cardinal(Length(Data));
    for I := 0 to 3 do
      Result[4 + I] := (Size shr (8 * I)) and $FF;
    Move(Data[0], Result[8], Length(Data));
    Move(Kit[0], Result[8 + Length(Data)], Length(Kit));
  except
    // Что угодно пошло не так — играем голый модуль.
    Result := Data;
  end;
end;
}

function ResolveMBM(const Path: string; const Data: TBytes): TBytes;
var
  At, I: Integer;
  Name, Dir, KitPath: string;
  Kit: TBytes;
  Size: Cardinal;
  Valid: Boolean;
begin
  // По умолчанию отдаём данные без изменений
  Result := Data;
  try
    if Length(Data) < HeaderSize then
    begin
      Writeln('[DEBUG ResolveMBM] Data too small: ', Length(Data));
      Exit;
    end;

    // Если это уже упакованный контейнер MBMK, не трогаем его
    if (Length(Data) >= 8) and (Data[0] = Ord('M')) and (Data[1] = Ord('B')) and
       (Data[2] = Ord('M')) and (Data[3] = Ord('K')) then
    begin
      Writeln('[DEBUG ResolveMBM] Already packed container');
      Exit;
    end;

    At := Ord(Data[0] = $FF);
    if Length(Data) < At + HeaderSize then
    begin
      Writeln('[DEBUG ResolveMBM] Data too small after offset: ', Length(Data), ' At: ', At);
      Exit;
    end;

    Name := Trim(MBMText(Data, At + 320, 8));
    Dir := ExtractFilePath(Path);

    Writeln('[DEBUG ResolveMBM] Path: ', Path);
    Writeln('[DEBUG ResolveMBM] Dir: ', Dir);
    Writeln('[DEBUG ResolveMBM] Kit name from header: "', Name, '"');

    // Проверяем, что имя файла корректно (только латиница, цифры и безопасные символы)
    Valid := (Name <> '') and not SameText(Name, 'NONE');
    if Valid then
      for I := 1 to Length(Name) do
        if not (Name[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '$']) then
        begin
          Valid := False;
          Writeln('[DEBUG ResolveMBM] Invalid character in name: ', Name[I]);
          Break;
        end;

    Kit := nil;

    // 1. Пытаемся найти по имени из заголовка
    if Valid then
    begin
      KitPath := MBMFindKit(Dir, Name + '.mbk');
      Writeln('[DEBUG ResolveMBM] Looking for kit by name: ', KitPath);
      if MBMTryReadKit(KitPath, Kit) then
        Writeln('[DEBUG ResolveMBM] Kit loaded by name, size: ', Length(Kit))
      else
        Writeln('[DEBUG ResolveMBM] Kit NOT loaded by name');
    end;

    // 2. Запасной вариант: ищем по имени самого .mbm файла
    if Length(Kit) = 0 then
    begin
      KitPath := MBMFindKit(Dir, ChangeFileExt(ExtractFileName(Path), '.mbk'));
      Writeln('[DEBUG ResolveMBM] Looking for kit by filename: ', KitPath);
      if MBMTryReadKit(KitPath, Kit) then
        Writeln('[DEBUG ResolveMBM] Kit loaded by filename, size: ', Length(Kit))
      else
        Writeln('[DEBUG ResolveMBM] Kit NOT loaded by filename');
    end;

    // Если кит так и не нашли, возвращаем исходные данные (трек будет играть без сэмплов)
    if Length(Kit) = 0 then
    begin
      Writeln('[DEBUG ResolveMBM] No kit found, returning raw data');
      Exit;
    end;

    // Упаковываем данные и кит в единый блок MBMK
    Writeln('[DEBUG ResolveMBM] Packing container: data=', Length(Data), ' kit=', Length(Kit));
    SetLength(Result, 8 + Length(Data) + Length(Kit));
    Result[0] := Ord('M');
    Result[1] := Ord('B');
    Result[2] := Ord('M');
    Result[3] := Ord('K');
    Size := Cardinal(Length(Data));
    for I := 0 to 3 do
      Result[4 + I] := (Size shr (8 * I)) and $FF;
    Move(Data[0], Result[8], Length(Data));
    Move(Kit[0], Result[8 + Length(Data)], Length(Kit));

  except
    on E: Exception do
    begin
      // Исправленный блок: оборачиваем действия в begin..end
      Writeln('[DEBUG ResolveMBM] Exception: ', E.Message);
      Result := Data;
    end;
  end;
end;

{
function ResolveMBM(const Path: string; const Data: TBytes): TBytes;
var
  At, I: Integer;
  Name, Dir, KitPath: string;
  Kit: TBytes;
  Size: Cardinal;
  Valid: Boolean;
begin
  // По умолчанию отдаём данные без изменений
  Result := Data;
  try
    if Length(Data) < HeaderSize then
      Exit;

    // Если это уже упакованный контейнер MBMK, не трогаем его
    if (Length(Data) >= 8) and (Data[0] = Ord('M')) and (Data[1] = Ord('B')) and
       (Data[2] = Ord('M')) and (Data[3] = Ord('K')) then
      Exit;

    At := Ord(Data[0] = $FF);
    if Length(Data) < At + HeaderSize then
      Exit;

    Name := Trim(MBMText(Data, At + 320, 8));
    Dir := ExtractFilePath(Path);

    // Проверяем, что имя файла корректно (только латиница, цифры и безопасные символы)
    Valid := (Name <> '') and not SameText(Name, 'NONE');
    if Valid then
      for I := 1 to Length(Name) do
        if not (Name[I] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '-', '$']) then
        begin
          Valid := False;
          Break;
        end;

    Kit := nil;

    // 1. Пытаемся найти по имени из заголовка
    if Valid then
    begin
      KitPath := MBMFindKit(Dir, Name + '.mbk');
      MBMTryReadKit(KitPath, Kit);
    end;

    // 2. Запасной вариант: ищем по имени самого .mbm файла (если кит не найден по имени из заголовка)
    if Length(Kit) = 0 then
    begin
      KitPath := MBMFindKit(Dir, ChangeFileExt(ExtractFileName(Path), '.mbk'));
      MBMTryReadKit(KitPath, Kit);
    end;

    // Если кит так и не нашли, возвращаем исходные данные (трек будет играть без ADPCM-сэмплов)
    if Length(Kit) = 0 then
      Exit;

    // Упаковываем данные и кит в единый блок MBMK для передачи в декодер
    SetLength(Result, 8 + Length(Data) + Length(Kit));
    Result[0] := Ord('M');
    Result[1] := Ord('B');
    Result[2] := Ord('M');
    Result[3] := Ord('K');
    Size := Cardinal(Length(Data));
    for I := 0 to 3 do
      Result[4 + I] := (Size shr (8 * I)) and $FF;
    Move(Data[0], Result[8], Length(Data));
    Move(Kit[0], Result[8 + Length(Data)], Length(Kit));

  except
    on E: Exception do
    begin
      // При любой непредвиденной ошибке возвращаем исходные данные
      Result := Data;
    end;
  end;
end;

}
constructor TMoonBlasterDecoder.Create(const Song, Kit: TBytes);
var
  EditMode: Boolean;
  HeaderStart, Count, Table, PatternCount, Cursor, Row, Channel: Integer;
  Number, Token: Byte;
  SampleName: String;
  // Переменные для симуляции длины трека
  SimOrder, SimRow, SimSpeed, SimTicks, SimTotalTicks: Integer;
  SimPattern: TMBMPattern;
  SimRowData: TMBMRow;
begin
  inherited Create;
  RequireBytes(Song, 0, HeaderSize + 1);
  EditMode := Song[0] = $FF;
  HeaderStart := Ord(EditMode);
  FHeader := Copy(Song, HeaderStart, HeaderSize);
  Count := Integer(FHeader[0]) + 1;
  Table := HeaderStart + HeaderSize + Count;
  if EditMode then
  begin
    if Count > 201 then
      raise EArgumentException.Create('Invalid MoonBlaster order count');
    Table := HeaderStart + HeaderSize + 201;
  end;
  RequireBytes(Song, HeaderStart + HeaderSize, Count);
  FPositions := Copy(Song, HeaderStart + HeaderSize, Count);
  PatternCount := 0;
  for Number in FPositions do
    PatternCount := Max(PatternCount, Number);
  if PatternCount = 0 then
    raise EArgumentException.Create('MoonBlaster module has no patterns');
  RequireBytes(Song, Table, PatternCount * 2);
  SetLength(FPatterns, PatternCount + 1);
  for Number in FPositions do
  begin
    if (Number = 0) or (Length(FPatterns[Number]) <> 0) then
      Continue;
    Cursor := HeaderStart + LE16(Song, Table + 2 * (Number - 1));
    if Cursor < Table + PatternCount * 2 then
      raise EArgumentException.Create('Invalid MoonBlaster pattern pointer');
    SetLength(FPatterns[Number], 16);
    for Row := 0 to 15 do
    begin
      Channel := 0;
      while Channel < EventsPerRow do
      begin
        RequireBytes(Song, Cursor, 1);
        Token := Song[Cursor];
        Inc(Cursor);
        if Token >= 243 then
          Inc(Channel, Token - 242)
        else
        begin
          FPatterns[Number][Row][Channel] := Token;
          Inc(Channel);
        end;
      end;
      if Channel <> EventsPerRow then
        raise EArgumentException.Create('Invalid MoonBlaster row packing');
      if FPatterns[Number][Row][12] = 24 then
      begin
        SetLength(FPatterns[Number], Row + 1);
        Break;
      end;
    end;
  end;

  FSampleKit := Kit;
  FMusic := TYM2413.Create;
  FAudio := TY8950.Create($40000);
  if Length(FSampleKit) > 0 then
  begin
    RequireBytes(FSampleKit, 0, SampleHeaderSize);
    FAudio.LoadSampleRAM(Copy(FSampleKit, SampleHeaderSize, MaxInt));
  end;
  FPSG := TYM2149F.Create(1789772, SampleRate);
  FPSG.AYModel := True;
  for Channel := 0 to 2 do
    FPSG.SetPan(Channel, 1, 1);

  FInfo.FormatName := 'MBM';
  FInfo.Title := MBMText(FHeader, 207, 40);
  FInfo.Details := 'MoonBlaster 1.4 / MSX-MUSIC / MSX-AUDIO / PSG';
  SampleName := MBMText(FHeader, 320, 8);
  if (Length(Kit) = 0) and (SampleName <> '') and not SameText(SampleName, 'NONE') then
    FInfo.Details := FInfo.Details + ' / sample kit missing: ' + SampleName;
  FInfo.SampleRate := SampleRate;
  FInfo.Channels := 2;
  FInfo.TrackCount := 1;
  FInfo.DefaultTrack := 0;

  // Симуляция проигрывания для определения длины трека (один полный цикл зацикливания)
  SimOrder := 0;
  SimRow := 0;
  SimSpeed := Max(2, FHeader[205]);
  SimTicks := 1;
  SimTotalTicks := 0;

  while True do
  begin
    Dec(SimTicks);
    if SimTicks > 0 then
    begin
      Inc(SimTotalTicks);
      if SimTotalTicks > 180000 then Break; // Защита: макс. ~50 минут при 60 Гц
      Continue;
    end;

    if SimOrder >= Length(FPositions) then
    begin
      // Достигнут конец последовательности, это завершает один цикл зацикливания
      Break;
    end;

    SimPattern := FPatterns[FPositions[SimOrder]];
    if Length(SimPattern) = 0 then
    begin
      Inc(SimOrder);
      SimRow := 0;
      SimTicks := SimSpeed;
      Inc(SimTotalTicks);
      if SimTotalTicks > 180000 then Break;
      Continue;
    end;

    SimRowData := SimPattern[SimRow];
    case SimRowData[12] of
      1..23:
        SimSpeed := 25 - SimRowData[12];
    end;

    SimTicks := SimSpeed;
    Inc(SimRow);
    if SimRow >= Length(SimPattern) then
    begin
      Inc(SimOrder);
      SimRow := 0;
    end;
    Inc(SimTotalTicks);
    if SimTotalTicks > 180000 then Break;
  end;

  // Частота тиков: 44100 / 60 = 735 сэмплов на тик, значит ровно 60 тиков в секунду
  FInfo.TrackDurations := [Max(1, SimTotalTicks) / 60.0];
end;

destructor TMoonBlasterDecoder.Destroy;
begin
  FPSG.Free;
  FAudio.Free;
  FMusic.Free;
  inherited;
end;

function TMoonBlasterDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

procedure TMoonBlasterDecoder.SetInstrument(Channel, Slot: Integer);
var At, Group, Reg: Integer;
begin
  Slot := EnsureRange(Slot, 0, 15);
  FChannels[Channel].Slot := Slot;
  At := 3 + Slot * 9;
  for Group := 0 to 3 do
  begin
    Reg := $20 + Group * $20 + OperatorOffsets[Channel];
    FAudio.WriteRegister(Reg, FHeader[At + Group * 2]);
    FAudio.WriteRegister(Reg + 3, FHeader[At + Group * 2 + 1]);
  end;
  FAudio.WriteRegister($C0 + Channel, FHeader[At + 8]);
end;

procedure TMoonBlasterDecoder.SetDrums(Index: Integer);
var Drum: Integer;
    Pitch: Word;
begin
  if (FHeader[206] and $20) = 0 then
    Exit;
  for Drum := 0 to 2 do
  begin
    Pitch := LE16(FHeader, 346 + Index * 6 + Drum * 2);
    FMusic.WriteRegister($16 + Drum, Pitch and $FF);
    FMusic.WriteRegister($26 + Drum, (Pitch shr 8) and $0F);
    FMusic.WriteRegister($36 + Drum, FHeader[343 + Drum]);
  end;
  FMusic.WriteRegister($0E, $20);
end;

procedure TMoonBlasterDecoder.SelectTrack(Index: Integer);
var Channel: Integer;
    Slot, Reg: Integer;
    Instrument, Level: Byte;
begin
  if Index <> 0 then
    raise EArgumentOutOfRangeException.Create('MoonBlaster track index');
  FMusic.Reset;
  FAudio.Reset;
  FPSG.Reset;
  FPSG.WriteRegister(7, $3F);
  FAudio.WriteRegister($BD, FHeader[206] and $C0);
  FAudio.WriteRegister($10, $F0);
  FAudio.WriteRegister($11, $51);
  FAudio.WriteRegister($12, $FF);
  FillChar(FChannels, SizeOf(FChannels), 0);
  for Channel := 0 to 8 do
  begin
    FChannels[Channel].Chips := FHeader[195 + Channel] and 3;
    FChannels[Channel].Detune := FHeader[366 + Channel];
    SetInstrument(Channel, Integer(FHeader[248 + Channel]) - 1);
    Slot := EnsureRange(Integer(FHeader[257 + Channel]) - 1, 0, 15);
    Instrument := FHeader[163 + Slot * 2];
    Level := FHeader[164 + Slot * 2] shr 2;
    if Instrument in [16..21] then
    begin
      for Reg := 0 to 7 do
        FMusic.WriteRegister(Reg, FHeader[266 + (Instrument - 16) * 8 + Reg]);
      Instrument := 0;
    end;
    FChannels[Channel].MusicRegister := ((Instrument and $F) shl 4) or (Level and $F);
    FMusic.WriteRegister($30 + Channel, FChannels[Channel].MusicRegister);
  end;
  SetDrums(0);
  FOrder := 0;
  FRow := 0;
  FSpeed := Max(2, FHeader[205]);
  FTicks := 1;
  FTranspose := 0;
  FPhase := SampleRate;
  FClockPhase := 0;
  FDrumTicks := 0;
  FDrumVolume := 0;
  FEnded := False;
end;

procedure TMoonBlasterDecoder.WritePitch(Channel: Integer);
var Voice: TMBMChannel;
    Pitch: Integer;
begin
  Voice := FChannels[Channel];
  if (Voice.Chips and 1) <> 0 then
  begin
    Pitch := Voice.Pitch shl 1;
    FAudio.WriteRegister($A0 + Channel, Pitch and $FF);
    FAudio.WriteRegister($B0 + Channel, ((Pitch shr 8) and $1F) or (Ord(Voice.KeyOn) shl 5));
  end;
  if ((Voice.Chips and 2) <> 0) and ((Channel < 6) or ((FHeader[206] and $20) = 0)) then
  begin
    FMusic.WriteRegister($10 + Channel, Voice.Pitch and $FF);
    FMusic.WriteRegister($20 + Channel, ((Voice.Pitch shr 8) and $F) or
      (Ord(Voice.KeyOn) shl 4) or (Ord(Voice.Sustain) shl 5));
  end;
end;

procedure TMoonBlasterDecoder.ApplyEvent(Channel, Event: Integer);
var Note, Slot, Reg, Delta: Integer;
    Instrument, Current: byte;
begin
  case Event of
    1..96:
      begin
        FChannels[Channel].KeyOn := False;
        WritePitch(Channel);
        Note := (Event - 1 + FTranspose + 96) mod 96;
        FChannels[Channel].Note := Note;
        FChannels[Channel].Pitch := EnsureRange((Note div 12) * $200 + FNumbers[Note mod 12] +
            FChannels[Channel].Detune, 0, $FFF);
        FChannels[Channel].KeyOn := True;
        FChannels[Channel].Bend := 0;
        FChannels[Channel].Modulation := 0;
        WritePitch(Channel);
      end;
    97:
      begin
        FChannels[Channel].KeyOn := False;
        FChannels[Channel].Bend := 0;
        FChannels[Channel].Modulation := 0;
        WritePitch(Channel);
      end;
    98..113:
      begin
        Slot := Event - 98;
        if (FChannels[Channel].Chips and 1) <> 0 then
          SetInstrument(Channel, Slot);
        if ((FChannels[Channel].Chips and 2) <> 0) and ((Channel < 6) or ((FHeader[206] and $20) = 0)) then
        begin
          Instrument := FHeader[163 + Slot * 2];
          if Instrument in [16..21] then
          begin
            for Reg := 0 to 7 do
              FMusic.WriteRegister(Reg, FHeader[266 + (Instrument - 16) * 8 + Reg]);
            Instrument := 0;
          end;
          FChannels[Channel].MusicRegister := ((Instrument and $F) shl 4) or (FHeader[164 + Slot * 2] shr 2);
          FMusic.WriteRegister($30 + Channel, FChannels[Channel].MusicRegister);
        end;
      end;
    114..176:
      begin
        Reg := $43 + OperatorOffsets[Channel];
        FAudio.WriteRegister(Reg, (FAudio.RegisterValue(Reg) and $C0) or (Event - 114));
        if (Channel < 6) or ((FHeader[206] and $20) = 0) then
        begin
          FChannels[Channel].MusicRegister := (FChannels[Channel].MusicRegister and $F0) or ((Event - 114) shr 2);
          FMusic.WriteRegister($30 + Channel, FChannels[Channel].MusicRegister);
        end;
      end;
    177..179:
      begin
        FChannels[Channel].KeyOn := False;
        WritePitch(Channel);
        FChannels[Channel].Chips := Event - 176;
      end;
    180..198:
      begin
        Note := (FChannels[Channel].Note + Event - 189 + 96) mod 96;
        FChannels[Channel].Note := Note;
        FChannels[Channel].Pitch := EnsureRange((Note div 12) * $200 + FNumbers[Note mod 12] +
            FChannels[Channel].Detune, 0, $FFF);
        FChannels[Channel].Bend := 0;
        FChannels[Channel].Modulation := 0;
        WritePitch(Channel);
      end;
    199..217:
      begin
        FChannels[Channel].Bend := Event - 208;
        FChannels[Channel].Modulation := 0;
      end;
    218..223, 231..236:
      begin
        Reg := $40 + OperatorOffsets[Channel];
        Current := FAudio.RegisterValue(Reg);
        Delta := Event - 224;
        if Event >= 231 then
          Delta := Event - 230;
        FAudio.WriteRegister(Reg, (Current and $C0) or EnsureRange((Current and $3F) + Delta, 0, 63));
      end;
    224..230:
      FChannels[Channel].Detune := Event - 227;
    237:
      begin
        FChannels[Channel].Sustain := not FChannels[Channel].Sustain;
        WritePitch(Channel);
      end;
    238:
      begin
        FChannels[Channel].Modulation := 1;
        FChannels[Channel].Bend := 0;
      end;
  end;
end;

procedure TMoonBlasterDecoder.PlayDrum(Value: Byte);
var Settings, PSGDrum: Byte;
begin
  Value := Value and $0F;
  if Value = 0 then
    Exit;
  Settings := FHeader[328 + Value - 1];
  PSGDrum := (Settings shr 5) and 7;
  if PSGDrum <> 0 then
  begin
    Dec(PSGDrum);
    FDrumTicks := DrumTicks[PSGDrum];
    FDrumVolume := DrumLevel[PSGDrum];
    if DrumPeriod[PSGDrum] <> 0 then
    begin
      FPSG.WriteRegister(0, DrumPeriod[PSGDrum] and $FF);
      FPSG.WriteRegister(1, DrumPeriod[PSGDrum] shr 8);
      FPSG.WriteRegister(7, $3E);
    end
    else
    begin
      FPSG.WriteRegister(6, DrumNoise[PSGDrum]);
      FPSG.WriteRegister(7, $37);
    end;
    FPSG.WriteRegister(8, FDrumVolume);
  end;
  if (FHeader[206] and $20) <> 0 then
  begin
    FMusic.WriteRegister($0E, $20);
    FMusic.WriteRegister($0E, $20 or (Settings and $1F));
  end;
end;

procedure TMoonBlasterDecoder.PlaySample(Rate, Volume, Number: Byte);
var At: Byte; Reg: Integer;
begin
  if (Length(FSampleKit) = 0) or ((FHeader[204] and 1) = 0) then
    Exit;
  if Rate in [Low(ADPCMRate)..High(ADPCMRate)] then
  begin
    FAudio.WriteRegister($10, ADPCMRate[Rate] and $FF);
    FAudio.WriteRegister($11, ADPCMRate[Rate] shr 8);
  end;
  if Volume <> 0 then
    FAudio.WriteRegister($12, Min(255, Integer(Volume) * 2 + 1));
  if Number in [1..14] then
  begin
     At := (Number - 1) * 4;
    for Reg := 0 to 3 do
      FAudio.WriteRegister(9 + Reg, FSampleKit[At + Reg]);
    FAudio.WriteRegister(7, 1);
    FAudio.WriteRegister(7, $A0);
  end;
end;

procedure TMoonBlasterDecoder.Tick;
const
  Modulation: array[1..10] of ShortInt = (1, 2, 2, -2, -2, -1, -2, -2, 2, 2);
var
  Channel, Step, Position: Integer;
  Pattern: TMBMPattern;
  Row: TMBMRow;
begin
  if FDrumTicks > 0 then
  begin
    Dec(FDrumTicks);
    FDrumVolume := Max(0, FDrumVolume - 2);
    FPSG.WriteRegister(8, FDrumVolume * Ord(FDrumTicks <> 0));
  end;
  for Channel := 0 to High(FChannels) do
  begin
    Step := FChannels[Channel].Bend;
    Position := FChannels[Channel].Modulation;
    if Position <> 0 then
    begin
      Step := Modulation[Position];
      FChannels[Channel].Modulation := Position mod Length(Modulation) + 1;
    end;
    if Step <> 0 then
    begin
      FChannels[Channel].Pitch := EnsureRange(FChannels[Channel].Pitch + Step, 0, $FFF);
      WritePitch(Channel);
    end;
  end;

  Dec(FTicks);
  if FTicks > 0 then
    Exit;

  // ИСПРАВЛЕНИЕ LOOP: Вместо завершения, возвращаемся в начало
  if FOrder >= Length(FPositions) then
  begin
    FOrder := 0;
    FRow := 0;
    FSpeed := Max(2, FHeader[205]);
    FTicks := FSpeed;
    Exit;
  end;

  Pattern := FPatterns[FPositions[FOrder]];
  if Length(Pattern) = 0 then
  begin
    Inc(FOrder);
    FRow := 0;
    FTicks := FSpeed;
    Exit;
  end;

  Row := Pattern[FRow];
  for Channel := 0 to High(FChannels) do
    ApplyEvent(Channel, Row[Channel]);
  PlaySample(Row[9], Row[10], Row[11] shr 4);
  PlayDrum(Row[11]);

  case Row[12] of
    1..23:
      FSpeed := 25 - Row[12];
    25..27:
      SetDrums(Row[12] - 25);
    49..242:
      FTranspose := (Integer(Row[12]) - 55) mod 96;
  end;

  FTicks := FSpeed;
  Inc(FRow);
  if FRow >= Length(Pattern) then
  begin
    Inc(FOrder);
    FRow := 0;
  end;
end;

function TMoonBlasterDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var Audio: SmallInt;
    ML, MR, PL, PR: SmallInt;
begin
  ValidateRender(Length(Samples), Frames, 2);
  Result := 0;
  while (Result < Frames) and not FEnded do
  begin
    if FPhase >= SampleRate then
    begin
      Dec(FPhase, SampleRate);
      Tick;
      if FEnded then
        Break;
    end;
    Inc(FPhase, 60);
    Inc(FClockPhase, Y8950Clock);
    FAudio.AdvanceClocks(FClockPhase div SampleRate);
    FClockPhase := FClockPhase mod SampleRate;
    Audio := FAudio.Sample;

    FMusic.Sample(ML, MR);
    FPSG.Sample(PL, PR);
    Samples[Result * 2] := (Integer(ML) * 3 + Audio + PL) div 5;
    Samples[Result * 2 + 1] := (Integer(MR) + Audio * 3 + PR) div 5;
    Inc(Result);
  end;
end;

function TMoonBlasterDecoder.SeekTo(Seconds: Double): Double;
var
  Target, Done, Remaining, SamplesToNextTick: Int64;
  SimPhase: Integer;
begin
  ValidateSeekSeconds(Seconds);

  SelectTrack(0);

  Target := Round(Seconds * 44100);
  Done := 0;
  SimPhase := SampleRate;

  while Done < Target do
  begin
    if SimPhase >= SampleRate then
    begin
      Dec(SimPhase, SampleRate);
      Tick;
    end;

    SamplesToNextTick := (SampleRate - SimPhase + 59) div 60;
    if SamplesToNextTick <= 0 then
      SamplesToNextTick := 1;

    Remaining := Target - Done;
    if Remaining < SamplesToNextTick then
    begin
      Inc(Done, Remaining);
      Inc(SimPhase, Integer(Remaining) * 60);
      Break;
    end
    else
    begin
      Inc(Done, SamplesToNextTick);
      Inc(SimPhase, Integer(SamplesToNextTick) * 60);
    end;
  end;

  Result := Done / 44100.0;
end;

function OpenMBM(const Data: TBytes): ITuneDecoder;
var Size: Cardinal;
begin
  if (Length(Data) < 8) or (MBMText(Data, 0, 4) <> 'MBMK') then
    Exit(TMoonBlasterDecoder.Create(Data, nil));
  Size := LE32(Data, 4);
  if Size > Cardinal(Length(Data) - 8) then
    raise EArgumentException.Create('Invalid MoonBlaster data');
  Result := TMoonBlasterDecoder.Create(Copy(Data, 8, Size), Copy(Data, 8 + Size, MaxInt));
end;

initialization
  TTuneDecoders.RegisterFormat('.mbm', 'MoonBlaster 1.4', OpenMBM);
  TTuneDecoders.RegisterDataLoader('.mbm', ResolveMBM);

end.
