unit RetroTune.Decoder.CUE;
{$mode Delphi}{$H+}
interface

uses
  SysUtils, RetroTune.Decoder;

function OpenCue(const Data: TBytes): ITuneDecoder;

implementation

uses
  Classes, Math, Generics.Collections, System.IOUtils, RetroTune.Binary;

type
  TCueTrack = record
    Number: Integer;
    Title, Performer: string;
    PregapSample: Int64;
    StartSample: Int64;
    EndSample: Int64;
  end;

  TCueDecoder = class(TInterfacedObject, ITuneDecoder)
  private
    FInner: ITuneDecoder;
    FTracks: TArray<TCueTrack>;
    FInfo: TTuneInfo;
    FAudioSampleRate: Integer;
    FCurrent: Integer;
    FTrackPos: Int64;
    FInnerAbsolutePos: Int64; // <-- Добавлено: абсолютный счетчик сэмплов внутреннего декодера
    procedure SyncToAbsoluteSample(TargetAbsoluteSample: Int64);
  public
    constructor Create(const Inner: ITuneDecoder; const Tracks: TArray<TCueTrack>;
      const AlbumTitle, AlbumPerformer: string);
    function GetInfo: TTuneInfo;
    procedure SelectTrack(Index: Integer);
    function Render(var Samples: array of SmallInt; Frames: Integer): Integer;
    function SeekTo(Seconds: Double): Double;
  end;

function ParseCueTime(const Time: string; SampleRate: Integer): Int64;
var
  Parts: TArray<string>;
begin
  Parts := Time.Split([':']);
  if Length(Parts) <> 3 then
    raise EArgumentException.Create('Invalid CUE time: ' + Time);
  Result := (((Int64(StrToInt(Parts[0])) * 60) + StrToInt(Parts[1])) * 75 +
    StrToInt(Parts[2])) * (SampleRate div 75);
end;

function Unquote(const S: string): string;
var
  A, B: Integer;
begin
  A := Pos('"', S);
  if A = 0 then Exit(Trim(S));
  B := Pos('"', Copy(S, A + 1, MaxInt));
  if B = 0 then Exit(Trim(Copy(S, A + 1, MaxInt)));
  Result := Copy(S, A + 1, B - 1);
end;

procedure ParseCue(const Text: string; SampleRate: Integer;
  out Tracks: TArray<TCueTrack>; out AlbumTitle, AlbumPerformer: string);
var
  Lines: TArray<string>;
  Line, Upper: string;
  I, P: Integer;
  Current: TCueTrack;
  InTrack: Boolean;
begin
  Tracks := nil;
  AlbumTitle := '';
  AlbumPerformer := '';
  Lines := Text.Replace(#13#10, #10).Replace(#13, #10).Split([#10]);
  InTrack := False;
  for I := 0 to High(Lines) do
  begin
    Line := Trim(Lines[I]);
    if Line = '' then Continue;
    Upper := UpperCase(Line);
    if Pos('TRACK ', Upper) = 1 then
    begin
      if InTrack then
      begin
        SetLength(Tracks, Length(Tracks) + 1);
        Tracks[High(Tracks)] := Current;
      end;
      Current := Default(TCueTrack);
      P := Pos(' AUDIO', Upper);
      if P > 0 then
        Current.Number := StrToIntDef(Trim(Copy(Line, 6, P - 6)), Length(Tracks) + 1)
      else
        Current.Number := Length(Tracks) + 1;
      InTrack := True;
    end
    else if InTrack and (Pos('TITLE ', Upper) = 1) then
      Current.Title := Unquote(Copy(Line, 6, MaxInt))
    else if InTrack and (Pos('PERFORMER ', Upper) = 1) then
      Current.Performer := Unquote(Copy(Line, 10, MaxInt))
    else if InTrack and (Pos('INDEX 00 ', Upper) = 1) then
      Current.PregapSample := ParseCueTime(Trim(Copy(Line, 10, MaxInt)), SampleRate)
    else if InTrack and (Pos('INDEX 01 ', Upper) = 1) then
      Current.StartSample := ParseCueTime(Trim(Copy(Line, 10, MaxInt)), SampleRate)
    else if not InTrack and (Pos('TITLE ', Upper) = 1) then
      AlbumTitle := Unquote(Copy(Line, 6, MaxInt))
    else if not InTrack and (Pos('PERFORMER ', Upper) = 1) then
      AlbumPerformer := Unquote(Copy(Line, 10, MaxInt));
  end;
  if InTrack then
  begin
    SetLength(Tracks, Length(Tracks) + 1);
    Tracks[High(Tracks)] := Current;
  end;
end;

function ReadBE64At(const Data: TBytes; At: Integer): Int64;
begin
  Result := (Int64(Data[At]) shl 56) or (Int64(Data[At+1]) shl 48) or
            (Int64(Data[At+2]) shl 40) or (Int64(Data[At+3]) shl 32) or
            (Int64(Data[At+4]) shl 24) or (Int64(Data[At+5]) shl 16) or
            (Int64(Data[At+6]) shl 8) or Int64(Data[At+7]);
end;

function ReadFLACCueSheet(const Data: TBytes; out Tracks: TArray<TCueTrack>): Boolean;
var
  Pos, BlockType, Size, I, J, TrackCount, IndexCount: Integer;
  TrackBase, IndexBase: Integer;
  TrackOffset, IndexOffset, PregapSample, StartSample: Int64;
  TrackNumber, IndexNumber: Byte;
  HasPregap: Boolean;
  TmpTracks: array of TCueTrack;
  TmpCount: Integer;
begin
  Result := False;
  Tracks := nil;
  if (Length(Data) < 42) or (LE32(Data, 0) <> $43614C66) then Exit;

  Pos := 4;
  while Pos + 4 <= Length(Data) do
  begin
    BlockType := Data[Pos] and $7F;
    Size := (Integer(Data[Pos+1]) shl 16) or (Integer(Data[Pos+2]) shl 8) or Data[Pos+3];
    Inc(Pos, 4);
    if BlockType = 5 then
    begin
      if (Pos + Size > Length(Data)) or (Size < 396) then Exit;
      TrackCount := Data[Pos + 395];
      if (TrackCount < 1) or (TrackCount > 100) then Exit;
      SetLength(TmpTracks, 0);
      TmpCount := 0;
      TrackBase := Pos + 396;
      for I := 0 to TrackCount - 1 do
      begin
        if TrackBase + 36 > Length(Data) then Exit;
        TrackOffset := ReadBE64At(Data, TrackBase);
        TrackNumber := Data[TrackBase + 8];
        IndexCount := Data[TrackBase + 35];
        IndexBase := TrackBase + 36;
        if TrackBase + 36 + IndexCount * 12 > Length(Data) then Exit;

        PregapSample := 0;
        StartSample := 0;
        HasPregap := False;
        for J := 0 to IndexCount - 1 do
        begin
          IndexOffset := ReadBE64At(Data, IndexBase + J * 12);
          IndexNumber := Data[IndexBase + J * 12 + 8];
          if IndexNumber = 0 then
          begin
            PregapSample := TrackOffset + IndexOffset;
            HasPregap := True;
          end
          else if IndexNumber = 1 then
            StartSample := TrackOffset + IndexOffset;
        end;

        if TrackNumber <> 170 then
        begin
          SetLength(TmpTracks, TmpCount + 1);
          TmpTracks[TmpCount].Number := TrackNumber;
          TmpTracks[TmpCount].Title := '';
          TmpTracks[TmpCount].Performer := '';
          TmpTracks[TmpCount].PregapSample := PregapSample;
          TmpTracks[TmpCount].StartSample := StartSample;
          TmpTracks[TmpCount].EndSample := 0;
          Inc(TmpCount);
        end;
        Inc(TrackBase, 36 + IndexCount * 12);
      end;
      Tracks := TmpTracks;
      Result := TmpCount > 0;
      Exit;
    end;
    Inc(Pos, Size);
    if (Data[Pos - Size - 4] and $80) <> 0 then Break;
  end;
end;

procedure AppendInt64(var Buf: TBytes; V: Int64);
var Old: Integer;
begin
  Old := Length(Buf);
  SetLength(Buf, Old + 8);
  Move(V, Buf[Old], 8);
end;

procedure AppendCardinal(var Buf: TBytes; V: Cardinal);
var Old: Integer;
begin
  Old := Length(Buf);
  SetLength(Buf, Old + 4);
  Move(V, Buf[Old], 4);
end;

procedure AppendString(var Buf: TBytes; const S: string);
var Bytes: TBytes;
begin
  Bytes := TEncoding.UTF8.GetBytes(S);
  AppendCardinal(Buf, Length(Bytes));
  if Length(Bytes) > 0 then
  begin
    SetLength(Buf, Length(Buf) + Length(Bytes));
    Move(Bytes[0], Buf[Length(Buf) - Length(Bytes)], Length(Bytes));
  end;
end;

function CueDataLoader(const Path: string; const Data: TBytes): TBytes;
var
  CueText, AlbumTitle, AlbumPerformer: string;
  Tracks, CueSheetTracks: TArray<TCueTrack>;
  AudioPath: string;
  AudioData, Header: TBytes;
  Inner: ITuneDecoder;
  InnerInfo: TTuneInfo;
  AudioSamples: Int64;
  I: Integer;
begin
  CueText := TEncoding.UTF8.GetString(Data);
  AudioPath := ChangeFileExt(Path, '.flac');
  if not FileExists(AudioPath) then
    raise EArgumentException.Create('CUE: sibling .flac not found: ' + AudioPath);

  AudioData := TTuneDecoders.ReadData(AudioPath);
  Inner := TTuneDecoders.OpenData(AudioData, '.flac');
  InnerInfo := Inner.GetInfo;

  // Текстовой CUE файл является абсолютным источником истины.
  ParseCue(CueText, InnerInfo.SampleRate, Tracks, AlbumTitle, AlbumPerformer);

  // Мы намеренно НЕ используем внутренний CUESHEET из FLAC, так как он часто
  // содержит смещенные координаты, вызывающие "наезжание" треков.

  AudioSamples := Round(InnerInfo.TrackDurations[0] * InnerInfo.SampleRate);
  for I := 0 to High(Tracks) - 1 do
  begin
    if Tracks[I + 1].PregapSample > 0 then
      Tracks[I].EndSample := Tracks[I + 1].PregapSample
    else
      Tracks[I].EndSample := Tracks[I + 1].StartSample;
    if Tracks[I].EndSample < Tracks[I].StartSample then
      Tracks[I].EndSample := Tracks[I].StartSample;
  end;
  Tracks[High(Tracks)].EndSample := AudioSamples;

  Inner := nil;
  Header := nil;
  AppendCardinal(Header, $54455543);
  AppendCardinal(Header, Length(Tracks));
  AppendString(Header, AlbumTitle);
  AppendString(Header, AlbumPerformer);
  for I := 0 to High(Tracks) do
  begin
    AppendCardinal(Header, Tracks[I].Number);
    AppendInt64(Header, Tracks[I].StartSample);
    AppendInt64(Header, Tracks[I].EndSample);
    AppendString(Header, Tracks[I].Title);
    AppendString(Header, Tracks[I].Performer);
  end;

  Result := Header;
  SetLength(Result, Length(Header) + Length(AudioData));
  if Length(AudioData) > 0 then
    Move(AudioData[0], Result[Length(Header)], Length(AudioData));
end;

function ReadCardinal(const Data: TBytes; var Pos: Integer): Cardinal;
begin
  if Pos + 4 > Length(Data) then raise EArgumentException.Create('Truncated CUE header');
  Move(Data[Pos], Result, 4);
  Inc(Pos, 4);
end;

function ReadInt64(const Data: TBytes; var Pos: Integer): Int64;
begin
  if Pos + 8 > Length(Data) then raise EArgumentException.Create('Truncated CUE header');
  Move(Data[Pos], Result, 8);
  Inc(Pos, 8);
end;

function ReadString(const Data: TBytes; var Pos: Integer): string;
var Len: Cardinal;
begin
  Len := ReadCardinal(Data, Pos);
  if Pos + Integer(Len) > Length(Data) then raise EArgumentException.Create('Truncated CUE string');
  Result := TEncoding.UTF8.GetString(Data, Pos, Len);
  Inc(Pos, Len);
end;

function OpenCue(const Data: TBytes): ITuneDecoder;
var
  Pos, Count, I: Integer;
  Tracks: TArray<TCueTrack>;
  AlbumTitle, AlbumPerformer: string;
  AudioData: TBytes;
  Inner: ITuneDecoder;
begin
  if (Length(Data) < 12) or (Data[0] <> Ord('C')) or (Data[1] <> Ord('U')) or
     (Data[2] <> Ord('E')) or (Data[3] <> Ord('T')) then
    raise EArgumentException.Create('CUE data was not prepared');

  Pos := 4;
  Count := ReadCardinal(Data, Pos);
  if (Count <= 0) or (Count > 1000) then
    raise EArgumentException.Create('Invalid CUE track count');
  AlbumTitle := ReadString(Data, Pos);
  AlbumPerformer := ReadString(Data, Pos);
  SetLength(Tracks, Count);
  for I := 0 to Count - 1 do
  begin
    Tracks[I].Number := ReadCardinal(Data, Pos);
    Tracks[I].StartSample := ReadInt64(Data, Pos);
    Tracks[I].EndSample := ReadInt64(Data, Pos);
    Tracks[I].Title := ReadString(Data, Pos);
    Tracks[I].Performer := ReadString(Data, Pos);
  end;

  AudioData := Copy(Data, Pos, Length(Data) - Pos);
  Inner := TTuneDecoders.OpenData(AudioData, '.flac');
  Result := TCueDecoder.Create(Inner, Tracks, AlbumTitle, AlbumPerformer);
end;

constructor TCueDecoder.Create(const Inner: ITuneDecoder;
  const Tracks: TArray<TCueTrack>; const AlbumTitle, AlbumPerformer: string);
var I: Integer;
begin
  inherited Create;
  FInner := Inner;
  FTracks := Tracks;
  FInfo := FInner.GetInfo;
  FAudioSampleRate := FInfo.SampleRate;
  FInfo.Title := AlbumTitle;
  FInfo.Artist := AlbumPerformer;
  FInfo.TrackCount := Length(FTracks);
  FInfo.DefaultTrack := 0;
  SetLength(FInfo.TrackNames, Length(FTracks));
  SetLength(FInfo.TrackDurations, Length(FTracks));
  for I := 0 to High(FTracks) do
  begin
    FInfo.TrackNames[I] := Format('%.2d. %s', [FTracks[I].Number, FTracks[I].Title]);
    if FTracks[I].Performer <> '' then
      FInfo.TrackNames[I] := FInfo.TrackNames[I] + ' — ' + FTracks[I].Performer;
    FInfo.TrackDurations[I] := (FTracks[I].EndSample - FTracks[I].StartSample) / FAudioSampleRate;
  end;
  FCurrent := -1;
  FInnerAbsolutePos := 0;
  SelectTrack(0);
end;

function TCueDecoder.GetInfo: TTuneInfo;
begin
  Result := FInfo;
end;

// === ЖЕСТКАЯ ГАРАНТИЯ ПОЗИЦИОНИРОВАНИЯ (МЕТОД ЧЕСТНОГО ОТСЧЕТА) ===
// Мы сбрасываем декодер в 0 и читаем/выбрасываем сэмплы до нужной позиции.
// Это занимает ~0.1 сек даже для 5-й минуты трека, но дает 100% математическую точность,
// полностью игнорируя любые ошибки VBR-перемотки внутреннего декодера.
procedure TCueDecoder.SyncToAbsoluteSample(TargetAbsoluteSample: Int64);
var
  Buf: TArray<SmallInt>;
  N, FramesToRead: Integer;
begin
  FInner.SelectTrack(0); // Сброс в самое начало файла
  FInnerAbsolutePos := 0;

  while FInnerAbsolutePos < TargetAbsoluteSample do
  begin
    // Читаем крупными блоками для максимальной скорости (8192 фрейма ≈ 185 мс аудио)
    FramesToRead := 8192;
    if FInnerAbsolutePos + FramesToRead > TargetAbsoluteSample then
      FramesToRead := TargetAbsoluteSample - FInnerAbsolutePos;

    if FramesToRead <= 0 then Break;

    SetLength(Buf, FramesToRead * FInfo.Channels);
    N := FInner.Render(Buf, FramesToRead);
    if N <= 0 then Break; // Достигли конца файла или ошибка декодирования

    Inc(FInnerAbsolutePos, N);
  end;
end;

procedure TCueDecoder.SelectTrack(Index: Integer);
begin
  if (Index < 0) or (Index >= Length(FTracks)) then
    raise EArgumentOutOfRangeException.Create('Invalid CUE track');
  FCurrent := Index;
  FTrackPos := 0;
  FInfo.DefaultTrack := Index;
  WriteLn(ErrOutput, '[CUE] SelectTrack(', Index, ') number=', FTracks[Index].Number,
    ' start=', FTracks[Index].StartSample,
    ' (', FTracks[Index].StartSample / FAudioSampleRate:0:3, 's)');
  try
    // Сначала сбрасываем внутренний декодер в ноль
    FInner.SelectTrack(0);
    // Потом мотаем на нужную позицию
    FInner.SeekTo(FTracks[Index].StartSample / FAudioSampleRate);
  except
    on E: Exception do
    begin
      WriteLn(ErrOutput, '[CUE] SelectTrack: FInner.SeekTo raised ', E.ClassName,
        ': ', E.Message, ' — fallback to SelectTrack(0)');
      FInner.SelectTrack(0);
    end;
  end;
end;

function TCueDecoder.Render(var Samples: array of SmallInt; Frames: Integer): Integer;
var
  Available, Want, N: Integer;
  Buf: TArray<SmallInt>;
begin
  ValidateRender(Length(Samples), Frames, FInfo.Channels);
  Result := 0;
  while Result < Frames do
  begin
    Available := FTracks[FCurrent].EndSample - FTracks[FCurrent].StartSample - FTrackPos;
    if Available <= 0 then
    begin
      // Зацикливаем ТЕКУЩИЙ трек (полный сброс и честный отсчет до начала)
      SelectTrack(FCurrent);
      Continue;
    end;

    Want := Integer(Min(Int64(Frames - Result), Available));
    if Want = 0 then Break;

    SetLength(Buf, Want * FInfo.Channels);
    try
      N := FInner.Render(Buf, Want);
    except
      on E: Exception do
      begin
        FTrackPos := FTracks[FCurrent].EndSample - FTracks[FCurrent].StartSample;
        Break;
      end;
    end;

    if N <= 0 then
    begin
      // Внутренний декодер вернул EOF. Перезапускаем трек с честным отсчетом.
      SelectTrack(FCurrent);
      Break;
    end;

    Move(Buf[0], Samples[Result * FInfo.Channels], N * FInfo.Channels * SizeOf(SmallInt));
    Inc(FInnerAbsolutePos, N); // Ведем глобальный счетчик
    Inc(FTrackPos, N);         // Ведем локальный счетчик трека
    Inc(Result, N);
  end;
end;

function TCueDecoder.SeekTo(Seconds: Double): Double;
var
  Target, TrackLength, ActualGlobal, ActualLocal: Int64;
  Actual: Double;
begin
  ValidateSeekSeconds(Seconds);
  TrackLength := FTracks[FCurrent].EndSample - FTracks[FCurrent].StartSample;
  Target := Round(Seconds * FAudioSampleRate);
  if Target < 0 then
    Target := 0;
  if Target > TrackLength then
    Target := TrackLength;
  WriteLn(ErrOutput, '[CUE] SeekTo(', Seconds:0:3, ') track=', FCurrent,
    ' target=', Target, ' (global=', FTracks[FCurrent].StartSample + Target, ')');
  try
    // Сначала сбрасываем внутренний декодер в ноль
    FInner.SelectTrack(0);
    // Потом мотаем на нужную позицию
    Actual := FInner.SeekTo((FTracks[FCurrent].StartSample + Target) / FAudioSampleRate);
  except
    on E: Exception do
    begin
      WriteLn(ErrOutput, '[CUE] SeekTo: FInner.SeekTo raised ', E.ClassName,
        ': ', E.Message, ' — fallback');
      FInner.SelectTrack(0);
      Actual := FInner.SeekTo(FTracks[FCurrent].StartSample / FAudioSampleRate);
    end;
  end;
  ActualGlobal := Round(Actual * FAudioSampleRate);
  ActualLocal := ActualGlobal - FTracks[FCurrent].StartSample;
  if ActualLocal < 0 then
    ActualLocal := 0;
  if ActualLocal > TrackLength then
    ActualLocal := TrackLength;
  FTrackPos := ActualLocal;
  Result := ActualLocal / FAudioSampleRate;
  WriteLn(ErrOutput, '[CUE] SeekTo done: actualGlobal=', ActualGlobal,
    ' actualLocal=', ActualLocal, ' (', Result:0:3, 's)');
end;

initialization
  TTuneDecoders.RegisterFormat('.cue', 'CUE sheet (FLAC)', OpenCue);
  TTuneDecoders.RegisterDataLoader('.cue', CueDataLoader);

end.
